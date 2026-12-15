import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/core/network/permission_error.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/shared/services/notification_service.dart';
import 'package:iwms_private_app/data/models/grievance_ticket_model.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_grievance_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Supervisor grievance queue: stat tiles that filter, search, a ticket card
/// with status / priority / SLA, and a detail sheet with the timeline and a
/// call-citizen button. Polls every 30 s and raises a local notification for
/// new tickets.
class SupervisorGrievanceScreen extends StatefulWidget {
  const SupervisorGrievanceScreen({super.key, this.initialTicketId});

  final String? initialTicketId;

  @override
  State<SupervisorGrievanceScreen> createState() =>
      _SupervisorGrievanceScreenState();
}

SupervisorTone _toneOf(String? code) => switch (code) {
      'SUBMITTED' || 'DRAFT' || 'ASSIGNED' => SupervisorTone.running,
      'IN_PROGRESS' || 'REOPENED' => SupervisorTone.waiting,
      'ESCALATED' => SupervisorTone.problem,
      'RESOLVED' => SupervisorTone.done,
      _ => SupervisorTone.neutral,
    };

String _fmt(DateTime? d) =>
    d == null ? '—' : DateFormat('dd MMM, hh:mm a').format(d.toLocal());

const _finalCodes = {'RESOLVED', 'CLOSED', 'REJECTED', 'CANCELLED'};

/// Coarse "1d 4h" / "22m" label for how long until this ticket escalates to
/// the next level of the project's staff hierarchy — or, once
/// [GrievanceTicket.isEscalationOverdue], how long it has been sitting past
/// that deadline. Null when there is no deadline to show.
String? _escalationDueLabel(GrievanceTicket t) {
  final remaining = t.timeToEscalation;
  if (remaining == null) return null;

  final abs = remaining.abs();
  if (abs.inDays >= 1) {
    final hours = abs.inHours % 24;
    return hours == 0 ? '${abs.inDays}d' : '${abs.inDays}d ${hours}h';
  }
  if (abs.inHours >= 1) {
    final minutes = abs.inMinutes % 60;
    return minutes == 0 ? '${abs.inHours}h' : '${abs.inHours}h ${minutes}m';
  }
  return '${abs.inMinutes}m';
}

/// "Escalates in 4h" (amber under a day, else neutral) / "Overdue 2h" (red).
Widget? _slaPill(GrievanceTicket t) {
  final label = _escalationDueLabel(t);
  if (label == null) return null;
  if (t.isEscalationOverdue) {
    return SPill(
      label: 'Overdue $label',
      icon: Icons.warning_amber_rounded,
      color: SupervisorTheme.danger,
      soft: SupervisorTheme.dangerSoft,
    );
  }
  final soon = (t.timeToEscalation?.inHours ?? 99) < 24;
  return SPill(
    label: 'Escalates in $label',
    icon: Icons.timer_outlined,
    color: soon ? SupervisorTheme.warning : SupervisorTheme.mutedText,
    soft: soon ? SupervisorTheme.warningSoft : SupervisorTheme.surfaceMuted,
  );
}

class _SupervisorGrievanceScreenState extends State<SupervisorGrievanceScreen> {
  final _repo = SupervisorGrievanceRepository();
  List<GrievanceTicket> _tickets = [];
  bool _loading = true;

  /// Why the last load failed, if it did. A silent catch here meant a
  /// permission denial looked exactly like 'no grievances yet'.
  String? _loadError;
  final Set<String> _busyIds = {};
  String _query = '';
  String _filter = 'all'; // all | raised | pending | escalated | resolved
  Timer? _poll;
  Set<String> _knownIds = {};
  bool _initialTicketOpened = false;

  @override
  void initState() {
    super.initState();
    _load(initial: true);
    _poll =
        Timer.periodic(const Duration(seconds: 30), (_) => _refreshSilently());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool initial = false}) async {
    if (initial) setState(() => _loading = true);
    try {
      final list = await _repo.fetchTickets();
      if (!mounted) return;
      setState(() {
        _tickets = list;
        _loading = false;
        _loadError = null;
      });
      _knownIds = list.map((t) => t.uniqueId).toSet();
      if (!_initialTicketOpened && widget.initialTicketId != null) {
        _initialTicketOpened = true;
        final matches = list.where((t) => t.uniqueId == widget.initialTicketId);
        if (matches.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openDetail(matches.first);
          });
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = describeRequestFailure(
          error,
          fallback: 'Could not load grievances. Pull down to try again.',
        );
      });
    }
  }

  Future<void> _refreshSilently() async {
    try {
      final list = await _repo.fetchTickets();
      if (!mounted) return;
      final incoming = list.map((t) => t.uniqueId).toSet();
      final fresh = incoming.difference(_knownIds);
      setState(() => _tickets = list);
      if (_knownIds.isNotEmpty && fresh.isNotEmpty) {
        final n = fresh.length;
        await getIt<NotificationService>().showAssignmentNotification(
          title: 'New grievance${n > 1 ? 's' : ''} in your department',
          message: n > 1
              ? '$n new tickets need attention.'
              : 'A new ticket has been assigned to your team.',
        );
      }
      _knownIds = incoming;
    } catch (_) {}
  }

  bool _matchesQuery(GrievanceTicket t) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      t.ticketNo,
      t.title,
      t.customerName,
      t.categoryName,
      t.subcategoryName,
      t.locationText,
    ].any((v) => (v ?? '').toLowerCase().contains(q));
  }

  List<GrievanceTicket> get _filtered {
    return _tickets.where(_matchesQuery).where((t) {
      final c = t.statusCode;
      if (_filter == 'raised') return c == 'SUBMITTED' || c == 'DRAFT';
      if (_filter == 'pending') {
        return c == 'ASSIGNED' || c == 'IN_PROGRESS';
      }
      // A breach sets both the ESCALATED status and `is_escalated`. Checking
      // the flag too keeps this bucket correct on a deployment whose status
      // masters were never seeded with ESCALATED, where the status silently
      // stays put while the ticket really has moved up a level.
      if (_filter == 'escalated') {
        return c == 'ESCALATED' || (t.isEscalated && !_finalCodes.contains(c));
      }
      if (_filter == 'resolved') return _finalCodes.contains(c);
      return true;
    }).toList();
  }

  int _count(bool Function(GrievanceTicket) f) => _tickets.where(f).length;

  Future<void> _runAction(
    GrievanceTicket t,
    String label,
    Future<void> Function() fn, {
    VoidCallback? afterSuccess,
  }) async {
    setState(() => _busyIds.add(t.uniqueId));
    try {
      await fn();
      if (!mounted) return;
      AppFlash.success(context, '${t.ticketNo}: $label.');
      afterSuccess?.call();
      await _load();
    } catch (error) {
      if (!mounted) return;
      AppFlash.error(context,
          friendlyError(error, fallback: 'Could not update ${t.ticketNo}.'));
    } finally {
      if (mounted) setState(() => _busyIds.remove(t.uniqueId));
    }
  }

  void _onStart(GrievanceTicket t) =>
      _runAction(t, 'work started', () => _repo.start(t.uniqueId));

  Future<void> _onEscalate(GrievanceTicket t) async {
    final reason = await SReasonDialog.show(
      context,
      title: 'Escalate ${t.ticketNo}?',
      message: 'It moves to the next level of the staff hierarchy.',
      label: 'Reason',
      hint: 'Why does this need escalation?',
      confirmLabel: 'Escalate',
      required: true,
      destructive: true,
    );
    if (reason == null || !mounted) return;
    _runAction(t, 'escalated', () => _repo.escalate(t.uniqueId, reason));
  }

  Future<void> _onResolve(GrievanceTicket t) async {
    final note = await SReasonDialog.show(
      context,
      title: 'Resolve ${t.ticketNo}?',
      message: 'The citizen is told the grievance is resolved.',
      label: 'Resolution note',
      hint: 'What was done?',
      confirmLabel: 'Resolve',
      required: false,
    );
    if (note == null || !mounted) return;
    _runAction(
      t,
      'resolved',
      () => _repo.resolve(t.uniqueId, note),
      afterSuccess: () {
        if (_filter == 'all') _filter = 'pending';
      },
    );
  }

  Future<void> _openDetail(GrievanceTicket summary) async {
    GrievanceTicket t = summary;
    try {
      t = await _repo.fetchTicket(summary.uniqueId);
    } catch (_) {}
    if (!mounted) return;
    await SSheet.show<void>(
      context,
      builder: (_) => _SupervisorDetailSheet(ticket: t),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(
        context,
        title: 'Grievances',
        subtitle: 'Citizen complaints for your department',
      ),
      body: _loading
          ? const SLoading()
          : RefreshIndicator(
              color: SupervisorTheme.accent,
              onRefresh: _load,
              child: _list(),
            ),
    );
  }

  Widget _list() {
    final shown = _filtered;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
      children: [
        if (_loadError != null && _tickets.isEmpty)
          SCard(
            child: SEmpty.error(
              title: 'Could not load grievances',
              message: _loadError,
              onAction: () => _load(initial: true),
            ),
          )
        else ...[
          if (_loadError != null) ...[
            SBanner(
              tone: SupervisorTone.waiting,
              message: _loadError!,
              actionLabel: 'Retry',
              onAction: _load,
            ),
            const SizedBox(height: 12),
          ],
          _summary(),
          const SizedBox(height: 12),
          SSearchField(
            hint: 'Search ticket, citizen, category…',
            initialValue: _query,
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 12),
          SSectionHeader(
            title: switch (_filter) {
              'raised' => 'Raised',
              'pending' => 'In progress',
              'escalated' => 'Escalated',
              'resolved' => 'Resolved',
              _ => 'All tickets',
            },
            count: shown.length,
            actionLabel: _filter == 'all' ? null : 'Show all',
            onAction:
                _filter == 'all' ? null : () => setState(() => _filter = 'all'),
          ),
          if (shown.isEmpty)
            SCard(
              child: SEmpty(
                icon: Icons.support_agent_rounded,
                tone: _query.isEmpty && _filter != 'resolved'
                    ? SupervisorTone.done
                    : null,
                title: _query.isNotEmpty
                    ? 'No tickets match "$_query"'
                    : 'No grievances here',
                message: _query.isNotEmpty
                    ? 'Try a ticket number, citizen name or category.'
                    : null,
              ),
            )
          else
            for (final t in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _card(t),
              ),
        ],
      ],
    );
  }

  Widget _summary() {
    Widget tile(String key, String label, int n, Color color, IconData icon) =>
        SStatTile(
          value: '$n',
          label: label,
          color: color,
          icon: icon,
          selected: _filter == key,
          onTap: () => setState(() => _filter = _filter == key ? 'all' : key),
        );
    return Column(
      children: [
        SStatRow(children: [
          tile(
              'raised',
              'Raised',
              _count((t) =>
                  t.statusCode == 'SUBMITTED' || t.statusCode == 'DRAFT'),
              SupervisorTheme.info,
              Icons.notifications_active_outlined),
          tile(
              'pending',
              'In progress',
              _count((t) =>
                  t.statusCode == 'ASSIGNED' || t.statusCode == 'IN_PROGRESS'),
              SupervisorTheme.warning,
              Icons.timelapse_rounded),
        ]),
        const SizedBox(height: 8),
        SStatRow(children: [
          tile(
              'escalated',
              'Escalated',
              _count((t) =>
                  t.statusCode == 'ESCALATED' ||
                  (t.isEscalated && !_finalCodes.contains(t.statusCode))),
              SupervisorTheme.danger,
              Icons.trending_up_rounded),
          tile(
              'resolved',
              'Resolved',
              _count((t) => _finalCodes.contains(t.statusCode)),
              SupervisorTheme.success,
              Icons.check_circle_outline_rounded),
        ]),
      ],
    );
  }

  Widget _card(GrievanceTicket t) {
    final tone = _toneOf(t.statusCode);
    final isFinal = _finalCodes.contains(t.statusCode);
    final isStarted = t.statusCode == 'IN_PROGRESS';
    final busy = _busyIds.contains(t.uniqueId);
    final sla = isFinal ? null : _slaPill(t);
    final category = [t.categoryName, t.subcategoryName]
        .where((v) => (v ?? '').trim().isNotEmpty)
        .join(' › ');

    return SCard(
      edgeColor: t.isEscalationOverdue && !isFinal
          ? SupervisorTheme.danger
          : tone.color,
      onTap: () => _openDetail(t),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(t.ticketNo,
                  style: SupervisorText.label.copyWith(
                      fontWeight: FontWeight.w800,
                      color: SupervisorTheme.mutedText)),
              const Spacer(),
              if (t.priorityCode != null) ...[
                SPill(
                  label: t.priorityCode!,
                  color: SupervisorTheme.strongText,
                  soft: SupervisorTheme.surfaceMuted,
                ),
                const SizedBox(width: 6),
              ],
              SPill(
                label: t.statusName ?? t.statusCode ?? '—',
                color: tone.color,
                soft: tone.soft,
                dot: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            (t.title ?? '').isNotEmpty ? t.title! : 'Grievance',
            style: SupervisorText.heading.copyWith(fontSize: 17),
          ),
          if (category.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(category,
                style: SupervisorText.caption.copyWith(fontSize: 14)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (sla != null) sla,
              if (t.handlerName != null)
                SInfoChip(
                    icon: Icons.engineering_outlined, label: t.handlerName!),
              if ((t.locationText ?? '').isNotEmpty)
                SInfoChip(icon: Icons.place_outlined, label: t.locationText!),
              SInfoChip(icon: Icons.schedule_rounded, label: _fmt(t.createdAt)),
            ],
          ),
          if (!isFinal) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: SupervisorTheme.hairline),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!isStarted) ...[
                  SizedBox(
                    width: 140,
                    child: SSecondaryButton(
                      label: 'Start',
                      icon: Icons.play_arrow_rounded,
                      expand: true,
                      onPressed: busy ? null : () => _onStart(t),
                    ),
                  ),
                ],
                SizedBox(
                  width: 140,
                  child: SSecondaryButton(
                    label: 'Escalate',
                    icon: Icons.trending_up_rounded,
                    color: SupervisorTheme.danger,
                    expand: true,
                    onPressed: busy ? null : () => _onEscalate(t),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: SPrimaryButton(
                    label: 'Resolve',
                    icon: Icons.check_rounded,
                    color: SupervisorTheme.success,
                    expand: true,
                    busy: busy,
                    onPressed: busy ? null : () => _onResolve(t),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SupervisorDetailSheet extends StatelessWidget {
  const _SupervisorDetailSheet({required this.ticket});

  final GrievanceTicket ticket;

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final tone = _toneOf(t.statusCode);
    final isFinal = _finalCodes.contains(t.statusCode);
    final sla = isFinal ? null : _slaPill(t);
    final phone = (t.waPhone ?? '').trim();
    return SSheet(
      title: (t.title ?? '').isNotEmpty ? t.title! : t.ticketNo,
      subtitle: (t.title ?? '').isNotEmpty ? t.ticketNo : null,
      headerTrailing: SPill(
        label: t.statusName ?? t.statusCode ?? '—',
        color: tone.color,
        soft: tone.soft,
        dot: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sla != null) ...[
            Align(alignment: Alignment.centerLeft, child: sla),
            const SizedBox(height: 10),
          ],
          if ((t.customerName ?? '').isNotEmpty || phone.isNotEmpty)
            SCard(
              color: SupervisorTheme.surfaceMuted,
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: SPersonRow(
                name: (t.customerName ?? '').isNotEmpty
                    ? t.customerName!
                    : 'Citizen',
                subtitle: phone.isEmpty ? 'No phone on file' : phone,
                phone: phone.isEmpty ? null : phone,
                dense: true,
              ),
            ),
          const SizedBox(height: 8),
          SKeyValueRow(
            icon: Icons.folder_outlined,
            label: 'Category',
            value: [t.categoryName, t.subcategoryName]
                .where((v) => (v ?? '').trim().isNotEmpty)
                .join(' › '),
          ),
          SKeyValueRow(
              icon: Icons.flag_outlined,
              label: 'Priority',
              value: t.priorityCode ?? '—'),
          SKeyValueRow(
              icon: Icons.engineering_outlined,
              label: 'Assigned to',
              value: t.assignedStaffName ?? 'Unassigned'),
          if (t.escalationLevelName != null)
            SKeyValueRow(
                icon: Icons.layers_outlined,
                label: 'Current level',
                value: t.escalationLevelName!),
          if (t.isEscalated)
            SKeyValueRow(
                icon: Icons.trending_up_rounded,
                label: 'Escalated to',
                valueColor: SupervisorTheme.danger,
                value: t.escalatedToStaffName ?? 'Next level up'),
          if ((t.locationText ?? '').isNotEmpty)
            SKeyValueRow(
                icon: Icons.place_outlined,
                label: 'Location',
                value: t.locationText!),
          SKeyValueRow(
              icon: Icons.schedule_rounded,
              label: 'Raised on',
              value: _fmt(t.createdAt)),
          if ((t.description ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            const SSectionHeader(title: 'Description'),
            Text(t.description!, style: SupervisorText.body),
          ],
          const SizedBox(height: 16),
          SSectionHeader(
              title: 'Progress',
              count: t.timeline.isEmpty ? null : t.timeline.length),
          if (t.timeline.isEmpty)
            Text('No updates yet.', style: SupervisorText.caption)
          else
            for (final (i, e) in t.timeline.indexed)
              _tile(e, last: i == t.timeline.length - 1),
        ],
      ),
    );
  }

  Widget _tile(GrievanceTimelineEvent e, {required bool last}) {
    final tone = _toneOf(e.statusCode);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 3),
                decoration: BoxDecoration(
                  color: tone.soft,
                  shape: BoxShape.circle,
                  border: Border.all(color: tone.color, width: 3),
                ),
              ),
              if (!last)
                Expanded(
                    child:
                        Container(width: 2, color: SupervisorTheme.hairline)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.statusName.isNotEmpty ? e.statusName : e.statusCode,
                    style: SupervisorText.label
                        .copyWith(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  if ((e.remarks ?? '').isNotEmpty)
                    Text(e.remarks!,
                        style: SupervisorText.body.copyWith(fontSize: 15)),
                  Text(_fmt(e.at), style: SupervisorText.caption),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';
import 'package:iwms_private_app/core/permissions/feature_access.dart';

import 'package:flutter/material.dart';

import 'package:iwms_private_app/data/models/extra_collection_models.dart';
import 'package:iwms_private_app/data/repositories/extra_collection_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_extra_collection_review_screen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/data/models/grievance_ticket_model.dart';
import 'package:iwms_private_app/data/models/trip_retrip_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_grievance_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_breakdowns_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_delay_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_grievance_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_requests_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_animated_nav_bar.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_detail_sheet.dart';

/// Kinds of decision the Inbox gathers in one queue.
enum InboxKind { retrip, extra, breakdown, delay, approval, grievance }

extension InboxKindX on InboxKind {
  String get label => switch (this) {
        InboxKind.retrip => 'Re-trips',
        InboxKind.extra => 'Extra stops',
        InboxKind.breakdown => 'Breakdowns',
        InboxKind.delay => 'Delays',
        InboxKind.approval => 'Approvals',
        InboxKind.grievance => 'Grievances',
      };

  IconData get icon => switch (this) {
        InboxKind.retrip => Icons.replay_rounded,
        InboxKind.extra => Icons.add_location_alt_outlined,
        InboxKind.breakdown => Icons.car_crash_outlined,
        InboxKind.delay => Icons.schedule_rounded,
        InboxKind.approval => Icons.fact_check_outlined,
        InboxKind.grievance => Icons.support_agent_rounded,
      };

  SupervisorTone get tone => switch (this) {
        InboxKind.retrip || InboxKind.breakdown => SupervisorTone.problem,
        InboxKind.delay || InboxKind.approval => SupervisorTone.waiting,
        InboxKind.grievance || InboxKind.extra => SupervisorTone.running,
      };
}

/// Pending-decision counts the bloc already knows (grievances come from
/// their own repository and are counted inside the Inbox only). The shell
/// uses [total] for the Inbox tab badge and Today's decision strip uses the
/// per-kind counts, so the two always agree.
class SupervisorInboxCounts {
  const SupervisorInboxCounts({
    required this.retrips,
    required this.breakdowns,
    required this.delays,
    required this.approvals,
    this.extras = 0,
    this.grievances = 0,
  });

  final int retrips;
  final int breakdowns;
  final int delays;
  final int approvals;
  final int extras;
  final int grievances;

  int get total =>
      retrips + breakdowns + delays + approvals + extras + grievances;

  factory SupervisorInboxCounts.of(SupervisorState s,
          {int extras = 0, int grievances = 0}) =>
      SupervisorInboxCounts(
        retrips: s.pendingRetripRequests.length,
        breakdowns: s.pendingBreakdowns.length,
        delays: delayAlerts(s).length,
        approvals: s.pendingReview.length,
        extras: extras,
        grievances: grievances,
      );

  /// Open delay reports across remaining trips, one per report.
  static List<(SupervisorAssignment, SupervisorTripAlert)> delayAlerts(
      SupervisorState s) {
    final wb = s.workbench;
    if (wb == null) return const [];
    final seen = <String>{};
    final out = <(SupervisorAssignment, SupervisorTripAlert)>[];
    for (final a in s.activeTrips) {
      for (final alert in a.alerts(wb.serverNow)) {
        if (alert.kind != TripAlertKind.delay) continue;
        final id = alert.refId;
        if (id == null || id.isEmpty || !seen.add(id)) continue;
        out.add((a, alert));
      }
    }
    return out;
  }
}

/// Inbox tab: every decision waiting for the supervisor in one queue —
/// Re-trips, Breakdowns, Delays, Approvals and Grievances — each row opening
/// the existing decision screen. All segments are always visible.
class SupervisorInboxScreen extends StatefulWidget {
  const SupervisorInboxScreen({super.key, this.onCountChanged});

  final void Function(InboxKind kind, int count)? onCountChanged;

  @override
  State<SupervisorInboxScreen> createState() => _SupervisorInboxScreenState();
}

class _SupervisorInboxScreenState extends State<SupervisorInboxScreen> {
  final _grievanceRepo = SupervisorGrievanceRepository();
  final _extraRepo = ExtraCollectionRepository();

  /// Crews with room left asking for stops; a 15-minute window, so polled.
  List<ExtraCollectionRequest> _extras = const [];
  String? _extrasError;
  Timer? _extrasPoll;
  bool _extrasLoading = true;

  bool _allowed(InboxKind kind) => context.canDo(
        kind == InboxKind.grievance
            ? 'complaint-ticket'
            : 'schedule-operations',
        switch (kind) {
          InboxKind.retrip => 'retrip-requests',
          InboxKind.extra => 'extra-collection-requests',
          InboxKind.breakdown => 'vehicle-breakdowns',
          InboxKind.delay => 'trip-delay-reports',
          InboxKind.approval => 'daily-trip-assignments',
          InboxKind.grievance => 'tickets',
        },
        action: 'view',
      );

  InboxKind? _filter; // null = All
  List<GrievanceTicket> _tickets = const [];
  bool _ticketsLoading = true;
  String? _ticketsError;

  static const _closedTicketCodes = {
    'RESOLVED',
    'CLOSED',
    'CANCELLED',
    'REJECTED',
    'DRAFT',
  };

  @override
  void initState() {
    super.initState();
    _loadTickets();
    _loadExtras();
    _extrasPoll = Timer.periodic(const Duration(seconds: 30), (_) {
      _loadExtras();
      _loadTickets();
    });
  }

  @override
  void dispose() {
    _extrasPoll?.cancel();
    super.dispose();
  }

  Future<void> _loadExtras() async {
    if (!_allowed(InboxKind.extra)) {
      setState(() {
        _extras = const [];
        _extrasError = null;
        _extrasLoading = false;
      });
      widget.onCountChanged?.call(InboxKind.extra, 0);
      return;
    }
    setState(() => _extrasLoading = true);
    try {
      final list = await _extraRepo.fetchRequests(status: 'Pending');
      if (!mounted) return;
      setState(() {
        _extras = list
          ..sort((a, b) => (a.expiresAt ?? DateTime(2100))
              .compareTo(b.expiresAt ?? DateTime(2100)));
        _extrasError = null;
      });
      widget.onCountChanged?.call(InboxKind.extra, _extras.length);
    } catch (e) {
      if (!mounted) return;
      setState(() => _extrasError =
          friendlyError(e, fallback: 'Could not load extra stop requests.'));
    } finally {
      if (mounted) setState(() => _extrasLoading = false);
    }
  }

  Future<void> _openExtra(ExtraCollectionRequest r) async {
    final decided = await SupervisorExtraCollectionReviewScreen.push(
        context, r.uniqueId,
        initial: r);
    if (!mounted) return;
    await _loadExtras();
    if (decided == true) _refreshBloc();
  }

  Future<void> _loadTickets() async {
    if (!_allowed(InboxKind.grievance)) {
      setState(() {
        _tickets = const [];
        _ticketsError = null;
        _ticketsLoading = false;
      });
      widget.onCountChanged?.call(InboxKind.grievance, 0);
      return;
    }
    setState(() {
      _ticketsLoading = true;
      _ticketsError = null;
    });
    try {
      final list = await _grievanceRepo.fetchTickets();
      _tickets = list
          .where((t) =>
              !_closedTicketCodes.contains((t.statusCode ?? '').toUpperCase()))
          .toList()
        ..sort((a, b) {
          if (a.isEscalated != b.isEscalated) return a.isEscalated ? -1 : 1;
          final ad = a.createdAt ?? DateTime(2000);
          final bd = b.createdAt ?? DateTime(2000);
          return ad.compareTo(bd); // oldest first
        });
    } catch (e) {
      _ticketsError = friendlyError(e, fallback: 'Could not load grievances.');
    }
    if (mounted) {
      setState(() => _ticketsLoading = false);
      if (_ticketsError == null) {
        widget.onCountChanged?.call(InboxKind.grievance, _tickets.length);
      }
    }
  }

  Future<void> _refresh() async {
    final bloc = context.read<SupervisorBloc>();
    await Future.wait([
      _loadTickets(),
      _loadExtras(),
      () async {
        final done = Completer<void>();
        bloc.add(SupervisorRefreshRequested(completer: done));
        await done.future
            .timeout(const Duration(seconds: 20), onTimeout: () {});
      }(),
    ]);
  }

  void _refreshBloc() =>
      context.read<SupervisorBloc>().add(const SupervisorRefreshRequested());

  // ---- openers -------------------------------------------------------------

  Future<void> _openRetrip(TripRetripRequest r) async {
    final decided = await SupervisorRetripReviewScreen.push(context, r);
    if (decided == true && mounted) _refreshBloc();
  }

  Future<void> _openBreakdown(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SupervisorBreakdownsScreen(breakdownId: id),
    ));
    if (mounted) _refreshBloc();
  }

  Future<void> _openDelay(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SupervisorDelayReviewScreen(reportId: id),
    ));
    if (mounted) _refreshBloc();
  }

  Future<void> _openApproval(SupervisorAssignment a) async {
    await SupervisorAssignmentDetailSheet.show(context, a);
    if (mounted) _refreshBloc();
  }

  Future<void> _openGrievances([GrievanceTicket? ticket]) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          SupervisorGrievanceScreen(initialTicketId: ticket?.uniqueId),
    ));
    if (mounted) _loadTickets();
  }

  Future<void> _openAllRetrips() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const SupervisorRetripRequestsScreen(),
    ));
    if (mounted) _refreshBloc();
  }

  Future<void> _openAllBreakdowns() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const SupervisorBreakdownsScreen(),
    ));
    if (mounted) _refreshBloc();
  }

  // ---- rows ----------------------------------------------------------------

  List<_InboxEntry> _entries(SupervisorState s) {
    final out = <_InboxEntry>[];
    for (final r in s.pendingRetripRequests) {
      final stops = r.pendingBinCount + r.pendingHouseholdCount;
      out.add(_InboxEntry(
        kind: InboxKind.retrip,
        title: 'Re-trip · ${_orDash(r.areaName)}',
        context: [
          if (r.vehicleNo.trim().isNotEmpty) r.vehicleNo,
          if (stops > 0) '$stops stop${stops == 1 ? '' : 's'} left',
          if (r.reason.trim().isNotEmpty) r.reason.trim(),
        ].join(' · '),
        meta: r.requestedByName.trim().isEmpty
            ? null
            : 'by ${r.requestedByName.trim()}',
        status: 'Pending',
        onTap: () => _openRetrip(r),
      ));
    }
    for (final r in _extras) {
      final left = r.remaining();
      out.add(_InboxEntry(
        kind: InboxKind.extra,
        title: 'Extra stops · ${_orDash(r.vehicleNo)}',
        context: [
          'All stops done',
          if (r.spareCapacityKg != null) '${r.spareCapacityKg} kg room',
          if (r.note.trim().isNotEmpty) r.note.trim(),
        ].join(' · '),
        meta: left == null ? null : '${left.inMinutes}m left',
        status: 'Pending',
        onTap: () => _openExtra(r),
      ));
    }
    for (final b in s.pendingBreakdowns) {
      out.add(_InboxEntry(
        kind: InboxKind.breakdown,
        title: 'Breakdown · ${_orDash(b.breakdownVehicleNo)}',
        context: [
          if (b.breakdownReason.trim().isNotEmpty) b.breakdownReason.trim(),
          if (b.breakdownLocation.trim().isNotEmpty) b.breakdownLocation.trim(),
        ].join(' · '),
        meta: _clock(b.breakdownTime),
        status: 'Pending',
        onTap: () => _openBreakdown(b.uniqueId),
      ));
    }
    for (final (a, alert) in SupervisorInboxCounts.delayAlerts(s)) {
      out.add(_InboxEntry(
        kind: InboxKind.delay,
        title: 'Delay · ${_area(a)}',
        context: [
          if (a.vehicleNo.trim().isNotEmpty) a.vehicleNo,
          if (alert.detail.trim().isNotEmpty) alert.detail.trim(),
        ].join(' · '),
        meta: alert.time,
        status: 'Reported',
        statusTone: SupervisorTone.waiting,
        onTap: () => _openDelay(alert.refId!),
      ));
    }
    for (final a in s.pendingReview) {
      out.add(_InboxEntry(
        kind: InboxKind.approval,
        title: 'Approve trip · ${_area(a)}',
        context: [
          if (a.tripCode.trim().isNotEmpty) a.tripCode,
          if (a.vehicleNo.trim().isNotEmpty) a.vehicleNo,
          if (a.driverName.trim().isNotEmpty) a.driverName,
        ].join(' · '),
        status: 'Pending',
        onTap: () => _openApproval(a),
      ));
    }
    for (final t in _tickets) {
      out.add(_InboxEntry(
        kind: InboxKind.grievance,
        title: '${t.ticketNo} · ${_orDash(t.title ?? t.categoryName)}',
        context: [
          if ((t.categoryName ?? '').trim().isNotEmpty) t.categoryName!,
          if ((t.locationText ?? '').trim().isNotEmpty) t.locationText!,
        ].join(' · '),
        meta: _age(t.createdAt),
        status: t.isEscalated ? 'Escalated' : (t.statusName ?? t.statusCode),
        onTap: () => _openGrievances(t),
      ));
    }
    // Show time-sensitive field decisions first. Keep source order inside
    // each priority (extra stops are already ordered by expiry).
    int priority(_InboxEntry entry) => switch (entry.kind) {
          InboxKind.breakdown => 0,
          InboxKind.extra => 1,
          InboxKind.grievance when entry.status == 'Escalated' => 2,
          InboxKind.retrip => 3,
          InboxKind.delay => 4,
          InboxKind.approval => 5,
          InboxKind.grievance => 6,
        };
    final originalOrder = {for (var i = 0; i < out.length; i++) out[i]: i};
    out.sort((a, b) {
      final byPriority = priority(a).compareTo(priority(b));
      return byPriority != 0
          ? byPriority
          : originalOrder[a]!.compareTo(originalOrder[b]!);
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: SupervisorTheme.background,
      child: BlocBuilder<SupervisorBloc, SupervisorState>(
        builder: (context, state) {
          final all = _entries(state).where((e) => _allowed(e.kind)).toList();
          final incomplete = state.status == SupervisorStatus.failure ||
              state.attentionError != null ||
              _extrasError != null ||
              _ticketsError != null;
          int count(InboxKind k) => all.where((e) => e.kind == k).length;
          final shown = _filter == null
              ? all
              : all.where((e) => e.kind == _filter).toList();

          return RefreshIndicator(
            color: SupervisorTheme.accent,
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  16, 12, 16, supervisorScrollBottomInset(context)),
              children: [
                _Header(
                  total: all.length,
                  incomplete: incomplete,
                  updatedAt: state.updatedAt,
                  refreshing:
                      state.refreshing || _ticketsLoading || _extrasLoading,
                  onRefresh: _refresh,
                ),
                const SizedBox(height: 12),
                SSegmented<InboxKind?>(
                  scrollable: true,
                  selected: _filter,
                  onChanged: (v) => setState(() => _filter = v),
                  segments: [
                    SSegment<InboxKind?>(null, 'All', count: all.length),
                    for (final k in InboxKind.values.where(_allowed))
                      SSegment<InboxKind?>(k, k.label, count: count(k)),
                  ],
                ),
                if (state.attentionError != null) ...[
                  const SizedBox(height: 12),
                  SBanner(
                    message: friendlyError(state.attentionError!,
                        fallback: 'Pull down to try again.'),
                    tone: SupervisorTone.waiting,
                    title: 'Some decisions could not be loaded',
                    actionLabel: 'Retry',
                    onAction: _refreshBloc,
                  ),
                ],
                if (_extrasError != null &&
                    (_filter == null || _filter == InboxKind.extra)) ...[
                  const SizedBox(height: 12),
                  SBanner(
                    title: 'Extra stops could not be loaded',
                    message: _extrasError!,
                    tone: SupervisorTone.problem,
                    actionLabel: 'Retry',
                    onAction: _loadExtras,
                  ),
                ],
                if (_ticketsError != null &&
                    (_filter == null || _filter == InboxKind.grievance)) ...[
                  const SizedBox(height: 12),
                  SBanner(
                    title: 'Grievances could not be loaded',
                    message: _ticketsError!,
                    tone: SupervisorTone.problem,
                    actionLabel: 'Retry',
                    onAction: _loadTickets,
                  ),
                ],
                const SizedBox(height: 14),
                if (shown.isEmpty)
                  _empty(state)
                else
                  for (final e in shown)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _InboxRow(entry: e),
                    ),
                const SizedBox(height: 10),
                _ViewAll(
                  filter: _filter,
                  onRetrips: _openAllRetrips,
                  onBreakdowns: _openAllBreakdowns,
                  onGrievances: _openGrievances,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _empty(SupervisorState state) {
    final loadingTickets =
        _ticketsLoading && (_filter == null || _filter == InboxKind.grievance);
    if (loadingTickets ||
        state.refreshing ||
        (_extrasLoading && (_filter == null || _filter == InboxKind.extra))) {
      return const SLoading();
    }
    if (state.status == SupervisorStatus.failure) {
      return SBanner(
          message:
              'Trips could not be loaded. Retry to check pending decisions.',
          actionLabel: 'Retry',
          onAction: _refreshBloc);
    }
    if (state.attentionError != null ||
        (_extrasError != null &&
            (_filter == null || _filter == InboxKind.extra)) ||
        (_ticketsError != null &&
            (_filter == null || _filter == InboxKind.grievance))) {
      return const SCard(
          child: Text('Inbox is incomplete. Retry the sections above.',
              style: SupervisorText.body));
    }
    if (!InboxKind.values.any(_allowed)) {
      return const SCard(
          child: Text('No Inbox sections are enabled for your account.',
              style: SupervisorText.body));
    }
    final what = _filter == null ? 'decisions' : _filter!.label.toLowerCase();
    return SCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: SupervisorTheme.successSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded,
                size: 30, color: SupervisorTheme.success),
          ),
          const SizedBox(height: 12),
          const Text('All clear', style: SupervisorText.heading),
          const SizedBox(height: 4),
          Text(
            'No $what waiting for you right now.',
            textAlign: TextAlign.center,
            style: SupervisorText.caption.copyWith(fontSize: 14),
          ),
        ],
      ),
    );
  }

  static String _orDash(String? s) {
    final t = s?.trim() ?? '';
    return t.isEmpty ? '—' : t;
  }

  static String _area(SupervisorAssignment a) {
    for (final v in [a.wardName, a.areaName, a.zoneName]) {
      if (v.trim().isNotEmpty) return v.trim();
    }
    return a.tripCode.trim().isEmpty ? 'Trip' : a.tripCode;
  }

  static String? _clock(String raw) {
    final d = DateTime.tryParse(raw);
    if (d != null) return DateFormat('HH:mm').format(d.toLocal());
    final t = raw.trim();
    return t.isEmpty ? null : t;
  }

  static String? _age(DateTime? at) {
    if (at == null) return null;
    final d = DateTime.now().difference(at.toLocal());
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours < 24) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }
}

class _InboxEntry {
  const _InboxEntry({
    required this.kind,
    required this.title,
    required this.context,
    required this.onTap,
    this.meta,
    this.status,
    this.statusTone,
  });

  final InboxKind kind;
  final String title;
  final String context;
  final String? meta;
  final String? status;
  final SupervisorTone? statusTone;
  final VoidCallback onTap;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.total,
    required this.incomplete,
    required this.updatedAt,
    required this.refreshing,
    required this.onRefresh,
  });

  final int total;
  final bool incomplete;
  final DateTime? updatedAt;
  final bool refreshing;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final sub = incomplete
        ? 'Some sections unavailable'
        : refreshing
            ? 'Checking decisions…'
            : total == 0
                ? 'Nothing waiting'
                : '$total decision${total == 1 ? '' : 's'} waiting';
    final updated = updatedAt == null
        ? ''
        : ' · Updated ${DateFormat('HH:mm').format(updatedAt!.toLocal())}';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Inbox', style: SupervisorText.title),
              const SizedBox(height: 2),
              Text('$sub$updated', style: SupervisorText.caption),
            ],
          ),
        ),
        SizedBox(
          width: SupervisorTheme.minTap,
          height: SupervisorTheme.minTap,
          child: refreshing
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: SupervisorTheme.accent),
                  ),
                )
              : IconButton(
                  tooltip: 'Refresh',
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded,
                      color: SupervisorTheme.strongText),
                ),
        ),
      ],
    );
  }
}

class _InboxRow extends StatelessWidget {
  const _InboxRow({required this.entry});

  final _InboxEntry entry;

  @override
  Widget build(BuildContext context) {
    final tone = entry.kind.tone;
    return SCard(
      onTap: entry.onTap,
      edgeColor: tone.color,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        children: [
          SIconSquare(
              icon: entry.kind.icon, color: tone.color, soft: tone.soft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: SupervisorText.label
                      .copyWith(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                if (entry.context.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.context,
                    style: SupervisorText.caption.copyWith(fontSize: 14),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (entry.status != null && entry.status!.trim().isNotEmpty)
                      entry.statusTone == null
                          ? SStatusPill(entry.status!)
                          : SPill(
                              label: entry.status!,
                              color: entry.statusTone!.color,
                              soft: entry.statusTone!.soft,
                            ),
                    if (entry.meta != null) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(entry.meta!, style: SupervisorText.caption),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              color: SupervisorTheme.faintText),
        ],
      ),
    );
  }
}

/// Links to the full lists (including already-decided items).
class _ViewAll extends StatelessWidget {
  const _ViewAll({
    required this.filter,
    required this.onRetrips,
    required this.onBreakdowns,
    required this.onGrievances,
  });

  final InboxKind? filter;
  final VoidCallback onRetrips;
  final VoidCallback onBreakdowns;
  final VoidCallback onGrievances;

  @override
  Widget build(BuildContext context) {
    final links = <(String, IconData, VoidCallback)>[
      if ((filter == null || filter == InboxKind.retrip) &&
          context.canDo('schedule-operations', 'retrip-requests',
              action: 'view'))
        ('All re-trip requests', InboxKind.retrip.icon, onRetrips),
      if ((filter == null || filter == InboxKind.breakdown) &&
          context.canDo('schedule-operations', 'vehicle-breakdowns',
              action: 'view'))
        ('All breakdown reports', InboxKind.breakdown.icon, onBreakdowns),
      if ((filter == null || filter == InboxKind.grievance) &&
          context.canDo('complaint-ticket', 'tickets', action: 'view'))
        ('All grievances', InboxKind.grievance.icon, onGrievances),
    ];
    if (links.isEmpty) return const SizedBox.shrink();
    return SCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < links.length; i++) ...[
            if (i > 0)
              const Divider(
                  height: 1, indent: 16, color: SupervisorTheme.hairline),
            InkWell(
              onTap: links[i].$3,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(links[i].$2,
                          size: 22, color: SupervisorTheme.mutedText),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(links[i].$1, style: SupervisorText.body),
                      ),
                      const Text('Including decided',
                          style: SupervisorText.caption),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded,
                          color: SupervisorTheme.faintText),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

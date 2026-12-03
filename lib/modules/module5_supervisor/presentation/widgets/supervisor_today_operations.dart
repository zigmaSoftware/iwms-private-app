import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_trip_map_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_card.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_detail_sheet.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_trip_actions_sheet.dart';

class SupervisorTodayOperations extends StatefulWidget {
  const SupervisorTodayOperations({
    super.key,
    required this.updatedAt,
    required this.onChanged,
    required this.assignments,
    this.onOpenTrips,
    this.repository,
  });

  final DateTime? updatedAt;
  final Future<void> Function() onChanged;
  final List<SupervisorAssignment> assignments;
  final VoidCallback? onOpenTrips;
  final SupervisorRepository? repository;

  @override
  State<SupervisorTodayOperations> createState() =>
      _SupervisorTodayOperationsState();
}

class _SupervisorTodayOperationsState extends State<SupervisorTodayOperations> {
  late final SupervisorRepository _repository;
  List<SupervisorPlanOption> _plans = const [];
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SupervisorRepository();
    _load();
  }

  @override
  void didUpdateWidget(covariant SupervisorTodayOperations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.updatedAt != oldWidget.updatedAt) _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final plans = await _repository.fetchTodayPlanOptions();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(error,
            fallback: 'Could not load today\'s Trip Plans.');
        _loading = false;
      });
    }
  }

  Future<void> _assignPlans() async {
    final eligible = _plans.where((plan) => plan.needsAssignment).toList();
    if (eligible.isEmpty) return;
    final selected = await SSheet.show<List<String>>(
      context,
      builder: (_) => _AssignPlansSheet(plans: eligible),
    );
    if (selected == null || selected.isEmpty || !mounted) return;
    await _submit(
      () => _repository.assignSelectedPlans(selected),
      'Today\'s trips are ready for the assigned teams.',
    );
  }

  Future<void> _declareNoCollection(SupervisorPlanOption plan) async {
    final decision = await SSheet.show<_NoCollectionDecision>(
      context,
      builder: (_) => _NoCollectionSheet(plan: plan),
    );
    if (decision == null || !mounted) return;
    await _submit(
      () => _repository.declareNoCollection(
        tripPlanIds: [plan.tripPlanId],
        reasonCode: decision.reasonCode,
        reasonText: decision.note,
      ),
      'Staff and affected customers have been informed.',
    );
  }

  Future<void> _restoreService(SupervisorPlanOption plan) async {
    final noticeId = plan.notice?.uniqueId;
    if (noticeId == null || noticeId.isEmpty) return;
    final confirmed = await SConfirmDialog.show(
      context,
      title: 'Restore today\'s collection?',
      message:
          '${plan.areaName} will return to Scheduled. Staff and affected customers will receive a correction.',
      confirmLabel: 'Restore service',
      cancelLabel: 'Keep suspended',
    );
    if (!confirmed || !mounted) return;
    await _submit(
      () => _repository.revokeNoCollection(noticeId,
          reason: 'Restored by supervisor'),
      'Collection was restored and affected users were informed.',
    );
  }

  Future<void> _submit(Future<void> Function() action, String success) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await action();
      await _load(silent: true);
      await widget.onChanged();
      if (!mounted) return;
      AppFlash.success(context, success);
    } catch (error) {
      if (!mounted) return;
      AppFlash.error(
          context,
          friendlyError(error,
              fallback: 'The operation could not be completed.'));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SSectionHeader(title: "Today's routes"),
          SCard(child: SLoading(padding: EdgeInsets.all(24))),
        ],
      );
    }
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SSectionHeader(title: "Today's routes"),
          SBanner(
            title: 'Today\'s routes unavailable',
            message: _error!,
            tone: SupervisorTone.problem,
            icon: Icons.cloud_off_outlined,
            actionLabel: 'Retry',
            onAction: () => _load(),
          ),
        ],
      );
    }
    if (_plans.isEmpty) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SSectionHeader(title: "Today's routes"),
          SCard(
            child: SEmpty(
              icon: Icons.event_busy_outlined,
              title: 'No Trip Plans under your supervision',
              message: 'Approved Trip Plans assigned to you will appear here.',
            ),
          ),
        ],
      );
    }

    final needs = _plans.where((plan) => plan.needsAssignment).length;
    final now = DateTime.now();
    final rows = [
      for (final plan in _plans) (plan: plan, assignment: _assignmentFor(plan)),
    ];
    // Finished and suspended routes sink to the bottom; everything that may
    // still need the supervisor stays on top in the server's order.
    int rank(
            ({
              SupervisorPlanOption plan,
              SupervisorAssignment? assignment
            }) r) =>
        r.plan.noCollection
            ? 2
            : r.assignment?.isCompleted == true
                ? 1
                : 0;
    final ordered = [...rows]..sort((a, b) => rank(a).compareTo(rank(b)));
    final attention = rows.where((r) {
      if (r.plan.noCollection) return false;
      final a = r.assignment;
      if (a == null) return r.plan.needsAssignment || r.plan.state == 'BLOCKED';
      return a
          .alerts(now)
          .any((alert) => alert.severity != TripAlertSeverity.info);
    }).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SupervisorRoutesSummary(
            routes: _plans.length, needsAttention: attention),
        if (needs > 1) ...[
          SPrimaryButton(
            label: 'Assign today\'s trips ($needs)',
            icon: Icons.playlist_add_check_rounded,
            expand: true,
            busy: _submitting,
            onPressed: _submitting ? null : _assignPlans,
          ),
          const SizedBox(height: 12),
        ],
        for (final (i, r) in ordered.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          _card(r.plan, r.assignment, now),
        ],
      ],
    );
  }

  /// Today's live trip for [plan]. A plan can hold several trips in a day (a
  /// cancelled run, a Re-Trip continuation), so prefer the one in progress,
  /// then scheduled, then completed — newest first — over whichever single
  /// id the plan list happened to report.
  SupervisorAssignment? _assignmentFor(SupervisorPlanOption plan) {
    if (plan.noCollection) return null;
    final now = DateTime.now();
    bool today(SupervisorAssignment a) =>
        a.tripDate != null &&
        a.tripDate!.year == now.year &&
        a.tripDate!.month == now.month &&
        a.tripDate!.day == now.day;
    int rank(SupervisorAssignment a) => a.isInProgress
        ? 0
        : a.isScheduled
            ? 1
            : a.isCompleted
                ? 2
                : 3;
    final candidates = widget.assignments
        .where((a) =>
            plan.tripPlanId.isNotEmpty &&
            a.tripPlanId == plan.tripPlanId &&
            today(a) &&
            !a.isCancelled)
        .toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : b.tripCount.compareTo(a.tripCount);
      });
    if (candidates.isNotEmpty) return candidates.first;
    for (final a in widget.assignments) {
      if (a.uniqueId == plan.assignmentId) return a;
    }
    return null;
  }

  Widget _card(SupervisorPlanOption plan, SupervisorAssignment? assignment,
      DateTime now) {
    if (assignment == null) {
      return SupervisorPlanCard(
        plan: plan,
        enabled: !_submitting,
        onAssign: () => _assignSinglePlan(plan),
        onNoCollection: () => _declareNoCollection(plan),
        onRestoreService: () => _restoreService(plan),
      );
    }
    final a = assignment;
    return SupervisorAssignmentCard(
      assignment: a,
      serverNow: now,
      onTap: () => SupervisorAssignmentDetailSheet.show(context, a),
      onNavigate: a.isInProgress
          ? () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => SupervisorTripMapScreen(
                  assignmentId: a.uniqueId,
                  title: a.areaName,
                  driverName: a.driverName,
                  vehicleNo: a.vehicleNo,
                  tripDate: a.tripDate)))
          : null,
      onActions: () async {
        final changed = await SupervisorTripActionsSheet.show(context,
            assignmentId: a.uniqueId, assignment: a);
        if (changed == true && mounted) await widget.onChanged();
      },
      onAlertHandled: () => widget.onChanged(),
      onNoCollection: plan.canDeclareNoCollection && !_submitting
          ? () => _declareNoCollection(plan)
          : null,
    );
  }

  Future<void> _assignSinglePlan(SupervisorPlanOption plan) => _submit(
        () => _repository.assignSelectedPlans([plan.tripPlanId]),
        'Today\'s trip is ready for the assigned team.',
      );
}

class _AssignPlansSheet extends StatefulWidget {
  const _AssignPlansSheet({required this.plans});
  final List<SupervisorPlanOption> plans;

  @override
  State<_AssignPlansSheet> createState() => _AssignPlansSheetState();
}

class _AssignPlansSheetState extends State<_AssignPlansSheet> {
  late final Set<String> _selected =
      widget.plans.map((plan) => plan.tripPlanId).toSet();

  @override
  Widget build(BuildContext context) {
    final all = _selected.length == widget.plans.length;
    return SSheet(
      title: 'Assign today\'s trips',
      subtitle: 'Only approved routes scheduled for today are shown.',
      headerTrailing: STextButton(
        label: all ? 'Clear' : 'Select all',
        onPressed: () => setState(() => all
            ? _selected.clear()
            : _selected
                .addAll(widget.plans.map((plan) => plan.tripPlanId))),
      ),
      actions: SPrimaryButton(
        label: _selected.isEmpty
            ? 'Select trips to assign'
            : 'Assign ${_selected.length} ${_selected.length == 1 ? 'trip' : 'trips'}',
        icon: Icons.playlist_add_check_rounded,
        expand: true,
        onPressed: _selected.isEmpty
            ? null
            : () => Navigator.pop(context, _selected.toList()),
      ),
      child: Column(
        children: [
          for (final plan in widget.plans)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _PlanCheckRow(
                plan: plan,
                checked: _selected.contains(plan.tripPlanId),
                onChanged: (v) => setState(() => v
                    ? _selected.add(plan.tripPlanId)
                    : _selected.remove(plan.tripPlanId)),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlanCheckRow extends StatelessWidget {
  const _PlanCheckRow({
    required this.plan,
    required this.checked,
    required this.onChanged,
  });

  final SupervisorPlanOption plan;
  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final time = plan.scheduledTime.length > 5
        ? plan.scheduledTime.substring(0, 5)
        : plan.scheduledTime;
    return SCard(
      onTap: () => onChanged(!checked),
      padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
      borderColor: checked ? SupervisorTheme.accent : null,
      color: checked ? SupervisorTheme.accentSoft : null,
      child: Row(
        children: [
          Checkbox(
            value: checked,
            onChanged: (v) => onChanged(v ?? false),
            activeColor: SupervisorTheme.accent,
            materialTapTargetSize: MaterialTapTargetSize.padded,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(plan.areaName,
                    style: SupervisorText.label
                        .copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  [plan.collectionLabel, if (time.isNotEmpty) time]
                      .join(' · '),
                  style: SupervisorText.caption.copyWith(fontSize: 14),
                ),
              ],
            ),
          ),
          if (plan.vehicleNo.isNotEmpty &&
              plan.vehicleNo != 'Vehicle not assigned')
            SPlateChip(plan.vehicleNo),
        ],
      ),
    );
  }
}

class _NoCollectionDecision {
  const _NoCollectionDecision(this.reasonCode, this.note);
  final String reasonCode;
  final String note;
}

class _NoCollectionSheet extends StatefulWidget {
  const _NoCollectionSheet({required this.plan});
  final SupervisorPlanOption plan;

  @override
  State<_NoCollectionSheet> createState() => _NoCollectionSheetState();
}

class _NoCollectionSheetState extends State<_NoCollectionSheet> {
  static const _reasons = <String, (String, IconData)>{
    'WEATHER': ('Severe weather', Icons.thunderstorm_rounded),
    'FLOOD': ('Flooding', Icons.flood_rounded),
    'HOLIDAY': ('Public holiday', Icons.celebration_rounded),
    'STAFF_UNAVAILABLE': ('Staff unavailable', Icons.person_off_rounded),
    'VEHICLE_TECHNICAL': ('Vehicle or technical issue', Icons.build_rounded),
    'SAFETY': ('Safety issue', Icons.health_and_safety_rounded),
    'OTHER': ('Other', Icons.more_horiz_rounded),
  };
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _valid =>
      _reason != null && !(_reason == 'OTHER' && _note.text.trim().isEmpty);

  @override
  Widget build(BuildContext context) {
    return SSheet(
      title: 'No collection today',
      subtitle: '${widget.plan.areaName} · ${widget.plan.collectionLabel}',
      actions: SPrimaryButton(
        label: 'Confirm and notify',
        icon: Icons.campaign_outlined,
        color: SupervisorTheme.danger,
        expand: true,
        onPressed: !_valid
            ? null
            : () => Navigator.pop(
                context, _NoCollectionDecision(_reason!, _note.text.trim())),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Reason', style: SupervisorText.label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in _reasons.entries)
                SToggleChip(
                  label: e.value.$1,
                  icon: e.value.$2,
                  selected: _reason == e.key,
                  onTap: () => setState(() => _reason = e.key),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            onChanged: (_) => setState(() {}),
            maxLength: 500,
            maxLines: 3,
            style: SupervisorTheme.inputTextStyle,
            decoration: SupervisorTheme.inputDecoration(
              _reason == 'OTHER' ? 'Explanation (required)' : 'Additional note (optional)',
            ),
          ),
          const SizedBox(height: 4),
          const SBanner(
            tone: SupervisorTone.running,
            icon: Icons.notifications_active_outlined,
            message:
                'The assigned team and affected customers will be notified. This route cannot be started today unless the notice is revoked.',
          ),
        ],
      ),
    );
  }
}

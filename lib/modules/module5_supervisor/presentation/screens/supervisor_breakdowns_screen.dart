import 'package:flutter/material.dart';

import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/models/vehicle_breakdown_models.dart';
import 'package:iwms_private_app/data/repositories/vehicle_breakdown_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_photo_viewer.dart';

/// Vehicle breakdown reports awaiting (or already given) this supervisor's
/// decision. Status filter on top; each card shows a Reported → Approved →
/// Repaired stepper, the reason and location, photos, original and
/// replacement crew, and the action for its stage.
class SupervisorBreakdownsScreen extends StatefulWidget {
  const SupervisorBreakdownsScreen({super.key, this.breakdownId});

  /// Show only this report — used when a trip card's alert opens the exact
  /// breakdown to review.
  final String? breakdownId;

  @override
  State<SupervisorBreakdownsScreen> createState() =>
      _SupervisorBreakdownsScreenState();
}

enum _BdFilter { pending, outOfService, repaired, rejected, all }

class _SupervisorBreakdownsScreenState
    extends State<SupervisorBreakdownsScreen> {
  final VehicleBreakdownRepository _repo = VehicleBreakdownRepository();

  bool _loading = true;
  String? _error;
  List<VehicleBreakdownReport> _reports = const [];
  final Set<String> _busyIds = {};
  _BdFilter _filter = _BdFilter.pending;

  @override
  void initState() {
    super.initState();
    if (widget.breakdownId != null) _filter = _BdFilter.all;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await _repo.fetchBreakdowns(mine: true);
      final id = widget.breakdownId;
      final reports =
          id == null ? all : all.where((r) => r.uniqueId == id).toList();
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            friendlyError(e, fallback: 'Could not load breakdown reports.');
        _loading = false;
      });
    }
  }

  Future<void> _openReplacementPlan(VehicleBreakdownReport r) async {
    final result = await SSheet.show<bool>(
      context,
      builder: (_) => _ReplacementPlanSheet(report: r, repo: _repo),
    );
    if (result == true) await _load();
  }

  Future<void> _reject(VehicleBreakdownReport r) async {
    final remarks = await SReasonDialog.show(
      context,
      title: 'Reject this breakdown?',
      message:
          'The driver is told the report was not accepted and the trip stays on this vehicle.',
      label: 'Reason',
      hint: 'Why is it rejected?',
      confirmLabel: 'Reject',
      required: true,
      destructive: true,
    );
    if (remarks == null || !mounted) return;
    setState(() => _busyIds.add(r.uniqueId));
    try {
      await _repo.reject(r.uniqueId, rejectionRemarks: remarks);
      if (!mounted) return;
      AppFlash.success(context, 'Breakdown rejected.');
      setState(() => _busyIds.remove(r.uniqueId));
      await _load();
    } catch (e) {
      if (!mounted) return;
      AppFlash.error(
          context, friendlyError(e, fallback: 'Could not reject the report.'));
      setState(() => _busyIds.remove(r.uniqueId));
    }
  }

  Future<void> _markRepaired(VehicleBreakdownReport r) async {
    final remarks = await SReasonDialog.show(
      context,
      title: 'Mark vehicle repaired?',
      message:
          '${r.breakdownVehicleNo.isEmpty ? 'The vehicle' : r.breakdownVehicleNo} '
          'goes back to active and its trips can start again.',
      label: 'Repair remarks',
      hint: 'What was fixed?',
      confirmLabel: 'Mark repaired',
      required: false,
    );
    if (remarks == null || !mounted) return;
    setState(() => _busyIds.add(r.uniqueId));
    try {
      await _repo.markRepaired(r.uniqueId, repairRemarks: remarks);
      if (!mounted) return;
      AppFlash.success(context, 'Vehicle marked repaired — back in service.');
      setState(() => _busyIds.remove(r.uniqueId));
      await _load();
    } catch (e) {
      if (!mounted) return;
      AppFlash.error(context,
          friendlyError(e, fallback: 'Could not mark the vehicle repaired.'));
      setState(() => _busyIds.remove(r.uniqueId));
    }
  }

  bool _matches(VehicleBreakdownReport r, _BdFilter f) => switch (f) {
        _BdFilter.pending => r.isPending,
        _BdFilter.outOfService => !r.isPending && r.canMarkRepaired,
        _BdFilter.repaired => r.isRepaired,
        _BdFilter.rejected => r.approvalStatus.toUpperCase() == 'REJECTED',
        _BdFilter.all => true,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(
        context,
        title: widget.breakdownId == null ? 'Breakdowns' : 'Vehicle breakdown',
        subtitle: widget.breakdownId == null
            ? 'Vehicle breakdowns reported by your drivers'
            : null,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const SLoading();
    if (_error != null) {
      return Center(child: SEmpty.error(message: _error!, onAction: _load));
    }
    final shown = _reports.where((r) => _matches(r, _filter)).toList();
    return RefreshIndicator(
      color: SupervisorTheme.accent,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          if (widget.breakdownId == null) ...[
            SFilterChips<_BdFilter>(
              selected: _filter,
              onChanged: (f) => setState(() => _filter = f),
              segments: [
                for (final (f, label) in const [
                  (_BdFilter.pending, 'To approve'),
                  (_BdFilter.outOfService, 'Out of service'),
                  (_BdFilter.repaired, 'Repaired'),
                  (_BdFilter.rejected, 'Rejected'),
                  (_BdFilter.all, 'All'),
                ])
                  SSegment(f, label,
                      count: _reports.where((r) => _matches(r, f)).length),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (shown.isEmpty)
            SCard(
              child: SEmpty(
                icon: Icons.car_repair_rounded,
                tone: _filter == _BdFilter.pending ? SupervisorTone.done : null,
                title: _filter == _BdFilter.pending
                    ? 'No breakdowns waiting'
                    : 'No breakdown reports here',
              ),
            )
          else
            for (final r in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _BreakdownCard(
                  report: r,
                  busy: _busyIds.contains(r.uniqueId),
                  onArrangeReplacement: () => _openReplacementPlan(r),
                  onReject: () => _reject(r),
                  onMarkRepaired: () => _markRepaired(r),
                ),
              ),
        ],
      ),
    );
  }
}

class _BreakdownCard extends StatelessWidget {
  const _BreakdownCard({
    required this.report,
    required this.busy,
    required this.onArrangeReplacement,
    required this.onReject,
    required this.onMarkRepaired,
  });

  final VehicleBreakdownReport report;
  final bool busy;
  final VoidCallback onArrangeReplacement;
  final VoidCallback onReject;
  final VoidCallback onMarkRepaired;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final rejected = r.approvalStatus.toUpperCase() == 'REJECTED';
    final tone = r.isPending
        ? SupervisorTone.problem
        : rejected
            ? SupervisorTone.neutral
            : r.isRepaired
                ? SupervisorTone.done
                : SupervisorTone.waiting;
    final step = r.isRepaired ? 2 : (r.isPending || rejected ? 0 : 1);
    return SCard(
      edgeColor: tone.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (r.breakdownVehicleNo.isNotEmpty)
                SPlateChip(r.breakdownVehicleNo)
              else
                const Text('Vehicle breakdown', style: SupervisorText.heading),
              const Spacer(),
              SStatusPill(r.approvalStatus),
            ],
          ),
          const SizedBox(height: 12),
          if (!rejected) _Stepper(step: step),
          if (!rejected) const SizedBox(height: 12),
          Text(
              r.breakdownReason.isEmpty ? 'No reason given' : r.breakdownReason,
              style: SupervisorText.label
                  .copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
          if (r.breakdownLocation.isNotEmpty || r.breakdownTime.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              [r.breakdownLocation, r.breakdownTime]
                  .where((v) => v.trim().isNotEmpty)
                  .join(' · '),
              style: SupervisorText.caption.copyWith(fontSize: 14),
            ),
          ],
          const SizedBox(height: 10),
          SKeyValueRow(
            icon: Icons.groups_outlined,
            label: 'Original crew',
            value: [r.originalDriverName, r.originalOperatorName]
                .where((v) => v.trim().isNotEmpty)
                .join(' / '),
          ),
          if (r.replacementVehicleNo.isNotEmpty ||
              r.replacementDriverName.isNotEmpty)
            SKeyValueRow(
              icon: Icons.swap_horiz_rounded,
              label: 'Replacement',
              valueColor: SupervisorTheme.info,
              value: [
                r.replacementVehicleNo,
                [r.replacementDriverName, r.replacementOperatorName]
                    .where((v) => v.trim().isNotEmpty)
                    .join(' / '),
              ].where((v) => v.trim().isNotEmpty).join(' — '),
            ),
          if (r.photoUrls.isNotEmpty) ...[
            const SizedBox(height: 8),
            SupervisorPhotoStrip(urls: r.photoUrls),
          ],
          if (r.isPending) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: SSecondaryButton(
                    label: 'Reject',
                    color: SupervisorTheme.danger,
                    expand: true,
                    onPressed: busy ? null : onReject,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SPrimaryButton(
                    label: 'Arrange replacement',
                    icon: Icons.swap_horiz_rounded,
                    expand: true,
                    busy: busy,
                    onPressed: busy ? null : onArrangeReplacement,
                  ),
                ),
              ],
            ),
          ] else if (r.canMarkRepaired) ...[
            const SizedBox(height: 12),
            const SBanner(
              tone: SupervisorTone.waiting,
              message: 'Vehicle is out of service until marked repaired.',
            ),
            const SizedBox(height: 10),
            SPrimaryButton(
              label: 'Mark repaired',
              icon: Icons.build_circle_outlined,
              color: SupervisorTheme.success,
              expand: true,
              busy: busy,
              onPressed: busy ? null : onMarkRepaired,
            ),
          ] else if (r.isRepaired) ...[
            const SizedBox(height: 8),
            Text(
              [
                'Repaired',
                if (r.repairedByName.isNotEmpty) 'by ${r.repairedByName}',
                if (r.repairRemarks.isNotEmpty) '— ${r.repairRemarks}',
              ].join(' '),
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: SupervisorTheme.success),
            ),
          ] else if (r.rejectionRemarks.isNotEmpty) ...[
            const SizedBox(height: 8),
            SBanner(
              tone: SupervisorTone.neutral,
              title: 'Rejection reason',
              message: r.rejectionRemarks,
            ),
          ],
        ],
      ),
    );
  }
}

/// Reported → Approved → Repaired.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    const labels = ['Reported', 'Replacement', 'Repaired'];
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(bottom: 18),
                color: i <= step
                    ? SupervisorTheme.success
                    : SupervisorTheme.hairline,
              ),
            ),
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: i < step
                      ? SupervisorTheme.success
                      : i == step
                          ? SupervisorTheme.surface
                          : SupervisorTheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: i <= step
                        ? SupervisorTheme.success
                        : SupervisorTheme.inputLine,
                    width: 2,
                  ),
                ),
                child: i < step
                    ? const Icon(Icons.check_rounded,
                        size: 16, color: Colors.white)
                    : null,
              ),
              const SizedBox(height: 4),
              Text(labels[i],
                  style: SupervisorText.caption.copyWith(
                      color: i <= step
                          ? SupervisorTheme.strongText
                          : SupervisorTheme.faintText,
                      fontWeight:
                          i == step ? FontWeight.w700 : FontWeight.w500)),
            ],
          ),
        ],
      ],
    );
  }
}

/// Drawer opened from "Arrange replacement" — the supervisor picks the
/// replacement vehicle/driver/operator here and approves in one step.
class _ReplacementPlanSheet extends StatefulWidget {
  const _ReplacementPlanSheet({required this.report, required this.repo});

  final VehicleBreakdownReport report;
  final VehicleBreakdownRepository repo;

  @override
  State<_ReplacementPlanSheet> createState() => _ReplacementPlanSheetState();
}

class _ReplacementPlanSheetState extends State<_ReplacementPlanSheet> {
  /// Dropdown value meaning "send no id": the crew carries on unchanged
  /// (the original crew, or the one the driver picked when reporting).
  static const String _keepCrew = '';

  final _remarksController = TextEditingController();

  bool _loadingOptions = true;
  String? _loadError;
  bool _saving = false;
  String? _saveError;

  List<VehicleBreakdownOption> _vehicles = const [];
  List<VehicleBreakdownOption> _drivers = const [];
  List<VehicleBreakdownOption> _operators = const [];

  String? _replacementVehicleId;
  String _replacementDriverId = _keepCrew;
  String _replacementOperatorId = _keepCrew;

  // Bins carried to the replacement trip; every pending bin starts ticked.
  late final Set<String> _selectedStops =
      widget.report.pendingBins.map((s) => s.uniqueId).toSet();

  // What else moves to the chosen replacement — loaded per vehicle.
  bool _loadingPreview = false;
  String? _previewError;
  bool _previewUnavailable = false;
  BreakdownVerifyPreview? _preview;
  final Set<String> _moveTripIds = {};
  final Set<String> _substitutePlanIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _remarksController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loadingOptions = true;
      _loadError = null;
    });
    try {
      final today = DateTime.now();
      final results = await Future.wait([
        widget.repo.fetchAvailableVehicles(today),
        widget.repo.fetchAvailableStaff(
          today,
          VehicleBreakdownRepository.driverRole,
          breakdownId: widget.report.uniqueId,
        ),
        widget.repo.fetchAvailableStaff(
          today,
          VehicleBreakdownRepository.operatorRole,
          breakdownId: widget.report.uniqueId,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _vehicles = results[0];
        _drivers = results[1];
        _operators = results[2];
        _loadingOptions = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = friendlyError(e,
            fallback: 'Could not load free vehicles and staff.');
        _loadingOptions = false;
      });
    }
  }

  Future<void> _selectVehicle(String? id) async {
    setState(() {
      _replacementVehicleId = id;
      _preview = null;
      _previewError = null;
      _previewUnavailable = false;
      _moveTripIds.clear();
      _substitutePlanIds.clear();
    });
    if (id == null) return;
    setState(() => _loadingPreview = true);
    try {
      final preview = await widget.repo.fetchVerifyPreview(
        widget.report.uniqueId,
        replacementVehicleId: id,
      );
      // A slower answer for a vehicle the supervisor already moved off.
      if (!mounted || _replacementVehicleId != id) return;
      setState(() {
        _preview = preview;
        _moveTripIds.addAll(preview.upcomingTrips
            .where((t) => t.defaultMove)
            .map((t) => t.uniqueId));
        _substitutePlanIds.addAll(preview.plans
            .where((p) => p.defaultSubstitute)
            .map((p) => p.tripPlanId));
        _loadingPreview = false;
      });
    } on VehicleBreakdownPreviewUnavailable {
      if (!mounted || _replacementVehicleId != id) return;
      setState(() {
        _previewUnavailable = true;
        _loadingPreview = false;
      });
    } catch (e) {
      if (!mounted || _replacementVehicleId != id) return;
      setState(() {
        _previewError = friendlyError(e,
            fallback: 'Could not load the vehicle\'s other trips.');
        _loadingPreview = false;
      });
    }
  }

  bool get _canSave =>
      !_saving && !_loadingPreview && _replacementVehicleId != null;

  Future<void> _submit() async {
    if (!_canSave) return;
    final bins = widget.report.pendingBins;
    if (bins.isNotEmpty &&
        _selectedStops.isEmpty &&
        widget.report.pendingHouseholdCount == 0) {
      setState(() =>
          _saveError = 'Select at least one collection point to carry over.');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final preview = _preview;
    try {
      final skipped = await widget.repo.approve(
        widget.report.uniqueId,
        remarks: _remarksController.text.trim(),
        replacementVehicleId: _replacementVehicleId!,
        replacementDriverId:
            _replacementDriverId == _keepCrew ? null : _replacementDriverId,
        replacementOperatorId:
            _replacementOperatorId == _keepCrew ? null : _replacementOperatorId,
        // Omitted = every pending bin, so only send a narrowed selection.
        collectionPointIds: _selectedStops.length == bins.length
            ? null
            : _selectedStops.toList(),
        // Without a preview the supervisor saw no choices: leave both to the
        // backend defaults rather than sending empty lists.
        moveAssignmentIds: preview == null ? null : _moveTripIds.toList(),
        substitutePlanIds: preview == null ? null : _substitutePlanIds.toList(),
      );
      if (!mounted) return;
      final navigator = Navigator.of(context);
      final host = navigator.context;
      if (skipped.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: SupervisorTheme.surface,
            shape: const RoundedRectangleBorder(
                borderRadius: SupervisorTheme.cardRadius),
            title: const Text('Approved — some trips were not moved',
                style: SupervisorText.heading),
            content: Text(
              '${skipped.join('\n')}\n\nThey stay on the broken vehicle. '
              'Use "Change vehicle" on those trips.',
              style: SupervisorText.body,
            ),
            actions: [
              STextButton(
                label: 'OK',
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          ),
        );
      }
      navigator.pop(true);
      if (skipped.isEmpty && host.mounted) {
        AppFlash.success(host, 'Breakdown approved — vehicle replaced.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError =
            friendlyError(e, fallback: 'Could not approve the breakdown.');
        _saving = false;
      });
    }
  }

  InputDecoration _fieldDecoration(String label) {
    final border = OutlineInputBorder(
      borderRadius: SupervisorTheme.controlRadius,
      borderSide: const BorderSide(color: SupervisorTheme.inputLine),
    );
    return InputDecoration(
      labelText: label,
      labelStyle:
          SupervisorText.label.copyWith(color: SupervisorTheme.mutedText),
      filled: true,
      fillColor: SupervisorTheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: SupervisorTheme.controlRadius,
        borderSide: const BorderSide(color: SupervisorTheme.accent, width: 1.6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    return SSheet(
      title: 'Arrange replacement',
      subtitle: r.breakdownVehicleNo.isEmpty
          ? 'Pick a vehicle and crew, then approve'
          : 'Broken down: ${r.breakdownVehicleNo}',
      actions: _loadingOptions || _loadError != null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_saveError != null) ...[
                  SBanner(tone: SupervisorTone.problem, message: _saveError!),
                  const SizedBox(height: 10),
                ],
                SPrimaryButton(
                  label: _replacementVehicleId == null
                      ? 'Pick a replacement vehicle'
                      : 'Approve & assign replacement',
                  icon: Icons.check_rounded,
                  color: SupervisorTheme.success,
                  expand: true,
                  busy: _saving,
                  onPressed: _canSave ? _submit : null,
                ),
              ],
            ),
      child: _body(),
    );
  }

  String get _currentCrewLabel {
    final r = widget.report;
    final reported = r.replacementDriverName.isNotEmpty ||
        r.replacementOperatorName.isNotEmpty;
    return reported ? 'As reported' : 'Same crew';
  }

  List<DropdownMenuItem<String>> _crewItems(
      List<VehicleBreakdownOption> staff, String currentName) {
    return [
      DropdownMenuItem(
        value: _keepCrew,
        child: Text(
          currentName.isEmpty
              ? _currentCrewLabel
              : '$_currentCrewLabel ($currentName)',
        ),
      ),
      for (final s in staff)
        DropdownMenuItem(
          value: s.uniqueId,
          child: Text(s.label),
        ),
    ];
  }

  Widget _body() {
    if (_loadingOptions) return const SLoading();
    if (_loadError != null) {
      return SEmpty.error(message: _loadError!, onAction: _load);
    }

    final r = widget.report;
    final driverName = r.replacementDriverName.isNotEmpty
        ? r.replacementDriverName
        : r.originalDriverName;
    final operatorName = r.replacementOperatorName.isNotEmpty
        ? r.replacementOperatorName
        : r.originalOperatorName;
    var step = 0;
    final hasStops = r.pendingBins.isNotEmpty || r.pendingHouseholdCount > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepHeader(
          number: ++step,
          title: 'Replacement vehicle',
          subtitle: 'Free vehicles today',
          done: _replacementVehicleId != null,
        ),
        if (_vehicles.isEmpty)
          const SBanner(
            tone: SupervisorTone.problem,
            message: 'No vehicle is free today.',
          )
        else
          for (final v in _vehicles)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _RadioCard(
                selected: _replacementVehicleId == v.uniqueId,
                label: v.label,
                icon: Icons.local_shipping_outlined,
                onTap: _saving ? null : () => _selectVehicle(v.uniqueId),
              ),
            ),
        _StepHeader(
          number: ++step,
          title: 'Crew',
          subtitle: 'Keep the current crew or pick someone free',
          done: true,
        ),
        DropdownButtonFormField<String>(
          initialValue: _replacementDriverId,
          isExpanded: true,
          itemHeight: null,
          dropdownColor: SupervisorTheme.surface,
          style: SupervisorText.body,
          decoration: _fieldDecoration('Driver'),
          items: _crewItems(_drivers, driverName),
          onChanged: _saving
              ? null
              : (v) => setState(() => _replacementDriverId = v ?? _keepCrew),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _replacementOperatorId,
          isExpanded: true,
          itemHeight: null,
          dropdownColor: SupervisorTheme.surface,
          style: SupervisorText.body,
          decoration: _fieldDecoration('Operator'),
          items: _crewItems(_operators, operatorName),
          onChanged: _saving
              ? null
              : (v) => setState(() => _replacementOperatorId = v ?? _keepCrew),
        ),
        if (hasStops) ..._stopsSection(++step),
        ..._previewSections(() => ++step),
        _StepHeader(
          number: ++step,
          title: 'Review',
          done: _replacementVehicleId != null,
        ),
        SCard(
          color: SupervisorTheme.surfaceMuted,
          child: Column(
            children: [
              SKeyValueRow(
                icon: Icons.car_crash_outlined,
                label: 'Broken vehicle',
                value:
                    r.breakdownVehicleNo.isEmpty ? '—' : r.breakdownVehicleNo,
              ),
              SKeyValueRow(
                icon: Icons.local_shipping_outlined,
                label: 'Replacement',
                valueColor: _replacementVehicleId == null
                    ? SupervisorTheme.faintText
                    : SupervisorTheme.success,
                value: _vehicles
                        .where((v) => v.uniqueId == _replacementVehicleId)
                        .map((v) => v.label)
                        .firstOrNull ??
                    'Not chosen',
              ),
              if (r.pendingBins.isNotEmpty)
                SKeyValueRow(
                  icon: Icons.delete_outline_rounded,
                  label: 'Points carried',
                  value: '${_selectedStops.length} of ${r.pendingBins.length}',
                ),
              if (r.pendingHouseholdCount > 0)
                SKeyValueRow(
                  icon: Icons.home_outlined,
                  label: 'Households carried',
                  value: '${r.pendingHouseholdCount}',
                ),
              if (_preview != null && _preview!.upcomingTrips.isNotEmpty)
                SKeyValueRow(
                  icon: Icons.route_outlined,
                  label: 'Other trips moved',
                  value:
                      '${_moveTripIds.length} of ${_preview!.upcomingTrips.length}',
                ),
              if (_preview != null && _preview!.plans.isNotEmpty)
                SKeyValueRow(
                  icon: Icons.event_repeat_rounded,
                  label: 'Plans substituted',
                  value:
                      '${_substitutePlanIds.length} of ${_preview!.plans.length}',
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _remarksController,
          enabled: !_saving,
          style: SupervisorText.body,
          decoration: _fieldDecoration('Remarks (optional)'),
        ),
      ],
    );
  }

  Widget _checkRow({
    required bool checked,
    required ValueChanged<bool> onChanged,
    required String title,
    String? subtitle,
    String? warning,
  }) {
    return InkWell(
      borderRadius: SupervisorTheme.controlRadius,
      onTap: _saving ? null : () => onChanged(!checked),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: checked,
              activeColor: SupervisorTheme.accent,
              onChanged: _saving ? null : (v) => onChanged(v ?? false),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: SupervisorText.label.copyWith(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Text(subtitle, style: SupervisorText.caption),
                    if (warning != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              size: 16, color: SupervisorTheme.warning),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(warning,
                                style: SupervisorText.caption.copyWith(
                                    color: SupervisorTheme.warning,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _stopsSection(int number) {
    final r = widget.report;
    final all = _selectedStops.length == r.pendingBins.length;
    return [
      _StepHeader(
        number: number,
        title: 'Stops to carry',
        subtitle: [
          if (r.pendingBins.isNotEmpty)
            '${_selectedStops.length} of ${r.pendingBins.length} points ticked — they move to the replacement trip.',
          if (r.pendingHouseholdCount > 0)
            '${r.pendingHouseholdCount} household stop(s) always move.',
        ].join(' '),
        done: _selectedStops.isNotEmpty || r.pendingBins.isEmpty,
        trailing: r.pendingBins.length > 1
            ? STextButton(
                label: all ? 'Clear' : 'Select all',
                onPressed: _saving
                    ? null
                    : () => setState(() => all
                        ? _selectedStops.clear()
                        : _selectedStops
                            .addAll(r.pendingBins.map((s) => s.uniqueId))),
              )
            : null,
      ),
      for (final stop in r.pendingBins)
        _checkRow(
          checked: _selectedStops.contains(stop.uniqueId),
          onChanged: (on) => setState(() => on
              ? _selectedStops.add(stop.uniqueId)
              : _selectedStops.remove(stop.uniqueId)),
          title: stop.name,
          subtitle: stop.status,
        ),
    ];
  }

  List<Widget> _previewSections(int Function() nextStep) {
    if (_replacementVehicleId == null) return const [];
    if (_loadingPreview) {
      return const [SLoading(padding: EdgeInsets.symmetric(vertical: 20))];
    }
    if (_previewUnavailable) {
      return const [
        SizedBox(height: 14),
        SBanner(
          tone: SupervisorTone.neutral,
          message: 'Other-trip preview is unavailable on this server. '
              'You can still approve this replacement. Other trips will stay '
              'on the broken vehicle; trip plan replacements follow server defaults.',
        ),
      ];
    }
    if (_previewError != null) {
      return [
        const SizedBox(height: 14),
        SBanner(
          tone: SupervisorTone.problem,
          message: '$_previewError\n'
              'Approving now moves none of them; trip plans use the default.',
          actionLabel: 'Retry',
          onAction: () => _selectVehicle(_replacementVehicleId),
        ),
      ];
    }
    final preview = _preview;
    if (preview == null) return const [];
    final vehicleNo = widget.report.breakdownVehicleNo.isEmpty
        ? 'the broken vehicle'
        : widget.report.breakdownVehicleNo;
    final replacement = _vehicles
        .where((v) => v.uniqueId == _replacementVehicleId)
        .map((v) => v.label)
        .firstOrNull;
    return [
      if (preview.upcomingTrips.isNotEmpty) ...[
        _StepHeader(
          number: nextStep(),
          title: 'Other trips of $vehicleNo',
          subtitle: 'Ticked trips move to the replacement with their own '
              'crew. Unticked ones stay blocked until moved or repaired.',
          done: true,
        ),
        for (final t in preview.upcomingTrips)
          _checkRow(
            checked: _moveTripIds.contains(t.uniqueId),
            onChanged: (on) => setState(() => on
                ? _moveTripIds.add(t.uniqueId)
                : _moveTripIds.remove(t.uniqueId)),
            title:
                [t.planCode, t.uniqueId].where((s) => s.isNotEmpty).join(' · '),
            subtitle: [t.tripDate, t.scheduledTime]
                .where((s) => s.isNotEmpty)
                .join(' at '),
            warning: t.replacementBusyTimes.isEmpty
                ? null
                : 'Replacement already has ${t.replacementBusyTimes.join(', ')} that day.',
          ),
      ],
      if (preview.plans.isNotEmpty) ...[
        _StepHeader(
          number: nextStep(),
          title: 'Use ${replacement ?? 'the replacement'} for upcoming days',
          subtitle: 'Ticked plans run on it with their own crew from '
              '${preview.substituteFromDate.isEmpty ? 'tomorrow' : preview.substituteFromDate} '
              'until $vehicleNo is repaired.',
          done: true,
        ),
        for (final p in preview.plans)
          _checkRow(
            checked: _substitutePlanIds.contains(p.tripPlanId),
            onChanged: (on) => setState(() => on
                ? _substitutePlanIds.add(p.tripPlanId)
                : _substitutePlanIds.remove(p.tripPlanId)),
            title: p.displayCode.isEmpty ? p.tripPlanId : p.displayCode,
            subtitle: [
              if (p.scheduledTime.isNotEmpty) p.scheduledTime,
              if (p.days.isNotEmpty) p.days.join(', '),
            ].join(' · '),
            warning: p.clashes.isEmpty ? null : p.clashes.join('; '),
          ),
      ],
    ];
  }
}

/// Numbered step title inside the replacement sheet; the circle turns green
/// once the step has what it needs.
class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.number,
    required this.title,
    this.subtitle,
    this.done = false,
    this.trailing,
  });

  final int number;
  final String title;
  final String? subtitle;
  final bool done;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color:
                  done ? SupervisorTheme.success : SupervisorTheme.accentSoft,
              shape: BoxShape.circle,
            ),
            child: done
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : Text('$number',
                    style: SupervisorText.caption.copyWith(
                        color: SupervisorTheme.accent,
                        fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: SupervisorText.heading.copyWith(fontSize: 16)),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: SupervisorText.caption),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _RadioCard extends StatelessWidget {
  const _RadioCard({
    required this.selected,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderColor: selected ? SupervisorTheme.accent : null,
      color: selected ? SupervisorTheme.accentSoft : null,
      child: Row(
        children: [
          Icon(icon,
              color: selected
                  ? SupervisorTheme.accent
                  : SupervisorTheme.mutedText),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                style: SupervisorText.label.copyWith(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600)),
          ),
          Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_off_rounded,
            color:
                selected ? SupervisorTheme.accent : SupervisorTheme.faintText,
          ),
        ],
      ),
    );
  }
}

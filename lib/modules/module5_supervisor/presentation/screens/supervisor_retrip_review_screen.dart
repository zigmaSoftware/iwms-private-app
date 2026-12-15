import 'dart:async';

import 'package:flutter/material.dart';

import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/models/trip_retrip_models.dart';
import 'package:iwms_private_app/data/repositories/trip_retrip_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Full-screen approve/reject decision flow for one Re-Trip request. Ported
/// from the government app's identically-purposed
/// `SupervisorRetripReviewScreen` (`module5_supervisor/presentation/screens/
/// supervisor_retrip_review_screen.dart`) — the supervisor ticks which
/// pending stops (bins and households) carry over to the continuation trip.
/// Every pending stop starts selected; anything unticked is marked Missed.
class SupervisorRetripReviewScreen extends StatefulWidget {
  const SupervisorRetripReviewScreen({super.key, required this.request});

  final TripRetripRequest request;

  /// Pushes the screen, returning `true` only when a decision (approve or
  /// reject) was actually recorded — callers use this to trigger a refresh.
  static Future<bool?> push(BuildContext context, TripRetripRequest request) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SupervisorRetripReviewScreen(request: request),
      ),
    );
  }

  @override
  State<SupervisorRetripReviewScreen> createState() =>
      _SupervisorRetripReviewScreenState();
}

class _SupervisorRetripReviewScreenState
    extends State<SupervisorRetripReviewScreen> {
  final TripRetripRepository _repo = TripRetripRepository();
  late TripRetripRequest _detail;
  final Set<String> _selected = <String>{};
  final _remarksController = TextEditingController();
  bool _busy = false;
  bool _loading = true;
  String? _loadError;
  Timer? _deadlineTimer;
  bool _expiryRefreshStarted = false;

  TripRetripRequest get _request => _detail;

  @override
  void initState() {
    super.initState();
    _detail = widget.request;
    _selected.addAll(_detail.liveStops.map((s) => s.uniqueId));
    _loadDetail();
    _deadlineTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      setState(() {});
      if (_request.isLocallyExpired && !_expiryRefreshStarted) {
        _expiryRefreshStarted = true;
        _loadDetail();
      }
    });
  }

  Future<void> _loadDetail() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final fresh = await _repo.fetchRequest(widget.request.uniqueId);
      if (!mounted) return;
      setState(() {
        _detail = fresh;
        _selected
          ..clear()
          ..addAll(fresh.liveStops.map((s) => s.uniqueId));
        _loading = false;
      });
    } on TripRetripException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _deadlineTimer?.cancel();
    _remarksController.dispose();
    super.dispose();
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  void _setAll(bool all) {
    setState(() {
      _selected
        ..clear()
        ..addAll(all ? _request.liveStops.map((s) => s.uniqueId) : const []);
    });
  }

  Future<void> _approve() async {
    if (_busy || !_request.isPending || _request.isLocallyExpired) return;

    if (_selected.isEmpty && _request.liveStops.isNotEmpty) {
      final confirmed = await _confirmDropAll();
      if (confirmed != true) return;
    }

    setState(() => _busy = true);
    try {
      final newId = await _repo.approve(
        _request.uniqueId,
        collectionPointIds: _selected.toList(),
        remarks: _remarksController.text,
      );
      if (!mounted) return;
      AppFlash.success(
        context,
        newId != null
            ? 'New trip $newId assigned to the driver'
            : 'Re-Trip approved',
      );
      Navigator.of(context).pop(true);
    } on TripRetripException catch (e) {
      if (mounted) AppFlash.error(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    if (_busy || !_request.isPending || _request.isLocallyExpired) return;
    final remarks = await _askRejectReason();
    if (remarks == null) return;

    setState(() => _busy = true);
    try {
      await _repo.reject(_request.uniqueId, remarks: remarks);
      if (!mounted) return;
      AppFlash.success(context, 'Request declined — driver notified');
      Navigator.of(context).pop(true);
    } on TripRetripException catch (e) {
      if (mounted) AppFlash.error(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirmDropAll() => SConfirmDialog.show(
        context,
        title: 'Carry nothing over?',
        message: 'No stops are selected, so the trip will be closed and every '
            'remaining stop marked Missed for today.',
        confirmLabel: 'Close trip',
        destructive: true,
      );

  Future<String?> _askRejectReason() => SReasonDialog.show(
        context,
        title: 'Decline this request?',
        message: 'The trip stays In Progress and the driver is asked to '
            'continue the remaining stops.',
        label: 'Message to the driver',
        hint: 'e.g. Finish the remaining stops first',
        confirmLabel: 'Decline',
        required: false,
        destructive: true,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(
        context,
        title: 'Review re-trip',
        subtitle: _request.areaName.isEmpty ? null : _request.areaName,
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              color: SupervisorTheme.accent,
              onRefresh: _loadDetail,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  _summaryCard(),
                  const SizedBox(height: 14),
                  if (_loading)
                    const SLoading()
                  else if (_loadError != null)
                    SBanner(
                      tone: SupervisorTone.problem,
                      title: 'Could not load remaining stops',
                      message:
                          friendlyError(_loadError!, fallback: 'Try again.'),
                      actionLabel: 'Retry',
                      onAction: _busy ? null : _loadDetail,
                    )
                  else ...[
                    _outcomeNotice(),
                    const SizedBox(height: 18),
                    _stopsHeader(),
                    _stopsList(),
                    const SizedBox(height: 16),
                    _remarksField(),
                  ],
                ],
              ),
            ),
          ),
          _actionBar(),
        ],
      ),
    );
  }

  Widget _summaryCard() {
    final r = _request;
    final expiry = r.expiryLabel();
    final expired = r.isExpired || r.isLocallyExpired;
    return SCard(
      edgeColor: SupervisorStatuses.toneOf(r.status).color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.locationLabel.isNotEmpty
                      ? r.locationLabel
                      : (r.areaName.isEmpty ? '—' : r.areaName),
                  style: SupervisorText.heading,
                ),
              ),
              SStatusPill(r.status),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (r.vehicleNo.isNotEmpty) SPlateChip(r.vehicleNo),
              if (r.isPending && expiry.isNotEmpty)
                SPill(
                  label: expiry,
                  icon: Icons.timer_outlined,
                  color: expired
                      ? SupervisorTheme.danger
                      : SupervisorTheme.warning,
                  soft: expired
                      ? SupervisorTheme.dangerSoft
                      : SupervisorTheme.warningSoft,
                ),
            ],
          ),
          const SizedBox(height: 6),
          SKeyValueRow(
              icon: Icons.tag_rounded,
              label: 'Trip',
              value: r.assignmentUniqueId),
          if (r.requestedByName.isNotEmpty)
            SKeyValueRow(
                icon: Icons.person_outline_rounded,
                label: 'Requested by',
                value: r.requestedByName),
          if (r.tripDate.isNotEmpty)
            SKeyValueRow(
                icon: Icons.event_outlined,
                label: 'Trip date',
                value: r.tripDate),
          if (r.reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                color: SupervisorTheme.warningSoft,
                borderRadius: SupervisorTheme.controlRadius,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    // A listed category's text already starts with its
                    // label ("Vehicle full: …"); only "Other" needs it here.
                    r.reasonCodeLabel.isNotEmpty &&
                            !r.reason.startsWith(r.reasonCodeLabel)
                        ? "Driver's reason · ${r.reasonCodeLabel}"
                        : "Driver's reason",
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: SupervisorTheme.warning,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(r.reason, style: SupervisorText.body),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _outcomeNotice() {
    final r = _request;
    if (!r.isPending || r.isLocallyExpired) {
      final expired = r.isExpired || r.isLocallyExpired;
      return SBanner(
        tone: expired ? SupervisorTone.problem : SupervisorTone.neutral,
        message: expired
            ? 'This request expired without a decision. The original trip remains open.'
            : 'This request has already been ${r.status.toLowerCase()}.',
      );
    }
    final total = r.liveStops.length;
    final moving = _selected.length;
    final missed = total - moving;
    return SCard(
      color: SupervisorTheme.accentSoft,
      borderColor: SupervisorTheme.accent.withValues(alpha: 0.25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('If you approve',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: SupervisorTheme.accent)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: _Impact(
                value: '$moving',
                label: 'move to a new trip',
                color: SupervisorTheme.accent,
              ),
            ),
            Expanded(
              child: _Impact(
                value: '$missed',
                label: 'marked Missed today',
                color: missed > 0
                    ? SupervisorTheme.danger
                    : SupervisorTheme.mutedText,
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            missed > 0
                ? 'This trip is closed. Tick a stop to carry it over instead.'
                : 'This trip is closed. Untick a stop to mark it Missed instead.',
            style: SupervisorText.caption.copyWith(fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _stopsHeader() {
    final r = _request;
    final total = r.liveStops.length;
    final title =
        r.livePendingBins.isNotEmpty && r.livePendingHouseholds.isNotEmpty
            ? 'Stops to carry over'
            : (r.livePendingHouseholds.isNotEmpty
                ? 'Households to carry over'
                : 'Collection points to carry over');
    return SSectionHeader(
      title: title,
      subtitle: '${_selected.length} of $total selected',
      actionLabel: total == 0
          ? null
          : (_selected.length == total ? 'Clear all' : 'Select all'),
      onAction:
          _busy || total == 0 ? null : () => _setAll(_selected.length != total),
    );
  }

  Widget _stopsList() {
    final r = _request;
    if (r.liveStops.isEmpty) {
      return const SCard(
        child: SEmpty(
          icon: Icons.check_circle_rounded,
          tone: SupervisorTone.done,
          title: 'Nothing is outstanding any more',
          message: 'The crew resolved the remaining stops after raising this '
              'request. Approving will simply close the trip.',
        ),
      );
    }
    final mixed =
        r.livePendingBins.isNotEmpty && r.livePendingHouseholds.isNotEmpty;
    var n = 0;
    return SCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mixed) _stopsSectionLabel('Collection points'),
          for (final stop in r.livePendingBins)
            _stopRow(stop, isHousehold: false, number: ++n),
          if (mixed) _stopsSectionLabel('Households'),
          for (final stop in r.livePendingHouseholds)
            _stopRow(stop, isHousehold: true, number: ++n),
        ],
      ),
    );
  }

  Widget _stopsSectionLabel(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(label, style: SupervisorText.caption),
      );

  Widget _stopRow(RetripPendingStop stop,
      {required bool isHousehold, required int number}) {
    final statusLabel = stop.status.isNotEmpty ? stop.status : 'Pending';
    final selected = _selected.contains(stop.uniqueId);
    return InkWell(
      onTap: _busy ? null : () => _toggle(stop.uniqueId),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
          child: Row(
            children: [
              Checkbox(
                value: selected,
                activeColor: SupervisorTheme.accent,
                onChanged: _busy ? null : (_) => _toggle(stop.uniqueId),
              ),
              SSeqBadge(
                sequence: number,
                tone:
                    selected ? SupervisorTone.running : SupervisorTone.problem,
              ),
              const SizedBox(width: 10),
              if (isHousehold) ...[
                const Icon(Icons.home_outlined,
                    size: 18, color: SupervisorTheme.mutedText),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(stop.name,
                    style: SupervisorText.label.copyWith(fontSize: 15)),
              ),
              const SizedBox(width: 8),
              selected
                  ? SStatusPill(statusLabel)
                  : const SPill(
                      label: 'Will be missed',
                      color: SupervisorTheme.danger,
                      soft: SupervisorTheme.dangerSoft,
                    ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _remarksField() {
    return TextField(
      controller: _remarksController,
      maxLines: 2,
      enabled: !_busy,
      style: SupervisorTheme.inputTextStyle,
      decoration: SupervisorTheme.inputDecoration(
        'Remarks (optional)',
        hintText: 'Note for the record…',
      ),
    );
  }

  Widget _actionBar() {
    final canDecide = _request.isPending && !_request.isLocallyExpired;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
      decoration: const BoxDecoration(
        color: SupervisorTheme.surface,
        border: Border(top: BorderSide(color: SupervisorTheme.hairline)),
      ),
      child: !canDecide
          ? SSecondaryButton(
              label: 'Refresh status',
              icon: Icons.refresh_rounded,
              expand: true,
              onPressed: _loading ? null : _loadDetail,
            )
          : Row(
              children: [
                Expanded(
                  child: SSecondaryButton(
                    label: 'Decline',
                    color: SupervisorTheme.danger,
                    expand: true,
                    onPressed: _busy ? null : _reject,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: SPrimaryButton(
                    label: 'Approve re-trip',
                    icon: Icons.check_rounded,
                    expand: true,
                    busy: _busy,
                    onPressed: _busy ? null : _approve,
                  ),
                ),
              ],
            ),
    );
  }
}

class _Impact extends StatelessWidget {
  const _Impact(
      {required this.value, required this.label, required this.color});

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: SupervisorText.stat.copyWith(color: color)),
        Text(label, style: SupervisorText.caption),
      ],
    );
  }
}

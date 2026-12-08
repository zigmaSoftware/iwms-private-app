import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/models/extra_collection_models.dart';
import 'package:iwms_private_app/data/repositories/extra_collection_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// A crew finished every stop and has room left: pick nearby stops waiting
/// on other crews' trips to hand to them (they move across), or send the
/// crew for weighment. Same API as the web's "Review nearby stops".
///
/// Pops `true` when a decision was made.
class SupervisorExtraCollectionReviewScreen extends StatefulWidget {
  const SupervisorExtraCollectionReviewScreen({
    super.key,
    required this.requestId,
    this.initial,
  });

  final String requestId;
  final ExtraCollectionRequest? initial;

  static Future<bool?> push(BuildContext context, String requestId,
          {ExtraCollectionRequest? initial}) =>
      Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => SupervisorExtraCollectionReviewScreen(
            requestId: requestId, initial: initial),
      ));

  @override
  State<SupervisorExtraCollectionReviewScreen> createState() =>
      _SupervisorExtraCollectionReviewScreenState();
}

class _SupervisorExtraCollectionReviewScreenState
    extends State<SupervisorExtraCollectionReviewScreen> {
  final _repo = ExtraCollectionRepository();

  static const _radii = [2.0, 5.0, 10.0, 20.0];

  ExtraCollectionRequest? _request;
  String? _error;
  ExtraCollectionNearby? _nearby;
  bool _loadingStops = true;
  String? _stopsError;
  double? _radius;
  final Set<String> _selected = {};
  bool _busy = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _request = widget.initial;
    _load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (_request?.isPending ?? false)) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await _repo.fetchRequest(widget.requestId);
      if (!mounted) return;
      setState(() => _request = r);
      if (r.isPending) await _loadStops();
    } catch (e) {
      if (mounted) {
        setState(() =>
            _error = friendlyError(e, fallback: 'Could not load this request.'));
      }
    }
  }

  Future<void> _loadStops() async {
    setState(() {
      _loadingStops = true;
      _stopsError = null;
    });
    try {
      final n = await _repo.fetchNearbyStops(widget.requestId, radiusKm: _radius);
      if (!mounted) return;
      setState(() {
        _nearby = n;
        _radius ??= n.radiusKm;
        _loadingStops = false;
        _selected.removeWhere((id) => !n.stops.any((s) => s.stopId == id));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stopsError = friendlyError(e, fallback: 'Could not load nearby stops.');
        _loadingStops = false;
      });
    }
  }

  Future<void> _assign() async {
    final r = _request;
    if (r == null || _selected.isEmpty) return;
    final n = _selected.length;
    final ok = await SConfirmDialog.show(
      context,
      title: 'Assign $n ${n == 1 ? 'stop' : 'stops'}?',
      message: 'They move from the other crews\' trips to '
          '${r.vehicleNo.isEmpty ? 'this crew' : r.vehicleNo}. '
          'Both crews are notified.',
      confirmLabel: 'Assign',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.assign(widget.requestId, stopIds: _selected.toList());
      if (!mounted) return;
      AppFlash.success(context, '$n ${n == 1 ? 'stop' : 'stops'} assigned.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppFlash.error(
          context, friendlyError(e, fallback: 'Could not assign the stops.'));
      _loadStops();
    }
  }

  Future<void> _decline() async {
    final remarks = await SReasonDialog.show(
      context,
      title: 'No extra stops?',
      message: 'The crew is told to proceed to the plant for weighment.',
      label: 'Message to the crew',
      hint: 'e.g. Go for weighment now',
      confirmLabel: 'Send for weighment',
      required: false,
    );
    if (remarks == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.decline(widget.requestId, remarks: remarks);
      if (!mounted) return;
      AppFlash.success(context, 'Crew sent for weighment.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppFlash.error(
          context, friendlyError(e, fallback: 'Could not send the decision.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _request;
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar(
        title: 'Extra stops',
        subtitle: r == null || r.vehicleNo.isEmpty ? null : r.vehicleNo,
      ),
      body: _error != null && r == null
          ? Center(child: SEmpty.error(message: _error!, onAction: _load))
          : r == null
              ? const SLoading()
              : RefreshIndicator(
                  color: SupervisorTheme.accent,
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      _summary(r),
                      const SizedBox(height: 16),
                      if (r.isPending) ..._stops() else _decided(r),
                    ],
                  ),
                ),
      bottomNavigationBar: r != null && r.isPending ? _actionBar() : null,
    );
  }

  Widget _summary(ExtraCollectionRequest r) {
    final left = r.remaining();
    final urgent = left != null && left.inMinutes < 5;
    return SCard(
      edgeColor: r.isPending
          ? (urgent ? SupervisorTheme.danger : SupervisorTheme.warning)
          : SupervisorTheme.neutral,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (r.vehicleNo.isNotEmpty) SPlateChip(r.vehicleNo),
              const Spacer(),
              if (r.isPending && left != null)
                SPill(
                  label:
                      'Answer in ${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}',
                  icon: Icons.timer_outlined,
                  color: urgent ? SupervisorTheme.danger : SupervisorTheme.warning,
                  soft: urgent
                      ? SupervisorTheme.dangerSoft
                      : SupervisorTheme.warningSoft,
                )
              else
                SStatusPill(r.status),
            ],
          ),
          const SizedBox(height: 10),
          Text('All stops done · vehicle has room',
              style: SupervisorText.heading.copyWith(fontSize: 17)),
          const SizedBox(height: 8),
          if (r.tripPlanCode.isNotEmpty)
            SKeyValueRow(
                icon: Icons.route_outlined, label: 'Trip', value: r.tripPlanCode),
          if (r.requestedByName.isNotEmpty)
            SKeyValueRow(
                icon: Icons.person_outline_rounded,
                label: 'Asked by',
                value: r.requestedByName),
          SKeyValueRow(
            icon: Icons.inventory_2_outlined,
            label: 'Room left',
            value: r.spareCapacityKg == null
                ? 'Not given'
                : '${r.spareCapacityKg} kg',
          ),
          if (r.createdAt != null)
            SKeyValueRow(
                icon: Icons.schedule_rounded,
                label: 'Asked at',
                value: DateFormat('HH:mm').format(r.createdAt!)),
          if (r.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            SBanner(
              tone: SupervisorTone.neutral,
              icon: Icons.format_quote_rounded,
              message: r.note,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _stops() {
    final n = _nearby;
    final stops = n?.stops ?? const <ExtraCollectionStop>[];
    final all = stops.isNotEmpty && _selected.length == stops.length;
    return [
      SSectionHeader(
        title: 'Nearby stops',
        count: stops.length,
        subtitle: n == null
            ? null
            : n.referenceSource.isEmpty
                ? 'Crew position unknown · not sorted by distance'
                : 'Waiting on other crews · nearest first',
        actionLabel: stops.length > 1 ? (all ? 'Clear' : 'Select all') : null,
        onAction: stops.length > 1
            ? () => setState(() => all
                ? _selected.clear()
                : _selected.addAll(stops.map((s) => s.stopId)))
            : null,
      ),
      SFilterChips<double>(
        selected: _radius ?? 5,
        onChanged: (v) {
          setState(() => _radius = v);
          _loadStops();
        },
        segments: [
          for (final km in _radii) SSegment(km, 'Within ${km.toStringAsFixed(0)} km'),
        ],
      ),
      const SizedBox(height: 10),
      if (_loadingStops)
        const SLoading()
      else if (_stopsError != null)
        SCard(child: SEmpty.error(message: _stopsError!, onAction: _loadStops))
      else if (stops.isEmpty)
        SCard(
          child: SEmpty(
            icon: Icons.location_searching_rounded,
            title: 'No stops waiting nearby',
            message: (_radius ?? 5) < _radii.last
                ? 'Try a wider distance, or send the crew for weighment.'
                : 'Send the crew for weighment.',
          ),
        )
      else
        for (final s in stops)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _StopRow(
              stop: s,
              selected: _selected.contains(s.stopId),
              onTap: _busy
                  ? null
                  : () => setState(() => _selected.contains(s.stopId)
                      ? _selected.remove(s.stopId)
                      : _selected.add(s.stopId)),
            ),
          ),
    ];
  }

  Widget _decided(ExtraCollectionRequest r) {
    final (tone, text) = r.isAssigned
        ? (
            SupervisorTone.done,
            '${r.assignedStops.length} stop(s) were assigned to this crew.'
          )
        : r.isNotAssigned
            ? (SupervisorTone.neutral, 'The crew was sent for weighment.')
            : r.isExpired
                ? (
                    SupervisorTone.waiting,
                    'No decision in time — the crew was sent for weighment.'
                  )
                : (SupervisorTone.neutral, 'The driver ended the trip.');
    return SBanner(
      tone: tone,
      title: r.reviewedByName.isEmpty ? null : 'By ${r.reviewedByName}',
      message: [text, if (r.reviewRemarks.isNotEmpty) r.reviewRemarks]
          .join('\n'),
    );
  }

  Widget _actionBar() {
    final n = _selected.length;
    return Container(
      decoration: const BoxDecoration(
        color: SupervisorTheme.surface,
        border: Border(top: BorderSide(color: SupervisorTheme.hairline)),
      ),
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 12 + MediaQuery.viewPaddingOf(context).bottom),
      child: Row(
        children: [
          Expanded(
            child: SSecondaryButton(
              label: 'Not assigned',
              icon: Icons.scale_rounded,
              expand: true,
              onPressed: _busy ? null : _decline,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SPrimaryButton(
              label: n == 0 ? 'Pick stops' : 'Assign $n',
              icon: Icons.add_location_alt_rounded,
              expand: true,
              busy: _busy,
              onPressed: _busy || n == 0 ? null : _assign,
            ),
          ),
        ],
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  const _StopRow({required this.stop, required this.selected, this.onTap});

  final ExtraCollectionStop stop;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = stop;
    final from = [s.vehicleNo, s.crew].where((v) => v.isNotEmpty).join(' · ');
    return SCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
      borderColor: selected ? SupervisorTheme.accent : null,
      color: selected ? SupervisorTheme.accentSoft : null,
      child: Row(
        children: [
          Checkbox(
            value: selected,
            activeColor: SupervisorTheme.accent,
            onChanged: onTap == null ? null : (_) => onTap!(),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name.isEmpty ? 'Stop' : s.name,
                    style: SupervisorText.label
                        .copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                if (from.isNotEmpty)
                  Text('From $from',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SupervisorText.caption),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    SPill(
                      label: s.isBin ? 'Bin' : 'Household',
                      icon: s.isBin
                          ? Icons.delete_outline_rounded
                          : Icons.home_outlined,
                      color: SupervisorTheme.mutedText,
                      soft: SupervisorTheme.surfaceMuted,
                    ),
                    if (s.wasteTypeMatch == false)
                      const SPill(
                        label: 'Other waste type',
                        icon: Icons.warning_amber_rounded,
                        color: SupervisorTheme.warning,
                        soft: SupervisorTheme.warningSoft,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (s.distanceKm != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  s.distanceKm! < 1
                      ? '${(s.distanceKm! * 1000).round()} m'
                      : '${s.distanceKm!.toStringAsFixed(1)} km',
                  style: SupervisorText.label.copyWith(
                      fontWeight: FontWeight.w800,
                      color: SupervisorTheme.strongText),
                ),
                Text('away', style: SupervisorText.caption),
              ],
            ),
        ],
      ),
    );
  }
}

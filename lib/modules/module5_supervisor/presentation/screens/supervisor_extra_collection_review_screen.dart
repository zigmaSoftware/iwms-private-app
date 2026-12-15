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
  String? _targetError;
  double? _radius;
  final Set<String> _selected = {};
  bool _busy = false;
  bool _manual = false;
  bool _showUnavailable = false;
  String _area = '', _ward = '', _query = '';
  int _page = 1, _loadVersion = 0;
  bool _hasNext = false;
  List<Map<String, dynamic>> _areas = [], _wards = [];
  final _search = TextEditingController();
  Timer? _searchDebounce;
  final Map<String, ExtraCollectionStop> _selectedDetails = {};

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
    _searchDebounce?.cancel();
    _search.dispose();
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
        setState(() => _error =
            friendlyError(e, fallback: 'Could not load this request.'));
      }
    }
  }

  Future<void> _loadStops() async {
    final version = ++_loadVersion;
    setState(() {
      _loadingStops = true;
      _stopsError = null;
    });
    try {
      ExtraCollectionNearby n;
      Map<String, dynamic>? manualResult;
      if (_manual) {
        manualResult = await _repo.fetchManualStops(widget.requestId,
            area: _area,
            ward: _ward,
            search: _query,
            page: _page,
            showUnavailable: _showUnavailable);
        n = ExtraCollectionNearby.fromJson(manualResult);
      } else {
        n = await _repo.fetchNearbyStops(widget.requestId, radiusKm: _radius);
      }
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _nearby = n;
        _radius ??= n.radiusKm;
        _loadingStops = false;
        if (manualResult != null) {
          _areas = (manualResult['areas'] as List? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _wards = (manualResult['wards'] as List? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _hasNext = manualResult['has_next'] == true;
          _targetError = manualResult['target_error']?.toString();
          if (_area.isEmpty) {
            _area = manualResult['selected_area']?.toString() ?? 'all';
          }
        } else {
          _targetError = null;
        }
        for (final stop in n.stops) {
          if (!stop.eligible) {
            _selected.remove(stop.stopId);
            _selectedDetails.remove(stop.stopId);
          }
        }
      });
    } catch (e) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _stopsError =
            friendlyError(e, fallback: 'Could not load nearby stops.');
        _loadingStops = false;
      });
    }
  }

  Future<void> _assign() async {
    final r = _request;
    if (r == null ||
        _selected.isEmpty ||
        _targetError != null ||
        r.remaining() == Duration.zero) {
      return;
    }
    final n = _selected.length;
    final ok = await SConfirmDialog.show(
      context,
      title: 'Assign $n ${n == 1 ? 'stop' : 'stops'}?',
      message:
          '${_selected.length} stops will be assigned to ${r.vehicleNo.isEmpty ? 'this crew' : r.vehicleNo}.\n'
          '${_selectedDetails.values.map((s) => '${s.collectionPointName} ${s.name}: ${s.assignmentId.isEmpty ? 'new stop' : 'transfer from ${s.vehicleNo.isEmpty ? s.assignmentId : s.vehicleNo}'}').join('\n')}\n'
          'Affected crews will be notified. Load weight may be unknown.',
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
      await _load();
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
                  color:
                      urgent ? SupervisorTheme.danger : SupervisorTheme.warning,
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
                icon: Icons.route_outlined,
                label: 'Trip',
                value: r.tripPlanCode),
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
    return [
      SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Nearby')),
            ButtonSegment(value: true, label: Text('Choose manually')),
          ],
          selected: {
            _manual
          },
          onSelectionChanged: _busy
              ? null
              : (v) {
                  setState(() {
                    _manual = v.first;
                    _page = 1;
                    _selected.clear();
                    _selectedDetails.clear();
                  });
                  _loadStops();
                }),
      const SizedBox(height: 12),
      if (_manual) ...[
        DropdownButtonFormField<String>(
            key: ValueKey('area-$_area'),
            initialValue: _area,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'PLB / Zone'),
            items: [
              const DropdownMenuItem(
                  value: '', child: Text("Requester's area")),
              const DropdownMenuItem(
                  value: 'all', child: Text('All permitted areas')),
              for (final a in _areas)
                DropdownMenuItem(
                    value: a['id'].toString(),
                    child: Text('${a['kind']} · ${a['name']}'))
            ],
            onChanged: _busy
                ? null
                : (v) {
                    setState(() {
                      _area = v ?? '';
                      _ward = '';
                      _page = 1;
                    });
                    _loadStops();
                  }),
        if (_wards.isNotEmpty)
          DropdownButtonFormField<String>(
              key: ValueKey(_area),
              initialValue: _ward,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Ward'),
              items: [
                const DropdownMenuItem(value: '', child: Text('All wards')),
                for (final w in _wards)
                  DropdownMenuItem(
                      value: w['id'].toString(),
                      child: Text(w['name'].toString()))
              ],
              onChanged: _busy
                  ? null
                  : (v) {
                      setState(() {
                        _ward = v ?? '';
                        _page = 1;
                      });
                      _loadStops();
                    }),
        TextField(
            controller: _search,
            decoration: const InputDecoration(
                labelText: 'Search collection point or bin',
                prefixIcon: Icon(Icons.search)),
            onChanged: (v) {
              _searchDebounce?.cancel();
              _searchDebounce = Timer(const Duration(milliseconds: 350), () {
                if (mounted) {
                  setState(() {
                    _query = v;
                    _page = 1;
                  });
                  _loadStops();
                }
              });
            }),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show unavailable bins'),
            value: _showUnavailable,
            onChanged: _busy
                ? null
                : (v) {
                    setState(() {
                      _showUnavailable = v;
                      _page = 1;
                    });
                    _loadStops();
                  }),
      ],
      SSectionHeader(
        title: _manual ? 'Collection points' : 'Nearby stops',
        count: stops.length,
        subtitle: _manual
            ? 'Select bins to add or transfer · weight may be unknown'
            : n == null
                ? null
                : n.referenceSource.isEmpty
                    ? 'Crew position unknown · not sorted by distance'
                    : 'Waiting on other crews · nearest first',
        actionLabel: null,
      ),
      if (!_manual)
        SFilterChips<double>(
          selected: _radius ?? 5,
          onChanged: (v) {
            setState(() => _radius = v);
            _loadStops();
          },
          segments: [
            for (final km in _radii)
              SSegment(km, 'Within ${km.toStringAsFixed(0)} km'),
          ],
        ),
      const SizedBox(height: 10),
      if (_loadingStops)
        const SLoading()
      else if (_targetError != null)
        SBanner(tone: SupervisorTone.waiting, message: _targetError!)
      else if (_stopsError != null)
        SCard(child: SEmpty.error(message: _stopsError!, onAction: _loadStops))
      else if (stops.isEmpty)
        SCard(
          child: SEmpty(
            icon: Icons.location_searching_rounded,
            title: _manual ? 'No matching bins' : 'No stops waiting nearby',
            message: _manual
                ? 'Change the area or search, or enable Show unavailable bins to see why.'
                : (_radius ?? 5) < _radii.last
                    ? 'Try a wider distance, or send the crew for weighment.'
                    : 'Send the crew for weighment.',
          ),
        )
      else if (_manual)
        for (final name in stops.map((s) => s.collectionPointName).toSet())
          SCard(
              child: ExpansionTile(
                  title: Text(name),
                  subtitle: Text(
                      '${stops.where((s) => s.collectionPointName == name).length} bins'),
                  children: [
                for (final stop
                    in stops.where((s) => s.collectionPointName == name))
                  _selectionRow(stop),
              ]))
      else
        for (final stop in stops) _selectionRow(stop),
      if (_selected.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('${_selected.length} selected (maximum 50)',
            style: SupervisorText.label),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final id in _selected)
            InputChip(
              label: Text(_selectedDetails[id]?.name ?? 'Stop'),
              onDeleted: _busy
                  ? null
                  : () => setState(() {
                        _selected.remove(id);
                        _selectedDetails.remove(id);
                      }),
            ),
        ]),
      ],
      if (_manual && (_page > 1 || _hasNext))
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          TextButton(
              onPressed: _page > 1 && !_loadingStops
                  ? () {
                      setState(() => _page--);
                      _loadStops();
                    }
                  : null,
              child: const Text('Previous')),
          Text('Page $_page'),
          TextButton(
              onPressed: _hasNext && !_loadingStops
                  ? () {
                      setState(() => _page++);
                      _loadStops();
                    }
                  : null,
              child: const Text('Next')),
        ]),
    ];
  }

  Widget _selectionRow(ExtraCollectionStop stop) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _StopRow(
            stop: stop,
            selected: _selected.contains(stop.stopId),
            onTap: _busy || !stop.eligible
                ? null
                : () => setState(() {
                      if (_selected.remove(stop.stopId)) {
                        _selectedDetails.remove(stop.stopId);
                      } else if (_selected.length < 50) {
                        _selected.add(stop.stopId);
                        _selectedDetails[stop.stopId] = stop;
                      }
                    })),
      );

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
      message:
          [text, if (r.reviewRemarks.isNotEmpty) r.reviewRemarks].join('\n'),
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
              onPressed: _busy ||
                      _loadingStops ||
                      _targetError != null ||
                      _request?.remaining() == Duration.zero ||
                      n == 0
                  ? null
                  : _assign,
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
    final from = !s.eligible
        ? s.unavailableReason
        : s.assignmentId.isEmpty
            ? 'Unassigned · will be added to this trip'
            : 'Transfer from ${[
                s.vehicleNo,
                s.crew
              ].where((v) => v.isNotEmpty).join(' · ')}';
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
                  Text(from,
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

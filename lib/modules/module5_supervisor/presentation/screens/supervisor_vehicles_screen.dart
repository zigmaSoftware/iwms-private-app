import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_assignment_vehicle_marker_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_picker_dialog.dart';
import 'package:iwms_private_app/shared/widgets/crew_avatar_stack.dart';

enum _VehicleFilter { all, onTrip, idle, inactive }

/// Every vehicle under this supervisor: search, an All / On trip / Idle /
/// Inactive switch, and one card per vehicle with plate, type, state, crew,
/// trips today and bin / household weights (tap for the stop list).
class SupervisorVehiclesScreen extends StatefulWidget {
  const SupervisorVehiclesScreen({super.key});

  @override
  State<SupervisorVehiclesScreen> createState() =>
      _SupervisorVehiclesScreenState();
}

class _SupervisorVehiclesScreenState extends State<SupervisorVehiclesScreen> {
  final SupervisorRepository _repo = getIt<SupervisorRepository>();

  bool _loading = true;
  String? _error;
  Map<String, SupervisorVehicle> _vehiclesByNo = const {};
  _VehicleFilter _filter = _VehicleFilter.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final vehicles = await _repo.fetchVehicles();
      if (!mounted) return;
      setState(() {
        _vehiclesByNo = {
          for (final vehicle in vehicles)
            if (vehicle.vehicleNo.trim().isNotEmpty)
              vehicle.vehicleNo.trim(): vehicle,
        };
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e, fallback: 'Could not load vehicles.');
        _loading = false;
      });
    }
  }

  Future<void> _refreshAll(BuildContext context) async {
    final bloc = context.read<SupervisorBloc>();
    await Future.wait([
      _load(),
      () async {
        bloc.add(const SupervisorRefreshRequested());
      }(),
    ]);
  }

  bool _matches(_VehicleCardData v, _VehicleFilter f) => switch (f) {
        _VehicleFilter.all => true,
        _VehicleFilter.onTrip => v.isActive && v.onTrip,
        _VehicleFilter.idle => v.isActive && !v.onTrip,
        _VehicleFilter.inactive => !v.isActive,
      };

  bool _matchesQuery(_VehicleCardData v) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [v.vehicleNo, v.vehicleType, v.locationText, v.driverName, v.operatorName]
        .any((s) => s.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: const SAppBar(title: 'Vehicles'),
      body: BlocBuilder<SupervisorBloc, SupervisorState>(
        builder: (context, state) {
          if (_loading) return const SLoading();
          if (_error != null) {
            return Center(child: SEmpty.error(message: _error!, onAction: _load));
          }
          final items = _buildItems(state.assignments);
          final shown = items
              .where(_matchesQuery)
              .where((v) => _matches(v, _filter))
              .toList();
          return RefreshIndicator(
            color: SupervisorTheme.accent,
            onRefresh: () => _refreshAll(context),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
              children: [
                if (items.isEmpty)
                  const SCard(
                    child: SEmpty(
                      icon: Icons.local_shipping_outlined,
                      title: 'No vehicles yet',
                      message: 'No vehicles are assigned to you.',
                    ),
                  )
                else ...[
                  SSearchField(
                    hint: 'Search plate, type, area or driver',
                    initialValue: _query,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 12),
                  SSegmented<_VehicleFilter>(
                    scrollable: true,
                    selected: _filter,
                    onChanged: (f) => setState(() => _filter = f),
                    segments: [
                      for (final (f, label) in const [
                        (_VehicleFilter.all, 'All'),
                        (_VehicleFilter.onTrip, 'On trip'),
                        (_VehicleFilter.idle, 'Idle'),
                        (_VehicleFilter.inactive, 'Inactive'),
                      ])
                        SSegment(f, label,
                            count: items
                                .where(_matchesQuery)
                                .where((v) => _matches(v, f))
                                .length),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (shown.isEmpty)
                    SCard(
                      child: SEmpty(
                        icon: Icons.search_off_rounded,
                        title: _query.isEmpty
                            ? 'No vehicles in this view'
                            : 'No vehicles match "$_query"',
                      ),
                    )
                  else
                    for (final item in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _VehicleCard(item: item),
                      ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// Every vehicle under this supervisor, from [_vehiclesByNo] — the
  /// company-scoped roster the backend returns regardless of whether a trip
  /// plan exists today. [assignments] only enriches a vehicle that has one:
  /// crew, waste weights, trip count. A vehicle with no assignment today
  /// still gets a card, just with zeroed trip stats and no crew — it must
  /// not vanish because nothing is scheduled for it yet.
  List<_VehicleCardData> _buildItems(List<SupervisorAssignment> assignments) {
    final grouped = <String, List<SupervisorAssignment>>{};
    for (final assignment in assignments) {
      final vehicleNo = assignment.vehicleNo.trim();
      if (vehicleNo.isEmpty) continue;
      grouped.putIfAbsent(vehicleNo, () => []).add(assignment);
    }

    // The roster is the union of every fetched vehicle and every vehicle
    // seen on a trip today (a trip can reference a vehicle the roster fetch
    // missed, e.g. one added after the roster call raced the trip create).
    final vehicleNos = <String>{..._vehiclesByNo.keys, ...grouped.keys};

    final items = vehicleNos.map((vehicleNo) {
      final vehicle = _vehiclesByNo[vehicleNo];
      final trips = grouped[vehicleNo] ?? const <SupervisorAssignment>[];

      SupervisorAssignment? mapAssignment;
      double binWeight = 0;
      double householdWeight = 0;
      final areas = <String>{};
      final binStops = <_VehicleStopDetail>[];
      final householdStops = <_VehicleStopDetail>[];
      if (trips.isNotEmpty) {
        mapAssignment = trips.firstWhere(
          (assignment) => assignment.isInProgress,
          orElse: () => trips.first,
        );
        for (final assignment in trips) {
          areas.add(assignment.areaName);
          for (final stop in assignment.stops) {
            final detail = _VehicleStopDetail(
              assignmentId: assignment.uniqueId,
              assignmentName: assignment.areaName,
              tripCode: assignment.tripCode,
              stop: stop,
            );
            final weight = stop.collectedWeightKg ?? 0;
            if (stop.isHousehold) {
              householdWeight += weight;
              householdStops.add(detail);
            } else {
              binWeight += weight;
              binStops.add(detail);
            }
          }
        }
        trips.sort((a, b) {
          if (a.isInProgress && !b.isInProgress) return -1;
          if (!a.isInProgress && b.isInProgress) return 1;
          final dateA = a.tripDate;
          final dateB = b.tripDate;
          if (dateA == null && dateB == null) return 0;
          if (dateA == null) return 1;
          if (dateB == null) return -1;
          return dateA.compareTo(dateB);
        });
      }
      final locationText = vehicle?.locationLabel ??
          (areas.isEmpty
              ? ''
              : areas.length == 1
                  ? areas.first
                  : '${areas.first} +${areas.length - 1}');
      return _VehicleCardData(
        vehicleNo: vehicleNo,
        vehicleType: vehicle?.vehicleTypeName ?? '',
        fuelType: vehicle?.fuelTypeName ?? '',
        capacity: vehicle?.capacity,
        isActive: vehicle?.isActive ?? true,
        locationText: locationText,
        assignments: trips,
        binWeightKg: binWeight,
        householdWeightKg: householdWeight,
        binStops: binStops,
        householdStops: householdStops,
        crew: mapAssignment?.crew,
        driverName: mapAssignment?.driverName ?? '',
        operatorName: mapAssignment?.operatorName ?? '',
      );
    }).toList()
      ..sort((a, b) => a.vehicleNo.compareTo(b.vehicleNo));

    return items;
  }
}

class _VehicleCardData {
  const _VehicleCardData({
    required this.vehicleNo,
    required this.vehicleType,
    required this.fuelType,
    required this.capacity,
    required this.isActive,
    required this.locationText,
    required this.assignments,
    required this.binWeightKg,
    required this.householdWeightKg,
    required this.binStops,
    required this.householdStops,
    required this.crew,
    required this.driverName,
    required this.operatorName,
  });

  final String vehicleNo;
  final String vehicleType;
  final String fuelType;
  final double? capacity;
  final bool isActive;
  final String locationText;
  final List<SupervisorAssignment> assignments;
  final double binWeightKg;
  final double householdWeightKg;
  final List<_VehicleStopDetail> binStops;
  final List<_VehicleStopDetail> householdStops;
  final OperatorTripCrew? crew;
  final String driverName;
  final String operatorName;

  bool get onTrip => assignments.any((a) => a.isInProgress);
}

class _VehicleStopDetail {
  const _VehicleStopDetail({
    required this.assignmentId,
    required this.assignmentName,
    required this.tripCode,
    required this.stop,
  });

  final String assignmentId;
  final String assignmentName;
  final String tripCode;
  final SupervisorStop stop;
}

class _VehicleCard extends StatelessWidget {
  const _VehicleCard({required this.item});

  final _VehicleCardData item;

  SupervisorAssignment? get _mapAssignment {
    for (final assignment in item.assignments) {
      if (assignment.isInProgress) return assignment;
    }
    return item.assignments.isNotEmpty ? item.assignments.first : null;
  }

  @override
  Widget build(BuildContext context) {
    final (tone, stateLabel) = !item.isActive
        ? (SupervisorTone.neutral, 'Inactive')
        : item.onTrip
            ? (SupervisorTone.running, 'On trip')
            : (SupervisorTone.done, 'Idle');
    final tripCount = item.assignments.length;
    final crewName =
        item.driverName.isNotEmpty ? item.driverName : item.operatorName;
    final hasCrew = item.crew != null &&
        (item.crew!.driver != null ||
            item.crew!.operator != null ||
            item.crew!.extraOperators.isNotEmpty);
    final map = _mapAssignment;
    return SCard(
      onTap: () => _showTrips(context),
      edgeColor: tone.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SPlateChip(item.vehicleNo),
              const Spacer(),
              SPill(
                label: stateLabel,
                color: tone.color,
                soft: tone.soft,
                dot: true,
              ),
            ],
          ),
          if (item.vehicleType.isNotEmpty || item.locationText.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              [item.vehicleType, item.locationText]
                  .where((v) => v.isNotEmpty)
                  .join(' · '),
              style: SupervisorText.label.copyWith(fontSize: 15),
            ),
          ],
          if (hasCrew) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                CrewAvatarStack(
                  crew: item.crew!,
                  size: 28,
                  overlap: 14,
                  borderColor: SupervisorTheme.surface,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    crewName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SupervisorText.label
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              SInfoChip(
                icon: Icons.route_rounded,
                label: '$tripCount trip${tripCount == 1 ? '' : 's'} today',
              ),
              if (item.capacity != null)
                SInfoChip(
                  icon: Icons.scale_rounded,
                  label: '${item.capacity!.toStringAsFixed(0)} kg capacity',
                ),
              if (item.fuelType.isNotEmpty)
                SInfoChip(
                    icon: Icons.local_gas_station_rounded,
                    label: item.fuelType),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _WeightTile(
                  label: 'Bin',
                  kg: item.binWeightKg,
                  color: SupervisorTheme.info,
                  onTap: () => _showWasteDetails(
                    context,
                    title: '${item.vehicleNo} · Bin collection',
                    stops: item.binStops,
                    color: SupervisorTheme.info,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _WeightTile(
                  label: 'Household',
                  kg: item.householdWeightKg,
                  color: SupervisorTheme.success,
                  onTap: () => _showWasteDetails(
                    context,
                    title: '${item.vehicleNo} · Household collection',
                    stops: item.householdStops,
                    color: SupervisorTheme.success,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SSecondaryButton(
                  label: 'Trips',
                  icon: Icons.list_alt_rounded,
                  expand: true,
                  onPressed: () => _showTrips(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SPrimaryButton(
                  label: 'Map',
                  icon: Icons.map_outlined,
                  expand: true,
                  onPressed: map == null
                      ? null
                      : () => _openVehicleMap(context, assignment: map),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showTrips(BuildContext context) {
    SupervisorAssignmentPickerDialog.show(
      context,
      title: item.vehicleNo,
      subtitle:
          '${item.assignments.length} trip${item.assignments.length == 1 ? '' : 's'} assigned',
      assignments: item.assignments,
    );
  }

  void _openVehicleMap(
    BuildContext context, {
    required SupervisorAssignment assignment,
  }) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SupervisorAssignmentVehicleMarkerScreen(
        title: item.vehicleNo,
        assignmentId: assignment.uniqueId,
      ),
    ));
  }

  void _showWasteDetails(
    BuildContext context, {
    required String title,
    required List<_VehicleStopDetail> stops,
    required Color color,
  }) {
    SSheet.show<void>(
      context,
      builder: (_) => _VehicleWasteSheet(title: title, color: color, stops: stops),
    );
  }
}

class _WeightTile extends StatelessWidget {
  const _WeightTile({
    required this.label,
    required this.kg,
    required this.color,
    required this.onTap,
  });

  final String label;
  final double kg;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SupervisorTheme.surfaceMuted,
      borderRadius: SupervisorTheme.controlRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: SupervisorTheme.controlRadius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: SupervisorText.caption),
                      Text('${kg.toStringAsFixed(1)} kg',
                          style: SupervisorText.label.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    size: 20, color: SupervisorTheme.faintText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VehicleWasteSheet extends StatelessWidget {
  const _VehicleWasteSheet({
    required this.title,
    required this.color,
    required this.stops,
  });

  final String title;
  final Color color;
  final List<_VehicleStopDetail> stops;

  @override
  Widget build(BuildContext context) {
    final totalWeight = stops.fold<double>(
      0,
      (sum, item) => sum + (item.stop.collectedWeightKg ?? 0),
    );
    return SSheet(
      title: title,
      subtitle: '${stops.length} stops · ${totalWeight.toStringAsFixed(2)} kg',
      child: stops.isEmpty
          ? const SEmpty(
              icon: Icons.inventory_2_outlined,
              title: 'No stops yet',
            )
          : Column(
              children: [
                for (final (i, item) in stops.indexed) ...[
                  if (i > 0)
                    const Divider(height: 1, color: SupervisorTheme.hairline),
                  _stopRow(item),
                ],
              ],
            ),
    );
  }

  Widget _stopRow(_VehicleStopDetail item) {
    final tone = SupervisorStatuses.toneOf(item.stop.status);
    final weightText = item.stop.isCollected
        ? '${(item.stop.collectedWeightKg ?? 0).toStringAsFixed(2)} kg'
        : '—';
    final reason = (item.stop.statusReason ?? '').trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(tone.icon, color: tone.color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.stop.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: SupervisorText.label
                        .copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  [item.assignmentName, if (item.tripCode.isNotEmpty) 'Trip ${item.tripCode}']
                      .where((v) => v.trim().isNotEmpty)
                      .join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.caption,
                ),
                if (reason.isNotEmpty)
                  Text(reason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: SupervisorText.caption),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(weightText,
              style: SupervisorText.label.copyWith(
                  fontWeight: FontWeight.w800,
                  color: item.stop.isCollected
                      ? color
                      : SupervisorTheme.mutedText)),
        ],
      ),
    );
  }
}

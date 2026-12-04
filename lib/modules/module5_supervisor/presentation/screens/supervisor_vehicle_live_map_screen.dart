import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/map/map_style.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:intl/intl.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/shared/widgets/crew_avatar_stack.dart';

class SupervisorVehicleLiveMapScreen extends StatefulWidget {
  const SupervisorVehicleLiveMapScreen({
    super.key,
    required this.vehicleNo,
    this.title = 'Vehicle map',
    this.crew,
    this.driverName = '',
    this.operatorName = '',
    this.collectedStops = 0,
    this.totalStops = 0,
  });

  final String vehicleNo;
  final String title;
  final OperatorTripCrew? crew;
  final String driverName;
  final String operatorName;
  final int collectedStops;
  final int totalStops;

  @override
  State<SupervisorVehicleLiveMapScreen> createState() =>
      _SupervisorVehicleLiveMapScreenState();
}

class _SupervisorVehicleLiveMapScreenState
    extends State<SupervisorVehicleLiveMapScreen> {
  final MapController _map = MapController();

  bool _loading = true;
  String? _error;
  LatLng? _vehiclePoint;
  String _status = '';
  DateTime? _updatedAt;
  MapStyle _mapStyle = kDefaultMapStyle;

  @override
  void initState() {
    super.initState();
    MapStylePrefs.load().then((style) {
      if (mounted) setState(() => _mapStyle = style);
    });
    _load();
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dio = await authorizedDio();
      final response = await dio.get(ApiConfig.vehicleLiveApi);
      final raw = response.data;
      final list = raw is List ? raw : const [];
      Map? match;
      for (final item in list) {
        if (item is! Map) continue;
        final vehicleNo = item['vehicle_no']?.toString() ??
            item['VEHICLE_NO']?.toString() ??
            item['regNo']?.toString();
        if ((vehicleNo ?? '').trim().toLowerCase() ==
            widget.vehicleNo.trim().toLowerCase()) {
          match = item;
          break;
        }
      }
      if (match == null) {
        throw Exception('Vehicle not found');
      }
      final lat = _toDouble(match['lat'] ?? match['LAT'] ?? match['latitude']);
      final lng = _toDouble(match['lng'] ?? match['LON'] ?? match['longitude']);
      if (lat == null || lng == null || lat == 0 || lng == 0) {
        throw Exception('Vehicle location unavailable');
      }
      final ignition = match['ignitionStatus']?.toString().toLowerCase();
      final fallback = match['status']?.toString().toLowerCase();
      final speed = _toDouble(match['speed']) ?? 0;
      var status = 'No Data';
      if (ignition == 'off' || fallback == 'off') {
        status = 'Parked';
      } else if (ignition == 'on' && speed > 0) {
        status = 'Running';
      } else if (ignition == 'on') {
        status = 'Idle';
      } else if (speed > 0) {
        status = 'Running';
      } else if (speed == 0) {
        status = 'Parked';
      }
      if (!mounted) return;
      setState(() {
        _vehiclePoint = LatLng(lat, lng);
        _status = status;
        _loading = false;
        _updatedAt = DateTime.now();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_vehiclePoint != null) {
          _map.move(_vehiclePoint!, 16);
        }
      });
    } catch (e) {
      if (!mounted) return;
      final text = e.toString();
      setState(() {
        _error = text.contains('Vehicle not found')
            ? '${widget.vehicleNo} is not reporting GPS right now.'
            : text.contains('location unavailable')
                ? 'No recent location for ${widget.vehicleNo}.'
                : friendlyError(e, fallback: 'Could not locate the vehicle.');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = _vehiclePoint ?? const LatLng(11.0, 78.0);
    final ready = !_loading && _error == null;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar(
        title: widget.title,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_loading)
            const SLoading()
          else if (_error != null)
            Center(
              child: SEmpty.error(
                title: 'Vehicle not located',
                message: _error,
                onAction: _load,
              ),
            )
          else
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: center,
                initialZoom: 16,
                minZoom: 6,
                maxZoom: 18,
              ),
              children: [
                buildMapTileLayer(_mapStyle),
                if (_vehiclePoint != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _vehiclePoint!,
                        width: 52,
                        height: 52,
                        child: Container(
                          decoration: BoxDecoration(
                            color: SupervisorTheme.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: SupervisorTheme.softShadow,
                          ),
                          child: const Icon(
                            Icons.local_shipping_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          if (ready)
            Positioned(
              right: 12,
              bottom: 200 + bottom,
              child: Column(
                children: [
                  MapStyleToggle(
                    selected: _mapStyle,
                    onChanged: (style) => setState(() => _mapStyle = style),
                  ),
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: 'sup_vehicle_live_recenter',
                    tooltip: 'Centre on vehicle',
                    backgroundColor: SupervisorTheme.surface,
                    foregroundColor: SupervisorTheme.accent,
                    onPressed: () {
                      if (_vehiclePoint != null) _map.move(_vehiclePoint!, 16);
                    },
                    child: const Icon(Icons.center_focus_strong_rounded),
                  ),
                ],
              ),
            ),
          if (ready)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12 + bottom,
              child: _VehicleCard(
                vehicleNo: widget.vehicleNo,
                status: _status,
                crew: widget.crew,
                driverName: widget.driverName,
                operatorName: widget.operatorName,
                collectedStops: widget.collectedStops,
                totalStops: widget.totalStops,
                updatedAt: _updatedAt,
              ),
            ),
        ],
      ),
    );
  }
}

/// Bottom card: plate, Running / Idle / Parked pill, crew and stop progress
/// — each line only when that data exists (no more "0/0 stops").
class _VehicleCard extends StatelessWidget {
  const _VehicleCard({
    required this.vehicleNo,
    required this.status,
    required this.crew,
    required this.driverName,
    required this.operatorName,
    required this.collectedStops,
    required this.totalStops,
    required this.updatedAt,
  });

  final String vehicleNo;
  final String status;
  final OperatorTripCrew? crew;
  final String driverName;
  final String operatorName;
  final int collectedStops;
  final int totalStops;
  final DateTime? updatedAt;

  @override
  Widget build(BuildContext context) {
    final tone = switch (status.toLowerCase()) {
      'running' => SupervisorTone.done,
      'idle' => SupervisorTone.waiting,
      'parked' => SupervisorTone.neutral,
      _ => SupervisorTone.neutral,
    };
    final names = [
      if (driverName.isNotEmpty) driverName,
      if (operatorName.isNotEmpty) operatorName,
    ].join(' · ');
    final hasCrew = crew != null &&
        (crew!.driver != null ||
            crew!.operator != null ||
            crew!.extraOperators.isNotEmpty);

    return SCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SPlateChip(vehicleNo),
              const Spacer(),
              if (status.isNotEmpty)
                SPill(
                  label: status,
                  icon: tone.icon,
                  color: tone.color,
                  soft: tone.soft,
                ),
            ],
          ),
          if (hasCrew || names.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (hasCrew) ...[
                  CrewAvatarStack(
                    crew: crew!,
                    size: 30,
                    overlap: 15,
                    borderColor: SupervisorTheme.surface,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    names.isEmpty ? 'Crew' : names,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: SupervisorText.label
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          if (totalStops > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: collectedStops / totalStops,
                      minHeight: 8,
                      color: SupervisorTheme.success,
                      backgroundColor: SupervisorTheme.surfaceMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text('$collectedStops of $totalStops stops',
                    style: SupervisorText.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        color: SupervisorTheme.strongText)),
              ],
            ),
          ],
          if (updatedAt != null) ...[
            const SizedBox(height: 8),
            Text('Located at ${DateFormat('HH:mm').format(updatedAt!)}',
                style: SupervisorText.caption),
          ],
        ],
      ),
    );
  }
}

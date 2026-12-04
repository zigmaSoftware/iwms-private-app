import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';
import 'package:iwms_private_app/core/map/map_style.dart';
import 'package:intl/intl.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// A read-only route map for a single daily trip assignment: draws the ORS
/// route line, the ordered collection points (collected vs remaining), and the
/// vehicle's last known position. Backed by:
///   • GET daily-trip-collection-points/tracking/?trip_assignment_id=…
class SupervisorTripMapScreen extends StatefulWidget {
  const SupervisorTripMapScreen({
    super.key,
    required this.assignmentId,
    this.title = 'Trip route',
    this.driverName = '',
    this.vehicleNo = '',
    this.tripDate,
  });

  final String assignmentId;
  final String title;
  final String driverName;
  final String vehicleNo;
  final DateTime? tripDate;

  @override
  State<SupervisorTripMapScreen> createState() =>
      _SupervisorTripMapScreenState();
}

class _TripStop {
  _TripStop({
    required this.point,
    required this.name,
    required this.sequence,
    required this.collected,
  });
  final LatLng point;
  final String name;
  final int sequence;
  final bool collected;
}

class _SupervisorTripMapScreenState extends State<SupervisorTripMapScreen> {
  final MapController _map = MapController();

  bool _loading = true;
  String? _error;
  List<_TripStop> _stops = [];
  List<LatLng> _route = [];
  LatLng? _vehicle;
  MapStyle _mapStyle = kDefaultMapStyle;
  int _total = 0;
  int _completed = 0;

  /// The tracking call failed on the last load — the map may be missing the
  /// route and stops, so say so instead of showing a silently empty map.
  bool _trackingFailed = false;
  bool _refreshing = false;
  DateTime? _updatedAt;
  Timer? _autoRefresh;

  @override
  void initState() {
    super.initState();
    MapStylePrefs.load().then((style) {
      if (mounted) setState(() => _mapStyle = style);
    });
    _load();
    // Keep the vehicle and collected stops current while the map is open.
    _autoRefresh = Timer.periodic(
        const Duration(seconds: 30), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    super.dispose();
  }

  double? _toD(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  Future<void> _load({bool silent = false}) async {
    if (_refreshing) return;
    setState(() {
      if (silent) {
        _refreshing = true;
      } else {
        _loading = true;
        _error = null;
      }
    });
    try {
      final dio = await authorizedDio();
      var trackingFailed = false;

      // Preferred: the per-assignment tracking endpoint now returns the ORS
      // route geometry for this trip without loading every trip in the day.
      try {
        final tracking = await dio.get(
          '${ApiConfig.desktopBase}schedule-operations/daily-trip-collection-points/tracking/',
          queryParameters: {'trip_assignment_id': widget.assignmentId},
        );
        _parseTracking(tracking.data);
      } catch (_) {
        trackingFailed = true;
      }

      if (_vehicle == null && widget.vehicleNo.trim().isNotEmpty) {
        _vehicle = await _loadLiveVehiclePoint(dio);
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _trackingFailed = trackingFailed;
        _updatedAt = DateTime.now();
      });
      if (!silent) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _refreshing = false;
        if (!silent) {
          _error = friendlyError(e, fallback: 'Could not load the trip route.');
          _loading = false;
        } else {
          _trackingFailed = true;
        }
      });
    }
  }

  void _parseTracking(dynamic data) {
    if (data is! Map) return;

    final results = data['route_results'];
    final stops = <_TripStop>[];
    if (results is List) {
      for (final r in results) {
        if (r is! Map) continue;
        final cp = r['collection_point'];
        final customer = r['customer'];
        final lat = _toD(cp is Map
            ? cp['latitude']
            : customer is Map
                ? customer['latitude']
                : null);
        final lng = _toD(cp is Map
            ? cp['longitude']
            : customer is Map
                ? customer['longitude']
                : null);
        if (lat == null || lng == null) continue;
        final stopName = cp is Map
            ? cp['cp_name']?.toString()
            : customer is Map
                ? customer['customer_name']?.toString()
                : null;
        stops.add(_TripStop(
          point: LatLng(lat, lng),
          name: stopName ?? 'Stop',
          sequence: (r['sequence'] is num) ? (r['sequence'] as num).toInt() : 0,
          collected: r['is_collected'] == true ||
              (r['status']?.toString().toUpperCase() == 'COLLECTED'),
        ));
      }
    }
    stops.sort((a, b) => a.sequence.compareTo(b.sequence));

    final summary = data['summary'];
    final vt = data['vehicle_tracking'];
    final loc = vt is Map ? vt['current_location'] : null;
    LatLng? vehicle;
    if (loc is Map) {
      final lat = _toD(loc['latitude']);
      final lng = _toD(loc['longitude']);
      if (lat != null && lng != null) vehicle = LatLng(lat, lng);
    }

    _stops = stops;
    _route = _extractLineCoords(data['route_geojson']);
    _vehicle = vehicle;
    _total = (summary is Map && summary['total'] is num)
        ? (summary['total'] as num).toInt()
        : stops.length;
    _completed = (summary is Map && summary['completed'] is num)
        ? (summary['completed'] as num).toInt()
        : stops.where((s) => s.collected).length;
  }

  Future<LatLng?> _loadLiveVehiclePoint(dynamic dio) async {
    try {
      final response = await dio.get(ApiConfig.vehicleLiveApi);
      final raw = response.data;
      final list = raw is List ? raw : const [];
      for (final item in list) {
        if (item is! Map) continue;
        final vehicleNo = item['vehicle_no']?.toString() ??
            item['VEHICLE_NO']?.toString() ??
            item['regNo']?.toString();
        if ((vehicleNo ?? '').trim().toLowerCase() !=
            widget.vehicleNo.trim().toLowerCase()) {
          continue;
        }
        final lat = _toD(item['lat'] ?? item['LAT'] ?? item['latitude']);
        final lng = _toD(item['lng'] ?? item['LON'] ?? item['longitude']);
        if (lat == null || lng == null || lat == 0 || lng == 0) {
          return null;
        }
        return LatLng(lat, lng);
      }
    } catch (_) {}
    return null;
  }

  /// GeoJSON coords are [lng, lat]; handle LineString, Feature, and
  /// FeatureCollection shapes.
  List<LatLng> _extractLineCoords(dynamic geojson) {
    dynamic geometry = geojson;
    if (geojson is Map && geojson['type'] == 'FeatureCollection') {
      final features = geojson['features'];
      if (features is List && features.isNotEmpty && features.first is Map) {
        geometry = (features.first as Map)['geometry'];
      }
    } else if (geojson is Map && geojson['type'] == 'Feature') {
      geometry = geojson['geometry'];
    }
    if (geometry is! Map) return const [];
    final coords = geometry['coordinates'];
    final out = <LatLng>[];
    if (coords is List) {
      for (final c in coords) {
        if (c is List && c.length >= 2) {
          final lng = _toD(c[0]);
          final lat = _toD(c[1]);
          if (lat != null && lng != null) out.add(LatLng(lat, lng));
        }
      }
    }
    return out;
  }

  void _fit() {
    final pts = <LatLng>[
      ..._stops.map((s) => s.point),
      ..._route,
      if (_vehicle != null) _vehicle!,
    ];
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      _map.move(pts.first, 15);
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(pts),
        padding: const EdgeInsets.fromLTRB(48, 120, 48, 140),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar(
        title: widget.title,
        subtitle: widget.tripDate == null
            ? null
            : DateFormat('EEE, d MMM').format(widget.tripDate!),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading || _refreshing ? null : () => _load(silent: true),
            icon: _refreshing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: SupervisorTheme.accent))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const SLoading();
    if (_error != null) {
      return Center(child: SEmpty.error(message: _error!, onAction: _load));
    }

    final hasAnything = _stops.isNotEmpty || _vehicle != null;
    final center = _stops.isNotEmpty
        ? _stops.first.point
        : (_vehicle ?? const LatLng(11.0, 78.0));
    final nextSeq = _stops.where((s) => !s.collected).firstOrNull?.sequence;

    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: center,
            initialZoom: hasAnything ? 13 : 7,
            minZoom: 6,
            maxZoom: 18,
          ),
          children: [
            buildMapTileLayer(_mapStyle),
            if (_route.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    // Start the route from the vehicle/driver location when known.
                    points: _vehicle != null ? [_vehicle!, ..._route] : _route,
                    color: SupervisorTheme.accent,
                    borderColor: Colors.white,
                    borderStrokeWidth: 2.0,
                    strokeWidth: 5.0,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                for (final s in _stops)
                  Marker(
                    point: s.point,
                    width: 34,
                    height: 34,
                    child: _StopPin(
                      sequence: s.sequence,
                      collected: s.collected,
                      isNext: s.sequence == nextSeq && !s.collected,
                    ),
                  ),
                if (_vehicle != null)
                  Marker(
                    point: _vehicle!,
                    width: 42,
                    height: 42,
                    child: Container(
                      decoration: BoxDecoration(
                        color: SupervisorTheme.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: SupervisorTheme.softShadow,
                      ),
                      child: const Icon(Icons.local_shipping_rounded,
                          color: Colors.white, size: 20),
                    ),
                  ),
              ],
            ),
          ],
        ),
        if (_trackingFailed || !hasAnything)
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: SBanner(
              tone: _trackingFailed
                  ? SupervisorTone.problem
                  : SupervisorTone.neutral,
              message: _trackingFailed
                  ? 'Could not load live tracking for this trip. The map may be incomplete.'
                  : 'No stop locations or vehicle position for this trip yet.',
              actionLabel: 'Retry',
              onAction: () => _load(silent: true),
            ),
          ),
        Positioned(
          right: 12,
          bottom: 164 + MediaQuery.viewPaddingOf(context).bottom,
          child: Column(
            children: [
              MapStyleToggle(
                selected: _mapStyle,
                onChanged: (style) => setState(() => _mapStyle = style),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'sup_trip_recenter',
                tooltip: 'Fit route',
                backgroundColor: SupervisorTheme.surface,
                foregroundColor: SupervisorTheme.accent,
                onPressed: _fit,
                child: const Icon(Icons.center_focus_strong_rounded),
              ),
            ],
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12 + MediaQuery.viewPaddingOf(context).bottom,
          child: _ProgressCard(
            driverName: widget.driverName,
            vehicleNo: widget.vehicleNo,
            completed: _completed,
            total: _total,
            updatedAt: _updatedAt,
          ),
        ),
      ],
    );
  }
}

/// Stop pin in the driver app's state colours: collected green, next blue,
/// pending grey.
class _StopPin extends StatelessWidget {
  const _StopPin({
    required this.sequence,
    required this.collected,
    required this.isNext,
  });

  final int sequence;
  final bool collected;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final color = collected
        ? SupervisorTheme.success
        : isNext
            ? SupervisorTheme.info
            : SupervisorTheme.mutedText;
    return Semantics(
      label: 'Stop $sequence, ${collected ? 'collected' : isNext ? 'next' : 'pending'}',
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: SupervisorTheme.softShadow,
        ),
        child: collected
            ? const Icon(Icons.check_rounded, color: Colors.white, size: 16)
            : Text(
                '$sequence',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.driverName,
    required this.vehicleNo,
    required this.completed,
    required this.total,
    required this.updatedAt,
  });

  final String driverName;
  final String vehicleNo;
  final int completed;
  final int total;
  final DateTime? updatedAt;

  @override
  Widget build(BuildContext context) {
    final remaining = (total - completed).clamp(0, total);
    final value = total == 0 ? 0.0 : completed / total;
    return SCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('$completed of $total stops collected',
                    style: SupervisorText.heading.copyWith(fontSize: 16)),
              ),
              SPill(
                label: remaining == 0 ? 'All done' : '$remaining left',
                color: remaining == 0
                    ? SupervisorTheme.success
                    : SupervisorTheme.warning,
                soft: remaining == 0
                    ? SupervisorTheme.successSoft
                    : SupervisorTheme.warningSoft,
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              color: SupervisorTheme.success,
              backgroundColor: SupervisorTheme.surfaceMuted,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (vehicleNo.isNotEmpty) ...[
                SPlateChip(vehicleNo),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  driverName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.caption.copyWith(fontSize: 14),
                ),
              ),
              if (updatedAt != null)
                Text('Updated ${DateFormat('HH:mm').format(updatedAt!)}',
                    style: SupervisorText.caption),
            ],
          ),
        ],
      ),
    );
  }
}

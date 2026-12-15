import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/map/map_style.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';
import 'package:intl/intl.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

class SupervisorAssignmentVehicleMarkerScreen extends StatefulWidget {
  const SupervisorAssignmentVehicleMarkerScreen({
    super.key,
    required this.assignmentId,
    this.title = 'Vehicle location',
  });

  final String assignmentId;
  final String title;

  @override
  State<SupervisorAssignmentVehicleMarkerScreen> createState() =>
      _SupervisorAssignmentVehicleMarkerScreenState();
}

class _SupervisorAssignmentVehicleMarkerScreenState
    extends State<SupervisorAssignmentVehicleMarkerScreen> {
  final MapController _map = MapController();

  bool _loading = true;
  String? _error;
  LatLng? _point;
  String? _recordedAt;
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
      final response = await dio.get(
        ApiConfig.tripRouteGeometry,
        queryParameters: {'trip_assignment_id': widget.assignmentId},
      );
      final data = response.data;
      if (data is! Map) {
        throw Exception('Invalid response');
      }
      final vehicleTracking = data['vehicle_tracking'];
      final currentLocation =
          vehicleTracking is Map ? vehicleTracking['current_location'] : null;
      if (currentLocation is! Map) {
        throw Exception('Vehicle location unavailable');
      }
      final lat = _toDouble(currentLocation['latitude']);
      final lng = _toDouble(currentLocation['longitude']);
      if (lat == null || lng == null || lat == 0 || lng == 0) {
        throw Exception('Vehicle location unavailable');
      }
      if (!mounted) return;
      setState(() {
        _point = LatLng(lat, lng);
        _recordedAt = currentLocation['recorded_at']?.toString();
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_point != null) _map.move(_point!, 16);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'The vehicle has not reported a location for this trip yet.';
        _loading = false;
      });
    }
  }

  /// "Updated 5 min ago" from the server's `recorded_at`; falls back to
  /// the raw text if it doesn't parse.
  String get _recordedLabel {
    final raw = _recordedAt?.trim() ?? '';
    if (raw.isEmpty) return 'Last known position';
    final at = DateTime.tryParse(raw)?.toLocal();
    if (at == null) return 'Recorded at $raw';
    final ago = DateTime.now().difference(at);
    if (ago.inMinutes < 1) return 'Updated just now';
    if (ago.inMinutes < 60) return 'Updated ${ago.inMinutes} min ago';
    if (ago.inHours < 24) {
      return 'Updated ${ago.inHours} h ago · ${DateFormat('HH:mm').format(at)}';
    }
    return 'Updated ${DateFormat('d MMM, HH:mm').format(at)}';
  }

  bool get _stale {
    final at = DateTime.tryParse(_recordedAt ?? '');
    return at != null &&
        DateTime.now().difference(at.toLocal()) > const Duration(minutes: 15);
  }

  @override
  Widget build(BuildContext context) {
    final center = _point ?? const LatLng(11.0, 78.0);
    final ready = !_loading && _error == null;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(
        context,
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
                title: 'No location yet',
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
                if (_point != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _point!,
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
              bottom: 100 + bottom,
              child: Column(
                children: [
                  MapStyleToggle(
                    selected: _mapStyle,
                    onChanged: (style) => setState(() => _mapStyle = style),
                  ),
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: 'sup_assignment_marker_recenter',
                    tooltip: 'Centre on vehicle',
                    backgroundColor: SupervisorTheme.surface,
                    foregroundColor: SupervisorTheme.accent,
                    onPressed: () {
                      if (_point != null) _map.move(_point!, 16);
                    },
                    child: const Icon(Icons.center_focus_strong_rounded),
                  ),
                ],
              ),
            ),
          if (ready && _point != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12 + bottom,
              child: SCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    SIconSquare(
                      icon: Icons.my_location_rounded,
                      color: _stale
                          ? SupervisorTheme.warning
                          : SupervisorTheme.accent,
                      soft: _stale
                          ? SupervisorTheme.warningSoft
                          : SupervisorTheme.accentSoft,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_recordedLabel,
                              style: SupervisorText.label.copyWith(
                                  fontSize: 15, fontWeight: FontWeight.w700)),
                          if (_stale)
                            Text('Position may be out of date',
                                style: SupervisorText.caption
                                    .copyWith(color: SupervisorTheme.warning)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

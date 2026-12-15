import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:iwms_private_app/core/map/map_style.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Shows a single point (collection point or household) on the map — just
/// the location marker, no trip route/vehicle tracking.
class SupervisorPointLocationMapScreen extends StatefulWidget {
  const SupervisorPointLocationMapScreen({
    super.key,
    required this.title,
    required this.latitude,
    required this.longitude,
    this.subtitle,
  });

  final String title;
  final double latitude;
  final double longitude;
  final String? subtitle;

  @override
  State<SupervisorPointLocationMapScreen> createState() =>
      _SupervisorPointLocationMapScreenState();
}

class _SupervisorPointLocationMapScreenState
    extends State<SupervisorPointLocationMapScreen> {
  final MapController _map = MapController();
  MapStyle _mapStyle = kDefaultMapStyle;

  @override
  void initState() {
    super.initState();
    MapStylePrefs.load().then((style) {
      if (mounted) setState(() => _mapStyle = style);
    });
  }

  @override
  Widget build(BuildContext context) {
    final point = LatLng(widget.latitude, widget.longitude);
    final subtitle = widget.subtitle?.trim() ?? '';
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(context, title: widget.title),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: point,
              initialZoom: 16,
              minZoom: 6,
              maxZoom: 18,
            ),
            children: [
              buildMapTileLayer(_mapStyle),
              MarkerLayer(
                markers: [
                  Marker(
                    point: point,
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
                        Icons.location_on_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          Positioned(
            right: 12,
            bottom: (subtitle.isNotEmpty ? 96 : 16) + bottom,
            child: Column(
              children: [
                MapStyleToggle(
                  selected: _mapStyle,
                  onChanged: (style) => setState(() => _mapStyle = style),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'sup_point_location_recenter',
                  tooltip: 'Centre on point',
                  backgroundColor: SupervisorTheme.surface,
                  foregroundColor: SupervisorTheme.accent,
                  onPressed: () => _map.move(point, 16),
                  child: const Icon(Icons.center_focus_strong_rounded),
                ),
              ],
            ),
          ),
          if (subtitle.isNotEmpty)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12 + bottom,
              child: SCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    const SIconSquare(
                      icon: Icons.location_on_outlined,
                      color: SupervisorTheme.accent,
                      soft: SupervisorTheme.accentSoft,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(subtitle,
                          style: SupervisorText.label.copyWith(
                              fontSize: 15, fontWeight: FontWeight.w600)),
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

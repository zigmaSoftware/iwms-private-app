import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:iwms_private_app/core/env.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_point_location_map_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_point_status_sheet.dart';

const int _kPageSize = 20;

/// Collection points in the supervisor's scope: stat tiles that filter
/// (Total / Assigned / Unassigned / Serviced), search, today's status on
/// every row, a status sheet and a QR sheet with Share / Save.
class SupervisorCollectionPointsScreen extends StatefulWidget {
  const SupervisorCollectionPointsScreen({super.key});

  @override
  State<SupervisorCollectionPointsScreen> createState() =>
      _SupervisorCollectionPointsScreenState();
}

enum _PointFilter { all, assigned, unassigned, serviced }

class _SupervisorCollectionPointsScreenState
    extends State<SupervisorCollectionPointsScreen> {
  final SupervisorRepository _repo = SupervisorRepository();
  final TextEditingController _searchController = TextEditingController();

  bool _loading = true;
  String? _error;
  List<SupervisorCollectionPoint> _items = const [];
  _PointFilter _filter = _PointFilter.all;
  String _query = '';

  /// How many pages of [_kPageSize] are revealed ("Load more").
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _repo.fetchCollectionPoints();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _page = 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            friendlyError(e, fallback: 'Could not load collection points.');
        _loading = false;
      });
    }
  }

  void _setFilter(_PointFilter f) => setState(() {
        _filter = _filter == f ? _PointFilter.all : f;
        _page = 0;
      });

  List<SupervisorCollectionPoint> _applySearch(
      List<SupervisorCollectionPoint> items) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items
        .where((item) =>
            item.name.toLowerCase().contains(q) ||
            item.uniqueId.toLowerCase().contains(q) ||
            item.scopeLabel.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar(
        title: 'Collection points',
        subtitle: _loading ? null : '${_items.length} in your area',
      ),
      body: BlocBuilder<SupervisorBloc, SupervisorState>(
        builder: (context, state) {
          final assignmentMap = _buildAssignmentMap(state.assignments);
          final filtered = _applySearch(_applyFilter(_items, assignmentMap));
          final summary = _buildSummary(_items, assignmentMap);
          final visible =
              filtered.take((_page + 1) * _kPageSize).toList(growable: false);
          return RefreshIndicator(
            color: SupervisorTheme.accent,
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
              children: [
                _SummaryTiles(
                  summary: summary,
                  filter: _filter,
                  onFilter: _setFilter,
                ),
                const SizedBox(height: 12),
                SSearchField(
                  hint: 'Search name, ID or area',
                  controller: _searchController,
                  onChanged: (value) => setState(() {
                    _query = value;
                    _page = 0;
                  }),
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const SLoading(padding: EdgeInsets.only(top: 80))
                else if (_error != null)
                  SCard(child: SEmpty.error(message: _error!, onAction: _load))
                else ...[
                  SSectionHeader(
                    title: switch (_filter) {
                      _PointFilter.all => 'All points',
                      _PointFilter.assigned => 'On a trip today',
                      _PointFilter.unassigned => 'Not on a trip today',
                      _PointFilter.serviced => 'Collected today',
                    },
                    count: filtered.length,
                  ),
                  if (visible.isEmpty)
                    SCard(
                      child: SEmpty(
                        icon: Icons.delete_outline_rounded,
                        title: _query.isNotEmpty
                            ? 'No points match "$_query"'
                            : 'No collection points here',
                      ),
                    )
                  else
                    for (final item in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _pointCard(context, item, assignmentMap),
                      ),
                  if (visible.length < filtered.length)
                    SLoadMore(
                      loading: false,
                      label:
                          'Show more (${filtered.length - visible.length} left)',
                      onTap: () => setState(() => _page += 1),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _pointCard(
    BuildContext context,
    SupervisorCollectionPoint item,
    Map<String, List<_PointRecord>> assignmentMap,
  ) {
    final records = assignmentMap[item.uniqueId] ?? const [];
    final status = _resolveStatus(records);
    void openStatus() => _showStatusDialog(
          context,
          item: item,
          records: records,
        );
    return SCard(
      edgeColor: status.tone.color,
      onTap: openStatus,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.heading.copyWith(fontSize: 17),
                ),
              ),
              const SizedBox(width: 8),
              SPill(
                label: status.label,
                color: status.tone.color,
                soft: status.tone.soft,
                dot: true,
              ),
            ],
          ),
          if (item.scopeLabel.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(item.scopeLabel,
                style: SupervisorText.caption.copyWith(fontSize: 14)),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              SInfoChip(
                icon: Icons.delete_outline_rounded,
                label: item.binCount == 1 ? '1 bin' : '${item.binCount} bins',
              ),
              if (!item.isActive)
                const SPill(
                  label: 'Inactive',
                  color: SupervisorTheme.danger,
                  soft: SupervisorTheme.dangerSoft,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SSecondaryButton(
                  label: 'Status',
                  icon: Icons.fact_check_outlined,
                  expand: true,
                  onPressed: openStatus,
                ),
              ),
              if (item.binQrUrl.trim().isNotEmpty) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: SSecondaryButton(
                    label: 'QR code',
                    icon: Icons.qr_code_rounded,
                    expand: true,
                    onPressed: () => _showQrDialog(context, item),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Map<String, List<_PointRecord>> _buildAssignmentMap(
    List<SupervisorAssignment> assignments,
  ) {
    final out = <String, List<_PointRecord>>{};
    for (final assignment in assignments) {
      for (final stop in assignment.stops) {
        if (stop.isHousehold || (stop.entityId ?? '').isEmpty) continue;
        out.putIfAbsent(stop.entityId!, () => []).add(
              _PointRecord(assignment: assignment, stop: stop),
            );
      }
    }
    return out;
  }

  List<SupervisorCollectionPoint> _applyFilter(
    List<SupervisorCollectionPoint> items,
    Map<String, List<_PointRecord>> assignmentMap,
  ) {
    return items.where((item) {
      final records = assignmentMap[item.uniqueId] ?? const [];
      switch (_filter) {
        case _PointFilter.all:
          return true;
        case _PointFilter.assigned:
          return records.isNotEmpty;
        case _PointFilter.unassigned:
          return records.isEmpty;
        case _PointFilter.serviced:
          return records.any((record) => record.stop.isCollected);
      }
    }).toList();
  }

  _HeaderSummary _buildSummary(
    List<SupervisorCollectionPoint> items,
    Map<String, List<_PointRecord>> assignmentMap,
  ) {
    final assigned = items
        .where((item) => (assignmentMap[item.uniqueId] ?? const []).isNotEmpty)
        .length;
    final serviced = items
        .where((item) => (assignmentMap[item.uniqueId] ?? const [])
            .any((record) => record.stop.isCollected))
        .length;
    return _HeaderSummary(
      total: items.length,
      assigned: assigned,
      unassigned: items.length - assigned,
      serviced: serviced,
    );
  }

  _StatusInfo _resolveStatus(List<_PointRecord> records) {
    if (records.isEmpty) {
      return const _StatusInfo('Unassigned', SupervisorTone.neutral);
    }
    if (records
        .any((record) => record.stop.status.toLowerCase() == 'collect later')) {
      return const _StatusInfo('Collect later', SupervisorTone.waiting);
    }
    if (records.any((record) => _isFailure(record.stop.status))) {
      return const _StatusInfo('Not available', SupervisorTone.problem);
    }
    if (records.any((record) => record.stop.isCollected)) {
      return const _StatusInfo('Collected', SupervisorTone.done);
    }
    return const _StatusInfo('Assigned', SupervisorTone.running);
  }

  void _showStatusDialog(
    BuildContext context, {
    required SupervisorCollectionPoint item,
    required List<_PointRecord> records,
  }) {
    final lat = double.tryParse(item.latitude);
    final lng = double.tryParse(item.longitude);
    final hasLocation = lat != null && lng != null && lat != 0 && lng != 0;
    SupervisorPointStatusSheet.show(
      context,
      title: item.name,
      subtitle: item.scopeLabel,
      visits: records
          .map((record) => SupervisorPointVisit(
                stop: record.stop,
                tripCode: record.assignment.tripCode,
              ))
          .toList(),
      onViewMap: !hasLocation
          ? null
          : () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SupervisorPointLocationMapScreen(
                    title: item.name,
                    latitude: lat,
                    longitude: lng,
                    subtitle: item.scopeLabel,
                  ),
                ),
              );
            },
    );
  }

  void _showQrDialog(BuildContext context, SupervisorCollectionPoint item) {
    final hasLocation = item.latitude.trim().isNotEmpty &&
        item.longitude.trim().isNotEmpty;
    SSheet.show<void>(
      context,
      builder: (_) => _QrSheet(
        title: item.name,
        qrUrl: _resolveMediaUrl(item.binQrUrl),
        fileName: 'QR_${item.uniqueId}',
        details: [
          _DialogDetail(label: 'Collection point ID', value: item.uniqueId),
          _DialogDetail(label: 'Area', value: item.scopeLabel),
          _DialogDetail(label: 'Bins', value: '${item.binCount}'),
          if (hasLocation)
            _DialogDetail(
                label: 'Location', value: '${item.latitude}, ${item.longitude}'),
        ],
      ),
    );
  }
}

class _PointRecord {
  const _PointRecord({
    required this.assignment,
    required this.stop,
  });

  final SupervisorAssignment assignment;
  final SupervisorStop stop;
}

class _HeaderSummary {
  const _HeaderSummary({
    required this.total,
    required this.assigned,
    required this.unassigned,
    required this.serviced,
  });

  final int total;
  final int assigned;
  final int unassigned;
  final int serviced;
}

class _StatusInfo {
  const _StatusInfo(this.label, this.tone);

  final String label;
  final SupervisorTone tone;
}

/// Total / Assigned / Unassigned / Serviced — each tile filters the list;
/// tapping the selected tile again clears the filter.
class _SummaryTiles extends StatelessWidget {
  const _SummaryTiles({
    required this.summary,
    required this.filter,
    required this.onFilter,
  });

  final _HeaderSummary summary;
  final _PointFilter filter;
  final ValueChanged<_PointFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    Widget tile(_PointFilter f, String label, int n, Color color, IconData icon) =>
        SStatTile(
          value: '$n',
          label: label,
          color: color,
          icon: icon,
          selected: filter == f,
          onTap: () => onFilter(f),
        );
    return Column(
      children: [
        SStatRow(children: [
          tile(_PointFilter.all, 'Total', summary.total,
              SupervisorTheme.strongText, Icons.apps_rounded),
          tile(_PointFilter.assigned, 'Assigned', summary.assigned,
              SupervisorTheme.info, Icons.assignment_turned_in_outlined),
        ]),
        const SizedBox(height: 8),
        SStatRow(children: [
          tile(_PointFilter.unassigned, 'Unassigned', summary.unassigned,
              SupervisorTheme.mutedText, Icons.hourglass_empty_rounded),
          tile(_PointFilter.serviced, 'Serviced', summary.serviced,
              SupervisorTheme.success, Icons.check_circle_outline_rounded),
        ]),
      ],
    );
  }
}

/// Bin QR with its details and Share / Save image actions.
class _QrSheet extends StatelessWidget {
  const _QrSheet({
    required this.title,
    required this.qrUrl,
    required this.fileName,
    required this.details,
  });

  final String title;
  final String qrUrl;
  final String fileName;
  final List<_DialogDetail> details;

  @override
  Widget build(BuildContext context) {
    return SSheet(
      title: title,
      subtitle: 'Collection point QR',
      actions: Row(
        children: [
          Expanded(
            child: SSecondaryButton(
              label: 'Save image',
              icon: Icons.download_rounded,
              expand: true,
              onPressed: () => shareImageFromUrl(context,
                  url: qrUrl, fileName: fileName),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SPrimaryButton(
              label: 'Share',
              icon: Icons.share_rounded,
              expand: true,
              onPressed: () => shareImageFromUrl(context,
                  url: qrUrl, fileName: fileName, text: title),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 220,
              height: 220,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: SupervisorTheme.cardRadius,
                border: Border.all(color: SupervisorTheme.hairline),
              ),
              child: Image.network(
                qrUrl,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Center(
                  child: Icon(Icons.qr_code_rounded,
                      size: 72, color: SupervisorTheme.mutedText),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SCard(
            color: SupervisorTheme.surfaceMuted,
            child: Column(
              children: [
                for (final d in details)
                  SKeyValueRow(label: d.label, value: d.value),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DialogDetail {
  const _DialogDetail({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;
}

bool _isFailure(String status) {
  final normalized = status.trim().toLowerCase();
  return normalized == 'not available' ||
      normalized == 'skipped' ||
      normalized == 'missed' ||
      normalized == 'not collected';
}

String _resolveMediaUrl(String path) {
  final clean = path.replaceAll('\\', '/');
  if (clean.startsWith('http')) return clean;
  if (clean.startsWith('/')) return '$kOperatorProfileBaseUrl$clean';
  return '$kOperatorProfileBaseUrl/media/$clean';
}

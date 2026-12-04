import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:iwms_private_app/core/env.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_point_location_map_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/customer_qr_template_card.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_point_status_sheet.dart';

const int _kHouseholdPageSize = 20;

/// Households in the supervisor's scope: stat tiles that filter, search,
/// today's status on every row, call, a status sheet and the door-sticker
/// QR sheet with Share / Save image.
class SupervisorHouseholdsScreen extends StatefulWidget {
  const SupervisorHouseholdsScreen({super.key});

  @override
  State<SupervisorHouseholdsScreen> createState() =>
      _SupervisorHouseholdsScreenState();
}

enum _HouseholdFilter { all, assigned, unassigned, serviced }

class _SupervisorHouseholdsScreenState
    extends State<SupervisorHouseholdsScreen> {
  final SupervisorRepository _repo = SupervisorRepository();
  final TextEditingController _searchController = TextEditingController();

  bool _loading = true;
  String? _error;
  List<SupervisorHousehold> _items = const [];
  _HouseholdFilter _filter = _HouseholdFilter.all;
  String _query = '';

  /// How many pages of [_kHouseholdPageSize] are revealed ("Load more").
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
      final items = await _repo.fetchHouseholds();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _page = 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e, fallback: 'Could not load households.');
        _loading = false;
      });
    }
  }

  void _setFilter(_HouseholdFilter f) => setState(() {
        _filter = _filter == f ? _HouseholdFilter.all : f;
        _page = 0;
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar(
        title: 'Households',
        subtitle: _loading ? null : '${_items.length} in your area',
      ),
      body: BlocBuilder<SupervisorBloc, SupervisorState>(
        builder: (context, state) {
          final assignmentMap = _buildAssignmentMap(state.assignments);
          final filtered = _applySearch(_applyFilter(_items, assignmentMap));
          final summary = _buildSummary(_items, assignmentMap);
          final visible = filtered
              .take((_page + 1) * _kHouseholdPageSize)
              .toList(growable: false);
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
                  hint: 'Search name, customer ID, phone, address',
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
                      _HouseholdFilter.all => 'All households',
                      _HouseholdFilter.assigned => 'On a trip today',
                      _HouseholdFilter.unassigned => 'Not on a trip today',
                      _HouseholdFilter.serviced => 'Collected today',
                    },
                    count: filtered.length,
                  ),
                  if (visible.isEmpty)
                    SCard(
                      child: SEmpty(
                        icon: Icons.home_outlined,
                        title: _query.isNotEmpty
                            ? 'No households match "$_query"'
                            : 'No households here',
                      ),
                    )
                  else
                    for (final item in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _householdCard(context, item, assignmentMap),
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

  Widget _householdCard(
    BuildContext context,
    SupervisorHousehold item,
    Map<String, List<_HouseholdRecord>> assignmentMap,
  ) {
    final records = assignmentMap[item.uniqueId] ?? const [];
    final status = _resolveStatus(records);
    void openStatus() => _showStatusDialog(
          context,
          item: item,
          records: records,
        );
    final phone = item.contactNo.trim();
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
          if (item.address.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(item.address,
                style: SupervisorText.caption.copyWith(fontSize: 14)),
          ],
          if (item.scopeLabel.trim().isNotEmpty)
            Text(item.scopeLabel, style: SupervisorText.caption),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (item.customerId.isNotEmpty)
                SInfoChip(icon: Icons.badge_outlined, label: item.customerId),
              if (item.isBulkGenerator)
                const SPill(
                  label: 'Bulk generator',
                  color: SupervisorTheme.warning,
                  soft: SupervisorTheme.warningSoft,
                ),
              if (item.isWithoutQr)
                const SPill(
                  label: 'No QR',
                  color: SupervisorTheme.mutedText,
                  soft: SupervisorTheme.surfaceMuted,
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
              if (item.qrCodeUrl.trim().isNotEmpty) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: SSecondaryButton(
                    label: 'QR sticker',
                    icon: Icons.qr_code_rounded,
                    expand: true,
                    onPressed: () => _showQrDialog(context, item: item),
                  ),
                ),
              ],
              if (phone.isNotEmpty) ...[
                const SizedBox(width: 6),
                SCallButton(phone: phone, tooltip: 'Call ${item.name}'),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Map<String, List<_HouseholdRecord>> _buildAssignmentMap(
    List<SupervisorAssignment> assignments,
  ) {
    final out = <String, List<_HouseholdRecord>>{};
    for (final assignment in assignments) {
      for (final stop in assignment.stops) {
        if (!stop.isHousehold || (stop.entityId ?? '').isEmpty) continue;
        out.putIfAbsent(stop.entityId!, () => []).add(
              _HouseholdRecord(assignment: assignment, stop: stop),
            );
      }
    }
    return out;
  }

  List<SupervisorHousehold> _applyFilter(
    List<SupervisorHousehold> items,
    Map<String, List<_HouseholdRecord>> assignmentMap,
  ) {
    return items.where((item) {
      final records = assignmentMap[item.uniqueId] ?? const [];
      switch (_filter) {
        case _HouseholdFilter.all:
          return true;
        case _HouseholdFilter.assigned:
          return records.isNotEmpty;
        case _HouseholdFilter.unassigned:
          return records.isEmpty;
        case _HouseholdFilter.serviced:
          return records.any((record) => record.stop.isCollected);
      }
    }).toList();
  }

  List<SupervisorHousehold> _applySearch(List<SupervisorHousehold> items) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((item) {
      return item.name.toLowerCase().contains(q) ||
          item.customerId.toLowerCase().contains(q) ||
          item.contactNo.toLowerCase().contains(q) ||
          item.address.toLowerCase().contains(q) ||
          item.wardName.toLowerCase().contains(q) ||
          item.zoneName.toLowerCase().contains(q);
    }).toList();
  }

  _HeaderSummary _buildSummary(
    List<SupervisorHousehold> items,
    Map<String, List<_HouseholdRecord>> assignmentMap,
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

  _StatusInfo _resolveStatus(List<_HouseholdRecord> records) {
    if (records.isEmpty) {
      return const _StatusInfo('Unassigned', SupervisorTone.neutral);
    }
    if (records.any(
      (record) => record.stop.status.toLowerCase() == 'collect later',
    )) {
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
    required SupervisorHousehold item,
    required List<_HouseholdRecord> records,
  }) {
    final lat = double.tryParse(item.latitude);
    final lng = double.tryParse(item.longitude);
    final hasLocation = lat != null && lng != null && lat != 0 && lng != 0;
    SupervisorPointStatusSheet.show(
      context,
      title: item.name,
      subtitle: item.address.trim().isNotEmpty ? item.address : item.scopeLabel,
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
                    subtitle: item.address.trim().isNotEmpty
                        ? item.address
                        : item.scopeLabel,
                  ),
                ),
              );
            },
    );
  }

  void _showQrDialog(
    BuildContext context, {
    required SupervisorHousehold item,
  }) {
    SSheet.show<void>(context, builder: (_) => _QrSheet(item: item));
  }
}

class _HouseholdRecord {
  const _HouseholdRecord({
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
  final _HouseholdFilter filter;
  final ValueChanged<_HouseholdFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    Widget tile(_HouseholdFilter f, String label, int n, Color color,
            IconData icon) =>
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
          tile(_HouseholdFilter.all, 'Total', summary.total,
              SupervisorTheme.strongText, Icons.apps_rounded),
          tile(_HouseholdFilter.assigned, 'Assigned', summary.assigned,
              SupervisorTheme.info, Icons.assignment_turned_in_outlined),
        ]),
        const SizedBox(height: 8),
        SStatRow(children: [
          tile(_HouseholdFilter.unassigned, 'Unassigned', summary.unassigned,
              SupervisorTheme.mutedText, Icons.hourglass_empty_rounded),
          tile(_HouseholdFilter.serviced, 'Serviced', summary.serviced,
              SupervisorTheme.success, Icons.check_circle_outline_rounded),
        ]),
      ],
    );
  }
}

/// The same door-sticker template the web admin prints (see
/// [CustomerQrTemplateCard]) with Share / Save image. The rendered sticker is
/// captured as a PNG so what is shared matches what is shown; if the capture
/// fails (e.g. QR image not loaded yet) it falls back to the bare QR image.
class _QrSheet extends StatefulWidget {
  const _QrSheet({required this.item});

  final SupervisorHousehold item;

  @override
  State<_QrSheet> createState() => _QrSheetState();
}

class _QrSheetState extends State<_QrSheet> {
  final GlobalKey _stickerKey = GlobalKey();
  bool _busy = false;

  String get _fileName {
    final id = widget.item.customerId.isNotEmpty
        ? widget.item.customerId
        : widget.item.uniqueId;
    return 'QR_Sticker_$id';
  }

  Future<void> _share({String? text}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final boundary = _stickerKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      final image = await boundary?.toImage(pixelRatio: 3);
      final data = await image?.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      if (data != null) {
        await shareImageBytes(context,
            bytes: data.buffer.asUint8List(), fileName: _fileName, text: text);
      } else {
        await shareImageFromUrl(context,
            url: _resolveMediaUrl(widget.item.qrCodeUrl),
            fileName: _fileName,
            text: text);
      }
    } catch (_) {
      if (!mounted) return;
      await shareImageFromUrl(context,
          url: _resolveMediaUrl(widget.item.qrCodeUrl),
          fileName: _fileName,
          text: text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return SSheet(
      title: item.name,
      subtitle: 'Door QR sticker — same as the printed one',
      actions: Row(
        children: [
          Expanded(
            child: SSecondaryButton(
              label: 'Save image',
              icon: Icons.download_rounded,
              expand: true,
              onPressed: _busy ? null : () => _share(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SPrimaryButton(
              label: 'Share',
              icon: Icons.share_rounded,
              expand: true,
              busy: _busy,
              onPressed: _busy ? null : () => _share(text: item.name),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: RepaintBoundary(
              key: _stickerKey,
              child: CustomerQrTemplateCard(
                household: item,
                qrImageUrl: _resolveMediaUrl(item.qrCodeUrl),
              ),
            ),
          ),
          if (item.contactNo.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            SCard(
              color: SupervisorTheme.surfaceMuted,
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: SPersonRow(
                name: item.name,
                subtitle: item.contactNo,
                phone: item.contactNo,
                dense: true,
              ),
            ),
          ],
        ],
      ),
    );
  }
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


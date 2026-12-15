import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/core/env.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_waste_vehicle_sheet.dart';

enum _WasteRange { day, week, month, custom }

/// "Waste collected" on the Today tab: Day / Week / Month / Custom with ‹ ›
/// period stepping, the period total, ONE stacked composition bar (wet / dry
/// / each other stream) whose legend rows open the per-vehicle sheet, and —
/// behind its env flag — the bin / household source split.
class SupervisorWasteSummaryCards extends StatefulWidget {
  const SupervisorWasteSummaryCards(
      {super.key,
      this.compact = false,
      this.refreshToken,
      this.showHeader = true});

  final bool compact;

  /// False inside the breakdown sheet, whose title already says it.
  final bool showHeader;
  final DateTime? refreshToken;

  @override
  State<SupervisorWasteSummaryCards> createState() =>
      _SupervisorWasteSummaryCardsState();
}

class _SupervisorWasteSummaryCardsState
    extends State<SupervisorWasteSummaryCards> {
  final SupervisorRepository _repo = getIt<SupervisorRepository>();

  bool _loading = true;
  String? _error;
  List<SupervisorWasteEvent> _events = const [];

  _WasteRange _range = _WasteRange.day;
  DateTime _anchorDate = DateTime.now();
  DateTimeRange? _customRange;

  /// Compact row only: today's split shown in place.
  bool _compactOpen = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SupervisorWasteSummaryCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      if (widget.compact) _anchorDate = DateTime.now();
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final (start, exclusiveEnd) = _window();
      final data = await _repo.fetchWasteEvents(
        from: start,
        to: exclusiveEnd.subtract(const Duration(days: 1)),
      );

      if (!mounted) return;

      setState(() {
        _events = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = friendlyError(e, fallback: 'Could not load waste data.');
        _loading = false;
      });
    }
  }

  DateTime _startOfWeek(DateTime date) {
    return DateTime(
      date.year,
      date.month,
      date.day - (date.weekday - 1),
    );
  }

  (DateTime, DateTime) _window() {
    switch (_range) {
      case _WasteRange.day:
        final start = DateTime(
          _anchorDate.year,
          _anchorDate.month,
          _anchorDate.day,
        );

        return (
          start,
          start.add(const Duration(days: 1)),
        );

      case _WasteRange.week:
        final start = _startOfWeek(_anchorDate);

        return (
          start,
          start.add(const Duration(days: 7)),
        );

      case _WasteRange.month:
        final start = DateTime(
          _anchorDate.year,
          _anchorDate.month,
        );

        final end = DateTime(
          _anchorDate.year,
          _anchorDate.month + 1,
        );

        return (start, end);

      case _WasteRange.custom:
        final range = _customRange;

        if (range == null) {
          final start = DateTime(
            _anchorDate.year,
            _anchorDate.month,
            _anchorDate.day,
          );

          return (
            start,
            start.add(const Duration(days: 1)),
          );
        }

        return (
          DateTime(
            range.start.year,
            range.start.month,
            range.start.day,
          ),
          DateTime(
            range.end.year,
            range.end.month,
            range.end.day,
          ).add(const Duration(days: 1)),
        );
    }
  }

  List<SupervisorWasteEvent> _eventsInWindow() {
    final (start, end) = _window();

    return _events.where((event) {
      return !event.date.isBefore(start) && event.date.isBefore(end);
    }).toList();
  }

  /// kg below 1000, tonnes (2dp) at/above — so a normal day/week's real
  /// weight reads as a legible whole-ish kg number instead of "0.32 t".
  String _fmt(double kg) {
    if (kg < 1000) {
      return '${kg.toStringAsFixed(kg == kg.roundToDouble() ? 0 : 1)} kg';
    }
    final tonnes = kg / 1000;
    return '${tonnes.toStringAsFixed(2)} t';
  }

  String _headerLabel() {
    switch (_range) {
      case _WasteRange.day:
        return DateFormat('d MMM yyyy').format(_anchorDate);

      case _WasteRange.week:
        final start = _startOfWeek(_anchorDate);
        final end = start.add(const Duration(days: 6));

        return '${DateFormat('d MMM').format(start)} – '
            '${DateFormat('d MMM').format(end)}';

      case _WasteRange.month:
        return DateFormat('MMMM yyyy').format(_anchorDate);

      case _WasteRange.custom:
        final range = _customRange;

        if (range == null) {
          return DateFormat('d MMM yyyy').format(_anchorDate);
        }

        return '${DateFormat('d MMM').format(range.start)} – '
            '${DateFormat('d MMM').format(range.end)}';
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: now,
      initialDateRange: _customRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 6)),
            end: now,
          ),
    );

    if (picked == null || !mounted) return;

    setState(() {
      _customRange = picked;
      _range = _WasteRange.custom;
      _anchorDate = picked.end;
    });
    _load();
  }

  // ── Period stepping ────────────────────────────────────────────────

  bool get _canStep => _range != _WasteRange.custom;

  DateTime _shifted(int dir) => switch (_range) {
        _WasteRange.day =>
          DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day + dir),
        _WasteRange.week => DateTime(
            _anchorDate.year, _anchorDate.month, _anchorDate.day + 7 * dir),
        _WasteRange.month =>
          DateTime(_anchorDate.year, _anchorDate.month + dir, 1),
        _WasteRange.custom => _anchorDate,
      };

  /// No stepping into periods that haven't started yet.
  bool get _canGoNext {
    if (!_canStep) return false;
    final (_, end) = _window();
    final now = DateTime.now();
    return end.isBefore(DateTime(now.year, now.month, now.day + 1));
  }

  void _step(int dir) {
    setState(() => _anchorDate = _shifted(dir));
    _load();
  }

  void _setRange(_WasteRange r) {
    if (r == _WasteRange.custom) {
      _pickCustomRange();
      return;
    }
    if (r == _range) return;
    setState(() {
      _range = r;
      _anchorDate = DateTime.now();
    });
    _load();
  }

  static const _otherColors = [
    SupervisorTheme.warning,
    SupervisorTheme.accent,
    SupervisorTheme.chartFill,
    SupervisorTheme.neutral,
  ];

  void _openFull(BuildContext context) {
    if (_error != null) {
      _load();
      return;
    }
    final bloc = context.read<SupervisorBloc>();
    SSheet.show<void>(
      context,
      builder: (_) => BlocProvider<SupervisorBloc>.value(
        value: bloc,
        child: const SSheet(
          title: 'Waste collected',
          child: SupervisorWasteSummaryCards(showHeader: false),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SupervisorBloc>().state;
    final events = _withAssignmentFallback(
      apiEvents: _eventsInWindow(),
      assignments: state.assignments,
    );

    double sum(bool Function(SupervisorWasteEvent) f) =>
        events.where(f).fold<double>(0, (s, e) => s + e.weightKg);

    final totalKg = sum((_) => true);

    // Composition segments. With the wet/dry flag on, Wet and Dry lead and
    // every other stream follows by weight; otherwise every type by weight.
    final segments = <_Segment>[];
    if (kShowWetDryKpiCards) {
      segments.add(_Segment('Wet waste', sum((e) => e.isWet),
          SupervisorTheme.success, (e) => e.isWet));
      segments.add(_Segment('Dry waste', sum((e) => e.isDry),
          SupervisorTheme.info, (e) => e.isDry));
      final others = <String, double>{};
      for (final e in events.where((e) => !e.isWet && !e.isDry)) {
        final label = e.wasteTypeName.trim().isEmpty
            ? 'Unspecified'
            : e.wasteTypeName.trim();
        others[label] = (others[label] ?? 0) + e.weightKg;
      }
      final rows = others.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final (i, r) in rows.indexed) {
        segments.add(_Segment(
          r.key,
          r.value,
          _otherColors[i % _otherColors.length],
          (e) =>
              !e.isWet &&
              !e.isDry &&
              (e.wasteTypeName.trim().isEmpty
                      ? 'Unspecified'
                      : e.wasteTypeName.trim()) ==
                  r.key,
        ));
      }
    } else {
      final all = <String, double>{};
      for (final e in events) {
        all[e.displayTypeName] = (all[e.displayTypeName] ?? 0) + e.weightKg;
      }
      final rows = all.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      const palette = [
        SupervisorTheme.success,
        SupervisorTheme.info,
        ..._otherColors,
      ];
      for (final (i, r) in rows.indexed) {
        segments.add(_Segment(r.key, r.value, palette[i % palette.length],
            (e) => e.displayTypeName == r.key));
      }
    }

    if (widget.compact) {
      // One quiet row with today's total. Tapping it opens the split in
      // place (no sheet to dismiss); other periods are one link further.
      final shown = segments.where((x) => x.kg > 0).toList();
      final failed = _error != null;
      final open = _compactOpen && !failed && !_loading;
      return SCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: SupervisorTheme.cardRadius,
              onTap: failed || _loading
                  ? null
                  : () => setState(() => _compactOpen = !_compactOpen),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: Row(
                    children: [
                      const SIconSquare(
                        icon: Icons.scale_rounded,
                        color: SupervisorTheme.success,
                        soft: SupervisorTheme.successSoft,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('Collected today',
                            style: SupervisorText.label.copyWith(
                                color: SupervisorTheme.mutedText)),
                      ),
                      if (failed)
                        TextButton(onPressed: _load, child: const Text('Retry'))
                      else ...[
                        Text(
                          _loading ? '—' : _fmt(totalKg),
                          style: SupervisorText.heading.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ]),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                            open
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            color: SupervisorTheme.faintText),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (totalKg > 0) ...[
                      _StackedBar(
                        total: totalKg,
                        parts: [for (final x in shown) (x.kg, x.color)],
                      ),
                      const SizedBox(height: 4),
                      for (final x in shown)
                        _LegendRow(
                          label: x.label,
                          value: _fmt(x.kg),
                          pct: x.kg / totalKg,
                          color: x.color,
                        ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text('Nothing weighed yet today',
                            style: SupervisorText.caption),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _openFull(context),
                        icon: const Icon(Icons.date_range_rounded, size: 18),
                        label: const Text('Other days and vehicles'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    final binKg = sum((e) => e.isBin);
    final householdKg = sum((e) => e.isHousehold);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) const SSectionHeader(title: 'Waste collected'),
        SSegmented<_WasteRange>(
          selected: _range,
          onChanged: _setRange,
          segments: const [
            SSegment(_WasteRange.day, 'Day'),
            SSegment(_WasteRange.week, 'Week'),
            SSegment(_WasteRange.month, 'Month'),
            SSegment(_WasteRange.custom, 'Custom'),
          ],
        ),
        const SizedBox(height: 8),
        _periodBar(),
        const SizedBox(height: 8),
        if (_loading)
          const SCard(child: SLoading(padding: EdgeInsets.all(28)))
        else if (_error != null)
          SBanner(
            message: _error!,
            tone: SupervisorTone.problem,
            actionLabel: 'Retry',
            onAction: _load,
          )
        else
          SCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_fmt(totalKg), style: SupervisorText.display),
                          const SizedBox(height: 2),
                          Text(
                            totalKg <= 0
                                ? 'Nothing weighed in this period'
                                : 'Total weighed · ${events.length} '
                                    'collection${events.length == 1 ? '' : 's'}',
                            style: SupervisorText.caption,
                          ),
                        ],
                      ),
                    ),
                    if (totalKg > 0)
                      STextButton(
                        label: 'By vehicle',
                        icon: Icons.local_shipping_outlined,
                        onPressed: () => showSupervisorWasteVehicleSheet(
                          context,
                          title: 'All collections',
                          accentColor: SupervisorTheme.accent,
                          events: events,
                          matches: (_) => true,
                        ),
                      ),
                  ],
                ),
                if (totalKg > 0) ...[
                  const SizedBox(height: 14),
                  _StackedBar(
                    total: totalKg,
                    parts: [
                      for (final seg in segments)
                        if (seg.kg > 0) (seg.kg, seg.color),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final seg in segments)
                    if (seg.kg > 0 || segments.indexOf(seg) < 2)
                      _LegendRow(
                        label: seg.label,
                        value: _fmt(seg.kg),
                        pct: totalKg > 0 ? seg.kg / totalKg : 0,
                        color: seg.color,
                        onTap: seg.kg <= 0
                            ? null
                            : () => showSupervisorWasteVehicleSheet(
                                  context,
                                  title: '${seg.label} collections',
                                  accentColor: seg.color,
                                  events: events,
                                  matches: seg.matches,
                                ),
                      ),
                ],
                if (kShowBinHouseholdKpiCards && totalKg > 0) ...[
                  const Divider(height: 20, color: SupervisorTheme.hairline),
                  const Text('By source', style: SupervisorText.label),
                  const SizedBox(height: 4),
                  _LegendRow(
                    label: 'Bins',
                    icon: Icons.delete_outline_rounded,
                    value: _fmt(binKg),
                    pct: binKg / totalKg,
                    color: SupervisorTheme.accent,
                    onTap: binKg <= 0
                        ? null
                        : () => showSupervisorWasteVehicleSheet(
                              context,
                              title: 'Bin collections',
                              accentColor: SupervisorTheme.accent,
                              events: events,
                              matches: (e) => e.isBin,
                            ),
                  ),
                  _LegendRow(
                    label: 'Households',
                    icon: Icons.home_outlined,
                    value: _fmt(householdKg),
                    pct: householdKg / totalKg,
                    color: SupervisorTheme.warning,
                    onTap: householdKg <= 0
                        ? null
                        : () => showSupervisorWasteVehicleSheet(
                              context,
                              title: 'Household collections',
                              accentColor: SupervisorTheme.warning,
                              events: events,
                              matches: (e) => e.isHousehold,
                            ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  /// "‹  12 Mar 2026  ›" — or the custom range with an Edit action.
  Widget _periodBar() {
    Widget arrow(IconData icon, String tip, VoidCallback? onTap) => SizedBox(
          width: SupervisorTheme.minTap,
          height: SupervisorTheme.minTap,
          child: IconButton(
            tooltip: tip,
            onPressed: onTap,
            icon: Icon(icon, size: 26),
            color: SupervisorTheme.strongText,
            disabledColor: SupervisorTheme.inputLine,
          ),
        );
    return Row(
      children: [
        if (_canStep)
          arrow(Icons.chevron_left_rounded, 'Previous', () => _step(-1)),
        Expanded(
          child: Text(
            _headerLabel(),
            textAlign: _canStep ? TextAlign.center : TextAlign.start,
            style: SupervisorText.label.copyWith(fontSize: 16),
          ),
        ),
        if (_canStep)
          arrow(Icons.chevron_right_rounded, 'Next',
              _canGoNext ? () => _step(1) : null)
        else
          STextButton(
            label: 'Change dates',
            icon: Icons.date_range_rounded,
            onPressed: _pickCustomRange,
          ),
      ],
    );
  }

  List<SupervisorWasteEvent> _withAssignmentFallback({
    required List<SupervisorWasteEvent> apiEvents,
    required List<SupervisorAssignment> assignments,
  }) {
    final (start, end) = _window();
    final events = [...apiEvents];

    double apiKgFor(String assignmentId) => apiEvents
        .where((event) => event.tripAssignmentId == assignmentId)
        .fold<double>(0, (sum, event) => sum + event.weightKg);

    for (final assignment in assignments) {
      final date = assignment.tripDate;
      if (date == null || date.isBefore(start) || !date.isBefore(end)) {
        continue;
      }

      final assignmentKg = assignment.totalCollectedWeightKg;
      if (assignmentKg <= 0) continue;

      final alreadyCounted = apiKgFor(assignment.uniqueId);
      final missingKg = assignmentKg - alreadyCounted;
      if (missingKg <= 0.01) continue;

      SupervisorStop? collectedStop;
      for (final stop in assignment.stops) {
        if (stop.isCollected && (stop.collectedWeightKg ?? 0) > 0) {
          collectedStop = stop;
          break;
        }
      }

      final wasteType = assignment.wasteTypeName.trim().isNotEmpty
          ? assignment.wasteTypeName.trim()
          : 'Collected Waste';
      events.add(
        SupervisorWasteEvent(
          date: collectedStop?.collectedAt ?? date,
          weightKg: missingKg,
          wasteTypeName: wasteType,
          source: collectedStop?.isHousehold == true
              ? SupervisorWasteSource.household
              : SupervisorWasteSource.bin,
          vehicleNo: assignment.vehicleNo.isEmpty ? null : assignment.vehicleNo,
          collectionPointName: collectedStop?.name ?? assignment.areaName,
          tripAssignmentId: assignment.uniqueId,
          status: 'Collected',
        ),
      );
    }

    return events;
  }
}

class _Segment {
  const _Segment(this.label, this.kg, this.color, this.matches);
  final String label;
  final double kg;
  final Color color;
  final bool Function(SupervisorWasteEvent) matches;
}

/// One 12px bar split into the composition parts, 2px gaps between.
class _StackedBar extends StatelessWidget {
  const _StackedBar({required this.total, required this.parts});

  final double total;
  final List<(double, Color)> parts;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: 12,
        child: Row(
          children: [
            for (final (i, p) in parts.indexed) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(
                flex: (p.$1 / total * 1000).round().clamp(1, 1000),
                child: ColoredBox(color: p.$2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.label,
    required this.value,
    required this.pct,
    required this.color,
    this.onTap,
    this.icon,
  });

  final String label;
  final String value;
  final double pct;
  final Color color;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: SupervisorTheme.controlRadius,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SupervisorTheme.minTap),
        child: Row(
          children: [
            if (icon != null)
              Icon(icon, size: 20, color: color)
            else
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: SupervisorText.body),
            ),
            Text(
              value,
              style: SupervisorText.label.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            SizedBox(
              width: 52,
              child: Text(
                '${(pct * 100).round()}%',
                textAlign: TextAlign.right,
                style: SupervisorText.caption.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                size: 20,
                color: onTap == null
                    ? Colors.transparent
                    : SupervisorTheme.faintText),
          ],
        ),
      ),
    );
  }
}

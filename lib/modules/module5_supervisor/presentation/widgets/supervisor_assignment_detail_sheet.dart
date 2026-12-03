import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_trip_map_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_crew_detail_sheet.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_trip_actions_sheet.dart';

enum _StopTone { collected, current, deferred, pending }

enum _Tab { overview, route, timeline }

/// Full detail of one trip as a tall sheet:
///   header — area, trip code, real status colour, waste type, progress ring
///   Overview / Route / Timeline
///     Overview: crew (call buttons), vehicle, times, outcome, waste,
///               substitute crew, breakdown + replacement, verification,
///               remarks
///     Route:    stop timeline in the driver's state colours, reasons,
///               customer-home notes, proof photos (full-screen viewer)
///     Timeline: trip events
///   sticky bar — Track vehicle + Trip actions while the trip is open.
class SupervisorAssignmentDetailSheet extends StatefulWidget {
  const SupervisorAssignmentDetailSheet({
    super.key,
    required this.assignment,
    this.onChanged,
  });

  final SupervisorAssignment assignment;

  /// Called after Trip actions changed something; defaults to refreshing the
  /// surrounding [SupervisorBloc] when there is one.
  final VoidCallback? onChanged;

  static Future<void> show(
    BuildContext context,
    SupervisorAssignment assignment, {
    VoidCallback? onChanged,
  }) {
    SupervisorBloc? bloc;
    try {
      bloc = context.read<SupervisorBloc>();
    } catch (_) {
      bloc = null; // pushed screens without the shell's bloc
    }
    return SSheet.show<void>(
      context,
      builder: (_) => SupervisorAssignmentDetailSheet(
        assignment: assignment,
        onChanged: onChanged ??
            (bloc == null
                ? null
                : () => bloc!.add(const SupervisorRefreshRequested())),
      ),
    );
  }

  @override
  State<SupervisorAssignmentDetailSheet> createState() =>
      _SupervisorAssignmentDetailSheetState();
}

class _SupervisorAssignmentDetailSheetState
    extends State<SupervisorAssignmentDetailSheet> {
  _Tab _tab = _Tab.overview;

  SupervisorAssignment get assignment => widget.assignment;

  void _track() {
    final a = assignment;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SupervisorTripMapScreen(
          assignmentId: a.uniqueId,
          title: a.areaName,
          driverName: a.driverName,
          vehicleNo: a.vehicleNo,
          tripDate: a.tripDate,
        ),
      ),
    );
  }

  Future<void> _actions() async {
    final changed = await SupervisorTripActionsSheet.show(context,
        assignmentId: assignment.uniqueId, assignment: assignment);
    if (changed == true) {
      widget.onChanged?.call();
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = assignment;
    final stops = a.stops;
    final collected = stops.where((s) => s.isCollected).length;
    return SSheet(
      title: a.areaName.trim().isEmpty ? 'Trip' : a.areaName,
      subtitle: [
        if (a.tripCode.trim().isNotEmpty) a.tripCode,
        if (a.tripDate != null) DateFormat('EEE, d MMM').format(a.tripDate!),
        if (a.tripCount > 1) 'Trip ${a.tripCount}',
      ].join(' · '),
      maxHeightFactor: 0.92,
      headerTrailing: stops.isEmpty
          ? null
          : SProgressRing(
              value: collected / stops.length,
              label: '$collected/${stops.length}',
              size: 56,
              color: collected >= stops.length
                  ? SupervisorTheme.success
                  : SupervisorTheme.info,
            ),
      actions: a.isRemaining
          ? Row(
              children: [
                Expanded(
                  child: SSecondaryButton(
                    label: 'Trip actions',
                    icon: Icons.tune_rounded,
                    expand: true,
                    onPressed: _actions,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SPrimaryButton(
                    label: 'Track vehicle',
                    icon: Icons.my_location_rounded,
                    expand: true,
                    onPressed: _track,
                  ),
                ),
              ],
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              SStatusPill(a.statusLabel),
              if (a.wasteTypeName.isNotEmpty)
                SPill(
                  label: a.wasteTypeName,
                  color: SupervisorTheme.mutedText,
                  soft: SupervisorTheme.surfaceMuted,
                ),
              if (a.staffSource == 'alternative')
                const SPill(
                  label: 'Substitute crew',
                  icon: Icons.swap_horiz_rounded,
                  color: SupervisorTheme.accent,
                  soft: SupervisorTheme.accentSoft,
                ),
            ],
          ),
          const SizedBox(height: 14),
          SSegmented<_Tab>(
            selected: _tab,
            onChanged: (t) => setState(() => _tab = t),
            segments: [
              const SSegment(_Tab.overview, 'Overview'),
              SSegment(_Tab.route, 'Route', count: stops.length),
              SSegment(_Tab.timeline, 'Timeline',
                  count: a.tripEvents.length),
            ],
          ),
          const SizedBox(height: 14),
          switch (_tab) {
            _Tab.overview => _overview(),
            _Tab.route => stops.isEmpty
                ? const SEmpty(
                    icon: Icons.route_outlined,
                    title: 'No stops recorded for this trip yet')
                : _StopTimeline(stops: stops),
            _Tab.timeline => _timeline(),
          },
        ],
      ),
    );
  }

  Widget _overview() {
    final a = assignment;
    final crew = a.crew;
    final members = crew == null
        ? const []
        : [if (crew.driver != null) crew.driver!, ...crew.operators];
    final secs = a.totalTripTimeSeconds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SSectionHeader(title: 'Crew & vehicle'),
        SCard(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (members.isNotEmpty)
                for (final (i, m) in members.indexed) ...[
                  if (i > 0)
                    const Divider(height: 1, color: SupervisorTheme.hairline),
                  CrewMemberRow(member: m, dense: true),
                ]
              else ...[
                SKeyValueRow(
                    icon: Icons.drive_eta_rounded,
                    label: 'Driver',
                    value: a.driverName.isEmpty ? 'Not assigned' : a.driverName),
                if (a.operatorName.isNotEmpty)
                  SKeyValueRow(
                      icon: Icons.engineering_rounded,
                      label: 'Operator',
                      value: a.operatorName),
              ],
              if (a.vehicleNo.isNotEmpty) ...[
                const Divider(height: 1, color: SupervisorTheme.hairline),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.local_shipping_outlined,
                          size: 20, color: SupervisorTheme.mutedText),
                      const SizedBox(width: 10),
                      const Expanded(
                          child: Text('Vehicle', style: SupervisorText.body)),
                      SPlateChip(a.vehicleNo),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SSectionHeader(title: 'Times'),
        SCard(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
          child: Column(children: [
            SKeyValueRow(
                icon: Icons.event_outlined,
                label: 'Service date',
                value: a.tripDate == null
                    ? 'Unavailable'
                    : DateFormat('d MMM yyyy').format(a.tripDate!)),
            SKeyValueRow(
                icon: Icons.schedule_rounded,
                label: 'Scheduled',
                value: a.scheduledTime.isEmpty ? 'Not recorded' : _hhmm(a.scheduledTime)),
            SKeyValueRow(
                icon: Icons.play_circle_outline_rounded,
                label: 'Started',
                value: a.actualStartAt == null
                    ? (a.actualStartTime.isEmpty
                        ? 'Not yet'
                        : _hhmm(a.actualStartTime))
                    : DateFormat('d MMM, HH:mm')
                        .format(a.actualStartAt!.toLocal())),
            SKeyValueRow(
                icon: Icons.stop_circle_outlined,
                label: 'Ended',
                value: a.actualEndAt == null
                    ? (a.actualEndTime.isEmpty ? 'Not yet' : _hhmm(a.actualEndTime))
                    : DateFormat('d MMM, HH:mm')
                        .format(a.actualEndAt!.toLocal())),
            if (secs != null)
              SKeyValueRow(
                  icon: Icons.timer_outlined,
                  label: 'Duration',
                  value: '${secs ~/ 3600}h ${(secs ~/ 60) % 60}m'),
          ]),
        ),
        const SizedBox(height: 18),
        const SSectionHeader(title: 'Outcome'),
        SStatRow(children: [
          SStatTile(
              value: '${a.collectedCount}',
              label: 'Collected',
              color: SupervisorTheme.success),
          SStatTile(
              value: '${a.unavailableCount}',
              label: 'Missed',
              color: a.unavailableCount > 0
                  ? SupervisorTheme.danger
                  : SupervisorTheme.neutral),
          SStatTile(
              value: '${a.unresolvedCount}',
              label: 'Unresolved',
              color: a.unresolvedCount > 0
                  ? SupervisorTheme.warning
                  : SupervisorTheme.neutral),
          SStatTile(
              value: a.totalCollectedWeightKg.toStringAsFixed(
                  a.totalCollectedWeightKg >= 100 ? 0 : 1),
              label: 'kg',
              color: SupervisorTheme.strongText),
        ]),
        if (a.breakdownInfo.isNotEmpty) ...[
          const SizedBox(height: 18),
          const SSectionHeader(title: 'Vehicle breakdown'),
          SBanner(
            tone: (a.breakdownInfo['approval_status']?.toString().toUpperCase() ==
                    'PENDING')
                ? SupervisorTone.problem
                : SupervisorTone.neutral,
            icon: Icons.car_crash_outlined,
            title: _orDash(a.breakdownInfo['breakdown_reason']),
            message: [
              'Status: ${_orDash(a.breakdownInfo['approval_status'])}',
              if (a.breakdownInfo['replacement_vehicle_no'] != null)
                'Replacement: ${a.breakdownInfo['replacement_vehicle_no']}',
            ].join(' · '),
          ),
        ],
        if (!a.isRemaining || a.tripLogSummary.isNotEmpty) ...[
          const SizedBox(height: 18),
          const SSectionHeader(title: 'Collection log'),
          SCard(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
            child: Column(children: [
              SKeyValueRow(
                  icon: Icons.fact_check_outlined,
                  label: 'Log',
                  value: a.tripLogSummary.isEmpty
                      ? 'No collection log recorded'
                      : a.tripLogSummary['status']?.toString() ?? 'Unverified'),
              if (a.tripLogSummary['verified_at'] != null)
                SKeyValueRow(
                    icon: Icons.verified_outlined,
                    label: 'Verified',
                    value:
                        '${a.tripLogSummary['verified_by'] ?? ''} · ${_eventTime(a.tripLogSummary['verified_at'])}'),
            ]),
          ),
        ],
        if (a.remarks.isNotEmpty) ...[
          const SizedBox(height: 18),
          const SSectionHeader(title: 'Remarks'),
          SCard(child: Text(a.remarks, style: SupervisorText.body)),
        ],
      ],
    );
  }

  Widget _timeline() {
    final events = assignment.tripEvents;
    if (events.isEmpty) {
      return const SEmpty(
          icon: Icons.history_rounded, title: 'No trip events yet');
    }
    return Column(
      children: [
        for (final (i, event) in events.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(children: [
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.only(top: 3),
                    decoration: BoxDecoration(
                      color: i == events.length - 1
                          ? SupervisorTheme.accent
                          : SupervisorTheme.surface,
                      shape: BoxShape.circle,
                      border:
                          Border.all(color: SupervisorTheme.accent, width: 2),
                    ),
                  ),
                  if (i < events.length - 1)
                    Expanded(
                      child: Container(
                          width: 2,
                          margin: const EdgeInsets.symmetric(vertical: 2),
                          color: SupervisorTheme.hairline),
                    ),
                ]),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(event['label']?.toString() ?? 'Trip event',
                            style: SupervisorText.label.copyWith(
                                fontSize: 15, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (event['at'] != null) _eventTime(event['at']),
                            event['actor'],
                            event['detail'],
                            if (event['related_trip_id'] != null)
                              'Related trip: ${event['related_trip_id']}'
                          ]
                              .where((v) =>
                                  v != null && v.toString().isNotEmpty)
                              .join(' · '),
                          style: SupervisorText.caption.copyWith(fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _hhmm(String t) => t.length > 5 ? t.substring(0, 5) : t;

  static String _orDash(dynamic v) {
    final t = v?.toString().trim() ?? '';
    return t.isEmpty ? '—' : t;
  }

  String _eventTime(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    return date == null
        ? 'Time not recorded'
        : DateFormat('d MMM, HH:mm').format(date.toLocal());
  }
}

/// Vertical Amazon-delivery-style stop timeline: one tile per stop, in route
/// order, with a connecting line and a status dot coloured by tone.
class _StopTimeline extends StatelessWidget {
  const _StopTimeline({required this.stops});

  final List<SupervisorStop> stops;

  @override
  Widget build(BuildContext context) {
    // The "current" stop is the first not-yet-collected stop that also isn't
    // deferred (skipped / not-available / collect-later); if every remaining
    // stop is deferred, fall back to the first not-yet-collected one so there
    // is still a "next" highlight.
    var currentIndex =
        stops.indexWhere((s) => !s.isCollected && !s.isSkippedOrDeferred);
    if (currentIndex == -1) {
      currentIndex = stops.indexWhere((s) => !s.isCollected);
    }

    return Column(
      children: [
        for (var i = 0; i < stops.length; i++)
          _StopTile(
            stop: stops[i],
            tone: _toneFor(stops[i], i, currentIndex),
            isLast: i == stops.length - 1,
          ),
      ],
    );
  }

  _StopTone _toneFor(SupervisorStop stop, int index, int currentIndex) {
    if (stop.isCollected) return _StopTone.collected;
    if (stop.isSkippedOrDeferred) return _StopTone.deferred;
    if (index == currentIndex) return _StopTone.current;
    return _StopTone.pending;
  }
}

class _StopTile extends StatelessWidget {
  const _StopTile({
    required this.stop,
    required this.tone,
    required this.isLast,
  });

  final SupervisorStop stop;
  final _StopTone tone;
  final bool isLast;

  Color get _toneColor {
    switch (tone) {
      case _StopTone.collected:
        return SupervisorTheme.success;
      case _StopTone.current:
        return SupervisorTheme.info;
      case _StopTone.deferred:
        return stop.status.trim().toLowerCase() == 'not available'
            ? SupervisorTheme.danger
            : SupervisorTheme.warning;
      case _StopTone.pending:
        return SupervisorTheme.inputLine;
    }
  }

  /// Photos are only meaningful once a stop has been attempted (collected or
  /// deferred) — a pending stop hasn't been reached yet, so no photo slot is
  /// shown for it at all.
  bool get _showsPhotoSlot =>
      tone == _StopTone.collected || tone == _StopTone.deferred;

  @override
  Widget build(BuildContext context) {
    final color = _toneColor;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              _dot(color),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    color: tone == _StopTone.pending
                        ? SupervisorTheme.hairline.withValues(alpha: 0.4)
                        : color.withValues(alpha: 0.35),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        stop.isHousehold
                            ? Icons.home_work_outlined
                            : Icons.delete_outline_rounded,
                        size: 16,
                        color: SupervisorTheme.mutedText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Stop ${stop.sequence}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: SupervisorTheme.mutedText,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    stop.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: SupervisorTheme.strongText,
                    ),
                  ),
                  if (stop.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      stop.subtitle!,
                      style: const TextStyle(
                        fontSize: 13,
                        color: SupervisorTheme.mutedText,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  _statusLine(),
                  if (_showsPhotoSlot) ...[
                    const SizedBox(height: 8),
                    _photoSlot(context),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dot(Color color) {
    switch (tone) {
      case _StopTone.collected:
        return Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
        );
      case _StopTone.current:
        return Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: SupervisorTheme.surface,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 3),
          ),
        );
      case _StopTone.deferred:
        return Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: const Icon(Icons.priority_high_rounded,
              size: 14, color: Colors.white),
        );
      case _StopTone.pending:
        return Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: SupervisorTheme.surface,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
          ),
        );
    }
  }

  Widget _statusLine() {
    String text;
    if (stop.isCollected) {
      final parts = <String>['Collected'];
      if (stop.collectedWeightKg != null) {
        parts.add('${stop.collectedWeightKg!.toStringAsFixed(1)} kg');
      }
      if (stop.collectedAt != null) {
        parts.add(_formatTime(stop.collectedAt!));
      }
      text = parts.join(' • ');
    } else if (stop.isSkippedOrDeferred) {
      text = stop.status;
      if (stop.statusReason != null && stop.statusReason!.trim().isNotEmpty) {
        text += ' • "${stop.statusReason}"';
      }
    } else {
      text = tone == _StopTone.current ? 'Next up' : 'Pending';
    }
    final line = Text(
      text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: tone == _StopTone.pending ? SupervisorTheme.mutedText : _toneColor,
      ),
    );
    final availableAt = stop.customerAvailableAt;
    if (availableAt == null || stop.isCollected) return line;
    // The customer tapped "I'm home now" in the citizen app.
    final waiting = stop.customerWaiting;
    final note = (stop.customerAvailableNote ?? '').trim();
    final color = waiting ? SupervisorTheme.success : SupervisorTheme.danger;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line,
        const SizedBox(height: 3),
        Text(
          '${waiting ? 'Customer home now' : 'Customer said they were home'}'
          ' • ${_formatTime(availableAt.toLocal())}'
          '${note.isEmpty ? '' : ' • "$note"'}',
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w600, color: color),
        ),
      ],
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Proof-photo thumbnail if one was captured, otherwise a calm, explicit
  /// "not available" placeholder — never a broken-image icon or error.
  Widget _photoSlot(BuildContext context) {
    final url = stop.imageUrl;
    if (url == null || url.trim().isEmpty) {
      return Row(
        children: [
          const Icon(Icons.image_not_supported_outlined,
              size: 16, color: SupervisorTheme.mutedText),
          const SizedBox(width: 6),
          Text(
            stop.isHousehold
                ? 'No photo for this stop'
                : 'Captured image not available',
            style: const TextStyle(
              fontSize: 13,
              fontStyle: FontStyle.italic,
              color: SupervisorTheme.mutedText,
            ),
          ),
        ],
      );
    }
    return GestureDetector(
      onTap: () => _showFullImage(context, url),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(
          url,
          width: 72,
          height: 72,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            width: 64,
            height: 64,
            color: SupervisorTheme.surfaceMuted,
            child: const Icon(Icons.broken_image_outlined,
                size: 20, color: SupervisorTheme.mutedText),
          ),
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return Container(
              width: 64,
              height: 64,
              color: SupervisorTheme.surfaceMuted,
              child: const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _showFullImage(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) => GestureDetector(
        onTap: () => Navigator.of(dialogContext).pop(),
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                child: Image.network(
                  url,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.broken_image_outlined,
                    size: 48,
                    color: Colors.white70,
                  ),
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(dialogContext).top + 8,
              right: 8,
              child: IconButton(
                tooltip: 'Close',
                iconSize: 28,
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

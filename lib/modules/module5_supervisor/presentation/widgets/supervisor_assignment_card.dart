import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/data/models/operator_trip_models.dart'
    show OperatorTripCrew, OperatorTripCrewMember;
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_crew_detail_sheet.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_trip_alerts_sheet.dart';

/// Card representing one daily trip assignment in the supervisor's zones.
///
/// Captain 2 · Supervisor trip card: a flat white card whose 4px left edge is
/// the status colour; status pill and time (overdue starts in red), route,
/// one big progress figure with a bar, the driver and plate, one primary
/// action plus a ⋯ menu, and a single alerts strip along the bottom that
/// opens [SupervisorTripAlertsSheet]. A completed trip collapses to one row
/// unless [historical].
class SupervisorAssignmentCard extends StatelessWidget {
  const SupervisorAssignmentCard({
    super.key,
    required this.assignment,
    this.onTap,
    this.onNavigate,
    this.onActions,
    this.serverNow,
    this.historical = false,
    this.onNoCollection,
    this.onAlertHandled,
  });

  final SupervisorAssignment assignment;

  /// Opens the trip details; also the "View trip" primary action.
  final VoidCallback? onTap;

  /// When provided for a running trip, the primary action becomes
  /// "Track vehicle" (the driver's live route map).
  final VoidCallback? onNavigate;

  /// Opens the trip actions sheet (substitute staff, approve, cancel…),
  /// listed in the ⋯ menu and used by "Assign" / "Resolve" alerts.
  final VoidCallback? onActions;

  /// Server wall clock; alerts are only shown when this is provided.
  final DateTime? serverNow;
  final bool historical;
  final VoidCallback? onNoCollection;

  /// Refreshes the host after a review screen opened from the alerts sheet
  /// (breakdown, delay, Re-Trip) returns.
  final VoidCallback? onAlertHandled;

  @override
  Widget build(BuildContext context) {
    final a = assignment;
    final status = _status();
    if (a.isCompleted && !historical) {
      return _CompletedRow(
        title: _title,
        waste: _waste,
        summary: [
          if (a.stops.isNotEmpty) '${a.collectedCount}/${a.stops.length}',
          if (a.totalCollectedWeightKg > 0) _kg(a.totalCollectedWeightKg),
          if ((a.totalTripTimeSeconds ?? 0) > 0)
            _duration(a.totalTripTimeSeconds!),
        ].join(' · '),
        onTap: onTap,
      );
    }
    final alerts = serverNow == null || historical
        ? const <SupervisorTripAlert>[]
        : a.alerts(serverNow!);
    final primary = _primary();
    final menu = _menu(context);
    final overdue = _overdue(alerts);
    return _CardShell(
      onTap: onTap,
      edge: status.tone.solid,
      footer: alerts.isEmpty
          ? null
          : _AlertsFooter(
              alerts: alerts,
              onTap: () => SupervisorTripAlertsSheet.show(
                context,
                title: _title,
                subtitle: '$_waste · ${status.label}',
                alerts: alerts,
                assignmentId: a.uniqueId,
                vehicleNo: a.vehicleNo,
                onOpenTrip: onTap,
                onTripActions: a.isRemaining ? onActions : null,
                onChanged: onAlertHandled,
              ),
            ),
      children: [
        _StatusRow(
          status: status,
          time: overdue ?? _timeText(),
          timeIcon: overdue != null ? Icons.alarm_rounded : _timeIcon,
          timeColor: overdue != null ? SupervisorTheme.danger : null,
        ),
        _RouteTitle(title: _title, waste: _waste),
        if (a.stops.isNotEmpty) _progress(status.tone),
        _crewRow(context),
        if (historical)
          _MetaLine(
            icon: Icons.receipt_long_rounded,
            text: a.tripLogSummary.isEmpty
                ? 'No collection log recorded'
                : 'Collection log: ${a.tripLogSummary['status'] ?? 'Unverified'}',
          ),
        if (primary != null || menu.isNotEmpty || _driverPhone != null)
          _ActionsRow(
            primary: primary,
            menu: menu,
            icons: [
              if (_hasCrew && !historical)
                _Action(Icons.groups_outlined, 'Crew',
                    () => SupervisorCrewDetailSheet.show(context, a.crew!)),
              if (!historical && _driverPhone != null)
                _Action(Icons.call_rounded, 'Call driver',
                    () => callPhone(context, _driverPhone)),
            ],
          ),
      ],
    );
  }

  // ── Content ──────────────────────────────────────────────────────────

  /// "Ward B" when the trip has a ward; otherwise the area name as is.
  String get _title {
    final name = assignment.areaName.trim();
    if (!assignment.areaIsWard || name.toLowerCase().startsWith('ward')) {
      return name;
    }
    return 'Ward $name';
  }

  String get _waste => assignment.wasteTypeName.isNotEmpty
      ? _sentenceCase(assignment.wasteTypeName)
      : _sentenceCase(assignment.collectionTypeLabel);

  _RouteStatus _status() {
    final a = assignment;
    if (a.isCancelled) {
      return const _RouteStatus(
          'Cancelled', Icons.cancel_rounded, _Tone.danger);
    }
    if (a.isCompleted) {
      return const _RouteStatus(
          'Completed', Icons.check_circle_rounded, _Tone.ok);
    }
    if (a.awaitingClosure) {
      return const _RouteStatus(
          'Awaiting closure', Icons.pending_actions_rounded, _Tone.ok);
    }
    if (a.isInProgress) {
      return const _RouteStatus('Running', Icons.route_rounded, _Tone.accent);
    }
    if (a.isScheduled) {
      return const _RouteStatus(
          'Scheduled', Icons.schedule_rounded, _Tone.info);
    }
    return _RouteStatus(a.statusLabel, Icons.info_rounded, _Tone.neutral);
  }

  /// "Due 06:30 · overdue 40m" when the start is late (the bloc's
  /// start-overdue alert is present), else null.
  String? _overdue(List<SupervisorTripAlert> alerts) {
    final a = assignment;
    if (!a.isScheduled ||
        !alerts.any((x) => x.kind == TripAlertKind.startOverdue)) {
      return null;
    }
    final due = _hhmm(a.scheduledTime);
    final parts = due.split(':');
    final now = serverNow ?? DateTime.now();
    final h = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final m = parts.length > 1 ? int.tryParse(parts[1]) : null;
    if (h == null || m == null) {
      return due.isEmpty ? 'Start overdue' : 'Due $due · late';
    }
    final day = a.tripDate ?? now;
    final late = now.difference(DateTime(day.year, day.month, day.day, h, m));
    if (late.inMinutes <= 0) return 'Due $due · late';
    final lateText = late.inHours > 0
        ? '${late.inHours}h ${late.inMinutes.remainder(60)}m'
        : '${late.inMinutes}m';
    return 'Due $due · $lateText late';
  }

  IconData get _timeIcon => assignment.isScheduled
      ? Icons.hourglass_top_rounded
      : Icons.schedule_rounded;

  /// One time fact for the state, prefixed with the date only when the trip
  /// is not today's and with "Trip 2" for a Re-Trip continuation.
  String _timeText() {
    final a = assignment;
    final scheduled = _hhmm(a.scheduledTime);
    final started = a.actualStartTime.isNotEmpty
        ? _hhmm(a.actualStartTime)
        : a.actualStartAt == null
            ? ''
            : DateFormat('HH:mm').format(a.actualStartAt!.toLocal());
    final String core;
    if (a.isCancelled) {
      core = scheduled.isEmpty ? '' : 'Was due $scheduled';
    } else if (a.isCompleted) {
      final secs = a.totalTripTimeSeconds ?? 0;
      core = secs > 0 ? 'Completed in ${_duration(secs)}' : '';
    } else if (a.isInProgress) {
      core = started.isEmpty ? '' : 'Started $started';
    } else if (a.isScheduled) {
      core = scheduled.isEmpty ? 'Start time not set' : 'Starts $scheduled';
    } else {
      core = scheduled;
    }
    final now = serverNow ?? DateTime.now();
    final date = a.tripDate;
    final notToday = !historical &&
        date != null &&
        (date.year != now.year ||
            date.month != now.month ||
            date.day != now.day);
    return [
      if (notToday) DateFormat('d MMM').format(date),
      if (a.tripCount > 1) 'Trip ${a.tripCount}',
      if (core.isNotEmpty) core,
    ].join(' · ');
  }

  Widget _progress(_Tone tone) {
    final a = assignment;
    final total = a.stops.length;
    final closing = a.awaitingClosure;
    final done = closing ? total - a.unresolvedCount : a.collectedCount;
    final noun = closing
        ? 'resolved'
        : a.hasHousehold && !a.hasBin
            ? 'households'
            : a.hasBin && !a.hasHousehold
                ? 'bins'
                : 'stops';
    final kg = a.totalCollectedWeightKg;
    if (a.isScheduled && !historical) {
      return Text('$total $noun planned', style: SupervisorText.caption);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: '$done',
                    style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                        color: SupervisorTheme.strongText),
                  ),
                  TextSpan(
                    text: ' of $total $noun',
                    style: const TextStyle(
                        fontSize: 14, color: SupervisorTheme.mutedText),
                  ),
                ]),
                style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ),
            if (kg > 0) ...[
              const SizedBox(width: 10),
              const Icon(Icons.scale_rounded,
                  size: 16, color: SupervisorTheme.mutedText),
              const SizedBox(width: 4),
              Text(
                _kg(kg),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: SupervisorTheme.strongText,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        _Bar(fraction: total == 0 ? 0 : done / total, color: tone.solid),
      ],
    );
  }

  Widget _crewRow(BuildContext context) {
    final a = assignment;
    final staffName = a.driverName.isNotEmpty ? a.driverName : a.operatorName;
    final crew = a.crew;
    final hasCrew = !historical &&
        crew != null &&
        (crew.driver != null ||
            crew.operator != null ||
            crew.extraOperators.isNotEmpty);
    final missed = a.unavailableCount;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: hasCrew
                ? () => SupervisorCrewDetailSheet.show(context, crew)
                : null,
            child: _CrewLine(
              icon: Icons.person_rounded,
              lead: staffName.isEmpty
                  ? 'No driver assigned'
                  : _titleCase(staffName),
              vehicleNo: a.vehicleNo,
            ),
          ),
        ),
        if (missed > 0) ...[
          const SizedBox(width: 8),
          SPill(
            label: '$missed not available',
            color: SupervisorTheme.warning,
            soft: SupervisorTheme.warningSoft,
            icon: Icons.person_off_rounded,
          ),
        ],
      ],
    );
  }

  /// The phone to call for this trip: the driver, else the operator.
  String? get _driverPhone {
    final crew = assignment.crew;
    for (final m in [crew?.driver, crew?.operator]) {
      final p = (m?.phone ?? '').trim();
      if (p.isNotEmpty) return p;
    }
    return null;
  }

  bool get _hasCrew {
    final c = assignment.crew;
    return c != null &&
        (c.driver != null || c.operator != null || c.extraOperators.isNotEmpty);
  }

  /// One obvious next step per card: track a running trip, otherwise open
  /// it (the whole card is tappable too).
  _Action? _primary() {
    final a = assignment;
    if (historical) {
      return onTap == null
          ? null
          : _Action(Icons.receipt_long_rounded, 'View trip summary', onTap!);
    }
    if (a.isInProgress && !a.awaitingClosure && onNavigate != null) {
      return _Action(Icons.my_location_rounded, 'Track vehicle', onNavigate!);
    }
    return onTap == null
        ? null
        : _Action(Icons.visibility_outlined, 'View trip', onTap!);
  }

  List<_Action> _menu(BuildContext context) {
    final a = assignment;
    if (historical) return const [];
    final primaryIsView = !(a.isInProgress && !a.awaitingClosure && onNavigate != null);
    return [
      if (onTap != null && !primaryIsView)
        _Action(Icons.info_outline_rounded, 'Trip details', onTap!),
      if (onActions != null && a.isRemaining)
        _Action(Icons.tune_rounded, 'Trip actions', onActions!),
      if (onNoCollection != null)
        _Action(
            Icons.event_busy_rounded, 'No collection today', onNoCollection!),
    ];
  }
}

/// Card for a Trip Plan that has no assignment yet today, or that cannot run:
/// needs assignment, blocked, not scheduled, or no collection today.
class SupervisorPlanCard extends StatelessWidget {
  const SupervisorPlanCard({
    super.key,
    required this.plan,
    this.enabled = true,
    this.onAssign,
    this.onNoCollection,
    this.onRestoreService,
  });

  final SupervisorPlanOption plan;
  final bool enabled;
  final VoidCallback? onAssign;
  final VoidCallback? onNoCollection;
  final VoidCallback? onRestoreService;

  @override
  Widget build(BuildContext context) {
    if (plan.noCollection) {
      final notice = plan.notice;
      return _SuspendedCard(
        title: plan.areaName,
        waste: plan.collectionLabel,
        reason: notice?.explanation ?? 'Service is suspended today',
        reasonIcon: _reasonIcon(notice?.reasonCode ?? ''),
        notified: notice == null
            ? null
            : '${notice.staffRecipientCount} staff · '
                '${notice.customerRecipientCount} households notified',
        menu: [
          if (onRestoreService != null && enabled)
            _Action(Icons.restart_alt_rounded, 'Restore service',
                onRestoreService!),
        ],
      );
    }
    final status = plan.needsAssignment
        ? const _RouteStatus(
            'Needs assignment', Icons.person_add_rounded, _Tone.warn)
        : plan.state == 'NOT_SCHEDULED'
            ? const _RouteStatus(
                'Not scheduled today', Icons.event_busy_rounded, _Tone.neutral)
            : plan.state == 'BLOCKED'
                ? const _RouteStatus(
                    'Needs setup', Icons.build_rounded, _Tone.warn)
                : _RouteStatus(_sentenceCase(plan.state.replaceAll('_', ' ')),
                    Icons.info_rounded, _Tone.neutral);
    final time = _hhmm(plan.scheduledTime);
    final menu = [
      if (plan.canDeclareNoCollection && onNoCollection != null && enabled)
        _Action(
            Icons.event_busy_rounded, 'No collection today', onNoCollection!),
    ];
    final primary = plan.needsAssignment && onAssign != null
        ? _Action(Icons.person_add_rounded, 'Assign trip', onAssign!,
            enabled: enabled)
        : null;
    return _CardShell(
      edge: status.tone.solid,
      children: [
        _StatusRow(
          status: status,
          time: time.isEmpty ? '' : 'Starts $time',
          timeIcon: Icons.schedule_rounded,
        ),
        _RouteTitle(title: plan.areaName, waste: plan.collectionLabel),
        _TeamLine(plan: plan),
        if (plan.blocked && (plan.blockingReason ?? '').isNotEmpty)
          _MetaLine(
            icon: Icons.error_rounded,
            text: plan.blockingReason!,
            color: SupervisorTheme.warning,
          ),
        if (primary != null || menu.isNotEmpty)
          _ActionsRow(primary: primary, menu: menu),
      ],
    );
  }

  static IconData _reasonIcon(String code) => switch (code) {
        'WEATHER' => Icons.thunderstorm_rounded,
        'FLOOD' => Icons.flood_rounded,
        'HOLIDAY' => Icons.celebration_rounded,
        'STAFF_UNAVAILABLE' => Icons.person_off_rounded,
        'VEHICLE_TECHNICAL' => Icons.build_rounded,
        'SAFETY' => Icons.health_and_safety_rounded,
        _ => Icons.info_rounded,
      };
}

/// "Routes · 8 ……… 2 need attention" above the stacked cards.
class SupervisorRoutesSummary extends StatelessWidget {
  const SupervisorRoutesSummary({
    super.key,
    required this.routes,
    required this.needsAttention,
  });

  final int routes;
  final int needsAttention;

  @override
  Widget build(BuildContext context) {
    return SSectionHeader(
      title: 'Trips today',
      count: routes,
      trailing: needsAttention > 0
          ? SPill(
              label: '$needsAttention need attention',
              icon: Icons.error_outline_rounded,
              color: SupervisorTheme.danger,
              soft: SupervisorTheme.dangerSoft,
            )
          : null,
    );
  }
}

// ── Palette ────────────────────────────────────────────────────────────

class _Palette {
  static const fg = SupervisorTheme.strongText;
  static const muted = SupervisorTheme.mutedText;
  static const line = SupervisorTheme.hairline;
  static const track = SupervisorTheme.surfaceMuted;
  static const radius = SupervisorTheme.cardRadius;
}

/// Status colours from the shared state palette: [ink] for text, [solid] for
/// the card edge, bars and dots, [soft] for pill and strip fills.
enum _Tone {
  /// Running / next — blue.
  accent(SupervisorTheme.info, SupervisorTheme.info, SupervisorTheme.infoSoft),

  /// Done — green.
  ok(SupervisorTheme.success, SupervisorTheme.success,
      SupervisorTheme.successSoft),

  /// Waiting — amber.
  warn(SupervisorTheme.warning, SupervisorTheme.warning,
      SupervisorTheme.warningSoft),

  /// Scheduled / not started — grey (it's not late yet).
  info(SupervisorTheme.mutedText, SupervisorTheme.neutral,
      SupervisorTheme.neutralSoft),

  /// Problem — red.
  danger(SupervisorTheme.danger, SupervisorTheme.danger,
      SupervisorTheme.dangerSoft),
  neutral(SupervisorTheme.mutedText, SupervisorTheme.neutral,
      SupervisorTheme.neutralSoft);

  const _Tone(this.ink, this.solid, this.soft);
  final Color ink;
  final Color solid;
  final Color soft;

  static _Tone ofSeverity(TripAlertSeverity s) => switch (s) {
        TripAlertSeverity.critical => danger,
        TripAlertSeverity.warning => warn,
        TripAlertSeverity.info => neutral,
      };
}

class _RouteStatus {
  const _RouteStatus(this.label, this.icon, this.tone);
  final String label;
  final IconData icon;
  final _Tone tone;
}

class _Action {
  const _Action(this.icon, this.label, this.onPressed, {this.enabled = true});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool enabled;
}

// ── Building blocks ────────────────────────────────────────────────────

/// Flat white card, hairline border, soft shadow, 4px status edge on the
/// left; the alerts strip (if any) spans the full width underneath.
class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.children,
    required this.edge,
    this.footer,
    this.onTap,
  });

  final List<Widget> children;
  final Color edge;
  final Widget? footer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: SupervisorTheme.surface,
        borderRadius: _Palette.radius,
        border: Border.all(color: SupervisorTheme.hairline),
      ),
      child: Material(
        type: MaterialType.transparency,
        clipBehavior: Clip.antiAlias,
        borderRadius: _Palette.radius,
        child: DefaultTextStyle.merge(
          style:
              const TextStyle(color: _Palette.fg, fontSize: 14, height: 1.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: onTap,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 4, color: edge),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < children.length; i++) ...[
                                if (i > 0) const SizedBox(height: 12),
                                children[i],
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (footer != null) footer!,
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.status,
    required this.time,
    required this.timeIcon,
    this.timeColor,
  });

  final _RouteStatus status;
  final String time;
  final IconData timeIcon;
  final Color? timeColor;

  @override
  Widget build(BuildContext context) {
    final c = timeColor ?? _Palette.muted;
    // Pill left, time right; at large text sizes the time drops to its own
    // line instead of squeezing the pill.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 6,
      children: [
        SPill(
          label: status.label,
          icon: status.icon,
          color: status.tone.ink,
          soft: status.tone.soft,
        ),
        if (time.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(timeIcon, size: 16, color: c),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  time,
                  style: TextStyle(
                    fontSize: 13,
                    color: c,
                    fontWeight:
                        timeColor == null ? FontWeight.w500 : FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _RouteTitle extends StatelessWidget {
  const _RouteTitle(
      {required this.title, required this.waste, this.muted = false});

  final String title;
  final String waste;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: title),
        if (waste.isNotEmpty)
          TextSpan(
              text: ' · $waste',
              style: const TextStyle(
                  fontWeight: FontWeight.w500, color: _Palette.muted)),
      ]),
      style: TextStyle(
        fontSize: muted ? 16 : 18,
        fontWeight: FontWeight.w700,
        height: 1.25,
        color: muted ? _Palette.muted : _Palette.fg,
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: 8,
        color: _Palette.track,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: fraction.clamp(0.0, 1.0),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(99)),
          ),
        ),
      ),
    );
  }
}

/// "👤 Ashish Kasana  [UP 16 KT 1912]" — driver then the number plate.
class _CrewLine extends StatelessWidget {
  const _CrewLine({
    required this.icon,
    required this.lead,
    required this.vehicleNo,
  });

  final IconData? icon;
  final String lead;
  final String vehicleNo;

  static final _plate = RegExp(r'^([A-Z]{2})(\d{1,2})([A-Z]{1,3})(\d{1,4})$');

  @override
  Widget build(BuildContext context) {
    final raw = vehicleNo.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    final m = _plate.firstMatch(raw);
    final plate = m == null ? vehicleNo : '${m[1]} ${m[2]} ${m[3]} ${m[4]}';
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: _Palette.muted),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                lead,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _Palette.fg),
              ),
            ),
          ],
        ),
        if (plate.isNotEmpty) SPlateChip(plate),
      ],
    );
  }
}

/// "Team: (●●●) ASHI‑CHRE‑01 [UP 16 KT 1912]" — the plan team's faces, its
/// code, and the vehicle. Tapping the faces opens the crew sheet.
class _TeamLine extends StatelessWidget {
  const _TeamLine({required this.plan});

  final SupervisorPlanOption plan;

  @override
  Widget build(BuildContext context) {
    final members = plan.teamMembers;
    final assigned = plan.teamCode != 'Team not assigned';
    // Older backends send names without the members list.
    final faces = members.isNotEmpty
        ? [
            for (final m in members)
              (initials: m.initials, photoUrl: m.photoUrl, name: m.displayName)
          ]
        : [
            for (final n in [plan.driverName, plan.operatorName])
              if (n.isNotEmpty)
                (initials: _initials(n), photoUrl: null, name: _titleCase(n))
          ];
    final vehicle =
        plan.vehicleNo == 'Vehicle not assigned' ? '' : plan.vehicleNo;
    final crew = _crew(members);
    return Semantics(
      label: assigned
          ? 'Team ${plan.teamCode}: ${faces.map((f) => f.name).join(', ')}'
          : 'No team assigned',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            if (assigned && faces.isNotEmpty) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: crew == null
                    ? null
                    : () => SupervisorCrewDetailSheet.show(context, crew),
                child: _AvatarStack(faces: faces),
              ),
              const SizedBox(width: 10),
            ] else ...[
              const Icon(Icons.groups_outlined,
                  size: 18, color: _Palette.muted),
              const SizedBox(width: 6),
            ],
            Expanded(
                child: Text(
                    assigned
                        ? plan.teamCode.replaceAll('-', '‑')
                        : 'No team assigned',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color:
                            assigned ? _Palette.fg : SupervisorTheme.warning))),
          ]),
          if (vehicle.isNotEmpty) ...[
            const SizedBox(height: 8),
            SPlateChip(vehicle),
          ],
        ],
      ),
    );
  }

  static OperatorTripCrew? _crew(List<OperatorTripCrewMember> members) {
    if (members.isEmpty) return null;
    bool isDriver(OperatorTripCrewMember m) =>
        (m.role ?? '').toLowerCase().contains('driver');
    final driver = members.where(isDriver).firstOrNull;
    final others = members.where((m) => !isDriver(m)).toList();
    return OperatorTripCrew(
      driver: driver,
      operator: others.firstOrNull,
      extraOperators: others.skip(1).toList(),
    );
  }

  static String _initials(String name) {
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }
}

/// Overlapping 30px face circles; at most three, then "+N".
class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.faces});

  final List<({String initials, String? photoUrl, String name})> faces;

  static const _size = 30.0;
  static const _step = 21.0; // 9px overlap

  @override
  Widget build(BuildContext context) {
    final shown = faces.take(faces.length > 3 ? 2 : 3).toList();
    final extra = faces.length - shown.length;
    final count = shown.length + (extra > 0 ? 1 : 0);
    return SizedBox(
      width: _size + _step * (count - 1),
      height: _size,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(left: _step * i, child: _face(shown[i])),
          if (extra > 0)
            Positioned(
              left: _step * shown.length,
              child: _circle(
                color: SupervisorTheme.surfaceMuted,
                child: Text('+$extra',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _Palette.fg)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _face(({String initials, String? photoUrl, String name}) f) {
    final initials = Text(f.initials,
        style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: SupervisorTheme.accent));
    final url = f.photoUrl;
    return _circle(
      color: SupervisorTheme.accentSoft,
      child: url == null || url.isEmpty
          ? initials
          : Image.network(
              url,
              width: _size,
              height: _size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => initials,
            ),
    );
  }

  Widget _circle({required Color color, required Widget child}) => Container(
        width: _size,
        height: _size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: SupervisorTheme.surface, width: 2),
        ),
        child: child,
      );
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? _Palette.muted;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: c),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: color == null ? FontWeight.w500 : FontWeight.w600,
                  color: c)),
        ),
      ],
    );
  }
}

/// Compact action row: [Call driver] [Track] … [⋯]. The card itself opens
/// the trip, so there is no big "View trip" button.
class _ActionsRow extends StatelessWidget {
  const _ActionsRow(
      {required this.primary, required this.menu, this.icons = const []});

  final _Action? primary;
  final List<_Action> menu;

  /// Secondary one-tap actions (crew, call) as 48dp icon buttons, so the
  /// row still fits a 320dp phone at large text.
  final List<_Action> icons;

  @override
  Widget build(BuildContext context) {
    final p = primary;
    return Row(
      children: [
        if (p != null)
          Expanded(
            child: SSecondaryButton(
              label: p.label,
              icon: p.icon,
              onPressed: p.enabled ? p.onPressed : null,
            ),
          )
        else
          const Spacer(),
        for (final a in icons) ...[
          const SizedBox(width: 8),
          SizedBox.square(
            dimension: SupervisorTheme.minTap,
            child: IconButton(
              tooltip: a.label,
              onPressed: a.onPressed,
              style: IconButton.styleFrom(
                backgroundColor: SupervisorTheme.surface,
                foregroundColor: a.icon == Icons.call_rounded
                    ? SupervisorTheme.success
                    : _Palette.fg,
                side: const BorderSide(color: SupervisorTheme.inputLine),
                shape: const RoundedRectangleBorder(
                    borderRadius: SupervisorTheme.controlRadius),
              ),
              icon: Icon(a.icon, size: 22),
            ),
          ),
        ],
        if (menu.isNotEmpty) ...[
          const SizedBox(width: 8),
          _MoreButton(items: menu),
        ],
      ],
    );
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.items});

  final List<_Action> items;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(
          topLeft.dx, topLeft.dy + box.size.height + 6, box.size.width, 0),
      Offset.zero & overlay.size,
    );
    final picked = await showMenu<int>(
      context: context,
      position: position,
      color: SupervisorTheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      constraints: const BoxConstraints(minWidth: 220),
      shape: const RoundedRectangleBorder(
        borderRadius: SupervisorTheme.controlRadius,
        side: BorderSide(color: SupervisorTheme.hairline),
      ),
      items: [
        for (var i = 0; i < items.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: SupervisorTheme.minTap,
            child: Row(children: [
              Icon(items[i].icon, size: 22, color: _Palette.muted),
              const SizedBox(width: 12),
              Flexible(
                child: Text(items[i].label,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: _Palette.fg)),
              ),
            ]),
          ),
      ],
    );
    if (picked != null) items[picked].onPressed();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: SupervisorTheme.minTap,
      child: IconButton(
        tooltip: 'More actions',
        onPressed: () => _open(context),
        style: IconButton.styleFrom(
          backgroundColor: SupervisorTheme.surface,
          foregroundColor: _Palette.fg,
          side: const BorderSide(color: SupervisorTheme.inputLine),
          shape: const RoundedRectangleBorder(
              borderRadius: SupervisorTheme.controlRadius),
        ),
        icon: const Icon(Icons.more_horiz_rounded, size: 22),
      ),
    );
  }
}

/// The single alerts strip along the card's bottom edge. Its colour follows
/// the most severe alert, and its label names that alert so one breakdown
/// is never drowned out by 47 customers waiting.
class _AlertsFooter extends StatelessWidget {
  const _AlertsFooter({required this.alerts, required this.onTap});

  final List<SupervisorTripAlert> alerts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = alerts.fold<int>(0, (n, a) => n + a.count);
    final top = alerts.first; // sorted most severe first
    final severity = top.severity;
    final tone = _Tone.ofSeverity(severity);
    final ink = tone.ink;
    final label = severity == TripAlertSeverity.info
        ? 'For your info · ${top.short}'
        : count > 1
            ? '${top.short} · +${count - 1} more'
            : top.short;
    final icon = switch (severity) {
      TripAlertSeverity.critical => Icons.error_rounded,
      TripAlertSeverity.warning => Icons.warning_rounded,
      TripAlertSeverity.info => Icons.notifications_rounded,
    };
    return Semantics(
      button: true,
      label: '$count ${count == 1 ? 'alert' : 'alerts'}, $label. Open alerts',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: tone.soft,
            border: const Border(top: BorderSide(color: _Palette.line)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: ink),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: ink)),
                  ),
                  const SizedBox(width: 10),
                  Text(severity == TripAlertSeverity.info ? 'View' : 'Review',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ink)),
                  Icon(Icons.chevron_right_rounded, size: 20, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A finished route collapsed to one tappable row.
class _CompletedRow extends StatelessWidget {
  const _CompletedRow({
    required this.title,
    required this.waste,
    required this.summary,
    this.onTap,
  });

  final String title;
  final String waste;
  final String summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(children: [
          const SIconSquare(
            icon: Icons.check_circle_rounded,
            color: SupervisorTheme.success,
            soft: SupervisorTheme.successSoft,
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: title),
                    if (waste.isNotEmpty)
                      TextSpan(
                          text: ' · $waste',
                          style: const TextStyle(
                              fontWeight: FontWeight.w500,
                              color: _Palette.muted)),
                  ]),
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: _Palette.fg),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(
                        text: 'Completed',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: SupervisorTheme.success)),
                    if (summary.isNotEmpty) TextSpan(text: ' · $summary'),
                  ]),
                  style: const TextStyle(
                      fontSize: 13,
                      color: _Palette.muted,
                      fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              color: SupervisorTheme.faintText),
        ]),
      ),
    );
  }
}

/// "No collection today": muted, no progress, reason and who was told.
class _SuspendedCard extends StatelessWidget {
  const _SuspendedCard({
    required this.title,
    required this.waste,
    required this.reason,
    required this.reasonIcon,
    required this.notified,
    required this.menu,
  });

  final String title;
  final String waste;
  final String reason;
  final IconData reasonIcon;
  final String? notified;
  final List<_Action> menu;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 16),
      decoration: BoxDecoration(
        color: SupervisorTheme.surfaceMuted,
        borderRadius: _Palette.radius,
        border: Border.all(color: SupervisorTheme.hairline),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _Palette.fg, height: 1.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const SPill(
                label: 'No collection today',
                icon: Icons.block_rounded,
                color: SupervisorTheme.mutedText,
                soft: SupervisorTheme.surface,
              ),
              const Spacer(),
              if (menu.isNotEmpty) _MoreButton(items: menu),
            ]),
            const SizedBox(height: 10),
            _RouteTitle(title: title, waste: waste, muted: true),
            const SizedBox(height: 8),
            Row(children: [
              Icon(reasonIcon, size: 20, color: _Palette.fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(reason,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
              ),
            ]),
            if (notified != null) ...[
              const SizedBox(height: 8),
              _MetaLine(icon: Icons.campaign_rounded, text: notified!),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Helpers ────────────────────────────────────────────────────────────

String _hhmm(String time) => time.length > 5 ? time.substring(0, 5) : time;

final _kgFormat = NumberFormat('#,##0.#', 'en_IN');
String _kg(double kg) => '${_kgFormat.format(kg)} kg';

String _duration(int seconds) {
  final d = Duration(seconds: seconds);
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  return h > 0 ? '${h}h ${m}m' : '${m}m';
}

/// "DRY WASTE" / "Dry Waste" → "Dry waste".
String _sentenceCase(String s) {
  final t = s.trim();
  if (t.isEmpty) return t;
  return '${t[0].toUpperCase()}${t.substring(1).toLowerCase()}';
}

/// "ASHISH KASANA" → "Ashish Kasana"; names arrive in whatever case the
/// admin typed them.
String _titleCase(String s) => s
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
    .join(' ');

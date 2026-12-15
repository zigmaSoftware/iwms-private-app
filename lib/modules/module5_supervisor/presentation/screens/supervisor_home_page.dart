import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/push/push_notification_service.dart';
import 'package:iwms_private_app/data/models/grievance_ticket_model.dart';
import 'package:iwms_private_app/data/repositories/staff_notification_repository.dart';
import 'package:iwms_private_app/modules/module1_citizen/citizen/map.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_grievance_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_breakdowns_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_collection_points_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_delay_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_grievance_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_history_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_households_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_inbox_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_notification_router.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_staff_attendance_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_staff_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_teams_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_vehicles_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_animated_nav_bar.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_detail_sheet.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_header.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_today_operations.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_waste_summary_cards.dart';
import 'package:iwms_private_app/shared/widgets/staff_notifications_screen.dart';

/// Daily operations: decisions, trips, frequent tools, then collection totals.
class SupervisorHomePage extends StatefulWidget {
  const SupervisorHomePage({
    super.key,
    required this.name,
    required this.onLogout,
    this.empId,
    this.onOpenTrips,
    this.onOpenTeam,
    this.onOpenMe,
    this.onOpenInbox,
    this.attendanceAllowed = true,
  });

  final bool attendanceAllowed;
  final String name;
  final String? empId;
  final VoidCallback onLogout;
  final VoidCallback? onOpenTrips;

  /// Opens "Crew on duty" (today's roster, sharing the bloc).
  final VoidCallback? onOpenTeam;

  /// Switch the shell to the Me tab (avatar / ⋮ menu in the top bar).
  final VoidCallback? onOpenMe;

  /// Switch the shell to the Inbox tab (decision cards with several items).
  final VoidCallback? onOpenInbox;

  @override
  State<SupervisorHomePage> createState() => _SupervisorHomePageState();
}

class _SupervisorHomePageState extends State<SupervisorHomePage> {
  final SupervisorGrievanceRepository _grievanceRepo =
      SupervisorGrievanceRepository();
  final StaffNotificationRepository _notificationRepo =
      StaffNotificationRepository();

  List<GrievanceTicket> _openTickets = const [];
  int _collectionPointCount = 0;
  int _householdCount = 0;
  int _unreadNotificationCount = 0;
  bool _grievancesUnavailable = false;

  @override
  void initState() {
    super.initState();
    _loadGrievances();
    _loadHierarchyCounts();
    _loadUnreadNotificationCount();
    unawaited(PushNotificationService.instance.initAndRegister(
      registerUrl: ApiConfig.registerStaffFcmToken,
    ));
  }

  // Re-trip and breakdown counts come from the bloc (it already polls them),
  // so this page no longer fetches its own copies.

  Future<void> _loadUnreadNotificationCount() async {
    try {
      final count = await _notificationRepo.fetchUnreadCount();
      if (!mounted) return;
      setState(() => _unreadNotificationCount = count);
    } catch (_) {}
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StaffNotificationsScreen(
          onOpen: (ctx, n) {
            final bloc = context.read<SupervisorBloc>();
            return openSupervisorNotification(
              ctx,
              n,
              assignments: bloc.state.assignments,
              onChanged: bloc.refresh,
            );
          },
        ),
      ),
    );
    _loadUnreadNotificationCount();
  }

  static const _finalTicketCodes = {
    'RESOLVED',
    'CLOSED',
    'REJECTED',
    'CANCELLED',
  };

  Future<void> _loadGrievances() async {
    try {
      final tickets = await _grievanceRepo.fetchTickets();
      if (!mounted) return;
      setState(() {
        _grievancesUnavailable = false;
        _openTickets = tickets
            .where((t) =>
                !_finalTicketCodes.contains((t.statusCode ?? '').toUpperCase()))
            .toList();
      });
    } catch (_) {
      if (mounted) setState(() => _grievancesUnavailable = true);
    }
  }

  Future<void> _loadHierarchyCounts() async {
    try {
      final repo = SupervisorRepository();
      final collectionPoints = await repo.fetchCollectionPoints();
      final households = await repo.fetchHouseholds();
      if (!mounted) return;
      setState(() {
        _collectionPointCount = collectionPoints.length;
        _householdCount = households.length;
      });
    } catch (_) {}
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      context.read<SupervisorBloc>().refresh(),
      _loadGrievances(),
      _loadHierarchyCounts(),
      _loadUnreadNotificationCount(),
    ]);
  }

  void _refreshBloc() =>
      context.read<SupervisorBloc>().add(const SupervisorRefreshRequested());

  // ── Navigation helpers ─────────────────────────────────────────────

  Future<void> _push(Widget screen, {bool shareBloc = false}) async {
    final bloc = context.read<SupervisorBloc>();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => shareBloc
            ? BlocProvider<SupervisorBloc>.value(value: bloc, child: screen)
            : screen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SupervisorBloc, SupervisorState>(
      builder: (context, state) {
        return ColoredBox(
          color: SupervisorTheme.background,
          child: Column(
            children: [
              SupervisorHeader(
                name: widget.name,
                attendanceAllowed: widget.attendanceAllowed,
                empId: widget.empId,
                onLogout: widget.onLogout,
                zoneLabel: state.scopeLabel,
                zoneCount: state.scope.zoneIds.length,
                onNotificationsTap: _openNotifications,
                unreadNotificationCount: _unreadNotificationCount,
                onOpenMe: widget.onOpenMe,
              ),
              Expanded(child: _buildBody(context, state)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, SupervisorState state) {
    if (state.status == SupervisorStatus.loading ||
        state.status == SupervisorStatus.initial) {
      return const SLoading();
    }
    if (state.status == SupervisorStatus.failure) {
      return Center(
        child: SEmpty.error(
          message: friendlyError(state.errorMessage ?? '',
              fallback: 'Could not load today\'s work.'),
          onAction: () => context
              .read<SupervisorBloc>()
              .add(const SupervisorLoadRequested()),
        ),
      );
    }

    return RefreshIndicator(
      color: SupervisorTheme.accent,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 4, 16, supervisorScrollBottomInset(context)),
        children: [
          _DecisionStrip(
            items: _decisions(state),
            attentionError: state.attentionError ??
                (_grievancesUnavailable
                    ? 'Grievances could not be checked.'
                    : null),
            onRetry: _refreshAll,
            onViewAll: widget.onOpenInbox,
          ),
          _TripOverview(
            state: state,
            onOpenTrips: widget.onOpenTrips,
          ),
          const SizedBox(height: 20),
          SupervisorTodayOperations(
            updatedAt: state.updatedAt,
            assignments: state.assignments,
            onChanged: () => context.read<SupervisorBloc>().refresh(),
            onOpenTrips: widget.onOpenTrips,
          ),
          const SizedBox(height: 16),
          SupervisorWasteSummaryCards(
              compact: true, refreshToken: state.updatedAt),
          const SizedBox(height: 20),
          _manage(state),
        ],
      ),
    );
  }

  // ── Pending decisions ───────────────────────────────────────────────

  List<_Decision> _decisions(SupervisorState s) {
    final out = <_Decision>[];
    final inbox = widget.onOpenInbox;

    final breakdowns = s.pendingBreakdowns;
    if (breakdowns.isNotEmpty) {
      final b = breakdowns.first;
      out.add(_Decision(
        tone: SupervisorTone.problem,
        icon: Icons.car_crash_outlined,
        count: breakdowns.length,
        title: breakdowns.length == 1
            ? 'Breakdown to approve'
            : 'Breakdowns to approve',
        context: breakdowns.length == 1
            ? [b.breakdownVehicleNo, b.breakdownReason]
                .where((v) => v.trim().isNotEmpty)
                .join(' · ')
            : 'Plan a replacement vehicle',
        onTap: breakdowns.length == 1
            ? () async {
                await _push(
                    SupervisorBreakdownsScreen(breakdownId: b.uniqueId));
                if (mounted) _refreshBloc();
              }
            : inbox,
      ));
    }

    final retrips = s.pendingRetripRequests;
    if (retrips.isNotEmpty) {
      final soonest = [...retrips]..sort((a, b) {
          final ax = a.expiresAt ?? DateTime(9999);
          final bx = b.expiresAt ?? DateTime(9999);
          return ax.compareTo(bx);
        });
      final first = soonest.first;
      final expiry = first.expiryLabel();
      out.add(_Decision(
        tone: SupervisorTone.problem,
        icon: Icons.replay_rounded,
        count: retrips.length,
        title: retrips.length == 1 ? 'Re-trip waiting' : 'Re-trips waiting',
        context: retrips.length == 1
            ? [first.areaName, expiry]
                .where((v) => v.trim().isNotEmpty)
                .join(' · ')
            : expiry.isEmpty
                ? 'Approve or decline'
                : 'Nearest: $expiry',
        onTap: retrips.length == 1
            ? () async {
                final decided =
                    await SupervisorRetripReviewScreen.push(context, first);
                if (decided == true && mounted) _refreshBloc();
              }
            : inbox,
      ));
    }

    final escalated = _openTickets.where((t) => t.isEscalated).toList();
    if (escalated.isNotEmpty) {
      out.add(_Decision(
        tone: SupervisorTone.problem,
        icon: Icons.support_agent_rounded,
        count: escalated.length,
        title: escalated.length == 1
            ? 'Escalated grievance'
            : 'Escalated grievances',
        context: escalated.length == 1
            ? '${escalated.first.ticketNo} · ${escalated.first.title ?? escalated.first.categoryName ?? ''}'
            : 'Citizens are waiting',
        onTap: () async {
          await _push(const SupervisorGrievanceScreen());
          if (mounted) _loadGrievances();
        },
      ));
    }

    final delays = SupervisorInboxCounts.delayAlerts(s);
    if (delays.isNotEmpty) {
      final (a, alert) = delays.first;
      out.add(_Decision(
        tone: SupervisorTone.waiting,
        icon: Icons.schedule_rounded,
        count: delays.length,
        title: delays.length == 1 ? 'Delay reported' : 'Delays reported',
        context: delays.length == 1
            ? [a.areaName, alert.detail]
                .where((v) => v.trim().isNotEmpty)
                .join(' · ')
            : 'Acknowledge or resolve',
        onTap: delays.length == 1
            ? () async {
                await _push(
                    SupervisorDelayReviewScreen(reportId: alert.refId!));
                if (mounted) _refreshBloc();
              }
            : inbox,
      ));
    }

    final wb = s.workbench;
    if (wb != null) {
      final overdue = s.activeTrips
          .where((a) => a
              .alerts(wb.serverNow)
              .any((x) => x.kind == TripAlertKind.startOverdue))
          .toList();
      if (overdue.isNotEmpty) {
        out.add(_Decision(
          tone: SupervisorTone.waiting,
          icon: Icons.alarm_rounded,
          count: overdue.length,
          title: overdue.length == 1
              ? 'Trip start overdue'
              : 'Trip starts overdue',
          context: overdue.length == 1
              ? [overdue.first.areaName, overdue.first.driverName]
                  .where((v) => v.trim().isNotEmpty)
                  .join(' · ')
              : 'Call the drivers',
          onTap: overdue.length == 1
              ? () =>
                  SupervisorAssignmentDetailSheet.show(context, overdue.first)
              : widget.onOpenTrips,
        ));
      }
    }

    final approvals = s.pendingReview;
    if (approvals.isNotEmpty) {
      out.add(_Decision(
        tone: SupervisorTone.waiting,
        icon: Icons.fact_check_outlined,
        count: approvals.length,
        title: approvals.length == 1
            ? 'Trip awaiting approval'
            : 'Trips awaiting approval',
        context: approvals.length == 1
            ? [approvals.first.areaName, approvals.first.vehicleNo]
                .where((v) => v.trim().isNotEmpty)
                .join(' · ')
            : 'Review crew and vehicle',
        onTap: approvals.length == 1
            ? () async {
                await SupervisorAssignmentDetailSheet.show(
                    context, approvals.first);
                if (mounted) _refreshBloc();
              }
            : inbox,
      ));
    }

    return out;
  }

  // ── Tools ──────────────────────────────────────────────────────

  Widget _manage(SupervisorState state) {
    final assignments = state.assignments;
    final vehicles = assignments
        .map((a) => a.vehicleNo.trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .length;
    final teams = assignments
        .map((a) => a.staffTemplateId?.trim() ?? '')
        .where((t) => t.isNotEmpty)
        .toSet()
        .length;

    final tiles = <_ToolSpec>[
      _ToolSpec(
        icon: Icons.place_outlined,
        label: 'Points',
        sub: _collectionPointCount > 0 ? '$_collectionPointCount' : '',
        color: SupervisorTheme.success,
        onTap: () =>
            _push(const SupervisorCollectionPointsScreen(), shareBloc: true),
      ),
      _ToolSpec(
        icon: Icons.home_work_outlined,
        label: 'Households',
        sub: _householdCount > 0 ? '$_householdCount' : '',
        color: SupervisorTheme.warning,
        onTap: () => _push(const SupervisorHouseholdsScreen(), shareBloc: true),
      ),
      _ToolSpec(
        icon: Icons.local_shipping_outlined,
        label: 'Vehicles',
        sub: vehicles > 0 ? '$vehicles out' : '',
        color: SupervisorTheme.info,
        onTap: () => _push(const SupervisorVehiclesScreen(), shareBloc: true),
      ),
      _ToolSpec(
        icon: Icons.groups_outlined,
        label: 'Teams',
        sub: teams > 0 ? '$teams out' : '',
        color: SupervisorTheme.accent,
        onTap: () => _push(const SupervisorTeamsScreen(), shareBloc: true),
      ),
      _ToolSpec(
        icon: Icons.badge_outlined,
        label: 'Staff',
        sub: '',
        color: SupervisorTheme.primarySoft,
        onTap: () => _push(const SupervisorStaffScreen()),
      ),
      _ToolSpec(
        icon: Icons.how_to_reg_outlined,
        label: 'Attendance',
        sub: '',
        color: SupervisorTheme.success,
        // Read-only oversight: staff directory → each staff's punch records.
        onTap: () => _push(const SupervisorStaffAttendanceScreen()),
      ),
      _ToolSpec(
        icon: Icons.engineering_outlined,
        label: 'Crew',
        sub: '',
        color: SupervisorTheme.info,
        onTap: widget.onOpenTeam,
      ),
      _ToolSpec(
        icon: Icons.map_outlined,
        label: 'Live map',
        sub: '',
        color: SupervisorTheme.danger,
        // The live-tracking map (all vehicles) self-provides its bloc.
        onTap: () => _push(const MapScreen()),
      ),
      _ToolSpec(
        icon: Icons.history_rounded,
        label: 'History',
        sub: '',
        color: SupervisorTheme.neutral,
        onTap: () => _push(const SupervisorHistoryScreen()),
      ),
    ];

    // The three tools a supervisor reaches for during the day sit in one
    // row; everything else is one tap away in "All tools".
    const quick = ['Vehicles', 'Teams', 'Live map'];
    final row = [
      for (final label in quick) tiles.firstWhere((t) => t.label == label),
      _ToolSpec(
        icon: Icons.apps_rounded,
        label: 'All tools',
        sub: '',
        color: SupervisorTheme.neutral,
        onTap: () => _openAllTools(tiles),
      ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final t in row)
          Expanded(
            child: _Shortcut(
              icon: t.icon,
              label: t.label,
              count: t.sub,
              onTap: t.onTap,
            ),
          ),
      ],
    );
  }

  void _openAllTools(List<_ToolSpec> tiles) {
    SSheet.show<void>(
      context,
      builder: (sheetContext) => SSheet(
        title: 'All tools',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var start = 0; start < tiles.length; start += 4)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var offset = 0; offset < 4; offset++)
                    Expanded(
                      child: start + offset >= tiles.length
                          ? const SizedBox.shrink()
                          : _Shortcut(
                              icon: tiles[start + offset].icon,
                              label: tiles[start + offset].label,
                              count: tiles[start + offset].sub,
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                tiles[start + offset].onTap?.call();
                              },
                            ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ── Decision strip ─────────────────────────────────────────────────────

class _Decision {
  const _Decision({
    required this.tone,
    required this.icon,
    required this.count,
    required this.title,
    required this.context,
    required this.onTap,
  });

  final SupervisorTone tone;
  final IconData icon;
  final int count;
  final String title;
  final String context;
  final VoidCallback? onTap;
}

/// "Waiting for your decision": one card of compact rows, most urgent
/// first; nothing at all when there is nothing to decide.
class _DecisionStrip extends StatelessWidget {
  const _DecisionStrip({
    required this.items,
    required this.attentionError,
    required this.onRetry,
    this.onViewAll,
  });

  final List<_Decision> items;
  final String? attentionError;
  final VoidCallback onRetry;
  final VoidCallback? onViewAll;

  static const _maxRows = 4;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty && attentionError == null) return const SizedBox.shrink();
    final total = items.fold<int>(0, (n, d) => n + d.count);
    final shown = items.take(_maxRows).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (items.isNotEmpty)
            SCard(
              padding: EdgeInsets.zero,
              edgeColor: items.first.tone.color,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    child: Row(children: [
                      Expanded(
                        child: Text('Waiting for your decision',
                            style: SupervisorText.label.copyWith(
                                fontWeight: FontWeight.w700)),
                      ),
                      SCountBadge(total),
                    ]),
                  ),
                  for (final (i, d) in shown.indexed) ...[
                    if (i > 0)
                      const Divider(
                          height: 1,
                          indent: 14,
                          color: SupervisorTheme.hairline),
                    _DecisionRow(d: d),
                  ],
                  if (onViewAll != null &&
                      (items.length > _maxRows || total > shown.length)) ...[
                    const Divider(height: 1, color: SupervisorTheme.hairline),
                    InkWell(
                      onTap: onViewAll,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                            minHeight: SupervisorTheme.minTap),
                        child: Center(
                          child: Text('View all in Inbox',
                              style: SupervisorText.label.copyWith(
                                  color: SupervisorTheme.accent,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (attentionError != null)
            InkWell(
              onTap: onRetry,
              borderRadius: SupervisorTheme.controlRadius,
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: SupervisorTheme.minTap),
                child: Row(
                  children: [
                    const Icon(Icons.sync_problem_rounded,
                        size: 18, color: SupervisorTheme.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Some decisions could not be checked.',
                        style: SupervisorText.caption.copyWith(
                            color: SupervisorTheme.warning,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text('Retry',
                        style: SupervisorText.caption.copyWith(
                            color: SupervisorTheme.warning,
                            fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DecisionRow extends StatelessWidget {
  const _DecisionRow({required this.d});

  final _Decision d;

  @override
  Widget build(BuildContext context) {
    final line = [
      d.count > 1 ? '${d.count} ${d.title.toLowerCase()}' : d.title,
      if (d.context.trim().isNotEmpty) d.context.trim(),
    ].join(' · ');
    return InkWell(
      onTap: d.onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              Icon(d.icon, size: 22, color: d.tone.color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.label.copyWith(fontSize: 15),
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: SupervisorTheme.faintText),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripOverview extends StatelessWidget {
  const _TripOverview({required this.state, required this.onOpenTrips});
  final SupervisorState state;
  final VoidCallback? onOpenTrips;

  @override
  Widget build(BuildContext context) {
    final k = state.kpis;
    final cancelled = (state.workbench?.today ?? state.assignments)
        .where((a) => a.isCancelled)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SStatRow(
          gap: 8,
          children: [
            SStatTile(
              value: '${k.inProgress}',
              label: 'Running',
              color: SupervisorTheme.info,
              onTap: onOpenTrips,
            ),
            SStatTile(
              value: '${k.scheduled}',
              label: 'Waiting',
              color: SupervisorTheme.warning,
              onTap: onOpenTrips,
            ),
            SStatTile(
              value: '${k.completed}',
              label: 'Done',
              color: SupervisorTheme.success,
              onTap: onOpenTrips,
            ),
            SStatTile(
              value: '$cancelled',
              label: 'Cancelled',
              color: SupervisorTheme.neutral,
              onTap: onOpenTrips,
            ),
          ],
        ),
        if (state.carriedOver.isNotEmpty) ...[
          const SizedBox(height: 10),
          InkWell(
            onTap: onOpenTrips,
            borderRadius: SupervisorTheme.controlRadius,
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: SupervisorTheme.minTap),
              child: Row(children: [
                const Icon(Icons.history_toggle_off_rounded,
                    size: 18, color: SupervisorTheme.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${state.carriedOver.length} '
                    '${state.carriedOver.length == 1 ? 'trip' : 'trips'} '
                    'from earlier days still open',
                    style: SupervisorText.caption.copyWith(
                        color: SupervisorTheme.warning,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    size: 18, color: SupervisorTheme.warning),
              ]),
            ),
          ),
        ],
      ],
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.count = ''});
  final IconData icon;
  final String label;
  final String count;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: count.isEmpty ? label : '$label, $count',
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: SupervisorTheme.controlRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
              child: Column(children: [
                _GeneratedToolIcon(icon: icon),
                const SizedBox(height: 6),
                Text(label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SupervisorText.caption.copyWith(
                        color: SupervisorTheme.strongText,
                        fontWeight: FontWeight.w600)),
                if (count.isNotEmpty)
                  Text(count,
                      textAlign: TextAlign.center,
                      style: SupervisorText.caption),
              ]),
            ),
          ),
        ),
      );
}

/// Each cell uses the original transparent generated atlas without tinting.
class _GeneratedToolIcon extends StatelessWidget {
  const _GeneratedToolIcon({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final index = <IconData, int>{
          Icons.map_outlined: 0,
          Icons.how_to_reg_outlined: 1,
          Icons.engineering_outlined: 2,
          Icons.grid_view_rounded: 3,
          Icons.place_outlined: 4,
          Icons.home_work_outlined: 5,
          Icons.local_shipping_outlined: 6,
          Icons.groups_outlined: 7,
          Icons.badge_outlined: 8,
          Icons.history_rounded: 9,
        }[icon] ??
        3;
    return ExcludeSemantics(
        child: SizedBox(
      width: 48,
      height: 48,
      child: ClipRect(
          child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: 192,
        maxWidth: 192,
        minHeight: 192,
        maxHeight: 192,
        child: Transform.translate(
          offset:
              Offset(-(index % 4) * 48.0, -(140 + (index ~/ 4) * 340) * .15),
          child: Image.asset('assets/icons/supervisor_tools_atlas.png',
              width: 192, height: 192, filterQuality: FilterQuality.medium),
        ),
      )),
    ));
  }
}

// ── Manage tile ────────────────────────────────────────────────────────

class _ToolSpec {
  const _ToolSpec(
      {required this.icon,
      required this.label,
      required this.sub,
      required this.color,
      required this.onTap});
  final IconData icon;
  final String label;
  final String sub;
  final Color color;
  final VoidCallback? onTap;
}

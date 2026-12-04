import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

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

/// Today tab — the supervisor's control room, top to bottom:
///   1. top bar (identity, duty chip, bell, menu)
///   2. "Needs you now": up to 6 decision cards, red first, or "All clear"
///   3. Today at a glance: trips-done ring + Running / Not started / Done /
///      Cancelled, carried-over strip, "Updated 10:42"
///   4. Today's routes (plan + trip cards, Assign, No collection, Restore)
///   5. Waste collected
///   6. Manage grid (Points, Households, Vehicles, Teams, Staff, Staff
///      attendance, Crew on duty, Live map, Trip history)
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
  });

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
      setState(() => _openTickets = tickets
          .where((t) => !_finalTicketCodes
              .contains((t.statusCode ?? '').toUpperCase()))
          .toList());
    } catch (_) {}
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

    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return RefreshIndicator(
      color: SupervisorTheme.accent,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 4, 16, kSupervisorNavBarHeight + bottom + 24),
        children: [
          _DecisionStrip(
            items: _decisions(state),
            attentionError: state.attentionError,
            onRetry: _refreshBloc,
          ),
          const SizedBox(height: 24),
          _Glance(
            state: state,
            onOpenTrips: widget.onOpenTrips,
            onRefresh: _refreshAll,
          ),
          const SizedBox(height: 24),
          SupervisorTodayOperations(
            updatedAt: state.updatedAt,
            assignments: state.assignments,
            onChanged: () => context.read<SupervisorBloc>().refresh(),
            onOpenTrips: widget.onOpenTrips,
          ),
          const SizedBox(height: 24),
          const SupervisorWasteSummaryCards(),
          const SizedBox(height: 24),
          _manage(state),
        ],
      ),
    );
  }

  // ── 1. Needs you now ───────────────────────────────────────────────

  List<_Decision> _decisions(SupervisorState s) {
    final out = <_Decision>[];
    final inbox = widget.onOpenInbox;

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
            ? [first.areaName, expiry].where((v) => v.trim().isNotEmpty).join(' · ')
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
                await _push(SupervisorBreakdownsScreen(breakdownId: b.uniqueId));
                if (mounted) _refreshBloc();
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
            ? [a.areaName, alert.detail].where((v) => v.trim().isNotEmpty).join(' · ')
            : 'Acknowledge or resolve',
        onTap: delays.length == 1
            ? () async {
                await _push(SupervisorDelayReviewScreen(reportId: alert.refId!));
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
              ? () => SupervisorAssignmentDetailSheet.show(
                  context, overdue.first)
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

    return out.take(6).toList();
  }

  // ── 5. Manage ──────────────────────────────────────────────────────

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

    final tiles = <_ManageTile>[
      _ManageTile(
        icon: Icons.place_outlined,
        label: 'Points',
        sub: '$_collectionPointCount points',
        color: SupervisorTheme.success,
        onTap: () => _push(const SupervisorCollectionPointsScreen(),
            shareBloc: true),
      ),
      _ManageTile(
        icon: Icons.home_work_outlined,
        label: 'Households',
        sub: '$_householdCount homes',
        color: SupervisorTheme.warning,
        onTap: () =>
            _push(const SupervisorHouseholdsScreen(), shareBloc: true),
      ),
      _ManageTile(
        icon: Icons.local_shipping_outlined,
        label: 'Vehicles',
        sub: '$vehicles on trips',
        color: SupervisorTheme.info,
        onTap: () => _push(const SupervisorVehiclesScreen(), shareBloc: true),
      ),
      _ManageTile(
        icon: Icons.groups_outlined,
        label: 'Teams',
        sub: '$teams on trips',
        color: SupervisorTheme.accent,
        onTap: () => _push(const SupervisorTeamsScreen(), shareBloc: true),
      ),
      _ManageTile(
        icon: Icons.badge_outlined,
        label: 'Staff',
        sub: 'Directory',
        color: SupervisorTheme.primarySoft,
        onTap: () => _push(const SupervisorStaffScreen()),
      ),
      _ManageTile(
        icon: Icons.how_to_reg_outlined,
        label: 'Staff attendance',
        sub: 'Punch records',
        color: SupervisorTheme.success,
        // Read-only oversight: staff directory → each staff's punch records.
        onTap: () => _push(const SupervisorStaffAttendanceScreen()),
      ),
      _ManageTile(
        icon: Icons.engineering_outlined,
        label: 'Crew on duty',
        sub: "Today's crew",
        color: SupervisorTheme.info,
        onTap: widget.onOpenTeam,
      ),
      _ManageTile(
        icon: Icons.map_outlined,
        label: 'Live map',
        sub: 'All vehicles',
        color: SupervisorTheme.danger,
        // The live-tracking map (all vehicles) self-provides its bloc.
        onTap: () => _push(const MapScreen()),
      ),
      _ManageTile(
        icon: Icons.history_rounded,
        label: 'Trip history',
        sub: 'Past trips',
        color: SupervisorTheme.neutral,
        onTap: () => _push(const SupervisorHistoryScreen()),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SSectionHeader(title: 'Manage'),
        LayoutBuilder(
          builder: (context, c) {
            const gap = 10.0;
            final cols = c.maxWidth < 330 ? 2 : 3;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final t in tiles) SizedBox(width: w, child: t),
              ],
            );
          },
        ),
      ],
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

class _DecisionStrip extends StatelessWidget {
  const _DecisionStrip({
    required this.items,
    required this.attentionError,
    required this.onRetry,
  });

  final List<_Decision> items;
  final String? attentionError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SSectionHeader(
          title: 'Needs you now',
          count: items.isEmpty ? null : items.fold<int>(0, (n, d) => n + d.count),
        ),
        if (items.isEmpty)
          const _AllClear()
        else
          for (final d in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _DecisionCard(d: d),
            ),
        if (attentionError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: InkWell(
              onTap: onRetry,
              borderRadius: SupervisorTheme.controlRadius,
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: SupervisorTheme.minTap),
                child: Row(
                  children: [
                    const Icon(Icons.sync_problem_rounded,
                        size: 20, color: SupervisorTheme.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Some decisions could not be checked. Tap to retry.',
                        style: SupervisorText.caption.copyWith(
                            color: SupervisorTheme.warning,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({required this.d});

  final _Decision d;

  @override
  Widget build(BuildContext context) {
    return SCard(
      onTap: d.onTap,
      edgeColor: d.tone.color,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              SIconSquare(icon: d.icon, color: d.tone.color, soft: d.tone.soft),
              if (d.count > 1)
                Positioned(
                  top: -6,
                  right: -8,
                  child: SCountBadge(d.count),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.title,
                    style: SupervisorText.label
                        .copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
                if (d.context.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(d.context,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SupervisorText.caption.copyWith(fontSize: 14)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('Review',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: d.tone.color)),
          Icon(Icons.chevron_right_rounded, color: d.tone.color),
        ],
      ),
    );
  }
}

class _AllClear extends StatelessWidget {
  const _AllClear();

  @override
  Widget build(BuildContext context) {
    return SCard(
      color: SupervisorTheme.successSoft,
      borderColor: SupervisorTheme.success.withValues(alpha: 0.25),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: SupervisorTheme.success,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded, color: Colors.white),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('All clear',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: SupervisorTheme.success)),
                SizedBox(height: 2),
                Text('Nothing is waiting for you right now.',
                    style: TextStyle(
                        fontSize: 14, color: SupervisorTheme.strongText)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Today at a glance ──────────────────────────────────────────────────

class _Glance extends StatelessWidget {
  const _Glance({
    required this.state,
    required this.onOpenTrips,
    required this.onRefresh,
  });

  final SupervisorState state;
  final VoidCallback? onOpenTrips;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final k = state.kpis;
    final cancelled = state.assignments.where((a) => a.isCancelled).length;
    final planned = (k.total - cancelled).clamp(0, 1 << 30);
    final done = k.completed;
    final carried = state.carriedOver.length;
    final updated = state.updatedAt == null
        ? null
        : DateFormat('HH:mm').format(state.updatedAt!.toLocal());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SSectionHeader(
          title: 'Today at a glance',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (updated != null)
                Text('Updated $updated', style: SupervisorText.caption),
              SizedBox(
                width: SupervisorTheme.minTap,
                height: SupervisorTheme.minTap,
                child: state.refreshing
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: SupervisorTheme.accent),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Refresh',
                        onPressed: onRefresh,
                        icon: const Icon(Icons.refresh_rounded,
                            color: SupervisorTheme.strongText),
                      ),
              ),
            ],
          ),
        ),
        SCard(
          onTap: onOpenTrips,
          child: Row(
            children: [
              SProgressRing(
                value: planned == 0 ? 0 : done / planned,
                label: '$done/$planned',
                caption: 'trips done',
                color: SupervisorTheme.success,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      planned == 0
                          ? 'No trips planned today'
                          : done >= planned
                              ? 'All trips completed'
                              : '${planned - done} trip${planned - done == 1 ? '' : 's'} still to finish',
                      style: SupervisorText.heading,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${k.inProgress} running · ${k.scheduled} not started',
                      style: SupervisorText.caption.copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: SupervisorTheme.faintText),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SStatRow(children: [
          SStatTile(
            value: '${k.inProgress}',
            label: 'Running',
            color: SupervisorTheme.info,
            onTap: onOpenTrips,
          ),
          SStatTile(
            value: '${k.scheduled}',
            label: 'Not started',
            color: SupervisorTheme.warning,
            onTap: onOpenTrips,
          ),
          SStatTile(
            value: '$done',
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
        ]),
        if (carried > 0) ...[
          const SizedBox(height: 10),
          SBanner(
            tone: SupervisorTone.waiting,
            icon: Icons.history_toggle_off_rounded,
            message:
                '$carried trip${carried == 1 ? '' : 's'} from earlier days still open',
            actionLabel: 'View',
            onAction: onOpenTrips,
          ),
        ],
      ],
    );
  }
}

// ── Manage tile ────────────────────────────────────────────────────────

class _ManageTile extends StatelessWidget {
  const _ManageTile({
    required this.icon,
    required this.label,
    required this.sub,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String sub;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            SIconSquare(
              icon: icon,
              color: color,
              soft: color.withValues(alpha: 0.10),
            ),
            const SizedBox(height: 10),
            Text(label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: SupervisorText.label.copyWith(
                    fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 2),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SupervisorText.caption),
          ],
        ),
      ),
    );
  }
}

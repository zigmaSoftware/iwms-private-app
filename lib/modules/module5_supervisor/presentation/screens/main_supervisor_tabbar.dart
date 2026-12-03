import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/core/permissions/app_screens.dart';
import 'package:iwms_private_app/core/permissions/feature_access.dart';
import 'package:iwms_private_app/logic/auth/auth_bloc.dart';
import 'package:iwms_private_app/logic/auth/auth_event.dart';
import 'package:iwms_private_app/logic/auth/auth_state.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_self_store.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_attendance_screen.dart'
    as attendance;
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_home_page.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_inbox_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_me_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_trips_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_animated_nav_bar.dart';

/// Tabs surfaced in the supervisor shell.
/// The 4 nav slots are: Today / Trips / Inbox / Me.
enum SupervisorNavTab { dashboard, trips, inbox, me }

class MainSupervisorTabBar extends StatelessWidget {
  const MainSupervisorTabBar({
    super.key,
    this.initialTab = SupervisorNavTab.dashboard,
  });

  final SupervisorNavTab initialTab;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<SupervisorBloc>(
      create: (_) => SupervisorBloc(repository: getIt<SupervisorRepository>())
        ..add(const SupervisorLoadRequested()),
      child: _SupervisorShell(initialTab: initialTab),
    );
  }
}

class _SupervisorShell extends StatefulWidget {
  const _SupervisorShell({required this.initialTab});

  final SupervisorNavTab initialTab;

  @override
  State<_SupervisorShell> createState() => _SupervisorShellState();
}

class _SupervisorShellState extends State<_SupervisorShell>
    with WidgetsBindingObserver {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Own punch status drives the top-bar duty chip and the Me tab's dot,
    // whichever tab the shell opens on.
    SupervisorSelfStore.instance.refreshTodayQuietly(_identityEmpId());
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          (ModalRoute.of(context)?.isCurrent ?? false) &&
          _refreshes(_activeTab)) {
        context.read<SupervisorBloc>().add(const SupervisorRefreshRequested());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      context.read<SupervisorBloc>().add(const SupervisorRefreshRequested());
      SupervisorSelfStore.instance.refreshTodayQuietly(_identityEmpId());
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Every slot the shell can show, with the app screen that unlocks it.
  /// Inbox is unconditional (each decision screen keeps its own checks), and
  /// so is Me — a signed-in user can always reach their own profile and sign
  /// out. Me's attendance section is gated by `supervisorAttendance` inside.
  static const _tabScreens = <SupervisorNavTab, String?>{
    SupervisorNavTab.dashboard: AppScreens.supervisorDashboard,
    SupervisorNavTab.trips: AppScreens.supervisorTrips,
    SupervisorNavTab.inbox: null,
    SupervisorNavTab.me: null,
  };

  /// Tabs that show live bloc data and so join the 30 s refresh.
  static bool _refreshes(SupervisorNavTab tab) =>
      tab == SupervisorNavTab.trips ||
      tab == SupervisorNavTab.dashboard ||
      tab == SupervisorNavTab.inbox;

  late SupervisorNavTab _activeTab = widget.initialTab;

  /// Always the full 4 tabs. [SupervisorAnimatedNavBar] is a fixed 4-slot
  /// layout with a hard assertion on that count, not a list that can shrink —
  /// filtering it by grant used to crash the shell outright the moment one
  /// screen (e.g. Attendance) wasn't granted. [_buildTab] shows a "no access"
  /// placeholder in the body instead of hiding the slot.
  List<SupervisorNavTab> get _slotTabs => _tabScreens.keys.toList();

  void _setTab(SupervisorNavTab tab) {
    if (_activeTab == tab) return;
    setState(() => _activeTab = tab);
    if (_refreshes(tab)) {
      context.read<SupervisorBloc>().add(const SupervisorRefreshRequested());
    }
  }

  void _logout() {
    context.read<AuthBloc>().add(AuthLogoutRequested());
  }

  void _openTeam() {
    // Push the read-only team roster, sharing the existing SupervisorBloc.
    final bloc = context.read<SupervisorBloc>();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BlocProvider<SupervisorBloc>.value(
          value: bloc,
          child: Scaffold(
            backgroundColor: SupervisorTheme.background,
            appBar: AppBar(
              backgroundColor: SupervisorTheme.surface,
              foregroundColor: SupervisorTheme.strongText,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              title: const Text('Crew on duty', style: SupervisorText.heading),
            ),
            body: const attendance.SupervisorAttendanceScreen(),
          ),
        ),
      ),
    );
  }

  String _identityName() {
    final state = context.read<AuthBloc>().state;
    if (state is AuthStateAuthenticated) {
      return state.userName.trim().isNotEmpty ? state.userName : 'Supervisor';
    }
    return 'Supervisor';
  }

  /// Supervisor's staff unique id (STC-...), used to fetch the registered
  /// attendance face for the header avatar.
  String? _identityEmpId() {
    final state = context.read<AuthBloc>().state;
    if (state is AuthStateAuthenticated) {
      return state.emp_id;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final name = _identityName();

    final slots = _slotTabs;

    // A tab the user has lost access to (permissions changed while they were
    // signed in) must not leave the shell pointing at nothing.
    if (!slots.contains(_activeTab)) {
      _activeTab = slots.first;
    }
    final activeSlot = slots.indexOf(_activeTab).clamp(0, slots.length - 1);

    return WillPopScope(
      onWillPop: () async {
        final home = slots.first;
        if (_activeTab != home) {
          _setTab(home);
          return false;
        }
        return true;
      },
      child: Scaffold(
        backgroundColor: SupervisorTheme.background,
        extendBody: true,
        body: SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, anim) {
              return FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.02),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              );
            },
            child: KeyedSubtree(
              key: ValueKey<SupervisorNavTab>(_activeTab),
              child: _buildTab(name),
            ),
          ),
        ),
        bottomNavigationBar: BlocBuilder<SupervisorBloc, SupervisorState>(
          builder: (context, state) =>
              ValueListenableBuilder<SupervisorTodayAttendance?>(
            valueListenable: SupervisorSelfStore.instance.today,
            builder: (context, today, _) => SupervisorAnimatedNavBar(
              activeIndex: activeSlot,
              items: [for (final t in slots) _navItemFor(t, state, today)],
              onTabSelected: (index) => _setTab(slots[index]),
            ),
          ),
        ),
      ),
    );
  }

  static String _labelFor(SupervisorNavTab tab) => switch (tab) {
        SupervisorNavTab.dashboard => 'Today',
        SupervisorNavTab.trips => 'Trips',
        SupervisorNavTab.inbox => 'Inbox',
        SupervisorNavTab.me => 'Me',
      };

  SupervisorNavItem _navItemFor(
    SupervisorNavTab tab,
    SupervisorState state,
    SupervisorTodayAttendance? today,
  ) {
    final label = _labelFor(tab);
    switch (tab) {
      case SupervisorNavTab.dashboard:
        return SupervisorNavItem(
          icon: Icons.space_dashboard_outlined,
          selectedIcon: Icons.space_dashboard_rounded,
          label: label,
        );
      case SupervisorNavTab.trips:
        return SupervisorNavItem(
          icon: Icons.local_shipping_outlined,
          selectedIcon: Icons.local_shipping_rounded,
          label: label,
          badgeCount: state.activeTrips.length,
        );
      case SupervisorNavTab.inbox:
        return SupervisorNavItem(
          icon: Icons.inbox_outlined,
          selectedIcon: Icons.inbox_rounded,
          label: label,
          badgeCount: SupervisorInboxCounts.of(state).total,
        );
      case SupervisorNavTab.me:
        // Red dot only once today's status is known and shows no punch-in.
        final notIn = today != null &&
            !today.checkedIn &&
            context.canSeeScreen(AppScreens.supervisorAttendance);
        return SupervisorNavItem(
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
          label: label,
          showDot: notIn,
        );
    }
  }

  Widget _buildTab(String name) {
    final empId = _identityEmpId();
    final requiredScreen = _tabScreens[_activeTab];
    if (requiredScreen != null && !context.canSeeScreen(requiredScreen)) {
      return _NoAccessTab(tabLabel: _labelFor(_activeTab));
    }

    switch (_activeTab) {
      case SupervisorNavTab.dashboard:
        return SupervisorHomePage(
          name: name,
          empId: empId,
          onLogout: _logout,
          onOpenTrips: () => _setTab(SupervisorNavTab.trips),
          onOpenTeam: _openTeam,
          onOpenMe: () => _setTab(SupervisorNavTab.me),
          onOpenInbox: () => _setTab(SupervisorNavTab.inbox),
        );
      case SupervisorNavTab.trips:
        return const SupervisorTripsScreen();
      case SupervisorNavTab.inbox:
        return const SupervisorInboxScreen();
      case SupervisorNavTab.me:
        return SupervisorMeScreen(
          name: name,
          empId: empId,
          onLogout: _logout,
          attendanceAllowed:
              context.canSeeScreen(AppScreens.supervisorAttendance),
        );
    }
  }
}

/// Shown in place of a tab's real content when the signed-in supervisor has
/// not been granted the screen behind it. The nav slot itself always stays —
/// [SupervisorAnimatedNavBar] is a fixed 4-slot layout — so only the body
/// changes.
class _NoAccessTab extends StatelessWidget {
  const _NoAccessTab({required this.tabLabel});

  final String tabLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: SupervisorTheme.background,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SIconSquare(
            icon: Icons.lock_outline_rounded,
            color: SupervisorTheme.neutral,
            soft: SupervisorTheme.neutralSoft,
            size: 64,
          ),
          const SizedBox(height: 16),
          Text(
            "You don't have access to $tabLabel.",
            textAlign: TextAlign.center,
            style: SupervisorText.heading,
          ),
          const SizedBox(height: 6),
          Text(
            'Ask your administrator to grant it in Staff Access Configuration.',
            textAlign: TextAlign.center,
            style: SupervisorText.caption.copyWith(fontSize: 14),
          ),
        ],
      ),
    );
  }
}

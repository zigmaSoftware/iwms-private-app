import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/data/models/trip_retrip_models.dart';
import 'package:iwms_private_app/data/models/vehicle_breakdown_models.dart';
import 'package:iwms_private_app/data/repositories/trip_retrip_repository.dart';
import 'package:iwms_private_app/data/repositories/vehicle_breakdown_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_trip_workbench.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_home_page.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_trips_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_animated_nav_bar.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_card.dart';

final day = DateTime(2026, 12, 7);

Map<String, dynamic> tripJson(String id) => {
      'unique_id': id,
      'status': 'Scheduled',
      'approval_status': 'Approved',
      'trip_date': '2026-12-07',
      'scheduled_time': '08:00:00',
      'panchayat': {'panchayat_name': 'Test area'},
      'effective_staff': {'driver': 'Test driver', 'operator': 'Test operator'},
      'vehicle': {'vehicle_no': 'KL 01 1234'},
      'collection_types': {'has_bin': true},
      'collection_points': [],
    };

SupervisorAssignment trip(String id) =>
    SupervisorAssignment.fromJson(tripJson(id));

class _FakeRepo extends SupervisorRepository {
  @override
  Future<SupervisorTripWorkbench> fetchTripWorkbench() async =>
      SupervisorTripWorkbench(
        serviceDate: day,
        serverNow: DateTime(2026, 12, 7, 10),
        assignments: [for (var i = 0; i < 12; i++) trip('trip-$i')],
      );
}

class _FakeRetrips extends TripRetripRepository {
  @override
  Future<List<TripRetripRequest>> fetchRequests(
          {String? status, bool mine = true}) async =>
      const [];
}

class _FakeBreakdowns extends VehicleBreakdownRepository {
  @override
  Future<List<VehicleBreakdownReport>> fetchBreakdowns(
          {String? approvalStatus, bool mine = false}) async =>
      [];
}

/// The shell's exact chrome: `extendBody: true`, so the nav bar draws over
/// the body and every page has to pad its own list to clear it.
Widget _shell(Widget body, {double bottomInset = 34}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          viewPadding: EdgeInsets.only(bottom: bottomInset),
        ),
        child: Scaffold(
          backgroundColor: Colors.white,
          extendBody: true,
          body: SafeArea(bottom: false, child: body),
          bottomNavigationBar: SupervisorAnimatedNavBar(
            activeIndex: 0,
            onTabSelected: (_) {},
            items: const [
              SupervisorNavItem(
                  icon: Icons.space_dashboard_outlined,
                  selectedIcon: Icons.space_dashboard_rounded,
                  label: 'Today'),
              SupervisorNavItem(
                  icon: Icons.local_shipping_outlined,
                  selectedIcon: Icons.local_shipping_rounded,
                  label: 'Trips'),
              SupervisorNavItem(
                  icon: Icons.inbox_outlined,
                  selectedIcon: Icons.inbox_rounded,
                  label: 'Inbox'),
              SupervisorNavItem(
                  icon: Icons.person_outline_rounded,
                  selectedIcon: Icons.person_rounded,
                  label: 'Me'),
            ],
          ),
        ),
      ),
    );

void _noop() {}

Future<void> _pump(WidgetTester tester, Widget body,
    {double bottomInset = 34}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final repo = _FakeRepo();
  getIt.registerSingleton<SupervisorRepository>(repo);
  addTearDown(() => getIt.unregister<SupervisorRepository>());
  final bloc = SupervisorBloc(
    repository: repo,
    retripRepository: _FakeRetrips(),
    breakdownRepository: _FakeBreakdowns(),
  )..add(const SupervisorLoadRequested());
  addTearDown(bloc.close);

  await tester.pumpWidget(
      _shell(BlocProvider.value(value: bloc, child: body),
          bottomInset: bottomInset));
  await tester.pumpAndSettle();
}

/// Drags until the list reports it has reached the end. A lazy list grows its
/// `maxScrollExtent` as more children build, so one big drag is not enough.
Future<void> _scrollToEnd(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    if (position.pixels >= position.maxScrollExtent - 0.5) return;
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
  }
  fail('list never reached its end');
}

/// Distance between the lowest visible content and the top of the nav bar.
double _clearance(WidgetTester tester, Finder content) {
  final navTop = tester.getTopLeft(find.byType(SupervisorAnimatedNavBar)).dy;
  return navTop - tester.getRect(content).bottom;
}

void main() {
  testWidgets('Today tab scrolls clear of the nav bar with a blank band',
      (tester) async {
    await _pump(
      tester,
      const SupervisorHomePage(
        name: 'Test Supervisor',
        onLogout: _noop,
        onOpenTrips: _noop,
        onOpenTeam: _noop,
        onOpenMe: _noop,
        onOpenInbox: _noop,
      ),
    );
    await _scrollToEnd(tester);

    expect(find.text('All tools'), findsOneWidget,
        reason: 'shortcut row should be scrolled into view');
    expect(_clearance(tester, find.text('All tools')),
        greaterThanOrEqualTo(kSupervisorScrollBottomGap),
        reason: 'last row sits behind the nav bar instead of above it');
    expect(_clearance(tester, find.text('Live map')),
        greaterThanOrEqualTo(kSupervisorScrollBottomGap));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Today tab clearance holds with a large system font',
      (tester) async {
    tester.view.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.platformDispatcher.clearTextScaleFactorTestValue);

    await _pump(
      tester,
      const SupervisorHomePage(
        name: 'Test Supervisor',
        onLogout: _noop,
        onOpenTrips: _noop,
        onOpenTeam: _noop,
        onOpenMe: _noop,
        onOpenInbox: _noop,
      ),
    );
    await _scrollToEnd(tester);

    expect(_clearance(tester, find.text('All tools')),
        greaterThanOrEqualTo(kSupervisorScrollBottomGap));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Today tab clearance holds without a gesture inset',
      (tester) async {
    await _pump(
      tester,
      const SupervisorHomePage(
        name: 'Test Supervisor',
        onLogout: _noop,
        onOpenTrips: _noop,
        onOpenTeam: _noop,
        onOpenMe: _noop,
        onOpenInbox: _noop,
      ),
      bottomInset: 0,
    );
    await _scrollToEnd(tester);

    expect(_clearance(tester, find.text('All tools')),
        greaterThanOrEqualTo(kSupervisorScrollBottomGap));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Trips tab scrolls clear of the nav bar', (tester) async {
    await _pump(tester, const SupervisorTripsScreen());
    await _scrollToEnd(tester);

    expect(find.byType(SupervisorAssignmentCard), findsWidgets);
    final last = tester.getRect(find.byType(SupervisorAssignmentCard).last);
    final navTop = tester.getTopLeft(find.byType(SupervisorAnimatedNavBar)).dy;
    expect(navTop - last.bottom,
        greaterThanOrEqualTo(kSupervisorScrollBottomGap),
        reason: 'last trip card sits behind the nav bar instead of above it');
    expect(tester.takeException(), isNull);
  });
}

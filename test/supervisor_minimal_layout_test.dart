import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_waste_summary_cards.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_card.dart';

SupervisorAssignment _trip(String status) => SupervisorAssignment(
      uniqueId: 'trip-1',
      areaName: 'Ward B',
      zoneId: 'zone-1',
      zoneName: 'Ward B',
      wardName: 'B',
      tripCode: 'TRIP-1',
      wasteTypeName: 'Dry waste, wet waste',
      vehicleNo: 'UP16KT1912',
      driverName: 'Ashish Kasana',
      operatorName: 'Operator',
      status: status,
      approvalStatus: 'APPROVED',
      tripDate: DateTime(2026, 12, 7),
      scheduledTime: '14:28:00',
      remarks: '',
      hasHousehold: true,
      crew: const OperatorTripCrew(
          driver: OperatorTripCrewMember(
              uniqueId: 'driver-1', name: 'Ashish Kasana')),
      stops: List.generate(
          133,
          (i) => SupervisorStop(
              uniqueId: '$i',
              sequence: i,
              isHousehold: true,
              name: 'House $i',
              isCollected: false,
              status: 'PENDING')),
    );

class _WasteRepository extends SupervisorRepository {
  int calls = 0;
  bool unavailable = false;
  @override
  Future<List<SupervisorWasteEvent>> fetchWasteEvents(
      {DateTime? from, DateTime? to}) async {
    calls++;
    if (unavailable) throw Exception('Unavailable');
    return [];
  }
}

void main() {
  testWidgets('compact collection expands in place and retries failed loads',
      (tester) async {
    final repo = _WasteRepository();
    getIt.registerSingleton<SupervisorRepository>(repo);
    final bloc = SupervisorBloc(repository: repo);
    addTearDown(() async {
      await bloc.close();
      await getIt.unregister<SupervisorRepository>();
    });
    await tester.pumpWidget(MaterialApp(
        home: BlocProvider.value(
            value: bloc,
            child: const Scaffold(
                body: SupervisorWasteSummaryCards(compact: true)))));
    await tester.pumpAndSettle();
    expect(find.text('0 kg'), findsOneWidget);
    expect(find.text('Week'), findsNothing);
    expect(find.text('Details'), findsNothing);
    await tester.tap(find.text('Collected today'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.expand_less_rounded), findsOneWidget);
    await tester.tap(find.text('Collected today'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
    repo.unavailable = true;
    await tester.pumpWidget(MaterialApp(
        home: BlocProvider.value(
      value: bloc,
      child: Scaffold(
          body: SupervisorWasteSummaryCards(
        compact: true,
        refreshToken: DateTime(2026, 12, 7),
      )),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('0 kg'), findsNothing);
    repo.unavailable = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('0 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.6]) {
      testWidgets(
          'scheduled card actions fit at width $width and text scale $scale',
          (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var opened = false;
        await tester.pumpWidget(MaterialApp(
            home: MediaQuery(
          data: MediaQueryData(
              size: Size(width, 844), textScaler: TextScaler.linear(scale)),
          child: Scaffold(
              body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SupervisorAssignmentCard(
                      assignment: _trip('SCHEDULED'),
                      serverNow: DateTime(2026, 12, 7, 10),
                      onTap: () => opened = true,
                      onActions: () {},
                      onNoCollection: () {}))),
        )));
        await tester.pumpAndSettle();
        expect(find.text('133 households planned'), findsOneWidget);
        expect(find.text('UP 16 KT 1912'), findsOneWidget);
        expect(find.text('Starts 14:28'), findsOneWidget);
        expect(find.byTooltip('Crew'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('View trip'));
        expect(opened, isTrue);
        await tester.tap(find.byTooltip('More actions'));
        await tester.pumpAndSettle();
        expect(find.text('No collection today'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('running card keeps live tracking as its primary action',
      (tester) async {
    var tracked = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SupervisorAssignmentCard(
      assignment: _trip('IN_PROGRESS'),
      onTap: () {},
      onNavigate: () => tracked = true,
    ))));
    expect(find.text('133 households planned'), findsNothing);
    await tester.tap(find.text('Track vehicle'));
    expect(tracked, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('route heading makes no unsupported all-on-track claim',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SupervisorRoutesSummary(routes: 1, needsAttention: 0))));
    expect(find.text('All on track'), findsNothing);
  });
}

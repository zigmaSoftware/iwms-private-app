import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/trip_lifecycle_control.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('Visual reason submits its backend code at text scale $scale',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      EndTripReason? result;
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: Builder(builder: (context) => TextButton(
          onPressed: () async {
            result = await showEndTripReasonSheet(context,
              pendingBinCount: 0, pendingHouseholdCount: 132,
              reasonCodes: const [
                RetripReasonCode(value: 'VEHICLE_FULL', label: 'Vehicle full'),
                RetripReasonCode(value: 'SHIFT_END', label: 'Shift ending'),
                RetripReasonCode(value: 'ROAD_BLOCKED', label: 'Road blocked'),
                RetripReasonCode(value: 'WEIGHMENT', label: 'Going for weighment'),
                RetripReasonCode(value: 'OTHER', label: 'Other'),
              ]);
          },
          child: const Text('Open'),
        ))),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(TextField), findsNothing);
      final send = find.widgetWithText(ElevatedButton, 'Send request');
      expect(tester.widget<ElevatedButton>(send).onPressed, isNull);
      await tester.ensureVisible(find.text('Truck full'));
      await tester.tap(find.text('Truck full'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(result?.code, 'VEHICLE_FULL');
      expect(result?.note, '');
    });
  }
}

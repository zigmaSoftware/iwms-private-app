import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/waste_breakdown_window.dart';

void main() {
  test('bin stop keeps both photo URLs when its sequence changes', () {
    final stop = OperatorTripCollectionPoint.fromJson({
      'unique_id': 'STOP-1',
      'sequence': 2,
      'is_collected': true,
      'status': 'Collected',
      'collected_at': null,
      'collected_weight_kg': 12,
      'collection_point': {'unique_id': 'CP-1', 'name': 'Market'},
      'bin': {
        'unique_id': 'BIN-1',
        'bin_name': 'Green bin',
        'bin_qr': 'BIN-1',
        'bin_capacity': 100
      },
      'before_image_url': 'https://example.test/before.jpg',
      'after_image_url': 'https://example.test/after.jpg',
    });
    final resequenced = stop.copyWith(sequence: 3);
    expect(resequenced.beforeImageUrl, endsWith('/before.jpg'));
    expect(resequenced.afterImageUrl, endsWith('/after.jpg'));
  });

  testWidgets(
      'expanded bin collection labels both photo slots on a narrow phone',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => showWasteBreakdownWindow(
                            context,
                            title: 'Market',
                            subtitle: 'Green bin',
                            rows: const [
                              WasteBreakdownRow(wasteType: 'Dry', weightKg: 12)
                            ],
                            beforeImageUrl: '',
                            afterImageUrl: 'https://example.test/after.jpg',
                          ),
                      child: const Text('Show')),
                ))));
    await tester.tap(find.text('Show'));
    await tester.pump();
    expect(find.text('Before'), findsOneWidget);
    expect(find.text('After'), findsOneWidget);
    expect(find.text('No photo recorded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

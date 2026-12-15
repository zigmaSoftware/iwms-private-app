import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';

void main() {
  test('Today uses the all-stop total when only the first page is embedded',
      () {
    final trip = OperatorTripToday.fromJson({
      'assignment_unique_id': 'TRIP-1',
      'trip_date': '2026-12-14',
      'status': 'In Progress',
      'progress': {'total': 25, 'collected': 25},
      'total_collected_weight_kg': '125.00',
      'weighment_revision': '2026-12-14T09:00:00Z',
      'collection_points': [
        {
          'unique_id': 'STOP-1',
          'sequence': 1,
          'status': 'Collected',
          'is_collected': true,
          'collected_weight_kg': '5.00',
          'weight_source': 'weighbridge_allocated',
          'collection_point': {'unique_id': 'CP-1', 'name': 'Market'},
          'bin': {'unique_id': 'BIN-1', 'bin_name': 'Mixed'},
        },
      ],
    });
    expect(trip.totalCollectedWeightKg, 125);
    expect(trip.toHistorySummary().totalWeightKg, 125);
    expect(trip.collectionPoints.single.weightSource, 'weighbridge_allocated');
    expect(trip.withCollectionPoints(trip.collectionPoints).weighmentRevision,
        '2026-12-14T09:00:00Z');
  });

  test('deleted weighment leaves history weight unset', () {
    final event = BinCollectionEventEntry.fromJson({
      'unique_id': 'EVENT-1',
      'event_at': '2026-12-14T09:00:00Z',
      'collected_weight_kg': null,
      'scanned_qr': 'BIN-1',
    });
    expect(event.collectedWeightKg, isNull);
  });
}

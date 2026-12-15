import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/modules/module3_operator/offline/pending_record.dart';
import 'package:iwms_private_app/modules/module3_operator/offline/pending_finalize_record.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_inbox_screen.dart';

void main() {
  test('offline household records keep their trip and account through storage',
      () {
    final sub = PendingRecord(
      screenId: 'visit-1',
      assignmentId: 'trip-1',
      ownerId: 'driver-1',
      customerId: 'customer-1',
      customerName: 'Customer',
      contactNo: '',
      wasteTypeId: 'wet',
      weight: '12.5',
      imagePath: '/tmp/photo.jpg',
    );
    final restoredSub = PendingRecord.fromMap(sub.toMap());
    expect(restoredSub.assignmentId, 'trip-1');
    expect(restoredSub.ownerId, 'driver-1');
    final finalization = PendingFinalizeRecord(
      screenId: 'visit-1',
      assignmentId: 'trip-1',
      ownerId: 'driver-1',
      customerId: 'customer-1',
      totalWeight: 12.5,
    );
    final restoredFinalization =
        PendingFinalizeRecord.fromMap(finalization.toMap());
    expect(restoredFinalization.assignmentId, 'trip-1');
    expect(restoredFinalization.ownerId, 'driver-1');
  });

  test('supervisor badge includes extra stops and grievances', () {
    final count = SupervisorInboxCounts.of(
      const SupervisorState(),
      extras: 2,
      grievances: 3,
    );
    expect(count.total, 5);
  });
}

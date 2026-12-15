import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/data/repositories/operator_trip_repository.dart';
import 'package:iwms_private_app/modules/module2_driver/data/pending_bin_scan_queue.dart';

class _OfflineRepository extends OperatorTripRepository {
  _OfflineRepository({this.succeed = false});
  final bool succeed;
  String? receivedSubmissionId;
  String? receivedProofVersion;

  @override
  Future<BinScanSubmitResult> scanBin({
    required String binQr,
    String? clientSubmissionId,
    String? proofVersion,
    double? weightKg,
    String action = 'collect',
    double? latitude,
    double? longitude,
    String? notes,
    String? statusReason,
    File? evidenceImage,
    File? afterImage,
  }) async {
    receivedSubmissionId = clientSubmissionId;
    receivedProofVersion = proofVersion;
    expect(await evidenceImage!.exists(), isTrue);
    expect(await afterImage!.exists(), isTrue);
    if (!succeed) {
      throw OperatorTripException(
          code: 'NETWORK_UNREACHABLE', message: 'offline');
    }
    return BinScanSubmitResult(
      context: const BinScanValidateResult(
        bin: OperatorTripBinBrief(
            uniqueId: 'BIN-1',
            binName: 'Bin',
            binQr: 'BIN-1',
            binCapacity: 100),
        collectionPoint:
            OperatorTripCollectionPointBrief(uniqueId: 'CP-1', name: 'Point'),
        assignment: {},
        progress: OperatorTripProgress.empty,
      ),
      eventUniqueId: 'event-1',
      eventAt: DateTime.now(),
      eventType: 'Collected',
      collectedWeightKg: 4.5,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pending bin proof survives a new queue instance and failed sync',
      () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('iwms-bin-queue-');
    addTearDown(() => directory.delete(recursive: true));
    final before = File('${directory.path}/camera-before.jpg')
      ..writeAsBytesSync([1, 2]);
    final after = File('${directory.path}/camera-after.jpg')
      ..writeAsBytesSync([3, 4]);
    final queue = PendingBinScanQueue(storageDirectory: () async => directory);
    await queue.save(
      ownerId: 'driver-1',
      submissionId: 'visit-1',
      binQr: 'BIN-1',
      action: 'collect',
      weightKg: 4.5,
      beforePhoto: before,
      afterPhoto: after,
    );
    await before.delete();
    await after.delete();

    final resumed =
        PendingBinScanQueue(storageDirectory: () async => directory);
    expect(await resumed.countFor('driver-1'), 1);
    expect(await resumed.countFor('driver-2'), 0);
    final repository = _OfflineRepository();
    expect(await resumed.syncFor('driver-1', repository), 0);
    expect(repository.receivedSubmissionId, 'visit-1');
    expect(repository.receivedProofVersion, '2');
    expect(await resumed.countFor('driver-1'), 1);
    expect(await resumed.syncFor('driver-1', _OfflineRepository(succeed: true)),
        1);
    expect(await resumed.countFor('driver-1'), 0);
    expect(
        await Directory('${directory.path}/pending_bin_scans').list().isEmpty,
        isTrue);
  });
}

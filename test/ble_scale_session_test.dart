import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/core/scale/ble_scale_service.dart';

void main() {
  testWidgets('broadcast scale stays ready when collection sheets change',
      (tester) async {
    final scale = BleScaleService.instance;
    scale.mode = BleScaleMode.broadcast;
    scale.status.value = BleScaleStatus.connected;
    addTearDown(scale.stop);

    await scale.release();
    await tester.pump(const Duration(minutes: 1));
    expect(scale.status.value, BleScaleStatus.connected);

    // The next household or bin sheet cancels the pending idle stop.
    await scale.start();
    await tester.pump(BleScaleService.idleStopDelay);
    expect(scale.status.value, BleScaleStatus.connected);
  });

  testWidgets('idle broadcast scan eventually stops to save battery',
      (tester) async {
    final scale = BleScaleService.instance;
    scale.mode = BleScaleMode.broadcast;
    scale.status.value = BleScaleStatus.connected;
    addTearDown(scale.stop);

    await scale.release();
    await tester.pump(BleScaleService.idleStopDelay);
    await tester.pump();
    expect(scale.status.value, BleScaleStatus.idle);
  });
}

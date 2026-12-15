import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/core/scale/ble_scan_pacer.dart';

void main() {
  test('rapid collection sheets wait before a fifth BLE scan', () {
    final pacer = BleScanPacer();
    final now = DateTime(2026, 12, 14, 14, 59);
    for (var i = 0; i < 4; i++) {
      final at = now.add(Duration(seconds: i * 3));
      expect(pacer.delayUntilNext(at), Duration.zero);
      pacer.recordStart(at);
    }
    expect(pacer.delayUntilNext(now.add(const Duration(seconds: 12))),
        const Duration(seconds: 19));
    expect(pacer.delayUntilNext(now.add(const Duration(seconds: 31))),
        Duration.zero);
  });

  test('Android throttle imposes a cooldown even with fewer scans', () {
    final pacer = BleScanPacer();
    final now = DateTime(2026, 12, 14, 14, 59);
    pacer.recordThrottle(now);
    expect(pacer.delayUntilNext(now.add(const Duration(seconds: 5))),
        const Duration(seconds: 30));
    expect(pacer.delayUntilNext(now.add(const Duration(seconds: 35))),
        Duration.zero);
  });
}

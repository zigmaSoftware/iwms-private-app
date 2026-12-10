import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/core/scale/scale_reading.dart';

void main() {
  test('protocol example 2: 00 0F A0 02 24 is 40.00 kg', () {
    final r = ScaleReading.decode([0x00, 0x0F, 0xA0, 0x02, 0x24])!;
    expect(r.unit, ScaleUnit.kg);
    expect(r.decimals, 2);
    expect(r.display, '40.00');
    expect(r.kg, closeTo(40.0, 1e-9));
    expect(r.batteryBars, 4);
    expect(r.locked, isFalse);
    expect(r.negative, isFalse);
    expect(r.overload, isFalse);
  });

  test('protocol example 1: 00 0F 64 06 14 is 15:10.0 Taiwan catty', () {
    final r = ScaleReading.decode([0x00, 0x0F, 0x64, 0x06, 0x14])!;
    expect(r.unit, ScaleUnit.tl);
    expect(r.display, '15:10.0');
    expect(r.kg, closeTo(15 * 0.6 + 10 * 0.6 / 16, 1e-9));
  });

  test('status bits: locked, negative, overload, grams', () {
    // b4 = 0111 0001: overload, locked, negative, unit g; 1 decimal.
    final r = ScaleReading.decode([0x00, 0x01, 0xF4, 0x71, 0x13])!;
    expect(r.unit, ScaleUnit.g);
    expect(r.locked, isTrue);
    expect(r.negative, isTrue);
    expect(r.overload, isTrue);
    expect(r.display, '-50.0');
    expect(r.kg, closeTo(-0.05, 1e-9));
    expect(r.batteryBars, 3);
  });

  test('short packets are ignored', () {
    expect(ScaleReading.decode([0x00, 0x01]), isNull);
  });

  test('non-mass units have no kg value', () {
    final r = ScaleReading.decode([0x00, 0x00, 0x0A, 0x09, 0x00])!;
    expect(r.unit, ScaleUnit.newton);
    expect(r.kg, isNull);
  });
}

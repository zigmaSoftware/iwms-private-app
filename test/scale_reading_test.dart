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

  test('IF_B7 broadcast: bytes 10-11 / 100, byte 14 = kg', () {
    final r = ScaleReading.fromBroadcast(_advert(raw: 2550))!;
    expect(r.unit, ScaleUnit.kg);
    expect(r.kg, closeTo(25.50, 1e-9));
    expect(r.display, '25.50');
    expect(r.batteryBars, isNull);
  });

  test('real IF_B7 capture (nRF Connect): 0.40 kg, unit byte 0xA1', () {
    final bytes = <int>[];
    const hex = '00010203112AC01911240F01002801F4A1B170';
    for (var i = 0; i < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    final r = ScaleReading.fromBroadcast(bytes)!;
    expect(r.unit, ScaleUnit.kg);
    expect(r.kg, closeTo(0.40, 1e-9));
  });

  test('IF_B7 broadcast in lb converts to kg', () {
    final r = ScaleReading.fromBroadcast(_advert(raw: 1000, kg: false))!;
    expect(r.unit, ScaleUnit.lb);
    expect(r.kg, closeTo(4.5359237, 1e-6));
  });

  test('other manufacturers and short adverts are ignored', () {
    final other = _advert(raw: 100)..[1] = 0x02;
    expect(ScaleReading.fromBroadcast(other), isNull);
    expect(ScaleReading.fromBroadcast([0x00, 0x01, 0x05]), isNull);
    expect(ScaleReading.fromBroadcast(const []), isNull);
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

/// IF_B7 advertisement as flutter_reactive_ble delivers it: company id 0x0100
/// little-endian, then the payload the vendor app indexes from 0.
List<int> _advert({required int raw, bool kg = true}) {
  final p = List<int>.filled(17, 0);
  p[10] = (raw >> 8) & 0xFF;
  p[11] = raw & 0xFF;
  p[14] = kg ? 1 : 0;
  return [0x00, 0x01, ...p];
}


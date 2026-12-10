/// Decoders for the WeiHeng BLE scales.
///
/// Two transports exist:
///
/// 1. Broadcast (what the scale we have actually does, reverse-engineered
///    from the vendor app "Dyna", com.flying_kiwi.dyna): the scale never
///    accepts a connection. It advertises as "IF_B7" and puts the weight in
///    manufacturer data, company id 0x0100. With the company id stripped
///    (Android's getManufacturerSpecificData):
///      p[10]..p[11]  weight, big-endian, / 100
///      p[3]..p[8]    the scale's MAC address
///      p[14]         low nibble 1 = kg, otherwise lb (seen: 0xA1)
///    See [ScaleReading.fromBroadcast].
///
/// 2. GATT, per "bluetooth communication protocol.docx" (BLE 5.3, service
///    0xFFE0) for models that do accept connections:
///
/// Uplink (notify on 0xFFE1) is a 5-byte packet:
///   b1..b3  weight; (b1·65536 + b2·256 + b3) / 10^n
///           for catty / lb-oz units: b1·256+b2 = jin/lb, b3/10^n = liang/oz
///   b4      bit7 backlight · bit6 overload · bit5 locked · bit4 negative
///           bits3-0 unit (0001 g, 0010 kg, 0011 jin, 0100 lb, 0101 oz, …)
///   b5      bits5-4 decimals n · bits3-0 battery (0..4 bars)
///
/// Downlink (write to 0xFFE2) is one command byte, see [ScaleCommand].
library;

import 'dart:math' as math;

enum ScaleUnit {
  g('g'),
  kg('kg'),
  jin('jin'),
  lb('lb'),
  oz('oz'),
  tl('tl'),
  hkj('hkj'),
  lbOz('lb:oz'),
  newton('N'),
  viss('viss'),
  ml('ml'),
  unknown('?');

  const ScaleUnit(this.label);
  final String label;

  static ScaleUnit fromCode(int code) => switch (code) {
        0x1 => g,
        0x2 => kg,
        0x3 => jin,
        0x4 => lb,
        0x5 => oz,
        0x6 => tl,
        0x7 => hkj,
        0x8 => lbOz,
        0x9 => newton,
        0xA => viss,
        0xB => ml,
        _ => unknown,
      };

  /// Units whose first two bytes are a whole major unit and third byte a
  /// (decimal) minor unit: Taiwan catty, Hong Kong catty, lb/oz.
  bool get isCompound => this == tl || this == hkj || this == lbOz;
}

class ScaleReading {
  const ScaleReading({
    required this.value,
    required this.unit,
    required this.decimals,
    required this.negative,
    required this.overload,
    required this.locked,
    required this.backlight,
    required this.batteryBars,
    required this.raw,
    this.minorValue,
  });

  /// Magnitude in [unit] (for compound units: the major part only).
  final double value;

  /// Compound units only: the minor part (liang / oz).
  final double? minorValue;
  final ScaleUnit unit;
  final int decimals;
  final bool negative;
  final bool overload;

  /// The scale has locked (held) a stable weight.
  final bool locked;
  final bool backlight;

  /// 0..4 bars; 0 means under 25 % (the scale flashes its battery icon).
  /// Null when the scale does not report it (broadcast scales).
  final int? batteryBars;
  final List<int> raw;

  /// Signed weight in kilograms, or null when the unit is not a mass the
  /// app can convert (N, ml, unknown).
  double? get kg {
    final sign = negative ? -1 : 1;
    final double? v = switch (unit) {
      ScaleUnit.g => value / 1000,
      ScaleUnit.kg => value,
      ScaleUnit.jin => value * 0.5,
      ScaleUnit.lb => value * 0.45359237,
      ScaleUnit.oz => value * 0.028349523125,
      ScaleUnit.viss => value * 1.632932532,
      // 1 Taiwan catty = 0.6 kg = 16 liang; 1 HK catty = 0.60478982 kg.
      ScaleUnit.tl => value * 0.6 + (minorValue ?? 0) * 0.6 / 16,
      ScaleUnit.hkj => value * 0.60478982 + (minorValue ?? 0) * 0.60478982 / 16,
      ScaleUnit.lbOz =>
        value * 0.45359237 + (minorValue ?? 0) * 0.028349523125,
      ScaleUnit.newton || ScaleUnit.ml || ScaleUnit.unknown => null,
    };
    return v == null ? null : v * sign;
  }

  /// What the scale's own screen shows, e.g. "40.00", "-1.25", "15:10.0".
  String get display {
    final sign = negative ? '-' : '';
    if (unit.isCompound) {
      return '$sign${value.toStringAsFixed(0)}:'
          '${(minorValue ?? 0).toStringAsFixed(decimals)}';
    }
    return '$sign${value.toStringAsFixed(decimals)}';
  }

  ScaleReading withLocked(bool value) => ScaleReading(
        value: this.value,
        minorValue: minorValue,
        unit: unit,
        decimals: decimals,
        negative: negative,
        overload: overload,
        locked: value,
        backlight: backlight,
        batteryBars: batteryBars,
        raw: raw,
      );

  /// Company identifier the IF_B7 broadcast scale uses.
  static const int broadcastCompanyId = 0x0100;

  /// Decodes an IF_B7 advertisement. [manufacturerData] is as
  /// flutter_reactive_ble gives it: the 2-byte company id (little-endian)
  /// followed by the payload. Null when it is not this scale's format.
  ///
  /// The broadcast carries no "stable" flag; the service derives [locked]
  /// from consecutive equal readings.
  static ScaleReading? fromBroadcast(List<int> manufacturerData) {
    if (manufacturerData.length < 2 + 15) return null;
    final company =
        (manufacturerData[0] & 0xFF) | ((manufacturerData[1] & 0xFF) << 8);
    if (company != broadcastCompanyId) return null;
    final p = manufacturerData.sublist(2);
    final raw = ((p[10] & 0xFF) << 8) | (p[11] & 0xFF);
    return ScaleReading(
      value: raw / 100,
      // The vendor app tests p[14] == 1, but our unit sends 0xA1 (upper
      // nibble varies), so only the low nibble is the unit: 1 = kg.
      unit: (p[14] & 0x0F) == 1 ? ScaleUnit.kg : ScaleUnit.lb,
      decimals: 2,
      negative: false,
      overload: false,
      locked: false,
      backlight: false,
      batteryBars: null,
      raw: List.unmodifiable(manufacturerData),
    );
  }

  /// Decodes one GATT uplink packet; null when it is not a 5-byte packet.
  static ScaleReading? decode(List<int> bytes) {
    if (bytes.length < 5) return null;
    final b1 = bytes[0] & 0xFF;
    final b2 = bytes[1] & 0xFF;
    final b3 = bytes[2] & 0xFF;
    final b4 = bytes[3] & 0xFF;
    final b5 = bytes[4] & 0xFF;

    final unit = ScaleUnit.fromCode(b4 & 0x0F);
    final decimals = (b5 >> 4) & 0x03;
    final divisor = math.pow(10, decimals).toDouble();

    double value;
    double? minor;
    if (unit.isCompound) {
      value = (b1 * 256 + b2).toDouble();
      minor = b3 / divisor;
    } else {
      value = (b1 * 65536 + b2 * 256 + b3) / divisor;
    }

    return ScaleReading(
      value: value,
      minorValue: minor,
      unit: unit,
      decimals: decimals,
      negative: (b4 & 0x10) != 0,
      locked: (b4 & 0x20) != 0,
      overload: (b4 & 0x40) != 0,
      backlight: (b4 & 0x80) != 0,
      batteryBars: (b5 & 0x0F).clamp(0, 4),
      raw: List.unmodifiable(bytes.take(5)),
    );
  }
}

/// Downlink command bytes (write to 0xFFE2). Bits can be OR-ed together,
/// e.g. tare + lock = 0x30.
abstract final class ScaleCommand {
  /// Command 1 (00xxxxxx): tare / zero.
  static const int tare = 0x10;

  /// Command 1: toggle lock (hold the current weight).
  static const int toggleLock = 0x20;

  /// Command 1: switch to kilograms.
  static const int unitKg = 0x02;

  /// Command 2 (01xxxxxx): backlight on/off.
  static const int toggleBacklight = 0x48;
}

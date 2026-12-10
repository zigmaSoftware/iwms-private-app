import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'scale_reading.dart';

/// Where the link to the scale is.
enum BleScaleStatus {
  /// Not started, or stopped by the user.
  idle,

  /// Missing Bluetooth / location permission.
  noPermission,

  /// Bluetooth is off (or location services off on Android 11 and older).
  bluetoothOff,
  scanning,

  /// Scan finished without seeing a scale.
  notFound,
  connecting,
  connected,

  /// The link dropped; a reconnect is scheduled.
  reconnecting,
  error,
}

/// One shared connection to the WeiHeng BLE scale (BLE 5.3, GATT).
///
/// This is Bluetooth Low Energy: the app scans and connects by itself, no
/// pairing in Android settings is needed (and the scale never shows as
/// "connected" there). Only one phone/app can hold the connection at a
/// time, so the vendor app must be closed first.
class BleScaleService {
  BleScaleService._();
  static final BleScaleService instance = BleScaleService._();

  static final Uuid serviceUuid = Uuid.parse('ffe0');
  static final Uuid notifyUuid = Uuid.parse('ffe1');
  static final Uuid writeUuid = Uuid.parse('ffe2');

  /// Advertised name per the protocol document ("WeiHeng").
  static const String nameHint = 'weiheng';
  static const _prefsKey = 'ble_scale_device_id';

  final FlutterReactiveBle _ble = FlutterReactiveBle();

  final ValueNotifier<BleScaleStatus> status =
      ValueNotifier(BleScaleStatus.idle);
  final ValueNotifier<ScaleReading?> reading = ValueNotifier(null);
  final ValueNotifier<String?> deviceName = ValueNotifier(null);

  /// When the last packet arrived; readings older than a few seconds are
  /// stale (scale switched off or out of range).
  DateTime? lastPacketAt;
  String? lastError;

  String? _deviceId;
  StreamSubscription<DiscoveredDevice>? _scanSub;
  StreamSubscription<ConnectionStateUpdate>? _connSub;
  StreamSubscription<List<int>>? _notifySub;
  Timer? _scanTimeout;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;

  /// True while the user wants a connection; drives auto-reconnect.
  bool _wanted = false;

  bool get isConnected => status.value == BleScaleStatus.connected;

  bool get isFresh =>
      lastPacketAt != null &&
      DateTime.now().difference(lastPacketAt!) < const Duration(seconds: 3);

  /// Start (or keep) a connection: permissions, scan, connect, subscribe.
  Future<void> start() async {
    _wanted = true;
    if (status.value == BleScaleStatus.connected ||
        status.value == BleScaleStatus.connecting ||
        status.value == BleScaleStatus.scanning) {
      return;
    }
    if (!await _ensurePermissions()) {
      status.value = BleScaleStatus.noPermission;
      return;
    }
    final ble = await _ble.statusStream
        .firstWhere((s) => s != BleStatus.unknown)
        .timeout(const Duration(seconds: 5), onTimeout: () => _ble.status);
    if (ble == BleStatus.poweredOff ||
        ble == BleStatus.locationServicesDisabled) {
      status.value = BleScaleStatus.bluetoothOff;
      lastError = ble == BleStatus.locationServicesDisabled
          ? 'Turn on Location (needed for Bluetooth scanning on this phone).'
          : 'Turn on Bluetooth.';
      return;
    }
    if (ble == BleStatus.unauthorized) {
      status.value = BleScaleStatus.noPermission;
      return;
    }
    _deviceId ??= (await SharedPreferences.getInstance()).getString(_prefsKey);
    _scan();
  }

  /// Stop and forget the connection until [start] is called again.
  Future<void> stop() async {
    _wanted = false;
    _reconnectTimer?.cancel();
    await _teardown();
    status.value = BleScaleStatus.idle;
  }

  /// Forget the remembered scale so the next [start] picks any WeiHeng
  /// scale nearby (e.g. after swapping the device).
  Future<void> forgetDevice() async {
    _deviceId = null;
    deviceName.value = null;
    (await SharedPreferences.getInstance()).remove(_prefsKey);
  }

  Future<void> tare() => _send(ScaleCommand.tare);
  Future<void> toggleLock() => _send(ScaleCommand.toggleLock);

  /// Per the protocol, saving needs a locked (stable) weight: if the scale
  /// is not locked yet, send lock and wait briefly for the locked packet.
  /// Returns the reading to save, or null if none arrived.
  Future<ScaleReading?> lockedReading(
      {Duration wait = const Duration(seconds: 2)}) async {
    final now = reading.value;
    if (now == null) return null;
    if (now.locked) return now;
    await _send(ScaleCommand.toggleLock);
    final done = Completer<ScaleReading?>();
    void listener() {
      final r = reading.value;
      if (r != null && r.locked && !done.isCompleted) done.complete(r);
    }

    reading.addListener(listener);
    final timer = Timer(wait, () {
      if (!done.isCompleted) done.complete(reading.value);
    });
    final result = await done.future;
    timer.cancel();
    reading.removeListener(listener);
    return result;
  }

  // ── Internals ─────────────────────────────────────────────────────────

  Future<bool> _ensurePermissions() async {
    if (!Platform.isAndroid) return true; // iOS asks on first use.
    final scan = await Permission.bluetoothScan.request();
    final connect = await Permission.bluetoothConnect.request();
    // Android 11 and older scan only with location; on 12+ the manifest
    // marks BLUETOOTH_SCAN "neverForLocation", so this may be declined.
    await Permission.locationWhenInUse.request();
    return scan.isGranted && connect.isGranted;
  }

  bool _looksLikeScale(DiscoveredDevice d) {
    if (_deviceId != null && d.id == _deviceId) return true;
    if (d.name.toLowerCase().contains(nameHint)) return true;
    return d.serviceUuids.contains(serviceUuid);
  }

  void _scan() {
    status.value = BleScaleStatus.scanning;
    _scanSub?.cancel();
    _scanTimeout?.cancel();
    DiscoveredDevice? firstMatch;

    void pick(DiscoveredDevice d) {
      _scanTimeout?.cancel();
      _scanSub?.cancel();
      _scanSub = null;
      _connect(d.id, d.name);
    }

    // No service filter: many scales do not put 0xFFE0 in the advert, so
    // match by name / remembered id / service instead.
    _scanSub = _ble
        .scanForDevices(
            withServices: const [],
            scanMode: ScanMode.lowLatency,
            requireLocationServicesEnabled: false)
        .listen((d) {
      if (!_looksLikeScale(d)) return;
      // The remembered scale wins immediately; otherwise take the first
      // match after a short wait so a remembered one can still show up.
      if (_deviceId != null && d.id == _deviceId) {
        pick(d);
        return;
      }
      firstMatch ??= d;
    }, onError: (Object e) {
      _fail('Scan failed: $e');
    });

    var waited = 0;
    _scanTimeout = Timer.periodic(const Duration(seconds: 1), (t) {
      waited++;
      if (firstMatch != null && (_deviceId == null || waited >= 3)) {
        pick(firstMatch!);
      } else if (waited >= 12) {
        t.cancel();
        _scanSub?.cancel();
        _scanSub = null;
        lastError = 'No scale found. Switch the scale on, keep it close, '
            'and close the scale\'s own app.';
        // Not seen at all: stop here (no endless background scanning);
        // the user taps "Search again". Reconnects only follow a link
        // that was up.
        status.value = BleScaleStatus.notFound;
      }
    });
  }

  void _connect(String id, String name) {
    status.value = BleScaleStatus.connecting;
    deviceName.value = name.trim().isEmpty ? id : name.trim();
    _connSub?.cancel();
    _connSub = _ble
        .connectToDevice(
          id: id,
          servicesWithCharacteristicsToDiscover: {
            serviceUuid: [notifyUuid, writeUuid],
          },
          connectionTimeout: const Duration(seconds: 15),
        )
        .listen((u) async {
      switch (u.connectionState) {
        case DeviceConnectionState.connected:
          _deviceId = id;
          _reconnectAttempt = 0;
          (await SharedPreferences.getInstance()).setString(_prefsKey, id);
          _subscribe(id);
          status.value = BleScaleStatus.connected;
        case DeviceConnectionState.disconnected:
          _notifySub?.cancel();
          _notifySub = null;
          if (u.failure != null) lastError = u.failure!.message;
          _scheduleReconnect();
        case DeviceConnectionState.connecting:
        case DeviceConnectionState.disconnecting:
          break;
      }
    }, onError: (Object e) {
      _fail('Connection failed: $e');
    });
  }

  void _subscribe(String id) {
    _notifySub?.cancel();
    _notifySub = _ble
        .subscribeToCharacteristic(QualifiedCharacteristic(
            serviceId: serviceUuid,
            characteristicId: notifyUuid,
            deviceId: id))
        .listen((bytes) {
      final r = ScaleReading.decode(bytes);
      if (r == null) return;
      lastPacketAt = DateTime.now();
      reading.value = r;
    }, onError: (Object e) {
      lastError = 'Lost the weight feed: $e';
    });
  }

  Future<void> _send(int command) async {
    final id = _deviceId;
    if (id == null || !isConnected) return;
    final c = QualifiedCharacteristic(
        serviceId: serviceUuid, characteristicId: writeUuid, deviceId: id);
    try {
      await _ble.writeCharacteristicWithResponse(c, value: [command]);
    } catch (_) {
      // Some firmwares expose 0xFFE2 as write-without-response only.
      try {
        await _ble.writeCharacteristicWithoutResponse(c, value: [command]);
      } catch (e) {
        lastError = 'Command failed: $e';
      }
    }
  }

  void _fail(String message) {
    lastError = message;
    status.value = BleScaleStatus.error;
    _scheduleReconnect();
  }

  /// The protocol requires automatic reconnection after a disconnect:
  /// retry with back-off (2, 4, 8 … 30 s) while the user still wants it.
  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (!_wanted) return;
    if (status.value != BleScaleStatus.notFound &&
        status.value != BleScaleStatus.error) {
      status.value = BleScaleStatus.reconnecting;
    }
    final secs = (2 << _reconnectAttempt.clamp(0, 4)).clamp(2, 30);
    _reconnectAttempt++;
    _reconnectTimer = Timer(Duration(seconds: secs), () async {
      await _teardown();
      if (_wanted) _scan();
    });
  }

  Future<void> _teardown() async {
    _scanTimeout?.cancel();
    await _scanSub?.cancel();
    await _notifySub?.cancel();
    await _connSub?.cancel(); // cancelling the connect stream disconnects
    _scanSub = null;
    _notifySub = null;
    _connSub = null;
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'scale_reading.dart';
import 'ble_scan_pacer.dart';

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

  /// Weight is arriving (broadcast received, or GATT link up).
  connected,

  /// The scale went quiet / the link dropped; waiting for it to return.
  reconnecting,
  error,
}

/// How the scale delivers its weight.
enum BleScaleMode {
  /// Advertisement only (the "IF_B7" scale): never connected, the weight is
  /// read from every broadcast packet. No zero/hold commands possible.
  broadcast,

  /// Connected GATT link, service 0xFFE0 (protocol document).
  gatt,
}

/// The phone's link to the WeiHeng BLE scale.
///
/// Bluetooth Low Energy: the app scans by itself; nothing is paired in
/// Android settings and the scale never shows as "connected" there.
class BleScaleService {
  BleScaleService._();
  static final BleScaleService instance = BleScaleService._();

  static final Uuid serviceUuid = Uuid.parse('ffe0');
  static final Uuid notifyUuid = Uuid.parse('ffe1');
  static final Uuid writeUuid = Uuid.parse('ffe2');

  /// Advertised name of the broadcast scale (from the vendor app's filter).
  static const String broadcastName = 'IF_B7';

  /// Name hint of GATT models (protocol document).
  static const String gattNameHint = 'weiheng';
  static const _prefsKey = 'ble_scale_device_id';

  final FlutterReactiveBle _ble = FlutterReactiveBle();

  final ValueNotifier<BleScaleStatus> status =
      ValueNotifier(BleScaleStatus.idle);
  final ValueNotifier<ScaleReading?> reading = ValueNotifier(null);
  final ValueNotifier<String?> deviceName = ValueNotifier(null);
  BleScaleMode? mode;

  DateTime? lastPacketAt;
  String? lastError;

  String? _deviceId;
  StreamSubscription<DiscoveredDevice>? _scanSub;
  StreamSubscription<ConnectionStateUpdate>? _connSub;
  StreamSubscription<List<int>>? _notifySub;
  Timer? _scanTimeout;
  Timer? _reconnectTimer;
  Timer? _watchdog;
  Timer? _idleStopTimer;
  static const idleStopDelay = Duration(minutes: 5);
  int _reconnectAttempt = 0;
  bool _wanted = false;
  final BleScanPacer _scanPacer = BleScanPacer();
  bool _scanStarting = false;
  bool _scanThrottled = false;

  bool get scanThrottled => _scanThrottled;

  /// Devices seen in the current scan (diagnostics).
  final Map<String, String> _seen = {};

  /// Broadcast stability window: (time, kg) of recent packets.
  final List<(DateTime, double)> _recent = [];

  bool get isConnected => status.value == BleScaleStatus.connected;

  /// Zero / hold need a GATT link; broadcast scales are read-only.
  bool get canCommand => isConnected && mode == BleScaleMode.gatt;

  bool get isFresh =>
      lastPacketAt != null &&
      DateTime.now().difference(lastPacketAt!) < const Duration(seconds: 3);

  /// Start (or keep) reading the scale.
  Future<void> start() async {
    // Opening another collection sheet reuses the existing broadcast scan or
    // GATT link. The idle timer is only for time between sheets.
    _idleStopTimer?.cancel();
    _idleStopTimer = null;
    _wanted = true;
    if (status.value == BleScaleStatus.connected ||
        status.value == BleScaleStatus.connecting ||
        status.value == BleScaleStatus.scanning ||
        status.value == BleScaleStatus.reconnecting) {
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
          ? 'Turn on Location (this phone needs it to scan for Bluetooth).'
          : 'Turn on Bluetooth.';
      return;
    }
    if (ble == BleStatus.unauthorized) {
      status.value = BleScaleStatus.noPermission;
      return;
    }
    _deviceId ??= (await SharedPreferences.getInstance()).getString(_prefsKey);
    await _scan();
  }

  /// Called when a collection sheet closes. A broadcast scale transmits its
  /// weight through advertisements, so keeping it ready means keeping its
  /// scan alive. Reuse that scan across nearby stops, then stop after a quiet
  /// interval to avoid scanning for the rest of the shift. GATT stays linked.
  Future<void> release() async {
    if (mode == BleScaleMode.gatt && isConnected) return;
    _idleStopTimer?.cancel();
    _idleStopTimer = Timer(idleStopDelay, () {
      _idleStopTimer = null;
      unawaited(stop());
    });
  }

  Future<void> stop() async {
    _idleStopTimer?.cancel();
    _idleStopTimer = null;
    _wanted = false;
    _reconnectTimer?.cancel();
    _watchdog?.cancel();
    await _teardown();
    _recent.clear();
    status.value = BleScaleStatus.idle;
  }

  /// Forget the remembered scale so the next [start] takes any scale nearby.
  Future<void> forgetDevice() async {
    _deviceId = null;
    deviceName.value = null;
    (await SharedPreferences.getInstance()).remove(_prefsKey);
  }

  Future<void> tare() => _send(ScaleCommand.tare);
  Future<void> toggleLock() => _send(ScaleCommand.toggleLock);

  /// A stable weight to save. GATT: ask the scale to lock. Broadcast: wait
  /// until consecutive packets agree. Null if none settles in [wait].
  Future<ScaleReading?> lockedReading(
      {Duration wait = const Duration(seconds: 4)}) async {
    final now = reading.value;
    if (now == null) return null;
    if (now.locked) return now;
    if (mode == BleScaleMode.gatt) await _send(ScaleCommand.toggleLock);
    final done = Completer<ScaleReading?>();
    void listener() {
      final r = reading.value;
      if (r != null && r.locked && !done.isCompleted) done.complete(r);
    }

    reading.addListener(listener);
    final timer = Timer(wait, () {
      if (!done.isCompleted) done.complete(null);
    });
    final result = await done.future;
    timer.cancel();
    reading.removeListener(listener);
    return result;
  }

  // ── Scanning ──────────────────────────────────────────────────────────

  Future<bool> _ensurePermissions() async {
    if (!Platform.isAndroid) return true; // iOS asks on first use.
    final scan = await Permission.bluetoothScan.request();
    final connect = await Permission.bluetoothConnect.request();
    // Android 11 and older scan only with location; on 12+ the manifest
    // marks BLUETOOTH_SCAN "neverForLocation", so this may be declined.
    await Permission.locationWhenInUse.request();
    return scan.isGranted && connect.isGranted;
  }

  bool _isGattCandidate(DiscoveredDevice d) =>
      d.name.toLowerCase().contains(gattNameHint) ||
      d.serviceUuids.contains(serviceUuid);

  Future<void> _scan() async {
    if (!_wanted || _scanStarting) return;
    _scanStarting = true;
    try {
      final oldScan = _scanSub;
      _scanSub = null;
      await oldScan?.cancel();
      if (!_wanted) return;
      final wait = _scanPacer.delayUntilNext(DateTime.now());
      if (wait > Duration.zero) {
        _scanThrottled = true;
        lastError =
            'Android is pausing Bluetooth searches after frequent retries. '
            'Keep the scale on and wait about ${wait.inSeconds + 1} seconds; search will resume automatically.';
        status.value = BleScaleStatus.reconnecting;
        _reconnectTimer?.cancel();
        _reconnectTimer = Timer(wait, () {
          if (_wanted) unawaited(_scan());
        });
        return;
      }
      _scanThrottled = false;
      lastError = null;
      status.value = BleScaleStatus.scanning;
      _seen.clear();
      debugPrint('[scale] scan start');
      _scanPacer.recordStart(DateTime.now());
      _scanTimeout?.cancel();

      // No scan filter: the broadcast scale is matched by its manufacturer
      // data (and name), GATT models by name / service.
      _scanSub = _ble.scanForDevices(
          withServices: const [],
          scanMode: ScanMode.lowLatency,
          requireLocationServicesEnabled:
              false).listen(_onDiscovered, onError: (Object e) {
        debugPrint('[scale] scan error: $e');
        if (!_wanted) return;
        final message = e.toString();
        if (message.contains('Undocumented scan throttle') ||
            message.contains('SCANNING_TOO_FREQUENTLY')) {
          _scanPacer.recordThrottle(DateTime.now());
          _scanThrottled = true;
          _scheduleReconnect();
        } else {
          _fail('Scan failed: $e');
        }
      });
    } finally {
      _scanStarting = false;
    }

    _scanTimeout = Timer(const Duration(seconds: 15), () {
      if (status.value != BleScaleStatus.scanning) return;
      _scanSub?.cancel();
      _scanSub = null;
      final ifb7 = _seen.entries
          .where((e) => e.value.startsWith('$broadcastName '))
          .map((e) => e.value)
          .toList();
      debugPrint('[scale] not found; saw ${_seen.length} devices: $_seen');
      lastError = _seen.isEmpty
          ? 'The phone reported no Bluetooth devices at all. Turn Bluetooth '
              'off and on, then try again.'
          : ifb7.isNotEmpty
              ? 'Saw the scale but could not read it: ${ifb7.first}'
              : 'No scale found (saw ${_seen.length} other devices). Switch '
                  'the scale on and keep it within 2 m.';
      status.value = BleScaleStatus.notFound;
    });
  }

  void _onDiscovered(DiscoveredDevice d) {
    if (!_seen.containsKey(d.id)) {
      final hex = d.manufacturerData
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      _seen[d.id] = '${d.name} mfg=$hex';
      debugPrint('[scale] seen ${d.id} "${d.name}" rssi=${d.rssi} mfg=$hex');
    }
    final broadcast = ScaleReading.fromBroadcast(d.manufacturerData);
    if (broadcast != null) {
      // Several scales nearby: stay on the one we already use.
      if (mode == BleScaleMode.broadcast &&
          _deviceId != null &&
          d.id != _deviceId) {
        return;
      }
      _onBroadcast(d, broadcast);
      return;
    }
    if (mode == null &&
        _isGattCandidate(d) &&
        d.name != broadcastName &&
        status.value == BleScaleStatus.scanning) {
      _scanTimeout?.cancel();
      _scanSub?.cancel();
      _scanSub = null;
      _connect(d.id, d.name);
    }
  }

  void _onBroadcast(DiscoveredDevice d, ScaleReading r) {
    _scanTimeout?.cancel();
    final now = DateTime.now();
    if (mode != BleScaleMode.broadcast || _deviceId != d.id) {
      mode = BleScaleMode.broadcast;
      _deviceId = d.id;
      deviceName.value = d.name.trim().isEmpty ? broadcastName : d.name.trim();
      SharedPreferences.getInstance().then((p) => p.setString(_prefsKey, d.id));
    }
    lastPacketAt = now;
    reading.value = r.withLocked(_settled(now, r));
    if (status.value != BleScaleStatus.connected) {
      status.value = BleScaleStatus.connected;
    }
    _armWatchdog();
  }

  /// "Stable" for broadcast scales: at least 1 s of packets within 20 g.
  bool _settled(DateTime now, ScaleReading r) {
    final kg = r.kg ?? r.value;
    _recent.add((now, kg));
    _recent.removeWhere(
        (e) => now.difference(e.$1) > const Duration(milliseconds: 1500));
    if (_recent.length < 3) return false;
    if (now.difference(_recent.first.$1) < const Duration(seconds: 1)) {
      return false;
    }
    var lo = kg, hi = kg;
    for (final (_, v) in _recent) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    return hi - lo <= 0.02;
  }

  /// A broadcast scale that goes quiet (switched off, out of range) shows
  /// as "reconnecting"; the still-running scan picks it up again.
  void _armWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 5), () {
      if (mode == BleScaleMode.broadcast && _wanted) {
        _recent.clear();
        status.value = BleScaleStatus.reconnecting;
      }
    });
  }

  // ── GATT (protocol document models) ───────────────────────────────────

  void _connect(String id, String name) {
    mode = BleScaleMode.gatt;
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
            serviceId: serviceUuid, characteristicId: notifyUuid, deviceId: id))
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
    if (id == null || !canCommand) return;
    final c = QualifiedCharacteristic(
        serviceId: serviceUuid, characteristicId: writeUuid, deviceId: id);
    try {
      await _ble.writeCharacteristicWithResponse(c, value: [command]);
    } catch (_) {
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

  /// GATT: reconnect after a drop with back-off (2, 4, 8 … 30 s).
  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (!_wanted) return;
    if (status.value != BleScaleStatus.error) {
      status.value = BleScaleStatus.reconnecting;
    }
    final secs = (2 << _reconnectAttempt.clamp(0, 4)).clamp(2, 30);
    _reconnectAttempt++;
    final paced = _scanPacer.delayUntilNext(DateTime.now());
    final delay =
        paced > Duration(seconds: secs) ? paced : Duration(seconds: secs);
    if (_scanThrottled) {
      lastError =
          'Android is pausing Bluetooth searches after frequent retries. '
          'Keep the scale on and wait about ${delay.inSeconds + 1} seconds; search will resume automatically.';
    }
    _reconnectTimer = Timer(delay, () async {
      await _teardown();
      if (_wanted) await _scan();
    });
  }

  Future<void> _teardown() async {
    _scanTimeout?.cancel();
    _watchdog?.cancel();
    await _scanSub?.cancel();
    await _notifySub?.cancel();
    await _connSub?.cancel(); // cancelling the connect stream disconnects
    _scanSub = null;
    _notifySub = null;
    _connSub = null;
    mode = null;
  }
}

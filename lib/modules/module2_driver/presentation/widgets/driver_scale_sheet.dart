import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:iwms_private_app/core/scale/ble_scale_service.dart';
import 'package:iwms_private_app/core/scale/scale_reading.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/theme/captain_theme.dart';

/// Live weight from the WeiHeng BLE scale. Returns the weight in kg the
/// driver chose to use, or null.
///
/// The GATT link stays connected between sheets. Broadcast scales keep their
/// scan ready for five minutes after a sheet closes; "Disconnect" stops it.
class DriverScaleSheet extends StatefulWidget {
  const DriverScaleSheet({super.key});

  static Future<double?> show(BuildContext context) {
    return showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: CaptainTheme.background,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const DriverScaleSheet(),
    );
  }

  @override
  State<DriverScaleSheet> createState() => _DriverScaleSheetState();
}

class _DriverScaleSheetState extends State<DriverScaleSheet> {
  final _scale = BleScaleService.instance;
  Timer? _staleTick;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _scale.start();
    // Re-render once a second so a silent scale shows as "No data".
    _staleTick = Timer.periodic(
        const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _staleTick?.cancel();
    _scale.release();
    super.dispose();
  }

  Future<void> _use() async {
    setState(() => _saving = true);
    final r = await _scale.lockedReading();
    if (!mounted) return;
    setState(() => _saving = false);
    final kg = r?.kg;
    if (r == null || kg == null || r.overload || kg <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('No usable weight yet. Wait for the scale to settle.')));
      return;
    }
    Navigator.of(context).pop(double.parse(kg.toStringAsFixed(2)));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: ValueListenableBuilder<BleScaleStatus>(
        valueListenable: _scale.status,
        builder: (context, status, _) => ValueListenableBuilder<ScaleReading?>(
          valueListenable: _scale.reading,
          builder: (context, reading, _) =>
              _body(context, status, _scale.isFresh ? reading : null),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, BleScaleStatus status, ScaleReading? r) {
    final connected = status == BleScaleStatus.connected;
    final kg = r?.kg;
    final usable = connected &&
        r != null &&
        !r.overload &&
        !r.negative &&
        kg != null &&
        kg > 0 &&
        !_saving;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: CaptainTheme.hairline,
                borderRadius: BorderRadius.circular(2)),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Icon(Icons.monitor_weight_outlined, color: CaptainTheme.accent),
            const SizedBox(width: 10),
            Expanded(
                child: Text('Bluetooth scale', style: CaptainText.heading)),
            if (r?.batteryBars != null) _Battery(bars: r!.batteryBars!),
          ],
        ),
        const SizedBox(height: 4),
        _StatusLine(
            status: status,
            device: _scale.deviceName.value,
            throttled: _scale.scanThrottled),
        const SizedBox(height: 16),
        _WeightPanel(reading: r, connected: connected),
        const SizedBox(height: 16),
        if (connected && _scale.canCommand)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _scale.tare,
                  icon: const Icon(Icons.exposure_zero_rounded),
                  label: const Text('Zero'),
                  style: _outlined(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _scale.toggleLock,
                  icon: Icon(r?.locked == true
                      ? Icons.lock_rounded
                      : Icons.lock_open_rounded),
                  label: Text(r?.locked == true ? 'Unlock' : 'Hold'),
                  style: _outlined(),
                ),
              ),
            ],
          )
        else if (connected)
          _broadcastHint(r)
        else
          _helpFor(status),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: usable ? _use : null,
          icon: _saving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check_rounded),
          label: Text(kg != null && kg > 0
              ? 'Use ${kg.toStringAsFixed(2)} kg'
              : 'Use weight'),
          style: FilledButton.styleFrom(
            backgroundColor: CaptainTheme.accent,
            minimumSize: const Size.fromHeight(CaptainTheme.minTap + 4),
            shape: const RoundedRectangleBorder(
                borderRadius: CaptainTheme.controlRadius),
          ),
        ),
        if (connected && _scale.mode == BleScaleMode.gatt)
          TextButton(
            onPressed: () async {
              await _scale.stop();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text('Disconnect scale',
                style: TextStyle(color: CaptainTheme.mutedText)),
          ),
      ],
    );
  }

  /// Broadcast scales take no commands: guide the driver with the scale's
  /// own buttons instead.
  Widget _broadcastHint(ScaleReading? r) {
    final settled = r?.locked == true;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CaptainTheme.surfaceMuted,
        borderRadius: CaptainTheme.controlRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            settled
                ? 'Weight is steady. Tap "Use" to fill it in.'
                : 'Hold the load still until the weight is steady. '
                    'To zero, use the button on the scale.',
            style: CaptainText.caption,
          ),
          if (r != null) ...[
            const SizedBox(height: 6),
            // Raw advert, for checking the decoder against the display.
            Text(
              r.raw
                  .map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0'))
                  .join(' ')
                  .toUpperCase(),
              style: CaptainText.caption
                  .copyWith(fontFamily: 'monospace', fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }

  ButtonStyle _outlined() => OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(CaptainTheme.minTap),
        foregroundColor: CaptainTheme.strongText,
        side: BorderSide(color: CaptainTheme.hairline),
        shape: const RoundedRectangleBorder(
            borderRadius: CaptainTheme.controlRadius),
      );

  Widget _helpFor(BleScaleStatus status) {
    final (String text, String? action, VoidCallback? onAction) =
        switch (status) {
      BleScaleStatus.noPermission => (
          'Allow "Nearby devices" so the app can find the scale.',
          'Open settings',
          () => openAppSettings(),
        ),
      BleScaleStatus.bluetoothOff => (
          _scale.lastError ?? 'Turn on Bluetooth.',
          'Try again',
          () => _scale.start(),
        ),
      BleScaleStatus.reconnecting when _scale.scanThrottled => (
          _scale.lastError ??
              'Android paused Bluetooth search. It will retry shortly.',
          null,
          null,
        ),
      BleScaleStatus.notFound || BleScaleStatus.error => (
          _scale.lastError ??
              'Switch the scale on, keep it close, and close the scale\'s own app.',
          'Search again',
          () async {
            await _scale.stop();
            await _scale.start();
          },
        ),
      _ => (
          'Switch the scale on and keep it near the phone. '
              'No pairing in phone settings is needed.',
          null,
          null,
        ),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CaptainTheme.surfaceMuted,
        borderRadius: CaptainTheme.controlRadius,
      ),
      child: Row(
        children: [
          Expanded(child: Text(text, style: CaptainText.caption)),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine(
      {required this.status, this.device, this.throttled = false});
  final BleScaleStatus status;
  final String? device;
  final bool throttled;

  @override
  Widget build(BuildContext context) {
    final (String text, Color color) = switch (status) {
      BleScaleStatus.connected => (
          'Connected${device == null ? '' : ' · $device'}',
          CaptainTheme.success
        ),
      BleScaleStatus.scanning => (
          'Searching for the scale…',
          CaptainTheme.info
        ),
      BleScaleStatus.connecting => (
          'Connecting${device == null ? '' : ' to $device'}…',
          CaptainTheme.info
        ),
      BleScaleStatus.reconnecting => (
          throttled
              ? 'Scale search paused · waiting to retry'
              : 'Connection lost · reconnecting…',
          CaptainTheme.warning
        ),
      BleScaleStatus.notFound => ('Scale not found', CaptainTheme.danger),
      BleScaleStatus.bluetoothOff => ('Bluetooth is off', CaptainTheme.danger),
      BleScaleStatus.noPermission => ('Permission needed', CaptainTheme.danger),
      BleScaleStatus.error => ('Could not connect', CaptainTheme.danger),
      BleScaleStatus.idle => ('Not connected', CaptainTheme.mutedText),
    };
    final busy = status == BleScaleStatus.scanning ||
        status == BleScaleStatus.connecting ||
        status == BleScaleStatus.reconnecting;
    return Row(
      children: [
        if (busy)
          SizedBox.square(
              dimension: 12,
              child: CircularProgressIndicator(strokeWidth: 2, color: color))
        else
          Icon(Icons.circle, size: 10, color: color),
        const SizedBox(width: 8),
        Flexible(
            child: Text(text,
                style: CaptainText.caption
                    .copyWith(color: color, fontWeight: FontWeight.w600))),
      ],
    );
  }
}

class _WeightPanel extends StatelessWidget {
  const _WeightPanel({required this.reading, required this.connected});
  final ScaleReading? reading;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final r = reading;
    final chips = <Widget>[
      if (r != null && r.locked)
        _Chip('Steady', Icons.check_circle_rounded, CaptainTheme.success),
      if (r != null && !r.locked)
        _Chip('Settling', Icons.waves_rounded, CaptainTheme.warning),
      if (r != null && r.overload)
        _Chip('Overload', Icons.warning_rounded, CaptainTheme.danger),
      if (r != null && r.negative)
        _Chip('Below zero · press Zero', Icons.remove_circle_outline,
            CaptainTheme.danger),
      if (r != null && r.kg == null)
        _Chip('Set the scale to kg', Icons.straighten_rounded,
            CaptainTheme.danger),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: CaptainTheme.surface,
        borderRadius: CaptainTheme.cardRadius,
        border: Border.all(
            color: r?.locked == true
                ? CaptainTheme.success
                : CaptainTheme.hairline,
            width: r?.locked == true ? 2 : 1),
      ),
      child: Column(
        children: [
          FittedBox(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  r == null ? (connected ? 'No data' : '—') : r.display,
                  style: TextStyle(
                    fontSize: r == null ? 28 : 56,
                    fontWeight: FontWeight.w800,
                    color: r?.overload == true
                        ? CaptainTheme.danger
                        : CaptainTheme.strongText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (r != null) ...[
                  const SizedBox(width: 8),
                  Text(r.unit.label,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: CaptainTheme.mutedText)),
                ],
              ],
            ),
          ),
          if (r != null && r.unit != ScaleUnit.kg && r.kg != null) ...[
            const SizedBox(height: 4),
            Text('= ${r.kg!.toStringAsFixed(2)} kg',
                style: CaptainText.caption),
          ],
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: chips),
          ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}

class _Battery extends StatelessWidget {
  const _Battery({required this.bars});
  final int bars;

  @override
  Widget build(BuildContext context) {
    final icon = switch (bars) {
      0 => Icons.battery_alert_rounded,
      1 => Icons.battery_2_bar_rounded,
      2 => Icons.battery_4_bar_rounded,
      3 => Icons.battery_5_bar_rounded,
      _ => Icons.battery_full_rounded,
    };
    return Tooltip(
      message: bars == 0 ? 'Scale battery low' : 'Scale battery',
      child: Icon(icon,
          color: bars == 0 ? CaptainTheme.danger : CaptainTheme.mutedText),
    );
  }
}

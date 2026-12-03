import 'package:flutter/material.dart';

import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/repositories/trip_retrip_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_breakdowns_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_delay_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_requests_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_change_vehicle_sheet.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_photo_viewer.dart';

/// Every alert on one trip, grouped: "Needs your action" rows carry their own
/// button; "For your info" rows (customers waiting collapse into one
/// expandable list) follow.
class SupervisorTripAlertsSheet extends StatelessWidget {
  const SupervisorTripAlertsSheet._({
    required this.title,
    required this.subtitle,
    required this.alerts,
    this.assignmentId,
    this.vehicleNo,
    this.onOpenTrip,
    this.onTripActions,
    this.onChanged,
  });

  final String title;
  final String subtitle;
  final List<SupervisorTripAlert> alerts;

  /// The trip, so "Decide" can open that trip's own Re-trip request.
  final String? assignmentId;

  /// Current vehicle, shown in the Change vehicle sheet.
  final String? vehicleNo;
  final VoidCallback? onOpenTrip;
  final VoidCallback? onTripActions;

  /// Called after a review screen opened from here returns, so the card can
  /// refresh (a resolved delay or reviewed breakdown drops off the list).
  final VoidCallback? onChanged;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<SupervisorTripAlert> alerts,
    String? assignmentId,
    String? vehicleNo,
    VoidCallback? onOpenTrip,
    VoidCallback? onTripActions,
    VoidCallback? onChanged,
  }) {
    return SSheet.show<void>(
      context,
      builder: (_) => SupervisorTripAlertsSheet._(
        title: title,
        subtitle: subtitle,
        alerts: alerts,
        assignmentId: assignmentId,
        vehicleNo: vehicleNo,
        onOpenTrip: onOpenTrip,
        onTripActions: onTripActions,
        onChanged: onChanged,
      ),
    );
  }

  static const _fg = SupervisorTheme.strongText;
  static const _muted = SupervisorTheme.mutedText;
  static const _line = SupervisorTheme.hairline;
  static const _chip = SupervisorTheme.surfaceMuted;

  static SupervisorTone _tone(TripAlertSeverity s) => switch (s) {
        TripAlertSeverity.critical => SupervisorTone.problem,
        TripAlertSeverity.warning => SupervisorTone.waiting,
        TripAlertSeverity.info => SupervisorTone.neutral,
      };

  static IconData _icon(SupervisorTripAlert a) => switch (a.kind) {
        TripAlertKind.breakdown => Icons.car_crash_outlined,
        TripAlertKind.vehicleBlocked => Icons.no_crash_outlined,
        TripAlertKind.retrip => Icons.replay_rounded,
        TripAlertKind.rejected => Icons.block_rounded,
        TripAlertKind.noDriver => Icons.person_off_outlined,
        TripAlertKind.noVehicle => Icons.local_shipping_outlined,
        TripAlertKind.startOverdue => Icons.alarm_rounded,
        TripAlertKind.delay => Icons.schedule_rounded,
        TripAlertKind.customersWaiting => Icons.groups_rounded,
        TripAlertKind.awaitingClosure => Icons.pending_actions_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final action =
        alerts.where((a) => a.severity != TripAlertSeverity.info).toList();
    final info =
        alerts.where((a) => a.severity == TripAlertSeverity.info).toList();
    final infoCount = info.fold<int>(0, (n, a) => n + a.count);
    final total = alerts.fold<int>(0, (n, a) => n + a.count);
    return SSheet(
      title: '$title · $total ${total == 1 ? 'alert' : 'alerts'}',
      subtitle: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (action.isNotEmpty) ...[
            SSectionHeader(title: 'Needs your action', count: action.length),
            for (final a in action) _actionRow(context, a),
          ],
          if (info.isNotEmpty) ...[
            const SizedBox(height: 8),
            SSectionHeader(title: 'For your info', count: infoCount),
            for (final a in info)
              a.waitingStops.isNotEmpty
                  ? _WaitingCustomers(alert: a)
                  : _infoRow(a),
          ],
        ],
      ),
    );
  }

  ({String label, VoidCallback onPressed})? _action(
      BuildContext context, SupervisorTripAlert alert) {
    final kind = alert.kind;
    void then(VoidCallback? next) {
      Navigator.of(context).pop();
      next?.call();
    }

    final navigator = Navigator.of(context);
    Future<void> open(Widget screen) async {
      await navigator.push(MaterialPageRoute(builder: (_) => screen));
      onChanged?.call();
    }

    /// Opens THIS trip's pending Re-trip request; the full list if it can't
    /// be matched.
    Future<void> decideRetrip() async {
      final id = assignmentId;
      if (id != null && id.isNotEmpty) {
        try {
          final pending =
              await TripRetripRepository().fetchRequests(status: 'Pending');
          final match =
              pending.where((r) => r.assignmentUniqueId == id).firstOrNull;
          final hostContext = navigator.context;
          if (match != null && hostContext.mounted) {
            final decided =
                await SupervisorRetripReviewScreen.push(hostContext, match);
            if (decided == true) onChanged?.call();
            return;
          }
        } catch (e) {
          final hostContext = navigator.context;
          if (hostContext.mounted) {
            AppFlash.error(hostContext,
                friendlyError(e, fallback: 'Could not open the request.'));
          }
        }
      }
      await open(const SupervisorRetripRequestsScreen());
    }

    switch (kind) {
      case TripAlertKind.breakdown:
        return (
          label: 'Review',
          onPressed: () => then(
              () => open(SupervisorBreakdownsScreen(breakdownId: alert.refId))),
        );
      case TripAlertKind.vehicleBlocked:
        final id = alert.refId;
        if (id == null || id.isEmpty) return null;
        return (
          label: 'Change vehicle',
          onPressed: () => then(() async {
            final changed = await SupervisorChangeVehicleSheet.show(
              navigator.context,
              assignmentId: id,
              tripDate: alert.date,
              currentVehicleNo: vehicleNo ?? '',
            );
            if (changed == true) onChanged?.call();
          }),
        );
      case TripAlertKind.retrip:
        return (label: 'Decide', onPressed: () => then(decideRetrip));
      case TripAlertKind.rejected:
      case TripAlertKind.noDriver:
      case TripAlertKind.noVehicle:
        if (onTripActions == null) return null;
        return (
          label: kind == TripAlertKind.rejected ? 'Resolve' : 'Assign',
          onPressed: () => then(onTripActions),
        );
      case TripAlertKind.delay:
        final id = alert.refId;
        if (id != null && id.isNotEmpty) {
          return (
            label: 'Review',
            onPressed: () =>
                then(() => open(SupervisorDelayReviewScreen(reportId: id))),
          );
        }
        if (onOpenTrip == null) return null;
        return (label: 'View', onPressed: () => then(onOpenTrip));
      case TripAlertKind.startOverdue:
        if (onOpenTrip == null) return null;
        return (label: 'View', onPressed: () => then(onOpenTrip));
      case TripAlertKind.customersWaiting:
      case TripAlertKind.awaitingClosure:
        return null;
    }
  }

  Widget _actionRow(BuildContext context, SupervisorTripAlert a) {
    final tone = _tone(a.severity);
    final action = _action(context, a);
    final tag = [
      a.severity == TripAlertSeverity.critical ? 'Critical' : 'Warning',
      if (a.time != null) a.time!,
    ].join(' · ');
    return _Row(
      icon: _icon(a),
      tone: tone,
      trailing: action == null
          ? null
          : SPrimaryButton(
              label: action.label,
              color: tone.color,
              onPressed: action.onPressed,
            ),
      children: [
        Text(tag,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: tone.color)),
        Text(a.title,
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: _fg)),
        if (a.detail.isNotEmpty)
          Text(a.detail, style: const TextStyle(fontSize: 14, color: _muted)),
        if (a.imageUrls.isNotEmpty) ...[
          const SizedBox(height: 8),
          SupervisorPhotoStrip(urls: a.imageUrls),
        ],
      ],
    );
  }

  Widget _infoRow(SupervisorTripAlert a) => _Row(
        icon: _icon(a),
        tone: SupervisorTone.neutral,
        children: [
          Text(a.title,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w700, color: _fg)),
          if (a.detail.isNotEmpty)
            Text(a.detail, style: const TextStyle(fontSize: 14, color: _muted)),
        ],
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.tone,
    required this.children,
    this.trailing,
  });

  final IconData icon;
  final SupervisorTone tone;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(
            border: Border(
                bottom: BorderSide(color: SupervisorTripAlertsSheet._line))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SIconSquare(icon: icon, color: tone.color, soft: tone.soft),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              Align(alignment: Alignment.center, child: trailing),
            ],
          ],
        ),
      );
}

/// "Customers waiting (47)" row that expands into a scrollable list of
/// names, addresses and how long each has waited, longest first.
class _WaitingCustomers extends StatefulWidget {
  const _WaitingCustomers({required this.alert});

  final SupervisorTripAlert alert;

  @override
  State<_WaitingCustomers> createState() => _WaitingCustomersState();
}

class _WaitingCustomersState extends State<_WaitingCustomers> {
  bool _open = false;

  static const _rowHeight = 50.0;
  static const _visibleRows = 8;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    int waitMinutes(SupervisorStop s) => now
        .difference(s.customerAvailableAt!.toLocal())
        .inMinutes
        .clamp(0, 9999);
    final stops = [...widget.alert.waitingStops]
      ..sort((a, b) => waitMinutes(b).compareTo(waitMinutes(a)));
    final longest = waitMinutes(stops.first);
    return Container(
      decoration: const BoxDecoration(
          border: Border(
              bottom: BorderSide(color: SupervisorTripAlertsSheet._line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(children: [
                const SIconSquare(
                    icon: Icons.groups_rounded,
                    color: SupervisorTheme.neutral,
                    soft: SupervisorTheme.neutralSoft),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Customers waiting (${stops.length})',
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: SupervisorTripAlertsSheet._fg)),
                      Text('Longest wait $longest min · pressed “I’m home now”',
                          style: const TextStyle(
                              fontSize: 14,
                              color: SupervisorTripAlertsSheet._muted)),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: _open ? .5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(Icons.expand_more_rounded,
                      color: SupervisorTripAlertsSheet._muted),
                ),
              ]),
            ),
          ),
          if (_open) ...[
            Container(
              constraints:
                  const BoxConstraints(maxHeight: _rowHeight * _visibleRows),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: SupervisorTheme.background,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: SupervisorTripAlertsSheet._line),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: stops.length,
                separatorBuilder: (_, __) => const Divider(
                    height: 1, color: SupervisorTripAlertsSheet._line),
                itemBuilder: (_, i) =>
                    _customer(stops[i], waitMinutes(stops[i])),
              ),
            ),
            if (stops.length > _visibleRows)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.swipe_vertical_rounded,
                        size: 16, color: SupervisorTripAlertsSheet._muted),
                    const SizedBox(width: 4),
                    Text('Scroll to see all ${stops.length}',
                        style: const TextStyle(
                            fontSize: 13,
                            color: SupervisorTripAlertsSheet._muted)),
                  ],
                ),
              ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _customer(SupervisorStop stop, int minutes) {
    final initials = stop.name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
              color: SupervisorTripAlertsSheet._chip, shape: BoxShape.circle),
          child: Text(initials,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: SupervisorTripAlertsSheet._muted)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(stop.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: SupervisorTripAlertsSheet._fg)),
              if (stop.subtitle != null)
                Text(stop.subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, color: SupervisorTripAlertsSheet._muted)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text('waiting $minutes min',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: minutes >= 20
                    ? SupervisorTheme.warning
                    : SupervisorTheme.mutedText)),
      ]),
    );
  }
}

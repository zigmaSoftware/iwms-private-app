import 'package:flutter/material.dart';

import 'package:iwms_private_app/data/models/staff_notification_models.dart';
import 'package:iwms_private_app/data/repositories/staff_notification_repository.dart';

/// Opens what a notification is about. Each app supplies its own (the
/// supervisor routes to re-trip review, breakdowns, delays…); without one a
/// tap only marks the notification read.
typedef StaffNotificationOpener = Future<void> Function(
    BuildContext context, StaffNotification notification);

/// In-app notification inbox shared by the driver and supervisor apps —
/// vehicle replacement approval/rejection, delays, re-trips, team reassignment,
/// substitution.
/// Same backend feed (`schedule-operations/staff-notifications/`) scoped to
/// whichever staff login is calling.
///
/// Deliberately NOT themed with either module's brand colour — it uses its
/// own neutral slate palette, with state colours for the type icons.
class StaffNotificationsScreen extends StatefulWidget {
  const StaffNotificationsScreen({super.key, this.onOpen});

  final StaffNotificationOpener? onOpen;

  @override
  State<StaffNotificationsScreen> createState() =>
      _StaffNotificationsScreenState();
}

// Neutral palette for this shared screen.
const Color _kInk = Color(0xFF0F172A);
const Color _kMuted = Color(0xFF475569);
const Color _kFaint = Color(0xFF64748B);
const Color _kLine = Color(0xFFE2E8F0);
const Color _kCanvas = Color(0xFFF4F6F9);
const Color _kAccent = Color(0xFF334155);
const Color _kUnread = Color(0xFF2563EB);
const Color _kGreen = Color(0xFF15803D);
const Color _kAmber = Color(0xFFB45309);
const Color _kRed = Color(0xFFC81E1E);
const Color _kBlue = Color(0xFF2563EB);

class _StaffNotificationsScreenState extends State<StaffNotificationsScreen> {
  final StaffNotificationRepository _repo = StaffNotificationRepository();

  bool _loading = true;
  String? _error;
  List<StaffNotification> _notifications = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _notifications.isEmpty;
      _error = null;
    });
    try {
      final notifications = await _repo.fetchAll();
      if (!mounted) return;
      setState(() {
        _notifications = notifications;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load notifications. Check your connection and try again.';
        _loading = false;
      });
    }
  }

  StaffNotification _asRead(StaffNotification n) => StaffNotification(
        uniqueId: n.uniqueId,
        notificationType: n.notificationType,
        title: n.title,
        message: n.message,
        data: n.data,
        isRead: true,
        createdAt: n.createdAt,
      );

  Future<void> _markAllRead() async {
    try {
      await _repo.markAllRead();
      if (!mounted) return;
      setState(() {
        _notifications =
            _notifications.map((n) => n.isRead ? n : _asRead(n)).toList();
      });
    } catch (_) {
      // Non-fatal — the list still reflects server state on next load.
    }
  }

  Future<void> _onTapNotification(StaffNotification n) async {
    if (!n.isRead) {
      // Mark read without waiting: the tap should open the item at once.
      setState(() {
        _notifications = _notifications
            .map((e) => e.uniqueId == n.uniqueId ? _asRead(e) : e)
            .toList();
      });
      _repo.markRead(n.uniqueId).catchError((_) {});
    }
    final open = widget.onOpen;
    if (open != null) await open(context, n);
  }

  (IconData, Color) _visualFor(String type) {
    switch (type) {
      case 'VEHICLE_REPLACEMENT_APPROVED':
        return (Icons.local_shipping_rounded, _kGreen);
      case 'VEHICLE_REPLACEMENT_REJECTED':
        return (Icons.cancel_rounded, _kRed);
      case 'VEHICLE_BREAKDOWN_REPORTED':
        return (Icons.car_crash_rounded, _kRed);
      case 'TRIP_DELAY_REPORTED':
        return (Icons.timer_rounded, _kAmber);
      // A plan got no trip: its vehicle is under breakdown with no usable
      // replacement (helpDoc 11-vehicle-breakdown.md, S6/S8).
      case 'TRIP_NOT_SCHEDULED':
        return (Icons.event_busy_rounded, _kRed);
      case 'RETRIP_REQUESTED':
        return (Icons.route_rounded, _kAmber);
      case 'RETRIP_APPROVED':
        return (Icons.check_circle_rounded, _kGreen);
      case 'RETRIP_REJECTED':
        return (Icons.do_not_disturb_on_rounded, _kRed);
      case 'TICKET_ESCALATED_TO':
      case 'TICKET_ESCALATED':
        return (Icons.report_problem_rounded, _kRed);
      case 'TEAM_CHANGED':
        return (Icons.groups_rounded, _kBlue);
      case 'TEAM_SUBSTITUTED':
        return (Icons.swap_horiz_rounded, _kBlue);
      case 'CUSTOMER_AVAILABLE':
        return (Icons.how_to_reg_rounded, _kGreen);
      case 'TRIP_ASSIGNED':
        return (Icons.assignment_turned_in_rounded, _kBlue);
      case 'EXTRA_COLLECTION_REQUESTED':
        return (Icons.add_location_alt_rounded, _kAmber);
      case 'EXTRA_COLLECTION_ASSIGNED':
        return (Icons.add_road_rounded, _kGreen);
      case 'EXTRA_COLLECTION_NOT_ASSIGNED':
        return (Icons.do_not_disturb_on_rounded, _kRed);
      case 'EXTRA_COLLECTION_EXPIRED':
        return (Icons.timer_off_rounded, _kAmber);
      case 'STOP_REASSIGNED':
        return (Icons.swap_horiz_rounded, _kBlue);
      default:
        return (Icons.notifications_rounded, _kAccent);
    }
  }

  String _relativeTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    if (diff.inDays < 7) return '${diff.inDays} d ago';
    return '${local.day}/${local.month}/${local.year}';
  }

  bool _isToday(DateTime? dt) {
    if (dt == null) return false;
    final l = dt.toLocal();
    final now = DateTime.now();
    return l.year == now.year && l.month == now.month && l.day == now.day;
  }

  @override
  Widget build(BuildContext context) {
    final unread = _notifications.where((n) => !n.isRead).length;
    return Scaffold(
      backgroundColor: _kCanvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _kInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 4,
        shape: const Border(bottom: BorderSide(color: _kLine)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Notifications',
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: _kInk)),
            if (unread > 0)
              Text('$unread unread',
                  style: const TextStyle(fontSize: 13, color: _kMuted)),
          ],
        ),
        actions: [
          if (unread > 0)
            TextButton(
              onPressed: _markAllRead,
              style: TextButton.styleFrom(
                foregroundColor: _kUnread,
                minimumSize: const Size(48, 48),
              ),
              child: const Text('Mark all read',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        color: _kAccent,
        onRefresh: _load,
        child: _buildBody(),
      ),
    );
  }

  Widget _message(IconData icon, String title, String? body,
      {String? actionLabel, VoidCallback? onAction}) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(32, 100, 32, 32),
      children: [
        Icon(icon, size: 48, color: _kFaint),
        const SizedBox(height: 12),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w700, color: _kInk)),
        if (body != null) ...[
          const SizedBox(height: 6),
          Text(body,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: _kMuted)),
        ],
        if (actionLabel != null) ...[
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton(
              onPressed: onAction,
              style: OutlinedButton.styleFrom(
                foregroundColor: _kAccent,
                minimumSize: const Size(120, 48),
                side: const BorderSide(color: _kLine),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(actionLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _kAccent));
    }
    if (_error != null && _notifications.isEmpty) {
      return _message(Icons.cloud_off_rounded, 'Something went wrong', _error,
          actionLabel: 'Try again', onAction: _load);
    }
    if (_notifications.isEmpty) {
      return _message(Icons.notifications_none_rounded, 'No notifications yet',
          'Updates about trips, re-trips, breakdowns and your team appear here.');
    }
    final today = _notifications.where((n) => _isToday(n.createdAt)).toList();
    final earlier =
        _notifications.where((n) => !_isToday(n.createdAt)).toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
          16, 8, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
      children: [
        if (today.isNotEmpty) ..._group('Today', today),
        if (earlier.isNotEmpty) ..._group('Earlier', earlier),
      ],
    );
  }

  List<Widget> _group(String title, List<StaffNotification> items) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
          child: Text(title.toUpperCase(),
              style: const TextStyle(
                  fontSize: 13,
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w700,
                  color: _kFaint)),
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _kLine),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, n) in items.indexed) ...[
                if (i > 0)
                  const Divider(height: 1, indent: 68, color: _kLine),
                _tile(n),
              ],
            ],
          ),
        ),
      ];

  Widget _tile(StaffNotification n) {
    final (icon, color) = _visualFor(n.notificationType);
    return Material(
      color: n.isRead ? Colors.white : const Color(0xFFF5F8FF),
      child: InkWell(
        onTap: () => _onTapNotification(n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            n.title,
                            style: TextStyle(
                              fontSize: 15,
                              color: _kInk,
                              fontWeight:
                                  n.isRead ? FontWeight.w600 : FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(_relativeTime(n.createdAt),
                            style: const TextStyle(
                                fontSize: 13, color: _kFaint)),
                      ],
                    ),
                    if (n.message.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(n.message,
                          style: const TextStyle(
                              fontSize: 14, height: 1.3, color: _kMuted)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: n.isRead
                    ? (widget.onOpen != null
                        ? const Icon(Icons.chevron_right_rounded,
                            size: 20, color: _kFaint)
                        : const SizedBox(width: 10))
                    : Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                            color: _kUnread, shape: BoxShape.circle),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

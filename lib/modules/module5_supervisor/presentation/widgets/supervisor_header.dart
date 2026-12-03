import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_self_store.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Supervisor top bar (Captain 2 · Supervisor).
///
/// Avatar (registered face or staff photo), name, area scope and a REAL duty
/// chip from today's own punch status — "Checked in 07:02" / "Not checked in"
/// / "Day complete" — instead of the old always-on "On Duty" label. On the
/// right: a 48px notifications bell with an unread badge, and a ⋮ menu with
/// "Profile & attendance" and "Log out" (confirmed).
class SupervisorHeader extends StatefulWidget {
  const SupervisorHeader({
    super.key,
    required this.name,
    required this.onLogout,
    this.empId,
    this.designation = 'Supervisor',
    this.zoneLabel = '',
    this.zoneCount = 0,
    this.onNotificationsTap,
    this.unreadNotificationCount = 0,
    this.onOpenMe,
  });

  final String name;

  /// Staff unique id (STC-...) used to load the supervisor's own profile and
  /// punch status. Null → initials and no duty chip.
  final String? empId;
  final String designation;
  final String zoneLabel;
  final int zoneCount;
  final VoidCallback onLogout;

  /// When provided, renders the notifications bell.
  final VoidCallback? onNotificationsTap;
  final int unreadNotificationCount;

  /// Opens the Me tab (profile + own attendance).
  final VoidCallback? onOpenMe;

  @override
  State<SupervisorHeader> createState() => _SupervisorHeaderState();
}

class _SupervisorHeaderState extends State<SupervisorHeader> {
  final _store = SupervisorSelfStore.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SupervisorHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.empId != widget.empId) _load();
  }

  void _load() {
    _store.loadProfile(widget.empId);
    _store.refreshTodayQuietly(widget.empId);
  }

  String get _scopeText {
    final label = widget.zoneLabel.trim();
    if (label.isNotEmpty) return 'Ward $label';
    if (widget.zoneCount > 0) {
      return '${widget.zoneCount} zone${widget.zoneCount == 1 ? '' : 's'} assigned';
    }
    return 'No area assigned';
  }

  Future<void> _confirmLogout() async {
    final ok = await SConfirmDialog.show(
      context,
      title: 'Log out?',
      message: 'You will need to sign in again to see your trips and decisions.',
      confirmLabel: 'Log out',
      destructive: true,
    );
    if (ok && mounted) {
      _store.clear();
      widget.onLogout();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: SupervisorTheme.background,
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      child: Row(
        children: [
          ValueListenableBuilder<SupervisorProfile?>(
            valueListenable: _store.profile,
            builder: (context, profile, _) => Semantics(
              button: widget.onOpenMe != null,
              label: 'Open profile',
              child: GestureDetector(
                onTap: widget.onOpenMe,
                child: SAvatar(
                  name: widget.name,
                  photoUrl: profile?.photoUrl,
                  size: 48,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _titleCase(widget.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.heading
                      .copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    const Icon(Icons.location_on_rounded,
                        size: 15, color: SupervisorTheme.accent),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        _scopeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SupervisorText.caption,
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<SupervisorTodayAttendance?>(
                      valueListenable: _store.today,
                      builder: (context, today, _) => _DutyChip(today: today),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.onNotificationsTap != null)
            SizedBox(
              width: SupervisorTheme.minTap,
              height: SupervisorTheme.minTap,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    tooltip: 'Notifications',
                    onPressed: widget.onNotificationsTap,
                    icon: const Icon(Icons.notifications_none_rounded,
                        size: 26, color: SupervisorTheme.strongText),
                  ),
                  if (widget.unreadNotificationCount > 0)
                    Positioned(
                      top: 4,
                      right: 2,
                      child: IgnorePointer(
                        child: SCountBadge(widget.unreadNotificationCount),
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(
            width: SupervisorTheme.minTap,
            height: SupervisorTheme.minTap,
            child: PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded,
                  size: 26, color: SupervisorTheme.strongText),
              color: SupervisorTheme.surface,
              surfaceTintColor: Colors.transparent,
              shape: const RoundedRectangleBorder(
                borderRadius: SupervisorTheme.controlRadius,
                side: BorderSide(color: SupervisorTheme.hairline),
              ),
              onSelected: (v) {
                if (v == 'me') widget.onOpenMe?.call();
                if (v == 'logout') _confirmLogout();
              },
              itemBuilder: (_) => [
                if (widget.onOpenMe != null)
                  _item('me', Icons.person_outline_rounded,
                      'Profile & attendance', SupervisorTheme.strongText),
                _item('logout', Icons.logout_rounded, 'Log out',
                    SupervisorTheme.danger),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<String> _item(
      String value, IconData icon, String label, Color color) {
    return PopupMenuItem<String>(
      value: value,
      height: SupervisorTheme.minTap,
      child: Row(
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 12),
          Text(label,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  static String _titleCase(String s) => s
      .split(' ')
      .map((w) => w.isEmpty
          ? ''
          : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
      .join(' ');
}

/// "Checked in 07:02" (blue) / "Day complete" (green) / "Not checked in"
/// (amber). Hidden until the first status load.
class _DutyChip extends StatelessWidget {
  const _DutyChip({required this.today});

  final SupervisorTodayAttendance? today;

  @override
  Widget build(BuildContext context) {
    final t = today;
    if (t == null) return const SizedBox.shrink();
    final (label, tone) = t.checkedOut
        ? ('Day complete', SupervisorTone.done)
        : t.checkedIn
            ? (
                t.checkInTime == null
                    ? 'Checked in'
                    : 'In ${t.checkInTime}',
                SupervisorTone.running
              )
            : ('Not checked in', SupervisorTone.waiting);
    return Flexible(
      flex: 0,
      child: SPill(label: label, color: tone.color, soft: tone.soft, dot: true),
    );
  }
}

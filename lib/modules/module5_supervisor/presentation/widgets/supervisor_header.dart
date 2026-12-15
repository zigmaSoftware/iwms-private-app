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
    this.attendanceAllowed = true,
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
  final bool attendanceAllowed;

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
    if (label.isNotEmpty) {
      return label.toLowerCase().startsWith('ward') ? label : 'Ward $label';
    }
    if (widget.zoneCount > 0) {
      return '${widget.zoneCount} zone${widget.zoneCount == 1 ? '' : 's'} assigned';
    }
    return 'No area assigned';
  }

  Future<void> _confirmLogout() async {
    final ok = await SConfirmDialog.show(
      context,
      title: 'Log out?',
      message:
          'You will need to sign in again to see your trips and decisions.',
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
      child: Column(
        children: [
          Row(children: [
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
                      // Checked in / day complete is calm, so it sits inline;
                      // "Not checked in" gets its own tappable row below.
                      if (widget.attendanceAllowed)
                        ValueListenableBuilder<SupervisorTodayAttendance?>(
                          valueListenable: _store.today,
                          builder: (context, t, _) {
                            if (t == null || !(t.checkedIn || t.checkedOut)) {
                              return const SizedBox.shrink();
                            }
                            final text = t.checkedOut
                                ? 'Day complete'
                                : t.checkInTime == null
                                    ? 'Checked in'
                                    : 'In ${t.checkInTime}';
                            return Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                      t.checkedOut
                                          ? Icons.check_circle_outline_rounded
                                          : Icons.circle,
                                      size: t.checkedOut ? 14 : 8,
                                      color: t.checkedOut
                                          ? SupervisorTheme.mutedText
                                          : SupervisorTheme.success),
                                  const SizedBox(width: 4),
                                  Text(text,
                                      style: SupervisorText.caption.copyWith(
                                          color: t.checkedOut
                                              ? SupervisorTheme.mutedText
                                              : SupervisorTheme.success,
                                          fontWeight: FontWeight.w600)),
                                ],
                              ),
                            );
                          },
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
          ]),
          if (widget.attendanceAllowed)
            ValueListenableBuilder<SupervisorTodayAttendance?>(
              valueListenable: _store.today,
              builder: (context, today, _) =>
                  _DutyRow(today: today, onTap: widget.onOpenMe),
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

/// Shown only while the supervisor is NOT checked in: one tap opens the Me
/// tab where the punch button is. Checked-in states sit inline in the
/// header instead.
class _DutyRow extends StatelessWidget {
  const _DutyRow({required this.today, this.onTap});
  final SupervisorTodayAttendance? today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = today;
    if (t == null || t.checkedIn || t.checkedOut) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8, right: 10),
      child: Material(
        color: SupervisorTheme.warningSoft,
        borderRadius: SupervisorTheme.controlRadius,
        child: InkWell(
          onTap: onTap,
          borderRadius: SupervisorTheme.controlRadius,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(minHeight: SupervisorTheme.minTap),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                const Icon(Icons.fingerprint_rounded,
                    size: 20, color: SupervisorTheme.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('You have not checked in',
                      style: SupervisorText.label.copyWith(
                          color: SupervisorTheme.warning,
                          fontWeight: FontWeight.w600)),
                ),
                if (onTap != null) ...[
                  Text('Check in',
                      style: SupervisorText.label.copyWith(
                          color: SupervisorTheme.warning,
                          fontWeight: FontWeight.w800)),
                  const Icon(Icons.chevron_right_rounded,
                      size: 20, color: SupervisorTheme.warning),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

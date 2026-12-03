import 'package:flutter/material.dart';
import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/env.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/theme/captain_theme.dart';
import 'package:iwms_private_app/modules/module3_operator/presentation/screens/attendance/profile.dart';

/// Captain identity and actions shown directly on the page canvas.
///
/// Captain 2 top bar: a tappable avatar (doubles as the face-registration
/// entry point), name + ward, a 48px notifications bell, and a ⋮ menu holding
/// "Report a problem" and "Log out" (with confirmation). The old
/// "Good morning" greeting, designation line and ID badge were dropped to keep
/// it clean and give the screen below more room.
///
/// On the Map tab the header tucks into a razor-thin bar ([collapsed] = true)
/// so the map gets almost the full height; it animates back to full size on
/// every other tab.
class DriverHeader extends StatefulWidget {
  const DriverHeader({
    super.key,
    required this.name,
    required this.empId,
    required this.onLogout,
    this.displayId,
    this.designation,
    this.locationLabel,
    this.onProfileTap,
    this.onDangerTap,
    this.onNotificationsTap,
    this.unreadNotificationCount = 0,
    this.collapsed = false,
  });

  final String name;
  final String empId;
  final String? displayId;
  final String? designation;

  /// Service area for the driver's current trip (panchayat / ward / last
  /// geographic hierarchy level). Shown under the name when available.
  final String? locationLabel;
  final VoidCallback onLogout;
  final VoidCallback? onProfileTap;

  /// When provided, renders a danger/report button (vehicle breakdown, extra
  /// staff, emergency, ...) next to the logout button.
  final VoidCallback? onDangerTap;

  /// When provided, renders a notifications bell (vehicle replacement
  /// approval/rejection, team changes, substitutions) with an unread badge.
  final VoidCallback? onNotificationsTap;
  final int unreadNotificationCount;

  /// When true the header renders as a slim tucked bar (used on the Map tab
  /// to maximise map visibility).
  final bool collapsed;

  @override
  State<DriverHeader> createState() => _DriverHeaderState();
}

class _DriverHeaderState extends State<DriverHeader> {
  static const String _baseUrl = kOperatorProfileBaseUrl;
  bool hasProfile = false;
  bool imageLoading = true;
  String? imageName;

  @override
  void initState() {
    super.initState();
    _fetchEmployeeImage();
  }

  Future<void> _fetchEmployeeImage() async {
    if (widget.empId.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        hasProfile = false;
        imageLoading = false;
      });
      return;
    }
    try {
      final dio = await authorizedDio();
      final response = await dio.get(
        '${ApiConfig.attendanceBase}staff-profile/',
        queryParameters: {'staff_id_id': widget.empId},
      );
      final json = response.data;
      if (json is Map && json['status'] == 'success') {
        if (!mounted) return;
        final data = json['data'];
        // Prefer the face registered for attendance; fall back to an
        // admin-uploaded staff photo when no face has been registered.
        final registered = data?['attendance_reg_image']?.toString() ?? '';
        final staffPhoto = data?['photo']?.toString() ?? '';
        setState(() {
          imageName = registered.isNotEmpty ? registered : staffPhoto;
          hasProfile = imageName != null && imageName!.isNotEmpty;
          imageLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          hasProfile = false;
          imageLoading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        hasProfile = false;
        imageLoading = false;
      });
    }
  }

  String _convertToUrl(String path) {
    final clean = path.replaceAll('\\', '/');
    // Already an absolute URL → use as-is.
    if (clean.startsWith('http')) return clean;
    // The API serializes ImageFields to their `.url` (e.g. "/media/..."), so it
    // already carries the /media/ prefix — just join to the origin. Only a bare
    // relative path (no leading slash) needs /media/ added.
    if (clean.startsWith('/')) return '$_baseUrl$clean';
    return '$_baseUrl/media/$clean';
  }

  String _toTitleCase(String s) {
    return s
        .split(' ')
        .map((w) => w.isEmpty
            ? ''
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.collapsed;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOutCubic,
      padding: compact
          ? const EdgeInsets.fromLTRB(14, 4, 6, 4)
          : const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          _buildAvatarButton(compact: compact),
          const SizedBox(width: 12),
          Expanded(child: _buildIdentity(compact: compact)),
          if (widget.onNotificationsTap != null)
            _notificationsButton(compact: compact),
          _overflowMenu(compact: compact),
        ],
      ),
    );
  }

  Widget _buildIdentity({required bool compact}) {
    final location = widget.locationLabel?.trim();
    final hasLocation =
        location != null && location.isNotEmpty && location != '—';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _toTitleCase(widget.name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 15 : 18,
            color: CaptainTheme.strongText,
            fontWeight: FontWeight.w800,
            height: 1.15,
          ),
        ),
        if (hasLocation && !compact) ...[
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.location_on_rounded,
                  size: 14, color: CaptainTheme.accent),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  'Ward $location',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: CaptainTheme.mutedText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _notificationsButton({required bool compact}) {
    final double d = compact ? 40 : CaptainTheme.minTap;
    final count = widget.unreadNotificationCount;
    return SizedBox(
      width: d,
      height: d,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          IconButton(
            padding: EdgeInsets.zero,
            icon: Icon(Icons.notifications_none_rounded,
                color: CaptainTheme.strongText, size: compact ? 22 : 24),
            onPressed: widget.onNotificationsTap,
            tooltip: 'Notifications',
          ),
          if (count > 0)
            Positioned(
              top: compact ? 4 : 6,
              right: compact ? 4 : 6,
              child: IgnorePointer(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  constraints:
                      const BoxConstraints(minWidth: 18, minHeight: 18),
                  decoration: BoxDecoration(
                    color: CaptainTheme.danger,
                    borderRadius: BorderRadius.circular(9),
                    border:
                        Border.all(color: CaptainTheme.background, width: 1.5),
                  ),
                  child: Text(
                    count > 9 ? '9+' : '$count',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// ⋮ menu: the rare actions (report a problem, log out) live here so the
  /// bar keeps one clear action — notifications.
  Widget _overflowMenu({required bool compact}) {
    final double d = compact ? 40 : CaptainTheme.minTap;
    return SizedBox(
      width: d,
      height: d,
      child: PopupMenuButton<String>(
        tooltip: 'More',
        padding: EdgeInsets.zero,
        icon: Icon(Icons.more_vert_rounded,
            color: CaptainTheme.strongText, size: compact ? 22 : 24),
        color: CaptainTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: CaptainTheme.controlRadius,
          side: BorderSide(color: CaptainTheme.hairline),
        ),
        onSelected: (value) {
          if (value == 'report') widget.onDangerTap?.call();
          if (value == 'logout') _confirmLogout();
        },
        itemBuilder: (_) => [
          if (widget.onDangerTap != null)
            _menuItem('report', Icons.warning_amber_rounded,
                'Report a problem', CaptainTheme.danger),
          _menuItem('logout', Icons.logout_rounded, 'Log out',
              CaptainTheme.strongText),
        ],
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
      String value, IconData icon, String label, Color color) {
    return PopupMenuItem<String>(
      value: value,
      height: CaptainTheme.minTap,
      child: Row(
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: CaptainTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: CaptainTheme.cardRadius,
        ),
        title: Text('Log out?',
            style: TextStyle(
                color: CaptainTheme.strongText, fontWeight: FontWeight.w800)),
        content: Text(
          'You will need to sign in again to see your trips.',
          style: TextStyle(color: CaptainTheme.mutedText, fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style:
                TextButton.styleFrom(foregroundColor: CaptainTheme.mutedText),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: CaptainTheme.danger,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
            ),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) widget.onLogout();
  }

  Widget _buildAvatarButton({required bool compact}) {
    final double outer = compact ? 36 : 48;
    final double radius = compact ? 16 : 22;
    return GestureDetector(
      onTap: () async {
        // Not registered yet: the avatar reads "Register", so open the employee
        // face-registration page — the same ProfilePage the (deprecated)
        // operator module opens from its Register avatar, which shows the
        // "Register Selfie" capture flow. Once a face/profile exists, continue
        // to the driver profile.
        if (!hasProfile && !imageLoading) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProfilePage(empId: widget.empId),
            ),
          );
          await _fetchEmployeeImage();
          if (hasProfile && mounted && widget.onProfileTap != null) {
            widget.onProfileTap!();
          }
          return;
        }

        if (widget.onProfileTap != null) {
          widget.onProfileTap!();
          return;
        }
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProfilePage(empId: widget.empId),
          ),
        );
        _fetchEmployeeImage();
      },
      child: Container(
        width: outer,
        height: outer,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: CaptainTheme.accent,
        ),
        padding: const EdgeInsets.all(2),
        child: CircleAvatar(
          radius: radius,
          backgroundColor: CaptainTheme.accentSoft,
          backgroundImage: (hasProfile && imageName != null)
              ? NetworkImage(_convertToUrl(imageName!))
              : null,
          child: imageLoading
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: CaptainTheme.primary,
                  ),
                )
              : (!hasProfile)
                  ? (compact
                      ? Icon(Icons.person_rounded,
                          size: 16, color: CaptainTheme.primary)
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.person_add_alt_1_rounded,
                                size: 18, color: CaptainTheme.primary),
                            Text(
                              'Register',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w800,
                                color: CaptainTheme.primary,
                              ),
                            ),
                          ],
                        ))
                  : null,
        ),
      ),
    );
  }
}

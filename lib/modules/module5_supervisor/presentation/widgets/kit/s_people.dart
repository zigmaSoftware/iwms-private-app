import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/presentation/theme/supervisor_status.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/theme/supervisor_theme.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/s_actions.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/s_basics.dart';

/// Round avatar: network photo when available, otherwise initials on a soft
/// indigo circle.
class SAvatar extends StatelessWidget {
  const SAvatar({super.key, required this.name, this.photoUrl, this.size = 40});

  final String name;
  final String? photoUrl;
  final double size;

  static String initialsOf(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final initials = Text(
      initialsOf(name),
      style: TextStyle(
        fontSize: size * 0.36,
        fontWeight: FontWeight.w800,
        color: SupervisorTheme.accent,
      ),
    );
    final url = photoUrl?.trim() ?? '';
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: SupervisorTheme.accentSoft,
        shape: BoxShape.circle,
      ),
      child: url.isEmpty
          ? initials
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => initials,
            ),
    );
  }
}

/// 48px round call button. Disabled (hidden) when there is no number.
class SCallButton extends StatelessWidget {
  const SCallButton({super.key, required this.phone, this.tooltip = 'Call'});

  final String? phone;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final has = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '').isNotEmpty;
    if (!has) return const SizedBox.shrink();
    return IconButton(
      tooltip: '$tooltip $phone',
      onPressed: () => callPhone(context, phone),
      style: IconButton.styleFrom(
        backgroundColor: SupervisorTheme.successSoft,
        foregroundColor: SupervisorTheme.success,
        minimumSize: const Size(44, 44),
      ),
      icon: const Icon(Icons.call_rounded, size: 20),
    );
  }
}

/// A person: avatar, name, role / meta line, optional status pill and call
/// button.
class SPersonRow extends StatelessWidget {
  const SPersonRow({
    super.key,
    required this.name,
    this.subtitle,
    this.photoUrl,
    this.phone,
    this.status,
    this.statusLabel,
    this.onTap,
    this.trailing,
    this.dense = false,
  });

  final String name;
  final String? subtitle;
  final String? photoUrl;
  final String? phone;

  /// Raw status (e.g. "Present", "Absent") resolved via [SupervisorStatuses].
  final String? status;
  final String? statusLabel;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final hasStatus = (status ?? '').trim().isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: SupervisorTheme.controlRadius,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: dense ? 52 : 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SAvatar(name: name, photoUrl: photoUrl, size: dense ? 36 : 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.trim().isEmpty ? 'Unassigned' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SupervisorText.label.copyWith(
                        fontSize: 15,
                        color: name.trim().isEmpty
                            ? SupervisorTheme.faintText
                            : SupervisorTheme.strongText,
                      ),
                    ),
                    if (subtitle != null && subtitle!.trim().isNotEmpty)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SupervisorText.caption,
                      ),
                  ],
                ),
              ),
              if (hasStatus) ...[
                const SizedBox(width: 8),
                SStatusPill(status, label: statusLabel),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 4),
                trailing!,
              ],
              if (phone != null) ...[
                const SizedBox(width: 4),
                SCallButton(phone: phone),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Attendance chip for a crew member: Present green, Absent red, anything
/// unknown grey (never red by default).
class SAttendanceChip extends StatelessWidget {
  const SAttendanceChip(this.status, {super.key});

  final String? status;

  @override
  Widget build(BuildContext context) {
    final raw = (status ?? '').trim();
    if (raw.isEmpty) {
      return const SPill(
        label: 'Unknown',
        color: SupervisorTheme.neutral,
        soft: SupervisorTheme.neutralSoft,
      );
    }
    final style = SupervisorStatuses.of(raw);
    return SPill(label: style.label, color: style.color, soft: style.soft);
  }
}

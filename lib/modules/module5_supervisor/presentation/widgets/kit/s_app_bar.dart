import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:iwms_private_app/modules/module5_supervisor/presentation/theme/supervisor_theme.dart';

/// App bar for every pushed supervisor screen: white surface, hairline
/// bottom edge, 18px title with an optional caption line, 48px actions.
class SAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.bottom,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final Widget? leading;

  @override
  Size get preferredSize => Size.fromHeight(
      (subtitle == null ? 56 : 64) + (bottom?.preferredSize.height ?? 1));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: SupervisorTheme.surface,
      foregroundColor: SupervisorTheme.strongText,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      leading: leading,
      toolbarHeight: subtitle == null ? 56 : 64,
      titleSpacing: leading == null && !Navigator.of(context).canPop() ? 16 : 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SupervisorText.heading),
          if (subtitle != null)
            Text(subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SupervisorText.caption),
        ],
      ),
      actions: [...?actions, const SizedBox(width: 4)],
      bottom: bottom ??
          const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: SupervisorTheme.hairline),
          ),
    );
  }
}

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
    this.toolbarHeight,
  });

  /// Measure before Scaffold reads preferredSize, so larger text can wrap.
  factory SAppBar.adaptive(
    BuildContext context, {
    Key? key,
    required String title,
    String? subtitle,
    List<Widget>? actions,
    PreferredSizeWidget? bottom,
    Widget? leading,
  }) {
    final hasLeading = leading != null || Navigator.of(context).canPop();
    final width = (MediaQuery.sizeOf(context).width -
            (hasLeading ? 56 : 16) -
            (actions?.length ?? 0) * 48 -
            20)
        .clamp(48.0, double.infinity);
    double measure(String value, TextStyle style) {
      final painter = TextPainter(
          text: TextSpan(text: value, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context))
        ..layout(maxWidth: width);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final contentHeight = measure(title, SupervisorText.heading) +
        (subtitle == null ? 0 : measure(subtitle, SupervisorText.caption));
    return SAppBar(
        key: key,
        title: title,
        subtitle: subtitle,
        actions: actions,
        bottom: bottom,
        leading: leading,
        toolbarHeight: (contentHeight + 20).clamp(56.0, double.infinity));
  }

  final double? toolbarHeight;
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final Widget? leading;

  @override
  Size get preferredSize =>
      Size.fromHeight((toolbarHeight ?? (subtitle == null ? 56 : 64)) +
          (bottom?.preferredSize.height ?? 1));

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
      toolbarHeight: toolbarHeight ?? (subtitle == null ? 56 : 64),
      titleSpacing: leading == null && !Navigator.of(context).canPop() ? 16 : 0,
      title: DefaultTextStyle(
        style: SupervisorText.heading,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: SupervisorText.heading),
            if (subtitle != null)
              Text(subtitle!, style: SupervisorText.caption),
          ],
        ),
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

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/theme/captain_theme.dart';

/// Captain 2 surfaces.
///
/// Captain 1 drew "liquid glass" here (backdrop blur, edge light, press
/// sheen). In bright sun that washed out and the blur cost frames on low-end
/// phones, so Captain 2 uses flat cards: a solid surface, a 1px border and
/// one soft shadow. The class names and constructor API are unchanged, so
/// existing call sites keep working.

/// A tappable card. [tint] washes it very lightly with a state colour and
/// colours its border, so a card can carry a state without an edge stripe.
class CaptainGlassCard extends StatelessWidget {
  const CaptainGlassCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = CaptainTheme.cardRadius,
    this.tint,
    this.enableSheen = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final Color? tint;

  /// Kept for API compatibility; flat cards have no sheen.
  final bool enableSheen;

  @override
  Widget build(BuildContext context) {
    final tint = this.tint;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: CaptainTheme.softShadow,
      ),
      child: Material(
        color: tint == null
            ? CaptainTheme.surface
            : Color.alphaBlend(tint.withValues(alpha: 0.05), CaptainTheme.surface),
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: tint == null ? CaptainTheme.hairline : tint.withValues(alpha: 0.45),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          splashColor: CaptainTheme.accent.withValues(alpha: 0.08),
          highlightColor: CaptainTheme.accent.withValues(alpha: 0.04),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Compact chip housing an icon, tinted with the icon's own colour.
class CaptainGlassChip extends StatelessWidget {
  const CaptainGlassChip({
    super.key,
    required this.icon,
    required this.color,
    this.size = 20,
    this.padding = const EdgeInsets.all(9),
  });

  final IconData icon;
  final Color color;
  final double size;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: CaptainTheme.chipRadius,
      ),
      child: Icon(icon, color: color, size: size),
    );
  }
}

/// Circular trip-progress ring with a sweep-gradient stroke and centred label.
class CaptainProgressRing extends StatelessWidget {
  const CaptainProgressRing({
    super.key,
    required this.fraction,
    required this.label,
    required this.sublabel,
    this.size = 92,
    this.completed = false,
  });

  final double fraction;
  final String label;
  final String sublabel;
  final double size;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => CustomPaint(
              painter: _ProgressRingPainter(
                fraction: value,
                color: completed ? CaptainTheme.success : CaptainTheme.accent,
                trackColor: CaptainTheme.hairline.withValues(alpha: 0.55),
              ),
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: CaptainTheme.strongText,
                  height: 1,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                sublabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: CaptainTheme.mutedText,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 5;
    const stroke = 8.0;

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = trackColor;
    canvas.drawCircle(center, radius, track);

    if (fraction <= 0) return;

    final sweep = 2 * math.pi * fraction;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: -math.pi / 2 + 2 * math.pi,
        colors: [color.withValues(alpha: 0.55), color],
        stops: const [0.0, 1.0],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) {
    return oldDelegate.fraction != fraction ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor;
  }
}

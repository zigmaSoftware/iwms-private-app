import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/presentation/theme/supervisor_status.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/theme/supervisor_theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Surfaces
// ─────────────────────────────────────────────────────────────────────────────

/// Flat white card: 1px line, soft shadow, 16 radius. Optional [edgeColor]
/// paints a 4px state stripe on the left.
class SCard extends StatelessWidget {
  const SCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.edgeColor,
    this.borderColor,
    this.color,
    this.margin,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color? edgeColor;
  final Color? borderColor;
  final Color? color;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    Widget content = Padding(padding: padding, child: child);
    if (edgeColor != null) {
      content = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: edgeColor),
            Expanded(child: content),
          ],
        ),
      );
    }
    final card = DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: SupervisorTheme.cardRadius,
        boxShadow: SupervisorTheme.softShadow,
      ),
      child: Material(
        color: color ?? SupervisorTheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: SupervisorTheme.cardRadius,
          side: BorderSide(color: borderColor ?? SupervisorTheme.hairline),
        ),
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
    return margin == null ? card : Padding(padding: margin!, child: card);
  }
}

/// Section title with optional count and trailing action.
class SSectionHeader extends StatelessWidget {
  const SSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.trailing,
  });

  final String title;
  final int? count;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: title,
                    children: [
                      if (count != null)
                        TextSpan(
                          text: '  $count',
                          style: SupervisorText.heading.copyWith(
                            color: SupervisorTheme.faintText,
                          ),
                        ),
                    ],
                  ),
                  style: SupervisorText.heading,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: SupervisorText.caption),
                ],
              ],
            ),
          ),
          if (trailing != null) Flexible(child: trailing!),
          if (actionLabel != null && onAction != null)
            Flexible(
                child: STextButton(label: actionLabel!, onPressed: onAction!)),
        ],
      ),
    );
  }
}

/// Indigo text button with a 48px tap target.
class STextButton extends StatelessWidget {
  const STextButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = SupervisorTheme.accent,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
      foregroundColor: color,
      minimumSize: const Size(48, SupervisorTheme.minTap),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      shape: const RoundedRectangleBorder(
          borderRadius: SupervisorTheme.controlRadius),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    );
    if (icon == null) {
      return TextButton(onPressed: onPressed, style: style, child: Text(label));
    }
    return TextButton.icon(
      onPressed: onPressed,
      style: style,
      icon: Icon(icon, size: 20),
      label: Text(label),
    );
  }
}

/// Filled primary button (indigo by default), 48px tall.
class SPrimaryButton extends StatelessWidget {
  const SPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = SupervisorTheme.accent,
    this.busy = false,
    this.expand = false,
    this.height = SupervisorTheme.minTap,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final bool busy;
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
                strokeWidth: 2.4, color: Colors.white),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(label, textAlign: TextAlign.center),
              ),
            ],
          );
    final button = FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        disabledBackgroundColor: color.withValues(alpha: 0.45),
        disabledForegroundColor: Colors.white,
        minimumSize: Size(48, height),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: const RoundedRectangleBorder(
            borderRadius: SupervisorTheme.controlRadius),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      child: child,
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Outlined secondary button, 48px tall.
class SSecondaryButton extends StatelessWidget {
  const SSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = SupervisorTheme.strongText,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      foregroundColor: color,
      minimumSize: const Size(48, SupervisorTheme.minTap),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      side: BorderSide(
        color: color == SupervisorTheme.strongText
            ? SupervisorTheme.inputLine
            : color.withValues(alpha: 0.6),
      ),
      shape: const RoundedRectangleBorder(
          borderRadius: SupervisorTheme.controlRadius),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    );
    final button = icon == null
        ? OutlinedButton(onPressed: onPressed, style: style, child: Text(label))
        : OutlinedButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: 20),
            label: Text(label, textAlign: TextAlign.center),
          );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pills, chips, badges
// ─────────────────────────────────────────────────────────────────────────────

/// Status pill: coloured dot + label on the soft tint. Pass a raw backend
/// status (resolved through [SupervisorStatuses]) or an explicit [style].
class SStatusPill extends StatelessWidget {
  SStatusPill(String? status, {super.key, String? label})
      : style = SupervisorStatuses.of(status, label: label);

  const SStatusPill.style(this.style, {super.key});

  final SupervisorStatusStyle style;

  @override
  Widget build(BuildContext context) => SPill(
      label: style.label, color: style.color, soft: style.soft, dot: true);
}

/// Generic soft pill.
class SPill extends StatelessWidget {
  const SPill({
    super.key,
    required this.label,
    required this.color,
    this.soft,
    this.icon,
    this.dot = false,
  });

  final String label;
  final Color color;
  final Color? soft;
  final IconData? icon;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: soft ?? color.withValues(alpha: 0.12),
        borderRadius: SupervisorTheme.pillRadius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Neutral info chip: icon + text on the muted surface.
class SInfoChip extends StatelessWidget {
  const SInfoChip({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: const BoxDecoration(
        color: SupervisorTheme.surfaceMuted,
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: SupervisorTheme.mutedText),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: SupervisorTheme.strongText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Yellow number plate so a card can be matched to the truck.
class SPlateChip extends StatelessWidget {
  const SPlateChip(this.number, {super.key});

  final String number;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: SupervisorTheme.plate,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: SupervisorTheme.strongText, width: 1.2),
      ),
      child: Text(
        number.toUpperCase(),
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: SupervisorTheme.strongText,
        ),
      ),
    );
  }
}

/// Small count badge (red by default). Shows "99+" above 99.
class SCountBadge extends StatelessWidget {
  const SCountBadge(this.count,
      {super.key, this.color = SupervisorTheme.danger});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: SupervisorTheme.pillRadius,
        border: Border.all(color: SupervisorTheme.surface, width: 1.5),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Tinted square holding an icon (Manage tiles, list leading icons).
class SIconSquare extends StatelessWidget {
  const SIconSquare({
    super.key,
    required this.icon,
    this.color = SupervisorTheme.accent,
    this.soft,
    this.size = 40,
  });

  final IconData icon;
  final Color color;
  final Color? soft;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: soft ?? color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: color, size: size * 0.55),
    );
  }
}

/// 40px circle carrying a stop's route number in its state colour.
class SSeqBadge extends StatelessWidget {
  const SSeqBadge({
    super.key,
    required this.sequence,
    required this.tone,
    this.isNext = false,
  });

  final int sequence;
  final SupervisorTone tone;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = isNext
        ? (SupervisorTheme.info, Colors.white)
        : switch (tone) {
            SupervisorTone.done => (SupervisorTheme.success, Colors.white),
            SupervisorTone.waiting => (
                SupervisorTheme.warningSoft,
                SupervisorTheme.warning
              ),
            SupervisorTone.problem => (
                SupervisorTheme.dangerSoft,
                SupervisorTheme.danger
              ),
            SupervisorTone.running => (
                SupervisorTheme.infoSoft,
                SupervisorTheme.info
              ),
            SupervisorTone.neutral => (
                SupervisorTheme.surfaceMuted,
                SupervisorTheme.mutedText
              ),
          };
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: tone == SupervisorTone.done && !isNext
          ? Icon(Icons.check_rounded, size: 22, color: fg)
          : Padding(
              padding: const EdgeInsets.all(4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$sequence',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Progress
// ─────────────────────────────────────────────────────────────────────────────

class SProgressBar extends StatelessWidget {
  const SProgressBar({
    super.key,
    required this.value,
    this.color = SupervisorTheme.info,
    this.height = 8,
  });

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: SupervisorTheme.pillRadius,
      child: LinearProgressIndicator(
        value: value.isNaN ? 0 : value.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: SupervisorTheme.surfaceMuted,
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}

/// Progress ring with a big number and a 13px caption inside.
class SProgressRing extends StatelessWidget {
  const SProgressRing({
    super.key,
    required this.value,
    required this.label,
    this.caption,
    this.size = 84,
    this.color,
  });

  final double value;
  final String label;
  final String? caption;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final c =
        color ?? (v >= 1 ? SupervisorTheme.success : SupervisorTheme.info);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: v,
              strokeWidth: size >= 72 ? 7 : 5,
              strokeCap: StrokeCap.round,
              backgroundColor: SupervisorTheme.surfaceMuted,
              valueColor: AlwaysStoppedAnimation(c),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(size * 0.16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: size >= 72 ? 22 : 16,
                      fontWeight: FontWeight.w800,
                      color: SupervisorTheme.strongText,
                      height: 1,
                    ),
                  ),
                ),
                if (caption != null && size >= 72) ...[
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(caption!, style: SupervisorText.caption),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Stat tiles & segmented controls
// ─────────────────────────────────────────────────────────────────────────────

/// One number with a label. Tappable tiles act as filters: [selected] draws
/// a 2px border in the tile's colour.
class SStatTile extends StatelessWidget {
  const SStatTile({
    super.key,
    required this.value,
    required this.label,
    this.color = SupervisorTheme.strongText,
    this.icon,
    this.onTap,
    this.selected = false,
  });

  final String value;
  final String label;
  final Color color;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final accent =
        color == SupervisorTheme.strongText ? SupervisorTheme.accent : color;
    return Material(
      color:
          selected ? accent.withValues(alpha: 0.08) : SupervisorTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: SupervisorTheme.controlRadius,
        side: BorderSide(
          color: selected ? accent : SupervisorTheme.hairline,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: SupervisorTheme.controlRadius,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: color),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(value,
                          style: SupervisorText.stat.copyWith(color: color)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: SupervisorText.caption.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Equal-width tiles that reflow according to their labels and text scale.
class SStatRow extends StatelessWidget {
  const SStatRow({super.key, required this.children, this.gap = 8});
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    double preferredWidth = 112;
    for (final tile in children.whereType<SStatTile>()) {
      for (final (text, style, extra) in [
        (
          tile.label,
          SupervisorText.caption.copyWith(fontWeight: FontWeight.w600),
          28.0
        ),
        (tile.value, SupervisorText.stat, tile.icon == null ? 28.0 : 52.0),
      ]) {
        final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context))
          ..layout();
        final width = painter.width + extra;
        if (width > preferredWidth) preferredWidth = width;
        painter.dispose();
      }
    }
    return LayoutBuilder(builder: (context, constraints) {
      var columns = ((constraints.maxWidth + gap) / (preferredWidth + gap))
          .floor()
          .clamp(1, children.length);
      if (columns > 2 && children.length % columns == 1) columns--;
      return Column(children: [
        for (var start = 0; start < children.length; start += columns) ...[
          if (start > 0) SizedBox(height: gap),
          IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                for (var offset = 0; offset < columns; offset++) ...[
                  if (offset > 0) SizedBox(width: gap),
                  Expanded(
                      child: start + offset < children.length
                          ? children[start + offset]
                          : const SizedBox.shrink()),
                ],
              ])),
        ],
      ]);
    });
  }
}

@immutable
class SSegment<T> {
  const SSegment(this.value, this.label, {this.count});

  final T value;
  final String label;
  final int? count;
}

/// Equal-width segmented control on a muted track. Scrolls horizontally when
/// [scrollable] (many segments, e.g. the Inbox).
class SSegmented<T> extends StatelessWidget {
  const SSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.scrollable = false,
  });

  final List<SSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: const BoxDecoration(
          color: SupervisorTheme.surfaceMuted,
          borderRadius: SupervisorTheme.controlRadius),
      child: scrollable
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final segment in segments) _segment(segment),
              ]))
          : LayoutBuilder(builder: (context, constraints) {
              double preferredWidth = 72;
              for (final segment in segments) {
                final painter = TextPainter(
                    text: TextSpan(
                        text: _label(segment),
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context))
                  ..layout();
                if (painter.width + 24 > preferredWidth) {
                  preferredWidth = painter.width + 24;
                }
                painter.dispose();
              }
              var columns = (constraints.maxWidth / preferredWidth)
                  .floor()
                  .clamp(1, segments.length);
              if (columns > 2 && segments.length % columns == 1) columns--;
              return Wrap(children: [
                for (final segment in segments)
                  SizedBox(
                      width: constraints.maxWidth / columns,
                      child: _segment(segment)),
              ]);
            }),
    );
  }

  String _label(SSegment<T> segment) => segment.count == null
      ? segment.label
      : '${segment.label} · ${segment.count}';

  Widget _segment(SSegment<T> segment) {
    final isSelected = segment.value == selected;
    return Semantics(
      selected: isSelected,
      button: true,
      child: Material(
        color: isSelected ? SupervisorTheme.surface : Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(9)),
            side: isSelected
                ? const BorderSide(color: SupervisorTheme.hairline)
                : BorderSide.none),
        child: InkWell(
          borderRadius: const BorderRadius.all(Radius.circular(9)),
          onTap: () => onChanged(segment.value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(_label(segment),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: isSelected
                              ? SupervisorTheme.strongText
                              : SupervisorTheme.mutedText))),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wrapping row of choice chips (filters). One selected at a time.
class SFilterChips<T> extends StatelessWidget {
  const SFilterChips({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<SSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final s in segments) ...[
            SToggleChip(
              label: s.count == null ? s.label : '${s.label} · ${s.count}',
              selected: s.value == selected,
              onTap: () => onChanged(s.value),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// A single on/off chip (used for independent toggles like "Re-trips").
class SToggleChip extends StatelessWidget {
  const SToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? SupervisorTheme.accent : SupervisorTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: SupervisorTheme.pillRadius,
        side: BorderSide(
          color: selected ? SupervisorTheme.accent : SupervisorTheme.inputLine,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null || selected) ...[
                Icon(selected ? Icons.check_rounded : icon,
                    size: 17,
                    color: selected ? Colors.white : SupervisorTheme.mutedText),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : SupervisorTheme.strongText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Search box with a clear button.
class SSearchField extends StatefulWidget {
  const SSearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.initialValue = '',
    this.controller,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final String initialValue;

  /// Optional: lets the host clear the field (e.g. "Reset filters").
  /// [onChanged] is not called for programmatic changes.
  final TextEditingController? controller;

  @override
  State<SSearchField> createState() => _SSearchFieldState();
}

class _SSearchFieldState extends State<SSearchField> {
  late final TextEditingController _own =
      TextEditingController(text: widget.initialValue);

  TextEditingController get _controller => widget.controller ?? _own;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onText);
  }

  void _onText() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onText);
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      onChanged: (v) {
        setState(() {});
        widget.onChanged(v);
      },
      textInputAction: TextInputAction.search,
      style: SupervisorTheme.inputTextStyle,
      cursorColor: SupervisorTheme.accent,
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: const TextStyle(
          color: SupervisorTheme.faintText,
          fontWeight: FontWeight.w500,
          fontSize: 15,
        ),
        prefixIcon:
            const Icon(Icons.search_rounded, color: SupervisorTheme.mutedText),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded,
                    color: SupervisorTheme.mutedText),
                onPressed: () {
                  _controller.clear();
                  setState(() {});
                  widget.onChanged('');
                },
              ),
        filled: true,
        fillColor: SupervisorTheme.surface,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: const OutlineInputBorder(
          borderRadius: SupervisorTheme.controlRadius,
          borderSide: BorderSide(color: SupervisorTheme.inputLine),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: SupervisorTheme.controlRadius,
          borderSide: BorderSide(color: SupervisorTheme.inputLine),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: SupervisorTheme.controlRadius,
          borderSide: BorderSide(color: SupervisorTheme.accent, width: 1.6),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Rows & banners
// ─────────────────────────────────────────────────────────────────────────────

/// Label / value row for detail lists.
class SKeyValueRow extends StatelessWidget {
  const SKeyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.valueColor,
  });

  final String label;
  final String value;
  final IconData? icon;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: SupervisorTheme.faintText),
            const SizedBox(width: 10),
          ],
          Expanded(
            flex: 2,
            child: Text(label, style: SupervisorText.caption),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Text(
              value.trim().isEmpty ? '—' : value,
              style: SupervisorText.label.copyWith(
                color: valueColor ?? SupervisorTheme.strongText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline notice (info / warning / error / success) with an optional action.
class SBanner extends StatelessWidget {
  const SBanner({
    super.key,
    required this.message,
    this.tone = SupervisorTone.waiting,
    this.title,
    this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? title;
  final SupervisorTone tone;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: SupervisorTheme.controlRadius,
        border: Border.all(color: tone.color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon ?? tone.icon, size: 20, color: tone.color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(title!,
                      style: SupervisorText.label
                          .copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: SupervisorText.caption.copyWith(
                    color: SupervisorTheme.strongText,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            STextButton(
              label: actionLabel!,
              onPressed: onAction,
              color: tone.color,
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// States
// ─────────────────────────────────────────────────────────────────────────────

class SLoading extends StatelessWidget {
  const SLoading({super.key, this.padding = const EdgeInsets.all(32)});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: const Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: SupervisorTheme.accent,
          ),
        ),
      ),
    );
  }
}

/// Empty or error message block with optional action.
class SEmpty extends StatelessWidget {
  const SEmpty({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
    this.tone,
  });

  /// Error variant.
  const SEmpty.error({
    super.key,
    this.title = 'Something went wrong',
    this.message,
    this.actionLabel = 'Try again',
    this.onAction,
  })  : icon = Icons.cloud_off_rounded,
        tone = SupervisorTone.problem;

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final SupervisorTone? tone;

  @override
  Widget build(BuildContext context) {
    final color = tone?.color ?? SupervisorTheme.faintText;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: tone?.soft ?? SupervisorTheme.surfaceMuted,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: color),
          ),
          const SizedBox(height: 14),
          Text(title,
              textAlign: TextAlign.center, style: SupervisorText.heading),
          if (message != null && message!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: SupervisorText.caption.copyWith(fontSize: 15),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            SPrimaryButton(
              label: actionLabel!,
              onPressed: onAction,
              icon:
                  tone == SupervisorTone.problem ? Icons.refresh_rounded : null,
            ),
          ],
        ],
      ),
    );
  }
}

/// Bottom-of-list "load more" — spinner while loading, button otherwise.
class SLoadMore extends StatelessWidget {
  const SLoadMore({
    super.key,
    required this.loading,
    required this.onTap,
    this.label = 'Load more',
  });

  final bool loading;
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: loading
            ? const SLoading(padding: EdgeInsets.all(8))
            : STextButton(
                label: label,
                icon: Icons.expand_more_rounded,
                onPressed: onTap,
              ),
      ),
    );
  }
}

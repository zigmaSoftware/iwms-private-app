import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Height of the bar's content, above the system navigation inset. Screens
/// that draw under it (`extendBody`) pad their lists by this plus the inset.
const double kSupervisorNavBarHeight = 68;

/// Supervisor bottom navigation (Captain 2 · Supervisor): a solid surface bar
/// with a top line and 4 evenly spaced tabs — 24px icons, always-visible
/// 13px labels, indigo selected state with a short indicator above the icon,
/// count badges and an optional attention dot.
class SupervisorAnimatedNavBar extends StatelessWidget {
  const SupervisorAnimatedNavBar({
    super.key,
    required this.activeIndex,
    required this.onTabSelected,
    required this.items,
    this.height = kSupervisorNavBarHeight,
  });

  final int activeIndex;
  final ValueChanged<int> onTabSelected;
  final List<SupervisorNavItem> items;
  final double height;

  @override
  Widget build(BuildContext context) {
    assert(
        items.length == 4, 'SupervisorAnimatedNavBar expects exactly 4 tabs');
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      height: height + bottomInset,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: SupervisorTheme.surface,
        border: Border(top: BorderSide(color: SupervisorTheme.hairline)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: _NavTab(
                item: items[i],
                selected: i == activeIndex,
                onTap: () => onTabSelected(i),
              ),
            ),
        ],
      ),
    );
  }
}

class SupervisorNavItem {
  const SupervisorNavItem({
    required this.icon,
    required this.label,
    this.selectedIcon,
    this.badgeCount = 0,
    this.showDot = false,
  });

  final IconData icon;
  final IconData? selectedIcon;
  final String label;
  final int badgeCount;

  /// Small red dot (e.g. "you haven't punched in") when there's no count.
  final bool showDot;
}

class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final SupervisorNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? SupervisorTheme.accent : SupervisorTheme.mutedText;
    final badge = item.badgeCount > 0
        ? '${item.label}, ${item.badgeCount} pending'
        : item.label;
    return Semantics(
      selected: selected,
      button: true,
      label: badge,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 40,
        highlightColor: SupervisorTheme.accent.withValues(alpha: 0.06),
        splashColor: SupervisorTheme.accent.withValues(alpha: 0.10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: selected ? 24 : 0,
              height: 3,
              margin: const EdgeInsets.only(bottom: 5),
              decoration: BoxDecoration(
                color: SupervisorTheme.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  selected ? (item.selectedIcon ?? item.icon) : item.icon,
                  size: 24,
                  color: color,
                ),
                if (item.badgeCount > 0)
                  Positioned(
                    top: -7,
                    left: 14,
                    child: SCountBadge(item.badgeCount),
                  )
                else if (item.showDot)
                  Positioned(
                    top: -1,
                    right: -3,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: SupervisorTheme.danger,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: SupervisorTheme.surface, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

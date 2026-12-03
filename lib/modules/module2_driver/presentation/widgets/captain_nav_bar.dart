import 'package:flutter/material.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/theme/captain_theme.dart';

const double kCaptainNavBarHeight = 68;
const double kCaptainNavBarHorizontalPadding = 0;
const double kCaptainNavBarRadius = 0;
const double kCaptainHomeBottomClearance = 80;
const double kCaptainMapBottomOverlayOffset = 74;
const double kCaptainProfileBottomSpacer = 94;

/// Captain 2 bottom navigation: a solid surface bar with a top border, four
/// tabs and the Scan button docked over its centre.
/// Layout: [tab0][tab1] (Scan) [tab2][tab3].
///
/// Full-height tap targets, 24px icons, always-visible 13px labels, and the
/// selected tab in brand green with a short indicator above the icon.
class CaptainNavBar extends StatelessWidget {
  const CaptainNavBar({
    super.key,
    required this.activeIndex,
    required this.onTabSelected,
    required this.items,
    this.height = kCaptainNavBarHeight,
  });

  final int activeIndex;
  final ValueChanged<int> onTabSelected;
  final List<CaptainNavItem> items;
  final double height;

  @override
  Widget build(BuildContext context) {
    assert(items.length == 4, 'CaptainNavBar expects exactly 4 side tabs');
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Container(
      height: height + bottomInset,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: CaptainTheme.surface,
        border: Border(top: BorderSide(color: CaptainTheme.hairline)),
      ),
      child: Row(
        children: [
          Expanded(child: _slot(0)),
          Expanded(child: _slot(1)),
          const SizedBox(width: 72), // gap under the docked Scan button
          Expanded(child: _slot(2)),
          Expanded(child: _slot(3)),
        ],
      ),
    );
  }

  Widget _slot(int index) => _CaptainNavTab(
        item: items[index],
        selected: index == activeIndex,
        onTap: () => onTabSelected(index),
      );
}

class CaptainNavItem {
  const CaptainNavItem({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;
}

class _CaptainNavTab extends StatelessWidget {
  const _CaptainNavTab({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final CaptainNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? CaptainTheme.accent : CaptainTheme.mutedText;

    return Semantics(
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: onTap,
        radius: 40,
        highlightColor: CaptainTheme.accent.withValues(alpha: 0.06),
        splashColor: CaptainTheme.accent.withValues(alpha: 0.10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.max,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: selected ? 24 : 0,
              height: 3,
              margin: const EdgeInsets.only(bottom: 5),
              decoration: BoxDecoration(
                color: CaptainTheme.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Icon(item.icon, color: color, size: 24),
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

/// The Scan button: 64px brand-green circle with a white scanner icon,
/// docked over the nav bar's centre via
/// `FloatingActionButtonLocation.centerDocked`. No pulse — it is always the
/// primary action, so it doesn't need to shout.
class CaptainScanFab extends StatelessWidget {
  const CaptainScanFab({
    super.key,
    required this.onPressed,
    this.label = 'Scan',
  });

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      child: SizedBox(
        width: 64,
        height: 64,
        child: Material(
          color: CaptainTheme.accent,
          shape: CircleBorder(
            side: BorderSide(color: CaptainTheme.background, width: 4),
          ),
          elevation: 4,
          shadowColor: CaptainTheme.accent.withValues(alpha: 0.35),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: const Center(
              child: Icon(
                Icons.qr_code_scanner_rounded,
                color: Colors.white,
                size: 30,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

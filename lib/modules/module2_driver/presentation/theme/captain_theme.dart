import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Captain theme mode — light (default) or dark — persisted across launches
/// and toggled from the Profile tab. The Captain shell listens to [isDark]
/// and rebuilds its whole subtree, so every token below re-resolves live.
class CaptainThemeStore {
  CaptainThemeStore._();

  static const String _prefsKey = 'captain_dark_mode';
  static final ValueNotifier<bool> isDark = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // First login (no saved pref) → light mode. Existing users keep their
      // saved choice because getBool returns the stored value when present.
      isDark.value = prefs.getBool(_prefsKey) ?? false;
    } catch (_) {
      // Keep the default (light) if prefs are unavailable.
    }
  }

  static Future<void> setDark(bool value) async {
    isDark.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, value);
    } catch (_) {}
  }

  static Future<void> toggle() => setDark(!isDark.value);
}

/// Captain 2 — design tokens for the driver app.
///
/// Built for a driver holding the phone one-handed in bright sun:
///   • LIGHT (default): a soft grey canvas with white, flat cards, near-black
///     text and one brand green for the main action.
///   • DARK: the same structure on a near-black canvas for night shifts.
///   • Four state colours, used everywhere and nowhere else: done (green),
///     later (amber), problem (red), next (blue). Grey means "not yet".
///     Bin / house / bulk are told apart by icon, never by colour.
///
/// Token names are kept from Captain 1 so every screen picks up the new
/// palette. Tokens are getters (not consts) so they resolve against the
/// current mode; widgets must not capture them inside `const` constructors.
class CaptainTheme {
  CaptainTheme._();

  static bool get _dark => CaptainThemeStore.isDark.value;

  // ── Brand ────────────────────────────────────────────────────────────────
  static const String brandName = 'Captain';
  static const String brandTagline = 'Your vehicle. Your route. Your city.';

  // ── Ink (deep forest; used for rare dark surfaces) ───────────────────────
  static Color get primary => const Color(0xFF0F2A22);
  static Color get primaryAccent => const Color(0xFF071A14);
  static Color get primarySoft => const Color(0xFF1C3B31);

  /// Text/icons drawn ON a brand-green filled control.
  static Color get onAccent => Colors.white;

  // ── Brand green (primary actions, selected tab) ──────────────────────────
  static Color get accent =>
      _dark ? const Color(0xFF22A37A) : const Color(0xFF0B6E4F);
  static Color get accentDeep =>
      _dark ? const Color(0xFF1B8665) : const Color(0xFF085A40);
  static Color get accentSoft =>
      _dark ? const Color(0xFF123A2E) : const Color(0xFFE3F2EC);

  // ── Later (amber) ────────────────────────────────────────────────────────
  static Color get gold =>
      _dark ? const Color(0xFFF0A63A) : const Color(0xFFD97706);
  static Color get goldSoft =>
      _dark ? const Color(0xFF3A2A12) : const Color(0xFFFDF1DF);

  // ── Canvas ───────────────────────────────────────────────────────────────
  static Color get background =>
      _dark ? const Color(0xFF0B0F14) : const Color(0xFFF4F6F9);
  static Color get surface =>
      _dark ? const Color(0xFF151B23) : const Color(0xFFFFFFFF);
  static Color get surfaceMuted =>
      _dark ? const Color(0xFF1C2430) : const Color(0xFFEEF1F5);

  // ── Text ─────────────────────────────────────────────────────────────────
  static Color get strongText =>
      _dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
  static Color get mutedText =>
      _dark ? const Color(0xFFA3B1C2) : const Color(0xFF475569);
  static Color get faintText =>
      _dark ? const Color(0xFF64748B) : const Color(0xFF94A3B8);
  static Color get hairline =>
      _dark ? const Color(0xFF263040) : const Color(0xFFE2E8F0);

  // ── State colours ────────────────────────────────────────────────────────
  static Color get success =>
      _dark ? const Color(0xFF34C46A) : const Color(0xFF16A34A);
  static Color get warning => gold;
  static Color get danger =>
      _dark ? const Color(0xFFF26B6B) : const Color(0xFFDC2626);
  static Color get info =>
      _dark ? const Color(0xFF5B8DF6) : const Color(0xFF2563EB);

  /// "Next stop / in progress" — the same blue as [info].
  static Color get next => info;
  static Color get nextSoft =>
      _dark ? const Color(0xFF16233F) : const Color(0xFFE8EFFE);
  static Color get successSoft =>
      _dark ? const Color(0xFF123224) : const Color(0xFFE7F6EC);
  static Color get dangerSoft =>
      _dark ? const Color(0xFF3A1717) : const Color(0xFFFDECEC);
  static Color get pendingSoft => surfaceMuted;

  /// Yellow number-plate fill (same in both modes, like a real plate).
  static Color get plate => const Color(0xFFFDE68A);

  // ── Gradients (kept for older call sites; Captain 2 is flat) ─────────────
  static LinearGradient get headerGradient => LinearGradient(
        colors: [primary, primaryAccent],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  static LinearGradient get accentGradient => LinearGradient(
        colors: [accent, accentDeep],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  static LinearGradient get goldGradient => LinearGradient(
        colors: [gold, gold],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  // ── Shadows: one soft lift for cards, a stronger one for the Scan button ─
  static List<BoxShadow> get softShadow => _dark
      ? const [
          BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 6)),
        ]
      : const [
          BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1)),
          BoxShadow(color: Color(0x0F0F172A), blurRadius: 12, offset: Offset(0, 4)),
        ];

  static List<BoxShadow> get elevatedShadow => _dark
      ? const [
          BoxShadow(color: Color(0x8C000000), blurRadius: 24, offset: Offset(0, 12)),
        ]
      : const [
          BoxShadow(color: Color(0x1F0F172A), blurRadius: 20, offset: Offset(0, 8)),
        ];

  // ── Shape and space ──────────────────────────────────────────────────────
  static const BorderRadius cardRadius = BorderRadius.all(Radius.circular(16));
  static const BorderRadius controlRadius = BorderRadius.all(Radius.circular(12));
  static const BorderRadius chipRadius = BorderRadius.all(Radius.circular(15));
  static const EdgeInsets pagePadding =
      EdgeInsets.symmetric(horizontal: 16, vertical: 12);

  /// Smallest comfortable touch target (gloves, moving vehicle).
  static const double minTap = 48;
}

/// Captain 2 type scale. Nothing smaller than [caption] (13).
class CaptainText {
  CaptainText._();

  static TextStyle get display => TextStyle(
      fontSize: 32, fontWeight: FontWeight.w700, color: CaptainTheme.strongText, height: 1.1);
  static TextStyle get title => TextStyle(
      fontSize: 22, fontWeight: FontWeight.w700, color: CaptainTheme.strongText, height: 1.2);
  static TextStyle get heading => TextStyle(
      fontSize: 18, fontWeight: FontWeight.w700, color: CaptainTheme.strongText, height: 1.25);
  static TextStyle get body => TextStyle(
      fontSize: 16, fontWeight: FontWeight.w600, color: CaptainTheme.strongText, height: 1.3);
  static TextStyle get label => TextStyle(
      fontSize: 14, fontWeight: FontWeight.w600, color: CaptainTheme.mutedText, height: 1.3);
  static TextStyle get caption => TextStyle(
      fontSize: 13, fontWeight: FontWeight.w600, color: CaptainTheme.mutedText, height: 1.3);
}

/// The Captain canvas: a plain, calm background. Captain 1 drew a dot grid
/// and colour glows here; they added noise behind cards and washed out in
/// sunlight, so Captain 2 keeps the canvas flat.
class CaptainBackground extends StatelessWidget {
  const CaptainBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: CaptainTheme.background, child: child);
  }
}

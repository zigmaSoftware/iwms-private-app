import 'package:flutter/material.dart';

/// Supervisor design tokens — "Captain 2 · Supervisor".
///
/// Same calm, flat system as the driver app (Captain 2): one light canvas,
/// white surfaces with a 1px line, and four STATE colours that mean the same
/// thing everywhere in both apps:
///   done → green · running / next → blue · waiting → amber · problem → red
/// (grey for neutral). Deep indigo is the supervisor's ROLE colour, used
/// sparingly for selection, primary buttons and links, so the two apps stay
/// recognisably different without speaking different visual languages.
///
/// Token names are kept from the previous palette so every screen picks the
/// new look up without call-site changes. Values are `const` because they are
/// used inside a lot of `const` widgets; the supervisor app is light-only.
class SupervisorTheme {
  // ── Brand (role identity) ────────────────────────────────────────────────
  /// Dark ink for app bars and strong surfaces.
  static const Color primary = Color(0xFF0F172A);
  static const Color primaryAccent = Color(0xFF1E293B);
  static const Color primarySoft = Color(0xFF334155);

  static const Color accent = Color(0xFF0F766E);
  static const Color accentDeep = Color(0xFF115E59);
  static const Color accentSoft = Color(0xFFE8F4F1);

  // ── Canvas & text ────────────────────────────────────────────────────────
  static const Color background = Color(0xFFF4F6F9);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFEEF1F5);

  static const Color strongText = Color(0xFF0F172A);
  static const Color mutedText = Color(0xFF475569);
  static const Color faintText = Color(0xFF94A3B8);

  /// Card and divider line.
  static const Color hairline = Color(0xFFE2E8F0);

  /// Slightly stronger line for inputs and outlined buttons.
  static const Color inputLine = Color(0xFFCBD5E1);

  // ── State colours (shared meaning with the driver app) ──────────────────
  static const Color success = Color(0xFF15803D);
  static const Color successSoft = Color(0xFFE8F6EE);
  static const Color info = Color(0xFF2563EB);
  static const Color infoSoft = Color(0xFFE8F0FE);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFEF3E2);
  static const Color danger = Color(0xFFC81E1E);
  static const Color dangerSoft = Color(0xFFFDECEC);
  static const Color neutral = Color(0xFF64748B);
  static const Color neutralSoft = Color(0xFFEEF1F5);

  /// Yellow number plate, same as the driver app.
  static const Color plate = Color(0xFFFDE68A);

  static const Color gold = warning;
  static const Color chartFill = Color(0xFF14B8A6);
  static const Color chartFillDeep = accent;

  // Legacy aliases (parity with OperatorTheme)
  static const Color attendanceAlert = danger;
  static const Color accentLight = accentSoft;
  static const Color cardBorder = hairline;

  // ── Elevation ────────────────────────────────────────────────────────────
  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: Color(0x0F0F172A),
      blurRadius: 10,
      offset: Offset(0, 2),
    ),
  ];

  static const List<BoxShadow> elevatedShadow = [
    BoxShadow(
      color: Color(0x1A0F172A),
      blurRadius: 24,
      offset: Offset(0, 8),
    ),
  ];

  // ── Shape & spacing ──────────────────────────────────────────────────────
  static const BorderRadius cardRadius = BorderRadius.all(Radius.circular(16));
  static const BorderRadius controlRadius =
      BorderRadius.all(Radius.circular(12));
  static const BorderRadius chipRadius = BorderRadius.all(Radius.circular(10));
  static const BorderRadius pillRadius = BorderRadius.all(Radius.circular(999));

  static const EdgeInsets pagePadding =
      EdgeInsets.symmetric(horizontal: 16, vertical: 16);
  static const double gutter = 16;
  static const double minTap = 48;

  // ── Inputs ───────────────────────────────────────────────────────────────
  /// Text/input style for form fields — must be set explicitly on every
  /// TextField/DropdownButtonFormField/InputDecorator in this module: the
  /// app's global `InputDecorationTheme` (lib/core/theme/app_theme.dart)
  /// defaults to a dark-green filled look that clashes with the supervisor
  /// module's light surface, so bare `InputDecoration(...)` without this
  /// inherits that theme instead of matching the rest of the app.
  static const TextStyle inputTextStyle = TextStyle(
    color: strongText,
    fontWeight: FontWeight.w600,
    fontSize: 16,
  );

  static InputDecoration inputDecoration(
    String label, {
    String? hintText,
    String? errorText,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    const border = OutlineInputBorder(
      borderRadius: controlRadius,
      borderSide: BorderSide(color: inputLine),
    );
    return InputDecoration(
      labelText: label,
      hintText: hintText,
      errorText: errorText,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      labelStyle: const TextStyle(
          color: mutedText, fontWeight: FontWeight.w500, fontSize: 15),
      hintStyle: const TextStyle(
          color: faintText, fontWeight: FontWeight.w500, fontSize: 15),
      errorStyle: const TextStyle(
          color: danger, fontWeight: FontWeight.w600, fontSize: 13),
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border,
      enabledBorder: border,
      focusedBorder: const OutlineInputBorder(
        borderRadius: controlRadius,
        borderSide: BorderSide(color: accent, width: 1.6),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: controlRadius,
        borderSide: BorderSide(color: danger),
      ),
      focusedErrorBorder: const OutlineInputBorder(
        borderRadius: controlRadius,
        borderSide: BorderSide(color: danger, width: 1.6),
      ),
    );
  }
}

/// Type scale. Nothing in the supervisor app goes below [caption] (13px).
class SupervisorText {
  static const TextStyle display = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w800,
    color: SupervisorTheme.strongText,
    height: 1.1,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const TextStyle title = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w800,
    color: SupervisorTheme.strongText,
    height: 1.2,
  );
  static const TextStyle heading = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: SupervisorTheme.strongText,
    height: 1.25,
  );
  static const TextStyle body = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    color: SupervisorTheme.strongText,
    height: 1.35,
  );
  static const TextStyle label = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: SupervisorTheme.strongText,
    height: 1.3,
  );
  static const TextStyle caption = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: SupervisorTheme.mutedText,
    height: 1.3,
  );

  /// Numbers in stat tiles and counters.
  static const TextStyle stat = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w800,
    color: SupervisorTheme.strongText,
    height: 1.1,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

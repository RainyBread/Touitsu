import 'package:flutter/material.dart';

/// Design tokens mirrored from web/tokens.css (Japanese Editorial).
/// Components should consume these roles rather than raw hex values.
class TouitsuTokens {
  const TouitsuTokens._();

  static const brand = Color(0xff2b59c3);
  static const brand50 = Color(0xffedf2fc);
  static const danger = Color(0xffc43b3b);
  static const success = Color(0xff267a52);
  static const warning = Color(0xffb86e00);

  static const space1 = 4.0;
  static const space2 = 8.0;
  static const space3 = 12.0;
  static const space4 = 16.0;
  static const space5 = 20.0;
  static const space6 = 24.0;
  static const space8 = 32.0;

  static const radiusSm = 3.0;
  static const radiusMd = 6.0;
  static const radiusLg = 8.0;
  static const radiusXl = 10.0;
  static const radiusFull = 999.0;

  static const touch = 44.0;

  static const pitchHit = Color(0xffc43b3b);
  static const pitchConnector = Color(0xff5a5751);
  static const pitchPunct = Color(0xff8a867e);
  static const inflectedBadge = Color(0xffb86e00);
}

class TouitsuPalette {
  const TouitsuPalette({
    required this.page,
    required this.surface,
    required this.subtle,
    required this.surfaceHover,
    required this.selected,
    required this.textPrimary,
    required this.textSecondary,
    required this.textPlaceholder,
    required this.border,
    required this.borderStrong,
    required this.brand,
    required this.brandSoft,
    required this.danger,
    required this.success,
    required this.warning,
    required this.accentPitch,
    required this.accentInflect,
  });

  final Color page;
  final Color surface;
  final Color subtle;
  final Color surfaceHover;
  final Color selected;
  final Color textPrimary;
  final Color textSecondary;
  final Color textPlaceholder;
  final Color border;
  final Color borderStrong;
  final Color brand;
  final Color brandSoft;
  final Color danger;
  final Color success;
  final Color warning;
  final Color accentPitch;
  final Color accentInflect;

  static const light = TouitsuPalette(
    page: Color(0xfff9f8f5),
    surface: Color(0xffffffff),
    subtle: Color(0xfff2f0ea),
    surfaceHover: Color(0xffeae7df),
    selected: Color(0xffedf2fc),
    textPrimary: Color(0xff1c1b19),
    textSecondary: Color(0xff5a5751),
    textPlaceholder: Color(0xff8a867e),
    border: Color(0xffe6e3dc),
    borderStrong: Color(0xffcfcbc1),
    brand: TouitsuTokens.brand,
    brandSoft: TouitsuTokens.brand50,
    danger: TouitsuTokens.danger,
    success: TouitsuTokens.success,
    warning: TouitsuTokens.warning,
    accentPitch: Color(0xffc43b3b),
    accentInflect: Color(0xffb86e00),
  );

  static const dark = TouitsuPalette(
    page: Color(0xff141311),
    surface: Color(0xff1c1b18),
    subtle: Color(0xff24221e),
    surfaceHover: Color(0xff2d2b26),
    selected: Color(0xff1e2c47),
    textPrimary: Color(0xffedebe6),
    textSecondary: Color(0xffa6a198),
    textPlaceholder: Color(0xff757068),
    border: Color(0xff2c2a25),
    borderStrong: Color(0xff3e3b34),
    brand: Color(0xff6b94f2),
    brandSoft: Color(0xff1e2c47),
    danger: Color(0xffef6c6c),
    success: Color(0xff4cc38a),
    warning: Color(0xffe5a445),
    accentPitch: Color(0xffef6c6c),
    accentInflect: Color(0xffe5a445),
  );
}

class TouitsuTheme {
  const TouitsuTheme._();

  static ThemeData build(TouitsuPalette palette, {bool dark = false}) {
    final base = dark ? ThemeData.dark() : ThemeData.light();
    final scheme = base.colorScheme.copyWith(
      primary: palette.brand,
      onPrimary: Colors.white,
      secondary: palette.brand,
      surface: palette.surface,
      onSurface: palette.textPrimary,
      error: palette.danger,
      outline: palette.border,
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.page,
      canvasColor: palette.page,
      dividerColor: palette.border,
      cardColor: palette.surface,
      textTheme: base.textTheme.apply(
        bodyColor: palette.textPrimary,
        displayColor: palette.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.surface,
        foregroundColor: palette.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface,
        hintStyle: TextStyle(color: palette.textPlaceholder, fontSize: 16),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: TouitsuTokens.space4,
          vertical: TouitsuTokens.space3,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TouitsuTokens.radiusLg),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TouitsuTokens.radiusLg),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TouitsuTokens.radiusLg),
          borderSide: BorderSide(color: palette.brand, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, TouitsuTokens.touch),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, TouitsuTokens.touch),
          side: BorderSide(color: palette.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: palette.surfaceHover,
        selectedColor: palette.brandSoft,
        side: BorderSide(color: palette.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TouitsuTokens.radiusFull),
        ),
      ),
      // The default M3 "off" switch is a very light grey track with a light
      // thumb on a white sheet. On tablet glass that reads as disabled, so
      // give the off state a clearly darker track and thumb in both themes.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return palette.textPlaceholder;
          }
          if (states.contains(WidgetState.selected)) return Colors.white;
          return dark ? const Color(0xffd6dde4) : const Color(0xff4d5661);
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return palette.surfaceHover;
          }
          if (states.contains(WidgetState.selected)) return palette.brand;
          return dark ? const Color(0xff55616d) : const Color(0xffaeb7c2);
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return palette.brand;
          return dark ? const Color(0xff7a8794) : const Color(0xff6d7885);
        }),
      ),
      dividerTheme: DividerThemeData(color: palette.border, thickness: 1),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xff2b3138),
          borderRadius: BorderRadius.circular(TouitsuTokens.radiusSm),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
  }
}

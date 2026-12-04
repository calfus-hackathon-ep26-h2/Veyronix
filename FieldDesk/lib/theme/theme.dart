import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'colors.dart';

/// Type: Space Grotesk 700 for headlines, numbers, badges.
/// Inter 400/600 for everything people read.
class T {
  T._();

  static TextStyle display(
    double size, {
    Color color = Hms.ink,
    FontWeight weight = FontWeight.w700,
    double height = 1.1,
  }) =>
      GoogleFonts.spaceGrotesk(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: size >= 24 ? -0.6 : -0.2,
      );

  static TextStyle body(
    double size, {
    Color color = Hms.ink,
    FontWeight weight = FontWeight.w400,
    double height = 1.4,
  }) =>
      GoogleFonts.inter(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
      );

  static TextStyle eyebrow({Color color = Hms.ember, double size = 12}) =>
      GoogleFonts.inter(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
        letterSpacing: 1.6,
      );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Hms.orange,
    primary: Hms.ink,
    onPrimary: Hms.paper,
    secondary: Hms.orange,
    onSecondary: Hms.ink,
    surface: Hms.paper,
    onSurface: Hms.ink,
    error: Hms.ember,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme);

  return base.copyWith(
    scaffoldBackgroundColor: Hms.paper,
    dividerColor: Hms.line,
    textTheme: GoogleFonts.interTextTheme(base.textTheme)
        .apply(bodyColor: Hms.ink, displayColor: Hms.ink),
    appBarTheme: AppBarTheme(
      backgroundColor: Hms.paper,
      foregroundColor: Hms.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: T.display(20),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Hms.card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Hms.additionalBg,
      height: 72,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => T.body(
          12,
          weight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? Hms.ink : Hms.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? Hms.ember : Hms.muted,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Hms.card,
      hintStyle: T.body(15, color: Hms.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Hms.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Hms.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Hms.ink, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Hms.ink,
      contentTextStyle: T.body(14, color: Hms.paper),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Hms.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      side: const BorderSide(color: Hms.mist, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Hms.ink
            : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(Hms.paper),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Hms.orange,
      linearTrackColor: Hms.ink3,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

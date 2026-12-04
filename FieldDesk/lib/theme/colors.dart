import 'package:flutter/material.dart';

/// HoldMyScope brand palette (Brand sheet v0.1).
/// Screens stay ink and paper; orange marks the one action.
class Hms {
  Hms._();

  // Core
  static const ink = Color(0xFF0F1B2D); // Text, dark screens
  static const paper = Color(0xFFF6F4EE); // Backgrounds
  static const orange =
      Color(0xFFFF6B2C); // Scope Orange: Hold button, fills (ink text on it)
  static const ember = Color(0xFFC2410C); // Orange text on paper

  // Supporting neutrals
  static const card = Color(0xFFFDFCF8);
  static const line = Color(0xFFE6E1D6);
  static const ink2 = Color(0xFF17253B); // card on dark
  static const ink3 = Color(0xFF243553); // raised on dark
  static const slate = Color(0xFF4A5568);
  static const muted = Color(0xFF6B7280);
  static const mist = Color(0xFF94A3B8); // muted text on dark
  static const fog = Color(0xFFCBD5E1); // body text on dark
  static const doneBg = Color(0xFFEAE7DF);

  // Evidence placeholder shades
  static const shade1 = Color(0xFF2A3A55);
  static const shade2 = Color(0xFF3B4C69);
  static const shade3 = Color(0xFF51617E);

  // Verdict badges: always a word, never colour alone
  static const coveredBg = Color(0xFFDDF1EA);
  static const coveredFg = Color(0xFF0F6B4F);
  static const additionalBg = Color(0xFFFDE3D6);
  static const additionalFg = Color(0xFF9A3412);
  static const clarifyBg = Color(0xFFE9E3FA);
  static const clarifyFg = Color(0xFF5B3FB0);
}

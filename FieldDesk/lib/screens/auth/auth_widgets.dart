/// Building blocks shared by the sign-in, onboarding and re-auth screens.
///
/// Layer: presentation / auth. Mirrors the prototype's dark sign-in pages
/// (`welcome`, `phone`, `otp`, `auth-callback` in messaging-app-ui): ink
/// background, back tile, orange step overline, display title, and one
/// full-width orange action pinned to the bottom.
library;

import 'package:flutter/material.dart';

import '../../core/auth/auth_service.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../widgets/brand.dart';
import '../../widgets/common.dart';

/// Turns any sign-in failure into a message that is safe to show.
String friendlyAuthError(Object e) => e is AuthException
    ? e.message
    : 'Something went wrong. Check your connection and try again.';

/// Input decoration for fields on the dark sign-in pages.
///
/// One 1.5 px ring on focus in a light neutral, never orange, so the field
/// reads as a single box (matches the prototype's `--color-field-focus`).
InputDecoration darkFieldDecoration({String? hint, String? label}) {
  OutlineInputBorder ring(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    labelText: label,
    filled: true,
    fillColor: Hms.ink2,
    hintStyle: T.body(16, color: Hms.mist),
    labelStyle: T.body(15, color: Hms.mist),
    floatingLabelStyle: T.body(14, color: Hms.fog),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: ring(Hms.ink3),
    enabledBorder: ring(Hms.ink3),
    focusedBorder: ring(Hms.fog, 1.5),
    errorBorder: ring(Hms.orange),
    focusedErrorBorder: ring(Hms.orange, 1.5),
    errorStyle: T.body(13, color: Hms.orange),
  );
}

/// Dark full-screen page used by every step of the phone sign-in.
class SignInPage extends StatelessWidget {
  const SignInPage({
    super.key,
    required this.title,
    required this.children,
    this.step,
    this.subtitle,
    this.action,
    this.showBack = true,
  });

  /// Orange overline, e.g. `SIGN IN · STEP 1 OF 3`.
  final String? step;
  final String title;
  final String? subtitle;
  final List<Widget> children;

  /// Pinned bottom action (stays above the keyboard).
  final Widget? action;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final canPop = showBack && Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: Hms.ink,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: canPop
                        ? const BackTile()
                        : const SizedBox(height: kMinInteractiveDimension),
                  ),
                  const SizedBox(height: 20),
                  if (step != null) ...[
                    Text(step!.toUpperCase(),
                        style: T.eyebrow(color: Hms.orange, size: 12)),
                    const SizedBox(height: 10),
                  ],
                  Text(title, style: T.display(28, color: Hms.paper)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 10),
                    Text(subtitle!, style: T.body(15.5, color: Hms.fog)),
                  ],
                  const SizedBox(height: 28),
                  ...children,
                ],
              ),
            ),
            if (action != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: action,
              ),
          ],
        ),
      ),
    );
  }
}

/// Rounded back button tile used at the top of dark pages.
class BackTile extends StatelessWidget {
  const BackTile({super.key});

  @override
  Widget build(BuildContext context) => Material(
        color: Hms.ink2,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.of(context).maybePop(),
          child: const SizedBox(
            width: 44,
            height: 44,
            child: Icon(Icons.chevron_left_rounded,
                color: Hms.paper, semanticLabel: 'Back'),
          ),
        ),
      );
}

/// Light card frame used by onboarding (organization setup).
class AuthFrame extends StatelessWidget {
  const AuthFrame({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
  });
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hms.ink,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      HmsLogo(size: 40, onDark: true),
                      SizedBox(width: 12),
                      Wordmark(size: 22, onDark: true),
                    ],
                  ),
                  const SizedBox(height: 36),
                  Text(title, style: T.display(30, color: Hms.paper)),
                  const SizedBox(height: 8),
                  Text(subtitle, style: T.body(15, color: Hms.fog)),
                  const SizedBox(height: 28),
                  Material(
                    color: Hms.card,
                    borderRadius: BorderRadius.circular(22),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: child,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Error message announced to screen readers when it appears.
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner(this.text, {super.key, this.onDark = false});
  final String text;

  /// Uses the dark-page colours (orange on ink) instead of the light ones.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final fg = onDark ? Hms.orange : Hms.additionalFg;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: onDark ? Hms.orange.withValues(alpha: 0.12) : Hms.additionalBg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: fg),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: T.body(14, color: fg))),
          ],
        ),
      ),
    );
  }
}

/// Small orange text link on dark pages ("Edit number", "Resend").
class DarkLink extends StatelessWidget {
  const DarkLink(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: Hms.orange,
          disabledForegroundColor: Hms.mist,
          minimumSize: const Size(48, kMinInteractiveDimension),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: T.body(14.5, weight: FontWeight.w600),
        ),
        child: Text(label),
      );
}

/// The primary orange action of a sign-in page, with a busy state.
class SignInAction extends StatelessWidget {
  const SignInAction(this.label,
      {super.key, required this.onPressed, this.busyLabel, this.busy = false});
  final String label;
  final String? busyLabel;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => HmsButton(
        busy ? (busyLabel ?? label) : label,
        height: 56,
        fontSize: 17,
        onPressed: busy ? null : onPressed,
      );
}

/// Signed-out and onboarding screens, and the re-authentication overlay.
///
/// Layer: presentation / auth. The phone sign-in steps live in
/// `phone_sign_in_screens.dart`; this file keeps organization onboarding
/// and the session-expired overlay, and re-exports the sign-in entry points
/// so callers import one library.
library;

import 'package:flutter/material.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_controller.dart';
import '../../core/validation.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../widgets/common.dart';
import 'auth_widgets.dart';

export 'phone_sign_in_screens.dart'
    show WelcomeScreen, PhoneNumberScreen, OtpScreen, ProfileSetupScreen;

// ─── Onboarding: organization, then optional workspace + teammates ────────

/// Organization setup for a new account, with an optional invite code
/// and teammates. Shown by the gate once the profile is complete.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});

  /// Called with the organization, an optional invite code and teammates.
  final Future<void> Function(
      OrgChoice org, String? inviteCode, List<String> teammates) onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _form = GlobalKey<FormState>();
  final _org = TextEditingController();
  final _code = TextEditingController();
  final _teammates = TextEditingController();
  String _industry = 'Digital agency';
  bool _busy = false;
  String? _error;

  static const _industries = [
    'Digital agency',
    'Construction',
    'Logistics',
    'IT & SaaS',
    'Events',
    'Facility services',
    'Professional services',
    'Other',
  ];

  @override
  void dispose() {
    _org.dispose();
    _code.dispose();
    _teammates.dispose();
    super.dispose();
  }

  List<String> get _emails => _teammates.text
      .split(RegExp(r'[,\s]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  /// Validates and hands the choices to the app, which builds the account.
  Future<void> _finish() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDone(
        OrgChoice(_org.text.trim(), _industry),
        _code.text.trim().isEmpty ? null : _code.text.trim(),
        _emails,
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return AuthFrame(
      title: 'Welcome, ${session.user?.name.split(' ').first ?? ''}',
      subtitle:
          'Set up your organization. Workspaces are shared between organizations, so clients and partners join with their own.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) AuthErrorBanner(_error!),
            const Eyebrow('1 · Your organization'),
            const SizedBox(height: 10),
            TextFormField(
              controller: _org,
              textCapitalization: TextCapitalization.words,
              validator: (v) => Validate.required(v, 'your organization name'),
              decoration: const InputDecoration(labelText: 'Organization name'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _industry,
              decoration: const InputDecoration(labelText: 'Industry'),
              items: [
                for (final i in _industries)
                  DropdownMenuItem(value: i, child: Text(i)),
              ],
              onChanged: (v) => setState(() => _industry = v ?? _industry),
            ),
            const SizedBox(height: 22),
            const Eyebrow('2 · Join a workspace (optional)'),
            const SizedBox(height: 10),
            TextFormField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? null : Validate.inviteCode(v),
              decoration: const InputDecoration(
                labelText: 'Invite code',
                helperText: 'From a client or partner, e.g. NW-2417',
              ),
            ),
            const SizedBox(height: 22),
            const Eyebrow('3 · Invite teammates (optional)'),
            const SizedBox(height: 10),
            TextFormField(
              controller: _teammates,
              keyboardType: TextInputType.emailAddress,
              validator: (_) {
                final bad =
                    _emails.where((e) => Validate.email(e) != null).toList();
                return bad.isEmpty ? null : 'Check: ${bad.join(', ')}';
              },
              decoration: const InputDecoration(
                labelText: 'Emails, separated by commas',
              ),
            ),
            const SizedBox(height: 20),
            HmsButton(
              _busy ? 'Setting up…' : 'Continue',
              height: 54,
              fontSize: 17,
              onPressed: _busy ? null : _finish,
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => session.signOut(),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Session expired: verify the number again without losing your place ──

/// Covers the app when the session can no longer be refreshed. The same
/// person proves their number again; the screens underneath stay as they
/// were, so nothing in progress is lost.
class ReauthOverlay extends StatefulWidget {
  const ReauthOverlay({super.key});

  @override
  State<ReauthOverlay> createState() => _ReauthOverlayState();
}

class _ReauthOverlayState extends State<ReauthOverlay> {
  final _code = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// Runs [job] with a busy state and a friendly error on failure.
  Future<void> _guard(Future<void> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Texts a new code to the number of the expired session.
  Future<void> _send() => _guard(() async {
        final s = SessionScope.read(context);
        await s.requestCode(s.lastPhone!);
        if (mounted) setState(() => _sent = true);
      });

  /// Proves the code; on success the session resumes and this overlay goes.
  Future<void> _verify() => _guard(() async {
        if (Validate.required(_code.text, 'the code') != null) {
          throw const AuthException('Enter the 6-digit code.');
        }
        await SessionScope.read(context).verifyCode(_code.text.trim());
      });

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final phone = s.lastPhone;
    return Material(
      color: Hms.ink.withValues(alpha: 0.72),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Material(
                color: Hms.card,
                borderRadius: BorderRadius.circular(22),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.lock_clock_outlined,
                          size: 34, color: Hms.ember),
                      const SizedBox(height: 10),
                      Text('Your session expired', style: T.display(22)),
                      const SizedBox(height: 6),
                      Text(
                        phone == null
                            ? 'Sign in again to carry on.'
                            : 'Verify ${formatPhone(phone)} again to carry on. Nothing you were doing is lost.',
                        style: T.body(14.5, color: Hms.slate),
                      ),
                      const SizedBox(height: 16),
                      if (_error != null) AuthErrorBanner(_error!),
                      if (_sent) ...[
                        TextField(
                          controller: _code,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          maxLength: 6,
                          onSubmitted: (_) => _verify(),
                          decoration: const InputDecoration(
                              labelText: '6-digit code', counterText: ''),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (phone != null)
                        HmsButton(
                          _busy
                              ? (_sent ? 'Verifying…' : 'Sending…')
                              : (_sent ? 'Verify and continue' : 'Send code'),
                          height: 52,
                          fontSize: 17,
                          onPressed: _busy ? null : (_sent ? _verify : _send),
                        ),
                      TextButton(
                        onPressed: () => s.signOut(),
                        child: const Text('Sign in with another number'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

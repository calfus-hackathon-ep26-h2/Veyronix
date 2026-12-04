import 'package:flutter/material.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_controller.dart';
import '../../core/validation.dart';
import '../../data/sample_data.dart' show demoEmail, demoPassword;
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../widgets/brand.dart';
import '../../widgets/common.dart';

/// Branded frame shared by the sign-in screens.
class _AuthFrame extends StatelessWidget {
  const _AuthFrame(
      {required this.title,
      required this.subtitle,
      required this.child,
      this.back = false});
  final String title;
  final String subtitle;
  final Widget child;
  final bool back;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hms.ink,
      appBar: back
          ? AppBar(backgroundColor: Hms.ink, foregroundColor: Hms.paper)
          : null,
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

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Hms.additionalBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.error_outline_rounded, color: Hms.additionalFg),
              const SizedBox(width: 10),
              Expanded(
                  child:
                      Text(text, style: T.body(14, color: Hms.additionalFg))),
            ],
          ),
        ),
      );
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    required this.controller,
    required this.label,
    this.validator,
    this.newPassword = false,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final bool newPassword;
  final ValueChanged<String>? onSubmitted;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: _hidden,
        autofillHints: [
          widget.newPassword
              ? AutofillHints.newPassword
              : AutofillHints.password
        ],
        validator: widget.validator,
        onFieldSubmitted: widget.onSubmitted,
        decoration: InputDecoration(
          labelText: widget.label,
          suffixIcon: IconButton(
            tooltip: _hidden ? 'Show password' : 'Hide password',
            icon: Icon(_hidden
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
      );
}

String _friendly(Object e) => e is AuthException
    ? e.message
    : 'Something went wrong. Check your connection and try again.';

// ─── Sign in ──────────────────────────────────────────────────────────────

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  late final _email =
      TextEditingController(text: SessionScope.read(context).lastEmail ?? '');
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SessionScope.read(context).signIn(_email.text, _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthFrame(
      title: 'Sign in',
      subtitle: 'Every promise, every penny, every proof.',
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) _ErrorBanner(_error!),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                validator: Validate.email,
                decoration: const InputDecoration(labelText: 'Work email'),
              ),
              const SizedBox(height: 12),
              _PasswordField(
                controller: _password,
                label: 'Password',
                validator: (v) => Validate.required(v, 'your password'),
                onSubmitted: (_) => _submit(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          ForgotPasswordScreen(email: _email.text))),
                  child: const Text('Forgot password?'),
                ),
              ),
              const SizedBox(height: 6),
              HmsButton(
                _busy ? 'Signing in…' : 'Sign in',
                height: 54,
                fontSize: 17,
                onPressed: _busy ? null : _submit,
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('New here?', style: T.body(14, color: Hms.slate)),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const SignUpScreen())),
                    child: const Text('Create an account'),
                  ),
                ],
              ),
              const Divider(height: 24),
              // Development only: the in-memory identity provider's account.
              Text('Demo account', style: T.eyebrow(color: Hms.slate)),
              const SizedBox(height: 6),
              Text('$demoEmail · $demoPassword',
                  style: T.body(13, color: Hms.slate)),
              TextButton.icon(
                icon: const Icon(Icons.login_rounded, size: 18),
                label: const Text('Fill in demo account'),
                onPressed: () {
                  _email.text = demoEmail;
                  _password.text = demoPassword;
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Sign up ──────────────────────────────────────────────────────────────

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _agreed = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (!_agreed) {
      setState(() => _error = 'Please accept the terms to continue.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SessionScope.read(context).signUp(
          name: _name.text, email: _email.text, password: _password.text);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthFrame(
      back: true,
      title: 'Create your account',
      subtitle: 'Next you will set up or join your organization.',
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) _ErrorBanner(_error!),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                validator: Validate.name,
                decoration: const InputDecoration(labelText: 'Full name'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: Validate.email,
                decoration: const InputDecoration(labelText: 'Work email'),
              ),
              const SizedBox(height: 12),
              _PasswordField(
                controller: _password,
                label: 'Password',
                newPassword: true,
                validator: Validate.newPassword,
              ),
              const SizedBox(height: 4),
              Text(
                  '8+ characters with a capital letter, a number and a symbol.',
                  style: T.body(12, color: Hms.muted)),
              const SizedBox(height: 12),
              _PasswordField(
                controller: _confirm,
                label: 'Confirm password',
                newPassword: true,
                validator: (v) =>
                    v != _password.text ? 'Passwords do not match' : null,
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _agreed,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => setState(() => _agreed = v ?? false),
                title: Text('I agree to the Terms and Privacy Policy',
                    style: T.body(14)),
              ),
              const SizedBox(height: 8),
              HmsButton(
                _busy ? 'Creating account…' : 'Create account',
                height: 54,
                fontSize: 17,
                onPressed: _busy ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Password recovery ────────────────────────────────────────────────────

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});
  final String email;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  bool _busy = false;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await SessionScope.read(context).auth.requestPasswordReset(_email.text);
    } catch (_) {
      // Same outcome either way; never reveal whether the account exists.
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _sent = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthFrame(
      back: true,
      title: 'Reset your password',
      subtitle: 'We will email you a link to choose a new one.',
      child: _sent
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.mark_email_read_outlined,
                    color: Hms.coveredFg, size: 36),
                const SizedBox(height: 10),
                Text('Check your inbox', style: T.display(20)),
                const SizedBox(height: 6),
                Text(
                  'If an account exists for ${_email.text.trim()}, a reset link is on its way. It expires in 30 minutes.',
                  style: T.body(14.5, color: Hms.slate),
                ),
                const SizedBox(height: 16),
                HmsButton('Back to sign in',
                    height: 50,
                    fontSize: 16,
                    kind: BtnKind.ink,
                    onPressed: () => Navigator.pop(context)),
              ],
            )
          : Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    validator: Validate.email,
                    onFieldSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(labelText: 'Work email'),
                  ),
                  const SizedBox(height: 16),
                  HmsButton(
                    _busy ? 'Sending…' : 'Send reset link',
                    height: 54,
                    fontSize: 17,
                    onPressed: _busy ? null : _submit,
                  ),
                ],
              ),
            ),
    );
  }
}

// ─── Onboarding: organization, then optional workspace + teammates ────────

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
    return _AuthFrame(
      title: 'Welcome, ${session.user?.name.split(' ').first ?? ''}',
      subtitle:
          'Set up your organization. Workspaces are shared between organizations, so clients and partners join with their own.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) _ErrorBanner(_error!),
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

// ─── Session expired: sign in again without losing your place ─────────────

class ReauthOverlay extends StatefulWidget {
  const ReauthOverlay({super.key});

  @override
  State<ReauthOverlay> createState() => _ReauthOverlayState();
}

class _ReauthOverlayState extends State<ReauthOverlay> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = SessionScope.read(context);
    if (_busy || _password.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await s.signIn(s.lastEmail ?? '', _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    return Material(
      color: Hms.ink.withValues(alpha: 0.72),
      child: SafeArea(
        child: Center(
          child: Padding(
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
                        'Sign in again as ${s.lastEmail ?? 'before'} to carry on. Nothing you were doing is lost.',
                        style: T.body(14.5, color: Hms.slate),
                      ),
                      const SizedBox(height: 16),
                      if (_error != null) _ErrorBanner(_error!),
                      _PasswordField(
                        controller: _password,
                        label: 'Password',
                        onSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 14),
                      HmsButton(
                        _busy ? 'Signing in…' : 'Continue',
                        height: 52,
                        fontSize: 17,
                        onPressed: _busy ? null : _submit,
                      ),
                      TextButton(
                        onPressed: () => s.signOut(),
                        child: const Text('Sign in as someone else'),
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

/// Phone sign-in flow: welcome → number → 6-digit code → secure sign-in
/// steps → (new accounts) profile setup.
///
/// Layer: presentation / auth. Talks only to [SessionController]; it never
/// sees tokens. Visual reference: the prototype's `welcome`, `phone`, `otp`,
/// `auth-callback` and `profile-setup` screens.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_controller.dart';
import '../../core/validation.dart';
import '../../data/sample_data.dart' show demoPhone;
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../widgets/brand.dart';
import 'auth_widgets.dart';

// ─── Welcome ──────────────────────────────────────────────────────────────

/// First screen when signed out: what the app does, and one way in.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  static const _features = [
    (Icons.back_hand_rounded, 'Hold it before any extra work starts'),
    (Icons.balance_rounded, 'Scope Judge quotes the clause and the price'),
    (Icons.verified_rounded, 'Clients approve from their phone'),
    (Icons.task_rounded, 'Every yes is saved to the Proof Pack'),
  ];

  @override
  Widget build(BuildContext context) {
    return SignInPage(
      showBack: false,
      step: 'Welcome to HoldMyScope',
      title: 'Covered or extra? Know in 2 minutes.',
      action: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SignInAction(
            'Continue with phone number',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PhoneNumberScreen()),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'By continuing you agree to our Terms and Privacy Policy.',
            textAlign: TextAlign.center,
            style: T.body(12.5, color: Hms.mist),
          ),
        ],
      ),
      children: [
        const Row(
          children: [
            HmsLogo(size: 36, onDark: true),
            SizedBox(width: 10),
            Wordmark(size: 20, onDark: true),
          ],
        ),
        const SizedBox(height: 28),
        for (final (icon, text) in _features)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Hms.ink2,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: Hms.orange, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                    child: Text(text, style: T.body(15.5, color: Hms.paper))),
              ],
            ),
          ),
      ],
    );
  }
}

// ─── Step 1: phone number ─────────────────────────────────────────────────

/// Collects the mobile number and asks the provider to text a code.
class PhoneNumberScreen extends StatefulWidget {
  const PhoneNumberScreen({super.key});

  @override
  State<PhoneNumberScreen> createState() => _PhoneNumberScreenState();
}

class _PhoneNumberScreenState extends State<PhoneNumberScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _number;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // After sign-out or expiry the last number is offered again.
    final last = SessionScope.read(context).lastPhone;
    _number = TextEditingController(
        text: last == null ? '' : formatPhone(last).replaceFirst('+91 ', ''));
    _number.addListener(_onChanged);
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  /// Rebuilds so the button enables as soon as the number is complete.
  void _onChanged() => setState(() => _error = null);

  bool get _complete => toE164India(_number.text) != null;

  /// Validates, requests the code and moves to the code screen.
  Future<void> _send() async {
    if (_busy || !_form.currentState!.validate()) return;
    final phone = toE164India(_number.text)!;
    setState(() => _busy = true);
    try {
      await SessionScope.read(context).requestCode(phone);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => OtpScreen(phone: phone)),
      );
    } catch (e) {
      if (mounted) setState(() => _error = friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SignInPage(
      step: 'Sign in · Step 1 of 3',
      title: 'Enter your phone number',
      subtitle:
          "We'll send a 6-digit code by SMS. New and returning users sign in the same way.",
      action: SignInAction(
        'Send code',
        busyLabel: 'Sending…',
        busy: _busy,
        onPressed: _complete ? _send : null,
      ),
      children: [
        if (_error != null) AuthErrorBanner(_error!, onDark: true),
        Form(
          key: _form,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Hms.ink2,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Hms.ink3),
                ),
                alignment: Alignment.center,
                child: Text('IN  +91',
                    style:
                        T.body(16, color: Hms.paper, weight: FontWeight.w600)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _number,
                  autofocus: true,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  textInputAction: TextInputAction.send,
                  onFieldSubmitted: (_) => _send(),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')),
                    LengthLimitingTextInputFormatter(11),
                  ],
                  style: T.body(17, color: Hms.paper, weight: FontWeight.w600),
                  cursorColor: Hms.orange,
                  validator: Validate.mobile,
                  decoration: darkFieldDecoration(hint: '98765 43210'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.shield_outlined, size: 18, color: Hms.mist),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Your number is only used to sign in and to help your team find you.',
                style: T.body(13.5, color: Hms.mist),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(Icons.info_outline_rounded, size: 18, color: Hms.mist),
            const SizedBox(width: 8),
            Text('Prototype:', style: T.body(13.5, color: Hms.mist)),
            DarkLink('use the demo number', onPressed: () {
              _number.text = formatPhone(demoPhone).replaceFirst('+91 ', '');
            }),
          ],
        ),
      ],
    );
  }
}

// ─── Step 2: one-time code ────────────────────────────────────────────────

/// Six code boxes over one hidden field, so paste and SMS autofill work.
class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key, required this.phone, this.resendAfter = 30});

  /// E.164 number the code was sent to.
  final String phone;

  /// Seconds before "Resend code" is offered.
  final int resendAfter;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  static const _length = 6;
  final _code = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  late int _left;
  String? _error;

  @override
  void initState() {
    super.initState();
    _code.addListener(_onCode);
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Counts down to when a new code may be requested.
  void _startTimer() {
    _left = widget.resendAfter;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_left <= 1) t.cancel();
      setState(() => _left = (_left - 1).clamp(0, widget.resendAfter));
    });
  }

  /// Submits automatically when all six digits are in.
  void _onCode() {
    if (_code.text.isEmpty) return setState(() {});
    setState(() => _error = null);
    if (_code.text.length == _length) _verify();
  }

  /// Hands over to the secure sign-in screen, which reports success or the
  /// provider's error. A wrong code comes back here with the message.
  Future<void> _verify() async {
    final code = _code.text;
    _focus.unfocus();
    final error = await Navigator.of(context).push<String>(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (_, __, ___) => SecureSignInScreen(code: code),
        transitionsBuilder: (_, a, __, child) =>
            FadeTransition(opacity: a, child: child),
      ),
    );
    if (!mounted || error == null) return;
    _code.clear(); // Clear first: typing (or clearing) resets the error.
    setState(() => _error = error);
    _focus.requestFocus();
  }

  /// Requests a new code (new PKCE pair) and restarts the countdown.
  Future<void> _resend() async {
    try {
      await SessionScope.read(context).requestCode(widget.phone);
      if (!mounted) return;
      _code.clear();
      _startTimer();
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('A new code is on its way')));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyAuthError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = _code.text;
    return SignInPage(
      step: 'Sign in · Step 2 of 3',
      title: 'Enter the code',
      subtitle: 'Sent to ${formatPhone(widget.phone)}.',
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: DarkLink('Edit number',
              onPressed: () => Navigator.of(context).maybePop()),
        ),
        const SizedBox(height: 8),
        if (_error != null) AuthErrorBanner(_error!, onDark: true),
        // Keyed so the banner appearing above does not recreate the input
        // (which would leave focus on the discarded field).
        Stack(
          key: const ValueKey('otp-boxes'),
          children: [
            // The real input: invisible, but focusable, autofillable and
            // read by screen readers as one field.
            Opacity(
              opacity: 0,
              child: TextField(
                key: const Key('otp-input'),
                controller: _code,
                focusNode: _focus,
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(_length),
                ],
                decoration: const InputDecoration(
                    labelText: '6-digit code', border: InputBorder.none),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _focus.requestFocus(),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < _length; i++)
                      _OtpBox(
                        digit: i < digits.length ? digits[i] : '',
                        active: i == digits.length && _focus.hasFocus,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text("Didn't get it?", style: T.body(14, color: Hms.mist)),
            DarkLink(
              _left > 0
                  ? 'Resend in 0:${_left.toString().padLeft(2, '0')}'
                  : 'Resend code',
              onPressed: _left > 0 ? null : _resend,
            ),
          ],
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(Icons.info_outline_rounded, size: 18, color: Hms.mist),
            const SizedBox(width: 8),
            Text('Prototype:', style: T.body(13.5, color: Hms.mist)),
            DarkLink('Fill the code', onPressed: () {
              _code.text = demoOtp;
            }),
          ],
        ),
      ],
    );
  }
}

/// One digit cell of the code input.
class _OtpBox extends StatelessWidget {
  const _OtpBox({required this.digit, required this.active});
  final String digit;
  final bool active;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 46,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Hms.ink2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? Hms.fog : Hms.ink3,
            width: active ? 1.5 : 1,
          ),
        ),
        child: Text(digit, style: T.display(24, color: Hms.paper)),
      );
}

/// Code every number receives in the demo provider.
const demoOtp = '123456';

// ─── Step 3: secure sign-in (OIDC + PKCE) ─────────────────────────────────

/// Shows each step of the code exchange as it completes, then closes the
/// sign-in flow. Pops with an error message when a step fails.
class SecureSignInScreen extends StatefulWidget {
  const SecureSignInScreen({super.key, required this.code});

  /// The SMS code the user typed.
  final String code;

  @override
  State<SecureSignInScreen> createState() => _SecureSignInScreenState();
}

class _SecureSignInScreenState extends State<SecureSignInScreen> {
  final _done = <SignInStep>{};

  static const _labels = {
    SignInStep.codeVerified: (
      Icons.sms_outlined,
      'Phone code verified by HoldMyScope ID',
      'The provider returned a one-time authorization code',
    ),
    SignInStep.stateChecked: (
      Icons.shield_outlined,
      'State matches',
      'The response belongs to this sign-in (CSRF check)',
    ),
    SignInStep.codeExchanged: (
      Icons.key_rounded,
      'Code exchanged with the PKCE verifier',
      'Only this app holds the verifier, so an intercepted code is useless',
    ),
    SignInStep.tokensStored: (
      Icons.lock_outline_rounded,
      'Tokens saved in secure storage',
      'Keychain / Keystore. Short-lived access token, rotating refresh token',
    ),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  /// Runs the verification and closes the flow when it finishes.
  Future<void> _run() async {
    final session = SessionScope.read(context);
    final nav = Navigator.of(context);
    try {
      await session.verifyCode(widget.code, onStep: (s) {
        if (mounted) setState(() => _done.add(s));
      });
      await Future<void>.delayed(const Duration(milliseconds: 450));
      // The gate underneath now shows profile setup, onboarding or the app.
      nav.popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) nav.pop(friendlyAuthError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SignInPage(
      showBack: false,
      title: 'Signing you in securely',
      children: [
        for (final step in SignInStep.values)
          _StepRow(
            icon: _labels[step]!.$1,
            title: _labels[step]!.$2,
            detail: _labels[step]!.$3,
            done: _done.contains(step),
            current: !_done.contains(step) &&
                (step.index == 0 ||
                    _done.contains(SignInStep.values[step.index - 1])),
          ),
      ],
    );
  }
}

/// One line of the secure sign-in checklist.
class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.done,
    required this.current,
  });
  final IconData icon;
  final String title;
  final String detail;
  final bool done;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final color = done ? Hms.orange : (current ? Hms.fog : Hms.ink3);
    return Semantics(
      label: '$title, ${done ? 'done' : current ? 'in progress' : 'waiting'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: current
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Hms.orange),
                    )
                  : Icon(done ? Icons.check_circle_rounded : icon,
                      color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: T.body(15.5,
                          color: done || current ? Hms.paper : Hms.mist,
                          weight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(detail, style: T.body(13, color: Hms.mist)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── New accounts: profile ────────────────────────────────────────────────

/// Name (and optional job title) for an account created by phone sign-in.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  static const _maxName = 40;
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _title = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    super.dispose();
  }

  /// Saves the profile; the gate then moves on to organization setup.
  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SessionScope.read(context)
          .completeProfile(name: _name.text, title: _title.text);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return SignInPage(
      showBack: false,
      step: 'Step 3 of 3',
      title: 'Set up your profile',
      subtitle: 'People in your contract rooms see this name.',
      action: SignInAction(
        'Continue',
        busyLabel: 'Saving…',
        busy: _busy,
        onPressed: _name.text.trim().length >= 2 ? _save : null,
      ),
      children: [
        if (_error != null) AuthErrorBanner(_error!, onDark: true),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                maxLength: _maxName,
                style: T.body(16, color: Hms.paper),
                cursorColor: Hms.orange,
                validator: Validate.name,
                decoration: darkFieldDecoration(label: 'Your name')
                    .copyWith(counterStyle: T.body(12, color: Hms.mist)),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                autofillHints: const [AutofillHints.jobTitle],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _save(),
                style: T.body(16, color: Hms.paper),
                cursorColor: Hms.orange,
                decoration: darkFieldDecoration(label: 'Job title (optional)'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Signed in as ${formatPhone(session.user?.phone ?? '')}',
            style: T.body(13.5, color: Hms.mist)),
        Align(
          alignment: Alignment.centerLeft,
          child: DarkLink('Use a different number',
              onPressed: _busy ? null : () => session.signOut()),
        ),
      ],
    );
  }
}

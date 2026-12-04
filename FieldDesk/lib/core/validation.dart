/// Form validators. Each returns an error message, or null when valid.
abstract final class Validate {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static String? email(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter your email';
    if (!_email.hasMatch(t))
      return 'Enter a valid email, like name@company.com';
    return null;
  }

  static String? required(String? v, String what) =>
      (v ?? '').trim().isEmpty ? 'Enter $what' : null;

  static String? name(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter your name';
    if (t.length < 2) return 'Name is too short';
    if (t.length > 80) return 'Name is too long';
    return null;
  }

  /// Required Indian mobile number: 10 digits starting 6–9. Spaces, a
  /// leading 0 or +91 are accepted.
  static String? mobile(String? v) {
    final digits = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return 'Enter your mobile number';
    final local = digits.length == 12 && digits.startsWith('91')
        ? digits.substring(2)
        : digits.length == 11 && digits.startsWith('0')
            ? digits.substring(1)
            : digits;
    if (local.length != 10) return 'Mobile numbers have 10 digits';
    if (!RegExp(r'^[6-9]').hasMatch(local)) {
      return 'Mobile numbers start with 6, 7, 8 or 9';
    }
    return null;
  }

  static String? phone(String? v) {
    final t = (v ?? '').replaceAll(RegExp(r'[\s()-]'), '');
    if (t.isEmpty) return null;
    if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(t))
      return 'Enter a valid phone number';
    return null;
  }

  static String? inviteCode(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter the invite code';
    if (!RegExp(r'^[A-Za-z]{2,5}-[0-9]{4}$').hasMatch(t)) {
      return 'Codes look like NW-2417';
    }
    return null;
  }
}

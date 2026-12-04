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

  /// At least 8 characters with a capital letter, a number and a symbol.
  static String? newPassword(String? v) {
    final t = v ?? '';
    if (t.length < 8) return 'Use at least 8 characters';
    if (!RegExp(r'[A-Z]').hasMatch(t)) return 'Add a capital letter';
    if (!RegExp(r'[0-9]').hasMatch(t)) return 'Add a number';
    if (!RegExp(r'[^A-Za-z0-9]').hasMatch(t))
      return 'Add a symbol, like @ or #';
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

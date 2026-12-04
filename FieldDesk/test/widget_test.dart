import 'package:flutter_test/flutter_test.dart';
import 'package:holdmyscope/data/app_state.dart';
import 'package:holdmyscope/models/models.dart';
import 'package:holdmyscope/utils/format.dart';

void main() {
  test('Indian rupee grouping', () {
    expect(inr(136000), '₹ 1,36,000');
    expect(inr(48000), '₹ 48,000');
    expect(inrShort(960000), '₹ 9.6 L');
    expect(inrShort(1200000), '₹ 12 L');
  });

  test('Leakage for Acme = open referrals hold + overdue invoice', () {
    final s = AppState.sample();
    expect(s.leakageFor('acme'), 48000 + 88000);
  });

  test('Scope Judge flags a new blog section as additional', () {
    final s = AppState.sample();
    final r = s.judge('acme', 'Can you just add a small blog section?');
    expect(r.verdict, Verdict.additional);
    expect(r.amount, greaterThan(0));
  });
}

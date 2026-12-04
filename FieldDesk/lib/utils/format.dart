const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Indian grouping: ₹ 1,36,000
String inr(num value) {
  final n = value.round();
  final negative = n < 0;
  var s = n.abs().toString();
  if (s.length > 3) {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    s = '${parts.join(',')},$last3';
  }
  return '${negative ? '-' : ''}₹ $s';
}

/// ₹ 9.6 L for lakhs, otherwise full figure.
String inrShort(num value) {
  if (value.abs() >= 100000) {
    final l = value / 100000;
    var text = l.toStringAsFixed(1);
    if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
    return '₹ $text L';
  }
  return inr(value);
}

String hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String fmtDate(DateTime d) => '${_months[d.month - 1]} ${d.day}';

String fmtMonthYear(DateTime d) => '${_months[d.month - 1]} ${d.year}';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "Today 11:20", "Yesterday", "Nov 28"
String fmtDay(DateTime d, {bool withTime = true}) {
  final now = DateTime.now();
  if (_sameDay(d, now)) return withTime ? 'Today ${hm(d)}' : 'Today';
  if (_sameDay(d, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  if (_sameDay(d, now.add(const Duration(days: 1)))) return 'Tomorrow';
  return fmtDate(d);
}

String fmtHours(double h) =>
    h == h.roundToDouble() ? '${h.round()} h' : '${h.toStringAsFixed(1)} h';

String fmtCountdown(Duration d) {
  if (d.isNegative) return 'Breached';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')} left';
}

String daysAgo(DateTime d) {
  final days = DateTime.now().difference(d).inDays;
  if (days <= 0) return 'today';
  return days == 1 ? '1 day' : '$days days';
}

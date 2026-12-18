/// Indian-style money: 1,23,456.00
String money(int paise, {bool symbol = true, String sym = '₹'}) {
  final neg = paise < 0;
  final p = paise.abs();
  final rupees = (p ~/ 100).toString();
  final ps = (p % 100).toString().padLeft(2, '0');
  var s = rupees;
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
  return '${neg ? '-' : ''}${symbol ? sym : ''}$s.$ps';
}

/// "250" or "250.50" -> paise. Returns null if not a number.
int? parsePaise(String text) {
  final t = text.trim().replaceAll(',', '');
  if (t.isEmpty) return 0;
  final v = double.tryParse(t);
  if (v == null) return null;
  return (v * 100).round();
}

/// Paise -> editable text ("250" or "250.5").
String paiseToInput(int paise) {
  if (paise % 100 == 0) return (paise ~/ 100).toString();
  return (paise / 100).toStringAsFixed(2);
}

String two(int n) => n.toString().padLeft(2, '0');

String fmtDate(DateTime d) => '${two(d.day)}-${two(d.month)}-${d.year}';

String fmtTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${two(h)}:${two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String fmtDateTime(DateTime d) => '${fmtDate(d)} ${fmtTime(d)}';

DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

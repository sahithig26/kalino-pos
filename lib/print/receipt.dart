import '../data/models.dart';
import '../util/format.dart';

/// One printed line of a bill. The same lines feed the thermal printer,
/// the PDF and the on-screen preview, so all three always match.
class RLine {
  final String text;
  final bool center;
  final bool bold;
  final bool big;
  const RLine(this.text, {this.center = false, this.bold = false, this.big = false});
}

int receiptCols(int paper) => paper >= 80 ? 48 : 32;

String _m(int paise) => money(paise, symbol: false);

String _lr(String l, String r, int cols) {
  final space = cols - l.length - r.length;
  if (space >= 1) return l + ' ' * space + r;
  final keep = cols - r.length - 1;
  return '${l.substring(0, keep < 0 ? 0 : keep)} $r';
}

List<String> _wrap(String text, int width) {
  final out = <String>[];
  var line = '';
  for (var word in text.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    while (word.length > width) {
      if (line.isNotEmpty) {
        out.add(line);
        line = '';
      }
      out.add(word.substring(0, width));
      word = word.substring(width);
    }
    if (line.isEmpty) {
      line = word;
    } else if (line.length + 1 + word.length <= width) {
      line = '$line $word';
    } else {
      out.add(line);
      line = word;
    }
  }
  if (line.isNotEmpty) out.add(line);
  return out.isEmpty ? [''] : out;
}

String _pad(String s, int w, {bool right = false}) {
  // Never cut numbers (right-aligned); only cut text.
  if (s.length >= w) return right ? s : s.substring(0, w);
  return right ? s.padLeft(w) : s.padRight(w);
}

List<RLine> receiptLines(Sale sale, Settings st) {
  final cols = receiptCols(st.paper);
  final t = sale.totals;
  final out = <RLine>[];
  final dash = RLine('-' * cols);

  for (final l in _wrap(st.bizName.toUpperCase(), cols ~/ 2)) {
    out.add(RLine(l, center: true, bold: true, big: true));
  }
  if (st.address.trim().isNotEmpty) {
    for (final l in _wrap(st.address, cols)) {
      out.add(RLine(l, center: true));
    }
  }
  if (st.phone.trim().isNotEmpty) out.add(RLine('Ph: ${st.phone}', center: true));
  if (st.gstin.trim().isNotEmpty) out.add(RLine('GSTIN: ${st.gstin}', center: true));
  if (sale.cancelled) out.add(const RLine('*** CANCELLED ***', center: true, bold: true));
  out.add(dash);

  final d = sale.dateTime;
  out.add(RLine(_lr('Bill: ${st.billPrefix}${sale.no}', fmtDate(d), cols)));
  final typeText = sale.orderType == OrderType.dineIn && sale.table.trim().isNotEmpty
      ? 'Dine-in  Table ${sale.table}'
      : sale.orderType.label;
  out.add(RLine(_lr(typeText, fmtTime(d), cols)));
  if (sale.partyName.isNotEmpty) {
    out.add(RLine(_pad('Customer: ${sale.partyName}', cols)));
  }
  out.add(dash);

  if (cols >= 48) {
    final nameW = cols - 25;
    out.add(RLine(
        '${_pad('Item', nameW)} ${_pad('Qty', 4, right: true)} ${_pad('Rate', 9, right: true)} ${_pad('Amount', 9, right: true)}',
        bold: true));
    out.add(dash);
    for (final l in sale.lines) {
      final names = _wrap(l.name, nameW);
      out.add(RLine(
          '${_pad(names.first, nameW)} ${_pad('${l.qty}', 4, right: true)} ${_pad(_m(l.price), 9, right: true)} ${_pad(_m(l.amount), 9, right: true)}'));
      for (final extra in names.skip(1)) {
        out.add(RLine(extra));
      }
    }
  } else {
    out.add(RLine(_lr('Item', 'Amount', cols), bold: true));
    out.add(dash);
    for (final l in sale.lines) {
      for (final n in _wrap(l.name, cols)) {
        out.add(RLine(n));
      }
      out.add(RLine(_lr('  ${l.qty} x ${_m(l.price)}', _m(l.amount), cols)));
    }
  }
  out.add(dash);

  final itemCount = sale.lines.fold<int>(0, (s, l) => s + l.qty);
  out.add(RLine(_lr('Items: $itemCount   Total', _m(t.gross), cols)));
  if (t.discount > 0) out.add(RLine(_lr('Discount', '-${_m(t.discount)}', cols)));
  if (t.tax > 0) {
    final rates = sale.lines.map((l) => l.gst).where((g) => g > 0).toSet();
    final half = rates.length == 1 ? ' @${_halfRate(rates.first)}%' : '';
    out.add(RLine(_lr('Taxable value', _m(t.taxable), cols)));
    out.add(RLine(_lr('CGST$half', _m(t.cgst), cols)));
    out.add(RLine(_lr('SGST$half', _m(t.sgst), cols)));
  }
  if (t.roundOff != 0) out.add(RLine(_lr('Round off', _m(t.roundOff), cols)));
  out.add(RLine('=' * cols));
  out.add(RLine(_lr('GRAND TOTAL', 'Rs ${_m(t.total)}', cols), bold: true));
  out.add(RLine('=' * cols));
  out.add(RLine(_lr('Paid by', sale.mode.label, cols)));
  if (sale.gstInclusive && t.tax > 0) {
    out.add(const RLine('(Prices include GST)', center: true));
  }
  if (sale.note.trim().isNotEmpty) {
    for (final l in _wrap('Note: ${sale.note}', cols)) {
      out.add(RLine(l));
    }
  }
  if (st.footer.trim().isNotEmpty) {
    out.add(const RLine(''));
    for (final l in _wrap(st.footer, cols)) {
      out.add(RLine(l, center: true));
    }
  }
  return out;
}

String _halfRate(int gst) =>
    gst.isEven ? '${gst ~/ 2}' : (gst / 2).toStringAsFixed(1);

/// Plain-text bill for WhatsApp / SMS sharing.
String receiptText(Sale sale, Settings st) =>
    receiptLines(sale, st).map((l) => l.text).join('\n');

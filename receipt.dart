import '../data/models.dart';
import '../util/format.dart';

/// One printed line of a bill. The same lines feed the thermal printer,
/// the PDF and the on-screen preview, so all three always match.
/// A line with [qr] set prints a QR code instead of text.
class RLine {
  final String text;
  final bool center;
  final bool bold;
  final bool big;
  final String? qr;
  const RLine(this.text, {this.center = false, this.bold = false, this.big = false})
      : qr = null;
  const RLine.qrCode(String data)
      : text = '',
        center = true,
        bold = false,
        big = false,
        qr = data;
}

int receiptCols(int paper) => paper >= 80 ? 48 : 32;

String _m(int paise) => money(paise, symbol: false);

String _lr(String l, String r, int cols) {
  final space = cols - l.length - r.length;
  if (space >= 1) return l + ' ' * space + r;
  final keep = cols - r.length - 1;
  return '${l.substring(0, keep < 0 ? 0 : (keep > l.length ? l.length : keep))} $r';
}

List<String> wrapText(String text, int width) {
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

String voucherNo(Sale v, Settings st) => v.kind == VKind.sale
    ? '${st.billPrefix}${v.dev}${v.no}'
    : '${v.kind.short}-${v.dev}${v.no}';

/// UPI payment link for the QR code on bills.
String upiLink(Settings st, int amountPaise, String billNo) {
  final q = <String, String>{
    'pa': st.upiId.trim(),
    'pn': st.bizName,
    'am': (amountPaise / 100).toStringAsFixed(2),
    'cu': 'INR',
    'tn': 'Bill $billNo',
  };
  return 'upi://pay?${q.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
}

List<RLine> _header(Settings st, int cols) {
  final out = <RLine>[];
  for (final l in wrapText(st.bizName.toUpperCase(), cols ~/ 2)) {
    out.add(RLine(l, center: true, bold: true, big: true));
  }
  if (st.address.trim().isNotEmpty) {
    for (final l in wrapText(st.address, cols)) {
      out.add(RLine(l, center: true));
    }
  }
  if (st.phone.trim().isNotEmpty) out.add(RLine('Ph: ${st.phone}', center: true));
  if (st.gstin.trim().isNotEmpty) out.add(RLine('GSTIN: ${st.gstin}', center: true));
  return out;
}

List<RLine> receiptLines(Sale sale, Settings st) {
  final cols = receiptCols(st.paper);
  final t = sale.totals;
  final out = <RLine>[];
  final dash = RLine('-' * cols);

  if (sale.kind == VKind.purchase) {
    out.add(RLine(st.bizName.toUpperCase(), center: true, bold: true));
  } else {
    out.addAll(_header(st, cols));
  }
  out.add(RLine(
      sale.kind == VKind.sale && st.gstin.trim().isEmpty ? 'BILL' : sale.kind.title,
      center: true,
      bold: true));
  if (sale.cancelled) out.add(const RLine('*** CANCELLED ***', center: true, bold: true));
  out.add(dash);

  final d = sale.dateTime;
  out.add(RLine(_lr('${sale.kind.short}: ${voucherNo(sale, st)}', fmtDate(d), cols)));
  if (sale.kind == VKind.purchase) {
    out.add(RLine(_lr(sale.refNo.isEmpty ? '' : 'Ref: ${sale.refNo}', fmtTime(d), cols)));
    if (sale.partyName.isNotEmpty) out.add(RLine(_pad('Supplier: ${sale.partyName}', cols)));
  } else {
    final typeText = sale.orderType == OrderType.dineIn && sale.table.trim().isNotEmpty
        ? 'Dine-in  Table ${sale.table}'
        : sale.orderType.label;
    out.add(RLine(_lr(typeText, fmtTime(d), cols)));
    if (sale.partyName.isNotEmpty) out.add(RLine(_pad('Customer: ${sale.partyName}', cols)));
  }
  out.add(dash);

  if (cols >= 48) {
    final nameW = cols - 25;
    out.add(RLine(
        '${_pad('Item', nameW)} ${_pad('Qty', 4, right: true)} ${_pad('Rate', 9, right: true)} ${_pad('Amount', 9, right: true)}',
        bold: true));
    out.add(dash);
    for (final l in sale.lines) {
      final names = wrapText(l.name, nameW);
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
      for (final n in wrapText(l.name, cols)) {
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
  if (sale.kind == VKind.sale || sale.kind == VKind.purchase) {
    final payTitle = sale.kind == VKind.purchase ? 'Paid by' : 'Payment';
    if (sale.payLabel.length + payTitle.length + 1 <= cols) {
      out.add(RLine(_lr(payTitle, sale.payLabel, cols)));
    } else {
      out.add(RLine('$payTitle:'));
      for (final w in wrapText(sale.payLabel, cols)) {
        out.add(RLine(w));
      }
    }
  }
  if (sale.gstInclusive && t.tax > 0) {
    out.add(const RLine('(Prices include GST)', center: true));
  }
  if (sale.note.trim().isNotEmpty) {
    for (final l in wrapText('Note: ${sale.note}', cols)) {
      out.add(RLine(l));
    }
  }
  final showQr = st.upiQrOnBill &&
      st.upiId.trim().isNotEmpty &&
      !sale.cancelled &&
      (sale.kind == VKind.sale || sale.kind == VKind.estimate || sale.kind == VKind.order) &&
      t.total > 0;
  if (showQr) {
    out.add(const RLine(''));
    out.add(const RLine('Scan to pay with any UPI app', center: true));
    out.add(RLine.qrCode(upiLink(st, t.total, voucherNo(sale, st))));
    out.add(RLine(st.upiId.trim(), center: true));
  }
  if (sale.kind != VKind.purchase && st.footer.trim().isNotEmpty) {
    out.add(const RLine(''));
    for (final l in wrapText(st.footer, cols)) {
      out.add(RLine(l, center: true));
    }
  }
  return out;
}

/// Kitchen ticket: big item names and quantities, no prices.
List<RLine> kotLines(Kot kot, Settings st) {
  final cols = receiptCols(st.paper);
  final out = <RLine>[
    RLine('KOT #${kot.no}', center: true, bold: true, big: true),
    RLine(kot.label, center: true, bold: true, big: true),
    RLine(fmtDateTime(kot.dateTime), center: true),
    RLine('-' * cols),
  ];
  for (final l in kot.lines) {
    final names = wrapText(l.name, cols ~/ 2 - 5);
    out.add(RLine('${'${l.qty}'.padLeft(2)} x ${names.first}', bold: true, big: true));
    for (final extra in names.skip(1)) {
      out.add(RLine('     $extra', bold: true, big: true));
    }
  }
  out.add(RLine('-' * cols));
  final count = kot.lines.fold<int>(0, (s, l) => s + l.qty);
  out.add(RLine('Total items: $count', bold: true));
  if (kot.note.trim().isNotEmpty) {
    for (final l in wrapText('Note: ${kot.note}', cols)) {
      out.add(RLine(l, bold: true));
    }
  }
  return out;
}

String _halfRate(int gst) =>
    gst.isEven ? '${gst ~/ 2}' : (gst / 2).toStringAsFixed(1);

/// Plain-text bill for WhatsApp sharing.
String receiptText(Sale sale, Settings st) => receiptLines(sale, st)
    .where((l) => l.qr == null)
    .map((l) => l.text)
    .join('\n');

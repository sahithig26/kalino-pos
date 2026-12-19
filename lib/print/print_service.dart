import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../data/models.dart';
import 'bt_printer.dart';
import 'escpos.dart';
import 'receipt.dart';
import 'receipt_pdf.dart';

class PrintService {
  /// Android with a saved printer: prints straight to the Bluetooth printer.
  /// Otherwise (web, PC, or printer not reachable): opens the print dialog.
  static Future<void> printLines(
      BuildContext context, List<RLine> lines, Settings st, String name) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (BtPrinter.supported && st.printerMac.isNotEmpty) {
      final err = await BtPrinter.ensureReady();
      if (err == null) {
        try {
          final ok = await BtPrinter.printBytes(st.printerMac, escPosBytes(lines));
          if (ok) {
            messenger?.showSnackBar(
                SnackBar(content: Text('$name sent to ${st.printerName}')));
            return;
          }
        } catch (_) {}
        messenger?.showSnackBar(const SnackBar(
            content: Text('Printer not reachable. Opening print screen instead.')));
      } else {
        messenger?.showSnackBar(SnackBar(content: Text(err)));
      }
    }
    final bytes = await receiptPdf(lines, st.paper);
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
  }

  static Future<void> printSale(BuildContext context, Sale sale, Settings st) =>
      printLines(context, receiptLines(sale, st), st,
          '${sale.kind.short} ${voucherNo(sale, st)}');

  static Future<void> printKot(BuildContext context, Kot kot, Settings st) =>
      printLines(context, kotLines(kot, st), st, 'KOT ${kot.no}');

  /// Share the bill as a PDF (WhatsApp, email...). On web it downloads.
  static Future<void> sharePdf(Sale sale, Settings st) async {
    final bytes = await receiptPdf(receiptLines(sale, st), st.paper);
    await Printing.sharePdf(
        bytes: bytes, filename: '${sale.kind.short}-${voucherNo(sale, st)}.pdf');
  }

  static Future<String?> testPrint(Settings st) async {
    final err = await BtPrinter.ensureReady();
    if (err != null) return err;
    final cols = receiptCols(st.paper);
    final lines = [
      RLine(st.bizName, center: true, bold: true, big: true),
      const RLine('Printer test OK', center: true),
      RLine('-' * cols),
      RLine('Paper: ${st.paper} mm, $cols characters', center: true),
      if (st.upiId.trim().isNotEmpty) ...[
        const RLine('UPI QR test:', center: true),
        RLine.qrCode('upi://pay?pa=${st.upiId.trim()}'),
      ],
    ];
    final ok = await BtPrinter.printBytes(st.printerMac, escPosBytes(lines));
    return ok ? null : 'Could not print. Is the printer on and paired?';
  }
}

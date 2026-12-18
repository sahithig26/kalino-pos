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
  static Future<void> printSale(BuildContext context, Sale sale, Settings st) async {
    final lines = receiptLines(sale, st);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (BtPrinter.supported && st.printerMac.isNotEmpty) {
      final err = await BtPrinter.ensureReady();
      if (err == null) {
        try {
          final ok = await BtPrinter.printBytes(st.printerMac, escPosBytes(lines));
          if (ok) {
            messenger?.showSnackBar(
                SnackBar(content: Text('Bill ${sale.no} sent to ${st.printerName}')));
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
    await Printing.layoutPdf(
        onLayout: (_) async => bytes, name: 'Bill-${st.billPrefix}${sale.no}');
  }

  /// Share the bill as a PDF (WhatsApp, email...). On web it downloads.
  static Future<void> sharePdf(Sale sale, Settings st) async {
    final bytes = await receiptPdf(receiptLines(sale, st), st.paper);
    await Printing.sharePdf(
        bytes: bytes, filename: 'Bill-${st.billPrefix}${sale.no}.pdf');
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
    ];
    final ok = await BtPrinter.printBytes(st.printerMac, escPosBytes(lines));
    return ok ? null : 'Could not print. Is the printer on and paired?';
  }
}

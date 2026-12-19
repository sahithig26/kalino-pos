import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'receipt.dart';

/// Builds a thermal-roll sized PDF from the bill lines.
/// Used for printing on web / PC printers and for sharing the bill.
Future<Uint8List> receiptPdf(List<RLine> lines, int paper) async {
  const mm = PdfPageFormat.mm;
  final width = (paper >= 80 ? 80 : 58) * mm;
  const margin = 3 * mm;
  final cols = receiptCols(paper);
  // Courier characters are 0.6 x font size wide.
  final fontSize = (width - 2 * margin) / (cols * 0.6);

  final regular = pw.Font.courier();
  final bold = pw.Font.courierBold();

  final doc = pw.Document();
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat(width, double.infinity, marginAll: margin),
    build: (ctx) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        for (final l in lines)
          if (l.qr != null)
            pw.Center(
              child: pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: l.qr!,
                  width: 32 * mm,
                  height: 32 * mm,
                ),
              ),
            )
          else
            pw.Text(
              l.text,
              textAlign: l.center ? pw.TextAlign.center : pw.TextAlign.left,
              style: pw.TextStyle(
                font: l.bold || l.big ? bold : regular,
                fontSize: l.big ? fontSize * 1.6 : fontSize,
                lineSpacing: 1,
              ),
            ),
      ],
    ),
  ));
  return doc.save();
}

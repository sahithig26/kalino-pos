import 'package:flutter_test/flutter_test.dart';
import 'package:kalino_pos/data/models.dart';
import 'package:kalino_pos/print/receipt.dart';
import 'package:kalino_pos/util/format.dart';

void main() {
  test('Indian money format', () {
    expect(money(12345678), '₹1,23,456.78');
    expect(money(25000), '₹250.00');
    expect(parsePaise('250.5'), 25050);
  });

  test('GST inclusive totals round to rupee', () {
    final lines = [SaleLine(itemId: 'a', name: 'Biryani', qty: 2, price: 25000, gst: 5)];
    final t = computeTotals(lines, true, 0);
    expect(t.gross, 50000);
    expect(t.total, 50000);
    expect(t.taxable + t.tax + t.roundOff, 50000);
  });

  test('GST exclusive adds tax and discount reduces taxable value', () {
    final lines = [SaleLine(itemId: 'a', name: 'Biryani', qty: 1, price: 20000, gst: 5)];
    final t = computeTotals(lines, false, 2000);
    expect(t.taxable, 18000);
    expect(t.tax, 900);
    expect(t.total, 18900);
  });

  test('Receipt lines fit paper width', () {
    final sale = Sale(
      id: 'x',
      no: 7,
      date: DateTime(2026, 12, 19, 13, 5).millisecondsSinceEpoch,
      lines: [
        SaleLine(itemId: 'a', name: 'Chicken Dum Biryani Family Pack Special', qty: 3, price: 45000, gst: 5),
      ],
      gstInclusive: true,
      table: '4',
    );
    for (final paper in [58, 80]) {
      final st = Settings(paper: paper, address: 'Main Road, Hyderabad', gstin: '36ABCDE1234F1Z5');
      final cols = receiptCols(paper);
      for (final l in receiptLines(sale, st)) {
        final limit = l.big ? cols ~/ 2 : cols;
        expect(l.text.length <= limit, true, reason: '"${l.text}" > $limit');
      }
    }
  });
}

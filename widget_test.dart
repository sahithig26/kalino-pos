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

  test('KOT lines fit paper width', () {
    final kot = Kot(
      id: 'k',
      no: 3,
      date: DateTime(2026, 12, 19, 13, 5).millisecondsSinceEpoch,
      label: 'Table 12',
      lines: [SaleLine(itemId: 'a', name: 'Chicken Dum Biryani Family Pack', qty: 2, price: 100, gst: 5)],
      note: 'Less spicy please',
    );
    for (final paper in [58, 80]) {
      final st = Settings(paper: paper);
      final cols = receiptCols(paper);
      for (final l in kotLines(kot, st)) {
        final limit = l.big ? cols ~/ 2 : cols;
        expect(l.text.length <= limit, true, reason: '"${l.text}" > $limit');
      }
    }
  });

  test('Party balance maths: purchases and payments', () {
    final s = Sale(id: 'p', kind: VKind.purchase, no: 1, date: 0, lines: [
      SaleLine(itemId: 'a', name: 'Rice', qty: 10, price: 5000, gst: 0)
    ], gstInclusive: true, mode: PayMode.credit);
    expect(s.due, 50000);
    expect(s.counts, true);
    final est = Sale(id: 'e', kind: VKind.estimate, no: 1, date: 0, lines: s.lines, gstInclusive: true, mode: PayMode.credit);
    expect(est.due, 0);
  });

  test('UPI QR line on bill when UPI ID set', () {
    final sale = Sale(id: 'x', no: 9, date: 0, lines: [
      SaleLine(itemId: 'a', name: 'Biryani', qty: 1, price: 25000, gst: 5)
    ], gstInclusive: true);
    final st = Settings(upiId: 'kalino@okaxis');
    final lines = receiptLines(sale, st);
    expect(lines.any((l) => l.qr != null && l.qr!.contains('pa=kalino%40okaxis')), true);
  });

  test('strict sync setting survives save and sync', () {
    final s = Settings(strictSync: true);
    expect(Settings.fromMap(s.toMap()).strictSync, true);
    expect(Settings.fromMap(<String, Object?>{}).strictSync, false);
    expect(s.copy().strictSync, true);
  });

  test('UPI + cash split and due', () {
    final line = SaleLine(itemId: 'a', name: 'Biryani', qty: 1, price: 50000, gst: 0);
    Sale bill({int? upi, int? cash, PayMode mode = PayMode.upi}) => Sale(
        id: 'x', no: 1, date: 0, lines: [line], gstInclusive: true,
        mode: mode, upiAmt: upi, cashAmt: cash);
    final split = bill(upi: 30000, cash: 20000);
    expect(split.totals.total, 50000);
    expect(split.upiPart, 30000);
    expect(split.cashPart, 20000);
    expect(split.due, 0);
    expect(split.payLabel, 'P.P 300 + Cash 200');
    final part = bill(upi: 10000, cash: 0, mode: PayMode.upi);
    expect(part.due, 40000);
    // Older bills (no split saved) are fully paid in their mode.
    expect(bill(mode: PayMode.cash).cashPart, 50000);
    expect(bill(mode: PayMode.credit).due, 50000);
    // One-tap change on the dashboard.
    final toCash = split.withMode(PayMode.cash);
    expect(toCash.cashPart, 50000);
    expect(toCash.upiPart, 0);
  });

  test('new fields survive save and sync', () {
    final item = Item(id: 'b', name: 'Family Biryani', price: 60000, biryaniCount: 4);
    expect(Item.fromMap(item.toMap()).biryaniCount, 4);
    expect(Item.fromMap({'id': 'x', 'name': 'Coke'}).biryaniCount, 0);
    final swiggy = Party(id: 'p', name: 'Swiggy', online: true);
    expect(Party.fromMap(swiggy.toMap()).online, true);
    final kot = Kot(id: 'k', no: 1, date: 0, label: 'Table 1', lines: const [], doneAt: 5);
    expect(Kot.fromMap(kot.toMap()).done, true);
    final s = Settings(tableOrder: ['3', '1'], biryaniIn: {'2026-12-26': 60});
    final back = Settings.fromMap(s.toMap());
    expect(back.tableOrder, ['3', '1']);
    expect(back.biryaniIn['2026-12-26'], 60);
    expect(s.copy().biryaniIn['2026-12-26'], 60);
  });

  test('no GST text on any bill', () {
    final sale = Sale(id: 'x', no: 1, date: 0, lines: [
      SaleLine(itemId: 'a', name: 'Biryani', qty: 2, price: 25000, gst: 5)
    ], gstInclusive: true);
    final text = receiptText(sale, Settings(gstin: '36ABCDE1234F1Z5'));
    expect(text.contains('GST'), false);
    expect(text.contains('Taxable'), false);
    expect(text.contains('500.00'), true);
  });

  test('KOT note prints on the KOT', () {
    final kot = Kot(id: 'k', no: 1, date: 0, label: 'TABLE 1', lines: const [], note: 'Medium spicy');
    expect(kotLines(kot, Settings()).any((l) => l.text.contains('Medium spicy')), true);
  });

  test('links and notes survive save and sync', () {
    final sale = Sale(id: 'x', no: 1, date: 0, lines: const [], gstInclusive: true, kotIds: ['k1']);
    expect(Sale.fromMap(sale.toMap()).kotIds, ['k1']);
    final t = TableOrder(id: 't', table: 'p', startedAt: 0, kotIds: ['k1', 'k2']);
    expect(TableOrder.fromMap(t.toMap()).kotIds, ['k1', 'k2']);
    expect(Settings(kotNotes: ['No onion']).copy().kotNotes, ['No onion']);
    // Data saved by older versions has none of these.
    expect(Settings.fromMap(<String, Object?>{}).kotNotes, isEmpty);
  });

  test('deleting a bill finds its own KOTs only', () {
    Kot kot(String id, int date, [String label = 'TABLE 1']) =>
        Kot(id: id, no: 1, date: date, label: label, lines: const []);
    Sale bill(String id, int date, [List<String>? kots]) => Sale(
        id: id, no: 1, date: date, partyName: 'TABLE 1', lines: const [],
        gstInclusive: true, kotIds: kots);
    List<String> ids(List<Kot> l) => l.map((k) => k.id).toList();
    const m = 60000;

    // Linked KOTs; one is shared with a split bill, so it stays.
    final a = bill('a', 10 * m, ['k1', 'k2']);
    final b = bill('b', 11 * m, ['k2']);
    final kots = [kot('k1', 1 * m), kot('k2', 2 * m), kot('k3', 3 * m)];
    expect(ids(kotsOfBill(a, kots, [a, b], const [])), ['k1']);

    // Older bills without links: by table name, after that table's previous bill.
    final old1 = bill('o1', 100 * m), old2 = bill('o2', 200 * m);
    final oldKots = [
      kot('x1', 90 * m),
      kot('x2', 150 * m),
      kot('x3', 200 * m),
      kot('x4', 210 * m),
      kot('x5', 150 * m, 'TABLE 2'),
    ];
    expect(ids(kotsOfBill(old2, oldKots, [old1, old2], const [])), ['x2', 'x3']);
  });

  test('table names', () {
    expect(tableText('3'), 'Table 3');
    expect(tableText('TABLE 1-B'), 'TABLE 1-B');
  });

  test('Zomato and Swiggy are told apart by name', () {
    expect(isZomatoName('ZOMATO'), true);
    expect(isZomatoName('Swiggy'), false);
    expect(isDeliveryAppName('Swiggy'), true);
    expect(isDeliveryAppName('Zomato Kalino'), true);
    expect(isDeliveryAppName('Table 1'), false);
  });

  test('rearranging keeps every item and only moves the visible ones', () {
    expect(orderKeys(['a', 'b', 'c'], ['c', 'gone', 'a']), ['c', 'a', 'b']);
    expect(orderKeys(['a', 'b'], const []), ['a', 'b']);
    // Only b and d are visible (filtered) and were swapped.
    expect(mergeOrder(['a', 'b', 'c', 'd'], ['d', 'b']), ['a', 'd', 'c', 'b']);
    expect(mergeOrder(['a', 'b', 'c'], ['c', 'a', 'b']), ['c', 'a', 'b']);
    final s = Settings(catOrder: ['x'], cardOrder: ['kot']).copy();
    expect(s.catOrder, ['x']);
    expect(s.cardOrder, ['kot']);
  });

  test('dropping one item on another takes its place', () {
    expect(moveOnto(['a', 'b', 'c', 'd'], 'a', 'c'), ['b', 'c', 'a', 'd']);
    expect(moveOnto(['a', 'b', 'c', 'd'], 'd', 'b'), ['a', 'd', 'b', 'c']);
    expect(moveOnto(['a', 'b'], 'x', 'b'), ['a', 'b']);
    expect(Settings(noteOrder: ['Less spicy']).copy().noteOrder, ['Less spicy']);
  });

  test('an empty split part is remembered', () {
    final t = TableOrder(id: 't', table: 'TABLE 1-B', startedAt: 0, partyId: 'p', part: true);
    final back = TableOrder.fromMap(t.toMap());
    expect(back.part, true);
    expect(back.partyId, 'p');
    expect(TableOrder.fromMap({'id': 'x', 'table': 'p'}).part, false);
  });

  test('the bin remembers who deleted', () {
    final e = BinEntry(
        id: 'a', col: 'sales', label: 'Sale #1', deletedAt: 0, who: 'Ravi (r@x.in)', data: const {});
    expect(BinEntry.fromMap(e.toMap()).who, 'Ravi (r@x.in)');
    expect(BinEntry.fromMap({'id': 'b'}).who, '');
    expect(loginLabel('Ravi', 'r@x.in'), 'Ravi (r@x.in)');
    expect(loginLabel('r@x.in', 'r@x.in'), 'r@x.in');
  });
}

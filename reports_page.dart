import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/receipt.dart';
import '../util/file_save.dart';
import '../util/format.dart';
import 'reports_home.dart' show ReportSyncCheck;
import 'shell.dart';
import 'widgets.dart';

/// Everything the reports screen shows, computed for one date range.
class ReportData {
  final DateSpan span;
  final List<Sale> sales;
  final List<Sale> purchases;
  final List<Expense> expenses;
  final List<Payment> moneyIn;
  final List<Payment> moneyOut;

  ReportData(AppStore s, this.span)
      : sales = s.vouchers
            .where((v) => v.kind == VKind.sale && v.counts && span.has(v.dateTime))
            .toList(),
        purchases = s.vouchers
            .where((v) => v.kind == VKind.purchase && v.counts && span.has(v.dateTime))
            .toList(),
        expenses = s.expenses.where((e) => span.has(e.dateTime)).toList(),
        moneyIn = s.payments
            .where((p) => p.dir == PayDir.moneyIn && span.has(p.dateTime))
            .toList(),
        moneyOut = s.payments
            .where((p) => p.dir == PayDir.moneyOut && span.has(p.dateTime))
            .toList();

  int _sum(Iterable<Sale> l) => l.fold(0, (a, v) => a + v.totals.total);

  int get salesTotal => _sum(sales);
  int get salesTaxable => sales.fold(0, (a, v) => a + v.totals.taxable);
  int get salesTax => sales.fold(0, (a, v) => a + v.totals.tax);
  int get salesDiscount => sales.fold(0, (a, v) => a + v.totals.discount);
  int get purchaseTotal => _sum(purchases);
  int get purchaseTaxable => purchases.fold(0, (a, v) => a + v.totals.taxable);
  int get purchaseTax => purchases.fold(0, (a, v) => a + v.totals.tax);
  int get expenseTotal => expenses.fold(0, (a, e) => a + e.amount);
  int get inTotal => moneyIn.fold(0, (a, p) => a + p.amount);
  int get outTotal => moneyOut.fold(0, (a, p) => a + p.amount);
  int get profit => salesTaxable - purchaseTaxable - expenseTotal;

  /// Sales money by how it was paid: Cash, UPI, Due (unpaid).
  Map<String, int> get byMode => {
        'Cash': sales.fold(0, (a, v) => a + v.cashPart),
        'UPI': sales.fold(0, (a, v) => a + v.upiPart),
        'Due (not paid)': sales.fold(0, (a, v) => a + v.due),
      };

  /// Cash actually in hand: cash sales + cash money-in - cash purchases - cash expenses - cash money-out.
  int get cashFlow {
    int c(Iterable<Sale> l) => l.fold(0, (a, v) => a + v.cashPart);
    int p(Iterable<Payment> l) =>
        l.where((x) => x.mode == PayMode.cash).fold(0, (a, x) => a + x.amount);
    final e = expenses.where((x) => x.mode == PayMode.cash).fold(0, (a, x) => a + x.amount);
    return c(sales) + p(moneyIn) - c(purchases) - p(moneyOut) - e;
  }

  /// item name -> [qty, amount]
  List<MapEntry<String, List<int>>> get itemSales {
    final m = <String, List<int>>{};
    for (final v in sales) {
      for (final l in v.lines) {
        final e = m.putIfAbsent(l.name, () => [0, 0]);
        e[0] += l.qty;
        e[1] += l.amount;
      }
    }
    return m.entries.toList()..sort((a, b) => b.value[1].compareTo(a.value[1]));
  }

  /// yyyy-mm-dd -> [bills, total]
  List<MapEntry<DateTime, List<int>>> get daySales {
    final m = <DateTime, List<int>>{};
    for (final v in sales) {
      final e = m.putIfAbsent(startOfDay(v.dateTime), () => [0, 0]);
      e[0] += 1;
      e[1] += v.totals.total;
    }
    return m.entries.toList()..sort((a, b) => b.key.compareTo(a.key));
  }

  Map<String, int> get expenseByCat {
    final m = <String, int>{};
    for (final e in expenses) {
      m[e.category] = (m[e.category] ?? 0) + e.amount;
    }
    return m;
  }

  /// rate -> [taxable, tax]
  Map<int, List<int>> gst(List<Sale> list) {
    final m = <int, List<int>>{};
    for (final v in list) {
      gstByRate(v.lines, v.gstInclusive, v.discount).forEach((rate, x) {
        final e = m.putIfAbsent(rate, () => [0, 0]);
        e[0] += x[0];
        e[1] += x[1];
      });
    }
    return m;
  }
}

/// 1.1 Business Report: the full summary with GST, P&L and exports.
class BusinessReportPage extends StatefulWidget {
  const BusinessReportPage({super.key});
  @override
  State<BusinessReportPage> createState() => _BusinessReportPageState();
}

class _BusinessReportPageState extends State<BusinessReportPage> {
  Range _range = Range.month;
  DateTimeRange? _custom;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = spanFor(_range, custom: _custom);
    final r = ReportData(store, span);
    final wide = MediaQuery.sizeOf(context).width >= 700;

    var receivable = 0, payable = 0;
    for (final p in store.parties) {
      final b = store.partyBalance(p.id);
      if (b > 0) receivable += b;
      if (b < 0) payable -= b;
    }

    Widget section(String title, List<Widget> children) => Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              ...children,
            ]),
          ),
        );
    Widget row(String l, String v, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(l)),
            Text(v,
                style: TextStyle(
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color)),
          ]),
        );

    final gstOut = r.gst(r.sales);
    final gstIn = r.gst(r.purchases);
    final rates = {...gstOut.keys, ...gstIn.keys}.toList()..sort();
    final items = r.itemSales;
    final days = r.daySales;
    final exp = r.expenseByCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final low = store.lowStockItems;

    return AppPage(
      title: 'Business Report',
      actions: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.download),
          tooltip: 'Export',
          onSelected: (x) => _export(x, r, store),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'pdf', child: Text('Report as PDF')),
            PopupMenuItem(value: 'sales', child: Text('Sales register (Excel CSV)')),
            PopupMenuItem(value: 'items', child: Text('Item-wise sales (Excel CSV)')),
            PopupMenuItem(value: 'gst', child: Text('GST summary (Excel CSV)')),
            PopupMenuItem(value: 'expenses', child: Text('Expenses (Excel CSV)')),
          ],
        ),
      ],
      body: MaxWidth(
        width: 1000,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          const ReportSyncCheck(),
          RangeBar(
            value: _range,
            custom: _custom,
            options: const [
              Range.today,
              Range.yesterday,
              Range.week,
              Range.month,
              Range.lastMonth,
              Range.all,
              Range.custom,
            ],
            onChanged: (x, c) => setState(() {
              _range = x;
              _custom = c;
            }),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(span.label, style: const TextStyle(color: Colors.grey)),
          ),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: wide ? 4 : 2,
            childAspectRatio: 1.9,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            children: [
              StatCard('Sales', money(r.salesTotal), sub: '${r.sales.length} bills'),
              StatCard('Purchases', money(r.purchaseTotal), sub: '${r.purchases.length} bills'),
              StatCard('Expenses', money(r.expenseTotal), color: Colors.red.shade700),
              StatCard('Approx. profit', money(r.profit),
                  color: r.profit >= 0 ? Colors.green.shade700 : Colors.red.shade700,
                  sub: 'before GST'),
              StatCard('Money in', money(r.inTotal), color: Colors.green.shade700),
              StatCard('Money out', money(r.outTotal), color: Colors.red.shade700),
              StatCard('Cash in hand (period)', money(r.cashFlow)),
              StatCard('To receive (all)', money(receivable),
                  sub: 'to pay ${money(payable)}'),
            ],
          ),
          const SizedBox(height: 12),
          section('Sales summary', [
            row('Bills', '${r.sales.length}'),
            row('Items total (before discount)',
                money(r.sales.fold(0, (a, v) => a + v.totals.gross))),
            row('Discount given', money(r.salesDiscount)),
            row('Taxable value', money(r.salesTaxable)),
            row('GST collected', money(r.salesTax)),
            row('Net sales', money(r.salesTotal), bold: true),
            row('Average bill',
                r.sales.isEmpty ? '-' : money(r.salesTotal ~/ r.sales.length)),
            const Divider(),
            for (final e in r.byMode.entries) row(e.key, money(e.value)),
          ]),
          section('Profit & loss (approx.)', [
            row('Sales (taxable value)', money(r.salesTaxable)),
            row('Purchases (taxable value)', '-${money(r.purchaseTaxable)}'),
            row('Expenses', '-${money(r.expenseTotal)}'),
            const Divider(),
            row('Profit', money(r.profit),
                bold: true, color: r.profit >= 0 ? Colors.green.shade700 : Colors.red.shade700),
            const Text(
                'Simple estimate: does not count opening/closing stock. Ask your CA for final accounts.',
                style: TextStyle(fontSize: 11, color: Colors.grey)),
          ]),
          section('GST summary (for your CA)', [
            if (rates.isEmpty) const Text('No GST in this period'),
            for (final rate in rates) ...[
              Text('GST $rate%', style: const TextStyle(fontWeight: FontWeight.w600)),
              row('  Sales taxable / GST',
                  '${money(gstOut[rate]?[0] ?? 0)} / ${money(gstOut[rate]?[1] ?? 0)}'),
              row('  Purchase taxable / GST',
                  '${money(gstIn[rate]?[0] ?? 0)} / ${money(gstIn[rate]?[1] ?? 0)}'),
            ],
            const Divider(),
            row('Output GST (sales)', money(r.salesTax)),
            row('  CGST / SGST', '${money(r.salesTax ~/ 2)} / ${money(r.salesTax - r.salesTax ~/ 2)}'),
            row('Input GST (purchases)', money(r.purchaseTax)),
            row('Difference', money(r.salesTax - r.purchaseTax), bold: true),
            const Text(
                'Restaurants on 5% GST usually cannot claim input credit. Confirm with your CA.',
                style: TextStyle(fontSize: 11, color: Colors.grey)),
          ]),
          section('Top items', [
            if (items.isEmpty) const Text('No sales in this period'),
            for (final e in items.take(15))
              row('${e.key}  ×${e.value[0]}', money(e.value[1])),
            if (items.length > 15)
              Text('+ ${items.length - 15} more (export Item-wise sales for all)',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ]),
          section('Day-wise sales', [
            if (days.isEmpty) const Text('No sales in this period'),
            for (final e in days.take(31))
              row('${fmtDate(e.key)}  (${e.value[0]} bills)', money(e.value[1])),
          ]),
          section('Expenses by category', [
            if (exp.isEmpty) const Text('No expenses in this period'),
            for (final e in exp) row(e.key, money(e.value)),
          ]),
          section('Low stock', [
            if (low.isEmpty)
              const Text('Nothing low. (Turn on "Track stock" for items in Item List.)'),
            for (final i in low)
              row(i.name, '${store.stockOf(i.id)} left', color: Colors.red.shade700),
          ]),
          const SizedBox(height: 40),
        ]),
      ),
    );
  }

  String _csv(List<List<Object?>> rows) => rows
      .map((r) => r.map((c) {
            final s = '${c ?? ''}';
            return s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
          }).join(','))
      .join('\n');

  String _r(int paise) => (paise / 100).toStringAsFixed(2);

  Future<void> _export(String what, ReportData r, AppStore store) async {
    final st = store.settings;
    final tag = '${fmtDate(r.span.from)}_${fmtDate(r.span.to.subtract(const Duration(days: 1)))}';
    try {
      switch (what) {
        case 'pdf':
          final bytes = await _pdf(r, store);
          await Printing.sharePdf(bytes: bytes, filename: 'report_$tag.pdf');
          return;
        case 'sales':
          await _saveCsv('sales_$tag.csv', [
            ['Bill No', 'Date', 'Time', 'Customer', 'Type', 'Table', 'Payment', 'Items total',
              'Discount', 'Taxable', 'CGST', 'SGST', 'Round off', 'Total', 'Status'],
            for (final v in store.vouchers.where((v) => v.kind == VKind.sale && r.span.has(v.dateTime)))
              [
                voucherNo(v, st), fmtDate(v.dateTime), fmtTime(v.dateTime), v.partyName,
                v.orderType.label, v.table, v.payLabel, _r(v.totals.gross), _r(v.totals.discount),
                _r(v.totals.taxable), _r(v.totals.cgst), _r(v.totals.sgst), _r(v.totals.roundOff),
                _r(v.totals.total), v.cancelled ? 'Cancelled' : 'OK',
              ],
          ]);
          return;
        case 'items':
          await _saveCsv('item_sales_$tag.csv', [
            ['Item', 'Qty', 'Amount'],
            for (final e in r.itemSales) [e.key, e.value[0], _r(e.value[1])],
          ]);
          return;
        case 'gst':
          final out = r.gst(r.sales), inn = r.gst(r.purchases);
          final rates = {...out.keys, ...inn.keys}.toList()..sort();
          await _saveCsv('gst_$tag.csv', [
            ['GST rate %', 'Sales taxable', 'Sales CGST', 'Sales SGST', 'Purchase taxable', 'Purchase GST'],
            for (final rate in rates)
              [
                rate,
                _r(out[rate]?[0] ?? 0),
                _r((out[rate]?[1] ?? 0) ~/ 2),
                _r((out[rate]?[1] ?? 0) - (out[rate]?[1] ?? 0) ~/ 2),
                _r(inn[rate]?[0] ?? 0),
                _r(inn[rate]?[1] ?? 0),
              ],
          ]);
          return;
        case 'expenses':
          await _saveCsv('expenses_$tag.csv', [
            ['No', 'Date', 'Category', 'Amount', 'Paid by', 'Note'],
            for (final e in r.expenses)
              [e.no, fmtDate(e.dateTime), e.category, _r(e.amount), e.mode.label, e.note],
          ]);
          return;
      }
    } catch (e) {
      if (mounted) toast(context, 'Export failed: $e');
    }
  }

  Future<void> _saveCsv(String name, List<List<Object?>> rows) async {
    // BOM so Excel opens the file as UTF-8.
    final bytes = Uint8List.fromList(utf8.encode('\uFEFF${_csv(rows)}'));
    await saveFile(bytes, name, 'text/csv');
  }

  Future<Uint8List> _pdf(ReportData r, AppStore store) async {
    final st = store.settings;
    String m(int p) => 'Rs ${money(p, symbol: false)}';
    final doc = pw.Document();
    pw.Widget table(List<String> head, List<List<String>> rows) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 12),
          child: pw.TableHelper.fromTextArray(
            headers: head,
            data: rows,
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            cellAlignment: pw.Alignment.centerLeft,
          ),
        );
    pw.Widget h(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
        child: pw.Text(t, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)));

    final out = r.gst(r.sales);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => [
        pw.Text(st.bizName, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.Text('Business report: ${r.span.label}'),
        pw.SizedBox(height: 10),
        h('Summary'),
        table(['', 'Amount'], [
          ['Sales (${r.sales.length} bills)', m(r.salesTotal)],
          ['Purchases (${r.purchases.length})', m(r.purchaseTotal)],
          ['Expenses', m(r.expenseTotal)],
          ['Money in', m(r.inTotal)],
          ['Money out', m(r.outTotal)],
          ['Approx. profit (before GST)', m(r.profit)],
          ['GST collected', m(r.salesTax)],
        ]),
        h('Payment modes'),
        table(['Mode', 'Sales'], [
          for (final e in r.byMode.entries) [e.key, m(e.value)],
        ]),
        h('GST on sales'),
        table(['Rate', 'Taxable', 'CGST', 'SGST'], [
          for (final e in (out.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
            ['${e.key}%', m(e.value[0]), m(e.value[1] ~/ 2), m(e.value[1] - e.value[1] ~/ 2)],
        ]),
        h('Item-wise sales'),
        table(['Item', 'Qty', 'Amount'], [
          for (final e in r.itemSales) [e.key, '${e.value[0]}', m(e.value[1])],
        ]),
        h('Day-wise sales'),
        table(['Date', 'Bills', 'Amount'], [
          for (final e in r.daySales) [fmtDate(e.key), '${e.value[0]}', m(e.value[1])],
        ]),
        h('Expenses by category'),
        table(['Category', 'Amount'], [
          for (final e in r.expenseByCat.entries) [e.key, m(e.value)],
        ]),
      ],
    ));
    return doc.save();
  }
}

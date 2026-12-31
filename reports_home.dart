import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../cloud/cloud_sync.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../print/receipt.dart';
import '../util/file_save.dart';
import '../util/format.dart';
import 'item_tools.dart';
import 'reports_page.dart';
import 'sales_page.dart' show PeriodPicker;
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// A simple report: column headers, rows, optional total row.
class ReportTable {
  final List<String> headers;
  final List<List<String>> rows;
  final List<String>? total;
  const ReportTable(this.headers, this.rows, {this.total});
}

typedef ReportBuilder = ReportTable Function(AppStore s, DateSpan span);

class _Entry {
  final String no;
  final String title;
  final IconData icon;
  final Color color;
  final ReportBuilder? build; // null = opens Business Report
  final bool usesPeriod;
  final bool needsFullSync;
  final Range range; // period shown first
  const _Entry(this.no, this.title, this.icon, this.color, this.build,
      {this.usesPeriod = true, this.needsFullSync = false, this.range = Range.today});
}

/// EZO "Reports" home: numbered report list in sections.
class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});

  static const _purple = Ezo.purple;
  static const _cyan = Ezo.cyan;
  static const _green = Ezo.green;
  static const _orange = Color(0xFFF39C12);
  static const _red = Color(0xFFE53935);

  static final _sections = <String, List<_Entry>>{
    'QUICK ACCESS': [
      const _Entry('1.1', 'Business Report', Icons.insights_outlined, _purple, null),
      const _Entry('1.2', 'Day Book', Icons.menu_book_outlined, _cyan, _dayBook),
    ],
    'TRANSACTION REPORTS': [
      const _Entry('2.1', 'Sale Report', Icons.receipt_long_outlined, _green, _saleReport),
      const _Entry('2.2', 'Discount Report', Icons.percent, _orange, _discount),
      const _Entry('2.3', 'KOT Report', Icons.soup_kitchen_outlined, _red, _kot),
      const _Entry('2.4', 'Staff Wise Sale Report', Icons.badge_outlined, _purple, _staff),
      const _Entry('2.5', 'Sale Wise Profit And Loss', Icons.trending_up, _green, _saleProfit),
      const _Entry('2.6', 'Purchase Report', Icons.shopping_bag_outlined, _cyan, _purchase),
      const _Entry('2.7', 'Zomato Daily Sale', Icons.delivery_dining, _red, zomatoDaily),
      const _Entry('2.8', 'Zomato Monthly Sale', Icons.calendar_month, _red, zomatoMonthly,
          range: Range.month),
      const _Entry('2.9', 'Swiggy Daily Sale', Icons.delivery_dining, _orange, swiggyDaily),
      const _Entry('2.10', 'Swiggy Monthly Sale', Icons.calendar_month, _orange, swiggyMonthly,
          range: Range.month),
    ],
    'PARTY REPORTS': [
      const _Entry('3.2', 'Party Receivable Payable', Icons.account_balance_wallet_outlined, _orange,
          _receivable, usesPeriod: false),
      const _Entry('3.3', 'Party Details', Icons.contacts_outlined, _purple, _partyDetails,
          usesPeriod: false),
      const _Entry('3.4', 'Party Wise Bill Count', Icons.format_list_numbered, _cyan, _partyBills),
    ],
    'ITEM / STOCK REPORTS': [
      const _Entry('4.1', 'Stock Summary', Icons.inventory_2_outlined, _green, _stock, usesPeriod: false),
      const _Entry('4.2', 'Item Sale Report', Icons.fastfood_outlined, _orange, _itemSale),
      const _Entry('4.3', 'Category Wise Sale Report', Icons.category_outlined, _purple, _catSale),
      const _Entry('4.4', 'Item Report', Icons.list_alt, _cyan, _itemReport, usesPeriod: false),
      const _Entry('4.5', 'Item Details', Icons.qr_code_2, _red, _itemDetails, usesPeriod: false),
    ],
    'OTHER REPORTS': [
      const _Entry('5.1', 'Cut Off Day Report', Icons.today_outlined, _green, _cutOff,
          needsFullSync: true),
      const _Entry('5.2', 'Expense Report', Icons.volunteer_activism_outlined, _red, _expenses),
      const _Entry('5.3', 'Low Stock Report', Icons.warning_amber_outlined, _orange, _lowStock,
          usesPeriod: false),
    ],
  };

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Reports',
      body: MaxWidth(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 40), children: [
          const ReportSyncCheck(),
          for (final sec in _sections.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: Text(sec.key,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: Colors.black54, letterSpacing: .6)),
            ),
            for (final e in sec.value) _row(context, e),
          ],
        ]),
      ),
    );
  }

  Widget _row(BuildContext context, _Entry e) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => e.build == null
                    ? const BusinessReportPage()
                    : SimpleReportPage(
                        title: e.title,
                        builder: e.build!,
                        range: e.range,
                        usesPeriod: e.usesPeriod,
                        needsFullSync: e.needsFullSync))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: e.color.withValues(alpha: .14),
                  child: Icon(e.icon, color: e.color, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text('${e.no} ${e.title}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                ),
                const Icon(Icons.chevron_right, color: Colors.black45),
              ]),
            ),
          ),
        ),
      );

  // ---------------------------------------------------------------- builders
  static ReportTable itemSaleReport(AppStore s, DateSpan sp) => _itemSale(s, sp);
  static bool isItemSale(ReportBuilder b) => b == _itemSale || b == itemSaleReport;
  static ReportTable discountReport(AppStore s, DateSpan sp) => _discount(s, sp);

  /// Zomato by the party's name; every other online app counts under Swiggy.
  static bool isZomatoSale(AppStore s, Sale v) =>
      isZomatoName(s.partyById(v.partyId)?.name ?? v.partyName);

  static List<Sale> _appSales(AppStore s, DateSpan sp, bool zomato) => _sales(s, sp)
      .where((v) => s.isOnlineOrder(v.partyId) && isZomatoSale(s, v) == zomato)
      .toList();

  static ReportTable zomatoDaily(AppStore s, DateSpan sp) => _appOrders(s, sp, true);
  static ReportTable swiggyDaily(AppStore s, DateSpan sp) => _appOrders(s, sp, false);
  static ReportTable zomatoMonthly(AppStore s, DateSpan sp) => _appDays(s, sp, true);
  static ReportTable swiggyMonthly(AppStore s, DateSpan sp) => _appDays(s, sp, false);

  /// Every order (not part of counter cash).
  static ReportTable _appOrders(AppStore s, DateSpan sp, bool zomato) {
    final l = _appSales(s, sp, zomato);
    return ReportTable(
      ['No', 'Date', 'Items', 'Amount'],
      [
        for (final v in l)
          [
            voucherNo(v, s.settings),
            _dt(v.dateTime),
            v.lines.map((x) => '${x.name} x ${x.qty}').join(', '),
            _m(v.totals.total)
          ]
      ],
      total: ['Total (${l.length})', '', '', _m(l.fold(0, (a, v) => a + v.totals.total))],
    );
  }

  /// One row per day: number of orders and amount.
  static ReportTable _appDays(AppStore s, DateSpan sp, bool zomato) {
    final l = _appSales(s, sp, zomato);
    final days = <String, List<int>>{}; // date -> [orders, amount]
    for (final v in l) {
      final d = days.putIfAbsent(fmtDate(v.dateTime), () => [0, 0]);
      d[0]++;
      d[1] += v.totals.total;
    }
    return ReportTable(
      ['Date', 'Orders', 'Amount'],
      [
        for (final e in days.entries) [e.key, '${e.value[0]}', _m(e.value[1])]
      ],
      total: ['Total', '${l.length}', _m(l.fold(0, (a, v) => a + v.totals.total))],
    );
  }

  static String _m(int p) => money(p);
  static List<Sale> _sales(AppStore s, DateSpan sp, [VKind k = VKind.sale]) => s.vouchers
      .where((v) => v.kind == k && v.counts && sp.has(v.dateTime))
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  static String _dt(DateTime t) => '${fmtDate(t)} ${fmtTime(t)}';

  static ReportTable _dayBook(AppStore s, DateSpan sp) {
    final rows = <(int, List<String>, int)>[]; // date, cells, signed amount
    for (final v in s.vouchers.where((v) => v.counts && sp.has(v.dateTime))) {
      if (v.kind != VKind.sale && v.kind != VKind.purchase) continue;
      final amt = v.totals.total;
      rows.add((v.date, [_dt(v.dateTime), '${v.kind.label} ${voucherNo(v, s.settings)}', v.partyName.isEmpty ? 'Walk-in' : v.partyName, v.payLabel, _m(amt)], v.kind == VKind.sale ? amt : -amt));
    }
    for (final p in s.payments.where((p) => sp.has(p.dateTime))) {
      final inn = p.dir == PayDir.moneyIn;
      rows.add((p.date, [_dt(p.dateTime), inn ? 'Money In' : 'Money Out', p.partyName, p.mode.label, _m(p.amount)], inn ? p.amount : -p.amount));
    }
    for (final e in s.expenses.where((e) => sp.has(e.dateTime))) {
      rows.add((e.date, [_dt(e.dateTime), 'Expense', e.category, e.mode.label, _m(e.amount)], -e.amount));
    }
    rows.sort((a, b) => a.$1.compareTo(b.$1));
    final net = rows.fold(0, (a, r) => a + r.$3);
    return ReportTable(['Date', 'Type', 'Party', 'Mode', 'Amount'], [for (final r in rows) r.$2],
        total: ['Net (in − out)', '', '', '', _m(net)]);
  }

  static ReportTable _saleReport(AppStore s, DateSpan sp) => _voucherTable(s, _sales(s, sp));
  static ReportTable _purchase(AppStore s, DateSpan sp) =>
      _voucherTable(s, _sales(s, sp, VKind.purchase));

  static ReportTable _voucherTable(AppStore s, List<Sale> l) => ReportTable(
        ['No', 'Date', 'Party', 'Mode', 'Amount'],
        [
          for (final v in l)
            [voucherNo(v, s.settings), _dt(v.dateTime), v.partyName.isEmpty ? 'Walk-in' : v.partyName, v.payLabel, _m(v.totals.total)]
        ],
        total: ['Total (${l.length})', '', '', '', _m(l.fold(0, (a, v) => a + v.totals.total))],
      );

  static ReportTable _discount(AppStore s, DateSpan sp) {
    final l = _sales(s, sp).where((v) => v.totals.discount > 0).toList();
    return ReportTable(
      ['No', 'Date', 'Party', 'Discount', 'Amount'],
      [
        for (final v in l)
          [voucherNo(v, s.settings), _dt(v.dateTime), v.partyName.isEmpty ? 'Walk-in' : v.partyName, _m(v.totals.discount), _m(v.totals.total)]
      ],
      total: ['Total', '', '', _m(l.fold(0, (a, v) => a + v.totals.discount)), _m(l.fold(0, (a, v) => a + v.totals.total))],
    );
  }

  static ReportTable _kot(AppStore s, DateSpan sp) {
    final l = s.kots
        .where((k) => sp.has(DateTime.fromMillisecondsSinceEpoch(k.date)))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return ReportTable(
      ['KOT No', 'Date', 'For', 'Items', 'Qty'],
      [
        for (final k in l)
          [
            '${k.no}',
            _dt(DateTime.fromMillisecondsSinceEpoch(k.date)),
            k.label,
            k.lines.map((x) => x.name).join(', '),
            '${k.lines.fold(0, (a, x) => a + x.qty)}'
          ]
      ],
      total: ['Total KOTs', '${l.length}', '', '', '${l.fold(0, (a, k) => a + k.lines.fold(0, (b, x) => b + x.qty))}'],
    );
  }

  static ReportTable _staff(AppStore s, DateSpan sp) {
    final m = <String, List<int>>{};
    for (final v in _sales(s, sp)) {
      final e = m.putIfAbsent(v.dev.isEmpty ? 'Main' : v.dev, () => [0, 0]);
      e[0]++;
      e[1] += v.totals.total;
    }
    final keys = m.keys.toList()..sort();
    return ReportTable(['Device / Staff code', 'Bills', 'Amount'],
        [for (final k in keys) [k, '${m[k]![0]}', _m(m[k]![1])]],
        total: ['Total', '${m.values.fold(0, (a, e) => a + e[0])}', _m(m.values.fold(0, (a, e) => a + e[1]))]);
  }

  static ReportTable _saleProfit(AppStore s, DateSpan sp) {
    final l = _sales(s, sp);
    var ts = 0, tc = 0;
    final rows = <List<String>>[];
    for (final v in l) {
      final cost = v.lines.fold(0, (a, x) => a + x.qty * (s.itemById(x.itemId)?.cost ?? 0));
      final sale = v.totals.total;
      ts += sale;
      tc += cost;
      rows.add([voucherNo(v, s.settings), fmtDate(v.dateTime), _m(sale), _m(cost), _m(sale - cost)]);
    }
    return ReportTable(['No', 'Date', 'Sale', 'Cost', 'Profit'], rows,
        total: ['Total', '', _m(ts), _m(tc), _m(ts - tc)]);
  }

  static ReportTable _receivable(AppStore s, DateSpan sp) {
    var r = 0, p = 0;
    final rows = <List<String>>[];
    final parties = [...s.parties]..sort((a, b) => s.partyBalance(b.id).compareTo(s.partyBalance(a.id)));
    for (final x in parties) {
      final b = s.partyBalance(x.id);
      if (b == 0) continue;
      if (b > 0) {
        r += b;
      } else {
        p -= b;
      }
      rows.add([x.name, x.phone, b > 0 ? _m(b) : '', b < 0 ? _m(-b) : '']);
    }
    return ReportTable(['Party', 'Phone', 'To receive', 'To pay'], rows, total: ['Total', '', _m(r), _m(p)]);
  }

  static ReportTable _partyDetails(AppStore s, DateSpan sp) => ReportTable(
        ['Party', 'Type', 'Phone', 'Category'],
        [
          for (final x in s.parties)
            [x.name, x.type == PartyType.customer ? 'Customer' : 'Supplier', x.phone, x.category]
        ],
      );

  static ReportTable _partyBills(AppStore s, DateSpan sp) {
    final m = <String, List<int>>{};
    for (final v in _sales(s, sp)) {
      final e = m.putIfAbsent(v.partyName.isEmpty ? 'Walk-in' : v.partyName, () => [0, 0]);
      e[0]++;
      e[1] += v.totals.total;
    }
    final keys = m.keys.toList()..sort((a, b) => m[b]![0].compareTo(m[a]![0]));
    return ReportTable(['Party', 'Bills', 'Amount'], [for (final k in keys) [k, '${m[k]![0]}', _m(m[k]![1])]]);
  }

  static ReportTable _stock(AppStore s, DateSpan sp) {
    var tv = 0;
    final rows = <List<String>>[];
    for (final i in s.items.where((i) => i.trackStock)) {
      final st = s.stockOf(i.id);
      final val = st * i.cost;
      tv += val;
      rows.add([i.name, '$st ${i.unit}'.trim(), _m(i.cost), _m(val)]);
    }
    return ReportTable(['Item', 'Stock', 'Purchase price', 'Stock value'], rows,
        total: ['Total', '', '', _m(tv)]);
  }

  static ReportTable _itemSale(AppStore s, DateSpan sp) {
    final m = <String, List<int>>{};
    for (final v in _sales(s, sp)) {
      for (final l in v.lines) {
        final e = m.putIfAbsent(l.name, () => [0, 0]);
        e[0] += l.qty;
        e[1] += l.amount;
      }
    }
    // Same order as Inventory → Arrange; items not in the menu go last.
    final ordered = s.orderedItems(s.items);
    final pos = {for (var i = 0; i < ordered.length; i++) ordered[i].name: i};
    final keys = m.keys.toList()
      ..sort((a, b) => (pos[a] ?? 1 << 30).compareTo(pos[b] ?? 1 << 30));
    return ReportTable(['Item', 'Qty', 'Amount'], [for (final k in keys) [k, '${m[k]![0]}', _m(m[k]![1])]],
        total: ['Total', '${m.values.fold(0, (a, e) => a + e[0])}', _m(m.values.fold(0, (a, e) => a + e[1]))]);
  }

  static ReportTable _catSale(AppStore s, DateSpan sp) {
    final m = <String, List<int>>{};
    for (final v in _sales(s, sp)) {
      for (final l in v.lines) {
        final e = m.putIfAbsent(s.itemById(l.itemId)?.category ?? 'Other', () => [0, 0]);
        e[0] += l.qty;
        e[1] += l.amount;
      }
    }
    final keys = m.keys.toList()..sort((a, b) => m[b]![1].compareTo(m[a]![1]));
    return ReportTable(['Category', 'Qty', 'Amount'], [for (final k in keys) [k, '${m[k]![0]}', _m(m[k]![1])]],
        total: ['Total', '${m.values.fold(0, (a, e) => a + e[0])}', _m(m.values.fold(0, (a, e) => a + e[1]))]);
  }

  static ReportTable _itemReport(AppStore s, DateSpan sp) => ReportTable(
        ['Item', 'Category', 'Sell price', 'Purchase price'],
        [for (final i in s.items) [i.name, i.category, _m(i.price), i.cost == 0 ? '' : _m(i.cost)]],
      );

  static ReportTable _itemDetails(AppStore s, DateSpan sp) => ReportTable(
        ['Item', 'Unit', 'Barcode', 'Veg', 'In billing'],
        [
          for (final i in s.items)
            [i.name, i.unit, i.barcode, i.veg ? 'Veg' : 'Non-veg', i.active ? 'Yes' : 'No']
        ],
      );

  static ReportTable _cutOff(AppStore s, DateSpan sp) {
    final m = <DateTime, List<int>>{}; // [bills, cash, upi, due, total]
    for (final v in _sales(s, sp)) {
      final e = m.putIfAbsent(startOfDay(v.dateTime), () => [0, 0, 0, 0, 0]);
      e[0]++;
      e[1] += v.cashPart;
      e[2] += v.upiPart;
      e[3] += v.due;
      e[4] += v.totals.total;
    }
    final days = m.keys.toList()..sort((a, b) => b.compareTo(a));
    int col(int i) => m.values.fold(0, (a, e) => a + e[i]);
    return ReportTable(
      ['Date', 'Bills', 'Cash', 'P.P', 'Due', 'Total'],
      [
        for (final d in days)
          [fmtDate(d), '${m[d]![0]}', _m(m[d]![1]), _m(m[d]![2]), _m(m[d]![3]), _m(m[d]![4])]
      ],
      total: ['Total', '${col(0)}', _m(col(1)), _m(col(2)), _m(col(3)), _m(col(4))],
    );
  }

  static ReportTable _expenses(AppStore s, DateSpan sp) {
    final l = s.expenses.where((e) => sp.has(e.dateTime)).toList()..sort((a, b) => a.date.compareTo(b.date));
    return ReportTable(['Date', 'Category', 'Note', 'Mode', 'Amount'],
        [for (final e in l) [_dt(e.dateTime), e.category, e.note, e.mode.label, _m(e.amount)]],
        total: ['Total', '', '', '', _m(l.fold(0, (a, e) => a + e.amount))]);
  }

  static ReportTable _lowStock(AppStore s, DateSpan sp) => ReportTable(
        ['Item', 'Stock left', 'Alert at'],
        [for (final i in s.lowStockItems) [i.name, '${s.stockOf(i.id)}', '${i.lowStock}']],
      );
}

/// Generic report screen: period picker, table, CSV export.
class SimpleReportPage extends StatefulWidget {
  final String title;
  final ReportBuilder builder;
  final bool usesPeriod;
  final bool needsFullSync; // Strict sync: wait until every device has synced
  final Range range; // period shown first
  const SimpleReportPage(
      {super.key,
      required this.title,
      required this.builder,
      this.usesPeriod = true,
      this.needsFullSync = false,
      this.range = Range.today});
  @override
  State<SimpleReportPage> createState() => _SimpleReportPageState();
}

class _SimpleReportPageState extends State<SimpleReportPage> {
  late Range _range = widget.range;
  DateTimeRange? _custom;
  bool _showAnyway = false;
  Stream<List<DeviceInfo>>? _devices;

  @override
  void initState() {
    super.initState();
    final c = cloudSync;
    if (widget.needsFullSync && c != null && c.connected) _devices = c.devices();
  }

  /// Strict sync + day closing: hold the table until all devices are in.
  Widget _gate(AppStore store, Widget table) {
    final c = cloudSync;
    if (_devices == null || c == null || !store.settings.strictSync || _showAnyway) return table;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => StreamBuilder<List<DeviceInfo>>(
        stream: _devices,
        builder: (context, snap) {
          final stale = staleDevices(snap.data ?? const [], store.deviceId);
          if (!c.hasPending && c.isOnline && stale.isEmpty && snap.hasData) return table;
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Colors.white, border: Border.all(color: Colors.orange), borderRadius: BorderRadius.circular(6)),
            child: Column(children: [
              const Icon(Icons.hourglass_top, color: Colors.orange, size: 36),
              const SizedBox(height: 8),
              Text(
                !snap.hasData
                    ? 'Checking that all devices have synced…'
                    : 'Waiting for every device to sync so the day totals are complete.'
                        '${c.hasPending || !c.isOnline ? '\n• This device still has changes to upload.' : ''}'
                        '${stale.map((d) => '\n• ${d.label.isEmpty ? 'A device' : d.label} has not synced recently. Open the app on it with internet on.').join()}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 10, alignment: WrapAlignment.center, children: [
                FilledButton.icon(
                  icon: const Icon(Icons.sync),
                  label: const Text('Sync now'),
                  onPressed: () async {
                    final m = await c.syncNow();
                    if (context.mounted) toast(context, m);
                  },
                ),
                if (store.isOwner)
                  OutlinedButton(
                    onPressed: () => setState(() => _showAnyway = true),
                    child: const Text('Show anyway'),
                  ),
              ]),
            ]),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = widget.usesPeriod ? spanFor(_range, custom: _custom) : spanFor(Range.all);
    final t = widget.builder(store, span);
    final head = const TextStyle(fontWeight: FontWeight.w700, color: Colors.white);
    return AppPage(
      title: widget.title,
      syncStrip: false,
      actions: [
        IconButton(
          tooltip: 'Download (Excel CSV)',
          icon: const Icon(Icons.download, size: 28),
          onPressed: () => _export(t, span),
        ),
      ],
      body: ListView(padding: const EdgeInsets.fromLTRB(10, 10, 10, 40), children: [
        const ReportSyncCheck(),
        if (widget.usesPeriod)
          PeriodPicker(
            range: _range,
            span: span,
            onChanged: (r, c) => setState(() {
              _range = r;
              _custom = c;
            }),
          ),
        if (store.isOwner && ReportsPage.isItemSale(widget.builder))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.swap_vert),
              label: const Text('SWAP ITEMS (change order)'),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ArrangeItemsPage())),
            ),
          ),
        const SizedBox(height: 10),
        if (t.rows.isNotEmpty && _devices != null && store.settings.strictSync && !_showAnyway)
          _gate(store, _table(t, head))
        else if (t.rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(30),
            child: Center(
                child: Text('No data for this period',
                    style: TextStyle(fontSize: 16, color: Colors.black54))),
          )
        else
          _table(t, head),
      ]),
    );
  }

  Widget _table(ReportTable t, TextStyle head) => Container(
      decoration: BoxDecoration(
          color: Colors.white, border: Border.all(color: Colors.black12), borderRadius: BorderRadius.circular(4)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: const WidgetStatePropertyAll(Ezo.purple),
          headingRowHeight: 42,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 52,
          columnSpacing: 22,
          columns: [for (final h in t.headers) DataColumn(label: Text(h, style: head))],
          rows: [
            for (final r in t.rows) DataRow(cells: [for (final c in r) DataCell(Text(c))]),
            if (t.total != null)
              DataRow(
                color: const WidgetStatePropertyAll(Color(0xFFECEAF8)),
                cells: [
                  for (final c in t.total!)
                    DataCell(Text(c, style: const TextStyle(fontWeight: FontWeight.w700)))
                ],
              ),
          ],
        ),
      ),
    );

  Future<void> _export(ReportTable t, DateSpan span) async {
    String cell(String s) => s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
    final lines = [
      t.headers.map(cell).join(','),
      for (final r in t.rows) r.map(cell).join(','),
      if (t.total != null) t.total!.map(cell).join(','),
    ];
    final name = '${widget.title.replaceAll(' ', '_')}_${fmtDate(span.from).replaceAll('/', '-')}.csv';
    try {
      await saveFile(Uint8List.fromList(utf8.encode(lines.join('\n'))), name, 'text/csv');
    } catch (e) {
      if (mounted) toast(context, 'Could not export: $e');
    }
  }
}

/// Tells you whether the report is complete: bills waiting to upload here,
/// or other devices that haven't synced lately (their offline bills arrive later).
class ReportSyncCheck extends StatefulWidget {
  const ReportSyncCheck({super.key});
  @override
  State<ReportSyncCheck> createState() => _ReportSyncCheckState();
}

class _ReportSyncCheckState extends State<ReportSyncCheck> {
  Stream<List<DeviceInfo>>? _devices;

  @override
  void initState() {
    super.initState();
    final c = cloudSync;
    if (c != null && c.connected) _devices = c.devices();
  }

  Widget _box(Color color, IconData icon, String text) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .10),
          border: Border.all(color: color.withValues(alpha: .5)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = cloudSync;
    final store = StoreScope.of(context);
    if (c == null || !c.connected) {
      return _box(Colors.grey, Icons.cloud_off,
          'Cloud sync is off, so these reports show only the bills made on this device.');
    }
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => StreamBuilder<List<DeviceInfo>>(
        stream: _devices,
        builder: (context, snap) {
          final now = DateTime.now();
          String ago(DateTime t) {
            final d = now.difference(t);
            if (d.inHours < 1) return '${d.inMinutes} min ago';
            if (d.inHours < 24) return '${d.inHours} h ago';
            return '${d.inDays} days ago';
          }

          final stale = staleDevices(snap.data ?? const <DeviceInfo>[], store.deviceId);
          final out = <Widget>[];
          if (c.hasPending) {
            out.add(_box(Colors.orange, Icons.cloud_upload_outlined,
                'Some changes on this phone are still uploading. They are safe here and count in '
                'this report, but other devices won\'t see them until they finish uploading. Keep internet on.'));
          }
          for (final d in stale) {
            out.add(_box(Colors.orange, Icons.devices_other,
                '${d.label.isEmpty ? 'Another device' : d.label} last synced ${ago(d.lastSeen)}. '
                'If it made bills offline, they will be added to this report when it comes online.'));
          }
          if (out.isEmpty) {
            out.add(_box(Ezo.green, Icons.verified_outlined,
                'All devices in sync${c.lastSynced == null ? '' : ' • last synced ${SyncStrip.stamp(c.lastSynced!)}'}. '
                'This report is complete.'));
          }
          return Column(children: out);
        },
      ),
    );
  }
}

/// Other devices active this week that haven't checked in for 15+ minutes.
List<DeviceInfo> staleDevices(List<DeviceInfo> all, String myId) {
  final now = DateTime.now();
  return all
      .where((d) =>
          d.id != myId &&
          now.difference(d.lastSeen).inMinutes > 15 &&
          now.difference(d.lastSeen).inDays < 7)
      .toList();
}

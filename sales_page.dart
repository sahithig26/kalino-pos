import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/print_service.dart';
import '../print/receipt.dart';
import '../util/format.dart';
import '../util/launch.dart';
import 'billing_page.dart';
import 'dashboard_page.dart';
import 'select_party_page.dart';
import 'theme.dart';
import 'shell.dart';
import 'widgets.dart';

/// Sale / Purchase / Estimate / Order list, EZO layout:
/// period dropdown, from/to dates, Amount + Count boxes,
/// VISUALIZE and NEW SALE buttons at the bottom.
class VoucherListPage extends StatefulWidget {
  final VKind kind;
  const VoucherListPage({super.key, required this.kind});
  @override
  State<VoucherListPage> createState() => _VoucherListPageState();
}

class PeriodPicker extends StatelessWidget {
  final Range range;
  final DateSpan span;
  final void Function(Range r, DateTimeRange? custom) onChanged;
  const PeriodPicker({super.key, required this.range, required this.span, required this.onChanged});

  static const options = [
    Range.today,
    Range.yesterday,
    Range.week,
    Range.month,
    Range.lastMonth,
    Range.all,
    Range.custom,
  ];

  @override
  Widget build(BuildContext context) {
    final last = span.to.subtract(const Duration(days: 1));
    String d(DateTime t) => '${two(t.day)}/${two(t.month)}/${two(t.year % 100)}';
    Future<void> pick(bool from) async {
      final init = from ? span.from : last;
      final p = await showDatePicker(
        context: context,
        initialDate: init.year < 2001 ? DateTime.now() : init,
        firstDate: DateTime(2020),
        lastDate: DateTime.now().add(const Duration(days: 365)),
      );
      if (p == null) return;
      final f = from ? p : (span.from.year < 2001 ? p : span.from);
      final t = from ? (last.year > 2100 ? p : last) : p;
      onChanged(Range.custom, DateTimeRange(start: f.isAfter(t) ? t : f, end: f.isAfter(t) ? f : t));
    }

    Widget box(Widget child, {VoidCallback? onTap}) => Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
              side: BorderSide(color: Ezo.purple.withValues(alpha: .25), width: 1.5),
              borderRadius: BorderRadius.circular(4)),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(children: [Expanded(child: child), const Icon(Icons.arrow_drop_down, size: 30, color: Colors.black54)]),
            ),
          ),
        );

    return Column(children: [
      box(
        DropdownButtonHideUnderline(
          child: DropdownButton<Range>(
            value: range,
            isDense: true,
            isExpanded: true,
            icon: const SizedBox.shrink(),
            style: const TextStyle(fontSize: 19, color: Colors.black87),
            items: [for (final r in options) DropdownMenuItem(value: r, child: Text(r == Range.week ? 'This Week' : r.label))],
            onChanged: (r) async {
              if (r == null) return;
              if (r != Range.custom) return onChanged(r, null);
              final now = DateTime.now();
              final p = await showDateRangePicker(
                  context: context, firstDate: DateTime(2020), lastDate: DateTime(now.year + 1));
              if (p != null) onChanged(Range.custom, p);
            },
          ),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: box(Text(span.from.year < 2001 ? 'Start' : d(span.from), style: const TextStyle(fontSize: 19)), onTap: () => pick(true))),
        const SizedBox(width: 10),
        Expanded(child: box(Text(last.year > 2100 ? 'Today' : d(last), style: const TextStyle(fontSize: 19)), onTap: () => pick(false))),
      ]),
    ]);
  }
}

class _VoucherListPageState extends State<VoucherListPage> {
  Range _range = Range.today;
  DateTimeRange? _custom;
  String _q = '';
  bool _searching = false;
  bool _showCancelled = true;

  VKind get kind => widget.kind;

  void _new() {
    currentDest.value = Dest.tables;
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = spanFor(_range, custom: _custom);
    final q = _q.trim().toLowerCase();
    final list = store
        .ofKind(kind)
        .where((s) => span.has(s.dateTime))
        .where((s) => _showCancelled || !s.cancelled)
        .where((s) =>
            q.isEmpty ||
            voucherNo(s, store.settings).toLowerCase().contains(q) ||
            s.partyName.toLowerCase().contains(q) ||
            s.table.toLowerCase() == q)
        .toList();
    final valid = list.where((s) => !s.cancelled);
    final total = valid.fold<int>(0, (a, s) => a + s.totals.total);
    final menuNo = switch (kind) {
      VKind.sale => 'Sale List',
      VKind.purchase => 'Purchase List',
      VKind.estimate => 'Estimate List',
      VKind.order => 'Order List',
    };

    Widget statBox(String label, String value, Color border) => Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          decoration: BoxDecoration(
            color: Ezo.bg,
            border: Border.all(color: border, width: 2),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 16)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            ),
          ]),
        );

    return AppPage(
      title: menuNo,
      actions: [
        IconButton(
          icon: Icon(_searching ? Icons.close : Icons.search, size: 30),
          onPressed: () => setState(() {
            _searching = !_searching;
            if (!_searching) _q = '';
          }),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, size: 30),
          onSelected: (x) {
            if (x == 'reports') currentDest.value = Dest.reports;
          },
          itemBuilder: (_) => const [PopupMenuItem(value: 'reports', child: Text('Reports'))],
        ),
      ],
      body: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 110), children: [
          if (_searching)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    prefixIcon: const Icon(Icons.search),
                    hintText: kind == VKind.purchase ? 'Number or supplier' : 'Number, party or table'),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
          PeriodPicker(
            range: _range,
            span: span,
            onChanged: (r, c) => setState(() {
              _range = r;
              _custom = c;
            }),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 74,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(flex: 6, child: statBox('Amount', '₹ ${money(total, symbol: false).replaceAll('.00', '')}', Ezo.green)),
              const SizedBox(width: 10),
              Expanded(flex: 3, child: statBox('Count', '${valid.length}', Ezo.purple)),
              const SizedBox(width: 10),
              Tooltip(
                message: _showCancelled ? 'Hide cancelled' : 'Show cancelled',
                child: Material(
                  color: _showCancelled ? const Color(0xFFB0BEC5) : Ezo.purple,
                  borderRadius: BorderRadius.circular(6),
                  child: InkWell(
                    onTap: () => setState(() => _showCancelled = !_showCancelled),
                    child: const SizedBox(
                      width: 56,
                      child: Icon(Icons.delete_forever_outlined, color: Colors.white, size: 32),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 60),
              child: Center(child: Text('')),
            ),
          for (final s in list) EzoSaleCard(sale: s, hide: false),
        ]),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Row(children: [
            if (kind == VKind.sale)
              _pill('VISUALIZE', () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => VisualizePage(range: _range, custom: _custom)))),
            const Spacer(),
            _pill('NEW ${kind.label.toUpperCase()}', _new),
          ]),
        ),
      ]),
    );
  }

  Widget _pill(String label, VoidCallback onTap) => Material(
        color: Ezo.purple,
        elevation: 6,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 16),
            child: Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 19, letterSpacing: 2.5)),
          ),
        ),
      );
}

/// "Sale Visualize": bar chart of sales for the chosen period.
class VisualizePage extends StatefulWidget {
  final Range range;
  final DateTimeRange? custom;
  const VisualizePage({super.key, required this.range, this.custom});
  @override
  State<VisualizePage> createState() => _VisualizePageState();
}

class _VisualizePageState extends State<VisualizePage> {
  late Range _range = widget.range;
  late DateTimeRange? _custom = widget.custom;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = spanFor(_range, custom: _custom);
    final sales = store.vouchers.where((v) => v.kind == VKind.sale && v.counts && span.has(v.dateTime)).toList();
    final oneDay = span.to.difference(span.from).inDays <= 1;
    final buckets = <String, int>{};
    if (oneDay) {
      for (final v in sales) {
        final h = v.dateTime.hour;
        final k = '${h % 12 == 0 ? 12 : h % 12}${h < 12 ? 'a' : 'p'}';
        buckets[k] = (buckets[k] ?? 0) + v.totals.total;
      }
    } else {
      final sorted = [...sales]..sort((a, b) => a.date.compareTo(b.date));
      for (final v in sorted) {
        final k = '${two(v.dateTime.day)}/${two(v.dateTime.month)}';
        buckets[k] = (buckets[k] ?? 0) + v.totals.total;
      }
    }
    final entries = oneDay
        ? (buckets.entries.toList()
          ..sort((a, b) {
            int hr(String k) {
              final n = int.parse(k.substring(0, k.length - 1)) % 12;
              return n + (k.endsWith('p') ? 12 : 0);
            }
            return hr(a.key).compareTo(hr(b.key));
          }))
        : buckets.entries.toList();
    final maxV = entries.fold<int>(1, (m, e) => e.value > m ? e.value : m);

    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: const EzoBar(title: 'Sale Visualize'),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        PeriodPicker(
          range: _range,
          span: span,
          onChanged: (r, c) => setState(() {
            _range = r;
            _custom = c;
          }),
        ),
        const SizedBox(height: 24),
        if (entries.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 200),
            child: Center(
                child: Text('No chart data available.',
                    style: TextStyle(color: Color(0xFFF5B800), fontSize: 17))),
          )
        else
          SizedBox(
            height: 320,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final e in entries)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text(money(e.value, symbol: false).replaceAll('.00', ''),
                        style: const TextStyle(fontSize: 11)),
                    const SizedBox(height: 4),
                    Container(
                      width: 34,
                      height: 240 * e.value / maxV + 2,
                      decoration: BoxDecoration(
                          color: Ezo.purple, borderRadius: BorderRadius.circular(4)),
                    ),
                    const SizedBox(height: 6),
                    Text(e.key, style: const TextStyle(fontSize: 12)),
                  ]),
                ),
            ]),
          ),
        if (entries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
                '${sales.length} bills  •  Total ${money(sales.fold<int>(0, (a, v) => a + v.totals.total))}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
      ]),
    );
  }
}

class SaleTile extends StatelessWidget {
  final Sale sale;
  const SaleTile(this.sale, {super.key});

  @override
  Widget build(BuildContext context) {
    final st = StoreScope.of(context).settings;
    final who = sale.partyName.isEmpty
        ? (sale.kind == VKind.purchase ? 'No supplier' : 'Walk-in')
        : sale.partyName;
    final type = sale.kind == VKind.purchase
        ? (sale.refNo.isEmpty ? 'Purchase' : 'Ref ${sale.refNo}')
        : sale.orderType == OrderType.dineIn && sale.table.isNotEmpty
            ? tableText(sale.table)
            : sale.orderType.label;
    final status = sale.cancelled
        ? 'Cancelled'
        : sale.convertedTo != null
            ? 'Billed'
            : null;
    return ListTile(
      title: Text('#${voucherNo(sale, st)}  •  $who',
          style: TextStyle(decoration: sale.cancelled ? TextDecoration.lineThrough : null)),
      subtitle: Text(
          '${fmtDateTime(sale.dateTime)}  •  $type${sale.kind == VKind.sale || sale.kind == VKind.purchase ? '  •  ${sale.payLabel}' : ''}'),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            money(sale.totals.total),
            style: TextStyle(
                fontWeight: FontWeight.bold,
                color: sale.cancelled
                    ? Colors.grey
                    : sale.mode == PayMode.credit && sale.counts
                        ? Colors.orange.shade800
                        : null),
          ),
          if (status != null)
            Text(status, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        ],
      ),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => SaleDetailPage(sale))),
    );
  }
}

/// On-screen copy of the printed bill, using the same lines.
class ReceiptPreview extends StatelessWidget {
  final List<RLine> lines;
  final int paper;
  const ReceiptPreview({super.key, required this.lines, required this.paper});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          constraints: BoxConstraints(maxWidth: paper >= 80 ? 460 : 340),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final l in lines)
                if (l.qr != null)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      width: 110,
                      height: 110,
                      decoration: BoxDecoration(border: Border.all(color: Colors.black54)),
                      alignment: Alignment.center,
                      child: const Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.qr_code_2, size: 64, color: Colors.black87),
                        Text('UPI QR', style: TextStyle(color: Colors.black87, fontSize: 11)),
                      ]),
                    ),
                  )
                else
                  Text(
                    l.text,
                    textAlign: l.center ? TextAlign.center : TextAlign.left,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontFamilyFallback: const ['Courier New', 'Courier'],
                      color: Colors.black,
                      fontSize: l.big ? 16 : 11.5,
                      fontWeight: l.bold || l.big ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
            ],
          ),
        ),
      );
}

class SaleDetailPage extends StatelessWidget {
  final Sale sale;
  const SaleDetailPage(this.sale, {super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final st = store.settings;
    // Always show the latest saved version (after edits).
    final v = store.voucherById(sale.id) ?? sale;
    final party = store.partyById(v.partyId);
    final canEdit = store.isOwner && !v.cancelled && v.convertedTo == null;
    final canConvert =
        !v.cancelled && v.convertedTo == null && (v.kind == VKind.estimate || v.kind == VKind.order);

    return Scaffold(
      appBar: AppBar(
        title: Text('${v.kind.label} #${voucherNo(v, st)}'),
        actions: [
          if (canEdit)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => BillingPage(editing: v))),
            ),
          IconButton(
            tooltip: v.starred ? 'Remove star' : 'Star for owner to check',
            icon: Icon(v.starred ? Icons.star : Icons.star_border, color: Colors.amber),
            onPressed: () => store.setVoucherStar(v, !v.starred),
          ),
          if (store.isOwner)
            IconButton(
              tooltip: 'Delete bill',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(
                    context,
                    'Delete ${v.kind.label.toLowerCase()} #${v.no}?',
                    'The bill and all its KOTs are removed from sales, the KOT list and reports. '
                        'You can restore it from the recycle bin (Settings) for 30 days.',
                    yes: 'Delete')) {
                  await store.deleteVoucher(v);
                  if (context.mounted) Navigator.of(context).pop();
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (canConvert)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FilledButton.tonalIcon(
                onPressed: () async {
                  final s = await store.convertToSale(v);
                  if (!context.mounted) return;
                  toast(context, 'Bill ${s.no} created');
                  Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => SaleDetailPage(s)));
                },
                icon: const Icon(Icons.receipt_long),
                label: const Text('Convert to Sale Bill'),
              ),
            ),
          if (v.cancelled && store.isOwner)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: () => store.uncancelVoucher(v),
                icon: const Icon(Icons.undo),
                label: const Text('Undo old cancel'),
              ),
            ),
          if (v.convertedTo != null)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('Already converted to a sale bill.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
            ),
          ReceiptPreview(lines: receiptLines(v, st), paper: st.paper),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => PrintService.sharePdf(v, st),
                icon: const Icon(Icons.share),
                label: const Text('Share PDF'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => PrintService.printSale(context, v, st),
                icon: const Icon(Icons.print),
                label: const Text('Print'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

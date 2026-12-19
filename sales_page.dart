import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/print_service.dart';
import '../print/receipt.dart';
import '../util/format.dart';
import '../util/launch.dart';
import 'billing_page.dart';
import 'shell.dart';
import 'widgets.dart';

/// Sale / Purchase / Estimate / Order list.
class VoucherListPage extends StatefulWidget {
  final VKind kind;
  const VoucherListPage({super.key, required this.kind});
  @override
  State<VoucherListPage> createState() => _VoucherListPageState();
}

class _VoucherListPageState extends State<VoucherListPage> {
  Range _range = Range.today;
  DateTimeRange? _custom;
  String _q = '';

  VKind get kind => widget.kind;

  @override
  void initState() {
    super.initState();
    if (kind != VKind.sale) _range = Range.month;
  }

  void _new() {
    if (kind == VKind.sale) {
      currentDest.value = Dest.newBill;
    } else {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => BillingPage(kind: kind)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = spanFor(_range, custom: _custom);
    final q = _q.trim().toLowerCase();
    final list = store
        .ofKind(kind)
        .where((s) => span.has(s.dateTime))
        .where((s) =>
            q.isEmpty ||
            voucherNo(s, store.settings).toLowerCase().contains(q) ||
            s.partyName.toLowerCase().contains(q) ||
            s.table.toLowerCase() == q)
        .toList();
    final valid = list.where((s) => !s.cancelled);
    final total = valid.fold<int>(0, (a, s) => a + s.totals.total);
    final unpaid = valid.fold<int>(0, (a, s) => a + (s.mode == PayMode.credit ? s.totals.total : 0));
    final menuNo = switch (kind) {
      VKind.sale => '3',
      VKind.purchase => '4',
      VKind.estimate => '5',
      VKind.order => '6',
    };

    return AppPage(
      title: '$menuNo. ${kind.label} List',
      fab: FloatingActionButton.extended(
        onPressed: _new,
        icon: const Icon(Icons.add),
        label: Text(kind == VKind.sale ? 'New Bill' : 'New ${kind.label}'),
      ),
      body: MaxWidth(
        child: Column(children: [
          RangeBar(
            value: _range,
            custom: _custom,
            onChanged: (r, c) => setState(() {
              _range = r;
              _custom = c;
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: TextField(
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: kind == VKind.purchase ? 'Number or supplier' : 'Number, customer or table'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Text('${valid.length} ${kind.label.toLowerCase()}s',
                  style: const TextStyle(color: Colors.grey)),
              if (unpaid > 0 && (kind == VKind.sale || kind == VKind.purchase))
                Text('  •  ${money(unpaid)} on credit',
                    style: TextStyle(color: Colors.orange.shade800)),
              const Spacer(),
              Text(money(total),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ]),
          ),
          const Divider(),
          Expanded(
            child: list.isEmpty
                ? EmptyState(Icons.receipt_long, 'No ${kind.label.toLowerCase()}s in this period')
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) => SaleTile(list[i]),
                  ),
          ),
        ]),
      ),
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
            ? 'Table ${sale.table}'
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
          '${fmtDateTime(sale.dateTime)}  •  $type${sale.kind == VKind.sale || sale.kind == VKind.purchase ? '  •  ${sale.mode.label}' : ''}'),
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
    final canEdit = store.canManage && !v.cancelled && v.convertedTo == null;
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
          PopupMenuButton<String>(
            onSelected: (x) async {
              if (x == 'whatsapp') {
                await openWhatsApp(party?.phone ?? '', receiptText(v, st));
              } else if (x == 'cancel' &&
                  await confirm(context, 'Cancel ${v.kind.label.toLowerCase()}?',
                      'It stays in the list but is not counted anywhere.',
                      yes: 'Cancel it')) {
                await store.cancelVoucher(v);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'whatsapp', child: Text('Send on WhatsApp')),
              if (!v.cancelled && store.canManage)
                PopupMenuItem(
                    value: 'cancel', child: Text('Cancel ${v.kind.label.toLowerCase()}')),
            ],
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
          if (v.cancelled && store.canManage)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: () => store.uncancelVoucher(v),
                icon: const Icon(Icons.undo),
                label: const Text('Undo cancel'),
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

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/print_service.dart';
import '../print/receipt.dart';
import '../util/format.dart';
import 'shell.dart';
import 'widgets.dart';

enum Range { today, week, month, all }

extension RangeLabel on Range {
  String get label => switch (this) {
        Range.today => 'Today',
        Range.week => '7 days',
        Range.month => 'This month',
        Range.all => 'All',
      };
}

class SalesPage extends StatefulWidget {
  const SalesPage({super.key});
  @override
  State<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends State<SalesPage> {
  Range _range = Range.today;
  String _q = '';

  bool _inRange(Sale s) {
    final now = DateTime.now();
    final today = startOfDay(now);
    return switch (_range) {
      Range.today => !s.dateTime.isBefore(today),
      Range.week => !s.dateTime.isBefore(today.subtract(const Duration(days: 6))),
      Range.month => !s.dateTime.isBefore(DateTime(now.year, now.month)),
      Range.all => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final q = _q.trim().toLowerCase();
    final list = store.sales
        .where(_inRange)
        .where((s) =>
            q.isEmpty ||
            '${store.settings.billPrefix}${s.no}'.toLowerCase().contains(q) ||
            s.partyName.toLowerCase().contains(q))
        .toList();
    final valid = list.where((s) => !s.cancelled);
    final total = valid.fold<int>(0, (a, s) => a + s.totals.total);

    return AppPage(
      title: 'Sale List',
      fab: FloatingActionButton.extended(
        onPressed: () => currentDest.value = Dest.newBill,
        icon: const Icon(Icons.add),
        label: const Text('New Bill'),
      ),
      body: MaxWidth(
        child: Column(children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              children: [
                for (final r in Range.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(r.label),
                      selected: _range == r,
                      onSelected: (_) => setState(() => _range = r),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Bill no. or customer'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Text('${valid.length} bills', style: const TextStyle(color: Colors.grey)),
              const Spacer(),
              Text(money(total),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ]),
          ),
          const Divider(),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(Icons.receipt_long, 'No bills in this period')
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
    final who = sale.partyName.isEmpty ? 'Walk-in' : sale.partyName;
    final type = sale.orderType == OrderType.dineIn && sale.table.isNotEmpty
        ? 'Table ${sale.table}'
        : sale.orderType.label;
    return ListTile(
      title: Text('#${st.billPrefix}${sale.no}  •  $who',
          style: TextStyle(
              decoration: sale.cancelled ? TextDecoration.lineThrough : null)),
      subtitle: Text('${fmtDateTime(sale.dateTime)}  •  $type  •  ${sale.mode.label}'),
      trailing: Text(
        sale.cancelled ? 'Cancelled' : money(sale.totals.total),
        style: TextStyle(
            fontWeight: FontWeight.bold,
            color: sale.cancelled
                ? Colors.grey
                : sale.mode == PayMode.credit
                    ? Colors.orange.shade800
                    : null),
      ),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => SaleDetailPage(sale))),
    );
  }
}

class SaleDetailPage extends StatelessWidget {
  final Sale sale;
  const SaleDetailPage(this.sale, {super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final st = store.settings;
    final lines = receiptLines(sale, st);
    return Scaffold(
      appBar: AppBar(
        title: Text('Bill #${st.billPrefix}${sale.no}'),
        actions: [
          if (!sale.cancelled)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'cancel' &&
                    await confirm(context, 'Cancel bill?',
                        'The bill stays in the list but is not counted in sales.',
                        yes: 'Cancel bill')) {
                  await store.cancelSale(sale);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'cancel', child: Text('Cancel bill')),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Container(
              constraints: BoxConstraints(maxWidth: st.paper >= 80 ? 460 : 340),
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
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => PrintService.sharePdf(sale, st),
                icon: const Icon(Icons.share),
                label: const Text('Share PDF'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => PrintService.printSale(context, sale, st),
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

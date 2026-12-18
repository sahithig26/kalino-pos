import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'sales_page.dart';
import 'shell.dart';
import 'widgets.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final today = store
        .salesBetween(startOfDay(now), startOfDay(now).add(const Duration(days: 1)))
        .where((s) => !s.cancelled)
        .toList();
    final month = store
        .salesBetween(DateTime(now.year, now.month), DateTime(now.year, now.month + 1))
        .where((s) => !s.cancelled);

    int sum(Iterable<Sale> l) => l.fold(0, (a, s) => a + s.totals.total);
    int byMode(PayMode m) => sum(today.where((s) => s.mode == m));

    var toReceive = 0;
    for (final p in store.parties) {
      final b = store.partyBalance(p.id);
      if (b > 0) toReceive += b;
    }

    final cards = [
      _Card('Today\'s sales', money(sum(today)), '${today.length} bills',
          Icons.today, Colors.indigo),
      _Card('This month', money(sum(month)), '${month.length} bills',
          Icons.calendar_month, Colors.teal),
      _Card('Cash today', money(byMode(PayMode.cash)), '', Icons.payments_outlined,
          Colors.green),
      _Card('UPI + Card today', money(byMode(PayMode.upi) + byMode(PayMode.card)),
          '', Icons.qr_code_2, Colors.blue),
      _Card('Credit today', money(byMode(PayMode.credit)), '',
          Icons.schedule, Colors.orange),
      _Card('To receive (all)', money(toReceive), 'from customers',
          Icons.call_received, Colors.red),
    ];

    return AppPage(
      title: 'Dashboard',
      fab: FloatingActionButton.extended(
        onPressed: () => currentDest.value = Dest.newBill,
        icon: const Icon(Icons.add),
        label: const Text('New Bill'),
      ),
      body: MaxWidth(
        width: 1000,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: MediaQuery.sizeOf(context).width >= 700 ? 3 : 2,
            childAspectRatio: 1.6,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            children: cards,
          ),
          const SizedBox(height: 16),
          Row(children: [
            const Text('Recent bills',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const Spacer(),
            TextButton(
                onPressed: () => currentDest.value = Dest.sales,
                child: const Text('See all')),
          ]),
          if (store.sales.isEmpty)
            const EmptyState(Icons.receipt_long, 'No bills yet. Tap New Bill.')
          else
            Card(
              child: Column(children: [
                for (final s in store.sales.take(8)) SaleTile(s),
              ]),
            ),
          const SizedBox(height: 80),
        ]),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String title;
  final String value;
  final String sub;
  final IconData icon;
  final Color color;
  const _Card(this.title, this.value, this.sub, this.icon, this.color);

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.grey))),
              ]),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
              Text(sub, style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
      );
}

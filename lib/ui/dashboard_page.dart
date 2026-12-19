import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import '../cloud/cloud_sync.dart';
import '../print/bt_printer.dart';
import '../util/backup.dart';
import '../util/launch.dart';
import 'cloud_page.dart';
import 'sales_page.dart';
import 'shell.dart';
import 'widgets.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final today = spanFor(Range.today);
    final month = DateSpan(DateTime(now.year, now.month), today.to);

    List<Sale> salesIn(DateSpan s) => store.vouchers
        .where((v) => v.kind == VKind.sale && v.counts && s.has(v.dateTime))
        .toList();
    int sum(Iterable<Sale> l) => l.fold(0, (a, s) => a + s.totals.total);

    final t = salesIn(today);
    final mo = salesIn(month);
    int byMode(PayMode m) => sum(t.where((s) => s.mode == m));
    final expToday =
        store.expenses.where((e) => today.has(e.dateTime)).fold<int>(0, (a, e) => a + e.amount);
    final purToday = sum(store.vouchers
        .where((v) => v.kind == VKind.purchase && v.counts && today.has(v.dateTime)));
    final inToday = store.payments
        .where((p) => p.dir == PayDir.moneyIn && today.has(p.dateTime))
        .fold<int>(0, (a, p) => a + p.amount);

    var toReceive = 0, toPay = 0;
    for (final p in store.parties) {
      final b = store.partyBalance(p.id);
      if (b > 0) toReceive += b;
      if (b < 0) toPay -= b;
    }
    final low = store.lowStockItems;
    final running = store.openTables.fold<int>(0, (s, x) => s + x.gross);
    final recent = store.vouchers.where((v) => v.kind == VKind.sale).take(8).toList();

    Widget card(String title, String value, String sub, IconData icon, Color color,
            {Dest? go}) =>
        Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: go == null ? null : () => currentDest.value = go,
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
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
          ),
        );

    final cards = [
      card("Today's sales", money(sum(t)), '${t.length} bills', Icons.today, Colors.indigo,
          go: Dest.sales),
      card('This month', money(sum(mo)), '${mo.length} bills', Icons.calendar_month,
          Colors.teal, go: Dest.reports),
      card('Cash today', money(byMode(PayMode.cash)), 'UPI ${money(byMode(PayMode.upi))}',
          Icons.payments_outlined, Colors.green),
      card('Card / Credit today', money(byMode(PayMode.card)),
          'Credit ${money(byMode(PayMode.credit))}', Icons.credit_card, Colors.blue),
      card('Running tables', money(running), '${store.openTables.length} tables open',
          Icons.table_restaurant, Colors.deepPurple, go: Dest.tables),
      card('Expenses today', money(expToday), 'Purchases ${money(purToday)}',
          Icons.currency_rupee, Colors.red, go: Dest.expenses),
      card('To receive', money(toReceive), 'Received today ${money(inToday)}',
          Icons.call_received, Colors.orange, go: Dest.parties),
      card('To pay', money(toPay), low.isEmpty ? 'Stock OK' : '${low.length} items low on stock',
          Icons.call_made, low.isEmpty ? Colors.brown : Colors.red, go: Dest.parties),
    ];

    if (!store.canManage) {
      // Staff see only what they need at the counter.
      cards.removeRange(1, 2); // this month
      cards.removeRange(4, cards.length); // expenses, to receive, to pay
    }
    final width = MediaQuery.sizeOf(context).width;
    return AppPage(
      title: '1. Dashboard',
      actions: [
        if (store.settings.helpPhone.trim().isNotEmpty)
          TextButton.icon(
            onPressed: () => callPhone(store.settings.helpPhone.trim()),
            icon: const Icon(Icons.call, color: Colors.white),
            label: const Text('Help', style: TextStyle(color: Colors.white)),
          ),
        if (cloudSync?.connected == true)
          IconButton(
            tooltip: 'Sync now',
            icon: const Icon(Icons.sync),
            onPressed: () async {
              toast(context, 'Syncing…');
              final msg = await cloudSync!.syncNow();
              if (context.mounted) toast(context, msg);
            },
          ),
      ],
      fab: FloatingActionButton.extended(
        onPressed: () => currentDest.value = Dest.newBill,
        icon: const Icon(Icons.add),
        label: const Text('New Bill'),
      ),
      body: MaxWidth(
        width: 1100,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (cloudSync?.connected == true)
            ListenableBuilder(
              listenable: cloudSync!,
              builder: (context, _) {
                final c = cloudSync!;
                final t = c.lastSynced;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Icon(c.hasPending ? Icons.cloud_upload : Icons.cloud_done,
                        size: 16, color: c.hasPending ? Colors.orange : Colors.green),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c.hasPending
                            ? 'Waiting to upload…'
                            : t == null
                                ? c.status
                                : 'Last synced ${fmtDateTime(t)}',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ),
                  ]),
                );
              },
            ),
          if (BtPrinter.supported && store.settings.printerMac.isEmpty)
            Card(
              color: Colors.purple.shade50,
              child: ListTile(
                leading: const Icon(Icons.print),
                title: const Text('CONNECT PRINTER',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('Permission | Bluetooth | Choose printer'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => currentDest.value = Dest.settings,
              ),
            ),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: width >= 1100 ? 4 : (width >= 700 ? 3 : 2),
            childAspectRatio: 1.6,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            children: cards,
          ),
          if (cloudSync?.available == true && cloudSync?.user == null)
            Card(
              color: Colors.orange.shade50,
              child: ListTile(
                leading: Icon(Icons.cloud_off, color: Colors.orange.shade800),
                title: const Text('Cloud backup is OFF on this device'),
                subtitle: const Text('Sign in so your data is safe if this device is lost'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const CloudPage())),
              ),
            ),
          if (store.canManage && store.backupDue)
            Card(
              color: Colors.blue.shade50,
              child: ListTile(
                leading: Icon(Icons.backup_outlined, color: Colors.blue.shade800),
                title: Text(store.lastBackup == null
                    ? 'No backup file yet'
                    : 'Last backup was ${DateTime.now().difference(store.lastBackup!).inDays} days ago'),
                subtitle: const Text('Take a weekly backup and save it to Google Drive'),
                trailing: FilledButton(
                  onPressed: () async {
                    final err = await takeBackup(store);
                    if (context.mounted) toast(context, err ?? 'Backup saved');
                  },
                  child: const Text('Backup now'),
                ),
              ),
            ),
          if (low.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              color: Colors.red.shade50,
              child: ListTile(
                leading: Icon(Icons.warning_amber, color: Colors.red.shade700),
                title: const Text('Low stock'),
                subtitle: Text(
                    low.map((i) => '${i.name} (${store.stockOf(i.id)})').join(', '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                onTap: () => currentDest.value = Dest.items,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(children: [
            const Text('Recent bills',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const Spacer(),
            TextButton(
                onPressed: () => currentDest.value = Dest.sales, child: const Text('See all')),
          ]),
          if (recent.isEmpty)
            const EmptyState(Icons.receipt_long, 'No bills yet. Tap New Bill.')
          else
            for (final s in recent) _RecentBill(s),
          const SizedBox(height: 80),
        ]),
      ),
    );
  }
}

/// Recent bill with one-tap payment buttons (like EZO's UPI / CASH / CHEQUE).
class _RecentBill extends StatelessWidget {
  final Sale sale;
  const _RecentBill(this.sale);

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final v = store.voucherById(sale.id) ?? sale;
    final editable = !v.cancelled;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(children: [
        SaleTile(v),
        if (editable)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Row(children: [
              for (final m in const [PayMode.upi, PayMode.cash, PayMode.card, PayMode.cheque, PayMode.credit])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: v.mode == m
                        ? FilledButton(
                            style: FilledButton.styleFrom(
                                padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                            onPressed: () {},
                            child: Text(m.label, style: const TextStyle(fontSize: 12)),
                          )
                        : OutlinedButton(
                            style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                            onPressed: () async {
                              if (m == PayMode.credit && v.partyId == null) {
                                toast(context, 'Credit needs a customer. Edit the bill to add one.');
                                return;
                              }
                              await store.setVoucherMode(v, m);
                              if (context.mounted) {
                                toast(context, 'Bill ${v.no} marked as ${m.label}');
                              }
                            },
                            child: Text(m.label, style: const TextStyle(fontSize: 12)),
                          ),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}

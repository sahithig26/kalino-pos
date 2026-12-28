import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/receipt.dart';
import '../util/format.dart';
import 'kots_page.dart';
import 'sales_page.dart' show SaleDetailPage;
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// "Star the Bill / KOT": staff star today's bills or KOTs that were cancelled
/// or made by mistake; the owner reviews starred ones and deletes them.
class StarPage extends StatefulWidget {
  const StarPage({super.key});
  @override
  State<StarPage> createState() => _StarPageState();
}

class _StarPageState extends State<StarPage> {
  int _tab = 0; // 0 bills, 1 KOTs
  bool _starredOnly = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final today = startOfDay(DateTime.now());
    // Owner sees every starred one (any day); staff see today's.
    bool inScope(DateTime t, bool starred) =>
        (_starredOnly && store.isOwner) ? starred : !t.isBefore(today) && (!_starredOnly || starred);
    final bills = store.vouchers
        .where((v) => v.kind == VKind.sale && inScope(v.dateTime, v.starred))
        .toList();
    final kots = store.kots.where((k) => inScope(k.dateTime, k.starred)).toList();
    final starredCount =
        store.vouchers.where((v) => v.starred).length + store.kots.where((k) => k.starred).length;

    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: const EzoBar(title: 'Star the Bill / KOT'),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
          child: EzoTabs(
            labels: ['BILLS (${bills.length})', 'KOTS (${kots.length})'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
        SwitchListTile(
          dense: true,
          title: Text(store.isOwner
              ? 'Show starred only ($starredCount to check)'
              : 'Show starred only'),
          value: _starredOnly,
          onChanged: (v) => setState(() => _starredOnly = v),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
              store.isOwner
                  ? 'Staff star a bill or KOT when an order is cancelled or entered by mistake. '
                      'Check it and delete it here.'
                  : 'Tap ☆ on a bill or KOT that was cancelled or made by mistake. The owner will check it.',
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ),
        Expanded(
          child: _tab == 0
              ? (bills.isEmpty
                  ? const EmptyState(Icons.receipt_long_outlined, 'No bills')
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 30),
                      children: [for (final v in bills) _bill(context, store, v)]))
              : (kots.isEmpty
                  ? const EmptyState(Icons.print_outlined, 'No KOTs')
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 30),
                      children: [for (final k in kots) _kot(context, store, k)])),
        ),
      ]),
    );
  }

  Widget _starBtn(bool on, VoidCallback onTap) => IconButton(
        icon: Icon(on ? Icons.star : Icons.star_border, color: Colors.amber, size: 28),
        onPressed: onTap,
      );

  Widget _bill(BuildContext context, AppStore store, Sale v) => Card(
        color: v.starred ? const Color(0xFFFFF8E1) : Colors.white,
        child: ListTile(
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => SaleDetailPage(v))),
          title: Text('#${voucherNo(v, store.settings)}  ${v.partyName.isEmpty ? '' : v.partyName.toUpperCase()}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${fmtDateTime(v.dateTime)}  •  ${money(v.totals.total)}  •  ${v.payLabel}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            _starBtn(v.starred, () => store.setVoucherStar(v, !v.starred)),
            if (store.isOwner && v.starred)
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () async {
                  if (await confirm(context, 'Delete bill #${v.no}?',
                      'The bill and all its KOTs are removed. Restore from the recycle bin within 30 days.',
                      yes: 'Delete')) {
                    await store.deleteVoucher(v);
                  }
                },
              ),
          ]),
        ),
      );

  Widget _kot(BuildContext context, AppStore store, Kot k) => Card(
        color: k.starred ? const Color(0xFFFFF8E1) : Colors.white,
        child: ListTile(
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => KotDetailPage(k))),
          title: Text('KOT ${k.no}  ${k.label.toUpperCase()}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              '${fmtDateTime(k.dateTime)}  •  ${k.lines.map((l) => '${l.name} x ${l.qty}').join(', ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            _starBtn(k.starred, () => store.setKotStar(k, !k.starred)),
            if (store.isOwner && k.starred)
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () async {
                  if (await confirm(context, 'Delete KOT #${k.no}?',
                      'Removed from the KOT list. Restore from the recycle bin within 30 days.',
                      yes: 'Delete')) {
                    await store.deleteKot(k);
                  }
                },
              ),
          ]),
        ),
      );
}

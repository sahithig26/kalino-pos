import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import '../util/launch.dart';
import 'party_form.dart';
import 'payments_page.dart';
import 'sales_page.dart';
import 'widgets.dart';

class _Entry {
  final DateTime date;
  final String title;
  final int amount; // + increases what they owe you, - decreases
  final Sale? voucher;
  _Entry(this.date, this.title, this.amount, {this.voucher});
}

/// Party ledger: every bill and payment with a running balance.
class PartyDetailPage extends StatelessWidget {
  final String partyId;
  const PartyDetailPage(this.partyId, {super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final p = store.partyById(partyId);
    if (p == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Party deleted')));
    }
    final entries = <_Entry>[];
    for (final v in store.vouchers) {
      if (v.partyId != partyId || !v.counts) continue;
      final credit = v.mode == PayMode.credit;
      final sign = v.kind == VKind.purchase ? -1 : 1;
      entries.add(_Entry(
        v.dateTime,
        '${v.kind.label} #${v.no}  (${v.mode.label})',
        credit ? sign * v.totals.total : 0,
        voucher: v,
      ));
    }
    for (final pay in store.payments) {
      if (pay.partyId != partyId) continue;
      entries.add(_Entry(
        pay.dateTime,
        '${pay.dir.label} #${pay.no}  (${pay.mode.label})',
        pay.dir == PayDir.moneyIn ? -pay.amount : pay.amount,
      ));
    }
    entries.sort((a, b) => a.date.compareTo(b.date));
    final bal = store.partyBalance(partyId);
    var running = p.opening;
    final rows = <Widget>[];
    for (final e in entries) {
      running += e.amount;
      final cash = e.amount == 0 && e.voucher != null;
      rows.add(ListTile(
        dense: true,
        title: Text(e.title),
        subtitle: Text(fmtDateTime(e.date)),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              cash
                  ? '${money(e.voucher!.totals.total)} paid'
                  : '${e.amount > 0 ? '+' : '-'}${money(e.amount.abs())}',
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: cash
                      ? Colors.grey
                      : e.amount > 0
                          ? Colors.green.shade700
                          : Colors.red.shade700),
            ),
            Text('Bal ${money(running)}', style: const TextStyle(fontSize: 11)),
          ],
        ),
        onTap: e.voucher == null
            ? null
            : () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => SaleDetailPage(e.voucher!))),
      ));
    }

    String reminder() {
      final st = store.settings;
      return 'Hello ${p.name},\nThis is a gentle reminder from ${st.bizName}. '
          'Your pending balance is ${money(bal)}.'
          '${st.upiId.trim().isEmpty ? '' : '\nPay by UPI: ${st.upiId.trim()}'}'
          '\nThank you!';
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          IconButton(
            tooltip: 'Edit party',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => PartyFormPage(party: p))),
          ),
        ],
      ),
      body: MaxWidth(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          StatCard(
            bal > 0 ? 'They owe you' : (bal < 0 ? 'You owe them' : 'Balance'),
            money(bal.abs()),
            color: bal > 0
                ? Colors.green.shade700
                : (bal < 0 ? Colors.red.shade700 : null),
            sub: [
              p.type == PartyType.customer ? 'Customer' : 'Supplier',
              if (p.phone.isNotEmpty) p.phone,
              if (p.gstin.isNotEmpty) 'GSTIN ${p.gstin}',
            ].join('  •  '),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (p.type == PartyType.customer || store.canManage)
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => PaymentFormPage(
                      dir: p.type == PartyType.supplier ? PayDir.moneyOut : PayDir.moneyIn,
                      party: p))),
              icon: Icon(p.type == PartyType.supplier ? Icons.upload : Icons.download),
              label: Text(p.type == PartyType.supplier ? 'Make Payment' : 'Receive Payment'),
            ),
            if (bal > 0)
              OutlinedButton.icon(
                onPressed: () => openWhatsApp(p.phone, reminder()),
                icon: const Icon(Icons.chat),
                label: const Text('WhatsApp reminder'),
              ),
            if (p.phone.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => callPhone(p.phone),
                icon: const Icon(Icons.call),
                label: const Text('Call'),
              ),
          ]),
          const SizedBox(height: 16),
          const Text('Statement', style: TextStyle(fontWeight: FontWeight.bold)),
          ListTile(
            dense: true,
            title: const Text('Opening balance'),
            trailing: Text(money(p.opening)),
          ),
          const Divider(height: 1),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No bills or payments yet', textAlign: TextAlign.center),
            ),
          ...rows.reversed,
        ]),
      ),
    );
  }
}

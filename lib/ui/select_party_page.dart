import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'billing_page.dart';
import 'party_form.dart';
import 'shell.dart';
import 'theme.dart';

/// EZO "Select Party": shown when you tap SALE INVOICE.
/// Favourite parties first, then by category; parties with money due are red.
class SelectPartyPage extends StatefulWidget {
  final VKind kind;
  const SelectPartyPage({super.key, this.kind = VKind.sale});
  @override
  State<SelectPartyPage> createState() => _SelectPartyPageState();
}

class _SelectPartyPageState extends State<SelectPartyPage> {
  String _cat = '';
  String _q = '';
  late PartyType _type =
      widget.kind == VKind.purchase ? PartyType.supplier : PartyType.customer;

  void _pick(Party? p) {
    if (widget.kind == VKind.sale) {
      final d = quickDraft;
      if (p == null) {
        d.set(clearParty: true);
      } else {
        d.set(party: p.id);
        if (p.category == 'Tables') {
          d.table = p.name;
          d.set(type: OrderType.dineIn);
        }
      }
      Navigator.of(context).pop();
      currentDest.value = Dest.newBill;
    } else {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => BillingPage(kind: widget.kind, initialParty: p?.id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final q = _q.trim().toLowerCase();
    final all = store.parties
        .where((p) =>
            p.type == _type &&
            (_cat.isEmpty || p.category == _cat) &&
            (q.isEmpty || p.name.toLowerCase().contains(q) || p.phone.contains(q)))
        .toList();
    final groups = <String, List<Party>>{};
    for (final p in all.where((p) => p.favourite)) {
      groups.putIfAbsent('FAVOURITE PARTIES', () => []).add(p);
    }
    for (final p in all.where((p) => !p.favourite)) {
      groups.putIfAbsent(p.category.isEmpty ? 'NO CATEGORY' : p.category.toUpperCase(), () => []).add(p);
    }

    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: const EzoBar(title: 'Select Party'),
      body: ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 40), children: [
        Row(children: [
          Expanded(
            flex: 5,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: Colors.black26),
                  borderRadius: BorderRadius.circular(4)),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _cat,
                  isExpanded: true,
                  style: const TextStyle(fontSize: 15, color: Colors.black87),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Category')),
                    for (final c in store.partyCategories) DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => _cat = v ?? ''),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Ezo.purple,
                side: const BorderSide(color: Colors.black26),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () async {
                final p = await Navigator.of(context).push<Party>(MaterialPageRoute(
                    builder: (_) => PartyFormPage(initialType: _type)));
                if (p != null && mounted) _pick(p);
              },
              child: const Text('+ Party', style: TextStyle(fontSize: 16)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 6,
            child: TextField(
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                hintText: 'Search by Phone',
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(4)),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        EzoTabs(
          labels: const ['CUSTOMER', 'SUPPLIER'],
          index: _type == PartyType.customer ? 0 : 1,
          onChanged: (i) => setState(() => _type = i == 0 ? PartyType.customer : PartyType.supplier),
        ),
        const SizedBox(height: 6),
        Material(
          color: Colors.white,
          child: ListTile(
            leading: const Icon(Icons.person_off_outlined),
            title: Text(widget.kind == VKind.purchase ? 'No supplier' : 'Walk-in customer (no party)',
                style: const TextStyle(fontSize: 17)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pick(null),
          ),
        ),
        for (final g in groups.entries) ...[
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
            decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Ezo.purple, width: 1.2))),
            child: Text(g.key, style: const TextStyle(color: Ezo.purple, fontSize: 12)),
          ),
          for (final p in g.value) _row(store, p),
        ],
      ]),
    );
  }

  Widget _row(AppStore store, Party p) {
    final bal = store.partyBalance(p.id);
    final due = _type == PartyType.customer ? bal > 0 : bal < 0;
    final last = store.lastBillFor(p.id);
    String ago(DateTime t) {
      final d = DateTime.now().difference(t);
      if (d.inMinutes < 60) return '${d.inMinutes} min ago';
      if (d.inHours < 24) return '${d.inHours} hours ago';
      return '${d.inDays} days ago';
    }

    final fg = due ? Colors.black87 : Colors.black87;
    final sub = due ? Colors.white60 : Colors.black54;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: due ? const Color(0xFFFF0016) : Colors.white,
        child: InkWell(
          onTap: () => _pick(p),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name.toUpperCase(), style: TextStyle(fontSize: 18, color: fg)),
                  Text(p.phone.isEmpty ? 'Phone Unavailable' : p.phone,
                      style: TextStyle(fontSize: 14, color: sub)),
                  Text(p.category.isEmpty ? 'Type: REGULAR' : 'Type: ${p.category.toUpperCase()}',
                      style: TextStyle(fontSize: 14, color: sub)),
                ]),
              ),
              if (due)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                        border: Border.all(color: Ezo.purple.withValues(alpha: .6)),
                        borderRadius: BorderRadius.circular(3)),
                    child: Text('₹${money(bal.abs(), symbol: false).replaceAll(',', '')}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                  if (last != null)
                    Text(ago(last), style: TextStyle(fontSize: 13, color: sub)),
                ]),
            ]),
          ),
        ),
      ),
    );
  }
}

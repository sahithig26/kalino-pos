import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'billing_page.dart';
import 'party_form.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Sale screen / tables: every party is a table. Running ones are red with
/// amount and "x min ago". Tap to bill; the split icon on a running one opens
/// Shift/Split. The owner holds and drags a table to change the order.
class SelectPartyPage extends StatefulWidget {
  final bool asTab;
  const SelectPartyPage({super.key, this.asTab = false});
  @override
  State<SelectPartyPage> createState() => _SelectPartyPageState();
}

class _SelectPartyPageState extends State<SelectPartyPage> {
  String _q = '';
  bool _searching = false;

  static String ago(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ${d.inMinutes % 60} min ago';
    return '${d.inDays} days ago';
  }

  Future<void> _open(AppStore store, String key, {String? partyId}) async {
    final t = store.tableOrder(key);
    if (t != null && t.lockedByOther(store.deviceId)) {
      final ok = await confirm(
          context,
          '${store.orderLabel(key)} is open on ${t.lockedLabel}',
          'Someone may be adding items there right now. If you both edit, '
              'one person\'s items can be lost. Open anyway?',
          yes: 'Open anyway');
      if (!ok || !mounted) return;
    }
    final order = store.startTable(key);
    order.partyId ??= partyId;
    if (order.lines.isEmpty) order.startedAt = DateTime.now().millisecondsSinceEpoch;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillingPage(table: order)));
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final parties = store.orderedParties(store.parties.where((p) => p.type == PartyType.customer));
    final q = _q.trim().toLowerCase();
    final shown = q.isEmpty ? parties : parties.where((p) => p.name.toLowerCase().contains(q)).toList();
    final ids = {for (final p in parties) p.id};
    // Older open orders not tied to a party (e.g. "Hold 1", "Table 3").
    // Parts made with SPLIT ("TABLE 1-B") are listed under their own table instead.
    final extra = store.openTables
        .where((t) => (t.lines.isNotEmpty || t.part) && !ids.contains(t.table))
        .toList()
      ..sort((a, b) => a.table.compareTo(b.table));
    final shownIds = {for (final p in shown) p.id};
    final others = extra.where((t) => !shownIds.contains(t.partyId)).toList();
    final running = store.openTables.where((t) => t.lines.isNotEmpty).length;

    final actions = <Widget>[
      IconButton(
        icon: Icon(_searching ? Icons.close : Icons.search, size: 26),
        onPressed: () => setState(() {
          _searching = !_searching;
          if (!_searching) _q = '';
        }),
      ),
    ];

    final byId = {for (final p in shown) p.id: p};
    final body = DragList(
      ids: [for (final p in shown) p.id],
      enabled: store.isOwner,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 40),
      onOrder: (ids) {
        store.setPartyOrder(
            mergeOrder([for (final p in store.orderedParties(store.parties)) p.id], ids));
        setState(() {});
      },
      header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text('$running running',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
          if (store.isOwner)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Ezo.purple,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
              onPressed: () async {
                final p = await Navigator.of(context).push<Party>(
                    MaterialPageRoute(builder: (_) => const PartyFormPage()));
                if (p != null && mounted) await _open(store, p.id, partyId: p.id);
              },
              child: const Text('+ Party'),
            ),
        ]),
        if (_searching)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              autofocus: true,
              decoration: ezoField('Search table / party'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
        const SizedBox(height: 4),
        if (shown.isEmpty)
          EmptyState(Icons.table_restaurant_outlined,
              store.isOwner ? 'No parties yet. Tap "+ Party" to add tables.' : 'No parties yet'),
        if (store.isOwner && shown.length > 1) const DragHint(),
      ]),
      builder: (id) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _row(store, id, byId[id]!.name, partyId: id),
        for (final t in extra.where((t) => t.partyId == id))
          Padding(
            padding: const EdgeInsets.only(left: 22),
            child: _row(store, t.table, store.orderLabel(t.table)),
          ),
      ]),
      footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (others.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 14, 6, 2),
            child: Text('OTHER OPEN ORDERS', style: TextStyle(color: Ezo.purple, fontSize: 12)),
          ),
          for (final t in others) _row(store, t.table, store.orderLabel(t.table)),
        ],
      ]),
    );

    if (widget.asTab) {
      return AppPage(title: 'Select Party', actions: actions, body: body);
    }
    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoBar(title: 'Select Party', actions: actions),
      body: body,
    );
  }

  Widget _row(AppStore store, String key, String name, {String? partyId}) {
    final t = store.tableOrder(key);
    final busy = t != null && t.lines.isNotEmpty;
    final emptyPart = t != null && t.part && !busy;
    final fg = busy ? Colors.white : Colors.black87;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: busy ? const Color(0xFFE53935) : Colors.white,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: () => _open(store, key, partyId: partyId),
          // For the owner, holding a table drags it; the split icon opens this menu.
          onLongPress:
              busy && (partyId == null || !store.isOwner) ? () => _menu(store, t!) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(children: [
              Expanded(
                child: Text(name.toUpperCase(),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: fg)),
              ),
              if (busy)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                        color: Colors.white, borderRadius: BorderRadius.circular(3)),
                    child: Text(money(t!.gross),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 2),
                  Text(ago(t!.startedAt), style: const TextStyle(fontSize: 12, color: Colors.white)),
                  if (t!.lockedByOther(store.deviceId))
                    Text('open on ${t!.lockedLabel}',
                        style: const TextStyle(fontSize: 11, color: Colors.yellowAccent))
                  else if (t!.unsent.isNotEmpty && !store.isOnlineOrder(t!.partyId ?? t!.table))
                    const Text('KOT not sent yet',
                        style: TextStyle(fontSize: 11, color: Colors.yellowAccent)),
                ]),
              if (emptyPart) ...[
                const Text('New order', style: TextStyle(fontSize: 13, color: Ezo.purple)),
                IconButton(
                  tooltip: 'Remove this part',
                  icon: const Icon(Icons.close, color: Colors.black54),
                  onPressed: () {
                    if (t!.lockedByOther(store.deviceId)) {
                      toast(context, '${store.orderLabel(key)} is open on ${t!.lockedLabel}');
                    } else {
                      store.closeTable(t!);
                    }
                  },
                ),
              ],
              if (busy)
                IconButton(
                  tooltip: 'Split / shift table',
                  icon: const Icon(Icons.call_split, color: Colors.white),
                  onPressed: () => _menu(store, t!),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _menu(AppStore store, TableOrder t) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(store.orderLabel(t.table).toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            subtitle: Text('${t.lines.length} items  •  ${money(t.gross)}'),
          ),
          ListTile(
            leading: const Icon(Icons.east),
            title: const Text('Shift table'),
            subtitle: const Text('Move the whole order to a free table'),
            onTap: () => Navigator.pop(c, 'shift'),
          ),
          ListTile(
            leading: const Icon(Icons.call_split),
            title: const Text('Split table'),
            subtitle: const Text('Make a new empty part of this table for another order'),
            onTap: () => Navigator.pop(c, 'split'),
          ),
        ]),
      ),
    );
    if (!mounted || a == null) return;
    if (a == 'shift') await _shift(store, t);
    if (a == 'split') {
      final p = await store.addTablePart(t);
      if (mounted) toast(context, '${store.orderLabel(p.table)} is ready for a new order');
    }
  }

  Future<void> _shift(AppStore store, TableOrder t) async {
    final to = await _pick(context, store, 'Shift ${store.orderLabel(t.table)} to…', freeOnly: true, except: t.table);
    if (to == null) return;
    final ok = await store.shiftTable(t, to);
    if (mounted) toast(context, ok ? 'Moved to ${store.orderLabel(to)}' : 'That table is not free');
  }
}

Future<String?> _pick(BuildContext context, AppStore store, String title,
    {required bool freeOnly, required String except}) {
  final list =
      store.orderedParties(store.parties.where((p) => p.type == PartyType.customer)).where((p) {
    if (p.id == except) return false;
    final o = store.tableOrder(p.id);
    return !freeOnly || o == null || o.lines.isEmpty;
  }).toList();
  return showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        if (list.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('No other tables available.')),
        for (final p in list)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, p.id),
            child: Text(
                p.name.toUpperCase() +
                    ((store.tableOrder(p.id)?.lines.isNotEmpty ?? false) ? '  (running)' : ''),
                style: const TextStyle(fontSize: 15)),
          ),
      ],
    ),
  );
}

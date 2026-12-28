import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import '../print/print_service.dart';
import 'billing_page.dart';
import 'party_form.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Sale screen / tables: every party is a table. Running ones are red with
/// amount and "x min ago". Tap to bill; long-press a running one to Shift/Split.
class SelectPartyPage extends StatefulWidget {
  final bool asTab;
  const SelectPartyPage({super.key, this.asTab = false});
  @override
  State<SelectPartyPage> createState() => _SelectPartyPageState();
}

class _SelectPartyPageState extends State<SelectPartyPage> {
  String _q = '';
  bool _searching = false;
  bool _arrange = false;
  List<Party>? _order;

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
    final extra = store.openTables.where((t) => t.lines.isNotEmpty && !ids.contains(t.table)).toList()
      ..sort((a, b) => a.table.compareTo(b.table));
    final shownIds = {for (final p in shown) p.id};
    final others = extra.where((t) => !shownIds.contains(t.partyId)).toList();
    final running = store.openTables.where((t) => t.lines.isNotEmpty).length;

    final actions = <Widget>[
      if (!_arrange)
        IconButton(
          icon: Icon(_searching ? Icons.close : Icons.search, size: 26),
          onPressed: () => setState(() {
            _searching = !_searching;
            if (!_searching) _q = '';
          }),
        ),
      if (store.isOwner)
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () async {
            if (_arrange && _order != null) {
              await store.setPartyOrder([for (final p in _order!) p.id]);
            }
            setState(() {
              _arrange = !_arrange;
              _order = _arrange ? List.of(parties) : null;
            });
          },
          child: Text(_arrange ? 'SAVE' : 'ARRANGE'),
        ),
    ];

    final body = _arrange
        ? Column(children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Text('Drag ≡ to move a table up or down, then tap SAVE.',
                  style: TextStyle(fontSize: 13, color: Colors.black54)),
            ),
            Expanded(
              child: ReorderableListView(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 30),
                onReorder: (a, b) => setState(() {
                  if (b > a) b--;
                  _order!.insert(b, _order!.removeAt(a));
                }),
                children: [
                  for (final p in _order!)
                    Card(
                      key: ValueKey(p.id),
                      child: ListTile(
                        dense: true,
                        title: Text(p.name.toUpperCase(), style: const TextStyle(fontSize: 15)),
                        trailing: const Icon(Icons.drag_handle),
                      ),
                    ),
                ],
              ),
            ),
          ])
        : ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 40), children: [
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
            for (final p in shown) ...[
              _row(store, p.id, p.name, partyId: p.id),
              for (final t in extra.where((t) => t.partyId == p.id))
                Padding(
                  padding: const EdgeInsets.only(left: 22),
                  child: _row(store, t.table, store.orderLabel(t.table)),
                ),
            ],
            if (others.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(6, 14, 6, 2),
                child: Text('OTHER OPEN ORDERS', style: TextStyle(color: Ezo.purple, fontSize: 12)),
              ),
              for (final t in others) _row(store, t.table, store.orderLabel(t.table)),
            ],
          ]);

    if (widget.asTab) {
      return AppPage(title: _arrange ? 'Arrange Tables' : 'Select Party', actions: actions, body: body);
    }
    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoBar(title: _arrange ? 'Arrange Tables' : 'Select Party', actions: actions),
      body: body,
    );
  }

  Widget _row(AppStore store, String key, String name, {String? partyId}) {
    final t = store.tableOrder(key);
    final busy = t != null && t.lines.isNotEmpty;
    final fg = busy ? Colors.white : Colors.black87;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: busy ? const Color(0xFFE53935) : Colors.white,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: () => _open(store, key, partyId: partyId),
          onLongPress: busy ? () => _menu(store, t!) : null,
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
            subtitle: const Text('Separate bills: move some items to a new part or another table'),
            onTap: () => Navigator.pop(c, 'split'),
          ),
        ]),
      ),
    );
    if (!mounted || a == null) return;
    if (a == 'shift') await _shift(store, t);
    if (a == 'split') await splitTableFlow(context, store, t);
  }

  Future<void> _shift(AppStore store, TableOrder t) async {
    final to = await _pick(context, store, 'Shift ${store.orderLabel(t.table)} to…', freeOnly: true, except: t.table);
    if (to == null) return;
    final ok = await store.shiftTable(t, to);
    if (mounted) toast(context, ok ? 'Moved to ${store.orderLabel(to)}' : 'That table is not free');
  }
}

Future<String?> _pick(BuildContext context, AppStore store, String title,
    {required bool freeOnly, required String except, String? newPart}) {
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
        if (newPart != null)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, newPart),
            child: Text('+ NEW:  $newPart',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w800, color: Ezo.purple)),
          ),
        if (list.isEmpty && newPart == null)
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

/// Split a running table: choose items, then a new part ("TABLE 1-B") or another
/// table. Items not yet sent go to the kitchen first. Returns true when done.
Future<bool> splitTableFlow(BuildContext context, AppStore store, TableOrder t) async {
  final move = {for (final l in t.lines) l.itemId: 0};
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text('Split ${store.orderLabel(t.table)}'),
        content: SizedBox(
          width: 340,
          child: ListView(shrinkWrap: true, children: [
            const Text('Choose how many of each item to move:',
                style: TextStyle(fontSize: 13, color: Colors.black54)),
            for (final l in t.lines)
              Row(children: [
                Expanded(child: Text('${l.name}  (${l.qty})', style: const TextStyle(fontSize: 14))),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: move[l.itemId]! > 0
                      ? () => set(() => move[l.itemId] = move[l.itemId]! - 1)
                      : null,
                ),
                SizedBox(
                    width: 24,
                    child: Text('${move[l.itemId]}',
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 15))),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: move[l.itemId]! < l.qty
                      ? () => set(() => move[l.itemId] = move[l.itemId]! + 1)
                      : null,
                ),
              ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: move.values.any((v) => v > 0) ? () => Navigator.pop(c, true) : null,
            child: const Text('Next'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  final to = await _pick(context, store, 'Move selected items to…',
      freeOnly: false, except: t.table, newPart: store.nextSplitName(t));
  if (to == null) return false;
  Kot? kot;
  if (t.unsent.isNotEmpty || t.note.trim().isNotEmpty) kot = await store.sendTableKot(t);
  await store.splitTable(t, move, to);
  if (!context.mounted) return true;
  toast(context, 'Items moved to ${store.orderLabel(to)}${kot == null ? '' : '  •  KOT ${kot.no} sent'}');
  if (kot != null && store.flag('printOnSave') == true) {
    await PrintService.printKot(context, kot, store.settings);
  }
  return true;
}

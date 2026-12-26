import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'billing_page.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

String tableLabel(String name) => int.tryParse(name) != null ? 'Table $name' : name;

/// Table grid: free tables are plain, running orders show amount and time.
/// Long-press a running table to Shift or Split it; ARRANGE reorders the boxes.
class TablesPage extends StatefulWidget {
  const TablesPage({super.key});
  @override
  State<TablesPage> createState() => _TablesPageState();
}

class _TablesPageState extends State<TablesPage> {
  bool _arrange = false;
  List<String>? _order;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final names = store.tableNames;
    final running = store.openTables.fold<int>(0, (s, t) => s + t.gross);

    return AppPage(
      title: _arrange ? 'Arrange Tables' : 'Tables',
      actions: [
        if (store.canManage)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () async {
              if (_arrange && _order != null) await store.setTableOrder(_order!);
              setState(() {
                _arrange = !_arrange;
                _order = _arrange ? List.of(names) : null;
              });
            },
            child: Text(_arrange ? 'SAVE' : 'ARRANGE'),
          ),
      ],
      body: _arrange ? _arrangeList() : _grid(context, store, names, running),
    );
  }

  /// Drag tables up and down to change their order.
  Widget _arrangeList() => Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Text('Drag ≡ to move a table up or down, then tap SAVE.',
              style: TextStyle(fontSize: 13, color: Colors.black54)),
        ),
        Expanded(
          child: ReorderableListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 30),
            onReorder: (a, b) => setState(() {
              if (b > a) b--;
              _order!.insert(b, _order!.removeAt(a));
            }),
            children: [
              for (final n in _order!)
                Card(
                  key: ValueKey(n),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.table_restaurant, color: Ezo.purple),
                    title: Text(tableLabel(n), style: const TextStyle(fontSize: 15)),
                    trailing: const Icon(Icons.drag_handle),
                  ),
                ),
            ],
          ),
        ),
      ]);

  Widget _grid(BuildContext context, AppStore store, List<String> names, int running) {
    final scheme = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Row(children: [
          Text('${store.openTables.length} running',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const Spacer(),
          Text('Running total ${money(running)}'),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text('Tap a table to take its order. Long-press a running table to Shift or Split it.',
            style: TextStyle(fontSize: 12, color: Colors.grey)),
      ),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 130,
            mainAxisExtent: 96,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: names.length,
          itemBuilder: (context, i) {
            final name = names[i];
            final t = store.tableOrder(name);
            final busy = t != null && t.lines.isNotEmpty;
            final unsent = t?.unsent.isNotEmpty ?? false;
            final mins = t == null
                ? 0
                : DateTime.now()
                    .difference(DateTime.fromMillisecondsSinceEpoch(t.startedAt))
                    .inMinutes;
            return Material(
              color: busy ? scheme.primary : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onLongPress: busy ? () => _tableMenu(context, store, t!) : null,
                onTap: () => _open(context, store, name, t),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.table_restaurant,
                            size: 16, color: busy ? Colors.white : Colors.grey),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(tableLabel(name),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: busy ? Colors.white : null)),
                        ),
                      ]),
                      const Spacer(),
                      if (busy) ...[
                        Text(money(t!.gross),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                        if (t!.lockedByOther(store.deviceId))
                          Text('Open on ${t!.lockedLabel}',
                              style: const TextStyle(color: Colors.amberAccent, fontSize: 10)),
                        Text('$mins min${unsent ? '  •  KOT pending' : ''}',
                            style: TextStyle(
                                color: unsent ? Colors.amberAccent : Colors.white70, fontSize: 11)),
                      ] else
                        const Text('Free', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Future<void> _open(BuildContext context, AppStore store, String name, TableOrder? t) async {
    if (t != null && t.lockedByOther(store.deviceId)) {
      final ok = await confirm(
          context,
          '${tableLabel(name)} is open on ${t.lockedLabel}',
          'Someone may be adding items there right now. If you both edit, '
              'one person\'s items can be lost. Open anyway?',
          yes: 'Open anyway');
      if (!ok || !context.mounted) return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => BillingPage(table: store.startTable(name))));
  }

  Future<void> _tableMenu(BuildContext context, AppStore store, TableOrder t) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(tableLabel(t.table),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            subtitle: Text('${t.lines.length} items  •  ${money(t.gross)}'),
          ),
          ListTile(
            leading: const Icon(Icons.east),
            title: const Text('Shift table'),
            subtitle: const Text('Move the whole order to an empty table'),
            onTap: () => Navigator.pop(c, 'shift'),
          ),
          ListTile(
            leading: const Icon(Icons.call_split),
            title: const Text('Split table'),
            subtitle: const Text('Move some items to another table'),
            onTap: () => Navigator.pop(c, 'split'),
          ),
        ]),
      ),
    );
    if (!context.mounted || a == null) return;
    if (a == 'shift') await _shift(context, store, t);
    if (a == 'split') await _split(context, store, t);
  }

  Future<String?> _pickTable(BuildContext context, AppStore store, String title,
      {required bool freeOnly, required String except}) {
    final names = store.tableNames.where((n) {
      if (n == except) return false;
      final o = store.tableOrder(n);
      return !freeOnly || o == null || o.lines.isEmpty;
    }).toList();
    return showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(title),
        children: [
          if (names.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No tables available. Add more tables in Settings.'),
            ),
          SizedBox(
            width: 300,
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in names)
                ActionChip(
                  label: Text(tableLabel(n) +
                      ((store.tableOrder(n)?.lines.isNotEmpty ?? false) ? ' (running)' : '')),
                  onPressed: () => Navigator.pop(c, n),
                ),
            ]),
          ),
        ],
      ),
    );
  }

  Future<void> _shift(BuildContext context, AppStore store, TableOrder t) async {
    final to = await _pickTable(context, store, 'Shift ${tableLabel(t.table)} to…',
        freeOnly: true, except: t.table);
    if (to == null) return;
    final ok = await store.shiftTable(t, to);
    if (context.mounted) {
      toast(context, ok ? 'Moved to ${tableLabel(to)}' : '${tableLabel(to)} is not free');
    }
  }

  Future<void> _split(BuildContext context, AppStore store, TableOrder t) async {
    final move = {for (final l in t.lines) l.itemId: 0};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('Split ${tableLabel(t.table)}'),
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
                    onPressed: move[l.itemId]! > 0 ? () => set(() => move[l.itemId] = move[l.itemId]! - 1) : null,
                  ),
                  SizedBox(
                      width: 24,
                      child: Text('${move[l.itemId]}',
                          textAlign: TextAlign.center, style: const TextStyle(fontSize: 15))),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed:
                        move[l.itemId]! < l.qty ? () => set(() => move[l.itemId] = move[l.itemId]! + 1) : null,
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
    if (ok != true || !context.mounted) return;
    final to = await _pickTable(context, store, 'Move selected items to…',
        freeOnly: false, except: t.table);
    if (to == null) return;
    await store.splitTable(t, move, to);
    if (context.mounted) toast(context, 'Items moved to ${tableLabel(to)}');
  }
}

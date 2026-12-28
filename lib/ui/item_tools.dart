import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Drag items up and down. The order is used on the billing screen and
/// in the item-wise sale report.
class ArrangeItemsPage extends StatefulWidget {
  const ArrangeItemsPage({super.key});
  @override
  State<ArrangeItemsPage> createState() => _ArrangeItemsPageState();
}

class _ArrangeItemsPageState extends State<ArrangeItemsPage> {
  List<Item>? _order;
  String? _first; // tapped item, waiting for the one to swap with

  void _tap(Item i) => setState(() {
        if (_first == null || _first == i.id) {
          _first = _first == i.id ? null : i.id;
          return;
        }
        final a = _order!.indexWhere((x) => x.id == _first);
        final b = _order!.indexWhere((x) => x.id == i.id);
        final keep = _order![a];
        _order![a] = _order![b];
        _order![b] = keep;
        _first = null;
      });

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    _order ??= store.orderedItems(store.items);
    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoBar(title: 'Swap / Arrange Items', actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () async {
            await store.setItemOrder([for (final i in _order!) i.id]);
            if (context.mounted) {
              toast(context, 'Item order saved');
              Navigator.of(context).pop();
            }
          },
          child: const Text('SAVE'),
        ),
      ]),
      body: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Text(
              'Tap one item, then another, to swap their places. Or drag ≡ to move an item. '
              'Then tap SAVE. The item-wise sale report and billing both use this order.',
              style: TextStyle(fontSize: 13, color: Colors.black54)),
        ),
        Expanded(
          child: ReorderableListView(
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 30),
            onReorder: (a, b) => setState(() {
              if (b > a) b--;
              _order!.insert(b, _order!.removeAt(a));
            }),
            children: [
              for (final (n, i) in _order!.indexed)
                Card(
                  key: ValueKey(i.id),
                  color: _first == i.id ? const Color(0xFFFFE082) : Colors.white,
                  child: ListTile(
                    dense: true,
                    title: Text(i.name, style: const TextStyle(fontSize: 15)),
                    subtitle: Text(i.category),
                    onTap: () => _tap(i),
                    trailing: ReorderableDragStartListener(
                      index: n,
                      child: const Padding(
                          padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle, size: 28)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

/// Set "how many biryanis" for every item in one place
/// (Single 1, Plate 2, Family 4, Jumbo 6, Extra piece 1; others 0).
class BiryaniCountsPage extends StatefulWidget {
  const BiryaniCountsPage({super.key});
  @override
  State<BiryaniCountsPage> createState() => _BiryaniCountsPageState();
}

class _BiryaniCountsPageState extends State<BiryaniCountsPage> {
  final _ctl = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final items = store.orderedItems(store.items);
    for (final i in items) {
      _ctl.putIfAbsent(
          i.id, () => TextEditingController(text: i.biryaniCount == 0 ? '' : '${i.biryaniCount}'));
    }
    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoBar(title: 'Biryani Counts', actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () async {
            var changed = 0;
            for (final i in items) {
              final n = int.tryParse(_ctl[i.id]!.text.trim()) ?? 0;
              if (n != i.biryaniCount) {
                i.biryaniCount = n < 0 ? 0 : n;
                await store.saveItem(i);
                changed++;
              }
            }
            if (context.mounted) {
              toast(context, changed == 0 ? 'No changes' : 'Saved $changed items');
              Navigator.of(context).pop();
            }
          },
          child: const Text('SAVE'),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 40), children: [
        const Text(
            'How many biryanis does 1 of this item use? Example: Single 1, Plate 2, Family 4, '
            'Jumbo 6, Extra piece 1. Leave empty (0) for drinks and other items. '
            'The home card "Biryanis Out/In" counts from KOTs and Swiggy bills using these numbers.',
            style: TextStyle(fontSize: 13, color: Colors.black54)),
        const SizedBox(height: 8),
        for (final i in items)
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    Text(i.category, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                ),
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: _ctl[i.id],
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(isDense: true, hintText: '0'),
                  ),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

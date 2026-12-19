import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'shell.dart';
import 'widgets.dart';

class ItemsPage extends StatefulWidget {
  const ItemsPage({super.key});
  @override
  State<ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends State<ItemsPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final q = _q.toLowerCase();
    final list = store.items
        .where((i) => q.isEmpty ||
            i.name.toLowerCase().contains(q) ||
            i.category.toLowerCase().contains(q))
        .toList();

    final children = <Widget>[];
    String? lastCat;
    for (final i in list) {
      if (i.category != lastCat) {
        lastCat = i.category;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(i.category,
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary)),
        ));
      }
      children.add(ListTile(
        leading: VegMark(i.veg),
        title: Text(i.name,
            style: TextStyle(
                color: i.active ? null : Colors.grey,
                decoration: i.active ? null : TextDecoration.lineThrough)),
        subtitle: Text([
          'GST ${i.gst}%',
          if (i.trackStock) 'Stock ${store.stockOf(i.id)}',
          if (!i.active) 'hidden',
        ].join('  •  '),
            style: TextStyle(
                color: i.trackStock && store.stockOf(i.id) <= i.lowStock
                    ? Colors.red.shade700
                    : null)),
        trailing: Text(money(i.price), style: const TextStyle(fontSize: 15)),
        onTap: !store.canManage
            ? null
            : () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => ItemFormPage(item: i))),
      ));
    }

    return AppPage(
      title: '10. Item List (${store.items.length})',
      fab: !store.canManage
          ? null
          : FloatingActionButton.extended(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ItemFormPage())),
        icon: const Icon(Icons.add),
        label: const Text('Add Item'),
      ),
      body: MaxWidth(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Search items'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(Icons.restaurant_menu, 'No items yet')
                : ListView(
                    padding: const EdgeInsets.only(bottom: 88),
                    children: children),
          ),
        ]),
      ),
    );
  }
}

class ItemFormPage extends StatefulWidget {
  final Item? item;
  const ItemFormPage({super.key, this.item});
  @override
  State<ItemFormPage> createState() => _ItemFormPageState();
}

class _ItemFormPageState extends State<ItemFormPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _cat = TextEditingController(text: widget.item?.category ?? '');
  late final _price = TextEditingController(
      text: widget.item == null ? '' : paiseToInput(widget.item!.price));
  late final _cost = TextEditingController(
      text: (widget.item?.cost ?? 0) == 0 ? '' : paiseToInput(widget.item!.cost));
  late final _opening =
      TextEditingController(text: '${widget.item?.openingStock ?? 0}');
  late final _low = TextEditingController(text: '${widget.item?.lowStock ?? 0}');
  late bool _track = widget.item?.trackStock ?? false;
  late int _gst = widget.item?.gst ?? 5;
  late bool _veg = widget.item?.veg ?? true;
  late bool _active = widget.item?.active ?? true;

  @override
  void dispose() {
    _name.dispose();
    _cat.dispose();
    _price.dispose();
    _cost.dispose();
    _opening.dispose();
    _low.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final store = StoreScope.read(context);
    final item = Item(
      id: widget.item?.id ?? newId(),
      name: _name.text.trim(),
      category: _cat.text.trim().isEmpty ? 'General' : _cat.text.trim(),
      price: parsePaise(_price.text) ?? 0,
      cost: parsePaise(_cost.text) ?? 0,
      gst: _gst,
      veg: _veg,
      active: _active,
      trackStock: _track,
      openingStock: int.tryParse(_opening.text.trim()) ?? 0,
      lowStock: int.tryParse(_low.text.trim()) ?? 0,
    );
    await store.saveItem(item);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final editing = widget.item != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit Item' : 'Add Item'),
        actions: [
          if (editing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, 'Delete item?',
                    'Old bills keep their copy of this item.', yes: 'Delete')) {
                  await store.deleteItem(widget.item!.id);
                  if (mounted) Navigator.of(context).pop();
                }
              },
            ),
        ],
      ),
      body: MaxWidth(
        width: 560,
        child: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
              controller: _name,
              autofocus: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Item name *'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Sale price (₹) *'),
              validator: (v) {
                final p = parsePaise(v ?? '');
                if (p == null || p <= 0) return 'Enter a price';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cat,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Category', hintText: 'e.g. Biryani, Starters'),
            ),
            if (store.categories.isNotEmpty)
              Wrap(spacing: 6, children: [
                for (final c in store.categories)
                  ActionChip(
                    label: Text(c),
                    onPressed: () => setState(() => _cat.text = c),
                  ),
              ]),
            const SizedBox(height: 16),
            const Text('GST rate'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final g in const [0, 5, 12, 18, 28])
                ChoiceChip(
                  label: Text('$g%'),
                  selected: _gst == g,
                  onSelected: (_) => setState(() => _gst = g),
                ),
            ]),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Veg'),
              value: _veg,
              onChanged: (v) => setState(() => _veg = v),
            ),
            const SizedBox(height: 4),
            TextFormField(
              controller: _cost,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Purchase price (₹, optional)',
                  helperText: 'Used in purchase bills and profit report'),
              validator: (v) => parsePaise(v ?? '') == null ? 'Enter a number' : null,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Track stock'),
              subtitle: Text(widget.item == null || !_track
                  ? 'For bottles, packed items, raw material'
                  : 'Current stock: ${store.stockOf(widget.item!.id)}'),
              value: _track,
              onChanged: (v) => setState(() => _track = v),
            ),
            if (_track)
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _opening,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    decoration: const InputDecoration(labelText: 'Opening stock'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _low,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Low stock alert at'),
                  ),
                ),
              ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show in billing'),
              subtitle: const Text('Turn off when an item is not available'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _save,
              child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12), child: Text('Save')),
            ),
          ]),
        ),
      ),
    );
  }
}

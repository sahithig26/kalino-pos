import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/file_save.dart';
import '../util/format.dart';
import 'item_tools.dart';
import 'parties_page.dart' show CategoryRow, EzoFilterBox, askText;
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

const itemUnits = ['PCS', 'PLATE', 'BOWL', 'GLASS', 'BOTTLE', 'KG', 'GM', 'LTR', 'ML', 'BOX', 'PACK'];

/// EZO "Item List": INVENTORY / CATEGORIES tabs, filter, item cards.
class ItemsPage extends StatefulWidget {
  const ItemsPage({super.key});
  @override
  State<ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends State<ItemsPage> {
  int _tab = 0;
  String _filter = 'All';
  String _q = '';
  bool _searching = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cats = store.categories;
    final q = _q.toLowerCase();
    final list = store.items.where((i) {
      final f = switch (_filter) {
        'All' => true,
        'Favourites' => i.favourite,
        'Low stock' => i.trackStock && store.stockOf(i.id) <= i.lowStock,
        'Hidden' => !i.active,
        _ => i.category == _filter,
      };
      return f && (q.isEmpty || i.name.toLowerCase().contains(q) || i.barcode.contains(q));
    }).toList()
      ..sort((a, b) => (b.favourite ? 1 : 0) - (a.favourite ? 1 : 0));

    return AppPage(
      title: _tab == 0 ? 'Item List' : 'Item Categories List',
      actions: [
        if (store.isOwner)
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            onSelected: (v) => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => v == 'arrange' ? const ArrangeItemsPage() : const BiryaniCountsPage())),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'arrange', child: Text('Arrange items (drag order)')),
              PopupMenuItem(value: 'biryani', child: Text('Biryani counts')),
            ],
          ),
        if (_tab == 0)
          IconButton(
            icon: Icon(_searching ? Icons.close : Icons.search, size: 30),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) _q = '';
            }),
          ),
      ],
      body: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 110), children: [
          EzoTabs(
            labels: ['INVENTORY (${store.items.length})', 'CATEGORIES (${cats.length})'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 12),
          if (_tab == 0) ...[
            if (_searching)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  autofocus: true,
                  decoration: ezoField('Search name or barcode', suffix: const Icon(Icons.search)),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
            EzoFilterBox(
              value: _filter,
              options: ['All', 'Favourites', 'Low stock', 'Hidden', ...cats],
              onChanged: (v) => setState(() => _filter = v),
            ),
            const SizedBox(height: 14),
            if (list.isEmpty) const EmptyState(Icons.restaurant_menu, 'No items'),
            for (final i in list) ItemCard(item: i),
          ] else ...[
            for (final c in cats)
              CategoryRow(
                name: c,
                count: store.items.where((i) => i.category == c).length,
                onEdit: store.isOwner
                    ? () async {
                        final n = await askText(context, 'Rename category', c);
                        if (n != null) await store.renameItemCategory(c, n);
                      }
                    : null,
                onDelete: store.isOwner && c != 'General'
                    ? () async {
                        if (await confirm(context, 'Delete category?',
                            'Items in "$c" will move to General.', yes: 'Delete')) {
                          await store.deleteItemCategory(c);
                        }
                      }
                    : null,
              ),
          ],
        ]),
        if (store.isOwner)
          Positioned(
            right: 16,
            bottom: 16,
            child: _tab == 0
                ? EzoPill('NEW ITEM',
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => const ItemFormPage())))
                : EzoPill('NEW ITEM CATEGORY', onTap: () async {
                    final n = await askText(context, 'New item category', '');
                    if (n != null) await store.addItemCategory(n);
                  }),
          ),
      ]),
    );
  }
}

/// Item thumbnail (stored image or a placeholder).
class ItemThumb extends StatelessWidget {
  final Item item;
  final double size;
  const ItemThumb(this.item, {super.key, this.size = 64});
  @override
  Widget build(BuildContext context) {
    Uint8List? bytes;
    if (item.image.isNotEmpty) {
      try {
        bytes = base64Decode(item.image);
      } catch (_) {}
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: size,
        height: size,
        child: bytes != null
            ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
            : Container(
                color: const Color(0xFFECEAF8),
                child: Icon(Icons.fastfood_outlined, color: Ezo.purple.withValues(alpha: .5), size: size * .5),
              ),
      ),
    );
  }
}

class ItemCard extends StatelessWidget {
  final Item item;
  const ItemCard({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final i = item;
    final stock = store.stockOf(i.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
            side: const BorderSide(color: Colors.black38), borderRadius: BorderRadius.circular(6)),
        child: InkWell(
          onTap: !store.isOwner
              ? null
              : () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => ItemFormPage(item: i))),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ItemThumb(i),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    VegMark(i.veg),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(i.name,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: i.active ? Colors.black87 : Colors.grey,
                              decoration: i.active ? null : TextDecoration.lineThrough)),
                    ),
                  ]),
                  if (i.barcode.isNotEmpty)
                    Text(i.barcode, style: const TextStyle(fontSize: 13, color: Colors.black54)),
                  const SizedBox(height: 2),
                  Text('${money(i.price)}${i.unit.isEmpty ? '' : ' / ${i.unit}'}',
                      style: const TextStyle(fontSize: 16, color: Ezo.blue, fontWeight: FontWeight.w600)),
                  if (i.trackStock)
                    Text('Current Stock: $stock',
                        style: TextStyle(
                            fontSize: 14,
                            color: stock <= i.lowStock ? Colors.red : Colors.black54)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    i.favourite = !i.favourite;
                    store.saveItem(i);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(i.favourite ? Icons.star : Icons.star_border,
                        color: const Color(0xFFF5B800), size: 28),
                  ),
                ),
                const SizedBox(height: 6),
                if (store.isOwner && i.trackStock)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Ezo.purple,
                      side: const BorderSide(color: Ezo.purple),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _adjust(context, store, i),
                    child: const Text('Adjust Stock'),
                  )
                else
                  const Icon(Icons.done_all, color: Ezo.green, size: 22),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _adjust(BuildContext context, AppStore store, Item i) async {
    final c = TextEditingController();
    var add = true;
    final r = await showDialog<int>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text('Adjust Stock • ${i.name}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Current stock: ${store.stockOf(i.id)}'),
            const SizedBox(height: 10),
            EzoTabs(
              labels: const ['ADD', 'REDUCE'],
              index: add ? 0 : 1,
              onChanged: (x) => set(() => add = x == 0),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: ezoField('Quantity'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final n = int.tryParse(c.text.trim());
                if (n == null || n <= 0) return;
                Navigator.pop(d, add ? n : -n);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    c.dispose();
    if (r == null) return;
    i.openingStock += r;
    await store.saveItem(i);
  }
}

/// EZO "New Item" form.
class ItemFormPage extends StatefulWidget {
  final Item? item;
  const ItemFormPage({super.key, this.item});
  @override
  State<ItemFormPage> createState() => _ItemFormPageState();
}

class _ItemFormPageState extends State<ItemFormPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _price = TextEditingController(
      text: widget.item == null ? '' : paiseToInput(widget.item!.price));
  late final _cost = TextEditingController(
      text: (widget.item?.cost ?? 0) == 0 ? '' : paiseToInput(widget.item!.cost));
  late final _barcode = TextEditingController(text: widget.item?.barcode ?? '');
  late final _opening = TextEditingController(text: '${widget.item?.openingStock ?? 0}');
  late final _low = TextEditingController(text: '${widget.item?.lowStock ?? 0}');
  late final _biryani = TextEditingController(
      text: (widget.item?.biryaniCount ?? 0) == 0 ? '' : '${widget.item!.biryaniCount}');
  late String _cat = widget.item?.category ?? '';
  late String _unit = widget.item?.unit ?? '';
  late String _image = widget.item?.image ?? '';
  late bool _track = widget.item?.trackStock ?? false;
  late int _gst = widget.item?.gst ?? 5;
  late bool _veg = widget.item?.veg ?? true;
  late bool _active = widget.item?.active ?? true;
  late bool _fav = widget.item?.favourite ?? false;

  @override
  void dispose() {
    for (final c in [_name, _price, _cost, _barcode, _opening, _low, _biryani]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final bytes = await pickFileBytes(image: true);
    if (bytes == null) return;
    try {
      // Shrink to a small thumbnail so it syncs fast and stays light.
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 240);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw 'bad image';
      setState(() => _image = base64Encode(data.buffer.asUint8List()));
    } catch (_) {
      if (mounted) toast(context, 'Could not read that image');
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final store = StoreScope.read(context);
    final item = Item(
      id: widget.item?.id ?? newId(),
      name: _name.text.trim(),
      category: _cat.isEmpty ? 'General' : _cat,
      price: parsePaise(_price.text) ?? 0,
      cost: parsePaise(_cost.text) ?? 0,
      gst: _gst,
      veg: _veg,
      active: _active,
      trackStock: _track,
      openingStock: int.tryParse(_opening.text.trim()) ?? 0,
      lowStock: int.tryParse(_low.text.trim()) ?? 0,
      unit: _unit,
      barcode: _barcode.text.trim(),
      image: _image,
      favourite: _fav,
      biryaniCount: int.tryParse(_biryani.text.trim()) ?? 0,
    );
    await store.saveItem(item);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final editing = widget.item != null;
    final cats = {...store.categories, if (_cat.isNotEmpty) _cat}.toList();
    const big = TextStyle(fontSize: 18);
    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoBar(
        title: editing ? 'Edit Item' : 'New Item',
        actions: [
          if (editing)
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 28),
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
      body: Stack(children: [
        MaxWidth(
          width: 600,
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 120), children: [
              // Item Images
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: Colors.black26),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(children: [
                  if (_image.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Stack(children: [
                        ItemThumb(Item(id: '', name: '', price: 0, image: _image), size: 72),
                        Positioned(
                          right: -6,
                          top: -6,
                          child: IconButton(
                            icon: const Icon(Icons.cancel, color: Colors.red, size: 20),
                            onPressed: () => setState(() => _image = ''),
                          ),
                        ),
                      ]),
                    ),
                  Expanded(
                    child: InkWell(
                      onTap: _pickImage,
                      child: DottedBox(
                        child: SizedBox(
                          height: 72,
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(Icons.add_photo_alternate_outlined, color: Ezo.purple.withValues(alpha: .7)),
                            const Text('Item Images', style: TextStyle(color: Colors.black54)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _name,
                autofocus: !editing,
                textCapitalization: TextCapitalization.words,
                style: big,
                decoration: ezoField('Item Name'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a name' : null,
              ),
              const SizedBox(height: 16),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: big,
                    decoration: ezoField('Sell Price'),
                    validator: (v) {
                      final p = parsePaise(v ?? '');
                      if (p == null || p <= 0) return 'Enter a price';
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _unit.isEmpty ? null : _unit,
                    isExpanded: true,
                    hint: const Text('Item Unit', style: TextStyle(fontSize: 18, color: Colors.black45)),
                    decoration: ezoField(''),
                    items: [
                      for (final u in {...itemUnits, if (_unit.isNotEmpty) _unit})
                        DropdownMenuItem(value: u, child: Text(u)),
                    ],
                    onChanged: (v) => setState(() => _unit = v ?? ''),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: ValueKey('cat$_cat${cats.length}'),
                initialValue: _cat.isEmpty ? null : _cat,
                isExpanded: true,
                hint: const Text('Select Item Category', style: TextStyle(fontSize: 18, color: Colors.black45)),
                decoration: ezoField(''),
                items: [
                  for (final c in cats) DropdownMenuItem(value: c, child: Text(c)),
                  const DropdownMenuItem(value: '__new', child: Text('+ New category')),
                ],
                onChanged: (v) async {
                  if (v == '__new') {
                    final n = await askText(context, 'New item category', '');
                    if (n != null && n.isNotEmpty) {
                      await store.addItemCategory(n);
                      setState(() => _cat = n);
                    } else {
                      setState(() {});
                    }
                  } else {
                    setState(() => _cat = v ?? '');
                  }
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _cost,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: big,
                decoration: ezoField('Purchase Price'),
                validator: (v) => parsePaise(v ?? '') == null ? 'Enter a number' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _biryani,
                keyboardType: TextInputType.number,
                style: big,
                decoration: ezoField('Biryani count (Single 1, Family 4, not biryani 0)'),
              ),
              const SizedBox(height: 18),
              EzoExpand(label: 'GST AND TAX (OPTIONAL)', children: [
                const Text('GST rate', style: TextStyle(fontSize: 15)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [
                  for (final g in const [0, 5, 12, 18, 28])
                    ChoiceChip(
                      label: Text('$g%'),
                      selected: _gst == g,
                      onSelected: (_) => setState(() => _gst = g),
                    ),
                ]),
              ]),
              const SizedBox(height: 12),
              EzoExpand(
                label: 'PRODUCT DETAILS (OPTIONAL)',
                initiallyOpen: editing && widget.item!.barcode.isNotEmpty,
                children: [
                  TextFormField(controller: _barcode, style: big, decoration: ezoField('Barcode / Item Code')),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Veg'),
                    value: _veg,
                    onChanged: (v) => setState(() => _veg = v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              EzoExpand(
                label: 'INVENTORY DETAILS (OPTIONAL)',
                initiallyOpen: _track,
                children: [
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
                          decoration: ezoField('Opening Stock'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _low,
                          keyboardType: TextInputType.number,
                          decoration: ezoField('Low Stock Alert'),
                        ),
                      ),
                    ]),
                ],
              ),
              const SizedBox(height: 12),
              EzoExpand(label: 'PRODUCT DISPLAY (OPTIONAL)', children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show in billing'),
                  subtitle: const Text('Turn off when an item is not available'),
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Favourite (shown first)'),
                  value: _fav,
                  onChanged: (v) => setState(() => _fav = v),
                ),
              ]),
            ]),
          ),
        ),
        Positioned(right: 20, bottom: 24, child: EzoPill('SAVE', onTap: _save)),
      ]),
    );
  }
}

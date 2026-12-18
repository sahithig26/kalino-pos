import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/print_service.dart';
import '../util/format.dart';
import 'party_form.dart';
import 'shell.dart';
import 'widgets.dart';

/// The bill being made. Kept outside the page so it survives screen switches.
class BillDraft extends ChangeNotifier {
  final List<SaleLine> lines = [];
  String? partyId;
  PayMode mode = PayMode.cash;
  OrderType orderType = OrderType.dineIn;
  int generation = 0; // bumps on clear so text boxes reset

  int qtyOf(String itemId) {
    for (final l in lines) {
      if (l.itemId == itemId) return l.qty;
    }
    return 0;
  }

  int get count => lines.fold(0, (s, l) => s + l.qty);
  int get gross => lines.fold(0, (s, l) => s + l.amount);

  void add(Item i) {
    for (final l in lines) {
      if (l.itemId == i.id) {
        l.qty++;
        notifyListeners();
        return;
      }
    }
    lines.add(SaleLine(itemId: i.id, name: i.name, qty: 1, price: i.price, gst: i.gst));
    notifyListeners();
  }

  void change(String itemId, int delta) {
    final idx = lines.indexWhere((l) => l.itemId == itemId);
    if (idx < 0) return;
    lines[idx].qty += delta;
    if (lines[idx].qty <= 0) lines.removeAt(idx);
    notifyListeners();
  }

  void set({String? party, bool clearParty = false, PayMode? mode, OrderType? type}) {
    if (clearParty) {
      partyId = null;
    } else if (party != null) {
      partyId = party;
    }
    if (mode != null) this.mode = mode;
    if (type != null) orderType = type;
    notifyListeners();
  }

  void clear() {
    lines.clear();
    partyId = null;
    mode = PayMode.cash;
    generation++;
    notifyListeners();
  }
}

final billDraft = BillDraft();

class BillingPage extends StatefulWidget {
  const BillingPage({super.key});
  @override
  State<BillingPage> createState() => _BillingPageState();
}

class _BillingPageState extends State<BillingPage> {
  String _search = '';
  String? _category;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final split = c.maxWidth >= 760;
      final menu = _menu(context);
      if (split) {
        return AppPage(
          title: 'New Bill',
          actions: [_clearButton()],
          body: Row(children: [
            Expanded(child: menu),
            const VerticalDivider(width: 1),
            const SizedBox(width: 380, child: CartPanel()),
          ]),
        );
      }
      return AppPage(
        title: 'New Bill',
        actions: [_clearButton()],
        body: menu,
        bottom: ListenableBuilder(
          listenable: billDraft,
          builder: (context, _) => SafeArea(
            child: Material(
              elevation: 8,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      billDraft.count == 0
                          ? 'Tap items to add'
                          : '${billDraft.count} items  •  ${money(billDraft.gross)}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: billDraft.count == 0
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(title: const Text('Bill details')),
                                body: CartPanel(
                                    onSaved: () => Navigator.of(context).pop()),
                              ),
                            )),
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Next'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _clearButton() => IconButton(
        tooltip: 'Clear bill',
        icon: const Icon(Icons.delete_sweep_outlined),
        onPressed: () async {
          if (billDraft.lines.isEmpty) return;
          if (await confirm(context, 'Clear bill?', 'Remove all items from this bill?')) {
            billDraft.clear();
          }
        },
      );

  Widget _menu(BuildContext context) {
    final store = StoreScope.of(context);
    final cats = store.categories;
    final q = _search.toLowerCase();
    final list = store.items
        .where((i) =>
            i.active &&
            (_category == null || i.category == _category) &&
            (q.isEmpty || i.name.toLowerCase().contains(q)))
        .toList();

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search), hintText: 'Search item'),
          onChanged: (v) => setState(() => _search = v),
        ),
      ),
      SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          children: [
            Padding(
              padding: const EdgeInsets.all(4),
              child: ChoiceChip(
                label: const Text('All'),
                selected: _category == null,
                onSelected: (_) => setState(() => _category = null),
              ),
            ),
            for (final c in cats)
              Padding(
                padding: const EdgeInsets.all(4),
                child: ChoiceChip(
                  label: Text(c),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = c),
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: list.isEmpty
            ? const EmptyState(Icons.restaurant_menu,
                'No items. Add your menu in Item List.')
            : ListenableBuilder(
                listenable: billDraft,
                builder: (context, _) => GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 170,
                    mainAxisExtent: 96,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: list.length,
                  itemBuilder: (context, i) => _ItemTile(list[i]),
                ),
              ),
      ),
    ]);
  }
}

class _ItemTile extends StatelessWidget {
  final Item item;
  const _ItemTile(this.item);

  @override
  Widget build(BuildContext context) {
    final qty = billDraft.qtyOf(item.id);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: qty > 0 ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => billDraft.add(item),
        onLongPress: qty > 0 ? () => billDraft.change(item.id, -1) : null,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Stack(fit: StackFit.expand, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                VegMark(item.veg),
                const Spacer(),
              ]),
              const SizedBox(height: 4),
              Expanded(
                child: Text(item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Text(money(item.price)),
            ]),
            if (qty > 0)
              Positioned(
                right: 0,
                top: 0,
                child: CircleAvatar(
                  radius: 13,
                  backgroundColor: scheme.primary,
                  child: Text('$qty',
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Cart, customer, discount, payment and save buttons.
class CartPanel extends StatefulWidget {
  final VoidCallback? onSaved;
  const CartPanel({super.key, this.onSaved});
  @override
  State<CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<CartPanel> {
  final _table = TextEditingController();
  final _discount = TextEditingController();
  final _note = TextEditingController();
  int _gen = billDraft.generation;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    billDraft.addListener(_onDraft);
  }

  void _onDraft() {
    if (billDraft.generation != _gen) {
      _gen = billDraft.generation;
      _table.clear();
      _discount.clear();
      _note.clear();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    billDraft.removeListener(_onDraft);
    _table.dispose();
    _discount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save({required bool print}) async {
    final store = StoreScope.read(context);
    if (billDraft.lines.isEmpty) return;
    final disc = parsePaise(_discount.text);
    if (disc == null) {
      toast(context, 'Discount must be a number');
      return;
    }
    if (billDraft.mode == PayMode.credit && billDraft.partyId == null) {
      toast(context, 'Pick a customer for a credit bill');
      return;
    }
    setState(() => _saving = true);
    try {
      final sale = await store.addSale(
        lines: billDraft.lines,
        partyId: billDraft.partyId,
        discount: disc,
        mode: billDraft.mode,
        orderType: billDraft.orderType,
        table: billDraft.orderType == OrderType.dineIn ? _table.text.trim() : '',
        note: _note.text.trim(),
      );
      billDraft.clear();
      if (!mounted) return;
      toast(context, 'Bill ${sale.no} saved  •  ${money(sale.totals.total)}');
      if (print) await PrintService.printSale(context, sale, store.settings);
      widget.onSaved?.call();
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final customers =
        store.parties.where((p) => p.type == PartyType.customer).toList();
    final totals = computeTotals(
        billDraft.lines, store.settings.gstInclusive, parsePaise(_discount.text) ?? 0);

    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            SegmentedButton<OrderType>(
              segments: [
                for (final t in OrderType.values)
                  ButtonSegment(value: t, label: Text(t.label)),
              ],
              selected: {billDraft.orderType},
              showSelectedIcon: false,
              onSelectionChanged: (s) => billDraft.set(type: s.first),
            ),
            if (billDraft.orderType == OrderType.dineIn) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _table,
                decoration: const InputDecoration(labelText: 'Table no.'),
              ),
            ],
            const SizedBox(height: 8),
            if (billDraft.lines.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No items yet', textAlign: TextAlign.center),
              ),
            for (final l in billDraft.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(money(l.price), style: const TextStyle(color: Colors.grey)),
                    ]),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => billDraft.change(l.itemId, -1),
                  ),
                  SizedBox(
                      width: 28,
                      child: Text('${l.qty}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16))),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => billDraft.change(l.itemId, 1),
                  ),
                  SizedBox(
                      width: 84,
                      child: Text(money(l.amount), textAlign: TextAlign.right)),
                ]),
              ),
            const Divider(height: 24),
            Row(children: [
              Expanded(
                child: DropdownButton<String?>(
                  isExpanded: true,
                  value: customers.any((p) => p.id == billDraft.partyId)
                      ? billDraft.partyId
                      : null,
                  hint: const Text('Walk-in customer'),
                  items: [
                    const DropdownMenuItem<String?>(
                        value: null, child: Text('Walk-in customer')),
                    for (final p in customers)
                      DropdownMenuItem<String?>(
                          value: p.id,
                          child: Text(p.phone.isEmpty ? p.name : '${p.name}  (${p.phone})')),
                  ],
                  onChanged: (v) => v == null
                      ? billDraft.set(clearParty: true)
                      : billDraft.set(party: v),
                ),
              ),
              IconButton(
                tooltip: 'Add customer',
                icon: const Icon(Icons.person_add_alt),
                onPressed: () async {
                  final p = await Navigator.of(context).push<Party>(
                      MaterialPageRoute(builder: (_) => const PartyFormPage()));
                  if (p != null) billDraft.set(party: p.id);
                },
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Discount (₹)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final m in PayMode.values)
                ChoiceChip(
                  label: Text(m.label),
                  selected: billDraft.mode == m,
                  onSelected: (_) => billDraft.set(mode: m),
                ),
            ]),
            const SizedBox(height: 12),
            _row('Items total', money(totals.gross)),
            if (totals.discount > 0) _row('Discount', '-${money(totals.discount)}'),
            if (totals.tax > 0) ...[
              _row('Taxable value', money(totals.taxable)),
              _row('GST (CGST + SGST)', money(totals.tax)),
            ],
            if (totals.roundOff != 0) _row('Round off', money(totals.roundOff)),
            const Divider(),
            _row('Grand total', money(totals.total), bold: true),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving || billDraft.lines.isEmpty
                    ? null
                    : () => _save(print: false),
                child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12), child: Text('Save')),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _saving || billDraft.lines.isEmpty
                    ? null
                    : () => _save(print: true),
                child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Save & Print')),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _row(String l, String r, {bool bold = false}) {
    final style = TextStyle(
        fontSize: bold ? 18 : 14, fontWeight: bold ? FontWeight.bold : FontWeight.normal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(child: Text(l, style: style)),
        Text(r, style: style),
      ]),
    );
  }
}

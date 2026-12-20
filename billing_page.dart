import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/print_service.dart';
import '../util/format.dart';
import 'party_form.dart';
import 'shell.dart';
import 'widgets.dart';

/// The bill being made.
class BillDraft extends ChangeNotifier {
  final List<SaleLine> lines = [];
  String? partyId;
  PayMode mode = PayMode.cash;
  OrderType orderType = OrderType.dineIn;
  int discount = 0;
  String table = '';
  String note = '';
  String refNo = '';
  int generation = 0; // bumps on clear so text boxes reset

  BillDraft();

  BillDraft.fromSale(Sale s) {
    lines.addAll(s.lines.map((l) => l.copy()));
    partyId = s.partyId;
    mode = s.mode;
    orderType = s.orderType;
    discount = s.discount;
    table = s.table;
    note = s.note;
    refNo = s.refNo;
  }

  BillDraft.fromTable(TableOrder t) {
    lines.addAll(t.lines.map((l) => l.copy()));
    partyId = t.partyId;
    note = t.note;
    table = t.table;
  }

  int qtyOf(String itemId) {
    for (final l in lines) {
      if (l.itemId == itemId) return l.qty;
    }
    return 0;
  }

  int get count => lines.fold(0, (s, l) => s + l.qty);
  int get gross => lines.fold(0, (s, l) => s + l.amount);

  void add(Item i, {bool purchase = false}) {
    for (final l in lines) {
      if (l.itemId == i.id) {
        l.qty++;
        notifyListeners();
        return;
      }
    }
    final price = purchase && i.cost > 0 ? i.cost : i.price;
    lines.add(SaleLine(itemId: i.id, name: i.name, qty: 1, price: price, gst: i.gst));
    notifyListeners();
  }

  void change(String itemId, int delta) {
    final idx = lines.indexWhere((l) => l.itemId == itemId);
    if (idx < 0) return;
    lines[idx].qty += delta;
    if (lines[idx].qty <= 0) lines.removeAt(idx);
    notifyListeners();
  }

  void setLine(String itemId, int qty, int price) {
    final idx = lines.indexWhere((l) => l.itemId == itemId);
    if (idx < 0) return;
    if (qty <= 0) {
      lines.removeAt(idx);
    } else {
      lines[idx].qty = qty;
      lines[idx].price = price;
    }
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
    discount = 0;
    table = '';
    note = '';
    refNo = '';
    generation++;
    notifyListeners();
  }
}

/// Quick-bill draft survives switching screens.
final quickDraft = BillDraft();

enum BillMode { quick, newVoucher, edit, table }

/// One screen for every bill-like document:
/// quick sale, purchase, estimate, order, editing a bill, or a table order.
class BillingPage extends StatefulWidget {
  final VKind kind;
  final Sale? editing;
  final TableOrder? table;
  final String? initialParty;
  const BillingPage(
      {super.key, this.kind = VKind.sale, this.editing, this.table, this.initialParty});

  BillMode get mode => table != null
      ? BillMode.table
      : editing != null
          ? BillMode.edit
          : kind == VKind.sale
              ? BillMode.quick
              : BillMode.newVoucher;

  @override
  State<BillingPage> createState() => _BillingPageState();
}

class _BillingPageState extends State<BillingPage> {
  String _search = '';
  String? _category;
  late final BillDraft draft;
  late final VKind kind;
  AppStore? _store;

  @override
  void initState() {
    super.initState();
    kind = widget.editing?.kind ?? widget.kind;
    draft = switch (widget.mode) {
      BillMode.quick => quickDraft,
      BillMode.edit => BillDraft.fromSale(widget.editing!),
      BillMode.table => BillDraft.fromTable(widget.table!),
      BillMode.newVoucher => BillDraft()..partyId = widget.initialParty,
    };
    if (widget.mode == BillMode.table) draft.addListener(_syncTable);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = StoreScope.read(context);
      // Mark this table as "open on this device" so others get a warning.
      final t = widget.table;
      if (t != null && _store!.tableOrder(t.table) != null) _lock(t);
    }
  }

  void _lock(TableOrder t) {
    t.lockedBy = _store!.deviceId;
    t.lockedLabel = _store!.deviceLabel;
    t.lockedAt = DateTime.now().millisecondsSinceEpoch;
    _store!.saveTable(t);
  }

  @override
  void dispose() {
    final t = widget.table;
    final s = _store;
    if (t != null && s != null && s.tableOrder(t.table) != null && t.lockedBy == s.deviceId) {
      t.lockedBy = '';
      s.saveTable(t);
    }
    if (widget.mode == BillMode.table) draft.removeListener(_syncTable);
    if (widget.mode != BillMode.quick) draft.dispose();
    super.dispose();
  }

  /// Table orders are saved as you go, so nothing is lost if you leave.
  void _syncTable() {
    final t = widget.table!;
    t.lines = draft.lines.map((l) => l.copy()).toList();
    t.partyId = draft.partyId;
    t.note = draft.note;
    _lock(t);
  }

  String get _title => switch (widget.mode) {
        BillMode.quick => 'New Bill',
        BillMode.table => 'Table ${widget.table!.table}',
        BillMode.edit => 'Edit ${kind.label} #${widget.editing!.no}',
        BillMode.newVoucher => 'New ${kind.label}',
      };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final split = c.maxWidth >= 760;
      final menu = _menu(context);
      final actions = [
        if (widget.mode == BillMode.quick)
          IconButton(
            tooltip: 'Clear bill',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () async {
              if (draft.lines.isEmpty) return;
              if (await confirm(context, 'Clear bill?', 'Remove all items from this bill?')) {
                draft.clear();
              }
            },
          ),
      ];
      final body = split
          ? Row(children: [
              Expanded(child: menu),
              const VerticalDivider(width: 1),
              SizedBox(width: 390, child: CartPanel(draft: draft, page: widget, kind: kind)),
            ])
          : menu;
      final bottom = split ? null : _bottomBar(context);
      if (widget.mode == BillMode.quick) {
        return AppPage(title: _title, actions: actions, body: body, bottom: bottom);
      }
      return Scaffold(
        appBar: AppBar(title: Text(_title), actions: actions),
        body: body,
        bottomNavigationBar: bottom,
      );
    });
  }

  Widget _bottomBar(BuildContext context) => ListenableBuilder(
        listenable: draft,
        builder: (context, _) => SafeArea(
          child: Material(
            elevation: 8,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(children: [
                Expanded(
                  child: Text(
                    draft.count == 0
                        ? 'Tap items to add'
                        : '${draft.count} items  •  ${money(draft.gross)}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                FilledButton.icon(
                  onPressed: draft.count == 0 && widget.mode != BillMode.table
                      ? null
                      : () async {
                          final done = await Navigator.of(context).push<bool>(
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(title: Text(_title)),
                                body: CartPanel(
                                  draft: draft,
                                  page: widget,
                                  kind: kind,
                                  inRoute: true,
                                ),
                              ),
                            ),
                          );
                          if (done == true && widget.mode != BillMode.quick && mounted) {
                            Navigator.of(context).pop(true);
                          }
                        },
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Next'),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _menu(BuildContext context) {
    final store = StoreScope.of(context);
    final cats = store.categories;
    final q = _search.toLowerCase();
    final list = store.items
        .where((i) =>
            (i.active || kind == VKind.purchase) &&
            (_category == null || i.category == _category) &&
            (q.isEmpty || i.name.toLowerCase().contains(q)))
        .toList();

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration:
              const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search item'),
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
            ? const EmptyState(Icons.restaurant_menu, 'No items. Add your menu in Item List.')
            : ListenableBuilder(
                listenable: draft,
                builder: (context, _) => GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 170,
                    mainAxisExtent: 96,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: list.length,
                  itemBuilder: (context, i) => _ItemTile(
                    item: list[i],
                    draft: draft,
                    purchase: kind == VKind.purchase,
                    stock: list[i].trackStock ? store.stockOf(list[i].id) : null,
                  ),
                ),
              ),
      ),
    ]);
  }
}

class _ItemTile extends StatelessWidget {
  final Item item;
  final BillDraft draft;
  final bool purchase;
  final int? stock;
  const _ItemTile(
      {required this.item, required this.draft, required this.purchase, this.stock});

  @override
  Widget build(BuildContext context) {
    final qty = draft.qtyOf(item.id);
    final scheme = Theme.of(context).colorScheme;
    final price = purchase && item.cost > 0 ? item.cost : item.price;
    return Material(
      color: qty > 0 ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => draft.add(item, purchase: purchase),
        onLongPress: qty > 0 ? () => draft.change(item.id, -1) : null,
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
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: item.active ? null : Colors.grey)),
              ),
              Row(children: [
                Expanded(child: Text(money(price))),
                if (stock != null)
                  Text('Stk $stock',
                      style: TextStyle(
                          fontSize: 11,
                          color: stock! <= item.lowStock ? Colors.red : Colors.grey)),
              ]),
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
  final BillDraft draft;
  final BillingPage page;
  final VKind kind;
  final bool inRoute; // shown as its own screen on phones
  const CartPanel(
      {super.key,
      required this.draft,
      required this.page,
      required this.kind,
      this.inRoute = false});
  @override
  State<CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<CartPanel> {
  late final _table = TextEditingController(text: d.table);
  late final _discount =
      TextEditingController(text: d.discount == 0 ? '' : paiseToInput(d.discount));
  late final _note = TextEditingController(text: d.note);
  late final _ref = TextEditingController(text: d.refNo);
  late int _gen = d.generation;
  bool _saving = false;

  BillDraft get d => widget.draft;
  BillMode get mode => widget.page.mode;
  VKind get kind => widget.kind;

  @override
  void initState() {
    super.initState();
    d.addListener(_onDraft);
  }

  void _onDraft() {
    if (d.generation != _gen) {
      _gen = d.generation;
      _table.clear();
      _discount.clear();
      _note.clear();
      _ref.clear();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    d.removeListener(_onDraft);
    for (final c in [_table, _discount, _note, _ref]) {
      c.dispose();
    }
    super.dispose();
  }

  void _finish() {
    if (widget.inRoute) {
      Navigator.of(context).pop(true);
    } else if (mode != BillMode.quick) {
      Navigator.of(context).pop(true);
    }
  }

  bool _validate() {
    if (parsePaise(_discount.text) == null) {
      toast(context, 'Discount must be a number');
      return false;
    }
    if (d.mode == PayMode.credit && d.partyId == null) {
      toast(context, kind == VKind.purchase
          ? 'Pick a supplier for a credit purchase'
          : 'Pick a customer for a credit bill');
      return false;
    }
    return true;
  }

  Future<void> _save({required bool print}) async {
    final store = StoreScope.read(context);
    if (d.lines.isEmpty || !_validate()) return;
    if (await strictSyncBlocks(context)) return;
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final isTable = mode == BillMode.table;
      final sale = await store.saveVoucher(
        kind: kind,
        lines: d.lines,
        editing: widget.page.editing,
        partyId: d.partyId,
        discount: parsePaise(_discount.text) ?? 0,
        mode: d.mode,
        orderType: isTable ? OrderType.dineIn : d.orderType,
        table: isTable
            ? widget.page.table!.table
            : (d.orderType == OrderType.dineIn ? _table.text.trim() : ''),
        note: _note.text.trim(),
        refNo: _ref.text.trim(),
      );
      if (!mounted) return;
      final st = store.settings;

      // Kitchen ticket for items not yet sent.
      Kot? kot;
      if (isTable) {
        final t = widget.page.table!;
        kot = await store.addKot('Table ${t.table}', t.unsent, note: t.note);
        await store.closeTable(t);
      } else if (mode == BillMode.quick && st.kotWithQuickBill) {
        final label = sale.orderType == OrderType.dineIn && sale.table.isNotEmpty
            ? 'Table ${sale.table}'
            : '${sale.orderType.label} (Bill ${sale.no})';
        kot = await store.addKot(label, sale.lines, note: sale.note);
      }

      if (mode == BillMode.quick) d.clear();
      if (!mounted) return;
      toast(context,
          '${kind.label} ${sale.no} ${mode == BillMode.edit ? 'updated' : 'saved'}  •  ${money(sale.totals.total)}');
      if (kot != null && (print || isTable)) await PrintService.printKot(context, kot, st);
      if (print && mounted) await PrintService.printSale(context, sale, st);
      if (mounted) _finish();
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendKot() async {
    final store = StoreScope.read(context);
    final t = widget.page.table!;
    if (await strictSyncBlocks(context)) return;
    t.lines = d.lines.map((l) => l.copy()).toList();
    t.note = _note.text.trim();
    final kot = await store.sendTableKot(t);
    if (!mounted) return;
    if (kot == null) {
      toast(context, 'No new items to send to the kitchen');
      return;
    }
    toast(context, 'KOT ${kot.no} sent');
    await PrintService.printKot(context, kot, store.settings);
  }

  Future<void> _editLine(SaleLine l) async {
    final qty = TextEditingController(text: '${l.qty}');
    final rate = TextEditingController(text: paiseToInput(l.price));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.name),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: qty,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Quantity'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Rate (₹)'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true) {
      d.setLine(l.itemId, int.tryParse(qty.text.trim()) ?? l.qty,
          parsePaise(rate.text) ?? l.price);
    }
    qty.dispose();
    rate.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final wantType = kind == VKind.purchase ? PartyType.supplier : PartyType.customer;
    final parties = store.parties.where((p) => p.type == wantType).toList();
    final totals = computeTotals(
        d.lines,
        widget.page.editing?.gstInclusive ?? store.settings.gstInclusive,
        parsePaise(_discount.text) ?? 0);
    final isTable = mode == BillMode.table;
    final showType = !isTable && kind != VKind.purchase;
    final sentMap = isTable ? widget.page.table!.sent : const <String, int>{};

    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (showType)
              SegmentedButton<OrderType>(
                segments: [
                  for (final t in OrderType.values)
                    ButtonSegment(value: t, label: Text(t.label)),
                ],
                selected: {d.orderType},
                showSelectedIcon: false,
                onSelectionChanged: (s) => d.set(type: s.first),
              ),
            if (showType && d.orderType == OrderType.dineIn) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _table,
                decoration: const InputDecoration(labelText: 'Table no.'),
                onChanged: (v) => d.table = v,
              ),
            ],
            if (kind == VKind.purchase) ...[
              TextField(
                controller: _ref,
                decoration: const InputDecoration(labelText: 'Supplier bill no. (optional)'),
                onChanged: (v) => d.refNo = v,
              ),
            ],
            const SizedBox(height: 8),
            if (d.lines.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No items yet', textAlign: TextAlign.center),
              ),
            for (final l in d.lines)
              InkWell(
                onTap: () => _editLine(l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          isTable && (sentMap[l.itemId] ?? 0) > 0
                              ? '${money(l.price)}  •  ${sentMap[l.itemId]} sent to kitchen'
                              : money(l.price),
                          style: const TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ]),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => d.change(l.itemId, -1),
                    ),
                    SizedBox(
                        width: 28,
                        child: Text('${l.qty}',
                            textAlign: TextAlign.center, style: const TextStyle(fontSize: 16))),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () => d.change(l.itemId, 1),
                    ),
                    SizedBox(
                        width: 80, child: Text(money(l.amount), textAlign: TextAlign.right)),
                  ]),
                ),
              ),
            if (d.lines.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Tap an item to change quantity or rate',
                    style: TextStyle(fontSize: 11, color: Colors.grey)),
              ),
            const Divider(height: 24),
            Row(children: [
              Expanded(
                child: DropdownButton<String?>(
                  isExpanded: true,
                  value: parties.any((p) => p.id == d.partyId) ? d.partyId : null,
                  hint: Text(kind == VKind.purchase ? 'Select supplier' : 'Walk-in customer'),
                  items: [
                    DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                            kind == VKind.purchase ? 'No supplier' : 'Walk-in customer')),
                    for (final p in parties)
                      DropdownMenuItem<String?>(
                          value: p.id,
                          child: Text(p.phone.isEmpty ? p.name : '${p.name}  (${p.phone})')),
                  ],
                  onChanged: (v) => v == null ? d.set(clearParty: true) : d.set(party: v),
                ),
              ),
              IconButton(
                tooltip: 'Add party',
                icon: const Icon(Icons.person_add_alt),
                onPressed: () async {
                  final p = await Navigator.of(context).push<Party>(MaterialPageRoute(
                      builder: (_) => PartyFormPage(initialType: wantType)));
                  if (p != null) d.set(party: p.id);
                },
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Discount (₹)'),
              onChanged: (v) {
                d.discount = parsePaise(v) ?? 0;
                setState(() {});
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _note,
              decoration: InputDecoration(
                  labelText: isTable ? 'Kitchen note (e.g. less spicy)' : 'Note (optional)'),
              onChanged: (v) => d.note = v,
            ),
            if (kind == VKind.sale || kind == VKind.purchase) ...[
              const SizedBox(height: 12),
              Text(kind == VKind.purchase ? 'Paid by' : 'Payment',
                  style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 4),
              Wrap(spacing: 8, children: [
                for (final m in PayMode.values)
                  ChoiceChip(
                    label: Text(m.label),
                    selected: d.mode == m,
                    onSelected: (_) => d.set(mode: m),
                  ),
              ]),
            ],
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
          child: Row(children: _buttons()),
        ),
      ),
    ]);
  }

  List<Widget> _buttons() {
    final disabled = _saving || d.lines.isEmpty;
    Widget outlined(String label, VoidCallback? onTap) => Expanded(
          child: OutlinedButton(
            onPressed: onTap,
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12), child: Text(label)),
          ),
        );
    Widget filled(String label, VoidCallback? onTap) => Expanded(
          child: FilledButton(
            onPressed: onTap,
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12), child: Text(label)),
          ),
        );
    const gap = SizedBox(width: 8);

    switch (mode) {
      case BillMode.table:
        return [
          outlined('KOT', disabled ? null : _sendKot),
          gap,
          outlined('Bill', disabled ? null : () => _save(print: false)),
          gap,
          filled('Bill & Print', disabled ? null : () => _save(print: true)),
        ];
      case BillMode.edit:
        return [
          outlined('Update', disabled ? null : () => _save(print: false)),
          gap,
          filled('Update & Print', disabled ? null : () => _save(print: true)),
        ];
      case BillMode.quick:
      case BillMode.newVoucher:
        if (kind == VKind.purchase) {
          return [filled('Save Purchase', disabled ? null : () => _save(print: false))];
        }
        return [
          outlined('Save', disabled ? null : () => _save(print: false)),
          gap,
          filled('Save & Print', disabled ? null : () => _save(print: true)),
        ];
    }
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

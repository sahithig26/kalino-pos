import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/print_service.dart';
import '../util/format.dart';
import '../util/sounds.dart';
import 'items_page.dart' show ItemFormPage, ItemThumb;
import 'parties_page.dart' show askText;
import 'party_form.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// The bill being made.
class BillDraft extends ChangeNotifier {
  final List<SaleLine> lines = [];
  String? partyId;
  PayMode mode = PayMode.cash; // cash or upi
  OrderType orderType = OrderType.dineIn;
  int discount = 0;
  String table = '';
  String note = '';
  String kotNote = ''; // for the kitchen: printed on the next KOT, not on the bill
  String refNo = '';
  bool paidFull = true; // "Received" tick
  int? upiAmt; // UPI part typed (null = whole bill in [mode])
  int? cashAmt; // cash part typed when not fully received
  double? discPct; // discount typed as % (recomputed as items change)
  final Map<String, int> sentQty = {}; // quick bill: qty already sent to kitchen
  /// Held table: qty already sent to the kitchen can't be removed.
  final Map<String, int> locked = {};
  int lockedOf(String itemId) => locked[itemId] ?? 0;
  int generation = 0; // bumps on clear so text boxes reset

  BillDraft();

  BillDraft.fromSale(Sale s) {
    lines.addAll(s.lines.map((l) => s.gstInclusive ? l.copy(gst: 0) : l.copy()));
    partyId = s.partyId;
    orderType = s.orderType;
    discount = s.discount;
    table = s.table;
    note = s.note;
    refNo = s.refNo;
    final t = s.totals.total;
    mode = s.upiPart > 0 ? PayMode.upi : PayMode.cash;
    paidFull = s.received >= t;
    upiAmt = s.upiPart > 0 && s.cashPart > 0 ? s.upiPart : null;
    if (!paidFull) {
      upiAmt = s.upiPart;
      cashAmt = s.cashPart;
    }
  }

  BillDraft.fromTable(TableOrder t) {
    lines.addAll(t.lines.map((l) => l.copy(gst: 0)));
    locked.addAll(t.sent);
    partyId = t.partyId;
    kotNote = t.note;
    table = t.table;
  }

  int qtyOf(String itemId) {
    for (final l in lines) {
      if (l.itemId == itemId) return l.qty;
    }
    return 0;
  }

  SaleLine? lineOf(String itemId) {
    for (final l in lines) {
      if (l.itemId == itemId) return l;
    }
    return null;
  }

  int get count => lines.fold(0, (s, l) => s + l.qty);
  int get gross => lines.fold(0, (s, l) => s + l.amount);

  /// Money received for a bill of [total]: (upi, cash).
  (int, int) split(int total) {
    if (paidFull) {
      final upi = (upiAmt ?? (mode == PayMode.upi ? total : 0)).clamp(0, total);
      return (upi, total - upi);
    }
    final upi = (upiAmt ?? 0).clamp(0, total);
    final cash = (cashAmt ?? 0).clamp(0, total - upi);
    return (upi, cash);
  }

  @override
  void notifyListeners() {
    final p = discPct;
    if (p != null) discount = (gross * p / 100).round();
    super.notifyListeners();
  }

  /// Lines not yet sent to the kitchen (quick bill).
  List<SaleLine> get unsent => [
        for (final l in lines)
          if (l.qty > (sentQty[l.itemId] ?? 0))
            l.copy()..qty = l.qty - (sentQty[l.itemId] ?? 0),
      ];

  void add(Item i, {bool purchase = false}) {
    for (final l in lines) {
      if (l.itemId == i.id) {
        l.qty++;
        notifyListeners();
        return;
      }
    }
    final price = purchase && i.cost > 0 ? i.cost : i.price;
    lines.add(SaleLine(itemId: i.id, name: i.name, qty: 1, price: price, gst: 0));
    notifyListeners();
  }

  void change(String itemId, int delta) {
    final idx = lines.indexWhere((l) => l.itemId == itemId);
    if (idx < 0) return;
    if (lines[idx].qty + delta < lockedOf(itemId)) return; // already sent to kitchen
    lines[idx].qty += delta;
    if (lines[idx].qty <= 0) lines.removeAt(idx);
    notifyListeners();
  }

  void setLine(String itemId, int qty, int price) {
    final idx = lines.indexWhere((l) => l.itemId == itemId);
    if (idx < 0) return;
    if (qty < lockedOf(itemId)) qty = lockedOf(itemId); // already sent to kitchen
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
    if (mode != null && mode != this.mode) {
      this.mode = mode;
      upiAmt = null;
    }
    if (type != null) orderType = type;
    notifyListeners();
  }

  void touch() => notifyListeners();

  void clear() {
    lines.clear();
    partyId = null;
    mode = PayMode.cash;
    orderType = OrderType.dineIn;
    discount = 0;
    table = '';
    note = '';
    kotNote = '';
    refNo = '';
    paidFull = true;
    upiAmt = null;
    cashAmt = null;
    discPct = null;
    sentQty.clear();
    generation++;
    notifyListeners();
  }
}

/// Quick-bill draft survives switching screens.
final quickDraft = BillDraft();

enum BillMode { quick, newVoucher, edit, table }

const _red = Color(0xFFFF1A1A);
const _amber = Color(0xFFFFC107);
const _lightGreen = Color(0xFFB9F6CA);

/// EZO "Select Items": categories on the left, item cards on the right,
/// Total / Received / UPI-Cash and DETAILS · KOT · SAVE at the bottom.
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
  bool _searching = false;
  String _current = '';
  final _sectionKeys = <String, GlobalKey>{};
  final _scroll = ScrollController();
  late final BillDraft draft;
  late final VKind kind;
  AppStore? _store;
  bool _saving = false;
  bool _payTyping = false; // a box in the payment bar is being typed in
  bool _finished = false; // held, saved or split: Back has nothing left to send
  final _upiCtl = TextEditingController();
  final _cashCtl = TextEditingController();
  final _givenCtl = TextEditingController();
  final _discCtl = TextEditingController();
  final _upiFocus = FocusNode();
  final _cashFocus = FocusNode();
  bool _discIsPct = false;
  int _given = 0;
  int _gen = -1;

  static const _best = '__best';

  BillMode get mode => widget.mode;
  bool get _hasPayment => kind == VKind.sale || kind == VKind.purchase;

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
    draft.addListener(_onDraft);
    _onDraft();
  }

  /// Keeps the Cash / UPI / discount boxes in step with the bill.
  void _onDraft() {
    if (_gen != draft.generation) {
      _gen = draft.generation;
      _givenCtl.text = '';
      _given = 0;
      _discIsPct = draft.discPct != null;
      _discCtl.text = draft.discPct != null
          ? _trim(draft.discPct!)
          : draft.discount == 0
              ? ''
              : paiseToInput(draft.discount);
    }
    final store = _store;
    if (store == null) return;
    final total = _total(store);
    final (upi, cash) = draft.split(total);
    String show(int p) => p == 0 ? '' : _n(p);
    if (!_upiFocus.hasFocus && _upiCtl.text != show(upi)) _upiCtl.text = show(upi);
    if (!_cashFocus.hasFocus && _cashCtl.text != show(cash)) _cashCtl.text = show(cash);
  }

  static String _trim(double d) => d == d.roundToDouble() ? '${d.toInt()}' : '$d';

  Party? _party(AppStore store) => draft.partyId == null ? null : store.partyById(draft.partyId);
  bool _online(AppStore store) => _party(store)?.online == true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = StoreScope.read(context);
      _onDraft();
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
    draft.removeListener(_onDraft);
    if (widget.mode == BillMode.table) draft.removeListener(_syncTable);
    if (widget.mode != BillMode.quick) draft.dispose();
    _scroll.dispose();
    for (final c in [_upiCtl, _cashCtl, _givenCtl, _discCtl]) {
      c.dispose();
    }
    _upiFocus.dispose();
    _cashFocus.dispose();
    super.dispose();
  }

  /// Table orders are saved as you go, so nothing is lost if you leave.
  void _syncTable() {
    final t = widget.table!;
    t.lines = draft.lines.map((l) => l.copy()).toList();
    t.partyId = draft.partyId;
    t.note = draft.kotNote;
    _lock(t);
  }

  String get _title => switch (mode) {
        BillMode.quick => 'Select Items',
        BillMode.table => _store?.orderLabel(widget.table!.table) ?? 'Table',
        BillMode.edit => 'Edit ${kind.label} #${widget.editing!.no}',
        BillMode.newVoucher => 'New ${kind.label}',
      };

  bool get _printOn => _store?.flag('printOnSave') == true;

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final actions = [
      IconButton(
        tooltip: 'Search item',
        icon: Icon(_searching ? Icons.close : Icons.search, size: 30),
        onPressed: () => setState(() {
          _searching = !_searching;
          if (!_searching) _search = '';
        }),
      ),
      IconButton(
        tooltip: 'Clear bill',
        icon: const Icon(Icons.delete_sweep_outlined, size: 28),
        onPressed: () async {
          if (draft.lines.isEmpty) return;
          if (await confirm(context, 'Clear bill?', 'Remove all items from this bill?')) {
            if (mode == BillMode.table) {
              // Items already sent to the kitchen stay.
              draft.lines.removeWhere((l) => draft.lockedOf(l.itemId) == 0);
              for (final l in draft.lines) {
                l.qty = draft.lockedOf(l.itemId);
              }
              draft.touch();
            } else {
              draft.clear();
            }
          }
        },
      ),
    ];
    final body = Column(children: [
      _toolbar(context),
      Expanded(child: _menu(context)),
    ]);
    // Typing in Disc / P.P / Cash / Given: lift the payment bar above the keyboard.
    // While searching items it stays down, so the results keep the space.
    final bottom = Padding(
      padding: EdgeInsets.only(bottom: _payTyping ? MediaQuery.viewInsetsOf(context).bottom : 0),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (on) {
          if (mounted && on != _payTyping) setState(() => _payTyping = on);
        },
        child: _bottom(context),
      ),
    );
    if (mode == BillMode.quick) {
      return AppPage(title: _title, actions: actions, body: body, bottom: bottom, syncStrip: false);
    }
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _leftWithoutHold();
      },
      child: Scaffold(
        backgroundColor: Ezo.bg,
        appBar: EzoBar(title: _title, actions: actions),
        body: body,
        bottomNavigationBar: bottom,
      ),
    );
  }

  /// Closes this page once. Does nothing if Back already closed it while a
  /// save was still running, so the screen underneath is never closed too.
  void _close([bool? result]) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent || route.isFirst) return;
    Navigator.of(context).pop(result);
  }

  /// Back pressed without HOLD or SAVE: new items still go to the kitchen.
  Future<void> _leftWithoutHold() async {
    final store = _store;
    if (mode != BillMode.table || _finished || store == null) return;
    _finished = true;
    final t = widget.table!..note = draft.kotNote;
    if (t.lines.isEmpty || (t.unsent.isEmpty && t.note.trim().isEmpty)) return;
    final ctx = Navigator.of(context).context; // stays open after this page closes
    final print = _printOn;
    final kot = await store.sendTableKot(t);
    if (kot == null || !ctx.mounted) return;
    toast(ctx, '${store.orderLabel(t.table)}  •  KOT ${kot.no} sent');
    if (print) await PrintService.printKot(ctx, kot, store.settings);
  }

  Widget _box(String label, {VoidCallback? onTap, bool on = false, Widget? child}) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            backgroundColor: on ? Ezo.purple : Colors.white,
            foregroundColor: on ? Colors.white : Colors.black87,
            side: const BorderSide(color: Colors.black38),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            minimumSize: const Size(0, 44),
          ),
          onPressed: onTap,
          child: child ?? Text(label, style: const TextStyle(fontSize: 16)),
        ),
      );

  Widget _toolbar(BuildContext context) {
    final store = StoreScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_searching)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              autofocus: true,
              decoration: ezoField('Search item'),
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
        Wrap(alignment: WrapAlignment.end, runSpacing: 6, children: [
        if (store.canManage)
          _box('+ Item',
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ItemFormPage()))),
        if (mode == BillMode.quick || mode == BillMode.table) _box('HOLD', onTap: _hold),
        if (kind == VKind.sale)
          ListenableBuilder(
            listenable: draft,
            builder: (context, _) => _box('KOT NOTE',
                on: draft.kotNote.trim().isNotEmpty, onTap: () => _kotNote(context)),
          ),
        if (mode == BillMode.table) _box('SPLIT', onTap: _split),
        if (mode == BillMode.quick || (mode == BillMode.newVoucher && kind != VKind.purchase))
          ListenableBuilder(
            listenable: draft,
            builder: (context, _) => _box('Parcel',
                on: draft.orderType == OrderType.takeaway,
                onTap: () => draft.set(
                    type: draft.orderType == OrderType.takeaway
                        ? OrderType.dineIn
                        : OrderType.takeaway)),
          ),
        if (kind == VKind.sale)
          _box('',
              on: _printOn,
              onTap: () async {
                await store.setFlag('printOnSave', !_printOn);
                if (!context.mounted) return;
                setState(() {});
                toast(context, _printOn ? 'Bill will print on SAVE' : 'Printing on SAVE is off');
              },
              child: Icon(_printOn ? Icons.print : Icons.print_disabled_outlined, size: 26)),
        ]),
      ]),
    );
  }

  /// Kitchen note: tap ready-made notes or type a new one. Shown on the next KOT.
  Future<void> _kotNote(BuildContext context) async {
    final store = StoreScope.read(context);
    final picked = draft.kotNote
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => StatefulBuilder(builder: (sheet, set) {
        final all = {...store.kotNotes, ...picked}.toList();
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('KOT NOTE',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  const Text('Tap one or more. They are shown on the next KOT for this table.',
                      style: TextStyle(fontSize: 13, color: Colors.black54)),
                  if (store.isOwner) const DragHint(),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final n in all)
                      HoldDrag(
                        id: n,
                        group: 'notes',
                        enabled: store.isOwner,
                        onDrop: (dragged) {
                          store.setNoteOrder(moveOnto(store.kotNotes, dragged, n));
                          set(() {});
                        },
                        child: FilterChip(
                          label: Text(n, style: const TextStyle(fontSize: 16)),
                          selected: picked.contains(n),
                          onSelected: (on) => set(() {
                            picked.remove(n);
                            if (on) picked.add(n);
                          }),
                          onDeleted: store.isOwner && store.settings.kotNotes.contains(n)
                              ? () async {
                                  await store.removeKotNote(n);
                                  if (sheet.mounted) set(() => picked.remove(n));
                                }
                              : null,
                        ),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 20),
                      label: const Text('NEW NOTE', style: TextStyle(fontSize: 16)),
                      onPressed: () async {
                        final typed = await askText(context, 'New KOT note', '');
                        // Commas separate notes, so keep one typed note in one piece.
                        final n = typed?.replaceAll(',', ' ').trim() ?? '';
                        if (n.isEmpty) return;
                        await store.addKotNote(n);
                        if (sheet.mounted) {
                          set(() {
                            if (!picked.contains(n)) picked.add(n);
                          });
                        }
                      },
                    ),
                  ]),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => Navigator.of(sheet).pop(),
                    child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10), child: Text('DONE')),
                  ),
                ]),
          ),
        );
      }),
    );
    if (!mounted) return;
    draft.kotNote = picked.join(', ');
    draft.touch();
  }

  /// SPLIT: makes a new empty part of this table ("TABLE 1-B") for another order
  /// and returns to the tables list. This order stays as it is.
  Future<void> _split() async {
    final store = StoreScope.read(context);
    if (_finished) return;
    if (draft.lines.isEmpty) {
      toast(context, 'This table is free. Add items to it directly.');
      return;
    }
    final p = await store.addTablePart(widget.table!);
    if (!mounted) return;
    toast(context, '${store.orderLabel(p.table)} is ready for a new order');
    // Going back sends any new items of this table to the kitchen, as usual.
    _close();
  }

  /// Best sellers: only the starred items, all of them, in your own order.
  List<Item> _bestSellers(AppStore store, List<Item> items) =>
      store.orderedItems(items.where((i) => i.favourite));

  Widget _menu(BuildContext context) {
    final store = StoreScope.of(context);
    final purchase = kind == VKind.purchase;
    final all = store.items.where((i) => i.active || purchase).toList();
    if (all.isEmpty) {
      return const EmptyState(Icons.restaurant_menu, 'No items. Tap "+ Item" to add your menu.');
    }
    final q = _search.trim().toLowerCase();
    final sections = <String, List<Item>>{};
    if (q.isNotEmpty) {
      sections['SEARCH RESULTS'] = all
          .where((i) => i.name.toLowerCase().contains(q) || i.barcode.contains(q))
          .toList();
    } else {
      final best = _bestSellers(store, all);
      if (best.isNotEmpty) sections[_best] = best;
      for (final c in store.categories) {
        final l = store.orderedItems(all.where((i) => i.category == c));
        if (l.isNotEmpty) sections[c] = l;
      }
    }
    for (final k in sections.keys) {
      _sectionKeys.putIfAbsent(k, () => GlobalKey());
    }
    if (_current.isEmpty || !sections.containsKey(_current)) {
      _current = sections.keys.isEmpty ? '' : sections.keys.first;
    }

    final owner = store.isOwner;

    return LayoutBuilder(builder: (context, c) {
      final leftW = c.maxWidth < 500 ? c.maxWidth * .26 : 170.0;
      final gridW = c.maxWidth - leftW - 16;
      final cols = gridW < 520 ? 3 : (gridW / 130).floor();
      final cardW = (gridW - (cols - 1) * 8) / cols;
      final cardH = cardW + 132;

      return ListenableBuilder(
        listenable: draft,
        builder: (context, _) {
          int selIn(List<Item> l) => l.fold(0, (a, i) => a + draft.qtyOf(i.id));
          Widget catTile(String key) {
            final n = selIn(sections[key]!);
            final cur = key == _current;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: n > 0
                    ? _lightGreen
                    : cur
                        ? _amber
                        : Colors.white,
                child: InkWell(
                  onTap: () {
                    setState(() => _current = key);
                    final ctx = _sectionKeys[key]?.currentContext;
                    if (ctx != null) {
                      Scrollable.ensureVisible(ctx,
                          duration: const Duration(milliseconds: 250));
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                    child: Text(
                        '${key == _best ? 'Best Seller Items' : key} ($n)',
                        style: const TextStyle(fontSize: 15)),
                  ),
                ),
              ),
            );
          }

          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: leftW,
              color: const Color(0xFFE6E4F2),
              child: DragList(
                // Best Seller stays first; the owner holds and drags the others.
                header: sections.containsKey(_best) ? catTile(_best) : null,
                ids: [for (final k in sections.keys) if (k != _best) k],
                enabled: owner && q.isEmpty,
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 20),
                onOrder: (ids) {
                  store.setCatOrder(mergeOrder(store.categories, ids));
                  setState(() {});
                },
                builder: catTile,
              ),
            ),
            Expanded(
              child: CustomScrollView(
                controller: _scroll,
                slivers: [
                  for (final e in sections.entries) ...[
                    SliverToBoxAdapter(
                      child: Container(
                        key: _sectionKeys[e.key],
                        margin: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                        padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
                        decoration: const BoxDecoration(
                            border: Border(top: BorderSide(color: Ezo.purple, width: 1.5))),
                        child: Text(
                            e.key == _best ? 'BEST SELLER ITEMS' : e.key.toUpperCase(),
                            style: const TextStyle(color: Ezo.purple, fontSize: 14)),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisExtent: cardH,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => HoldDrag(
                            id: e.value[i].id,
                            group: e.key,
                            enabled: owner,
                            size: Size(cardW, cardH),
                            onDrop: (dragged) {
                              final ids =
                                  moveOnto([for (final x in e.value) x.id], dragged, e.value[i].id);
                              store.setItemOrder(mergeOrder(
                                  [for (final x in store.orderedItems(store.items)) x.id], ids));
                              setState(() {});
                            },
                            child: _ItemCard(
                              item: e.value[i],
                              draft: draft,
                              purchase: purchase,
                              width: cardW,
                              stock: e.value[i].trackStock ? store.stockOf(e.value[i].id) : null,
                              holdToDrag: owner,
                            ),
                          ),
                          childCount: e.value.length,
                        ),
                      ),
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ),
          ]);
        },
      );
    });
  }

  // ----------------------------------------------------------------- bottom

  int _total(AppStore store) => computeTotals(
          draft.lines,
          widget.editing?.gstInclusive ?? store.settings.gstInclusive,
          draft.discount)
      .total;

  String _n(int p) => (p / 100).toStringAsFixed(p % 100 == 0 ? 0 : 2);

  InputDecoration _small(String hint, {String? prefix}) => InputDecoration(
        isDense: true,
        hintText: hint,
        prefixText: prefix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: const OutlineInputBorder(),
      );

  Widget _bottom(BuildContext context) => ListenableBuilder(
        listenable: draft,
        builder: (context, _) {
          final store = StoreScope.of(context);
          final total = _total(store);
          final (upi, cash) = draft.split(total);
          final empty = draft.lines.isEmpty;
          final due = total - upi - cash;
          final online = _online(store);
          final ret = _given - cash;
          const t15 = TextStyle(fontSize: 15);
          return Material(
            color: Colors.white,
            elevation: 8,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // Total + discount
                  Row(children: [
                    Text('Total: ${_n(total)}',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    const Text('Disc ', style: t15),
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: _discCtl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: t15,
                        decoration: _small('0'),
                        onChanged: (v) {
                          if (_discIsPct) {
                            final p = double.tryParse(v.trim()) ?? 0;
                            draft.discPct = p.clamp(0, 100).toDouble();
                          } else {
                            draft.discPct = null;
                            draft.discount = parsePaise(v) ?? 0;
                          }
                          draft.touch();
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('₹')),
                        ButtonSegment(value: true, label: Text('%')),
                      ],
                      selected: {_discIsPct},
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity(horizontal: -4, vertical: -4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onSelectionChanged: (v) {
                        setState(() => _discIsPct = v.first);
                        _discCtl.text = '';
                        draft.discPct = null;
                        draft.discount = 0;
                        draft.touch();
                      },
                    ),
                  ]),
                  if (draft.discount > 0)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text('Discount ₹${_n(draft.discount)}',
                          style: const TextStyle(fontSize: 12, color: Colors.deepOrange)),
                    ),
                  if (_hasPayment && online)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.all(8),
                      color: const Color(0xFFFFF3E0),
                      child: Text(
                          'ONLINE ORDER (${_party(store)!.name}): not added to counter cash/UPI. '
                          'Paid later by the app.',
                          style: const TextStyle(fontSize: 13)),
                    ),
                  if (_hasPayment && !online) ...[
                    const SizedBox(height: 4),
                    Row(children: [
                      _pill('P.P', PayMode.upi, upi > 0),
                      SizedBox(
                        width: 64,
                        child: TextField(
                          controller: _upiCtl,
                          focusNode: _upiFocus,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: t15,
                          decoration: _small('0'),
                          onChanged: (v) {
                            final p = parsePaise(v) ?? 0;
                            draft.upiAmt = p;
                            if (draft.paidFull) draft.mode = p > 0 ? PayMode.upi : PayMode.cash;
                            draft.touch();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      _pill('Cash', PayMode.cash, cash > 0),
                      SizedBox(
                        width: 64,
                        child: TextField(
                          controller: _cashCtl,
                          focusNode: _cashFocus,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: t15,
                          decoration: _small('0'),
                          onChanged: (v) {
                            final p = parsePaise(v) ?? 0;
                            if (draft.paidFull) {
                              final u = total - p;
                              draft.upiAmt = u < 0 ? 0 : u;
                              draft.mode = u > 0 ? PayMode.upi : PayMode.cash;
                            } else {
                              draft.cashAmt = p;
                            }
                            draft.touch();
                          },
                        ),
                      ),
                    ]),
                    Row(children: [
                      SizedBox(
                        width: 26,
                        height: 30,
                        child: Checkbox(
                          value: draft.paidFull,
                          activeColor: Ezo.purple,
                          onChanged: (v) {
                            draft.paidFull = v ?? true;
                            draft.upiAmt = draft.paidFull ? null : 0;
                            draft.cashAmt = draft.paidFull ? null : 0;
                            draft.touch();
                          },
                        ),
                      ),
                      Text(kind == VKind.purchase ? 'Fully paid' : 'Fully received',
                          style: const TextStyle(fontSize: 13)),
                      const SizedBox(width: 10),
                      if (cash > 0) ...[
                        const Text('Given ', style: TextStyle(fontSize: 13)),
                        SizedBox(
                          width: 60,
                          child: TextField(
                            controller: _givenCtl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: const TextStyle(fontSize: 14),
                            decoration: _small(_n(cash)),
                            onChanged: (v) => setState(() => _given = parsePaise(v) ?? 0),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_given > 0)
                          Text(ret >= 0 ? 'Return ${_n(ret)}' : 'Short ${_n(-ret)}',
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: ret >= 0 ? Ezo.green : Colors.red)),
                      ],
                      const Spacer(),
                      if (due > 0 && !empty)
                        Text('Due ${_n(due)}',
                            style: const TextStyle(fontSize: 14, color: Colors.red)),
                    ]),
                  ],
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(flex: 4, child: _outBtn('DETAILS', () => _details(context))),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 8,
                      child: SizedBox(
                        height: 48,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Ezo.purple,
                            disabledBackgroundColor: const Color(0xFFDDDDDD),
                            disabledForegroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                          onPressed: empty || _saving ? null : _save,
                          child: FittedBox(
                            child: Text(
                                '${mode == BillMode.edit ? 'UPDATE' : 'SAVE'} (₹ ${_n(total)})',
                                style: const TextStyle(fontSize: 16)),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          );
        },
      );

  Widget _pill(String label, PayMode m, bool on) => Padding(
        padding: const EdgeInsets.only(right: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            FocusScope.of(context).unfocus();
            draft.paidFull = true;
            draft.upiAmt = null;
            draft.cashAmt = null;
            draft.mode = m;
            draft.touch();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: on ? const Color(0xFFB7AEF0) : Colors.white,
              border: Border.all(color: Ezo.purple, width: 1.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(label, style: const TextStyle(fontSize: 14)),
          ),
        ),
      );

  Widget _outBtn(String label, VoidCallback? onTap) => SizedBox(
        height: 48,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.black54,
            side: const BorderSide(color: Colors.black38, width: 1.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            padding: EdgeInsets.zero,
          ),
          onPressed: onTap,
          child: FittedBox(child: Text(label, style: const TextStyle(fontSize: 16))),
        ),
      );

  // ---------------------------------------------------------------- actions

  Future<void> _details(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Ezo.bg,
          appBar: const EzoBar(title: 'Bill Details'),
          body: CartPanel(draft: draft, page: widget, kind: kind),
        ),
      ));

  /// HOLD: keeps the bill open and sends new items to the kitchen (KOT).
  Future<void> _hold() async {
    if (_finished) return; // pressed twice
    final store = StoreScope.read(context);
    if (draft.lines.isEmpty) {
      if (mode == BillMode.quick) currentDest.value = Dest.tables; // held bills live with tables
      return;
    }
    if (await strictSyncBlocks(context)) return;
    if (!mounted) return;
    Kot? kot;
    String msg;
    if (mode == BillMode.table) {
      final t = widget.table!;
      t.lines = draft.lines.map((l) => l.copy()).toList();
      t.note = draft.kotNote;
      _finished = true;
      kot = await store.sendTableKot(t);
      msg = '${store.orderLabel(t.table)} on hold';
    } else {
      var n = 1;
      while (store.tableOrder('Hold $n') != null) {
        n++;
      }
      final name = draft.table.trim().isNotEmpty && store.tableOrder(draft.table.trim()) == null
          ? draft.table.trim()
          : 'Hold $n';
      final t = store.startTable(name);
      t.lines = draft.lines.map((l) => l.copy()).toList();
      t.partyId = draft.partyId;
      t.note = draft.kotNote;
      kot = await store.sendTableKot(t);
      draft.clear();
      msg = 'Bill held as "$name". Open it from Tables.';
    }
    if (!mounted) return;
    toast(context, kot == null ? msg : '$msg  •  KOT ${kot.no} sent');
    if (kot != null && _printOn) await PrintService.printKot(context, kot, store.settings);
    if (!mounted) return;
    // HOLD takes you back to the tables (party) list.
    if (mode == BillMode.table) _close();
    currentDest.value = Dest.tables;
  }

  String _kotLabel() {
    if (mode == BillMode.table) return _store!.orderLabel(widget.table!.table);
    if (mode == BillMode.edit && widget.editing!.partyName.isNotEmpty) {
      return widget.editing!.partyName;
    }
    if (draft.table.isNotEmpty) return tableText(draft.table);
    return draft.orderType == OrderType.dineIn ? 'Counter' : draft.orderType.label;
  }

  Future<void> _save() async {
    final store = StoreScope.read(context);
    if (draft.lines.isEmpty || _finished || _saving) return;
    final total = _total(store);
    final (upi, cash) = _hasPayment && !_online(store) ? draft.split(total) : (0, 0);
    if (_hasPayment && upi + cash < total && draft.partyId == null) {
      toast(context, kind == VKind.purchase
          ? 'Not fully paid: pick the supplier in DETAILS first'
          : 'Not fully received: pick the customer in DETAILS first');
      return;
    }
    if (await strictSyncBlocks(context)) return;
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final isTable = mode == BillMode.table;
      final payMode = !_hasPayment
          ? PayMode.cash
          : upi + cash == 0
              ? PayMode.credit
              : upi > 0
                  ? PayMode.upi
                  : PayMode.cash;
      // The KOT goes out first, so every saved bill has its kitchen ticket.
      Kot? kot;
      var kotIds = <String>[...?widget.editing?.kotIds];
      final noKot = store.isOnlineOrder(draft.partyId); // Swiggy/Zomato: no KOT
      if (isTable) {
        final t = widget.table!;
        t.lines = draft.lines.map((l) => l.copy()).toList();
        t.partyId = draft.partyId;
        t.note = draft.kotNote;
        draft.kotNote = '';
        kot = await store.sendTableKot(t);
        kotIds = [...t.kotIds];
        draft.locked.addAll(t.sent);
      } else if (kind == VKind.sale && !noKot) {
        // New bill: everything. Edited bill: only what was added now.
        final before = {for (final l in widget.editing?.lines ?? <SaleLine>[]) l.itemId: l.qty};
        final added = [
          for (final l in mode == BillMode.quick ? draft.unsent : draft.lines)
            if (l.qty > (before[l.itemId] ?? 0)) l.copy()..qty = l.qty - (before[l.itemId] ?? 0),
        ];
        kot = await store.addKot(_kotLabel(), added, note: draft.kotNote);
        if (kot != null) kotIds.add(kot.id);
        draft.kotNote = '';
      }

      final sale = await store.saveVoucher(
        kind: kind,
        lines: draft.lines,
        editing: widget.editing,
        partyId: draft.partyId,
        discount: draft.discount,
        mode: payMode,
        orderType: isTable ? OrderType.dineIn : draft.orderType,
        // Party tables: the party name is the table, so no separate table no.
        table: isTable
            ? (store.partyById(widget.table!.table) != null ? '' : widget.table!.table)
            : (draft.orderType == OrderType.dineIn ? draft.table.trim() : ''),
        note: draft.note.trim(),
        refNo: draft.refNo.trim(),
        upiAmt: _hasPayment ? upi : null,
        cashAmt: _hasPayment ? cash : null,
        kotIds: kotIds,
      );
      if (isTable) await store.closeTable(widget.table!);
      _finished = true;
      if (!mounted) return;
      final st = store.settings;

      final print = _printOn && kind == VKind.sale;
      if (mode == BillMode.quick) draft.clear();
      if (!mounted) return;
      toast(context,
          '${kind.label} ${sale.no} ${mode == BillMode.edit ? 'updated' : 'saved'}  •  ${sale.payLabel}  •  ${money(sale.totals.total)}');
      if (kot != null && print) await PrintService.printKot(context, kot, st);
      if (print && mounted) await PrintService.printSale(context, sale, st);
      if (mounted && mode != BillMode.quick) _close(true);
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

/// One item card: picture, name, qty box and price box. Red when in the bill.
class _ItemCard extends StatelessWidget {
  final Item item;
  final BillDraft draft;
  final bool purchase;
  final double width;
  final int? stock;
  final bool holdToDrag; // owner: holding moves the item instead of reducing it
  const _ItemCard(
      {required this.item,
      required this.draft,
      required this.purchase,
      required this.width,
      this.stock,
      this.holdToDrag = false});

  Future<int?> _ask(BuildContext context, String title, String initial, bool money) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: money
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.number,
          decoration: ezoField(money ? 'Rate (₹)' : 'Quantity'),
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('OK')),
        ],
      ),
    );
    c.dispose();
    if (r == null) return null;
    return money ? parsePaise(r) : int.tryParse(r.trim());
  }

  @override
  Widget build(BuildContext context) {
    final line = draft.lineOf(item.id);
    final qty = line?.qty ?? 0;
    final price = line?.price ?? (purchase && item.cost > 0 ? item.cost : item.price);
    final on = qty > 0;
    String n(int p) => (p / 100).toStringAsFixed(p % 100 == 0 ? 0 : 2);
    final imgSize = width - 12;

    Widget box(String text, {bool price = false, VoidCallback? onTap}) {
      final t = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              style: TextStyle(
                  fontSize: price ? 24 : 18,
                  height: 1.1,
                  color: price ? Ezo.purple : Colors.black87,
                  fontWeight: price ? FontWeight.w900 : FontWeight.w700)),
        ),
      );
      return SizedBox(
        width: double.infinity,
        height: price ? 34 : 26,
        child: GestureDetector(
          onTap: onTap,
          child: price
              ? Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3CD),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Center(child: t),
                )
              : Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Ezo.purple, width: 1.5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Center(child: t),
                ),
        ),
      );
    }

    return Material(
      color: on ? _red : Colors.white,
      child: InkWell(
        onTap: () {
          Sounds.tap();
          HapticFeedback.selectionClick();
          draft.add(item, purchase: purchase);
        },
        onLongPress: !holdToDrag && qty > draft.lockedOf(item.id)
            ? () => draft.change(item.id, -1)
            : null,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(children: [
            Stack(children: [
              ItemThumb(item, size: imgSize),
              if (on && draft.lockedOf(item.id) > 0)
                Positioned(
                  left: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    color: Colors.black87,
                    child: Text('${draft.lockedOf(item.id)} sent',
                        style: const TextStyle(
                            color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
              // Removes only what was added now; what the kitchen already has stays.
              if (qty > draft.lockedOf(item.id))
                Positioned(
                  right: 0,
                  top: 0,
                  child: GestureDetector(
                    onTap: () => draft.setLine(item.id, 0, price),
                    child: Container(
                      decoration: BoxDecoration(
                        color: _red,
                        border: Border.all(color: Colors.white, width: 1.5),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(Icons.close, color: Colors.white, size: 18),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 4),
            Expanded(
              child: Center(
                child: Text(
                  item.name.toUpperCase(),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w900, height: 1.15, color: Colors.black87),
                ),
              ),
            ),
            if (stock != null)
              Text('Stk $stock',
                  style: TextStyle(
                      fontSize: 11,
                      color: on ? Colors.white : (stock! <= item.lowStock ? Colors.red : Colors.black45))),
            const SizedBox(height: 2),
            box('₹${n(price)}', price: true, onTap: () async {
              final p = await _ask(context, '${item.name}: rate', paiseToInput(price), true);
              if (p == null) return;
              if (qty == 0) draft.add(item, purchase: purchase);
              draft.setLine(item.id, qty == 0 ? 1 : qty, p);
            }),
            const SizedBox(height: 3),
            box('Qty $qty', onTap: () async {
              final q = await _ask(context, '${item.name}: quantity', '$qty', false);
              if (q == null) return;
              if (qty == 0 && q > 0) draft.add(item, purchase: purchase);
              draft.setLine(item.id, q, price);
            }),
          ]),
        ),
      ),
    );
  }
}

/// Bill details: order type, table, items, customer, discount and note.
class CartPanel extends StatefulWidget {
  final BillDraft draft;
  final BillingPage page;
  final VKind kind;
  const CartPanel({super.key, required this.draft, required this.page, required this.kind});
  @override
  State<CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<CartPanel> {
  late final _table = TextEditingController(text: d.table);
  late final _discount =
      TextEditingController(text: d.discount == 0 ? '' : paiseToInput(d.discount));
  late final _note =
      TextEditingController(text: mode == BillMode.table ? d.kotNote : d.note);
  late final _ref = TextEditingController(text: d.refNo);

  BillDraft get d => widget.draft;
  BillMode get mode => widget.page.mode;
  VKind get kind => widget.kind;

  @override
  void initState() {
    super.initState();
    d.addListener(_onDraft);
  }

  void _onDraft() {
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
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true) {
      d.setLine(l.itemId, int.tryParse(qty.text.trim()) ?? l.qty, parsePaise(rate.text) ?? l.price);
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
        d.lines, widget.page.editing?.gstInclusive ?? store.settings.gstInclusive, d.discount);
    final isTable = mode == BillMode.table;
    final showType = !isTable && kind != VKind.purchase;
    final sentMap = isTable ? widget.page.table!.sent : d.sentQty;

    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(14), children: [
          if (showType)
            SegmentedButton<OrderType>(
              segments: [
                for (final t in OrderType.values)
                  ButtonSegment(value: t, label: Text(t == OrderType.takeaway ? 'Parcel' : t.label)),
              ],
              selected: {d.orderType},
              showSelectedIcon: false,
              onSelectionChanged: (s) => d.set(type: s.first),
            ),
          if (showType && d.orderType == OrderType.dineIn) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _table,
              decoration: ezoField('Table no.'),
              onChanged: (v) => d.table = v,
            ),
          ],
          if (kind == VKind.purchase)
            TextField(
              controller: _ref,
              decoration: ezoField('Supplier bill no. (optional)'),
              onChanged: (v) => d.refNo = v,
            ),
          const SizedBox(height: 10),
          if (isTable && store.partyById(widget.page.table!.table) != null)
            Text('Party: ${store.orderLabel(widget.page.table!.table).toUpperCase()}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))
          else
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: parties.any((p) => p.id == d.partyId) ? d.partyId : null,
                  key: ValueKey('party${d.partyId}'),
                  decoration: ezoField(''),
                  hint: Text(kind == VKind.purchase ? 'Select supplier' : 'Select party'),
                  items: [
                    for (final p in parties)
                      DropdownMenuItem<String>(value: p.id, child: Text(p.name)),
                  ],
                  onChanged: (v) {
                    if (v != null) d.set(party: v);
                  },
                ),
              ),
              if (store.isOwner)
                IconButton(
                  tooltip: 'Add party',
                  icon: const Icon(Icons.person_add_alt, size: 26),
                  onPressed: () async {
                    final p = await Navigator.of(context).push<Party>(
                        MaterialPageRoute(builder: (_) => PartyFormPage(initialType: wantType)));
                    if (p != null) d.set(party: p.id);
                  },
                ),
            ]),
          const SizedBox(height: 12),
          const Text('ITEMS', style: TextStyle(color: Ezo.purple, fontWeight: FontWeight.w700)),
          if (d.lines.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No items yet', textAlign: TextAlign.center),
            ),
          for (final l in d.lines)
            InkWell(
              onTap: () => _editLine(l),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      (sentMap[l.itemId] ?? 0) > 0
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
                  onPressed: () {
                    Sounds.tap();
                    d.change(l.itemId, 1);
                  },
                ),
                SizedBox(width: 80, child: Text(money(l.amount), textAlign: TextAlign.right)),
              ]),
            ),
          if (d.lines.isNotEmpty)
            const Text('Tap an item to change quantity or rate',
                style: TextStyle(fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 12),
          TextField(
            controller: _discount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: ezoField('Discount (₹)'),
            onChanged: (v) {
              d.discPct = null;
              d.discount = parsePaise(v) ?? 0;
              d.touch();
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            decoration: ezoField(isTable ? 'KOT note (e.g. less spicy)' : 'Note (optional)'),
            onChanged: (v) => isTable ? d.kotNote = v : d.note = v,
          ),
          const SizedBox(height: 14),
          _row('Items total', money(totals.gross)),
          if (totals.discount > 0) _row('Discount', '-${money(totals.discount)}'),
          if (totals.tax > 0) _row('Tax', money(totals.tax)), // very old bills only
          if (totals.roundOff != 0) _row('Round off', money(totals.roundOff)),
          const Divider(),
          _row('Grand total', money(totals.total), bold: true),
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Align(
            alignment: Alignment.centerRight,
            child: EzoPill('DONE', onTap: () => Navigator.of(context).pop()),
          ),
        ),
      ),
    ]);
  }

  Widget _row(String l, String r, {bool bold = false}) {
    final style =
        TextStyle(fontSize: bold ? 18 : 14, fontWeight: bold ? FontWeight.bold : FontWeight.normal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(child: Text(l, style: style)),
        Text(r, style: style),
      ]),
    );
  }
}

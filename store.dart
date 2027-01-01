import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:sembast/sembast.dart';

import '../util/format.dart';
import 'db_open.dart';
import 'models.dart';

/// Implemented by the cloud sync module; the store tells it about every change.
abstract class CloudHook {
  void push(String col, String id, Map<String, Object?> data);
  void remove(String col, String id);
  void pushSettings(Map<String, Object?> data);
}

/// Settings that belong to one device and are never synced.
const deviceOnlySettings = ['printerMac', 'printerName', 'seeded', 'paper'];

/// Holds all app data in memory and saves every change to the local database.
/// Cloud sync (next step) will plug in here.
class AppStore extends ChangeNotifier {
  late Database _db;
  final _itemsStore = stringMapStoreFactory.store('items');
  final _partiesStore = stringMapStoreFactory.store('parties');
  final _salesStore = stringMapStoreFactory.store('sales'); // all vouchers
  final _paymentsStore = stringMapStoreFactory.store('payments');
  final _expensesStore = stringMapStoreFactory.store('expenses');
  final _tablesStore = stringMapStoreFactory.store('tables');
  final _kotsStore = stringMapStoreFactory.store('kots');
  final _binStore = stringMapStoreFactory.store('bin');
  final _metaStore = stringMapStoreFactory.store('meta');

  List<Item> items = [];
  List<Party> parties = [];
  List<Sale> vouchers = []; // newest first, every kind
  List<Payment> payments = []; // newest first
  List<Expense> expenses = []; // newest first
  List<TableOrder> openTables = [];
  List<Kot> kots = []; // newest first
  List<BinEntry> bin = []; // newest first
  Settings settings = Settings();
  Map<String, int> _seq = {};
  Map<String, Object?> _flags = {};
  String deviceCode = '';
  String deviceId = '';
  CloudHook? cloud;

  /// The person signed in on this phone, recorded with everything they delete.
  String get who => '${_flags['who'] ?? ''}';

  Future<void> setWho(String label) async {
    if (label != who) await setFlag('who', label);
  }

  String get deviceLabel => deviceCode.isEmpty ? 'another device' : 'device $deviceCode';

  /// 'owner', 'manager' or 'staff'. Without cloud login the device user is the owner.
  String role = 'owner';
  bool get isOwner => role == 'owner';

  /// Owner or manager: edit/cancel/delete, reports, purchases, expenses, items.
  bool get canManage => role != 'staff';

  Future<void> setRole(String r) async {
    role = r;
    await setFlag('role', r);
    notifyListeners();
  }

  void _push(String col, String id, Map<String, Object?> m) => cloud?.push(col, id, m);
  void _remove(String col, String id) => cloud?.remove(col, id);

  Future<void> init() async {
    _db = await openAppDatabase('kalino_pos.db');
    await _loadAll();
    if (!settings.seeded) {
      await _seedSampleMenu();
      settings.seeded = true;
      await saveSettings(settings);
    }
    await purgeBin();
  }

  Future<void> _loadAll() async {
    items = (await _itemsStore.find(_db)).map((r) => Item.fromMap(r.value)).toList();
    parties =
        (await _partiesStore.find(_db)).map((r) => Party.fromMap(r.value)).toList();
    vouchers = (await _salesStore.find(_db)).map((r) => Sale.fromMap(r.value)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    payments =
        (await _paymentsStore.find(_db)).map((r) => Payment.fromMap(r.value)).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    expenses =
        (await _expensesStore.find(_db)).map((r) => Expense.fromMap(r.value)).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    openTables = (await _tablesStore.find(_db))
        .map((r) => TableOrder.fromMap(r.value))
        .toList();
    kots = (await _kotsStore.find(_db)).map((r) => Kot.fromMap(r.value)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    bin = (await _binStore.find(_db)).map((r) => BinEntry.fromMap(r.value)).toList()
      ..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));

    final s = await _metaStore.record('settings').get(_db);
    settings = s != null ? Settings.fromMap(s) : Settings();
    final seq = await _metaStore.record('seq').get(_db) ?? const {};
    _seq = seq.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 1));
    _flags = Map<String, Object?>.from(await _metaStore.record('flags').get(_db) ?? const {});
    deviceCode = (_flags['device'] as String?) ?? '';
    deviceId = (_flags['deviceId'] as String?) ?? '';
    if (deviceId.isEmpty) {
      deviceId = newId();
      _flags['deviceId'] = deviceId;
      await _metaStore.record('flags').put(_db, Map<String, Object?>.from(_flags));
    }
    role = (_flags['role'] as String?) ?? 'owner';
    // Step 1 stored the sale counter as 'bill'.
    if (_seq.containsKey('bill') && !_seq.containsKey('sale')) {
      _seq['sale'] = _seq['bill']!;
    }
    _sortItems();
    _sortParties();
  }

  int _peek(String key) => _seq[key] ?? 1;

  /// Highest number already used (also by other phones), so a phone that just
  /// logged in continues the numbering instead of starting again at 1.
  int _lastUsed(String key) {
    var n = 0;
    if (key == 'kot') {
      for (final k in kots) {
        if (k.no > n) n = k.no;
      }
    } else {
      for (final v in vouchers) {
        if (v.kind.name == key && v.dev == deviceCode && v.no > n) n = v.no;
      }
    }
    return n;
  }

  Future<int> _take(String key, DatabaseClient txn) async {
    final last = _lastUsed(key);
    final n = _peek(key) > last ? _peek(key) : last + 1;
    _seq[key] = n + 1;
    await _metaStore.record('seq').put(txn, Map<String, Object?>.from(_seq));
    return n;
  }

  // ================================================================ Items
  List<String> get categories {
    final set = <String>{for (final i in items) i.category, ...settings.itemCats};
    final byName = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return orderKeys(byName, settings.catOrder);
  }

  List<String> get partyCategories {
    final set = <String>{
      for (final p in parties)
        if (p.category.isNotEmpty) p.category,
      ...settings.partyCats,
    };
    return set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<void> addItemCategory(String name) async {
    final n = name.trim();
    if (n.isEmpty || categories.contains(n)) return;
    final s = settings.copy()..itemCats = [...settings.itemCats, n];
    await saveSettings(s);
  }

  Future<void> addPartyCategory(String name) async {
    final n = name.trim();
    if (n.isEmpty || partyCategories.contains(n)) return;
    final s = settings.copy()..partyCats = [...settings.partyCats, n];
    await saveSettings(s);
  }

  /// Renames a category on every item that uses it.
  Future<void> renameItemCategory(String from, String to) async {
    final t = to.trim();
    if (t.isEmpty || t == from) return;
    for (final i in items.where((i) => i.category == from).toList()) {
      i.category = t;
      await saveItem(i);
    }
    final s = settings.copy()
      ..itemCats = [for (final c in settings.itemCats) c == from ? t : c]
      ..catOrder = [for (final c in settings.catOrder) c == from ? t : c];
    await saveSettings(s);
  }

  /// Deletes a category: its items move to "General".
  Future<void> deleteItemCategory(String name) async {
    for (final i in items.where((i) => i.category == name).toList()) {
      i.category = 'General';
      await saveItem(i);
    }
    final s = settings.copy()..itemCats = settings.itemCats.where((c) => c != name).toList();
    await saveSettings(s);
  }

  /// Last bill date for a party (for "3 days ago" on Select Party).
  DateTime? lastBillFor(String partyId) {
    for (final v in vouchers) {
      if (v.partyId == partyId && v.kind == VKind.sale && !v.cancelled) return v.dateTime;
    }
    return null;
  }

  Item? itemById(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// Opening stock + purchases - sales.
  int stockOf(String itemId) {
    final item = itemById(itemId);
    var s = item?.openingStock ?? 0;
    for (final v in vouchers) {
      if (!v.counts) continue;
      for (final l in v.lines) {
        if (l.itemId != itemId) continue;
        s += v.kind == VKind.purchase ? l.qty : -l.qty;
      }
    }
    return s;
  }

  List<Item> get lowStockItems => items
      .where((i) => i.trackStock && stockOf(i.id) <= i.lowStock)
      .toList();

  Future<void> saveItem(Item item) async {
    final idx = items.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      items[idx] = item;
    } else {
      items.add(item);
    }
    _sortItems();
    await _itemsStore.record(item.id).put(_db, item.toMap());
    _push('items', item.id, item.toMap());
    notifyListeners();
  }

  /// Owner only. Items stay on every phone until the owner deletes them.
  Future<void> deleteItem(String id) async {
    if (!isOwner) return;
    final it = itemById(id);
    if (it != null) await _toBin('items', id, it.toMap(), 'Item: ${it.name}');
    items.removeWhere((e) => e.id == id);
    await _itemsStore.record(id).delete(_db);
    _remove('items', id);
    notifyListeners();
  }

  void _sortItems() => items.sort((a, b) {
        final c = a.category.toLowerCase().compareTo(b.category.toLowerCase());
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

  // ================================================================ Parties
  Party? partyById(String? id) {
    if (id == null) return null;
    for (final p in parties) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Positive = party owes you. Negative = you owe the party.
  int partyBalance(String partyId) {
    var bal = partyById(partyId)?.opening ?? 0;
    for (final v in vouchers) {
      if (v.partyId != partyId) continue;
      bal += v.kind == VKind.purchase ? -v.due : v.due;
    }
    for (final p in payments) {
      if (p.partyId != partyId) continue;
      bal += p.dir == PayDir.moneyIn ? -p.amount : p.amount;
    }
    return bal;
  }

  Future<void> saveParty(Party party) async {
    final idx = parties.indexWhere((e) => e.id == party.id);
    if (idx >= 0) {
      parties[idx] = party;
    } else {
      parties.add(party);
    }
    _sortParties();
    await _partiesStore.record(party.id).put(_db, party.toMap());
    _push('parties', party.id, party.toMap());
    notifyListeners();
  }

  /// Owner only. Parties stay on every phone until the owner deletes them.
  Future<void> deleteParty(String id) async {
    if (!isOwner) return;
    final p = partyById(id);
    if (p != null) await _toBin('parties', id, p.toMap(), 'Party: ${p.name}');
    parties.removeWhere((e) => e.id == id);
    await _partiesStore.record(id).delete(_db);
    _remove('parties', id);
    notifyListeners();
  }

  void _sortParties() =>
      parties.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  // ================================================================ Vouchers
  List<Sale> get sales => vouchers.where((v) => v.kind == VKind.sale).toList();

  List<Sale> ofKind(VKind k) => vouchers.where((v) => v.kind == k).toList();

  Sale? voucherById(String? id) {
    if (id == null) return null;
    for (final v in vouchers) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// Creates a new voucher, or replaces [editing] (keeps its number and date).
  Future<Sale> saveVoucher({
    required VKind kind,
    required List<SaleLine> lines,
    Sale? editing,
    String? partyId,
    int discount = 0,
    PayMode mode = PayMode.cash,
    OrderType orderType = OrderType.dineIn,
    String table = '',
    String note = '',
    String refNo = '',
    int? upiAmt,
    int? cashAmt,
    List<String>? kotIds,
  }) async {
    final party = partyById(partyId);
    late Sale sale;
    await _db.transaction((txn) async {
      sale = Sale(
        id: editing?.id ?? newId(),
        kind: kind,
        no: editing?.no ?? await _take(kind.name, txn),
        date: editing?.date ?? DateTime.now().millisecondsSinceEpoch,
        partyId: party?.id,
        partyName: party?.name ?? '',
        lines: lines.map((l) => l.copy()).toList(),
        gstInclusive: editing?.gstInclusive ?? settings.gstInclusive,
        discount: discount,
        mode: mode,
        orderType: orderType,
        table: table,
        note: note,
        refNo: refNo,
        dev: editing?.dev ?? deviceCode,
        convertedTo: editing?.convertedTo,
        upiAmt: upiAmt,
        cashAmt: cashAmt,
        starred: editing?.starred ?? false,
        kotIds: [...(kotIds ?? editing?.kotIds ?? const <String>[])],
      );
      await _salesStore.record(sale.id).put(txn, sale.toMap());
    });
    _push('sales', sale.id, sale.toMap());
    vouchers.removeWhere((v) => v.id == sale.id);
    vouchers.insert(0, sale);
    vouchers.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
    return sale;
  }

  Future<void> cancelVoucher(Sale v) async {
    v.cancelled = true;
    await _salesStore.record(v.id).put(_db, v.toMap());
    _push('sales', v.id, v.toMap());
    notifyListeners();
  }

  /// One-tap change of how a bill was paid (from the dashboard).
  Future<void> setVoucherMode(Sale v, PayMode m) async {
    final t = v.totals.total;
    if ((m == PayMode.upi && v.upiPart == t) || (m == PayMode.cash && v.cashPart == t)) return;
    final nv = v.withMode(m);
    final i = vouchers.indexWhere((x) => x.id == v.id);
    if (i >= 0) vouchers[i] = nv;
    await _salesStore.record(v.id).put(_db, nv.toMap());
    _push('sales', v.id, nv.toMap());
    notifyListeners();
  }

  /// Owner only: removes a bill completely, together with its KOTs
  /// (kept 30 days in the recycle bin).
  Future<void> deleteVoucher(Sale v) async {
    if (!isOwner) return;
    final linked = kotsOfBill(v, kots, vouchers, openTables);
    if (v.kotIds.isEmpty) v.kotIds.addAll(linked.map((k) => k.id));
    for (final k in linked) {
      await deleteKot(k);
    }
    await _toBin('sales', v.id, v.toMap(),
        '${v.kind.label} #${v.no}  ${v.partyName}  ${money(v.totals.total)}');
    vouchers.removeWhere((x) => x.id == v.id);
    await _salesStore.record(v.id).delete(_db);
    _remove('sales', v.id);
    notifyListeners();
  }

  /// Owner only: removes a KOT (kept 30 days in the recycle bin).
  Future<void> deleteKot(Kot k) async {
    if (!isOwner) return;
    await _toBin('kots', k.id, k.toMap(), 'KOT #${k.no}  ${k.label}');
    kots.removeWhere((x) => x.id == k.id);
    await _kotsStore.record(k.id).delete(_db);
    _remove('kots', k.id);
    notifyListeners();
  }

  /// Star / unstar a bill so the owner can check it later.
  Future<void> setVoucherStar(Sale v, bool on) async {
    v.starred = on;
    await _salesStore.record(v.id).put(_db, v.toMap());
    _push('sales', v.id, v.toMap());
    notifyListeners();
  }

  Future<void> setKotStar(Kot k, bool on) async {
    k.starred = on;
    await _kotsStore.record(k.id).put(_db, k.toMap());
    _push('kots', k.id, k.toMap());
    notifyListeners();
  }

  /// Undo a cancel.
  Future<void> uncancelVoucher(Sale v) async {
    v.cancelled = false;
    await _salesStore.record(v.id).put(_db, v.toMap());
    _push('sales', v.id, v.toMap());
    notifyListeners();
  }

  // ================================================================ Recycle bin
  Future<void> _toBin(String col, String id, Map<String, Object?> data, String label) async {
    final e = BinEntry(
      id: id,
      col: col,
      label: label,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
      by: '${kIsWeb ? 'Web app' : 'Phone app'}${deviceCode.isEmpty ? '' : ', device $deviceCode'}',
      who: who,
      data: data,
    );
    bin.removeWhere((x) => x.id == id);
    bin.insert(0, e);
    await _binStore.record(id).put(_db, e.toMap());
    _push('bin', id, e.toMap());
  }

  Future<void> restoreFromBin(BinEntry e) async {
    applyRemote(e.col, e.id, e.data); // puts it back in memory + local db
    _push(e.col, e.id, e.data);
    bin.removeWhere((x) => x.id == e.id);
    await _binStore.record(e.id).delete(_db);
    _remove('bin', e.id);
    if (e.col == 'sales') {
      // Bring back the KOTs that were deleted with this bill.
      final ids = Sale.fromMap(e.data).kotIds;
      for (final k in bin.where((x) => x.col == 'kots' && ids.contains(x.id)).toList()) {
        await restoreFromBin(k);
      }
    }
    flushRemote();
    notifyListeners();
  }

  /// Permanently removes bin entries older than 30 days.
  Future<void> purgeBin() async {
    if (!canManage) return;
    final cutoff = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    final old = bin.where((e) => e.deletedAt < cutoff).toList();
    for (final e in old) {
      bin.remove(e);
      await _binStore.record(e.id).delete(_db);
      _remove('bin', e.id);
    }
    if (old.isNotEmpty) notifyListeners();
  }

  // ================================================================ Backup reminder
  DateTime? get lastBackup {
    final v = _flags['lastBackup'];
    return v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
  }

  bool get backupDue {
    final l = lastBackup;
    return l == null || DateTime.now().difference(l).inDays >= 7;
  }

  Future<void> markBackedUp() async {
    await setFlag('lastBackup', DateTime.now().millisecondsSinceEpoch);
    notifyListeners();
  }

  /// Estimate / order -> sale bill.
  Future<Sale> convertToSale(Sale src) async {
    final sale = await saveVoucher(
      kind: VKind.sale,
      lines: src.lines,
      partyId: src.partyId,
      discount: src.discount,
      mode: src.mode,
      orderType: src.orderType,
      table: src.table,
      note: src.note,
    );
    src.convertedTo = sale.id;
    await _salesStore.record(src.id).put(_db, src.toMap());
    _push('sales', src.id, src.toMap());
    notifyListeners();
    return sale;
  }

  List<Sale> between(VKind kind, DateTime from, DateTime to) => vouchers
      .where((v) =>
          v.kind == kind && !v.dateTime.isBefore(from) && v.dateTime.isBefore(to))
      .toList();

  // ================================================================ Tables & KOT
  /// Numbered tables, then any held bills ("Hold 1"…) still open.
  List<String> get tableNames {
    final n = [for (var i = 1; i <= settings.tables; i++) '$i'];
    final all = [...n, ...openTables.map((t) => t.table).where((x) => !n.contains(x))];
    // Custom order (Arrange) first, then anything new.
    final order = settings.tableOrder.where(all.contains).toList();
    return [...order, ...all.where((x) => !order.contains(x))];
  }

  Future<void> setTableOrder(List<String> names) async {
    final s = settings.copy()..tableOrder = names;
    await saveSettings(s);
  }

  /// Shift: move a whole order to an empty table.
  Future<bool> shiftTable(TableOrder t, String to) async {
    if (tableOrder(to) != null || to == t.table) return false;
    final moved = TableOrder(
      id: newId(),
      table: to,
      startedAt: t.startedAt,
      lines: t.lines.map((l) => l.copy()).toList(),
      sent: Map.of(t.sent),
      partyId: partyById(to) != null ? to : t.partyId,
      note: t.note,
      kotIds: [...t.kotIds],
    );
    await saveTable(moved);
    await closeTable(t);
    return true;
  }

  /// Split: move [qty] of some items to another table (empty or running).
  Future<void> splitTable(TableOrder t, Map<String, int> qty, String to) async {
    final dest = startTable(to);
    // A new part of the same table ("TABLE 1-B") keeps the table's party.
    dest.partyId ??= partyById(to) != null ? to : t.partyId;
    dest.kotIds = {...dest.kotIds, ...t.kotIds}.toList();
    for (final e in qty.entries) {
      if (e.value <= 0) continue;
      final i = t.lines.indexWhere((l) => l.itemId == e.key);
      if (i < 0) continue;
      final src = t.lines[i];
      final n = e.value.clamp(0, src.qty);
      // Items already sent to the kitchen stay "sent" on the new table.
      final sentHere = (t.sent[e.key] ?? 0).clamp(0, src.qty);
      final sentMoved = n - (src.qty - sentHere) > 0 ? n - (src.qty - sentHere) : 0;
      src.qty -= n;
      if (src.qty == 0) t.lines.removeAt(i);
      if (sentMoved > 0) {
        t.sent[e.key] = sentHere - sentMoved;
        dest.sent[e.key] = (dest.sent[e.key] ?? 0) + sentMoved;
      }
      final d = dest.lines.indexWhere((l) => l.itemId == e.key);
      if (d >= 0) {
        dest.lines[d].qty += n;
      } else {
        dest.lines.add(src.copy()..qty = n);
      }
    }
    t.sent.removeWhere((k, v) => v <= 0);
    await saveTable(dest);
    if (t.lines.isEmpty) {
      await closeTable(t);
    } else {
      await saveTable(t);
    }
  }

  /// Name for a new part of a table: "TABLE 1-B", then "TABLE 1-C"...
  String nextSplitName(TableOrder t) {
    final base = orderLabel(t.table).toUpperCase().replaceFirst(RegExp(r'-[B-Z]$'), '');
    for (var c = 'B'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++) {
      final name = '$base-${String.fromCharCode(c)}';
      if (tableOrder(name) == null) return name;
    }
    return '$base-${newId()}';
  }

  /// SPLIT: a new empty part of the same table, for another order. Nothing is
  /// moved. It goes away when its own bill is saved.
  Future<TableOrder> addTablePart(TableOrder t) async {
    final p = TableOrder(
      id: newId(),
      table: nextSplitName(t),
      startedAt: DateTime.now().millisecondsSinceEpoch,
      partyId: t.partyId ?? (partyById(t.table) != null ? t.table : null),
      part: true,
    );
    await saveTable(p);
    return p;
  }

  TableOrder? tableOrder(String table) {
    for (final t in openTables) {
      if (t.table == table) return t;
    }
    return null;
  }

  TableOrder startTable(String table) =>
      tableOrder(table) ??
      TableOrder(
          id: newId(), table: table, startedAt: DateTime.now().millisecondsSinceEpoch);

  Future<void> saveTable(TableOrder t) async {
    if (t.lines.isEmpty && t.sent.isEmpty && !t.part) {
      openTables.removeWhere((e) => e.id == t.id);
      await _tablesStore.record(t.id).delete(_db);
      _remove('tables', t.id);
    } else {
      final idx = openTables.indexWhere((e) => e.id == t.id);
      if (idx >= 0) {
        openTables[idx] = t;
      } else {
        openTables.add(t);
      }
      await _tablesStore.record(t.id).put(_db, t.toMap());
      _push('tables', t.id, t.toMap());
    }
    notifyListeners();
  }

  Future<void> closeTable(TableOrder t) async {
    openTables.removeWhere((e) => e.id == t.id);
    await _tablesStore.record(t.id).delete(_db);
    _remove('tables', t.id);
    notifyListeners();
  }

  /// Creates a KOT. A note alone is also sent. Returns null if there is nothing to send.
  Future<Kot?> addKot(String label, List<SaleLine> lines, {String note = ''}) async {
    if (lines.isEmpty && note.trim().isEmpty) return null;
    late Kot kot;
    await _db.transaction((txn) async {
      kot = Kot(
        id: newId(),
        no: await _take('kot', txn),
        date: DateTime.now().millisecondsSinceEpoch,
        label: label,
        lines: lines.map((l) => l.copy()).toList(),
        note: note,
      );
      await _kotsStore.record(kot.id).put(txn, kot.toMap());
    });
    _push('kots', kot.id, kot.toMap());
    kots.insert(0, kot);
    notifyListeners();
    return kot;
  }

  /// Kitchen tapped DONE (or Undo with [done] false).
  Future<void> setKotDone(Kot k, bool done) async {
    k.doneAt = done ? DateTime.now().millisecondsSinceEpoch : 0;
    await _kotsStore.record(k.id).put(_db, k.toMap());
    _push('kots', k.id, k.toMap());
    notifyListeners();
  }

  // ================================================================ Biryani count
  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  int biryaniIn(DateTime day) => settings.biryaniIn[dayKey(day)] ?? 0;

  /// Biryanis gone out in [from]..[to], using each item's biryani count:
  /// everything sent to the kitchen (KOTs) plus online-app bills (no KOT).
  int biryaniOut(DateTime from, DateTime to) {
    bool inRange(DateTime t) => !t.isBefore(from) && t.isBefore(to);
    int count(List<SaleLine> lines) =>
        lines.fold(0, (n, l) => n + l.qty * (itemById(l.itemId)?.biryaniCount ?? 0));
    var n = 0;
    for (final k in kots) {
      if (inRange(k.dateTime)) n += count(k.lines);
    }
    for (final v in vouchers) {
      if (v.kind == VKind.sale && v.counts && inRange(v.dateTime) && isOnlineOrder(v.partyId)) {
        n += count(v.lines);
      }
    }
    return n;
  }

  Future<void> setBiryaniIn(DateTime day, int count) async {
    final s = settings.copy();
    s.biryaniIn[dayKey(day)] = count < 0 ? 0 : count;
    // Keep the last ~60 days only.
    final keys = s.biryaniIn.keys.toList()..sort();
    while (keys.length > 60) {
      s.biryaniIn.remove(keys.removeAt(0));
    }
    await saveSettings(s);
  }

  /// Name shown for an open order: the party (table) name, else "Table 3" / "Hold 1".
  String orderLabel(String key) =>
      partyById(key)?.name ?? (int.tryParse(key) != null ? 'Table $key' : key);

  /// Online-app parties (Swiggy/Zomato) get no kitchen ticket.
  bool isOnlineOrder(String? partyId) => partyId != null && partyById(partyId)?.online == true;

  /// Sends the new items (and note) of a table to the kitchen.
  Future<Kot?> sendTableKot(TableOrder t) async {
    final lines = t.unsent;
    final note = t.note.trim();
    if (t.lines.isEmpty) return null;
    // Marked as sent first, so pressing twice can't make two KOTs.
    t.sent = {for (final l in t.lines) l.itemId: l.qty};
    t.note = '';
    final kot = isOnlineOrder(t.partyId ?? t.table)
        ? null
        : await addKot(orderLabel(t.table), lines, note: note);
    if (kot != null) t.kotIds.add(kot.id);
    await saveTable(t);
    return kot;
  }

  /// Parties in the owner's chosen order (Arrange), then the rest by name.
  List<Party> orderedParties(Iterable<Party> list) {
    final pos = {for (var i = 0; i < settings.partyOrder.length; i++) settings.partyOrder[i]: i};
    final l = list.toList()
      ..sort((a, b) {
        final pa = pos[a.id], pb = pos[b.id];
        if (pa != null && pb != null) return pa.compareTo(pb);
        if (pa != null) return -1;
        if (pb != null) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return l;
  }

  /// Items in the owner's chosen order (Arrange), then the rest by name.
  List<Item> orderedItems(Iterable<Item> list) {
    final pos = {for (var i = 0; i < settings.itemOrder.length; i++) settings.itemOrder[i]: i};
    final l = list.toList()
      ..sort((a, b) {
        final pa = pos[a.id], pb = pos[b.id];
        if (pa != null && pb != null) return pa.compareTo(pb);
        if (pa != null) return -1;
        if (pb != null) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return l;
  }

  Future<void> setPartyOrder(List<String> ids) async => saveSettings(settings.copy()..partyOrder = ids);
  Future<void> setItemOrder(List<String> ids) async => saveSettings(settings.copy()..itemOrder = ids);

  Future<void> setCatOrder(List<String> names) async =>
      saveSettings(settings.copy()..catOrder = names);
  Future<void> setCardOrder(List<String> ids) async =>
      saveSettings(settings.copy()..cardOrder = ids);

  /// Notes offered for a KOT: the ready-made ones, then the restaurant's own.
  /// (in the owner's order, if changed).
  List<String> get kotNotes =>
      orderKeys({...defaultKotNotes, ...settings.kotNotes}, settings.noteOrder);

  Future<void> setNoteOrder(List<String> notes) async =>
      saveSettings(settings.copy()..noteOrder = notes);

  Future<void> addKotNote(String text) async {
    final n = text.trim();
    if (n.isEmpty || kotNotes.any((x) => x.toLowerCase() == n.toLowerCase())) return;
    await saveSettings(settings.copy()..kotNotes = [...settings.kotNotes, n]);
  }

  Future<void> removeKotNote(String text) async => saveSettings(settings.copy()
    ..kotNotes = settings.kotNotes.where((n) => n != text).toList());

  // ================================================================ Payments
  List<Payment> paymentsOf(PayDir d) => payments.where((p) => p.dir == d).toList();

  Future<Payment> addPayment({
    required PayDir dir,
    String? partyId,
    required int amount,
    PayMode mode = PayMode.cash,
    String note = '',
    DateTime? date,
  }) async {
    final party = partyById(partyId);
    late Payment p;
    await _db.transaction((txn) async {
      p = Payment(
        id: newId(),
        dir: dir,
        no: await _take(dir.name, txn),
        date: (date ?? DateTime.now()).millisecondsSinceEpoch,
        partyId: party?.id,
        partyName: party?.name ?? '',
        amount: amount,
        mode: mode,
        note: note,
      );
      await _paymentsStore.record(p.id).put(txn, p.toMap());
    });
    _push('payments', p.id, p.toMap());
    payments.insert(0, p);
    payments.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
    return p;
  }

  Future<void> deletePayment(Payment p) async {
    await _toBin('payments', p.id, p.toMap(),
        '${p.dir.label} #${p.no}  ${money(p.amount)}${p.partyName.isEmpty ? '' : '  ${p.partyName}'}');
    payments.removeWhere((e) => e.id == p.id);
    await _paymentsStore.record(p.id).delete(_db);
    _remove('payments', p.id);
    notifyListeners();
  }

  // ================================================================ Expenses
  List<String> get expenseCats {
    final set = <String>{...expenseCategories, for (final e in expenses) e.category};
    return set.toList();
  }

  Future<Expense> addExpense({
    required String category,
    required int amount,
    PayMode mode = PayMode.cash,
    String note = '',
    DateTime? date,
  }) async {
    late Expense e;
    await _db.transaction((txn) async {
      e = Expense(
        id: newId(),
        no: await _take('expense', txn),
        date: (date ?? DateTime.now()).millisecondsSinceEpoch,
        category: category,
        amount: amount,
        mode: mode,
        note: note,
      );
      await _expensesStore.record(e.id).put(txn, e.toMap());
    });
    _push('expenses', e.id, e.toMap());
    expenses.insert(0, e);
    expenses.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
    return e;
  }

  Future<void> deleteExpense(Expense e) async {
    await _toBin('expenses', e.id, e.toMap(), 'Expense: ${e.category}  ${money(e.amount)}');
    expenses.removeWhere((x) => x.id == e.id);
    await _expensesStore.record(e.id).delete(_db);
    _remove('expenses', e.id);
    notifyListeners();
  }

  // ================================================================ Settings
  Future<void> saveSettings(Settings s, {bool fromCloud = false}) async {
    settings = s;
    await _metaStore.record('settings').put(_db, s.toMap());
    if (!fromCloud) cloud?.pushSettings(sharedSettings);
    notifyListeners();
  }

  Map<String, Object?> get sharedSettings =>
      Map<String, Object?>.from(settings.toMap())..removeWhere((k, _) => deviceOnlySettings.contains(k));

  /// Settings changed on another device: keep this device's printer and paper.
  Future<void> applyRemoteSettings(Map<String, Object?> m) async {
    final local = settings.toMap();
    final merged = <String, Object?>{...local, ...m};
    for (final k in deviceOnlySettings) {
      merged[k] = local[k];
    }
    await saveSettings(Settings.fromMap(merged), fromCloud: true);
  }

  Future<void> setDeviceCode(String code) async {
    deviceCode = code.trim().toUpperCase();
    await setFlag('device', deviceCode);
    notifyListeners();
  }

  Object? flag(String key) => _flags[key];

  Future<void> setFlag(String key, Object? value) async {
    _flags[key] = value;
    await _metaStore.record('flags').put(_db, Map<String, Object?>.from(_flags));
    notifyListeners();
  }

  // ================================================================ Cloud
  /// Changes made while the phone was not connected to the cloud yet
  /// ('col/id' -> 'put' or 'del'). They are sent as soon as it connects.
  Map<String, String> get outbox => {
        for (final e in ((_flags['outbox'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'
      };

  Future<void> queueOutbox(String col, String id, {required bool delete}) =>
      setFlag('outbox', <String, Object?>{...outbox, '$col/$id': delete ? 'del' : 'put'});

  static const syncedCollections = [
    'items',
    'parties',
    'sales',
    'payments',
    'expenses',
    'tables',
    'kots',
    'bin',
  ];

  StoreRef<String, Map<String, Object?>> _storeFor(String col) => switch (col) {
        'items' => _itemsStore,
        'parties' => _partiesStore,
        'sales' => _salesStore,
        'payments' => _paymentsStore,
        'expenses' => _expensesStore,
        'tables' => _tablesStore,
        'bin' => _binStore,
        _ => _kotsStore,
      };

  /// All local records of a collection, as maps (for the first upload).
  Map<String, Map<String, Object?>> localDocs(String col) => switch (col) {
        'items' => {for (final e in items) e.id: e.toMap()},
        'parties' => {for (final e in parties) e.id: e.toMap()},
        'sales' => {for (final e in vouchers) e.id: e.toMap()},
        'payments' => {for (final e in payments) e.id: e.toMap()},
        'expenses' => {for (final e in expenses) e.id: e.toMap()},
        'tables' => {for (final e in openTables) e.id: e.toMap()},
        'bin' => {for (final e in bin) e.id: e.toMap()},
        _ => {for (final e in kots) e.id: e.toMap()},
      };

  bool _remoteDirty = false;

  /// A record changed on another device (data == null means deleted).
  void applyRemote(String col, String id, Map<String, Object?>? data) {
    void up<T>(List<T> list, String Function(T) idOf, T? v) {
      final i = list.indexWhere((e) => idOf(e) == id);
      if (v == null) {
        if (i >= 0) list.removeAt(i);
      } else if (i >= 0) {
        list[i] = v;
      } else {
        list.add(v);
      }
    }

    switch (col) {
      case 'items':
        up<Item>(items, (e) => e.id, data == null ? null : Item.fromMap(data));
      case 'parties':
        up<Party>(parties, (e) => e.id, data == null ? null : Party.fromMap(data));
      case 'sales':
        up<Sale>(vouchers, (e) => e.id, data == null ? null : Sale.fromMap(data));
      case 'payments':
        up<Payment>(payments, (e) => e.id, data == null ? null : Payment.fromMap(data));
      case 'expenses':
        up<Expense>(expenses, (e) => e.id, data == null ? null : Expense.fromMap(data));
      case 'tables':
        up<TableOrder>(openTables, (e) => e.id, data == null ? null : TableOrder.fromMap(data));
      case 'kots':
        up<Kot>(kots, (e) => e.id, data == null ? null : Kot.fromMap(data));
      case 'bin':
        up<BinEntry>(bin, (e) => e.id, data == null ? null : BinEntry.fromMap(data));
      default:
        return;
    }
    final st = _storeFor(col);
    unawaited(data == null ? st.record(id).delete(_db) : st.record(id).put(_db, data));
    _remoteDirty = true;
  }

  /// Call after a batch of [applyRemote] calls to refresh the screens.
  void flushRemote() {
    if (!_remoteDirty) return;
    _remoteDirty = false;
    vouchers.sort((a, b) => b.date.compareTo(a.date));
    payments.sort((a, b) => b.date.compareTo(a.date));
    expenses.sort((a, b) => b.date.compareTo(a.date));
    kots.sort((a, b) => b.date.compareTo(a.date));
    bin.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    _sortItems();
    _sortParties();
    notifyListeners();
  }

  // ================================================================ Backup
  String exportJson() => jsonEncode({
        'app': 'kalino_pos',
        'version': 2,
        'exportedAt': DateTime.now().toIso8601String(),
        'settings': settings.toMap(),
        'seq': _seq,
        'items': items.map((e) => e.toMap()).toList(),
        'parties': parties.map((e) => e.toMap()).toList(),
        'sales': vouchers.map((e) => e.toMap()).toList(),
        'payments': payments.map((e) => e.toMap()).toList(),
        'expenses': expenses.map((e) => e.toMap()).toList(),
        'tables': openTables.map((e) => e.toMap()).toList(),
        'kots': kots.map((e) => e.toMap()).toList(),
        'bin': bin.map((e) => e.toMap()).toList(),
      });

  String get backupFileName {
    final d = DateTime.now();
    return 'kalino-backup-${d.year}-${two(d.month)}-${two(d.day)}.json';
  }

  /// Replaces ALL data with the backup. Throws if the file is not a backup.
  Future<void> importJson(String text) async {
    final data = jsonDecode(text) as Map<String, Object?>;
    if (data['app'] != 'kalino_pos') {
      throw const FormatException('This is not a Kalino POS backup file');
    }
    List<Map<String, Object?>> list(String k) => ((data[k] as List?) ?? const [])
        .map((e) => Map<String, Object?>.from(e as Map))
        .toList();
    await _db.transaction((txn) async {
      for (final st in [
        _itemsStore,
        _partiesStore,
        _salesStore,
        _paymentsStore,
        _expensesStore,
        _tablesStore,
        _kotsStore,
        _binStore,
        _metaStore,
      ]) {
        await st.delete(txn);
      }
      Future<void> putAll(StoreRef<String, Map<String, Object?>> st, String key) async {
        for (final m in list(key)) {
          await st.record(m['id'] as String).put(txn, m);
        }
      }

      await putAll(_itemsStore, 'items');
      await putAll(_partiesStore, 'parties');
      await putAll(_salesStore, 'sales');
      await putAll(_paymentsStore, 'payments');
      await putAll(_expensesStore, 'expenses');
      await putAll(_tablesStore, 'tables');
      await putAll(_kotsStore, 'kots');
      await putAll(_binStore, 'bin');
      final s = data['settings'];
      if (s is Map) {
        await _metaStore.record('settings').put(txn, Map<String, Object?>.from(s));
      }
      final q = data['seq'];
      if (q is Map) {
        await _metaStore.record('seq').put(txn, Map<String, Object?>.from(q));
      }
    });
    await _metaStore.record('flags').put(_db, Map<String, Object?>.from(_flags));
    await _loadAll();
    final c = cloud;
    if (c != null) {
      for (final col in syncedCollections) {
        localDocs(col).forEach((id, m) => c.push(col, id, m));
      }
      c.pushSettings(sharedSettings);
    }
    notifyListeners();
  }

  /// Removes all business data from this device (used when a staff member
  /// signs out or loses access, so the data does not stay on their phone).
  Future<void> wipeLocal() async {
    final keepPrinter = settings;
    await _db.transaction((txn) async {
      for (final st in [
        _itemsStore,
        _partiesStore,
        _salesStore,
        _paymentsStore,
        _expensesStore,
        _tablesStore,
        _kotsStore,
        _binStore,
      ]) {
        await st.delete(txn);
      }
    });
    bin = [];
    items = [];
    parties = [];
    vouchers = [];
    payments = [];
    expenses = [];
    openTables = [];
    kots = [];
    final fresh = Settings(seeded: true)
      ..printerMac = keepPrinter.printerMac
      ..printerName = keepPrinter.printerName
      ..paper = keepPrinter.paper;
    settings = fresh;
    await _metaStore.record('settings').put(_db, fresh.toMap());
    _flags.removeWhere((k, _) => k.startsWith('synced') || k == 'biz' || k == 'bizUid' || k == 'who' || k == 'outbox');
    _flags['role'] = 'owner';
    role = 'owner';
    await _metaStore.record('flags').put(_db, Map<String, Object?>.from(_flags));
    notifyListeners();
  }

  // Sample menu so the app is usable on first open. Edit or delete freely.
  Future<void> _seedSampleMenu() async {
    if (items.isNotEmpty) return;
    final sample = <Item>[
      Item(id: newId(), name: 'Chicken Dum Biryani', category: 'Biryani', price: 25000, veg: false),
      Item(id: newId(), name: 'Mutton Biryani', category: 'Biryani', price: 35000, veg: false),
      Item(id: newId(), name: 'Veg Biryani', category: 'Biryani', price: 18000),
      Item(id: newId(), name: 'Egg Biryani', category: 'Biryani', price: 20000, veg: false),
      Item(id: newId(), name: 'Chicken 65', category: 'Starters', price: 22000, veg: false),
      Item(id: newId(), name: 'Paneer 65', category: 'Starters', price: 20000),
      Item(id: newId(), name: 'Raita', category: 'Extras', price: 3000),
      Item(id: newId(), name: 'Water Bottle', category: 'Drinks', price: 2000),
      Item(id: newId(), name: 'Soft Drink', category: 'Drinks', price: 4000),
    ];
    for (final i in sample) {
      items.add(i);
      await _itemsStore.record(i.id).put(_db, i.toMap());
    }
    _sortItems();
  }
}

/// Makes the store available to every screen. Screens that call
/// [StoreScope.of] rebuild automatically when data changes.
class StoreScope extends InheritedNotifier<AppStore> {
  const StoreScope({super.key, required AppStore store, required super.child})
      : super(notifier: store);

  static AppStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;

  static AppStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}

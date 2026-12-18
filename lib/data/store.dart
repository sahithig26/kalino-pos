import 'package:flutter/widgets.dart';
import 'package:sembast/sembast.dart';

import 'db_open.dart';
import 'models.dart';

/// Holds all app data in memory and saves every change to the local database.
/// In step 5 this same class will also sync to the cloud.
class AppStore extends ChangeNotifier {
  late Database _db;
  final _itemsStore = stringMapStoreFactory.store('items');
  final _partiesStore = stringMapStoreFactory.store('parties');
  final _salesStore = stringMapStoreFactory.store('sales');
  final _metaStore = stringMapStoreFactory.store('meta');

  List<Item> items = [];
  List<Party> parties = [];
  List<Sale> sales = []; // newest first
  Settings settings = Settings();
  int _nextBillNo = 1;

  Future<void> init() async {
    _db = await openAppDatabase('kalino_pos.db');

    items = (await _itemsStore.find(_db))
        .map((r) => Item.fromMap(r.value))
        .toList();
    parties = (await _partiesStore.find(_db))
        .map((r) => Party.fromMap(r.value))
        .toList();
    sales = (await _salesStore.find(_db))
        .map((r) => Sale.fromMap(r.value))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final s = await _metaStore.record('settings').get(_db);
    if (s != null) settings = Settings.fromMap(s);
    final seq = await _metaStore.record('seq').get(_db);
    _nextBillNo = (seq?['bill'] as num?)?.toInt() ??
        (sales.isEmpty ? 1 : sales.map((e) => e.no).reduce((a, b) => a > b ? a : b) + 1);

    if (!settings.seeded) {
      await _seedSampleMenu();
      settings.seeded = true;
      await saveSettings(settings);
    }
    _sortItems();
    _sortParties();
  }

  // ---------- Items ----------
  List<String> get categories {
    final set = <String>{};
    for (final i in items) {
      set.add(i.category);
    }
    final list = set.toList()..sort();
    return list;
  }

  Item? itemById(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  Future<void> saveItem(Item item) async {
    final idx = items.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      items[idx] = item;
    } else {
      items.add(item);
    }
    _sortItems();
    await _itemsStore.record(item.id).put(_db, item.toMap());
    notifyListeners();
  }

  Future<void> deleteItem(String id) async {
    items.removeWhere((e) => e.id == id);
    await _itemsStore.record(id).delete(_db);
    notifyListeners();
  }

  void _sortItems() => items.sort((a, b) {
        final c = a.category.toLowerCase().compareTo(b.category.toLowerCase());
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

  // ---------- Parties ----------
  Party? partyById(String? id) {
    if (id == null) return null;
    for (final p in parties) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Positive = party owes you. Money In/Out will adjust this in step 3.
  int partyBalance(String partyId) {
    final p = partyById(partyId);
    var bal = p?.opening ?? 0;
    for (final s in sales) {
      if (s.partyId == partyId) bal += s.due;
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
    notifyListeners();
  }

  Future<void> deleteParty(String id) async {
    parties.removeWhere((e) => e.id == id);
    await _partiesStore.record(id).delete(_db);
    notifyListeners();
  }

  void _sortParties() => parties
      .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  // ---------- Sales ----------
  Future<Sale> addSale({
    required List<SaleLine> lines,
    String? partyId,
    int discount = 0,
    PayMode mode = PayMode.cash,
    OrderType orderType = OrderType.dineIn,
    String table = '',
    String note = '',
  }) async {
    final party = partyById(partyId);
    final sale = Sale(
      id: newId(),
      no: _nextBillNo,
      date: DateTime.now().millisecondsSinceEpoch,
      partyId: party?.id,
      partyName: party?.name ?? '',
      lines: lines
          .map((l) => SaleLine(
              itemId: l.itemId,
              name: l.name,
              qty: l.qty,
              price: l.price,
              gst: l.gst))
          .toList(),
      gstInclusive: settings.gstInclusive,
      discount: discount,
      mode: mode,
      orderType: orderType,
      table: table,
      note: note,
    );
    _nextBillNo++;
    await _db.transaction((txn) async {
      await _salesStore.record(sale.id).put(txn, sale.toMap());
      await _metaStore.record('seq').put(txn, {'bill': _nextBillNo});
    });
    sales.insert(0, sale);
    notifyListeners();
    return sale;
  }

  Future<void> cancelSale(Sale sale) async {
    sale.cancelled = true;
    await _salesStore.record(sale.id).put(_db, sale.toMap());
    notifyListeners();
  }

  List<Sale> salesBetween(DateTime from, DateTime to) => sales
      .where((s) => !s.dateTime.isBefore(from) && s.dateTime.isBefore(to))
      .toList();

  // ---------- Settings ----------
  Future<void> saveSettings(Settings s) async {
    settings = s;
    await _metaStore.record('settings').put(_db, s.toMap());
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
      Item(id: newId(), name: 'Water Bottle', category: 'Drinks', price: 2000, gst: 0),
      Item(id: newId(), name: 'Soft Drink', category: 'Drinks', price: 4000),
    ];
    for (final i in sample) {
      items.add(i);
      await _itemsStore.record(i.id).put(_db, i.toMap());
    }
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

// Data models. All money is stored in paise (int) to avoid rounding errors.

String newId() {
  final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final r = (DateTime.now().microsecond * 7919 + _counter++).toRadixString(36);
  return '$t$r';
}

int _counter = 0;

int _i(Object? v, [int d = 0]) => (v as num?)?.toInt() ?? d;
String _s(Object? v, [String d = '']) => (v as String?) ?? d;
bool _b(Object? v, [bool d = false]) => (v as bool?) ?? d;

// ---------------------------------------------------------------- Item

class Item {
  final String id;
  String name;
  String category;
  int price; // sale price, paise
  int cost; // purchase price, paise (0 = not set)
  int gst; // no longer used (GST removed); kept so old data still loads
  bool veg;
  bool active;
  bool trackStock;
  int openingStock;
  int lowStock; // alert when stock <= this (0 = no alert)
  String unit; // PCS, PLATE, KG...
  String barcode;
  String image; // small JPEG as base64 ('' = none)
  bool favourite;
  int biryaniCount; // biryanis per unit sold (Single 1, Family 4); 0 = not biryani

  Item({
    required this.id,
    required this.name,
    this.category = 'General',
    required this.price,
    this.cost = 0,
    this.gst = 0,
    this.veg = true,
    this.active = true,
    this.trackStock = false,
    this.openingStock = 0,
    this.lowStock = 0,
    this.unit = '',
    this.barcode = '',
    this.image = '',
    this.favourite = false,
    this.biryaniCount = 0,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'category': category,
        'biryaniCount': biryaniCount,
        'price': price,
        'cost': cost,
        'gst': gst,
        'veg': veg,
        'active': active,
        'trackStock': trackStock,
        'openingStock': openingStock,
        'lowStock': lowStock,
        'unit': unit,
        'barcode': barcode,
        'image': image,
        'favourite': favourite,
      };

  factory Item.fromMap(Map<String, Object?> m) => Item(
        id: m['id'] as String,
        name: _s(m['name']),
        category: _s(m['category'], 'General'),
        price: _i(m['price']),
        cost: _i(m['cost']),
        gst: _i(m['gst']),
        veg: _b(m['veg'], true),
        active: _b(m['active'], true),
        trackStock: _b(m['trackStock']),
        openingStock: _i(m['openingStock']),
        lowStock: _i(m['lowStock']),
        unit: _s(m['unit']),
        barcode: _s(m['barcode']),
        image: _s(m['image']),
        favourite: _b(m['favourite']),
        biryaniCount: _i(m['biryaniCount']),
      );
}

// ---------------------------------------------------------------- Party

enum PartyType { customer, supplier }

class Party {
  final String id;
  String name;
  String phone;
  PartyType type;
  int opening; // paise. Positive = they owe you, negative = you owe them
  String gstin;
  String address;
  String category; // groups parties on Select Party, e.g. "Tables"
  bool favourite; // shown first under FAVOURITE PARTIES
  bool online; // Swiggy/Zomato: billed but not counter cash/UPI (paid later)

  Party({
    required this.id,
    required this.name,
    this.phone = '',
    this.type = PartyType.customer,
    this.opening = 0,
    this.gstin = '',
    this.address = '',
    this.category = '',
    this.favourite = false,
    this.online = false,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'online': online,
        'category': category,
        'favourite': favourite,
        'type': type.name,
        'opening': opening,
        'gstin': gstin,
        'address': address,
      };

  factory Party.fromMap(Map<String, Object?> m) => Party(
        id: m['id'] as String,
        name: _s(m['name']),
        phone: _s(m['phone']),
        type: m['type'] == 'supplier' ? PartyType.supplier : PartyType.customer,
        opening: _i(m['opening']),
        gstin: _s(m['gstin']),
        address: _s(m['address']),
        category: _s(m['category']),
        favourite: _b(m['favourite']),
        online: _b(m['online']),
      );
}

// ---------------------------------------------------------------- Lines

class SaleLine {
  final String itemId;
  final String name;
  int qty;
  int price; // paise per unit
  final int gst;

  SaleLine({
    required this.itemId,
    required this.name,
    required this.qty,
    required this.price,
    required this.gst,
  });

  int get amount => qty * price;

  SaleLine copy({int? gst}) => SaleLine(
      itemId: itemId, name: name, qty: qty, price: price, gst: gst ?? this.gst);

  Map<String, Object?> toMap() =>
      {'itemId': itemId, 'name': name, 'qty': qty, 'price': price, 'gst': gst};

  factory SaleLine.fromMap(Map<String, Object?> m) => SaleLine(
        itemId: _s(m['itemId']),
        name: _s(m['name']),
        qty: _i(m['qty'], 1),
        price: _i(m['price']),
        gst: _i(m['gst']),
      );
}

List<String> _strings(Object? v) => ((v as List?) ?? const []).map((e) => '$e').toList();

List<SaleLine> _lines(Object? v) => ((v as List?) ?? const [])
    .map((e) => SaleLine.fromMap(Map<String, Object?>.from(e as Map)))
    .toList();

// ---------------------------------------------------------------- Enums

enum PayMode { cash, upi, card, cheque, credit }

extension PayModeLabel on PayMode {
  String get label => switch (this) {
        PayMode.cash => 'Cash',
        PayMode.upi => 'P.P',
        PayMode.card => 'Card',
        PayMode.cheque => 'Cheque',
        PayMode.credit => 'Credit',
      };
}

PayMode _mode(Object? v) =>
    PayMode.values.firstWhere((e) => e.name == v, orElse: () => PayMode.cash);

enum OrderType { dineIn, takeaway, delivery }

extension OrderTypeLabel on OrderType {
  String get label => switch (this) {
        OrderType.dineIn => 'Dine-in',
        OrderType.takeaway => 'Takeaway',
        OrderType.delivery => 'Delivery',
      };
}

OrderType _otype(Object? v) => OrderType.values
    .firstWhere((e) => e.name == v, orElse: () => OrderType.dineIn);

/// The four bill-like documents. All share the same structure.
enum VKind { sale, purchase, estimate, order }

extension VKindLabel on VKind {
  String get label => switch (this) {
        VKind.sale => 'Sale',
        VKind.purchase => 'Purchase',
        VKind.estimate => 'Estimate',
        VKind.order => 'Order',
      };
  String get title => switch (this) {
        VKind.sale => 'BILL',
        VKind.purchase => 'PURCHASE',
        VKind.estimate => 'ESTIMATE',
        VKind.order => 'ORDER',
      };
  String get short => switch (this) {
        VKind.sale => 'Bill',
        VKind.purchase => 'Pur',
        VKind.estimate => 'Est',
        VKind.order => 'Ord',
      };
  bool get isSupplierSide => this == VKind.purchase;
}

// ---------------------------------------------------------------- Totals

class Totals {
  final int gross; // sum of qty x price
  final int discount;
  final int taxable;
  final int tax;
  final int roundOff;
  final int total;
  const Totals({
    required this.gross,
    required this.discount,
    required this.taxable,
    required this.tax,
    required this.roundOff,
    required this.total,
  });
}

/// New bills have no tax. The tax part is kept only so old bills keep their totals.
Totals computeTotals(List<SaleLine> lines, bool gstInclusive, int discount) {
  final gross = lines.fold<int>(0, (s, l) => s + l.amount);
  final d = discount < 0 ? 0 : (discount > gross ? gross : discount);
  final f = gross == 0 ? 1.0 : (gross - d) / gross;
  double taxable = 0, tax = 0;
  for (final l in lines) {
    final amt = l.amount * f;
    if (gstInclusive) {
      final t = amt * 100 / (100 + l.gst);
      taxable += t;
      tax += amt - t;
    } else {
      taxable += amt;
      tax += amt * l.gst / 100;
    }
  }
  final ti = taxable.round();
  final xi = tax.round();
  final raw = ti + xi;
  final rounded = (raw / 100).round() * 100;
  return Totals(
    gross: gross,
    discount: d,
    taxable: ti,
    tax: xi,
    roundOff: rounded - raw,
    total: rounded,
  );
}

// ---------------------------------------------------------------- Voucher

/// A sale bill, purchase bill, estimate or order.
/// (Called Sale for history; [kind] says which one it is.)
class Sale {
  final String id;
  final VKind kind;
  final int no;
  final int date; // millisecondsSinceEpoch
  final String? partyId;
  final String partyName;
  final List<SaleLine> lines;
  final bool gstInclusive;
  final int discount;
  final PayMode mode;
  final OrderType orderType;
  final String table;
  final String note;
  final String refNo; // supplier's bill no. (purchases)
  final String dev; // device code, keeps bill numbers unique across devices
  bool cancelled;
  String? convertedTo; // estimate/order -> sale id
  bool starred; // flagged by staff for the owner to check (cancelled / mistake)
  final List<String> kotIds; // KOTs of this bill, deleted together with it
  /// Money received, split by mode (paise). Null on older bills,
  /// where the whole bill was paid in [mode].
  final int? upiAmt;
  final int? cashAmt;

  late final Totals totals = computeTotals(lines, gstInclusive, discount);

  Sale({
    required this.id,
    this.kind = VKind.sale,
    required this.no,
    required this.date,
    this.partyId,
    this.partyName = '',
    required this.lines,
    required this.gstInclusive,
    this.discount = 0,
    this.mode = PayMode.cash,
    this.orderType = OrderType.dineIn,
    this.table = '',
    this.note = '',
    this.refNo = '',
    this.dev = '',
    this.cancelled = false,
    this.convertedTo,
    this.upiAmt,
    this.cashAmt,
    this.starred = false,
    List<String>? kotIds,
  }) : kotIds = kotIds ?? [];

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(date);

  /// Received by UPI (older card/bank bills count here).
  int get upiPart =>
      upiAmt ?? (mode == PayMode.upi || mode == PayMode.card ? totals.total : 0);

  /// Received in cash (older cheque bills count here).
  int get cashPart =>
      cashAmt ?? (mode == PayMode.cash || mode == PayMode.cheque ? totals.total : 0);

  int get received => upiPart + cashPart;

  /// e.g. "UPI 300 + Cash 200", "Cash", "Due 500".
  String get payLabel {
    final parts = <String>[];
    final t = totals.total;
    String r(int p) => (p / 100).toStringAsFixed(p % 100 == 0 ? 0 : 2);
    if (upiPart > 0) parts.add(upiPart == t ? 'P.P' : 'P.P ${r(upiPart)}');
    if (cashPart > 0) parts.add(cashPart == t ? 'Cash' : 'Cash ${r(cashPart)}');
    final d = t - received;
    if (d > 0) parts.add(parts.isEmpty ? 'Due' : 'Due ${r(d)}');
    return parts.isEmpty ? 'Paid' : parts.join(' + ');
  }

  /// Same bill, fully paid in one mode (or fully due for credit).
  Sale withMode(PayMode m) {
    final t = totals.total;
    return Sale.fromMap({
      ...toMap(),
      'mode': m.name,
      'upiAmt': m == PayMode.upi ? t : 0,
      'cashAmt': m == PayMode.cash ? t : 0,
    });
  }

  /// Counts towards money/stock (estimates and orders don't).
  bool get counts =>
      !cancelled && (kind == VKind.sale || kind == VKind.purchase);

  /// Unpaid amount (credit bills).
  int get due {
    if (!counts) return 0;
    final d = totals.total - received;
    return d > 0 ? d : 0;
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'kind': kind.name,
        'no': no,
        'date': date,
        'partyId': partyId,
        'partyName': partyName,
        'lines': lines.map((l) => l.toMap()).toList(),
        'gstInclusive': gstInclusive,
        'discount': discount,
        'mode': mode.name,
        'orderType': orderType.name,
        'table': table,
        'note': note,
        'refNo': refNo,
        'dev': dev,
        'cancelled': cancelled,
        'convertedTo': convertedTo,
        if (upiAmt != null) 'upiAmt': upiAmt,
        if (cashAmt != null) 'cashAmt': cashAmt,
        'starred': starred,
        'kotIds': kotIds,
      };

  factory Sale.fromMap(Map<String, Object?> m) => Sale(
        id: m['id'] as String,
        kind: VKind.values
            .firstWhere((e) => e.name == m['kind'], orElse: () => VKind.sale),
        no: _i(m['no']),
        date: _i(m['date']),
        partyId: m['partyId'] as String?,
        partyName: _s(m['partyName']),
        lines: _lines(m['lines']),
        gstInclusive: _b(m['gstInclusive'], true),
        discount: _i(m['discount']),
        mode: _mode(m['mode']),
        orderType: _otype(m['orderType']),
        table: _s(m['table']),
        note: _s(m['note']),
        refNo: _s(m['refNo']),
        dev: _s(m['dev']),
        cancelled: _b(m['cancelled']),
        convertedTo: m['convertedTo'] as String?,
        upiAmt: m['upiAmt'] == null ? null : _i(m['upiAmt']),
        cashAmt: m['cashAmt'] == null ? null : _i(m['cashAmt']),
        starred: _b(m['starred']),
        kotIds: _strings(m['kotIds']),
      );
}

// ---------------------------------------------------------------- Payments

enum PayDir { moneyIn, moneyOut }

extension PayDirLabel on PayDir {
  String get label => this == PayDir.moneyIn ? 'Money In' : 'Money Out';
}

class Payment {
  final String id;
  final PayDir dir;
  final int no;
  final int date;
  final String? partyId;
  final String partyName;
  final int amount;
  final PayMode mode;
  final String note;

  Payment({
    required this.id,
    required this.dir,
    required this.no,
    required this.date,
    this.partyId,
    this.partyName = '',
    required this.amount,
    this.mode = PayMode.cash,
    this.note = '',
  });

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(date);

  Map<String, Object?> toMap() => {
        'id': id,
        'dir': dir.name,
        'no': no,
        'date': date,
        'partyId': partyId,
        'partyName': partyName,
        'amount': amount,
        'mode': mode.name,
        'note': note,
      };

  factory Payment.fromMap(Map<String, Object?> m) => Payment(
        id: m['id'] as String,
        dir: m['dir'] == 'moneyOut' ? PayDir.moneyOut : PayDir.moneyIn,
        no: _i(m['no']),
        date: _i(m['date']),
        partyId: m['partyId'] as String?,
        partyName: _s(m['partyName']),
        amount: _i(m['amount']),
        mode: _mode(m['mode']),
        note: _s(m['note']),
      );
}

// ---------------------------------------------------------------- Expenses

const expenseCategories = [
  'Rent',
  'Salary',
  'Gas',
  'Electricity',
  'Groceries',
  'Meat',
  'Vegetables',
  'Packing',
  'Transport',
  'Repairs',
  'Other',
];

class Expense {
  final String id;
  final int no;
  final int date;
  final String category;
  final int amount;
  final PayMode mode;
  final String note;

  Expense({
    required this.id,
    required this.no,
    required this.date,
    required this.category,
    required this.amount,
    this.mode = PayMode.cash,
    this.note = '',
  });

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(date);

  Map<String, Object?> toMap() => {
        'id': id,
        'no': no,
        'date': date,
        'category': category,
        'amount': amount,
        'mode': mode.name,
        'note': note,
      };

  factory Expense.fromMap(Map<String, Object?> m) => Expense(
        id: m['id'] as String,
        no: _i(m['no']),
        date: _i(m['date']),
        category: _s(m['category'], 'Other'),
        amount: _i(m['amount']),
        mode: _mode(m['mode']),
        note: _s(m['note']),
      );
}

// ---------------------------------------------------------------- Tables & KOT

/// A running order on a table: items are added over time,
/// sent to the kitchen in KOT rounds, then billed.
class TableOrder {
  final String id;
  final String table;
  int startedAt;
  final bool part; // made with SPLIT ("TABLE 1-B"): stays listed even while empty
  List<SaleLine> lines;
  Map<String, int> sent; // itemId -> qty already sent to kitchen
  String? partyId;
  String note;
  String lockedBy; // device id currently editing this table
  String lockedLabel; // shown to others, e.g. "device A"
  int lockedAt;
  List<String> kotIds; // KOTs sent for this order so far

  TableOrder({
    required this.id,
    required this.table,
    required this.startedAt,
    List<SaleLine>? lines,
    Map<String, int>? sent,
    this.partyId,
    this.note = '',
    this.lockedBy = '',
    this.lockedLabel = '',
    this.lockedAt = 0,
    this.part = false,
    List<String>? kotIds,
  })  : lines = lines ?? [],
        sent = sent ?? {},
        kotIds = kotIds ?? [];

  int get gross => lines.fold(0, (s, l) => s + l.amount);

  /// Open on another device in the last 15 minutes?
  bool lockedByOther(String myDevice) =>
      lockedBy.isNotEmpty &&
      lockedBy != myDevice &&
      DateTime.now().millisecondsSinceEpoch - lockedAt < 15 * 60 * 1000;

  /// Items added since the last KOT.
  List<SaleLine> get unsent {
    final out = <SaleLine>[];
    for (final l in lines) {
      final d = l.qty - (sent[l.itemId] ?? 0);
      if (d > 0) out.add(l.copy()..qty = d);
    }
    return out;
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'table': table,
        'startedAt': startedAt,
        'lines': lines.map((l) => l.toMap()).toList(),
        'sent': sent,
        'partyId': partyId,
        'note': note,
        'lockedBy': lockedBy,
        'lockedLabel': lockedLabel,
        'lockedAt': lockedAt,
        'part': part,
        'kotIds': kotIds,
      };

  factory TableOrder.fromMap(Map<String, Object?> m) => TableOrder(
        id: m['id'] as String,
        table: _s(m['table']),
        startedAt: _i(m['startedAt']),
        lines: _lines(m['lines']),
        sent: ((m['sent'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k as String, _i(v))),
        partyId: m['partyId'] as String?,
        note: _s(m['note']),
        lockedBy: _s(m['lockedBy']),
        lockedLabel: _s(m['lockedLabel']),
        lockedAt: _i(m['lockedAt']),
        part: _b(m['part']),
        kotIds: _strings(m['kotIds']),
      );
}

/// A deleted record kept for 30 days so it can be restored.
class BinEntry {
  final String id; // same as the deleted record's id
  final String col; // items / parties / payments / expenses
  final String label; // what to show in the list
  final int deletedAt;
  final String by; // phone or web, and the device code if set
  final String who; // login that deleted it; empty on older entries
  final Map<String, Object?> data;

  BinEntry({
    required this.id,
    required this.col,
    required this.label,
    required this.deletedAt,
    this.by = '',
    this.who = '',
    required this.data,
  });

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(deletedAt);

  Map<String, Object?> toMap() => {
        'id': id,
        'col': col,
        'label': label,
        'deletedAt': deletedAt,
        'by': by,
        'who': who,
        'data': data,
      };

  factory BinEntry.fromMap(Map<String, Object?> m) => BinEntry(
        id: m['id'] as String,
        col: _s(m['col']),
        label: _s(m['label']),
        deletedAt: _i(m['deletedAt']),
        by: _s(m['by']),
        who: _s(m['who']),
        data: Map<String, Object?>.from((m['data'] as Map?) ?? const {}),
      );
}

class Kot {
  final String id;
  final int no;
  final int date;
  final String label; // "Table 4", "Takeaway", "Bill 12"
  final List<SaleLine> lines;
  final String note;
  int doneAt; // 0 = still cooking; else when the kitchen tapped DONE
  bool starred; // flagged by staff for the owner to check

  Kot({
    required this.id,
    required this.no,
    required this.date,
    required this.label,
    required this.lines,
    this.note = '',
    this.doneAt = 0,
    this.starred = false,
  });

  bool get done => doneAt > 0;

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(date);

  Map<String, Object?> toMap() => {
        'id': id,
        'no': no,
        'date': date,
        'label': label,
        'lines': lines.map((l) => l.toMap()).toList(),
        'note': note,
        'doneAt': doneAt,
        'starred': starred,
      };

  factory Kot.fromMap(Map<String, Object?> m) => Kot(
        id: m['id'] as String,
        no: _i(m['no']),
        date: _i(m['date']),
        label: _s(m['label']),
        lines: _lines(m['lines']),
        note: _s(m['note']),
        doneAt: _i(m['doneAt']),
        starred: _b(m['starred']),
      );
}

/// The KOTs that belong to a bill, so they can be removed with it.
/// KOTs shared with another bill or a running table (after a split) are kept.
List<Kot> kotsOfBill(
    Sale v, Iterable<Kot> kots, Iterable<Sale> bills, Iterable<TableOrder> tables) {
  if (v.kind != VKind.sale) return const [];
  final shared = <String>{
    for (final b in bills)
      if (b.id != v.id) ...b.kotIds,
    for (final t in tables) ...t.kotIds,
  };
  if (v.kotIds.isNotEmpty) {
    return kots.where((k) => v.kotIds.contains(k.id) && !shared.contains(k.id)).toList();
  }
  // Bills made before KOTs were linked: same table name, sent after that
  // table's previous bill and up to the moment this bill was saved.
  final names = <String>{
    if (v.partyName.isNotEmpty) v.partyName,
    if (v.table.isNotEmpty) ...[v.table, 'Table ${v.table}'],
  };
  if (names.isEmpty) return const [];
  var from = v.date - 12 * 60 * 60 * 1000;
  for (final b in bills) {
    if (b.id == v.id || b.kind != VKind.sale) continue;
    if (b.partyName != v.partyName || b.table != v.table) continue;
    if (b.date < v.date && b.date + 5000 > from) from = b.date + 5000;
  }
  return kots
      .where((k) =>
          names.contains(k.label) &&
          k.date > from &&
          k.date <= v.date + 5000 &&
          !shared.contains(k.id))
      .toList();
}

/// Keys in the saved order first, then the rest as they come.
List<String> orderKeys(Iterable<String> keys, List<String> order) {
  final all = keys.toSet();
  final known = order.where(all.contains).toSet();
  return [...known, ...all.where((k) => !known.contains(k))];
}

/// New full order after only some of it (a filtered list) was rearranged:
/// the moved ones share the places they already had; the others stay put.
List<String> mergeOrder(List<String> full, List<String> moved) {
  final set = moved.toSet();
  final next = moved.iterator;
  return [
    for (final id in full)
      if (set.contains(id) && next.moveNext()) next.current else id,
  ];
}

/// [dragged] takes the place of [target]; the ones in between move along.
List<String> moveOnto(List<String> ids, String dragged, String target) {
  final to = ids.indexOf(target);
  if (to < 0 || !ids.contains(dragged) || dragged == target) return [...ids];
  return [...ids]
    ..remove(dragged)
    ..insert(to, dragged);
}

/// "Ravi (ravi@gmail.com)", or just the email when there is no name.
String loginLabel(String name, String email) {
  final n = name.trim();
  return n.isEmpty || n == email ? email : '$n ($email)';
}

/// Food delivery apps, known by the party name.
bool isZomatoName(String name) => name.toLowerCase().contains('zomato');
bool isDeliveryAppName(String name) =>
    isZomatoName(name) || name.toLowerCase().contains('swiggy');

/// "3" -> "Table 3"; names such as "TABLE 1-B" stay as they are.
String tableText(String t) => int.tryParse(t.trim()) != null ? 'Table ${t.trim()}' : t.trim();

// ---------------------------------------------------------------- Settings

/// Ready-made kitchen notes; the restaurant can add its own.
const defaultKotNotes = ['Spicy', 'Medium spicy', 'Less spicy'];

class Settings {
  String bizName;
  String address;
  String phone;
  String gstin;
  String footer;
  String billPrefix;
  bool gstInclusive;
  int paper; // 58 or 80 (mm)
  String printerMac;
  String printerName;
  bool seeded;
  String upiId;
  bool upiQrOnBill;
  int tables;
  bool kotWithQuickBill;
  String helpPhone;
  bool strictSync; // block new entries when offline > 2 min
  List<String> itemCats; // categories created before any item uses them
  List<String> partyCats;
  List<String> tableOrder; // custom order of table boxes
  List<String> partyOrder; // custom order of parties (tables) on the sale screen
  List<String> itemOrder; // custom order of items (billing grid, item-wise report)
  Map<String, int> biryaniIn; // 'yyyy-mm-dd' -> biryanis made that day
  List<String> catOrder; // custom order of item categories
  List<String> cardOrder; // custom order of the home page cards
  List<String> noteOrder; // custom order of the KOT notes
  List<String> kotNotes; // notes added with "+ NEW NOTE"

  Settings({
    this.bizName = 'Kalino Biryani House',
    this.address = '',
    this.phone = '',
    this.gstin = '',
    this.footer = 'Thank you! Visit again.',
    this.billPrefix = '',
    this.gstInclusive = true,
    this.paper = 58,
    this.printerMac = '',
    this.printerName = '',
    this.seeded = false,
    this.upiId = '',
    this.upiQrOnBill = true,
    this.tables = 10,
    this.kotWithQuickBill = false,
    this.helpPhone = '',
    this.strictSync = false,
    List<String>? itemCats,
    List<String>? partyCats,
    List<String>? tableOrder,
    List<String>? partyOrder,
    List<String>? itemOrder,
    Map<String, int>? biryaniIn,
    List<String>? catOrder,
    List<String>? cardOrder,
    List<String>? noteOrder,
    List<String>? kotNotes,
  })  : itemCats = itemCats ?? [],
        partyCats = partyCats ?? [],
        tableOrder = tableOrder ?? [],
        partyOrder = partyOrder ?? [],
        itemOrder = itemOrder ?? [],
        biryaniIn = biryaniIn ?? {},
        catOrder = catOrder ?? [],
        cardOrder = cardOrder ?? [],
        noteOrder = noteOrder ?? [],
        kotNotes = kotNotes ?? [];

  Map<String, Object?> toMap() => {
        'bizName': bizName,
        'address': address,
        'phone': phone,
        'gstin': gstin,
        'footer': footer,
        'billPrefix': billPrefix,
        'gstInclusive': gstInclusive,
        'paper': paper,
        'printerMac': printerMac,
        'printerName': printerName,
        'seeded': seeded,
        'upiId': upiId,
        'upiQrOnBill': upiQrOnBill,
        'tables': tables,
        'kotWithQuickBill': kotWithQuickBill,
        'helpPhone': helpPhone,
        'strictSync': strictSync,
        'itemCats': itemCats,
        'partyCats': partyCats,
        'tableOrder': tableOrder,
        'partyOrder': partyOrder,
        'itemOrder': itemOrder,
        'biryaniIn': biryaniIn,
        'catOrder': catOrder,
        'cardOrder': cardOrder,
        'noteOrder': noteOrder,
        'kotNotes': kotNotes,
      };

  factory Settings.fromMap(Map<String, Object?> m) => Settings(
        bizName: _s(m['bizName'], 'Kalino Biryani House'),
        address: _s(m['address']),
        phone: _s(m['phone']),
        gstin: _s(m['gstin']),
        footer: _s(m['footer']),
        billPrefix: _s(m['billPrefix']),
        gstInclusive: _b(m['gstInclusive'], true),
        paper: _i(m['paper'], 58),
        printerMac: _s(m['printerMac']),
        printerName: _s(m['printerName']),
        seeded: _b(m['seeded']),
        upiId: _s(m['upiId']),
        upiQrOnBill: _b(m['upiQrOnBill'], true),
        tables: _i(m['tables'], 10),
        kotWithQuickBill: _b(m['kotWithQuickBill']),
        helpPhone: _s(m['helpPhone']),
        strictSync: _b(m['strictSync']),
        itemCats: ((m['itemCats'] as List?) ?? const []).map((e) => '$e').toList(),
        partyCats: ((m['partyCats'] as List?) ?? const []).map((e) => '$e').toList(),
        tableOrder: ((m['tableOrder'] as List?) ?? const []).map((e) => '$e').toList(),
        partyOrder: ((m['partyOrder'] as List?) ?? const []).map((e) => '$e').toList(),
        itemOrder: ((m['itemOrder'] as List?) ?? const []).map((e) => '$e').toList(),
        biryaniIn: {
          for (final e in ((m['biryaniIn'] as Map?) ?? const {}).entries) '${e.key}': _i(e.value)
        },
        catOrder: _strings(m['catOrder']),
        cardOrder: _strings(m['cardOrder']),
        noteOrder: _strings(m['noteOrder']),
        kotNotes: _strings(m['kotNotes']),
      );

  Settings copy() => Settings.fromMap(toMap());
}

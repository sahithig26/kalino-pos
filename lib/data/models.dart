// Data models. All money is stored in paise (int) to avoid rounding errors.

String newId() {
  final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final r = (DateTime.now().microsecond * 7919 + _counter++).toRadixString(36);
  return '$t$r';
}

int _counter = 0;

class Item {
  final String id;
  String name;
  String category;
  int price; // paise
  int gst; // percent: 0, 5, 12, 18, 28
  bool veg;
  bool active;

  Item({
    required this.id,
    required this.name,
    this.category = 'General',
    required this.price,
    this.gst = 5,
    this.veg = true,
    this.active = true,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'category': category,
        'price': price,
        'gst': gst,
        'veg': veg,
        'active': active,
      };

  factory Item.fromMap(Map<String, Object?> m) => Item(
        id: m['id'] as String,
        name: (m['name'] as String?) ?? '',
        category: (m['category'] as String?) ?? 'General',
        price: (m['price'] as num?)?.toInt() ?? 0,
        gst: (m['gst'] as num?)?.toInt() ?? 0,
        veg: (m['veg'] as bool?) ?? true,
        active: (m['active'] as bool?) ?? true,
      );
}

enum PartyType { customer, supplier }

class Party {
  final String id;
  String name;
  String phone;
  PartyType type;
  int opening; // paise. Positive = they owe you, negative = you owe them
  String gstin;
  String address;

  Party({
    required this.id,
    required this.name,
    this.phone = '',
    this.type = PartyType.customer,
    this.opening = 0,
    this.gstin = '',
    this.address = '',
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'type': type.name,
        'opening': opening,
        'gstin': gstin,
        'address': address,
      };

  factory Party.fromMap(Map<String, Object?> m) => Party(
        id: m['id'] as String,
        name: (m['name'] as String?) ?? '',
        phone: (m['phone'] as String?) ?? '',
        type: (m['type'] as String?) == 'supplier'
            ? PartyType.supplier
            : PartyType.customer,
        opening: (m['opening'] as num?)?.toInt() ?? 0,
        gstin: (m['gstin'] as String?) ?? '',
        address: (m['address'] as String?) ?? '',
      );
}

class SaleLine {
  final String itemId;
  final String name;
  int qty;
  final int price; // paise per unit
  final int gst;

  SaleLine({
    required this.itemId,
    required this.name,
    required this.qty,
    required this.price,
    required this.gst,
  });

  int get amount => qty * price;

  Map<String, Object?> toMap() =>
      {'itemId': itemId, 'name': name, 'qty': qty, 'price': price, 'gst': gst};

  factory SaleLine.fromMap(Map<String, Object?> m) => SaleLine(
        itemId: (m['itemId'] as String?) ?? '',
        name: (m['name'] as String?) ?? '',
        qty: (m['qty'] as num?)?.toInt() ?? 1,
        price: (m['price'] as num?)?.toInt() ?? 0,
        gst: (m['gst'] as num?)?.toInt() ?? 0,
      );
}

enum PayMode { cash, upi, card, credit }

extension PayModeLabel on PayMode {
  String get label => switch (this) {
        PayMode.cash => 'Cash',
        PayMode.upi => 'UPI',
        PayMode.card => 'Card',
        PayMode.credit => 'Credit',
      };
}

enum OrderType { dineIn, takeaway, delivery }

extension OrderTypeLabel on OrderType {
  String get label => switch (this) {
        OrderType.dineIn => 'Dine-in',
        OrderType.takeaway => 'Takeaway',
        OrderType.delivery => 'Delivery',
      };
}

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
  int get cgst => tax ~/ 2;
  int get sgst => tax - cgst;
}

/// Discount is spread across lines before GST, as GST rules require.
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

class Sale {
  final String id;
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
  bool cancelled;

  late final Totals totals = computeTotals(lines, gstInclusive, discount);

  Sale({
    required this.id,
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
    this.cancelled = false,
  });

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(date);

  /// Amount still to be collected from the customer.
  int get due => cancelled || mode != PayMode.credit ? 0 : totals.total;

  Map<String, Object?> toMap() => {
        'id': id,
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
        'cancelled': cancelled,
      };

  factory Sale.fromMap(Map<String, Object?> m) => Sale(
        id: m['id'] as String,
        no: (m['no'] as num?)?.toInt() ?? 0,
        date: (m['date'] as num?)?.toInt() ?? 0,
        partyId: m['partyId'] as String?,
        partyName: (m['partyName'] as String?) ?? '',
        lines: ((m['lines'] as List?) ?? const [])
            .map((e) => SaleLine.fromMap(Map<String, Object?>.from(e as Map)))
            .toList(),
        gstInclusive: (m['gstInclusive'] as bool?) ?? true,
        discount: (m['discount'] as num?)?.toInt() ?? 0,
        mode: PayMode.values.firstWhere((e) => e.name == m['mode'],
            orElse: () => PayMode.cash),
        orderType: OrderType.values.firstWhere((e) => e.name == m['orderType'],
            orElse: () => OrderType.dineIn),
        table: (m['table'] as String?) ?? '',
        note: (m['note'] as String?) ?? '',
        cancelled: (m['cancelled'] as bool?) ?? false,
      );
}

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
  });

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
      };

  factory Settings.fromMap(Map<String, Object?> m) => Settings(
        bizName: (m['bizName'] as String?) ?? 'Kalino Biryani House',
        address: (m['address'] as String?) ?? '',
        phone: (m['phone'] as String?) ?? '',
        gstin: (m['gstin'] as String?) ?? '',
        footer: (m['footer'] as String?) ?? '',
        billPrefix: (m['billPrefix'] as String?) ?? '',
        gstInclusive: (m['gstInclusive'] as bool?) ?? true,
        paper: (m['paper'] as num?)?.toInt() ?? 58,
        printerMac: (m['printerMac'] as String?) ?? '',
        printerName: (m['printerName'] as String?) ?? '',
        seeded: (m['seeded'] as bool?) ?? false,
      );
}

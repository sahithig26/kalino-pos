import 'package:flutter/material.dart';

import '../cloud/cloud_sync.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../print/bt_printer.dart';
import '../print/receipt.dart';
import '../util/backup.dart';
import '../util/format.dart';
import '../util/launch.dart';
import 'billing_page.dart';
import 'cloud_page.dart';
import 'expenses_page.dart';
import 'items_page.dart';
import 'party_form.dart';
import 'payments_page.dart';
import 'reports_home.dart' show ReportsPage, SimpleReportPage;
import 'sales_page.dart';
import 'select_party_page.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// EZO-style dashboard: header, Reports / Sale (TDY) cards,
/// recent sale transactions with UPI/BANK · CASH · CHEQUE buttons,
/// "+ SALE INVOICE" and "+" buttons.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  bool _hide = false;
  bool _menuOpen = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final today = spanFor(Range.today);
    final todaySales = store.vouchers
        .where((v) => v.kind == VKind.sale && v.counts && today.has(v.dateTime))
        .toList();
    final todays = todaySales.fold<int>(0, (a, v) => a + v.totals.total);
    final todayCash = todaySales.fold<int>(0, (a, v) => a + v.cashPart);
    final todayUpi = todaySales.fold<int>(0, (a, v) => a + v.upiPart);
    final todayKots = store.kots
        .where((k) => today.has(DateTime.fromMillisecondsSinceEpoch(k.date)))
        .toList();
    final kotTotal = todayKots.fold<int>(
        0, (a, k) => a + k.lines.fold<int>(0, (b, l) => b + l.amount));
    bool isOnline(Sale v) => v.partyId != null && store.partyById(v.partyId)?.online == true;
    final todayOnlineSales = todaySales.where(isOnline).toList();
    final todayOnline = todayOnlineSales.fold<int>(0, (a, v) => a + v.totals.total);
    final monthStart = DateTime(DateTime.now().year, DateTime.now().month);
    final monthOnlineSales = store.vouchers
        .where((v) =>
            v.kind == VKind.sale && v.counts && !v.dateTime.isBefore(monthStart) && isOnline(v))
        .toList();
    final todayDiscount = todaySales.fold<int>(0, (a, v) => a + v.totals.discount);
    final discountBills = todaySales.where((v) => v.totals.discount > 0).length;
    final itemQty = todaySales.fold<int>(0, (a, v) => a + v.lines.fold<int>(0, (b, l) => b + l.qty));
    final dayStart = startOfDay(DateTime.now());
    final biryaniIn = store.biryaniIn(dayStart);
    final biryaniOut = store.biryaniOut(dayStart, dayStart.add(const Duration(days: 1)));
    final recent = store.vouchers
        .where((v) => v.kind == VKind.sale && today.has(v.dateTime))
        .toList();
    final noPrinter = BtPrinter.supported && store.settings.printerMac.isEmpty;

    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoAppBar(store: store),
      body: Stack(children: [
        ListView(padding: const EdgeInsets.only(bottom: 170), children: [
          SyncStrip(
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              // KOT mode on/off for this phone (kitchen screen).
              const Text('KOT', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Transform.scale(
                scale: .8,
                child: Switch(
                  value: store.flag('kotMode') == true,
                  activeThumbColor: Ezo.purple,
                  onChanged: (v) => store.setFlag('kotMode', v),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => setState(() => _hide = !_hide),
                child: Text(_hide ? 'Show' : 'Hide',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
              ),
            ]),
          ),
          if (cloudSync?.available == true && cloudSync?.user == null)
            _notice(Icons.cloud_off, 'Cloud backup is OFF on this device. Tap to sign in.',
                () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const CloudPage()))),
          if (store.canManage && store.backupDue)
            _notice(Icons.backup_outlined, 'Weekly backup due. Tap to save a backup file.',
                () async {
              final err = await takeBackup(store);
              if (context.mounted) toast(context, err ?? 'Backup saved');
            }),
          SizedBox(
            height: 118,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              children: [
                _TopCard(
                  title: 'Sale Today',
                  value: _hide ? '₹ ****' : '₹ ${_amt(todays - todayOnline)}',
                  sub: _hide
                      ? 'Cash **** · P.P ****'
                      : 'Cash ${_amt(todayCash)} · P.P ${_amt(todayUpi)}',
                  border: Ezo.purple,
                  width: 190,
                  onTap: () => currentDest.value = Dest.sales,
                ),
                for (final zomato in const [false, true]) ...[
                  _appCard(zomato, todayOnlineSales, month: false),
                  _appCard(zomato, monthOnlineSales, month: true),
                ],
                _TopCard(
                  title: 'KOT List Sale',
                  value: _hide ? '₹ ****' : '₹ ${_amt(kotTotal)}',
                  sub: '${todayKots.length} KOTs today',
                  border: const Color(0xFFF39C12),
                  onTap: () => currentDest.value = Dest.kots,
                ),
                _TopCard(
                  title: 'Biryanis Out/In',
                  value: '$biryaniOut/$biryaniIn',
                  sub: biryaniIn == 0
                      ? 'Tap to enter made today'
                      : biryaniIn - biryaniOut >= 0
                          ? '${biryaniIn - biryaniOut} left'
                          : '${biryaniOut - biryaniIn} over',
                  border: const Color(0xFFE53935),
                  onTap: () => _biryaniIn(context, store),
                ),
                _TopCard(
                  title: 'Item Wise Sale',
                  value: '$itemQty items',
                  sub: 'Today · tap for calendar',
                  border: Ezo.green,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const SimpleReportPage(
                          title: 'Item Wise Sale', builder: ReportsPage.itemSaleReport))),
                ),
                _TopCard(
                  title: 'Discount Today',
                  value: _hide ? '₹ ****' : '₹ ${_amt(todayDiscount)}',
                  sub: '$discountBills bills',
                  border: Colors.deepOrange,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const SimpleReportPage(
                          title: 'Discount Report', builder: ReportsPage.discountReport))),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 22, 16, 10),
            child: Text('RECENT SALE TRANSACTIONS',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, letterSpacing: .2)),
          ),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('No Recent Sale Transactions For Today',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 17)),
            ),
          for (final s in recent) EzoSaleCard(sale: s, hide: _hide),
        ]),
        if (_menuOpen)
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _menuOpen = false),
              child: Container(color: Colors.transparent),
            ),
          ),
        if (_menuOpen)
          Positioned(
            right: 16,
            bottom: 86,
            child: _createNew(context, store),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 12,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (noPrinter)
              GestureDetector(
                onTap: () => currentDest.value = Dest.settings,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Ezo.purple, width: 1.5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.touch_app_outlined, size: 20),
                      SizedBox(width: 6),
                      Text('CONNECT PRINTER',
                          style: TextStyle(
                              color: Ezo.purple, fontWeight: FontWeight.w900, fontSize: 17)),
                      SizedBox(width: 6),
                      Icon(Icons.touch_app_outlined, size: 20),
                    ]),
                    Text('PERMISSION | BLUETOOTH | LOCATION',
                        style: TextStyle(
                            color: Ezo.green, fontWeight: FontWeight.w800, fontSize: 11)),
                  ]),
                ),
              ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Material(
                color: Ezo.purple,
                shape: const StadiumBorder(),
                elevation: 4,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => currentDest.value = Dest.tables,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.add, color: Colors.white, size: 26),
                      SizedBox(width: 8),
                      Text('SALE INVOICE',
                          style: TextStyle(
                              color: Colors.white, fontSize: 19, fontWeight: FontWeight.w500,
                              letterSpacing: .5)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Material(
                color: Ezo.purple,
                shape: const CircleBorder(),
                elevation: 4,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _menuOpen = !_menuOpen),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Icon(_menuOpen ? Icons.close : Icons.add,
                        color: Colors.white, size: 28),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }

  /// Swiggy / Zomato card: today's or this month's orders. Tap for the full list.
  Widget _appCard(bool zomato, List<Sale> online, {required bool month}) {
    final app = zomato ? 'Zomato' : 'Swiggy';
    final l = online.where((v) => ReportsPage.isZomatoSale(StoreScope.of(context), v) == zomato);
    final total = l.fold<int>(0, (a, v) => a + v.totals.total);
    return _TopCard(
      title: month ? '$app This Month' : '$app Sale Today',
      value: _hide ? '₹ ****' : '₹ ${_amt(total)}',
      sub: month ? '${l.length} orders this month' : '${l.length} orders · not in counter',
      border: zomato ? const Color(0xFFE23744) : const Color(0xFFFF7A00),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => SimpleReportPage(
                title: month ? '$app Monthly Sale' : '$app Daily Sale',
                builder: month
                    ? (zomato ? ReportsPage.zomatoMonthly : ReportsPage.swiggyMonthly)
                    : (zomato ? ReportsPage.zomatoDaily : ReportsPage.swiggyDaily),
                range: month ? Range.month : Range.today,
              ))),
    );
  }

  String _amt(int paise) => money(paise, symbol: false).replaceAll('.00', '');

  /// Enter how many biryanis were made today (or add more later).
  Future<void> _biryaniIn(BuildContext context, AppStore store) async {
    final day = startOfDay(DateTime.now());
    final cur = store.biryaniIn(day);
    final c = TextEditingController();
    final r = await showDialog<int>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Biryanis made today'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Now: $cur made  •  ${store.biryaniOut(day, day.add(const Duration(days: 1)))} sold',
              style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 10),
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: ezoField('How many more made?'),
          ),
          const SizedBox(height: 6),
          const Text('Sold count uses each item\'s "Biryani count" (Single 1, Family 4…). '
              'Set it in Inventory → item.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, -1),
            child: const Text('Set exact total'),
          ),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(d, int.tryParse(c.text.trim()) ?? 0),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    final n = int.tryParse(c.text.trim()) ?? 0;
    c.dispose();
    if (r == null) return;
    // "Set exact total" replaces the number; "Add" adds to it.
    await store.setBiryaniIn(day, r == -1 ? n : cur + r);
  }

  Widget _notice(IconData icon, String text, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Material(
          color: Colors.orange.shade50,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                Icon(icon, size: 20, color: Colors.orange.shade800),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
              ]),
            ),
          ),
        ),
      );

  /// The round "+" button opens EZO's "Create New" card.
  Widget _createNew(BuildContext context, AppStore store) {
    void go(Widget page) {
      setState(() => _menuOpen = false);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    }

    const green = Color(0xFF16A34A);
    final rows = <(IconData, Color, String, VoidCallback)>[
      (Icons.receipt_outlined, green, 'Sale', () {
        setState(() => _menuOpen = false);
        currentDest.value = Dest.tables;
      }),
      if (store.isOwner)
        (Icons.groups_outlined, Ezo.purple, 'Party', () => go(const PartyFormPage())),
      if (store.isOwner)
        (Icons.inventory_2_outlined, Ezo.purple, 'Item', () => go(const ItemFormPage())),
    ];
    return Material(
      elevation: 8,
      color: const Color(0xFFF7F8FA),
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 260,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 10),
              child: Text('Create New', style: TextStyle(fontSize: 21)),
            ),
            for (final (icon, color, label, onTap) in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: const Color(0xFFEEF1F6),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      child: Row(children: [
                        CircleAvatar(
                            radius: 18, backgroundColor: color, child: Icon(icon, color: Colors.white, size: 20)),
                        const SizedBox(width: 16),
                        Text(label, style: const TextStyle(fontSize: 20)),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// EZO header: menu, badge, business name + "version | phone | code",
/// sync button, outlined "Help" pill.
class EzoAppBar extends StatelessWidget implements PreferredSizeWidget {
  final AppStore store;
  const EzoAppBar({super.key, required this.store});

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) {
    final st = store.settings;
    final wide = isWide(context);
    final sub = [
      'v$appVersion',
      if (st.phone.isNotEmpty) st.phone,
      if (store.deviceCode.isNotEmpty) store.deviceCode,
    ].join(' | ');
    return AppBar(
      toolbarHeight: 60,
      backgroundColor: Ezo.header,
      automaticallyImplyLeading: false,
      titleSpacing: 0,
      leading: wide
          ? null
          : IconButton(
              icon: const Icon(Icons.menu, size: 26, color: Colors.white),
              onPressed: () => shellKey.currentState?.openDrawer(),
            ),
      title: Row(children: [
        if (wide) const SizedBox(width: 16),
        const Icon(Icons.verified_outlined, color: Colors.white, size: 24),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(st.bizName.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
      ]),
      actions: [
        IconButton(
          tooltip: 'Sync',
          icon: const Icon(Icons.sync, color: Colors.white, size: 24),
          onPressed: () async {
            final c = cloudSync;
            if (c == null || !c.connected) {
              toast(context, 'Sign in to cloud sync to sync devices (Settings).');
              return;
            }
            toast(context, 'Syncing…');
            final msg = await c.syncNow();
            if (context.mounted) toast(context, msg);
          },
        ),
        Padding(
          padding: const EdgeInsets.only(right: 10, left: 4),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white54, width: 1.5),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () {
              final p = st.helpPhone.trim().isNotEmpty ? st.helpPhone.trim() : st.phone.trim();
              if (p.isEmpty) {
                toast(context, 'Add a Help phone number in Settings');
              } else {
                callPhone(p);
              }
            },
            icon: const Icon(Icons.call_outlined, size: 20),
            label: const Text('Help', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}

class _TopCard extends StatelessWidget {
  final String title;
  final String value;
  final Color border;
  final VoidCallback onTap;
  final String? sub;
  final double width;
  const _TopCard(
      {required this.title,
      required this.value,
      required this.border,
      required this.onTap,
      this.sub,
      this.width = 160});

  @override
  Widget build(BuildContext context) => Container(
      width: width,
      margin: const EdgeInsets.only(right: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: border, width: 2),
          borderRadius: BorderRadius.circular(6),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, color: Colors.black54)),
                ),
                const Icon(Icons.chevron_right, size: 18, color: Colors.black38),
              ]),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              ),
              if (sub != null)
                Text(sub!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.black54, height: 1.2)),
            ]),
          ),
        ),
      ));
}

/// One recent sale, EZO style.
class EzoSaleCard extends StatelessWidget {
  final Sale sale;
  final bool hide;
  const EzoSaleCard({super.key, required this.sale, required this.hide});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final v = store.voucherById(sale.id) ?? sale;
    final d = v.dateTime;
    final label = v.table.isNotEmpty
        ? 'TABLE NO.${v.table}'
        : v.partyName.isNotEmpty
            ? v.partyName.toUpperCase()
            : v.orderType == OrderType.dineIn
                ? 'WALK-IN'
                : v.orderType.label.toUpperCase();
    final total = v.totals.total;
    final paid = v.cancelled ? 0 : v.received;
    String amt(int p) => hide ? '****' : money(p).replaceAll('.00', '').replaceFirst('₹', '₹ ');

    Widget payBtn(String text, PayMode mode) {
      final part = mode == PayMode.upi ? v.upiPart : v.cashPart;
      final on = part > 0;
      if (on && part < total) text = '$text ${amt(part).replaceFirst('₹ ', '')}';
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: on ? Ezo.purple : Colors.grey,
              side: BorderSide(color: on ? Ezo.purple : Colors.grey, width: on ? 2 : 1.2),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
            onPressed: v.cancelled
                ? null
                : () async {
                    await store.setVoucherMode(v, mode);
                    if (context.mounted) toast(context, 'Bill ${v.no}: $text');
                  },
            child: FittedBox(
              child: Text(text, style: const TextStyle(fontSize: 16, letterSpacing: 1.5)),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Colors.black26),
          borderRadius: BorderRadius.circular(6),
        ),
        child: InkWell(
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => SaleDetailPage(v))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(children: [
              Row(children: [
                Flexible(
                  child: DottedBox(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16,
                            decoration: v.cancelled ? TextDecoration.lineThrough : null)),
                  ),
                ),
                const SizedBox(width: 8),
                const Spacer(),
                Text('${voucherNo(v, store.settings)} ',
                    style: const TextStyle(color: Ezo.purple, fontSize: 16)),
                Text('| ${two(d.day)}/${two(d.month)}/${(d.year % 100).toString().padLeft(2, '0')}',
                    style: const TextStyle(fontSize: 16)),
              ]),
              const SizedBox(height: 4),
              Row(children: [
                Text('${v.kind.label}: ${amt(total)}',
                    style: const TextStyle(color: Ezo.blue, fontSize: 17)),
                const Spacer(),
                Text(
                    v.cancelled
                        ? 'Cancelled'
                        : v.kind == VKind.purchase
                            ? 'MoneyOut: ${amt(paid)}'
                            : v.counts
                                ? 'MoneyIn: ${amt(paid)}'
                                : (v.convertedTo != null ? 'Billed' : ''),
                    style: TextStyle(
                        color: v.cancelled ? Colors.grey : Ezo.green, fontSize: 17)),
              ]),
              if (v.counts) const SizedBox(height: 10),
              if (v.counts)
              Row(children: [
                payBtn('P.P', PayMode.upi),
                payBtn('CASH', PayMode.cash),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

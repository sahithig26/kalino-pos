import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cloud/cloud_sync.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'billing_page.dart';
import 'cloud_page.dart';
import 'devices_page.dart';
import 'dashboard_page.dart';
import 'expenses_page.dart';
import 'items_page.dart';
import 'kitchen_page.dart';
import 'kots_page.dart';
import 'parties_page.dart';
import 'payments_page.dart';
import 'reports_home.dart';
import 'sales_page.dart';
import 'settings_page.dart';
import 'select_party_page.dart';
import 'star_page.dart';
import 'theme.dart';

enum Dest {
  dashboard,
  reports,
  tables,
  newBill,
  sales,
  purchases,
  estimates,
  orders,
  expenses,
  moneyIn,
  moneyOut,
  items,
  parties,
  kots,
  settings,
  kitchen,
}

/// Current screen. Any page can switch screens with `currentDest.value = ...`.
final currentDest = ValueNotifier<Dest>(Dest.dashboard);
final shellKey = GlobalKey<ScaffoldState>();

const wideBreakpoint = 900.0;
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= wideBreakpoint;

/// True on the main screens, false on pages opened on top of them.
bool isFirstRoute(BuildContext context) => ModalRoute.of(context)?.isFirst ?? true;

/// Screens visited, so Back goes step by step.
final _history = <Dest>[];
Dest _lastDest = Dest.dashboard;
bool _goingBack = false;
DateTime? _lastBackPress;

void _recordDest() {
  final d = currentDest.value;
  if (d == _lastDest) return;
  if (!_goingBack) {
    _history.add(_lastDest);
    if (_history.length > 30) _history.removeAt(0);
  }
  if (d == Dest.dashboard) _history.clear();
  _lastDest = d;
}

/// One step back between main screens. Returns false when already home.
bool goBack() {
  if (_history.isEmpty) {
    if (currentDest.value == Dest.dashboard) return false;
    currentDest.value = Dest.dashboard;
    return true;
  }
  _goingBack = true;
  currentDest.value = _history.removeLast();
  _goingBack = false;
  return true;
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  @override
  void initState() {
    super.initState();
    currentDest.addListener(_recordDest);
  }

  @override
  void dispose() {
    currentDest.removeListener(_recordDest);
    super.dispose();
  }

  void _onBack() {
    final sc = shellKey.currentState;
    if (sc != null && sc.isDrawerOpen) {
      sc.closeDrawer();
      return;
    }
    if (goBack()) return;
    final now = DateTime.now();
    if (_lastBackPress != null && now.difference(_lastBackPress!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPress = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('Press back again to exit'), duration: Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final c = cloudSync;
    if (c == null) return _shell(context);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        // The app can't be used without logging in.
        if (c.available && !c.authReady) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (c.available && (c.user == null || c.signingIn)) return const CloudPage(gate: true);
        if (c.available && !c.connected) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 20),
                  Text(c.status, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  TextButton(onPressed: () => c.signOut(force: true), child: const Text('Sign out')),
                ]),
              ),
            ),
          );
        }
        return _shell(context);
      },
    );
  }

  Widget _shell(BuildContext context) {
    final wide = isWide(context);
    return ValueListenableBuilder<Dest>(
      valueListenable: currentDest,
      builder: (context, dest, _) {
        // Staff can't open owner-only screens even via a stale link.
        final store = StoreScope.of(context);
        // KOT mode: this phone is the kitchen screen.
        if (store.flag('kotMode') == true) return const KitchenPage();
        if (!store.canManage &&
            const [Dest.reports, Dest.purchases, Dest.expenses, Dest.moneyOut].contains(dest)) {
          dest = Dest.dashboard;
        }
        final page = switch (dest) {
          Dest.dashboard => const DashboardPage(),
          Dest.reports => const ReportsPage(),
          Dest.tables => const SelectPartyPage(asTab: true),
          Dest.newBill => const BillingPage(),
          Dest.sales => const VoucherListPage(kind: VKind.sale, key: ValueKey('sale')),
          Dest.purchases =>
            const VoucherListPage(kind: VKind.purchase, key: ValueKey('purchase')),
          Dest.estimates =>
            const VoucherListPage(kind: VKind.estimate, key: ValueKey('estimate')),
          Dest.orders => const VoucherListPage(kind: VKind.order, key: ValueKey('order')),
          Dest.expenses => const ExpensesPage(),
          Dest.moneyIn => const PaymentsPage(dir: PayDir.moneyIn, key: ValueKey('in')),
          Dest.moneyOut => const PaymentsPage(dir: PayDir.moneyOut, key: ValueKey('out')),
          Dest.items => const ItemsPage(),
          Dest.parties => const PartiesPage(),
          Dest.kots => const KotsPage(),
          Dest.settings => const SettingsPage(),
          Dest.kitchen => const KitchenPage(tab: true),
        };
        const tabs = [Dest.dashboard, Dest.parties, Dest.items, Dest.settings];
        final tabIndex = tabs.indexOf(dest);
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _onBack();
          },
          child: Scaffold(
          key: shellKey,
          drawer: wide ? null : const Drawer(child: SideMenu()),
          // Phone bottom bar, like EZO: Dashboard / Party / Inventory / Settings.
          bottomNavigationBar: wide || dest == Dest.newBill
              ? null
              : NavigationBarTheme(
                  data: NavigationBarThemeData(
                    labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
                        fontSize: 12,
                        color: s.contains(WidgetState.selected) && tabIndex >= 0
                            ? Ezo.purple
                            : Colors.grey.shade600)),
                  ),
                  child: NavigationBar(
                    height: 58,
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.white,
                    indicatorColor: Colors.transparent,
                    selectedIndex: tabIndex < 0 ? 0 : tabIndex,
                    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                    onDestinationSelected: (i) => currentDest.value = tabs[i],
                    destinations: [
                      for (final (icon, label) in const [
                        (Icons.home_outlined, 'Dashboard'),
                        (Icons.person_outline, 'Party'),
                        (Icons.category_outlined, 'Inventory'),
                        (Icons.settings_outlined, 'Settings'),
                      ])
                        NavigationDestination(
                          icon: Icon(icon, size: 24, color: Colors.grey.shade600),
                          selectedIcon: Icon(icon,
                              size: 24, color: tabIndex >= 0 ? Ezo.purple : Colors.grey.shade600),
                          label: label,
                        ),
                    ],
                  ),
                ),
          body: wide
              ? Row(children: [
                  const SizedBox(width: 270, child: SideMenu()),
                  const VerticalDivider(width: 1),
                  Expanded(child: page),
                ])
              : page,
        ));
      },
    );
  }
}

/// EZO-style page frame: purple bar with back arrow, bold title,
/// "v1.0.0 | phone | code" line, and the last-sync strip below.
class AppPage extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? fab;
  final List<Widget>? actions;
  final Widget? bottom;
  final bool syncStrip;
  const AppPage({
    super.key,
    required this.title,
    required this.body,
    this.fab,
    this.actions,
    this.bottom,
    this.syncStrip = true,
  });

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoBar(
        title: title,
        actions: actions,
        // Main screens step back with goBack(). Never pop the first route: this
        // page can be rebuilt while a bill is open on top of it, so canPop()
        // is not safe here (popping the first route leaves a black screen).
        onBack: !isFirstRoute(context)
            ? () => Navigator.of(context).maybePop()
            : wide
                ? null
                : () => goBack(),
      ),
      body: syncStrip ? Column(children: [const SyncStrip(), Expanded(child: body)]) : body,
      floatingActionButton: fab,
      bottomNavigationBar: bottom,
    );
  }
}

/// Purple EZO title bar used on every inner screen.
class EzoBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final List<Widget>? actions;
  final VoidCallback? onBack; // null = normal back (pushed screens) or none on wide
  const EzoBar({super.key, required this.title, this.actions, this.onBack});

  @override
  Size get preferredSize => const Size.fromHeight(58);

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final st = store.settings;
    final canPop = !isFirstRoute(context);
    return AppBar(
      toolbarHeight: 58,
      backgroundColor: Ezo.header,
      foregroundColor: Colors.white,
      automaticallyImplyLeading: false,
      leading: onBack != null
          ? IconButton(icon: const Icon(Icons.arrow_back, size: 24), onPressed: onBack)
          : canPop
              ? IconButton(
                  icon: const Icon(Icons.arrow_back, size: 28),
                  onPressed: () => Navigator.of(context).maybePop())
              : null,
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Colors.white)),
        Text(
          ['v$appVersion', if (st.phone.isNotEmpty) st.phone, if (store.deviceCode.isNotEmpty) store.deviceCode]
              .join(' | '),
          style: const TextStyle(fontSize: 11, color: Colors.white70),
        ),
      ]),
      actions: actions,
    );
  }
}

/// White strip "⬇ 20/12/26 10:22:49 AM" (last cloud sync), like EZO.
class SyncStrip extends StatelessWidget {
  final Widget? trailing;
  const SyncStrip({super.key, this.trailing});

  static String stamp(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)}/${two(t.year % 100)} '
        '${two(h)}:${two(t.minute)}:${two(t.second)} ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    Widget row(String text) => Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(8, 5, 16, 5),
          child: Row(children: [
            const Icon(Icons.download, size: 18, color: Colors.black54),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
            if (trailing != null) trailing!,
          ]),
        );
    final c = cloudSync;
    if (c == null || !c.connected) return row('Saved on this device');
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final strict = StoreScope.of(context).settings.strictSync;
        if (strict && (c.hasPending || !c.isOnline)) {
          return Container(
            color: Colors.red.shade600,
            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
            child: Row(children: [
              const Icon(Icons.cloud_off, size: 18, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    c.strictBlocked
                        ? 'No internet: new entries paused until this device reconnects'
                        : c.hasPending
                            ? 'Not uploaded yet: keep internet on'
                            : 'Offline: reconnect within 2 minutes to keep billing',
                    style: const TextStyle(fontSize: 13.5, color: Colors.white)),
              ),
              if (trailing != null) trailing!,
            ]),
          );
        }
        return row(c.hasPending
            ? 'Uploading…'
            : c.lastSynced == null
                ? c.status
                : stamp(c.lastSynced!));
      },
    );
  }
}

class SideMenu extends StatelessWidget {
  const SideMenu({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Dest>(
        valueListenable: currentDest,
        builder: (context, dest, _) => _menu(context, dest),
      );

  Widget _menu(BuildContext context, Dest dest) {
    final store = StoreScope.of(context);
    final st = store.settings;
    final manage = store.canManage;

    void go(Dest d) {
      currentDest.value = d;
      if (!isWide(context)) Navigator.of(context).maybePop();
    }

    void push(WidgetBuilder builder) {
      final nav = Navigator.of(context);
      if (!isWide(context)) nav.maybePop();
      nav.push(MaterialPageRoute(builder: builder));
    }

    const titleStyle = TextStyle(fontSize: 16, color: Colors.black87, letterSpacing: .2);
    Widget item(String label, IconData icon, VoidCallback onTap, {bool selected = false, Widget? trailing}) =>
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 4),
          leading: Icon(icon, size: 24, color: Colors.black87),
          title: Text(label, style: titleStyle),
          trailing: trailing,
          selected: selected,
          selectedTileColor: Ezo.purple.withValues(alpha: .08),
          onTap: onTap,
        );
    Widget entry(String label, IconData icon, Dest d, {Widget? trailing}) =>
        item(label, icon, () => go(d), selected: dest == d, trailing: trailing);
    Widget group(String label, IconData icon, List<Widget> children) => Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 4),
            leading: Icon(icon, size: 24, color: Colors.black87),
            title: Text(label, style: titleStyle),
            iconColor: Colors.black87,
            collapsedIconColor: Colors.black87,
            childrenPadding: const EdgeInsets.only(left: 52),
            children: children,
          ),
        );
    Widget sub(String label, VoidCallback onTap) => ListTile(
          dense: true,
          title: Text(label, style: const TextStyle(fontSize: 15)),
          onTap: onTap,
        );
    const div = Divider(indent: 22, endIndent: 22, height: 24, thickness: 1.2);
    final open = store.openTables.length;

    return Material(
      color: Colors.white,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // ---- purple header, like EZO
          Container(
            color: Ezo.header,
            padding: EdgeInsets.fromLTRB(22, MediaQuery.paddingOf(context).top + 24, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(
                  radius: 44,
                  backgroundColor: Colors.white,
                  child: Text(
                    st.bizName.isEmpty ? '?' : st.bizName[0].toUpperCase(),
                    style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        fontStyle: FontStyle.italic,
                        color: Color(0xFFC9A227)),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(st.bizName.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, height: 1.25)),
                    const SizedBox(height: 6),
                    Text(st.address.isEmpty ? '-' : st.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 14)),
                  ]),
                ),
                if (store.isOwner)
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, color: Colors.white, size: 26),
                    onPressed: () => go(Dest.settings),
                  ),
              ]),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Divider(color: Colors.white38, height: 1, thickness: 1.2),
              ),
              Row(children: [
                const Icon(Icons.person_outline, color: Colors.white70, size: 22),
                const SizedBox(width: 10),
                Text('${roleLabel(store.role)}  ',
                    style: const TextStyle(color: Colors.white70, fontSize: 16)),
                Expanded(
                  child: Text(
                    cloudSync?.user?.email ?? (st.phone.isEmpty ? '' : st.phone),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Text(
                [
                  'v$appVersion',
                  if (st.phone.isNotEmpty) st.phone,
                  if (store.deviceCode.isNotEmpty) store.deviceCode,
                ].join(' | '),
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const SizedBox(height: 6),
              const SyncBadge(),
            ]),
          ),
          const SizedBox(height: 8),
          entry('1. Dashboard', Icons.home_outlined, Dest.dashboard),
          if (manage) entry('2. Reports', Icons.description_outlined, Dest.reports),
          div,
          group('3. Sale List', Icons.receipt_long_outlined, [
            sub('Sale List', () => go(Dest.sales)),
            sub('New Sale Invoice', () => go(Dest.tables)),
          ]),
          entry('4. Kot List', Icons.print_outlined, Dest.kots,
              trailing: open > 0
                  ? CircleAvatar(
                      radius: 12,
                      backgroundColor: Colors.red,
                      child: Text('$open', style: const TextStyle(color: Colors.white, fontSize: 12)))
                  : null),
          entry('5. Item List', Icons.category_outlined, Dest.items),
          entry('6. Party List', Icons.person_outline, Dest.parties),
          div,
          if (store.isOwner)
            item('7. Staff List', Icons.support_agent, () => push((_) =>
                cloudSync?.connected == true ? const StaffPage() : const CloudPage())),
          if (store.isOwner)
            item('8. Active Devices', Icons.format_list_bulleted, () => push((_) => const DevicesPage())),
          item('9. Star the Bill/KOT', Icons.star_outline, () => push((_) => const StarPage())),
          entry('10. Settings', Icons.settings_outlined, Dest.settings),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

/// Small cloud status line: saved / waiting to upload / off.
class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key});
  @override
  Widget build(BuildContext context) {
    final c = cloudSync;
    if (c == null || !c.available) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final (IconData icon, String text) = c.user == null
            ? (Icons.cloud_off, 'Cloud backup off')
            : c.hasPending
                ? (Icons.cloud_upload, 'Waiting to upload')
                : (Icons.cloud_done, 'Saved to cloud');
        return Row(children: [
          Icon(icon, size: 14, color: Colors.white70),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]);
      },
    );
  }
}


/// Strict sync guard. Returns true (and explains) when saving must wait for internet.
Future<bool> strictSyncBlocks(BuildContext context) async {
  final c = cloudSync;
  if (c == null || !c.strictBlocked) return false;
  final msg = await c.syncNow();
  if (!c.strictBlocked) return false; // came back online
  if (!context.mounted) return true;
  await showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      icon: const Icon(Icons.wifi_off, color: Colors.red, size: 40),
      title: const Text('No internet. Connect to continue'),
      content: Text('Strict sync is on, so new entries are paused until this device is back online '
          'and its earlier changes have uploaded. Nothing already saved is lost.\n\n$msg'),
      actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
    ),
  );
  return true;
}

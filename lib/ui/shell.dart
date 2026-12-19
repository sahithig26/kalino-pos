import 'package:flutter/material.dart';

import '../cloud/cloud_sync.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'billing_page.dart';
import 'cloud_page.dart';
import 'devices_page.dart';
import 'greetings_page.dart';
import 'dashboard_page.dart';
import 'expenses_page.dart';
import 'items_page.dart';
import 'kots_page.dart';
import 'parties_page.dart';
import 'payments_page.dart';
import 'reports_page.dart';
import 'sales_page.dart';
import 'settings_page.dart';
import 'tables_page.dart';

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
}

/// Current screen. Any page can switch screens with `currentDest.value = ...`.
final currentDest = ValueNotifier<Dest>(Dest.dashboard);
final shellKey = GlobalKey<ScaffoldState>();

const wideBreakpoint = 900.0;
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= wideBreakpoint;

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return ValueListenableBuilder<Dest>(
      valueListenable: currentDest,
      builder: (context, dest, _) {
        // Staff can't open owner-only screens even via a stale link.
        final store = StoreScope.of(context);
        if (!store.canManage &&
            const [Dest.reports, Dest.purchases, Dest.expenses, Dest.moneyOut].contains(dest)) {
          dest = Dest.dashboard;
        }
        final page = switch (dest) {
          Dest.dashboard => const DashboardPage(),
          Dest.reports => const ReportsPage(),
          Dest.tables => const TablesPage(),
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
        };
        const tabs = [Dest.dashboard, Dest.parties, Dest.items, Dest.settings];
        final tabIndex = tabs.indexOf(dest);
        return Scaffold(
          key: shellKey,
          drawer: wide ? null : const Drawer(child: SideMenu()),
          // Phone bottom bar, like EZO: Dashboard / Party / Inventory / Settings.
          bottomNavigationBar: wide || dest == Dest.newBill
              ? null
              : NavigationBar(
                  height: 64,
                  selectedIndex: tabIndex < 0 ? 0 : tabIndex,
                  indicatorColor:
                      tabIndex < 0 ? Colors.transparent : null,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  onDestinationSelected: (i) => currentDest.value = tabs[i],
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Dashboard'),
                    NavigationDestination(icon: Icon(Icons.person_outline), label: 'Party'),
                    NavigationDestination(icon: Icon(Icons.category_outlined), label: 'Inventory'),
                    NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
                  ],
                ),
          body: wide
              ? Row(children: [
                  const SizedBox(width: 270, child: SideMenu()),
                  const VerticalDivider(width: 1),
                  Expanded(child: page),
                ])
              : page,
        );
      },
    );
  }
}

/// Standard page frame: app bar with menu button on phones.
class AppPage extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? fab;
  final List<Widget>? actions;
  final Widget? bottom;
  const AppPage({
    super.key,
    required this.title,
    required this.body,
    this.fab,
    this.actions,
    this.bottom,
  });

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: wide
            ? null
            : IconButton(
                icon: const Icon(Icons.menu),
                onPressed: () => shellKey.currentState?.openDrawer(),
              ),
        title: Text(title),
        actions: actions,
      ),
      body: body,
      floatingActionButton: fab,
      bottomNavigationBar: bottom,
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
    final scheme = Theme.of(context).colorScheme;

    void go(Dest d) {
      currentDest.value = d;
      if (!isWide(context)) Navigator.of(context).maybePop();
    }

    Widget entry(String label, IconData icon, Dest d, {String? badge}) => ListTile(
          dense: true,
          leading: Icon(icon),
          title: Text(label, style: const TextStyle(fontSize: 15)),
          trailing: badge == null
              ? null
              : Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                      color: scheme.primary, borderRadius: BorderRadius.circular(10)),
                  child: Text(badge,
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
          selected: dest == d,
          selectedTileColor: scheme.primaryContainer,
          onTap: () => go(d),
        );

    Widget push(String label, IconData icon, WidgetBuilder builder) => ListTile(
          dense: true,
          leading: Icon(icon),
          title: Text(label, style: const TextStyle(fontSize: 15)),
          onTap: () {
            final nav = Navigator.of(context);
            if (!isWide(context)) nav.maybePop();
            nav.push(MaterialPageRoute(builder: builder));
          },
        );

    final open = store.openTables.length;
    final manage = store.canManage;
    return Material(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: scheme.primary,
            padding:
                EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 20, 16, 20),
            child: Row(children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white,
                child: Text(
                  store.settings.bizName.isEmpty
                      ? '?'
                      : store.settings.bizName[0].toUpperCase(),
                  style: TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold, color: scheme.primary),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    store.settings.bizName.toUpperCase(),
                    style: const TextStyle(
                        color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const SyncBadge(),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => go(Dest.newBill),
                  icon: const Icon(Icons.add),
                  label: const Text('New Bill'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => go(Dest.tables),
                  icon: const Icon(Icons.table_restaurant),
                  label: const Text('Tables'),
                ),
              ),
            ]),
          ),
          entry('1. Dashboard', Icons.home_outlined, Dest.dashboard),
          if (manage) entry('2. Reports', Icons.insert_chart_outlined, Dest.reports),
          const Divider(),
          entry('3. Sale List', Icons.receipt_long_outlined, Dest.sales),
          if (manage) entry('4. Purchase List', Icons.add_shopping_cart, Dest.purchases),
          entry('5. Estimate List', Icons.calculate_outlined, Dest.estimates),
          entry('6. Order List', Icons.shopping_cart_outlined, Dest.orders),
          const Divider(),
          if (manage) entry('7. Expense List', Icons.currency_rupee, Dest.expenses),
          entry('8. Money In List', Icons.download, Dest.moneyIn),
          if (manage) entry('9. Money Out List', Icons.upload, Dest.moneyOut),
          const Divider(),
          entry('10. Item List', Icons.category_outlined, Dest.items),
          entry('11. Party List', Icons.person_outline, Dest.parties),
          entry('12. Kot List', Icons.print_outlined, Dest.kots),
          if (store.isOwner)
            push('13. Staff List', Icons.support_agent, (_) =>
                cloudSync?.connected == true ? const StaffPage() : const CloudPage()),
          if (manage) push('14. Greetings', Icons.celebration_outlined, (_) => const GreetingsPage()),
          if (store.isOwner)
            push('15. Active Devices', Icons.devices_outlined, (_) => const DevicesPage()),
          entry('Tables', Icons.table_restaurant_outlined, Dest.tables,
              badge: open > 0 ? '$open' : null),
          const Divider(),
          entry('Settings', Icons.settings_outlined, Dest.settings),
          const SizedBox(height: 24),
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

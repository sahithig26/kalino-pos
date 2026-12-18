import 'package:flutter/material.dart';

import '../data/store.dart';
import 'billing_page.dart';
import 'dashboard_page.dart';
import 'items_page.dart';
import 'parties_page.dart';
import 'sales_page.dart';
import 'settings_page.dart';

enum Dest { dashboard, newBill, sales, items, parties, settings }

/// Current screen. Any page can switch screens with `currentDest.value = ...`.
final currentDest = ValueNotifier<Dest>(Dest.dashboard);
final shellKey = GlobalKey<ScaffoldState>();

const wideBreakpoint = 900.0;
bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideBreakpoint;

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return ValueListenableBuilder<Dest>(
      valueListenable: currentDest,
      builder: (context, dest, _) {
        final page = switch (dest) {
          Dest.dashboard => const DashboardPage(),
          Dest.newBill => const BillingPage(),
          Dest.sales => const SalesPage(),
          Dest.items => const ItemsPage(),
          Dest.parties => const PartiesPage(),
          Dest.settings => const SettingsPage(),
        };
        return Scaffold(
          key: shellKey,
          drawer: wide ? null : const Drawer(child: SideMenu()),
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

    Widget entry(String label, IconData icon, Dest d) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          selected: dest == d,
          selectedTileColor: scheme.primaryContainer,
          onTap: () {
            currentDest.value = d;
            if (!isWide(context)) Navigator.of(context).maybePop();
          },
        );

    Widget soon(String label, IconData icon, String step) => ListTile(
          leading: Icon(icon, color: Colors.grey),
          title: Text(label, style: const TextStyle(color: Colors.grey)),
          trailing: Text(step,
              style: const TextStyle(fontSize: 11, color: Colors.grey)),
          enabled: false,
        );

    return Material(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: scheme.primary,
            padding: EdgeInsets.fromLTRB(
                16, MediaQuery.paddingOf(context).top + 20, 16, 20),
            child: Row(children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white,
                child: Text(
                  store.settings.bizName.isEmpty
                      ? '?'
                      : store.settings.bizName[0].toUpperCase(),
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: scheme.primary),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  store.settings.bizName.toUpperCase(),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: () {
                currentDest.value = Dest.newBill;
                if (!isWide(context)) Navigator.of(context).maybePop();
              },
              icon: const Icon(Icons.add),
              label: const Text('New Bill'),
            ),
          ),
          entry('Dashboard', Icons.home_outlined, Dest.dashboard),
          soon('Reports', Icons.insert_chart_outlined, 'Step 4'),
          const Divider(),
          entry('Sale List', Icons.receipt_long_outlined, Dest.sales),
          soon('Purchase List', Icons.add_shopping_cart, 'Step 2'),
          soon('Estimate List', Icons.calculate_outlined, 'Step 2'),
          soon('Order List', Icons.shopping_cart_outlined, 'Step 2'),
          const Divider(),
          soon('Expense List', Icons.currency_rupee, 'Step 3'),
          soon('Money In List', Icons.download, 'Step 3'),
          soon('Money Out List', Icons.upload, 'Step 3'),
          const Divider(),
          entry('Item List', Icons.category_outlined, Dest.items),
          entry('Party List', Icons.person_outline, Dest.parties),
          soon('KOT List', Icons.print_outlined, 'Step 2'),
          const Divider(),
          entry('Settings', Icons.settings_outlined, Dest.settings),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

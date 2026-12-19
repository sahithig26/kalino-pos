import 'package:flutter/material.dart';

import '../data/store.dart';
import '../util/format.dart';
import 'billing_page.dart';
import 'shell.dart';

/// Table grid: free tables are plain, running orders show amount and time.
class TablesPage extends StatelessWidget {
  const TablesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final names = store.tableNames;
    final running = store.openTables.fold<int>(0, (s, t) => s + t.gross);

    return AppPage(
      title: 'Tables',
      actions: [
        IconButton(
          tooltip: 'Quick bill (takeaway)',
          icon: const Icon(Icons.flash_on),
          onPressed: () => currentDest.value = Dest.newBill,
        ),
      ],
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            Text('${store.openTables.length} running',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            Text('Running total ${money(running)}'),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('Tap a table to take its order. Change the number of tables in Settings.',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 150,
              mainAxisExtent: 110,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: names.length,
            itemBuilder: (context, i) {
              final name = names[i];
              final t = store.tableOrder(name);
              final busy = t != null && t.lines.isNotEmpty;
              final unsent = t?.unsent.isNotEmpty ?? false;
              final mins = t == null
                  ? 0
                  : DateTime.now()
                      .difference(DateTime.fromMillisecondsSinceEpoch(t.startedAt))
                      .inMinutes;
              return Material(
                color: busy ? scheme.primary : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => BillingPage(table: store.startTable(name)))),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(Icons.table_restaurant,
                              size: 18, color: busy ? Colors.white : Colors.grey),
                          const SizedBox(width: 6),
                          Text('Table $name',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: busy ? Colors.white : null)),
                        ]),
                        const Spacer(),
                        if (busy) ...[
                          Text(money(t!.gross),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold)),
                          Text(
                              '$mins min${unsent ? '  •  KOT pending' : ''}',
                              style: TextStyle(
                                  color: unsent ? Colors.amberAccent : Colors.white70,
                                  fontSize: 12)),
                        ] else
                          const Text('Free', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

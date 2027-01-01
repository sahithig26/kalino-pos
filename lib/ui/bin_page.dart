import 'package:flutter/material.dart';

import '../data/store.dart';
import '../util/format.dart';
import 'widgets.dart';

/// Deleted items, parties, payments and expenses, kept for 30 days.
class BinPage extends StatelessWidget {
  const BinPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final list = store.bin;
    return Scaffold(
      appBar: AppBar(title: const Text('Recycle Bin')),
      body: MaxWidth(
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Deleted bills, KOTs, items, parties, payments and expenses stay here for 30 days. '
              'Tap Restore to bring one back on every device. '
              'Cancelled bills stay in the Sale List; open one and tap "Undo cancel".',
              style: TextStyle(color: Colors.grey),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(Icons.delete_outline, 'Recycle Bin is empty')
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final e = list[i];
                      final daysLeft = 30 - DateTime.now().difference(e.dateTime).inDays;
                      return ListTile(
                        leading: const Icon(Icons.delete_outline),
                        title: Text(e.label),
                        subtitle: Text(
                            'Deleted by ${e.who.isEmpty ? 'an owner (name not recorded)' : e.who}\n'
                            '${fmtDateTime(e.dateTime)}'
                            '${e.who.isEmpty || e.by.isEmpty ? '' : '  •  ${e.by}'}'
                            '  •  ${daysLeft < 0 ? 0 : daysLeft} days left'),
                        trailing: store.canManage
                            ? TextButton(
                                onPressed: () async {
                                  await store.restoreFromBin(e);
                                  if (context.mounted) toast(context, 'Restored');
                                },
                                child: const Text('Restore'),
                              )
                            : null,
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

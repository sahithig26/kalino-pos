import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/print_service.dart';
import '../print/receipt.dart';
import '../util/format.dart';
import 'sales_page.dart';
import 'shell.dart';
import 'widgets.dart';

class KotsPage extends StatefulWidget {
  const KotsPage({super.key});
  @override
  State<KotsPage> createState() => _KotsPageState();
}

class _KotsPageState extends State<KotsPage> {
  Range _range = Range.today;
  DateTimeRange? _custom;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = spanFor(_range, custom: _custom);
    final list = store.kots.where((k) => span.has(k.dateTime)).toList();
    return AppPage(
      title: '12. Kot List',
      actions: [
        IconButton(
          tooltip: 'Kitchen screen (KOT mode)',
          icon: const Icon(Icons.soup_kitchen_outlined, size: 28),
          onPressed: () async {
            if (await confirm(context, 'Turn on KOT mode?',
                'This phone becomes the kitchen screen. Exit any time from its top bar.',
                yes: 'Turn on')) {
              await store.setFlag('kotMode', true);
            }
          },
        ),
      ],
      body: MaxWidth(
        child: Column(children: [
          RangeBar(
            value: _range,
            custom: _custom,
            onChanged: (r, c) => setState(() {
              _range = r;
              _custom = c;
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              Text('${list.length} KOTs', style: const TextStyle(color: Colors.grey)),
              const Spacer(),
              const Text('Sent on HOLD, SAVE or Back',
                  style: TextStyle(fontSize: 11, color: Colors.grey)),
            ]),
          ),
          const Divider(),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(Icons.print_outlined, 'No KOTs in this period')
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final k = list[i];
                      final count = k.lines.fold<int>(0, (s, l) => s + l.qty);
                      return ListTile(
                        leading: CircleAvatar(child: Text('${k.no}')),
                        title: Text(k.label),
                        subtitle: Text(
                            '${fmtDateTime(k.dateTime)}  •  $count items: ${k.lines.map((l) => '${l.qty}x ${l.name}').join(', ')}'
                            '${k.note.isEmpty ? '' : '  •  Note: ${k.note}'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                        trailing: store.isOwner
                            ? IconButton(
                                tooltip: 'Reprint',
                                icon: const Icon(Icons.print),
                                onPressed: () => PrintService.printKot(context, k, store.settings),
                              )
                            : null,
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => KotDetailPage(k))),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

class KotDetailPage extends StatelessWidget {
  final Kot kot;
  const KotDetailPage(this.kot, {super.key});
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final st = store.settings;
    return Scaffold(
      appBar: AppBar(title: Text('KOT #${kot.no}'), actions: [
        IconButton(
          tooltip: kot.starred ? 'Remove star' : 'Star for owner to check',
          icon: Icon(kot.starred ? Icons.star : Icons.star_border, color: Colors.amber),
          onPressed: () => store.setKotStar(kot, !kot.starred),
        ),
        if (store.isOwner)
          IconButton(
            tooltip: 'Delete KOT',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (await confirm(context, 'Delete KOT #${kot.no}?',
                  'Removed from the KOT list. Restore from the recycle bin within 30 days.',
                  yes: 'Delete')) {
                await store.deleteKot(kot);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ReceiptPreview(lines: kotLines(kot, st), paper: st.paper),
      ]),
      bottomNavigationBar: !store.isOwner
          ? null
          : SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: () => PrintService.printKot(context, kot, st),
            icon: const Icon(Icons.print),
            label: const Text('Reprint KOT'),
          ),
        ),
      ),
    );
  }
}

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
              const Text('KOTs are made from Tables, or with quick bills if turned on in Settings',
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
                            '${fmtDateTime(k.dateTime)}  •  $count items: ${k.lines.map((l) => '${l.qty}x ${l.name}').join(', ')}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          tooltip: 'Reprint',
                          icon: const Icon(Icons.print),
                          onPressed: () => PrintService.printKot(context, k, store.settings),
                        ),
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
    final st = StoreScope.of(context).settings;
    return Scaffold(
      appBar: AppBar(title: Text('KOT #${kot.no}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ReceiptPreview(lines: kotLines(kot, st), paper: st.paper),
      ]),
      bottomNavigationBar: SafeArea(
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

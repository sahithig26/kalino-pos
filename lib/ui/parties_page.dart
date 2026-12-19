import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'party_detail.dart';
import 'party_form.dart';
import 'shell.dart';
import 'widgets.dart';

class PartiesPage extends StatefulWidget {
  const PartiesPage({super.key});
  @override
  State<PartiesPage> createState() => _PartiesPageState();
}

class _PartiesPageState extends State<PartiesPage> {
  String _q = '';
  PartyType _type = PartyType.customer;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final q = _q.toLowerCase();
    final list = store.parties
        .where((p) =>
            p.type == _type &&
            (q.isEmpty || p.name.toLowerCase().contains(q) || p.phone.contains(q)))
        .toList();
    var receive = 0, pay = 0;
    for (final p in store.parties) {
      final b = store.partyBalance(p.id);
      if (b > 0) receive += b;
      if (b < 0) pay += -b;
    }

    return AppPage(
      title: '11. Party List',
      fab: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => PartyFormPage(initialType: _type))),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Add Party'),
      ),
      body: MaxWidth(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(children: [
              Expanded(
                  child: _Stat('To receive', money(receive), Colors.green.shade700)),
              const SizedBox(width: 8),
              Expanded(child: _Stat('To pay', money(pay), Colors.red.shade700)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<PartyType>(
              segments: const [
                ButtonSegment(value: PartyType.customer, label: Text('Customers')),
                ButtonSegment(value: PartyType.supplier, label: Text('Suppliers')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Search name or phone'),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(Icons.people_outline, 'No parties yet')
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88, top: 8),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final p = list[i];
                      final bal = store.partyBalance(p.id);
                      return ListTile(
                        leading: CircleAvatar(
                            child: Text(p.name.isEmpty ? '?' : p.name[0].toUpperCase())),
                        title: Text(p.name),
                        subtitle: p.phone.isEmpty ? null : Text(p.phone),
                        trailing: bal == 0
                            ? null
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(money(bal.abs()),
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: bal > 0
                                              ? Colors.green.shade700
                                              : Colors.red.shade700)),
                                  Text(bal > 0 ? 'to receive' : 'to pay',
                                      style: const TextStyle(fontSize: 11)),
                                ],
                              ),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => PartyDetailPage(p.id))),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _Stat(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 4),
            Text(value,
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold, color: color)),
          ]),
        ),
      );
}

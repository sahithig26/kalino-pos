import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import '../util/launch.dart';
import 'party_detail.dart';
import 'party_form.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// EZO "Party List": PARTIES / CATEGORIES tabs, filter, cards with
/// call · WhatsApp · favourite star and balance.
class PartiesPage extends StatefulWidget {
  const PartiesPage({super.key});
  @override
  State<PartiesPage> createState() => _PartiesPageState();
}

class _PartiesPageState extends State<PartiesPage> {
  int _tab = 0;
  String _filter = 'All';
  String _q = '';
  bool _searching = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cats = store.partyCategories;
    final q = _q.toLowerCase();
    final list = store.parties.where((p) {
      final f = switch (_filter) {
        'All' => true,
        'Customers' => p.type == PartyType.customer,
        'Suppliers' => p.type == PartyType.supplier,
        'Favourites' => p.favourite,
        'To receive' => store.partyBalance(p.id) > 0,
        'To pay' => store.partyBalance(p.id) < 0,
        _ => p.category == _filter,
      };
      return f && (q.isEmpty || p.name.toLowerCase().contains(q) || p.phone.contains(q));
    }).toList();

    return AppPage(
      title: _tab == 0 ? 'Party List' : 'Party Categories List',
      actions: [
        IconButton(
          icon: Icon(_searching ? Icons.close : Icons.search, size: 30),
          onPressed: () => setState(() {
            _searching = !_searching;
            if (!_searching) _q = '';
          }),
        ),
      ],
      body: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 110), children: [
          EzoTabs(
            labels: ['PARTIES (${store.parties.length})', 'CATEGORIES${_tab == 1 ? ' (${cats.length})' : ''}'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 12),
          if (_tab == 0) ...[
            if (_searching)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  autofocus: true,
                  decoration: ezoField('Search name or phone', suffix: const Icon(Icons.search)),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
            _FilterBox(
              value: _filter,
              options: ['All', 'Customers', 'Suppliers', 'Favourites', 'To receive', 'To pay', ...cats],
              onChanged: (v) => setState(() => _filter = v),
            ),
            const SizedBox(height: 14),
            if (list.isEmpty)
              const EmptyState(Icons.people_outline, 'No parties'),
            for (final p in list) PartyCard(party: p),
          ] else
            ...[
              for (final c in cats)
                CategoryRow(
                  name: c,
                  count: store.parties.where((p) => p.category == c).length,
                  onEdit: () async {
                    final n = await askText(context, 'Rename category', c);
                    if (n == null || n.trim().isEmpty) return;
                    for (final p in store.parties.where((p) => p.category == c).toList()) {
                      p.category = n.trim();
                      await store.saveParty(p);
                    }
                    final s = store.settings.copy()
                      ..partyCats = [for (final x in store.settings.partyCats) x == c ? n.trim() : x];
                    await store.saveSettings(s);
                  },
                  onDelete: store.canManage
                      ? () async {
                          if (!await confirm(context, 'Delete category?',
                              'Parties in "$c" will have no category.', yes: 'Delete')) return;
                          for (final p in store.parties.where((p) => p.category == c).toList()) {
                            p.category = '';
                            await store.saveParty(p);
                          }
                          final s = store.settings.copy()
                            ..partyCats = store.settings.partyCats.where((x) => x != c).toList();
                          await store.saveSettings(s);
                        }
                      : null,
                ),
              if (cats.isEmpty) const EmptyState(Icons.folder_outlined, 'No party categories yet'),
            ],
        ]),
        Positioned(
          right: 16,
          bottom: 16,
          child: _tab == 0
              ? EzoPill('NEW PARTY',
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const PartyFormPage())))
              : EzoPill('NEW PARTY CATEGORY', onTap: () async {
                  final n = await askText(context, 'New party category', '');
                  if (n != null) await store.addPartyCategory(n);
                }),
        ),
      ]),
    );
  }
}

class _FilterBox extends StatelessWidget {
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  const _FilterBox({required this.value, required this.options, required this.onChanged});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Ezo.purple.withValues(alpha: .25), width: 1.5),
          borderRadius: BorderRadius.circular(4),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: options.contains(value) ? value : options.first,
            isExpanded: true,
            icon: const Icon(Icons.arrow_drop_down, size: 30),
            style: const TextStyle(fontSize: 15, color: Colors.black54, letterSpacing: .5),
            items: [
              for (final o in options)
                DropdownMenuItem(value: o, child: Text(o == 'All' ? 'FILTER' : o.toUpperCase())),
            ],
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      );
}

/// Shared "FILTER" dropdown (also used by Item List).
class EzoFilterBox extends _FilterBox {
  const EzoFilterBox({required super.value, required super.options, required super.onChanged});
}

/// One party, EZO card style.
class PartyCard extends StatelessWidget {
  final Party party;
  const PartyCard({super.key, required this.party});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final p = party;
    final bal = store.partyBalance(p.id);
    final balText = '₹ ${bal > 0 ? '-' : ''}${money(bal.abs(), symbol: false).replaceAll('.00', '')}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
            side: const BorderSide(color: Colors.black38), borderRadius: BorderRadius.circular(6)),
        child: InkWell(
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => PartyDetailPage(p.id))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name.toUpperCase(),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(p.phone.isEmpty ? 'Phone Unavailable' : p.phone,
                      style: const TextStyle(fontSize: 15, color: Colors.black54)),
                  const SizedBox(height: 2),
                  Text(
                      'Type: ${p.type == PartyType.customer ? 'CUSTOMER' : 'SUPPLIER'}'
                      '${p.category.isEmpty ? '' : '  •  ${p.category.toUpperCase()}'}',
                      style: const TextStyle(fontSize: 15, color: Colors.black54)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  _icon(Icons.call_outlined, const Color(0xFFF5A623), () {
                    if (p.phone.isEmpty) {
                      toast(context, 'No phone number');
                    } else {
                      callPhone(p.phone);
                    }
                  }),
                  _icon(Icons.chat_outlined, const Color(0xFF128C3E), () {
                    if (p.phone.isEmpty) {
                      toast(context, 'No phone number');
                    } else {
                      openWhatsApp(p.phone, 'Hello ${p.name}, ');
                    }
                  }),
                  _icon(p.favourite ? Icons.star : Icons.star_border, const Color(0xFFF5B800), () {
                    p.favourite = !p.favourite;
                    store.saveParty(p);
                  }),
                ]),
                const SizedBox(height: 6),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(balText,
                      style: TextStyle(
                          fontSize: 16,
                          color: bal > 0
                              ? Colors.red
                              : bal < 0
                                  ? Ezo.green
                                  : Ezo.green)),
                  const SizedBox(width: 6),
                  const Icon(Icons.done_all, size: 20, color: Ezo.green),
                ]),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _icon(IconData i, Color c, VoidCallback onTap) => InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(8), child: Icon(i, color: c, size: 28)),
      );
}

/// Category row with edit / delete / done icons (Item and Party categories).
class CategoryRow extends StatelessWidget {
  final String name;
  final int count;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  const CategoryRow({super.key, required this.name, required this.count, this.onEdit, this.onDelete});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(20, 6, 10, 6),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Colors.black38),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(children: [
          Expanded(child: Text('$name ($count)', style: const TextStyle(fontSize: 19))),
          if (onEdit != null)
            IconButton(icon: const Icon(Icons.edit, size: 28), onPressed: onEdit),
          if (onDelete != null)
            IconButton(
                icon: const Icon(Icons.delete_outline, size: 28, color: Colors.red),
                onPressed: onDelete),
          const Icon(Icons.done_all, color: Ezo.green, size: 26),
        ]),
      );
}

Future<String?> askText(BuildContext context, String title, String initial) async {
  final c = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
          controller: c, autofocus: true, textCapitalization: TextCapitalization.words),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save')),
      ],
    ),
  );
  c.dispose();
  return r;
}

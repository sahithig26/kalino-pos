import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// EZO "New Party": CUSTOMER / SUPPLIER + Table tick, name, phone,
/// category, billing address, "GST AND OTHER (OPTIONAL)", SAVE.
class PartyFormPage extends StatefulWidget {
  final Party? party;
  final PartyType initialType;
  const PartyFormPage({super.key, this.party, this.initialType = PartyType.customer});
  @override
  State<PartyFormPage> createState() => _PartyFormPageState();
}

class _PartyFormPageState extends State<PartyFormPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.party?.name ?? '');
  late final _phone = TextEditingController(text: widget.party?.phone ?? '');
  late final _gstin = TextEditingController(text: widget.party?.gstin ?? '');
  late final _address = TextEditingController(text: widget.party?.address ?? '');
  late final _opening = TextEditingController(
      text: widget.party == null || widget.party!.opening == 0
          ? ''
          : paiseToInput(widget.party!.opening.abs()));
  late PartyType _type = widget.party?.type ?? widget.initialType;
  late bool _toReceive = (widget.party?.opening ?? 0) >= 0;
  late String _category = widget.party?.category ?? '';
  late bool _fav = widget.party?.favourite ?? false;
  late bool _table = (widget.party?.category ?? '') == 'Tables';
  late bool _online = widget.party?.online ?? false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _gstin, _address, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final store = StoreScope.read(context);
    final amt = parsePaise(_opening.text) ?? 0;
    final p = Party(
      id: widget.party?.id ?? newId(),
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      type: _type,
      opening: _toReceive ? amt : -amt,
      gstin: _gstin.text.trim().toUpperCase(),
      address: _address.text.trim(),
      category: _table ? 'Tables' : _category,
      favourite: _fav || _table,
      online: _online && _type == PartyType.customer,
    );
    await store.saveParty(p);
    if (mounted) Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final editing = widget.party != null;
    final cats = {...store.partyCategories, if (_category.isNotEmpty) _category}.toList();
    return Scaffold(
      backgroundColor: Ezo.bg,
      appBar: EzoBar(
        title: editing ? 'Edit Party' : 'New Party',
        actions: [
          if (editing && store.canManage)
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 28),
              onPressed: () async {
                if (await confirm(context, 'Delete party?', 'Old bills keep the name.',
                    yes: 'Delete')) {
                  await store.deleteParty(widget.party!.id);
                  if (mounted) Navigator.of(context).pop();
                }
              },
            ),
        ],
      ),
      body: Stack(children: [
        MaxWidth(
          width: 600,
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.fromLTRB(28, 36, 28, 120), children: [
              Row(children: [
                Expanded(
                  child: EzoTabs(
                    labels: const ['CUSTOMER', 'SUPPLIER'],
                    index: _type == PartyType.customer ? 0 : 1,
                    onChanged: (i) =>
                        setState(() => _type = i == 0 ? PartyType.customer : PartyType.supplier),
                  ),
                ),
                const SizedBox(width: 8),
                Checkbox(
                  value: _table,
                  activeColor: Ezo.purple,
                  onChanged: (v) => setState(() => _table = v ?? false),
                ),
                const Text('Table', style: TextStyle(fontSize: 19)),
              ]),
              const SizedBox(height: 22),
              TextFormField(
                controller: _name,
                autofocus: !editing,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(fontSize: 19),
                decoration: ezoField('Customer/Supplier Name'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a name' : null,
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                style: const TextStyle(fontSize: 19),
                decoration: ezoField('Phone Number'),
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                key: ValueKey('cat$_category${cats.length}'),
                initialValue: _category.isEmpty ? null : _category,
                isExpanded: true,
                hint: const Text('Select Party Category',
                    style: TextStyle(fontSize: 19, color: Colors.black45)),
                decoration: ezoField(''),
                items: [
                  for (final c in cats) DropdownMenuItem(value: c, child: Text(c)),
                  const DropdownMenuItem(value: '__new', child: Text('+ New category')),
                  if (_category.isNotEmpty)
                    const DropdownMenuItem(value: '', child: Text('No category')),
                ],
                onChanged: (v) async {
                  if (v == '__new') {
                    final n = await _ask(context);
                    if (n != null && n.isNotEmpty) {
                      await store.addPartyCategory(n);
                      setState(() => _category = n);
                    } else {
                      setState(() {});
                    }
                  } else {
                    setState(() => _category = v ?? '');
                  }
                },
              ),
              if (_type == PartyType.customer) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _online,
                  activeColor: Ezo.purple,
                  title: const Text('Online order app (Swiggy, Zomato…)'),
                  subtitle: const Text(
                      'Bills are counted in sales but not added to counter cash/UPI. '
                      'The app\'s pending amount shows as their balance.'),
                  onChanged: (v) => setState(() => _online = v ?? false),
                ),
              ],
              const SizedBox(height: 18),
              TextFormField(
                controller: _address,
                minLines: 3,
                maxLines: 4,
                style: const TextStyle(fontSize: 19),
                decoration: ezoField('Billing Address'),
              ),
              const SizedBox(height: 22),
              EzoExpand(
                label: 'GST AND OTHER (OPTIONAL)',
                initiallyOpen: editing && (widget.party!.gstin.isNotEmpty || widget.party!.opening != 0),
                children: [
                  TextFormField(
                    controller: _gstin,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontSize: 19),
                    decoration: ezoField('GSTIN'),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _opening,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontSize: 19),
                    decoration: ezoField('Opening Balance (₹)'),
                    validator: (v) => parsePaise(v ?? '') == null ? 'Enter a number' : null,
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    ChoiceChip(
                      label: const Text('To receive'),
                      selected: _toReceive,
                      onSelected: (_) => setState(() => _toReceive = true),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('To pay'),
                      selected: !_toReceive,
                      onSelected: (_) => setState(() => _toReceive = false),
                    ),
                  ]),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _fav,
                    activeColor: Ezo.purple,
                    title: const Text('Favourite party (shown first)'),
                    onChanged: (v) => setState(() => _fav = v ?? false),
                  ),
                ],
              ),
            ]),
          ),
        ),
        Positioned(right: 20, bottom: 24, child: EzoPill('SAVE', onTap: _save)),
      ]),
    );
  }

  Future<String?> _ask(BuildContext context) async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('New party category'),
        content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.words),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    c.dispose();
    return r;
  }
}

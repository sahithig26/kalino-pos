import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'widgets.dart';

/// Add or edit a customer / supplier. Returns the saved [Party].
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
    );
    await store.saveParty(p);
    if (mounted) Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.party != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit Party' : 'Add Party'),
        actions: [
          if (editing && StoreScope.of(context).canManage)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final store = StoreScope.read(context);
                if (await confirm(context, 'Delete party?',
                    'Old bills keep the name.', yes: 'Delete')) {
                  await store.deleteParty(widget.party!.id);
                  if (mounted) Navigator.of(context).pop();
                }
              },
            ),
        ],
      ),
      body: MaxWidth(
        width: 560,
        child: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            SegmentedButton<PartyType>(
              segments: const [
                ButtonSegment(value: PartyType.customer, label: Text('Customer')),
                ButtonSegment(value: PartyType.supplier, label: Text('Supplier')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              autofocus: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name *'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _opening,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Opening balance (₹)'),
              validator: (v) => parsePaise(v ?? '') == null ? 'Enter a number' : null,
            ),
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
            const SizedBox(height: 12),
            TextFormField(
              controller: _gstin,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'GSTIN (optional)'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Address (optional)'),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _save,
              child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12), child: Text('Save')),
            ),
          ]),
        ),
      ),
    );
  }
}

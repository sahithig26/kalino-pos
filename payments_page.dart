import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import '../util/launch.dart';
import 'shell.dart';
import 'widgets.dart';

/// Money In (payments received) / Money Out (payments made).
class PaymentsPage extends StatefulWidget {
  final PayDir dir;
  const PaymentsPage({super.key, required this.dir});
  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  Range _range = Range.month;
  DateTimeRange? _custom;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = spanFor(_range, custom: _custom);
    final list = store.paymentsOf(widget.dir).where((p) => span.has(p.dateTime)).toList();
    final total = list.fold<int>(0, (s, p) => s + p.amount);
    final isIn = widget.dir == PayDir.moneyIn;

    return AppPage(
      title: isIn ? '8. Money In List' : '9. Money Out List',
      fab: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => PaymentFormPage(dir: widget.dir))),
        icon: Icon(isIn ? Icons.download : Icons.upload),
        label: Text(isIn ? 'Receive Payment' : 'Make Payment'),
      ),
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
              Text('${list.length} payments', style: const TextStyle(color: Colors.grey)),
              const Spacer(),
              Text(money(total),
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isIn ? Colors.green.shade700 : Colors.red.shade700)),
            ]),
          ),
          const Divider(),
          Expanded(
            child: list.isEmpty
                ? EmptyState(isIn ? Icons.download : Icons.upload,
                    isIn ? 'No payments received in this period' : 'No payments made in this period')
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final p = list[i];
                      return ListTile(
                        leading: CircleAvatar(
                            child: Text(p.partyName.isEmpty ? '?' : p.partyName[0].toUpperCase())),
                        title: Text(p.partyName.isEmpty ? 'No party' : p.partyName),
                        subtitle: Text(
                            '#${p.no}  •  ${fmtDateTime(p.dateTime)}  •  ${p.mode.label}${p.note.isEmpty ? '' : '  •  ${p.note}'}'),
                        trailing: Text(money(p.amount),
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        onTap: () => _actions(p),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }

  Future<void> _actions(Payment p) async {
    final store = StoreScope.read(context);
    final party = store.partyById(p.partyId);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.chat),
            title: const Text('Send receipt on WhatsApp'),
            onTap: () => Navigator.pop(c, 'wa'),
          ),
          if (store.canManage)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete payment'),
              onTap: () => Navigator.pop(c, 'del'),
            ),
        ]),
      ),
    );
    if (!mounted) return;
    if (choice == 'wa') {
      final st = store.settings;
      final bal = party == null ? null : store.partyBalance(party.id);
      final msg = StringBuffer()
        ..writeln(st.bizName)
        ..writeln(p.dir == PayDir.moneyIn
            ? 'Payment received: ${money(p.amount)} (${p.mode.label})'
            : 'Payment made: ${money(p.amount)} (${p.mode.label})')
        ..writeln('Date: ${fmtDate(p.dateTime)}');
      if (bal != null) {
        msg.writeln(bal > 0
            ? 'Balance due: ${money(bal)}'
            : bal < 0
                ? 'Advance / payable: ${money(-bal)}'
                : 'No balance due. Thank you!');
      }
      await openWhatsApp(party?.phone ?? '', msg.toString());
    } else if (choice == 'del' &&
        await confirm(context, 'Delete payment?',
            '${money(p.amount)} ${p.partyName.isEmpty ? '' : 'for ${p.partyName}'}',
            yes: 'Delete')) {
      await store.deletePayment(p);
    }
  }
}

class PaymentFormPage extends StatefulWidget {
  final PayDir dir;
  final Party? party;
  const PaymentFormPage({super.key, required this.dir, this.party});
  @override
  State<PaymentFormPage> createState() => _PaymentFormPageState();
}

class _PaymentFormPageState extends State<PaymentFormPage> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late String? _partyId = widget.party?.id;
  PayMode _mode = PayMode.cash;
  DateTime _date = DateTime.now();

  bool get isIn => widget.dir == PayDir.moneyIn;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (await strictSyncBlocks(context)) return;
    if (!mounted) return;
    await StoreScope.read(context).addPayment(
      dir: widget.dir,
      partyId: _partyId,
      amount: parsePaise(_amount.text) ?? 0,
      mode: _mode,
      note: _note.text.trim(),
      date: _date,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final bal = _partyId == null ? null : store.partyBalance(_partyId!);
    return Scaffold(
      appBar: AppBar(title: Text(isIn ? 'Receive Payment' : 'Make Payment')),
      body: MaxWidth(
        width: 560,
        child: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            DropdownButton<String?>(
              isExpanded: true,
              value: store.parties.any((p) => p.id == _partyId) ? _partyId : null,
              hint: Text(isIn ? 'Received from (customer)' : 'Paid to (supplier)'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('No party')),
                for (final p in store.parties)
                  DropdownMenuItem<String?>(
                      value: p.id,
                      child: Text(
                          '${p.name}  (${p.type == PartyType.customer ? 'customer' : 'supplier'})')),
              ],
              onChanged: (v) => setState(() => _partyId = v),
            ),
            if (bal != null && bal != 0)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Row(children: [
                  Text(bal > 0 ? 'They owe you ${money(bal)}' : 'You owe them ${money(-bal)}',
                      style: TextStyle(
                          color: bal > 0 ? Colors.green.shade700 : Colors.red.shade700)),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() => _amount.text = paiseToInput(bal.abs())),
                    child: const Text('Use full amount'),
                  ),
                ]),
              ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (₹) *'),
              validator: (v) {
                final p = parsePaise(v ?? '');
                return p == null || p <= 0 ? 'Enter the amount' : null;
              },
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final m in [PayMode.cash, PayMode.upi, PayMode.card, PayMode.cheque])
                ChoiceChip(
                  label: Text(m.label),
                  selected: _mode == m,
                  onSelected: (_) => setState(() => _mode = m),
                ),
            ]),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today),
              title: Text('Date: ${fmtDate(_date)}'),
              trailing: TextButton(
                onPressed: () async {
                  final d = await pickDate(context, _date);
                  if (d != null) setState(() => _date = d);
                },
                child: const Text('Change'),
              ),
            ),
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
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

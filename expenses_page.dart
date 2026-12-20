import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'shell.dart';
import 'widgets.dart';

class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key});
  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  Range _range = Range.month;
  DateTimeRange? _custom;
  String? _cat;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final span = spanFor(_range, custom: _custom);
    final inSpan = store.expenses.where((e) => span.has(e.dateTime)).toList();
    final list = inSpan.where((e) => _cat == null || e.category == _cat).toList();
    final total = list.fold<int>(0, (s, e) => s + e.amount);
    final byCat = <String, int>{};
    for (final e in inSpan) {
      byCat[e.category] = (byCat[e.category] ?? 0) + e.amount;
    }
    final cats = byCat.keys.toList()..sort((a, b) => byCat[b]!.compareTo(byCat[a]!));

    return AppPage(
      title: '7. Expense List',
      fab: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ExpenseFormPage())),
        icon: const Icon(Icons.add),
        label: const Text('Add Expense'),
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
          if (cats.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: ChoiceChip(
                      label: const Text('All'),
                      selected: _cat == null,
                      onSelected: (_) => setState(() => _cat = null),
                    ),
                  ),
                  for (final c in cats)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: ChoiceChip(
                        label: Text('$c  ${money(byCat[c]!, symbol: false)}'),
                        selected: _cat == c,
                        onSelected: (_) => setState(() => _cat = c),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              Text('${list.length} expenses', style: const TextStyle(color: Colors.grey)),
              const Spacer(),
              Text(money(total),
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold, color: Colors.red.shade700)),
            ]),
          ),
          const Divider(),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(Icons.currency_rupee, 'No expenses in this period')
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final e = list[i];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.currency_rupee, size: 18)),
                        title: Text(e.category),
                        subtitle: Text(
                            '${fmtDateTime(e.dateTime)}  •  ${e.mode.label}${e.note.isEmpty ? '' : '  •  ${e.note}'}'),
                        trailing: Text(money(e.amount),
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        onLongPress: () => _delete(e),
                        onTap: () => _delete(e),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }

  Future<void> _delete(Expense e) async {
    if (await confirm(context, 'Delete expense?',
        '${e.category}  ${money(e.amount)}  on ${fmtDate(e.dateTime)}',
        yes: 'Delete')) {
      if (!mounted) return;
      await StoreScope.read(context).deleteExpense(e);
    }
  }
}

class ExpenseFormPage extends StatefulWidget {
  const ExpenseFormPage({super.key});
  @override
  State<ExpenseFormPage> createState() => _ExpenseFormPageState();
}

class _ExpenseFormPageState extends State<ExpenseFormPage> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _cat = TextEditingController();
  PayMode _mode = PayMode.cash;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _cat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final store = StoreScope.read(context);
    if (await strictSyncBlocks(context)) return;
    await store.addExpense(
      category: _cat.text.trim(),
      amount: parsePaise(_amount.text) ?? 0,
      mode: _mode == PayMode.credit ? PayMode.cash : _mode,
      note: _note.text.trim(),
      date: _date,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Add Expense')),
      body: MaxWidth(
        width: 560,
        child: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (₹) *'),
              validator: (v) {
                final p = parsePaise(v ?? '');
                return p == null || p <= 0 ? 'Enter the amount' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cat,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Category *'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Pick or type a category' : null,
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final c in store.expenseCats)
                ChoiceChip(
                  label: Text(c),
                  selected: _cat.text == c,
                  onSelected: (_) => setState(() => _cat.text = c),
                ),
            ]),
            const SizedBox(height: 12),
            const Text('Paid by', style: TextStyle(color: Colors.grey)),
            Wrap(spacing: 8, children: [
              for (final m in [PayMode.cash, PayMode.upi, PayMode.card, PayMode.cheque])
                ChoiceChip(
                  label: Text(m.label),
                  selected: _mode == m,
                  onSelected: (_) => setState(() => _mode = m),
                ),
            ]),
            const SizedBox(height: 12),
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

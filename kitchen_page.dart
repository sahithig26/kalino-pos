import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/format.dart';
import '../util/sounds.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// KOTs for one table / parcel shown as a single paper slip.
class KotSlip {
  final String label;
  final List<Kot> kots; // oldest first
  KotSlip(this.label, this.kots);
  DateTime get first => kots.first.dateTime;
  DateTime get doneAt => DateTime.fromMillisecondsSinceEpoch(kots.last.doneAt);
}

/// Slip header: the party / table name in capitals (TABLE 1, PARCEL 1).
String slipTitle(String label) => label.toUpperCase();

String slipStamp(DateTime d) =>
    '${two(d.day)}/${two(d.month)}/${d.year}, ${d.hour % 12 == 0 ? 12 : d.hour % 12}:${two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';

/// Kitchen screen (KOT mode): white slips that update live,
/// one per table, with DONE / Undo and a 3 second bell for new orders.
class KitchenPage extends StatefulWidget {
  /// true when opened from the bottom KOT tab (not the kitchen-only KOT mode).
  final bool tab;
  const KitchenPage({super.key, this.tab = false});
  @override
  State<KitchenPage> createState() => _KitchenPageState();
}

class _KitchenPageState extends State<KitchenPage> {
  int _tab = 0;
  final _seen = <String>{};
  AppStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = StoreScope.read(context)..addListener(_check);
      _seen.addAll(_pending(_store!).map((k) => k.id));
    }
  }

  @override
  void dispose() {
    _store?.removeListener(_check);
    super.dispose();
  }

  /// Not done, from the last 24 hours (older ones are forgotten).
  static List<Kot> _pending(AppStore s) {
    final since = DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
    return s.kots.where((k) => !k.done && k.date >= since).toList();
  }

  void _check() {
    final ids = _pending(_store!).map((k) => k.id).toSet();
    if (ids.difference(_seen).isEmpty) return;
    _seen.addAll(ids);
    Sounds.kotBell(); // 3 seconds
    HapticFeedback.heavyImpact();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    // Pending slips: group not-done KOTs by table/label, oldest first.
    final groups = <String, List<Kot>>{};
    for (final k in _pending(store).reversed) {
      groups.putIfAbsent(k.label, () => []).add(k);
    }
    final pending = [for (final e in groups.entries) KotSlip(e.key, e.value)]
      ..sort((a, b) => a.first.compareTo(b.first));

    // Done today: grouped by label + the moment DONE was tapped.
    final today = startOfDay(DateTime.now()).millisecondsSinceEpoch;
    final doneGroups = <String, List<Kot>>{};
    for (final k in store.kots.where((k) => k.done && k.doneAt >= today).toList().reversed) {
      doneGroups.putIfAbsent('${k.label}|${k.doneAt}', () => []).add(k);
    }
    final done = [for (final e in doneGroups.entries) KotSlip(e.value.first.label, e.value)]
      ..sort((a, b) => b.kots.last.doneAt.compareTo(a.kots.last.doneAt));

    final list = _tab == 0 ? pending : done;
    return Scaffold(
      backgroundColor: const Color(0xFFE9E9EF),
      appBar: EzoBar(
        title: widget.tab ? 'KOT' : 'Kitchen (KOT mode)',
        onBack: widget.tab ? () => goBack() : null,
        actions: [
          if (widget.tab)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.fullscreen),
              label: const Text('KOT mode'),
              onPressed: () async {
                if (await confirm(context, 'Turn on KOT mode?',
                    'This phone becomes the kitchen screen only. Exit any time from its top bar.',
                    yes: 'Turn on')) {
                  await store.setFlag('kotMode', true);
                }
              },
            )
          else
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.logout),
            label: const Text('Exit'),
            onPressed: () async {
              if (await confirm(context, 'Leave KOT mode?',
                  'This phone will open the normal app again.', yes: 'Leave')) {
                await store.setFlag('kotMode', false);
              }
            },
          ),
        ],
      ),
      body: Column(children: [
        const SyncStrip(),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: EzoTabs(
            labels: ['PENDING (${pending.length})', 'DONE TODAY (${done.length})'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? EmptyState(Icons.soup_kitchen_outlined,
                  _tab == 0 ? 'No pending orders. New KOTs appear here.' : 'Nothing done yet today')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 30),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final s = list[i];
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: _SlipCard(
                          number: i + 1,
                          slip: s,
                          done: _tab == 1,
                          onDone: () async {
                            for (final k in s.kots) {
                              await store.setKotDone(k, true);
                            }
                          },
                          onUndo: () async {
                            for (final k in s.kots) {
                              await store.setKotDone(k, false);
                            }
                          },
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

class _SlipCard extends StatelessWidget {
  final int number;
  final KotSlip slip;
  final bool done;
  final VoidCallback onDone;
  final VoidCallback onUndo;
  const _SlipCard(
      {required this.number,
      required this.slip,
      required this.done,
      required this.onDone,
      required this.onUndo});

  @override
  Widget build(BuildContext context) {
    const item = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87);
    final rounds = slip.kots;
    final mins = DateTime.now().difference(slip.first).inMinutes;
    return Material(
      color: Colors.white,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: done ? Colors.grey : Ezo.purple,
              child: Text('$number',
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(slipTitle(slip.label),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            ),
          ]),
          Text(slipStamp(slip.first), style: const TextStyle(fontSize: 12, color: Colors.black54)),
          if (!done)
            Text(mins < 1 ? 'just now' : '$mins min ago',
                style: TextStyle(
                    fontSize: 12,
                    color: mins >= 20 ? Colors.red : Colors.black45,
                    fontWeight: mins >= 20 ? FontWeight.w700 : FontWeight.normal)),
          const Divider(height: 14),
          for (var r = 0; r < rounds.length; r++) ...[
            if (r > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Text('+ ADDED ${fmtTime(rounds[r].dateTime)}',
                    style: const TextStyle(
                        fontSize: 12, color: Colors.red, fontWeight: FontWeight.w800)),
              ),
            for (final l in rounds[r].lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('${l.name.toUpperCase()} X ${l.qty}',
                    style: r > 0 && !done ? item.copyWith(color: Colors.red.shade800) : item),
              ),
            if (rounds[r].note.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                color: const Color(0xFFFFF3CD),
                child: Text('NOTE: ${rounds[r].note.toUpperCase()}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: done
                ? OutlinedButton.icon(
                    icon: const Icon(Icons.undo, size: 18),
                    label: Text('UNDO  (done ${fmtTime(slip.doneAt)})'),
                    onPressed: onUndo,
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Ezo.green),
                    icon: const Icon(Icons.check),
                    label: const Text('DONE'),
                    onPressed: onDone,
                  ),
          ),
        ]),
      ),
    );
  }
}

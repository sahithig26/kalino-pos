import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/launch.dart';
import 'widgets.dart';

/// Festival wishes and offers sent to customers on WhatsApp (free).
/// WhatsApp opens once per customer; tap Send, then come back for the next.
class GreetingsPage extends StatefulWidget {
  const GreetingsPage({super.key});
  @override
  State<GreetingsPage> createState() => _GreetingsPageState();
}

class _GreetingsPageState extends State<GreetingsPage> {
  final _msg = TextEditingController();
  final Set<String> _sent = {};
  String _q = '';

  List<(String, String)> _templates(String biz) => [
        ('Festival', 'Happy festival wishes from all of us at $biz! 🎉\nCelebrate with our special biryani. Order now!'),
        ('New item', 'New at $biz: try our latest special on the menu today! 😋'),
        ('Offer', '$biz special offer: get a free soft drink with every family-pack biryani this week!'),
        ('Thank you', 'Thank you for visiting $biz! We hope you enjoyed your meal. See you again soon 🙏'),
        ('Weekend', 'Weekend plans? Biryani from $biz! Dine-in, takeaway and delivery available.'),
      ];

  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_init) {
      _init = true;
      _msg.text = _templates(StoreScope.read(context).settings.bizName).first.$2;
    }
  }

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final biz = store.settings.bizName;
    final q = _q.toLowerCase();
    final customers = store.parties
        .where((p) =>
            p.type == PartyType.customer &&
            p.phone.trim().isNotEmpty &&
            (q.isEmpty || p.name.toLowerCase().contains(q) || p.phone.contains(q)))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Greetings')),
      body: MaxWidth(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          const Text('Message', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final t in _templates(biz))
              ActionChip(label: Text(t.$1), onPressed: () => setState(() => _msg.text = t.$2)),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _msg,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(hintText: 'Type your message'),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Text('Customers with phone (${customers.length})',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const Spacer(),
            Text('${_sent.length} sent', style: const TextStyle(color: Colors.grey)),
          ]),
          const SizedBox(height: 6),
          TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'Search name or phone'),
            onChanged: (v) => setState(() => _q = v),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Tap Send: WhatsApp opens with the message ready. Press send in WhatsApp, '
              'come back, and tap the next customer.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          if (customers.isEmpty)
            const EmptyState(Icons.people_outline,
                'No customers with a phone number yet. Add phone numbers in Party List.'),
          for (final p in customers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text(p.name.isEmpty ? '?' : p.name[0].toUpperCase())),
              title: Text(p.name),
              subtitle: Text(p.phone),
              trailing: _sent.contains(p.id)
                  ? const Chip(label: Text('Sent ✓'))
                  : FilledButton.tonalIcon(
                      onPressed: () async {
                        final text = _msg.text.trim();
                        if (text.isEmpty) {
                          toast(context, 'Type a message first');
                          return;
                        }
                        final ok = await openWhatsApp(p.phone, 'Hi ${p.name},\n$text');
                        if (ok) setState(() => _sent.add(p.id));
                      },
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text('Send'),
                    ),
            ),
          const SizedBox(height: 40),
        ]),
      ),
    );
  }
}

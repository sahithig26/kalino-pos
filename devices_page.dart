import 'package:flutter/material.dart';

import '../cloud/cloud_sync.dart';
import '../data/store.dart';
import '../util/format.dart';
import 'widgets.dart';

/// Phones, tablets and browsers signed in to this restaurant.
class DevicesPage extends StatelessWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cloud = cloudSync;
    return Scaffold(
      appBar: AppBar(title: const Text('Active Devices')),
      body: MaxWidth(
        child: cloud == null || !cloud.connected
            ? const EmptyState(Icons.devices,
                'Sign in to cloud sync (Settings → Cloud sync) to see your devices.')
            : StreamBuilder<List<DeviceInfo>>(
                stream: cloud.devices(),
                builder: (context, snap) {
                  if (snap.hasError) return Center(child: Text('Could not load: ${snap.error}'));
                  final list = snap.data ?? const <DeviceInfo>[];
                  if (list.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return ListView(padding: const EdgeInsets.all(12), children: [
                    const Text(
                      'A device shows "Online" if the app was open in the last 10 minutes.',
                      style: TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 8),
                    for (final d in list) _tile(context, cloud, d, d.id == store.deviceId, store.isOwner),
                  ]);
                },
              ),
      ),
    );
  }

  Widget _tile(BuildContext context, CloudSync cloud, DeviceInfo d, bool me, bool owner) {
    final mins = DateTime.now().difference(d.lastSeen).inMinutes;
    final online = mins < 10;
    final ago = mins < 1
        ? 'just now'
        : mins < 60
            ? '$mins min ago'
            : fmtDateTime(d.lastSeen);
    final icon = d.platform.toLowerCase().contains('web')
        ? Icons.computer
        : d.platform.toLowerCase().contains('ios')
            ? Icons.phone_iphone
            : Icons.phone_android;
    return Card(
      child: ListTile(
        leading: Icon(icon, size: 32),
        title: Text([
          if (d.label.isNotEmpty) d.label,
          d.platform,
          if (me) '(this device)',
        ].join('  •  ')),
        subtitle: Text('${d.email}  •  ${roleLabel(d.role)}\nLast seen $ago'),
        isThreeLine: true,
        trailing: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(online ? 'Online' : 'Offline',
              style: TextStyle(color: online ? Colors.green : Colors.grey, fontSize: 12)),
          if (owner && !me)
            InkWell(
              onTap: () async {
                if (await confirm(context, 'Remove this device?',
                    'It frees its place in the list. If it is still in use it will show up again.',
                    yes: 'Remove')) {
                  await cloud.removeDevice(d.id);
                }
              },
              child: const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Remove', style: TextStyle(color: Colors.red, fontSize: 12)),
              ),
            ),
        ]),
      ),
    );
  }
}

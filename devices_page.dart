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
                    for (final d in list) _tile(d, d.id == store.deviceId),
                  ]);
                },
              ),
      ),
    );
  }

  Widget _tile(DeviceInfo d, bool me) {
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
        trailing: Chip(
          label: Text(online ? 'Online' : 'Offline'),
          backgroundColor: online ? Colors.green.shade100 : null,
        ),
      ),
    );
  }
}

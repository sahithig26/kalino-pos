import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../cloud/cloud_sync.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../print/bt_printer.dart';
import '../print/print_service.dart';
import '../util/file_save.dart';
import '../util/backup.dart';
import 'bin_page.dart';
import 'cloud_page.dart';
import '../util/format.dart';
import 'shell.dart';
import 'star_page.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Settings _s;
  late final TextEditingController _name, _address, _phone, _gstin, _footer, _prefix, _upi,
      _tables, _help;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _s = StoreScope.read(context).settings.copy(); // editable copy
    _name = TextEditingController(text: _s.bizName);
    _address = TextEditingController(text: _s.address);
    _phone = TextEditingController(text: _s.phone);
    _gstin = TextEditingController(text: _s.gstin);
    _footer = TextEditingController(text: _s.footer);
    _prefix = TextEditingController(text: _s.billPrefix);
    _upi = TextEditingController(text: _s.upiId);
    _tables = TextEditingController(text: '${_s.tables}');
    _help = TextEditingController(text: _s.helpPhone);
  }

  @override
  void dispose() {
    for (final c in [_name, _address, _phone, _gstin, _footer, _prefix, _upi, _tables, _help]) {
      c.dispose();
    }
    super.dispose();
  }

  Settings _collect() {
    final t = int.tryParse(_tables.text.trim()) ?? _s.tables;
    return _s
      ..bizName = _name.text.trim().isEmpty ? 'My Restaurant' : _name.text.trim()
      ..address = _address.text.trim()
      ..phone = _phone.text.trim()
      ..gstin = _gstin.text.trim().toUpperCase()
      ..footer = _footer.text.trim()
      ..billPrefix = _prefix.text.trim()
      ..upiId = _upi.text.trim()
      ..helpPhone = _help.text.trim()
      ..tables = t < 0 ? 0 : (t > 100 ? 100 : t);
  }

  Future<void> _save() async {
    await StoreScope.read(context).saveSettings(_collect().copy());
    if (mounted) toast(context, 'Settings saved');
  }

  Future<void> _pickPrinter() async {
    setState(() => _busy = true);
    final err = await BtPrinter.ensureReady();
    if (err != null) {
      setState(() => _busy = false);
      if (mounted) toast(context, err);
      return;
    }
    final devices = await BtPrinter.paired();
    setState(() => _busy = false);
    if (!mounted) return;
    if (devices.isEmpty) {
      toast(context, 'No paired devices. Pair the printer in phone Bluetooth settings first.');
      return;
    }
    final picked = await showDialog<BtDevice>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Choose printer'),
        children: [
          for (final d in devices)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, d),
              child: ListTile(
                leading: const Icon(Icons.print),
                title: Text(d.name.isEmpty ? 'Unknown' : d.name),
                subtitle: Text(d.mac),
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    setState(() {
      _s.printerMac = picked.mac;
      _s.printerName = picked.name;
    });
    await _save();
  }

  Future<void> _backup() async {
    final err = await takeBackup(StoreScope.read(context));
    if (mounted) toast(context, err ?? 'Backup saved. Keep the file in Google Drive.');
  }

  Future<void> _restore() async {
    final store = StoreScope.read(context);
    if (!await confirm(
        context,
        'Restore backup?',
        'ALL current data on this device (bills, items, parties, payments) will be '
            'replaced by the backup file. Take a backup first if unsure.',
        yes: 'Choose file')) {
      return;
    }
    try {
      final bytes = await pickFileBytes();
      if (bytes == null) return;
      await store.importJson(utf8.decode(bytes));
      if (!mounted) return;
      setState(() => _s = store.settings.copy());
      toast(context, 'Backup restored');
    } catch (e) {
      if (mounted) toast(context, 'Could not restore: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final owner = store.isOwner;
    return AppPage(
      title: 'Settings',
      actions: [
        TextButton(
            onPressed: _save,
            child: const Text('SAVE', style: TextStyle(color: Colors.white))),
      ],
      body: MaxWidth(
        width: 640,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (cloudSync?.available ?? false)
            ListenableBuilder(
              listenable: cloudSync!,
              builder: (context, _) => Card(
                child: ListTile(
                  leading: Icon(
                      cloudSync!.user == null ? Icons.cloud_off : Icons.cloud_done,
                      color: cloudSync!.user == null ? Colors.orange : Colors.green),
                  title: Text(cloudSync!.user == null
                      ? 'Cloud sync is OFF — tap to sign in'
                      : 'Cloud sync: ${cloudSync!.user!.email ?? ''}'),
                  subtitle: Text(cloudSync!.status),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const CloudPage())),
                ),
              ),
            ),
          if (!owner)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Business settings can be changed by the owner only.',
                  style: TextStyle(color: Colors.grey)),
            ),
          if (owner) ...[
          const _Head('Business details (printed on bill)'),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Business name')),
          const SizedBox(height: 12),
          TextField(
              controller: _address,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Address')),
          const SizedBox(height: 12),
          TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone')),
          const SizedBox(height: 12),
          TextField(
              controller: _gstin,
              textCapitalization: TextCapitalization.characters,
              decoration:
                  const InputDecoration(labelText: 'GSTIN (leave empty if not registered)')),
          const SizedBox(height: 12),
          TextField(
              controller: _footer,
              decoration: const InputDecoration(labelText: 'Bill footer message')),
          const SizedBox(height: 12),
          TextField(
            controller: _help,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
                labelText: 'Help phone number (optional)',
                helperText: 'Shows a Help button on the dashboard so staff can call you'),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _prefix,
              decoration:
                  const InputDecoration(labelText: 'Bill number prefix (optional, e.g. KB-)')),
          const _Head('UPI payments'),
          TextField(
            controller: _upi,
            decoration: const InputDecoration(
                labelText: 'Your UPI ID (e.g. kalino@okaxis)',
                helperText: 'Customers scan the QR on the bill and pay this UPI ID'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Print UPI QR code on bills'),
            value: _s.upiQrOnBill,
            onChanged: (v) => setState(() => _s.upiQrOnBill = v),
          ),
          const _Head('Billing'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Item prices include GST'),
            subtitle: const Text('On: ₹250 item = ₹250 on bill. Off: GST is added on top.'),
            value: _s.gstInclusive,
            onChanged: (v) => setState(() => _s.gstInclusive = v),
          ),
          TextField(
            controller: _tables,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Number of tables'),
          ),
          if (store.isOwner)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Strict sync (recommended with many devices)'),
              subtitle: const Text(
                  'Pauses new bills, KOTs, payments and expenses on any device that has been offline '
                  'for more than 2 minutes, and the Cut Off Day report waits until every device has synced. '
                  'Keeps reports matching on all devices. Turn off if your internet is down for a long time.'),
              value: _s.strictSync,
              onChanged: (v) => setState(() => _s.strictSync = v),
            ),
          ],
          const _Head('Screen'),
          const Text('Text size on this phone', style: TextStyle(fontSize: 14)),
          const SizedBox(height: 6),
          SegmentedButton<double>(
            segments: const [
              ButtonSegment(value: 0.78, label: Text('Small')),
              ButtonSegment(value: 0.88, label: Text('Medium')),
              ButtonSegment(value: 1.0, label: Text('Large')),
            ],
            selected: {
              (store.flag('textScale') is num) ? (store.flag('textScale') as num).toDouble() : 0.88
            },
            showSelectedIcon: false,
            onSelectionChanged: (v) => store.setFlag('textScale', v.first),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.star_outline, color: Colors.amber),
            title: const Text('Star the Bill / KOT'),
            subtitle: const Text('Mark today\'s cancelled or wrong bills and KOTs for the owner'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const StarPage())),
          ),
          const _Head('Kitchen'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('KOT mode on this phone'),
            subtitle: const Text(
                'Turns this phone into the kitchen screen: new KOTs from other phones appear as '
                'slips with a beep. Tap DONE when food is ready. Works for owner and staff.'),
            value: store.flag('kotMode') == true,
            onChanged: (v) => store.setFlag('kotMode', v),
          ),
          const _Head('Printer'),
          const Text('Paper size'),
          const SizedBox(height: 6),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 58, label: Text('2 inch (58 mm)')),
              ButtonSegment(value: 80, label: Text('3 inch (80 mm)')),
            ],
            selected: {_s.paper},
            onSelectionChanged: (v) => setState(() => _s.paper = v.first),
          ),
          const SizedBox(height: 12),
          if (BtPrinter.supported) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.bluetooth),
              title: Text(_s.printerMac.isEmpty ? 'No printer selected' : _s.printerName),
              subtitle: Text(_s.printerMac.isEmpty
                  ? 'Pair the printer in phone Bluetooth settings, then choose it here'
                  : _s.printerMac),
              trailing: _busy
                  ? const SizedBox(
                      width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : TextButton(onPressed: _pickPrinter, child: const Text('Choose')),
            ),
            if (_s.printerMac.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final err = await PrintService.testPrint(_collect());
                    if (mounted) toast(context, err ?? 'Test print sent');
                  },
                  icon: const Icon(Icons.print),
                  label: const Text('Test print'),
                ),
              ),
          ] else
            const Text(
              'On web and PC, bills print through the normal print window. '
              'Bluetooth thermal printing works in the Android app.',
              style: TextStyle(color: Colors.grey),
            ),
          if (store.canManage) ...[
          const _Head('Backup'),
          Text(
            'Last backup: ${store.lastBackup == null ? 'never' : fmtDateTime(store.lastBackup!)}. '
            'Take a backup every week and keep it in Google Drive. '
            'You can restore it on any phone or PC.',
            style: const TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: _backup,
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Take backup'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const BinPage())),
              icon: const Icon(Icons.delete_outline),
              label: Text('Recycle Bin (${store.bin.length})'),
            ),
            if (owner)
              OutlinedButton.icon(
                onPressed: _restore,
                icon: const Icon(Icons.restore),
                label: const Text('Restore backup'),
              ),
          ]),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _save,
            child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12), child: Text('Save settings')),
          ),
          const SizedBox(height: 24),
          const Text('Kalino POS',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 12)),
        ]),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  final String text;
  const _Head(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Text(text,
            style: TextStyle(
                fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
      );
}

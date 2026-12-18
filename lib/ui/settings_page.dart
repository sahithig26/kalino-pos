import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../print/bt_printer.dart';
import '../print/print_service.dart';
import 'shell.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Settings _s;
  late final TextEditingController _name, _address, _phone, _gstin, _footer, _prefix;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final cur = StoreScope.read(context).settings;
    _s = Settings.fromMap(cur.toMap()); // editable copy
    _name = TextEditingController(text: _s.bizName);
    _address = TextEditingController(text: _s.address);
    _phone = TextEditingController(text: _s.phone);
    _gstin = TextEditingController(text: _s.gstin);
    _footer = TextEditingController(text: _s.footer);
    _prefix = TextEditingController(text: _s.billPrefix);
  }

  @override
  void dispose() {
    for (final c in [_name, _address, _phone, _gstin, _footer, _prefix]) {
      c.dispose();
    }
    super.dispose();
  }

  Settings _collect() => _s
    ..bizName = _name.text.trim().isEmpty ? 'My Restaurant' : _name.text.trim()
    ..address = _address.text.trim()
    ..phone = _phone.text.trim()
    ..gstin = _gstin.text.trim().toUpperCase()
    ..footer = _footer.text.trim()
    ..billPrefix = _prefix.text.trim();

  Future<void> _save() async {
    await StoreScope.read(context).saveSettings(Settings.fromMap(_collect().toMap()));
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

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Settings',
      actions: [TextButton(onPressed: _save, child: const Text('SAVE', style: TextStyle(color: Colors.white)))],
      body: MaxWidth(
        width: 640,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const _Head('Business details (printed on bill)'),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Business name')),
          const SizedBox(height: 12),
          TextField(controller: _address, maxLines: 2, decoration: const InputDecoration(labelText: 'Address')),
          const SizedBox(height: 12),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          const SizedBox(height: 12),
          TextField(
              controller: _gstin,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'GSTIN (leave empty if not registered)')),
          const SizedBox(height: 12),
          TextField(controller: _footer, decoration: const InputDecoration(labelText: 'Bill footer message')),
          const SizedBox(height: 12),
          TextField(controller: _prefix, decoration: const InputDecoration(labelText: 'Bill number prefix (optional, e.g. KB-)')),
          const _Head('Billing'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Item prices include GST'),
            subtitle: const Text('On: ₹250 item = ₹250 on bill. Off: GST is added on top.'),
            value: _s.gstInclusive,
            onChanged: (v) => setState(() => _s.gstInclusive = v),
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
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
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
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _save,
            child: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Save settings')),
          ),
          const SizedBox(height: 24),
          const Text('Kalino POS • Step 1 • Data is saved on this device only.',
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
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary)),
      );
}

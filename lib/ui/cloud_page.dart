import 'package:flutter/material.dart';

import '../cloud/cloud_sync.dart';
import '../data/store.dart';
import '../util/launch.dart';
import 'widgets.dart';

/// Sign in / join as staff, sync status, device code, staff management.
class CloudPage extends StatefulWidget {
  /// true when shown at start-up: the app can't be used without logging in.
  final bool gate;
  const CloudPage({super.key, this.gate = false});
  @override
  State<CloudPage> createState() => _CloudPageState();
}

enum _Mode { signIn, owner, staff }

class _CloudPageState extends State<CloudPage> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  late final _device = TextEditingController(text: StoreScope.read(context).deviceCode);
  bool _busy = false;
  bool _show = false;
  _Mode _mode = _Mode.signIn;

  @override
  void dispose() {
    for (final c in [_email, _pass, _code, _name, _device]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() f, String okMsg) async {
    setState(() => _busy = true);
    final err = await f();
    if (!mounted) return;
    setState(() => _busy = false);
    toast(context, err ?? okMsg);
  }

  @override
  Widget build(BuildContext context) {
    final cloud = cloudSync;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.gate ? 'Kalino POS – Login' : 'Cloud sync & login'),
        automaticallyImplyLeading: !widget.gate,
      ),
      body: MaxWidth(
        width: 560,
        child: cloud == null || !cloud.available
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(cloud?.status ??
                    'Cloud sync is not set up in this version yet. Your data is saved on this device.'),
              )
            : ListenableBuilder(
                listenable: cloud,
                builder: (context, _) =>
                    cloud.user == null ? _signIn(cloud) : _signedIn(cloud),
              ),
      ),
    );
  }

  Widget _signIn(CloudSync cloud) {
    final title = switch (_mode) {
      _Mode.signIn => 'Sign in with your email and password.',
      _Mode.owner =>
        'Create the OWNER account for your restaurant. Do this only once, on your own phone.',
      _Mode.staff =>
        'Joining as staff or co-owner? Ask the owner for an invite code (Staff List → Invite).',
    };
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (widget.gate)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
              'Please log in to use the app.\n'
              '• Owner: sign in with your owner email and password.\n'
              '• Staff / co-owner: tap "Join" and enter the invite code from the owner '
              '(first time only), then sign in next time.',
              style: TextStyle(fontSize: 13)),
        ),
      if (cloud.status.startsWith('Your access') || cloud.status.startsWith('The owner'))
        Card(
          color: Colors.orange.shade50,
          child: Padding(padding: const EdgeInsets.all(12), child: Text(cloud.status)),
        ),
      SegmentedButton<_Mode>(
        segments: const [
          ButtonSegment(value: _Mode.signIn, label: Text('Sign in')),
          ButtonSegment(value: _Mode.owner, label: Text('New owner')),
          ButtonSegment(value: _Mode.staff, label: Text('Join')),
        ],
        selected: {_mode},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() => _mode = s.first),
      ),
      const SizedBox(height: 16),
      Text(title),
      const SizedBox(height: 16),
      if (_mode == _Mode.staff) ...[
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Invite code (6 letters)'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Your name'),
        ),
        const SizedBox(height: 12),
      ],
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        decoration: const InputDecoration(labelText: 'Email'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _pass,
        obscureText: !_show,
        autofillHints: const [AutofillHints.password],
        decoration: InputDecoration(
          labelText: 'Password (at least 6 characters)',
          suffixIcon: IconButton(
            icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _show = !_show),
          ),
        ),
      ),
      const SizedBox(height: 20),
      if (_busy)
        const Center(child: CircularProgressIndicator())
      else ...[
        FilledButton(
          onPressed: () => switch (_mode) {
            _Mode.signIn =>
              _run(() => cloud.signIn(_email.text.trim(), _pass.text), 'Signed in'),
            _Mode.owner => _run(
                () => cloud.signUp(_email.text.trim(), _pass.text), 'Owner account created'),
            _Mode.staff => _run(
                () => cloud.joinWithInvite(
                    _email.text.trim(), _pass.text, _code.text, _name.text),
                'Joined. Data is downloading…'),
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(switch (_mode) {
              _Mode.signIn => 'Sign in',
              _Mode.owner => 'Create owner account',
              _Mode.staff => 'Join',
            }),
          ),
        ),
        if (_mode == _Mode.signIn)
          TextButton(
            onPressed: () => _run(
                () => cloud.resetPassword(_email.text.trim()), 'Password reset email sent'),
            child: const Text('Forgot password?'),
          ),
      ],
    ]);
  }

  Widget _signedIn(CloudSync cloud) {
    final store = StoreScope.of(context);
    return ListView(padding: const EdgeInsets.all(16), children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          cloud.syncing ? Icons.cloud_sync : Icons.cloud_done,
          color: cloud.hasPending ? Colors.orange : Colors.green,
          size: 36,
        ),
        title: Text(cloud.user?.email ?? 'Signed in'),
        subtitle: Text('${roleLabel(store.role)}  •  ${cloud.status}'),
      ),
      if (store.isOwner && cloud.connected)
        Card(
          child: ListTile(
            leading: const Icon(Icons.group),
            title: const Text('Staff & access'),
            subtitle: const Text('Invite staff, set Manager / Staff, remove access'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const StaffPage())),
          ),
        ),
      const Divider(height: 32),
      const Text('This device\'s code', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      const Text(
        'When two devices bill at the same time, give each a different letter '
        '(A, B, C…) so bill numbers never clash, e.g. A12 and B12. '
        'Leave empty if you bill on one device only.',
        style: TextStyle(color: Colors.grey),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _device,
            maxLength: 3,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Device code', counterText: ''),
          ),
        ),
        const SizedBox(width: 12),
        FilledButton(
          onPressed: () async {
            await store.setDeviceCode(_device.text);
            if (mounted) toast(context, 'Device code saved');
          },
          child: const Text('Save'),
        ),
      ]),
      const SizedBox(height: 24),
      OutlinedButton.icon(
        onPressed: () async {
          if (await confirm(
              context,
              'Sign out?',
              store.isOwner
                  ? 'Data stays on this device. Sign in again to keep syncing.'
                  : 'The restaurant\'s data will be removed from this phone.',
              yes: 'Sign out')) {
            final err = await cloud.signOut();
            if (err != null && mounted) {
              final force = store.isOwner &&
                  await confirm(context, 'Not uploaded yet', '$err\n\nSign out anyway? '
                      'Your data stays on this phone and uploads when you sign in again.',
                      yes: 'Sign out anyway');
              if (force) {
                await cloud.signOut(force: true);
              } else if (mounted && !store.isOwner) {
                toast(context, err);
              }
            }
          }
        },
        icon: const Icon(Icons.logout),
        label: const Text('Sign out'),
      ),
    ]);
  }
}

/// Owner only: invite staff and manage their access.
class StaffPage extends StatelessWidget {
  const StaffPage({super.key});

  Future<void> _invite(BuildContext context, CloudSync cloud) async {
    final name = TextEditingController();
    var role = 'staff';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Invite staff'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name (for your reference)'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'staff', label: Text('Staff')),
                ButtonSegment(value: 'owner', label: Text('Owner')),
              ],
              selected: {role},
              onSelectionChanged: (s) => set(() => role = s.first),
            ),
            const SizedBox(height: 8),
            Text(
              role == 'staff'
                  ? 'Staff (up to ${CloudSync.maxStaff}): bills, tables, KOT, star bills. '
                      'No reports, editing, deleting or reprinting.'
                  : 'Owner (up to ${CloudSync.maxOwners} including you): full access, can add staff.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true), child: const Text('Create code')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final code = await cloud.createInvite(role, name.text);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Invite code'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SelectableText(code,
                style: const TextStyle(
                    fontSize: 32, fontWeight: FontWeight.bold, letterSpacing: 4)),
            const SizedBox(height: 12),
            const Text(
                'On the staff phone: install the app → Settings → Cloud sync → '
                'Join as staff → enter this code, their email and a password.'),
          ]),
          actions: [
            TextButton(
              onPressed: () => openWhatsApp(
                  '',
                  'Join ${cloud.store.settings.bizName} on Kalino POS.\n'
                      'Open the app → Settings → Cloud sync → Join as staff.\n'
                      'Invite code: $code'),
              child: const Text('Send on WhatsApp'),
            ),
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) toast(context, 'Could not create invite: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cloud = cloudSync!;
    return Scaffold(
      appBar: AppBar(title: const Text('Staff & access')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _invite(context, cloud),
        icon: const Icon(Icons.person_add),
        label: const Text('Invite staff / owner'),
      ),
      body: MaxWidth(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          const Text('People with access', style: TextStyle(fontWeight: FontWeight.bold)),
          StreamBuilder<List<Member>>(
            stream: cloud.members(),
            builder: (context, snap) {
              final list = snap.data ?? const <Member>[];
              if (snap.hasError) return Text('Could not load: ${snap.error}');
              if (list.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No staff yet. Tap "Invite staff".'),
                );
              }
              return Column(children: [
                for (final m in list)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                          child: Text((m.name.isEmpty ? m.email : m.name)[0].toUpperCase())),
                      title: Text(m.name.isEmpty ? m.email : m.name),
                      subtitle: Text(
                          '${m.email}\n${roleLabel(m.role)}${m.active ? '' : '  •  ACCESS REMOVED'}'),
                      isThreeLine: true,
                      trailing: PopupMenuButton<String>(
                        onSelected: (x) async {
                          if (x == 'remove' &&
                              await confirm(context, 'Remove access?',
                                  '${m.email} will be signed out and the data removed from their phone.',
                                  yes: 'Remove')) {
                            await cloud.setMemberActive(m.uid, false);
                          } else if (x == 'restore') {
                            await cloud.setMemberActive(m.uid, true);
                          } else if (roles.contains(x)) {
                            await cloud.setMemberRole(m.uid, x);
                          }
                        },
                        itemBuilder: (_) => [
                          if (m.role != 'owner')
                            const PopupMenuItem(value: 'owner', child: Text('Make Owner')),
                          if (m.role != 'staff')
                            const PopupMenuItem(value: 'staff', child: Text('Make Staff')),
                          m.active
                              ? const PopupMenuItem(value: 'remove', child: Text('Remove access'))
                              : const PopupMenuItem(
                                  value: 'restore', child: Text('Give access again')),
                        ],
                      ),
                    ),
                  ),
              ]);
            },
          ),
          const SizedBox(height: 16),
          const Text('Unused invite codes', style: TextStyle(fontWeight: FontWeight.bold)),
          StreamBuilder<List<Invite>>(
            stream: cloud.invites(),
            builder: (context, snap) {
              final list = snap.data ?? const <Invite>[];
              if (list.isEmpty) {
                return const Padding(padding: EdgeInsets.all(16), child: Text('None'));
              }
              return Column(children: [
                for (final i in list)
                  ListTile(
                    leading: const Icon(Icons.vpn_key_outlined),
                    title: Text(i.code,
                        style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2)),
                    subtitle: Text('${roleLabel(i.role)}${i.name.isEmpty ? '' : '  •  ${i.name}'}'),
                    trailing: IconButton(
                      tooltip: 'Delete code',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => cloud.deleteInvite(i.code),
                    ),
                  ),
              ]);
            },
          ),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Tip: delete a code once the person has joined, so nobody else can use it.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          const SizedBox(height: 80),
        ]),
      ),
    );
  }
}

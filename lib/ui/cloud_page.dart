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

class _CloudPageState extends State<CloudPage> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  late final _device = TextEditingController(text: StoreScope.read(context).deviceCode);
  bool _busy = false;
  bool _show = false;
  bool _owner = true; // OWNER LOGIN / STAFF LOGIN
  bool _first = false; // first time here: join with an invite code
  bool _kitchen = false; // staff: use this phone as the kitchen (KOT) screen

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
                    widget.gate || cloud.user == null ? _signIn(cloud) : _signedIn(cloud),
              ),
      ),
    );
  }

  Future<void> _submit(CloudSync cloud) async {
    final store = StoreScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final email = _email.text.trim();
    setState(() => _busy = true);
    final setup = _owner && cloud.ownerExists == false;
    final err = setup
        ? await cloud.setupOwner(email, _pass.text)
        : _first
        ? await cloud.joinWithInvite(email, _pass.text, _code.text, _name.text)
        : await cloud.signIn(email, _pass.text, owner: _owner);
    // This screen may already be closed here: the app opens as soon as login works.
    if (err == null && !_owner && _kitchen) await store.setFlag('kotMode', true);
    messenger.showSnackBar(SnackBar(content: Text(err ?? 'Signed in. Loading data…')));
    if (mounted) setState(() => _busy = false);
  }

  Widget _signIn(CloudSync cloud) {
    // Only while the database has no owner; it disappears for good after that.
    final setup = _owner && cloud.ownerExists == false;
    final first = _first && !setup;
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (cloud.notice.isNotEmpty)
        Card(
          color: Colors.orange.shade50,
          child: Padding(padding: const EdgeInsets.all(12), child: Text(cloud.notice)),
        ),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: true, icon: Icon(Icons.storefront), label: Text('OWNER LOGIN')),
          ButtonSegment(value: false, icon: Icon(Icons.support_agent), label: Text('STAFF LOGIN')),
        ],
        selected: {_owner},
        showSelectedIcon: false,
        onSelectionChanged: _busy ? null : (s) => setState(() => _owner = s.first),
      ),
      const SizedBox(height: 16),
      Text(setup
          ? 'First-time setup: create the owner account. This can be done only once. '
              'After this, everyone else needs an invite code from the owner.'
          : first
          ? 'Enter the invite code from the owner, then choose your email and a password. '
              'You need the code only once.'
          : _owner
              ? 'Sign in with the owner email and password.'
              : 'Sign in with your staff email and password.'),
      const SizedBox(height: 16),
      if (first) ...[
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
      if (!_owner)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _kitchen,
          title: const Text('Kitchen phone (KOT mode)'),
          subtitle: const Text('Shows only the KOT screen and rings a bell for each new KOT'),
          onChanged: (v) => setState(() => _kitchen = v ?? false),
        ),
      const SizedBox(height: 20),
      if (_busy)
        const Center(child: CircularProgressIndicator())
      else ...[
        FilledButton(
          onPressed: () => _submit(cloud),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(setup ? 'CREATE OWNER ACCOUNT' : first ? 'JOIN' : _owner ? 'OWNER LOGIN' : 'STAFF LOGIN'),
          ),
        ),
        const SizedBox(height: 4),
        if (cloud.ownerExists == null)
          TextButton(
            onPressed: () => _run(() async {
              await cloud.checkOwnerSetup();
              return cloud.ownerExists == null
                  ? 'Could not reach the database. Check the internet and the Firebase rules.'
                  : null;
            }, 'Connected'),
            child: const Text('Check connection again'),
          ),
        if (!setup)
          TextButton(
          onPressed: () => setState(() => _first = !_first),
          child: Text(first ? 'I already joined. Sign in' : 'First time here? I have an invite code'),
        ),
        if (!first && !setup)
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
            subtitle: const Text('Invite staff or co-owners, remove access'),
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
                  ? 'Staff: bills, tables, KOT, star bills. '
                      'No reports, editing, deleting or reprinting.'
                  : 'Owner: full access, can invite and remove staff and owners.',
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
                'On the other phone: install the app → "First time here? I have an invite code" → '
                'enter this code, their email and a password. The code works once.'),
          ]),
          actions: [
            TextButton(
              onPressed: () => openWhatsApp(
                  '',
                  'Join ${cloud.store.settings.bizName} on Kalino POS.\n'
                      'Open the app → tap "First time here? I have an invite code".\n'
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
              'A code is removed by itself once the person has joined with it.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          const SizedBox(height: 80),
        ]),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../data/store.dart';
import 'firebase_options.dart';

/// The one cloud sync instance (null until main() creates it).
CloudSync? cloudSync;

const roles = ['owner', 'staff'];

String roleLabel(String r) => switch (r) {
      'owner' => 'Owner',
      'manager' => 'Manager',
      _ => 'Staff',
    };

class Member {
  final String uid;
  final String email;
  final String name;
  final String role;
  final bool active;
  Member(this.uid, this.email, this.name, this.role, this.active);
}

class DeviceInfo {
  final String id;
  final String label;
  final String email;
  final String role;
  final String platform;
  final DateTime lastSeen;
  DeviceInfo(this.id, this.label, this.email, this.role, this.platform, this.lastSeen);
}

class Invite {
  final String code;
  final String role;
  final String name;
  Invite(this.code, this.role, this.name);
}

/// Keeps the local database and Firestore in step, and handles logins.
///
/// The app always reads and writes the local database first, so billing works
/// offline. Every change is also sent to Firestore (queued while offline), and
/// changes made on other devices arrive through live listeners.
///
/// Firestore layout:
///   users/{uid}                    -> which business this login belongs to
///   invites/{code}                 -> staff invite codes made by an owner
///   businesses/{ownerUid}/members/{uid}  -> staff with role and active flag
///   businesses/{ownerUid}/{collection}/{id} -> the business data
class CloudSync extends ChangeNotifier implements CloudHook {
  final AppStore store;
  CloudSync(this.store);

  bool available = false;
  User? user;
  String? bizId;
  String status = 'Cloud sync is off';
  bool syncing = false;
  bool _joining = false;
  bool _fromCache = true;
  DateTime? lastSynced;
  Timer? _heartbeat;
  String? _blocked; // why the last sign-in was refused
  bool authReady = false; // first login check finished (no login screen flash)
  final Set<String> _pendingCols = {};
  int _inFlight = 0;
  DateTime _offlineSince = DateTime.now(); // when we last lost the cloud
  DateTime? _pendingSince; // when un-uploaded changes started waiting
  Timer? _strictTimer;

  /// How long to allow work without the cloud before Strict sync blocks.
  static const strictGrace = Duration(minutes: 2);

  bool get isOnline => connected && !_fromCache;

  /// Strict sync: true when new entries must wait for internet.
  bool get strictBlocked {
    if (!connected || !store.settings.strictSync) return false;
    final now = DateTime.now();
    if (_fromCache && now.difference(_offlineSince) > strictGrace) return true;
    final p = _pendingSince;
    return p != null && now.difference(p) > strictGrace;
  }

  /// True while some changes made on this device have not reached the cloud yet.
  bool get hasPending => _inFlight > 0 || _pendingCols.isNotEmpty;
  final _subs = <StreamSubscription<Object?>>[];

  bool get connected => user != null && bizId != null;

  fs.FirebaseFirestore get _fs => fs.FirebaseFirestore.instance;

  fs.DocumentReference<Map<String, dynamic>> get _root =>
      _fs.collection('businesses').doc(bizId);

  fs.CollectionReference<Map<String, dynamic>> _col(String c) => _root.collection(c);

  Future<void> init() async {
    if (!cloudConfigured) return;
    try {
      await Firebase.initializeApp(options: firebaseOptions);
      _fs.settings = const fs.Settings(persistenceEnabled: true);
      available = true;
      status = 'Not signed in';
      store.cloud = this;
      FirebaseAuth.instance.authStateChanges().listen((u) {
        if (!_joining) _onUser(u);
      });
    } catch (e) {
      status = 'Cloud unavailable: $e';
    }
    notifyListeners();
  }

  Future<void> _stopListening() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }

  Future<void> _onUser(User? u) async {
    authReady = true;
    await _stopListening();
    user = u;
    bizId = null;
    if (u == null) {
      status = _blocked ?? 'Not signed in';
      _blocked = null;
      notifyListeners();
      return;
    }
    status = 'Connecting…';
    notifyListeners();
    final ok = await _resolveBusiness(u);
    if (ok) await _start();
  }

  /// Finds which business this login belongs to and its role.
  Future<bool> _resolveBusiness(User u) async {
    try {
      final userDoc = await _fs.collection('users').doc(u.uid).get();
      if (userDoc.exists && userDoc.data()?['bizId'] is String) {
        bizId = userDoc.data()!['bizId'] as String;
      } else {
        // A login that never joined a business is an owner of its own.
        bizId = u.uid;
        await _fs.collection('users').doc(u.uid).set({'bizId': u.uid, 'email': u.email});
      }
      if (bizId == u.uid) {
        await store.setRole('owner');
      } else {
        final m = await _root.collection('members').doc(u.uid).get();
        if (!m.exists || m.data()?['active'] != true) {
          await _lostAccess();
          return false;
        }
        await store.setRole((m.data()?['role'] as String?) ?? 'staff');
      }
      await store.setFlag('biz', bizId);
      return true;
    } catch (e) {
      // Offline at start-up: use what we knew last time.
      final cached = store.flag('biz');
      if (cached is String) {
        bizId = cached;
        return true;
      }
      _error(e);
      return false;
    }
  }

  Map<String, Object?> _clean(Map<String, dynamic>? m) =>
      m == null ? <String, Object?>{} : Map<String, Object?>.from(m);

  Future<void> _start() async {
    syncing = true;
    status = 'Syncing…';
    notifyListeners();
    final mergeKey = 'synced_$bizId';
    try {
      // First sign-in on this device: merge local data with the cloud.
      if (store.flag(mergeKey) != true) {
        for (final c in AppStore.syncedCollections) {
          final remote = await _col(c).get();
          final ids = remote.docs.map((d) => d.id).toSet();
          final local = store.localDocs(c);
          var batch = _fs.batch();
          var n = 0;
          for (final e in local.entries) {
            if (ids.contains(e.key)) continue;
            if (c == 'items' && ids.isNotEmpty) {
              // The cloud already has a menu: drop this device's sample menu.
              store.applyRemote(c, e.key, null);
              continue;
            }
            batch.set(_col(c).doc(e.key), e.value);
            if (++n % 400 == 0) {
              await batch.commit();
              batch = _fs.batch();
            }
          }
          if (n % 400 != 0) await batch.commit();
        }
        if (store.isOwner) {
          final rs = await _root.collection('meta').doc('settings').get();
          if (!rs.exists) {
            await _root.collection('meta').doc('settings').set(store.sharedSettings);
          }
        }
        await store.setFlag(mergeKey, true);
        store.flushRemote();
      }

      // Live updates from other devices.
      for (final c in AppStore.syncedCollections) {
        _subs.add(_col(c).snapshots(includeMetadataChanges: true).listen((snap) {
          if (snap.metadata.hasPendingWrites) {
            _pendingCols.add(c);
          } else {
            _pendingCols.remove(c);
          }
          for (final ch in snap.docChanges) {
            if (ch.doc.metadata.hasPendingWrites) continue; // our own change
            store.applyRemote(
              c,
              ch.doc.id,
              ch.type == fs.DocumentChangeType.removed ? null : _clean(ch.doc.data()),
            );
          }
          store.flushRemote();
          _setSynced(snap.metadata.isFromCache);
        }, onError: (Object e) => _error(e)));
      }
      _subs.add(_root.collection('meta').doc('settings').snapshots().listen((d) {
        if (d.exists && !d.metadata.hasPendingWrites) {
          store.applyRemoteSettings(_clean(d.data()));
        }
      }, onError: (Object e) => _error(e)));

      // Tell the owner this device is active (Active Devices list).
      _beat();
      _heartbeat = Timer.periodic(const Duration(minutes: 5), (_) => _beat());

      // Staff: watch our own access (role change or removal).
      if (bizId != user!.uid) {
        _subs.add(_root.collection('members').doc(user!.uid).snapshots().listen((m) {
          if (m.metadata.isFromCache) return;
          if (!m.exists || m.data()?['active'] != true) {
            _lostAccess();
          } else {
            final r = (m.data()?['role'] as String?) ?? 'staff';
            if (r != store.role) store.setRole(r);
          }
        }, onError: (Object e) => _error(e)));
      }
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _lostAccess() async {
    await _stopListening();
    await store.wipeLocal();
    bizId = null;
    status = 'Your access was removed by the owner.';
    notifyListeners();
    await FirebaseAuth.instance.signOut();
  }

  void _setSynced(bool fromCache) {
    syncing = false;
    if (fromCache && !_fromCache) _offlineSince = DateTime.now();
    _fromCache = fromCache;
    _updateStatus();
  }

  void _beat() {
    if (!connected) return;
    final platform = kIsWeb ? 'Web browser' : defaultTargetPlatform.name;
    _root.collection('devices').doc(store.deviceId).set({
      'label': store.deviceCode.isEmpty ? '' : 'Device ${store.deviceCode}',
      'email': user?.email ?? '',
      'role': store.role,
      'platform': platform,
      'lastSeen': DateTime.now().millisecondsSinceEpoch,
    }).catchError((Object e) => _error(e));
  }

  Stream<List<DeviceInfo>> devices() => _root.collection('devices').snapshots().map((s) {
        final list = s.docs
            .map((d) => DeviceInfo(
                  d.id,
                  (d.data()['label'] as String?) ?? '',
                  (d.data()['email'] as String?) ?? '',
                  (d.data()['role'] as String?) ?? '',
                  (d.data()['platform'] as String?) ?? '',
                  DateTime.fromMillisecondsSinceEpoch(
                      (d.data()['lastSeen'] as num?)?.toInt() ?? 0),
                ))
            .toList()
          ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
        return list;
      });

  /// Sync button: reconnect and push everything waiting.
  Future<String> syncNow() async {
    if (!connected) return 'Sign in to cloud sync first (Settings → Cloud sync).';
    try {
      await _fs.disableNetwork();
      await _fs.enableNetwork();
    } catch (_) {}
    _beat();
    final ok = await waitForUpload(timeout: const Duration(seconds: 15));
    return ok ? 'All changes saved to cloud' : 'No internet. Changes are safe on this device.';
  }

  void _updateStatus() {
    if (!connected) return;
    if (hasPending) {
      _pendingSince ??= DateTime.now();
    } else {
      _pendingSince = null;
    }
    // Re-check after the grace period so the block/banner appears on time.
    _strictTimer?.cancel();
    if (store.settings.strictSync && (hasPending || _fromCache)) {
      _strictTimer = Timer(strictGrace + const Duration(seconds: 2), notifyListeners);
    }
    if (!hasPending && !_fromCache) lastSynced = DateTime.now();
    status = hasPending
        ? (_fromCache
            ? 'Offline — changes saved on this device, will upload when internet is back'
            : 'Uploading changes…')
        : (_fromCache ? 'Offline — all earlier changes are uploaded' : 'All changes saved to cloud ✓');
    notifyListeners();
  }

  void _track(Future<void> f) {
    _inFlight++;
    _updateStatus();
    f.catchError((Object e) => _error(e)).whenComplete(() {
      _inFlight--;
      _updateStatus();
    });
  }

  /// Waits up to [timeout] for every local change to reach the cloud.
  Future<bool> waitForUpload({Duration timeout = const Duration(seconds: 8)}) async {
    if (!connected) return true;
    try {
      await _fs.waitForPendingWrites().timeout(timeout);
      _pendingCols.clear();
      _inFlight = 0;
      _updateStatus();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _error(Object e) {
    syncing = false;
    status = e is fs.FirebaseException && e.code == 'permission-denied'
        ? 'Cloud refused access. Check the Firestore rules or your staff access.'
        : 'Sync problem: $e';
    notifyListeners();
  }

  // ---------------------------------------------------------------- CloudHook
  @override
  void push(String col, String id, Map<String, Object?> data) {
    if (!connected) return;
    _track(_col(col).doc(id).set(data));
  }

  @override
  void remove(String col, String id) {
    if (!connected) return;
    _track(_col(col).doc(id).delete());
  }

  @override
  void pushSettings(Map<String, Object?> data) {
    if (!connected || !store.canManage) return;
    _track(_root.collection('meta').doc('settings').set(data));
  }

  // ---------------------------------------------------------------- Account
  Future<String?> signIn(String email, String password) => _auth(() =>
      FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password));

  /// New owner account (a new business).
  Future<String?> signUp(String email, String password) => _auth(() => FirebaseAuth.instance
      .createUserWithEmailAndPassword(email: email, password: password));

  /// Staff: create (or sign in to) an account and join a business with an invite code.
  Future<String?> joinWithInvite(
      String email, String password, String code, String name) async {
    code = code.trim().toUpperCase();
    _joining = true;
    try {
      try {
        await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: password);
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') return _authMessage(e);
        await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
      }
      final u = FirebaseAuth.instance.currentUser!;
      final inv = await _fs.collection('invites').doc(code).get();
      if (!inv.exists) {
        await FirebaseAuth.instance.signOut();
        return 'Invite code not found. Ask the owner for a new code.';
      }
      final biz = inv.data()!['bizId'] as String;
      final role = (inv.data()!['role'] as String?) ?? 'staff';
      await _fs.collection('businesses').doc(biz).collection('members').doc(u.uid).set({
        'email': u.email,
        'name': name.trim().isEmpty ? (u.email ?? '') : name.trim(),
        'role': role,
        'code': code,
        'active': true,
        'joinedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await _fs.collection('users').doc(u.uid).set({'bizId': biz, 'email': u.email});
      // Start clean so this phone's test data doesn't go into the business.
      await store.wipeLocal();
      _joining = false;
      await _onUser(u);
      return null;
    } on FirebaseAuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return '$e';
    } finally {
      _joining = false;
    }
  }

  Future<String?> resetPassword(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      return null;
    } on FirebaseAuthException catch (e) {
      return _authMessage(e);
    }
  }

  /// Staff data is removed from the phone on sign-out; the owner keeps it.
  /// Returns an error (and does NOT sign out) if changes are still waiting to upload.
  Future<String?> signOut({bool force = false}) async {
    if (!force && !await waitForUpload()) {
      return 'Some changes have not reached the cloud yet. Connect to the internet, '
          'wait for "All changes saved to cloud", then sign out.';
    }
    final wasStaff = !store.isOwner;
    await _stopListening();
    await FirebaseAuth.instance.signOut();
    if (wasStaff) await store.wipeLocal();
    return null;
  }

  // ---------------------------------------------------------------- Staff (owner)
  Stream<List<Member>> members() => _root.collection('members').snapshots().map((s) => s.docs
      .map((d) => Member(
            d.id,
            (d.data()['email'] as String?) ?? '',
            (d.data()['name'] as String?) ?? '',
            (d.data()['role'] as String?) ?? 'staff',
            d.data()['active'] == true,
          ))
      .toList());

  Stream<List<Invite>> invites() => _fs
      .collection('invites')
      .where('bizId', isEqualTo: bizId)
      .snapshots()
      .map((s) => s.docs
          .map((d) => Invite(d.id, (d.data()['role'] as String?) ?? 'staff',
              (d.data()['name'] as String?) ?? ''))
          .toList());

  /// The main owner + 2 co-owners; up to 5 staff.
  static const maxOwners = 3;
  static const maxStaff = 5;

  /// Owner: forget an old phone so its slot can be used again.
  Future<void> removeDevice(String id) => _root.collection('devices').doc(id).delete();

  Future<String> createInvite(String role, String name) async {
    final members = await _root.collection('members').where('active', isEqualTo: true).get();
    final pending = await _fs.collection('invites').where('bizId', isEqualTo: bizId).get();
    bool isOwnerRole(Map<String, dynamic> d) => d['role'] == 'owner';
    if (role == 'owner') {
      final n = members.docs.where((d) => isOwnerRole(d.data())).length +
          pending.docs.where((d) => isOwnerRole(d.data())).length;
      if (n + 1 >= maxOwners) {
        throw 'Up to $maxOwners owner logins (you + ${maxOwners - 1} more). '
            'Remove an owner or an unused owner invite first.';
      }
    } else {
      final n = members.docs.where((d) => !isOwnerRole(d.data())).length +
          pending.docs.where((d) => !isOwnerRole(d.data())).length;
      if (n >= maxStaff) {
        throw 'Up to $maxStaff staff logins. Remove a staff member or an unused invite first.';
      }
    }
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    final code = List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
    await _fs.collection('invites').doc(code).set({
      'bizId': bizId,
      'role': role,
      'name': name.trim(),
      'bizName': store.settings.bizName,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    return code;
  }

  Future<void> deleteInvite(String code) => _fs.collection('invites').doc(code).delete();

  Future<void> setMemberActive(String uid, bool active) =>
      _root.collection('members').doc(uid).update({'active': active});

  Future<void> setMemberRole(String uid, String role) =>
      _root.collection('members').doc(uid).update({'role': role});

  Future<String?> _auth(Future<UserCredential> Function() f) async {
    try {
      await f();
      return null;
    } on FirebaseAuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return '$e';
    }
  }

  String _authMessage(FirebaseAuthException e) => switch (e.code) {
        'invalid-email' => 'That email address is not valid.',
        'user-not-found' || 'wrong-password' || 'invalid-credential' =>
          'Wrong email or password.',
        'email-already-in-use' => 'This email already has an account. Sign in instead.',
        'weak-password' => 'Password must be at least 6 characters.',
        'network-request-failed' => 'No internet connection.',
        'operation-not-allowed' =>
          'Email/Password sign-in is not turned on in Firebase Authentication.',
        'too-many-requests' => 'Too many tries. Wait a few minutes.',
        _ => e.message ?? e.code,
      };
}

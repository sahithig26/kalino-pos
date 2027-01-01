import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../data/models.dart' show loginLabel;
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
class CloudSync extends ChangeNotifier with WidgetsBindingObserver implements CloudHook {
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
  Timer? _retry; // reconnects by itself after an error
  int _retries = 0;
  DateTime? _pausedAt;
  bool _signingIn = false; // sign-in started from the login screen
  Map<String, Object?> _cloudSettings = {};

  /// Why the last sign-in was refused (shown on the login screen).
  String notice = '';

  /// false = no owner yet, so the login screen offers the one-time owner setup.
  /// null = not known (offline, or the Firebase rules are not published).
  bool? ownerExists;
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

  /// The login screen is still checking an email and password or invite code.
  bool get signingIn => _signingIn || _joining;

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
      WidgetsBinding.instance.addObserver(this);
      FirebaseAuth.instance.authStateChanges().listen((u) {
        if (_joining || _signingIn) return;
        if (authReady && u?.uid == user?.uid) return; // already handled
        _onUser(u);
      });
    } catch (e) {
      status = 'Cloud unavailable: $e';
    }
    notifyListeners();
  }

  /// Phone unlocked / app opened again: get the latest data straight away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final p = _pausedAt;
      _pausedAt = null;
      if (!connected || p == null) return;
      if (_subs.isEmpty && !syncing) {
        _restart();
      } else if (_fromCache || DateTime.now().difference(p).inSeconds > 30) {
        _reconnect();
      }
      _beat();
    }
  }

  Future<void> _reconnect() async {
    try {
      await _fs.disableNetwork();
    } catch (_) {}
    try {
      await _fs.enableNetwork();
    } catch (_) {}
  }

  Future<void> _stopListening() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    _retry?.cancel();
    _retry = null;
    final old = [..._subs];
    _subs.clear();
    for (final s in old) {
      await s.cancel();
    }
  }

  /// Starts syncing again after an error: 3 s, 6 s, 12 s ... up to 1 minute.
  void _retryLater() {
    if (user == null || _retry != null) return;
    final secs = (3 * (1 << (_retries > 5 ? 5 : _retries))).clamp(3, 60);
    _retries++;
    _retry = Timer(Duration(seconds: secs), () {
      _retry = null;
      _restart();
    });
  }

  Future<void> _restart() async {
    final u = user;
    if (u == null) return;
    if (bizId == null) {
      await _onUser(u);
    } else {
      await _stopListening();
      await _start();
    }
  }

  /// [asOwner]: which login button was used (null = app start-up).
  Future<void> _onUser(User? u, {bool? asOwner}) async {
    authReady = true;
    await _stopListening();
    user = u;
    bizId = null;
    if (u == null) {
      status = 'Not signed in';
      notifyListeners();
      unawaited(checkOwnerSetup());
      return;
    }
    notice = '';
    status = 'Connecting…';
    final known = store.flag('biz');
    if (asOwner == null && known is String && store.flag('bizUid') == u.uid) {
      // Same login as last time: open and sync at once, even without internet.
      bizId = known;
      notifyListeners();
      if (known == u.uid) unawaited(_checkOwnRestaurant(known));
      await _start();
      return;
    }
    notifyListeners();
    final ok = await _resolveBusiness(u, asOwner);
    if (ok) await _start();
  }

  static const _notLinked =
      'This email is not linked to the restaurant, so it cannot open the app. '
      'Ask the owner for an invite code and use "First time here".';

  static const _noOwnerYet =
      'The owner account is not set up yet. Choose OWNER LOGIN and create it.';

  /// Login id of the main owner. '' = not set up yet, null = old Firebase rules.
  Future<String?> _ownerUid() async {
    try {
      final d = await _fs
          .collection('app')
          .doc('main')
          .get(const fs.GetOptions(source: fs.Source.server));
      final uid = '${d.data()?['ownerUid'] ?? ''}';
      ownerExists = uid.isNotEmpty;
      return uid;
    } on fs.FirebaseException catch (e) {
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  Future<void> checkOwnerSetup() async {
    try {
      await _ownerUid();
    } catch (_) {} // offline: the login screen has a retry
    notifyListeners();
  }

  /// Sends the person back to the login screen with the reason.
  Future<bool> _refuse(String why) async {
    await _stopListening();
    notice = why;
    status = 'Not signed in';
    syncing = false;
    user = null;
    bizId = null;
    await FirebaseAuth.instance.signOut();
    notifyListeners();
    unawaited(checkOwnerSetup());
    return false;
  }

  /// Finds which restaurant this login belongs to and its role.
  /// A login that was never invited is refused; it never starts a new restaurant.
  Future<bool> _resolveBusiness(User u, bool? asOwner) async {
    final known = store.flag('biz');
    try {
      final userDoc = await _fs.collection('users').doc(u.uid).get();
      var biz = userDoc.data()?['bizId'] as String?;
      if (biz == null || biz == u.uid) {
        final owner = await _ownerUid();
        if (owner == '') return _refuse(_noOwnerYet);
        if (owner != u.uid && (owner != null || biz == null)) return _refuse(_notLinked);
        if (biz == null) {
          // Owner setup was interrupted (no internet): finish it now.
          biz = u.uid;
          await _fs.collection('users').doc(u.uid).set({'bizId': biz, 'email': u.email});
        }
      }
      final root = _fs.collection('businesses').doc(biz);
      var role = 'owner';
      if (biz != u.uid) {
        final m = await root.collection('members').doc(u.uid).get();
        if (!m.exists || m.data()?['active'] != true) {
          await _lostAccess();
          return false;
        }
        role = (m.data()?['role'] as String?) ?? 'staff';
      }
      if (asOwner == true && role != 'owner') {
        return _refuse('This is a staff login. Choose STAFF LOGIN above and sign in again.');
      }
      if (asOwner == false && role == 'owner') {
        return _refuse('This is an owner login. Choose OWNER LOGIN above and sign in again.');
      }
      // Data left on this phone by another restaurant or test account must not mix in.
      if (known is String && known != biz) await store.wipeLocal();
      bizId = biz;
      await store.setRole(role);
      await store.setFlag('biz', biz);
      await store.setFlag('bizUid', u.uid);
      return true;
    } catch (e) {
      if (e is fs.FirebaseException && e.code == 'permission-denied') return _refuse(_notLinked);
      // Offline at start-up: use what we knew last time.
      if (known is String && asOwner == null && store.flag('bizUid') == null) {
        bizId = known;
        return true;
      }
      _error(e);
      _retryLater();
      return false;
    }
  }

  Future<void> _checkOwnRestaurant(String biz) async {
    try {
      final owner = await _ownerUid();
      if (owner == null || owner == biz || user?.uid != biz) return;
      await _refuse(owner.isEmpty ? _noOwnerYet : _notLinked);
    } catch (_) {} // offline: checked again next time
  }

  Map<String, Object?> _clean(Map<String, dynamic>? m) =>
      m == null ? <String, Object?>{} : Map<String, Object?>.from(m);

  Future<void> _start() async {
    syncing = true;
    status = 'Syncing…';
    notifyListeners();
    final biz = bizId;
    final mergeKey = 'synced2_$bizId';
    try {
      final email = user?.email ?? '';
      if (bizId == user?.uid) {
        await store.setWho(loginLabel('Main owner', email));
      } else if (!store.who.contains(email)) {
        await store.setWho(email); // the name follows from the staff list below
      }
      await _flushOutbox();
      // First sign-in on this device: merge local data with the cloud.
      // Phones from older versions do it once more, because changes made while
      // they were still connecting never reached the cloud.
      if (store.flag(mergeKey) != true) {
        final again = store.flag('synced_$bizId') == true;
        final deleted = again
            ? (await _col('bin').get()).docs.map((d) => d.id).toSet()
            : const <String>{};
        for (final c in AppStore.syncedCollections) {
          final remote = await _col(c).get();
          final ids = remote.docs.map((d) => d.id).toSet();
          final local = store.localDocs(c);
          var batch = _fs.batch();
          var n = 0;
          for (final e in local.entries) {
            if (ids.contains(e.key)) continue;
            final drop = again
                // Deleted or closed on another phone: remove it here too.
                ? c == 'tables' || (c != 'bin' && deleted.contains(e.key))
                // The cloud already has a menu: drop this device's sample menu.
                : c == 'items' && ids.isNotEmpty;
            if (drop) {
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

      if (bizId != biz) return; // signed out meanwhile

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
          if (!snap.metadata.isFromCache) _retries = 0;
          _setSynced(snap.metadata.isFromCache);
        }, onError: _listenFailed));
      }
      _subs.add(_root.collection('meta').doc('settings').snapshots().listen((d) {
        if (d.exists && !d.metadata.hasPendingWrites) {
          _cloudSettings = _clean(d.data());
          store.applyRemoteSettings(_cloudSettings);
        }
      }, onError: _listenFailed));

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
            store.setWho(loginLabel('${m.data()?['name'] ?? ''}', user?.email ?? ''));
          }
        }, onError: _listenFailed));
      }
    } catch (e) {
      _error(e);
      _retryLater();
    }
  }

  /// A live listener stops for good after an error, so start them all again.
  void _listenFailed(Object e) {
    _error(e);
    _retryLater();
  }

  /// Sends everything that was saved while this phone was still connecting.
  Future<void> _flushOutbox() async {
    final waiting = store.outbox;
    if (waiting.isEmpty) return;
    await store.setFlag('outbox', null);
    for (final e in waiting.entries) {
      if (e.key == '#settings/') {
        pushSettings(store.sharedSettings);
        continue;
      }
      final cut = e.key.indexOf('/');
      final col = e.key.substring(0, cut), id = e.key.substring(cut + 1);
      if (e.value == 'del') {
        remove(col, id);
      } else {
        final doc = store.localDocs(col)[id];
        if (doc != null) push(col, id, doc);
      }
    }
  }

  Future<void> _lostAccess() async {
    await _stopListening();
    await store.wipeLocal();
    await _refuse('Your access was removed by the owner.');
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
    if (_subs.isEmpty && !syncing) {
      await _restart();
    } else {
      await _reconnect();
    }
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
    if (!connected) {
      store.queueOutbox(col, id, delete: false);
      return;
    }
    _track(_col(col).doc(id).set(data));
  }

  @override
  void remove(String col, String id) {
    if (!connected) {
      store.queueOutbox(col, id, delete: true);
      return;
    }
    _track(_col(col).doc(id).delete());
  }

  @override
  void pushSettings(Map<String, Object?> data) {
    if (!connected) {
      store.queueOutbox('#settings', '', delete: false);
      return;
    }
    final doc = _root.collection('meta').doc('settings');
    if (store.canManage) {
      _track(doc.set(data));
      return;
    }
    // Staff may change only these two; send just what is different.
    final part = <String, Object?>{
      for (final k in const ['biryaniIn', 'kotNotes'])
        if (jsonEncode(data[k]) != jsonEncode(_cloudSettings[k] ?? (k == 'kotNotes' ? [] : {})))
          k: data[k],
    };
    if (part.isNotEmpty) _track(doc.update(part));
  }

  // ---------------------------------------------------------------- Account
  /// Owner login / staff login. Returns why it failed, or null when signed in.
  Future<String?> signIn(String email, String password, {required bool owner}) async {
    _signingIn = true;
    notice = '';
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
      await _onUser(FirebaseAuth.instance.currentUser, asOwner: owner);
      return user == null ? notice : null;
    } on FirebaseAuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return '$e';
    } finally {
      _signingIn = false;
      notifyListeners();
    }
  }

  /// One time only, for a new or cleared database: creates the main owner.
  /// The Firebase rules refuse it once an owner exists.
  Future<String?> setupOwner(String email, String password) async {
    _joining = true;
    notice = '';
    var created = false, claimed = false;
    try {
      final owner = await _ownerUid();
      if (owner == null) return 'Publish the new Firebase rules first, then try again.';
      if (owner.isNotEmpty) return 'An owner already exists. Ask the owner for an invite code.';
      try {
        await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: password);
        created = true;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') rethrow;
        await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
      }
      final u = FirebaseAuth.instance.currentUser!;
      await _fs.collection('app').doc('main').set({
        'ownerUid': u.uid,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
      claimed = true;
      ownerExists = true;
      await _fs.collection('users').doc(u.uid).set({'bizId': u.uid, 'email': u.email});
      // A new owner starts empty: no old bills or sample items from this phone.
      if (created) await store.wipeLocal();
      await _onUser(u, asOwner: true);
      return user == null ? notice : null;
    } on FirebaseAuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      if (claimed) {
        await FirebaseAuth.instance.signOut();
        return 'The owner account is created. Check the internet, then use OWNER LOGIN.';
      }
      try {
        if (created) await FirebaseAuth.instance.currentUser?.delete();
      } catch (_) {}
      await FirebaseAuth.instance.signOut();
      return 'Could not create the owner: $e';
    } finally {
      _joining = false;
      notifyListeners();
    }
  }

  /// First time only: join the restaurant with an invite code from the owner.
  /// Apart from the one-time owner setup, this is the only way a new email can get in.
  Future<String?> joinWithInvite(
      String email, String password, String code, String name) async {
    code = code.trim().toUpperCase();
    if (code.isEmpty) return 'Enter the invite code from the owner.';
    _joining = true;
    notice = '';
    var created = false;
    // Wrong code: don't leave a useless account behind.
    Future<String> undo(String why) async {
      final u = FirebaseAuth.instance.currentUser;
      try {
        if (created) await u?.delete();
      } catch (_) {}
      await FirebaseAuth.instance.signOut();
      return why;
    }

    try {
      try {
        await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: password);
        created = true;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') return _authMessage(e);
        await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
      }
      final u = FirebaseAuth.instance.currentUser!;
      final inv = await _fs.collection('invites').doc(code).get();
      if (!inv.exists) return undo('Invite code not found. Ask the owner for a new code.');
      final biz = inv.data()!['bizId'] as String;
      final role = (inv.data()!['role'] as String?) ?? 'staff';
      if (biz == u.uid) return undo('This is the main owner email. Use OWNER LOGIN.');
      final member =
          _fs.collection('businesses').doc(biz).collection('members').doc(u.uid);
      final old = await member.get();
      if (old.exists && old.data()?['active'] != true) {
        return undo('The owner removed this email. Ask them to tap "Give access again".');
      }
      if (!old.exists) {
        await member.set({
          'email': u.email,
          'name': name.trim().isEmpty ? (u.email ?? '') : name.trim(),
          'role': role,
          'code': code,
          'active': true,
          'joinedAt': DateTime.now().millisecondsSinceEpoch,
        });
      }
      await _fs.collection('users').doc(u.uid).set({'bizId': biz, 'email': u.email});
      // The code has done its job; nobody else can use it.
      unawaited(_fs.collection('invites').doc(code).delete().catchError((Object _) {}));
      // Start clean so this phone's test data doesn't go into the business.
      await store.wipeLocal();
      await _onUser(u);
      return user == null ? notice : null;
    } on FirebaseAuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return undo('Could not join: $e');
    } finally {
      _joining = false;
      notifyListeners();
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


  /// Owner: forget an old phone so its slot can be used again.
  Future<void> removeDevice(String id) => _root.collection('devices').doc(id).delete();

  Future<String> createInvite(String role, String name) async {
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

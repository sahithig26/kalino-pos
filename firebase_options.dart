import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Settings of the "Kalino" Firebase project.
/// These are public identifiers (not passwords); security comes from the
/// Firestore rules, which only let the signed-in owner read the data.
const _apiKey = 'AIzaSyDURnB_mvfvL9sM5kqx27S9PrMqIaL6hoU';
const _projectId = 'kalino-1ccd1';
const _senderId = '745778073820';
const _authDomain = 'kalino-1ccd1.firebaseapp.com';
const _storageBucket = 'kalino-1ccd1.firebasestorage.app';
const _webAppId = '1:745778073820:web:1a8b5176a843859e8d6419';
const _androidAppId = '1:745778073820:android:9908bb34e6301a398d6419';

bool get cloudConfigured =>
    _apiKey.isNotEmpty && _projectId.isNotEmpty && _webAppId.isNotEmpty;

FirebaseOptions get firebaseOptions => kIsWeb || _androidAppId.isEmpty
    ? const FirebaseOptions(
        apiKey: _apiKey,
        appId: _webAppId,
        messagingSenderId: _senderId,
        projectId: _projectId,
        authDomain: _authDomain,
        storageBucket: _storageBucket,
      )
    : const FirebaseOptions(
        apiKey: _apiKey,
        appId: _androidAppId,
        messagingSenderId: _senderId,
        projectId: _projectId,
        storageBucket: _storageBucket,
      );

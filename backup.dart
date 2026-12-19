import 'dart:convert';
import 'dart:typed_data';

import '../data/store.dart';
import 'file_save.dart';

/// Saves a full backup file (download on web, share sheet on Android).
/// Returns an error message, or null on success.
Future<String?> takeBackup(AppStore store) async {
  try {
    final bytes = Uint8List.fromList(utf8.encode(store.exportJson()));
    await saveFile(bytes, store.backupFileName, 'application/json');
    await store.markBackedUp();
    return null;
  } catch (e) {
    return 'Backup failed: $e';
  }
}

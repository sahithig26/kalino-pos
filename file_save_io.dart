import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

Future<void> saveFile(Uint8List bytes, String name, String mime) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: mime, name: name)],
    fileNameOverrides: [name],
    subject: name,
  ));
}

/// Lets the user pick a file and returns its bytes (null if cancelled).
Future<Uint8List?> pickFileBytes({bool image = false}) async {
  final file = await FilePicker.pickFile();
  if (file == null) return null;
  return file.readAsBytes();
}

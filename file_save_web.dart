import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> saveFile(Uint8List bytes, String name, String mime) async {
  final blob = web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  web.document.body?.append(a);
  a.click();
  a.remove();
  web.URL.revokeObjectURL(url);
}

/// Opens the browser's file chooser and returns the file's bytes.
Future<Uint8List?> pickFileBytes({bool image = false}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = image ? 'image/*' : '.json,application/json';
  final done = Completer<Uint8List?>();
  input.onchange = (web.Event _) {
    final files = input.files;
    if (files == null || files.length == 0) {
      done.complete(null);
      return;
    }
    final reader = web.FileReader();
    reader.onload = (web.Event _) {
      final result = reader.result;
      if (result == null) {
        done.complete(null);
      } else {
        done.complete((result as JSArrayBuffer).toDart.asUint8List());
      }
    }.toJS;
    reader.readAsArrayBuffer(files.item(0)!);
  }.toJS;
  input.click();
  return done.future;
}

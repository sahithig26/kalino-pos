// Bluetooth printing exists only in the Android/iOS build.
// The web build gets a stub, so it never includes Bluetooth code.
export 'bt_printer_stub.dart' if (dart.library.io) 'bt_printer_native.dart';

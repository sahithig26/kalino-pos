// Picks the right database for the platform at compile time.
export 'db_open_io.dart' if (dart.library.js_interop) 'db_open_web.dart';

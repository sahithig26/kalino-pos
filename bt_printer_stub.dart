class BtDevice {
  final String name;
  final String mac;
  const BtDevice(this.name, this.mac);
}

class BtPrinter {
  static bool get supported => false;
  static Future<String?> ensureReady() async =>
      'Bluetooth printing works in the Android app.';
  static Future<List<BtDevice>> paired() async => const [];
  static Future<bool> printBytes(String mac, List<int> bytes) async => false;
}

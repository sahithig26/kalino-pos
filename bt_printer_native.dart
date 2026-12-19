import 'dart:io';

import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

class BtDevice {
  final String name;
  final String mac;
  const BtDevice(this.name, this.mac);
}

class BtPrinter {
  static bool get supported => Platform.isAndroid;

  /// Returns an error message, or null when ready to print.
  static Future<String?> ensureReady() async {
    if (!supported) return 'Bluetooth printing works in the Android app.';
    final res = await [Permission.bluetoothConnect, Permission.bluetoothScan]
        .request();
    final denied = res.values.any((s) => !(s.isGranted || s.isLimited));
    if (denied) {
      return 'Please allow "Nearby devices" permission for Bluetooth printing.';
    }
    final on = await PrintBluetoothThermal.bluetoothEnabled;
    if (!on) return 'Please turn on Bluetooth.';
    return null;
  }

  /// Printers already paired in the phone's Bluetooth settings.
  static Future<List<BtDevice>> paired() async {
    final list = await PrintBluetoothThermal.pairedBluetooths;
    return list.map((d) => BtDevice(d.name, d.macAdress)).toList();
  }

  static Future<bool> printBytes(String mac, List<int> bytes) async {
    var connected = await PrintBluetoothThermal.connectionStatus;
    if (!connected) {
      connected = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
    }
    if (!connected) return false;
    return PrintBluetoothThermal.writeBytes(bytes);
  }
}

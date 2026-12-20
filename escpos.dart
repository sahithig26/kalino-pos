import 'receipt.dart';

/// Turns bill lines into ESC/POS bytes, the command language
/// used by almost all 58 mm and 80 mm thermal printers.
List<int> escPosBytes(List<RLine> lines, {bool cut = true}) {
  final b = <int>[0x1B, 0x40]; // initialise printer
  for (final l in lines) {
    if (l.qr != null) {
      b.addAll([0x1B, 0x61, 1]); // centre
      b.addAll(_qr(l.qr!));
      b.add(0x0A);
      continue;
    }
    b.addAll([0x1B, 0x61, l.center ? 1 : 0]); // align
    b.addAll([0x1B, 0x45, l.bold ? 1 : 0]); // bold
    b.addAll([0x1D, 0x21, l.big ? 0x11 : 0x00]); // double size
    b.addAll(_ascii(l.text));
    b.add(0x0A);
  }
  b.addAll([0x1D, 0x21, 0x00, 0x1B, 0x45, 0x00, 0x1B, 0x61, 0x00]);
  b.addAll([0x1B, 0x64, 4]); // feed 4 lines
  if (cut) b.addAll([0x1D, 0x56, 0x42, 0x00]); // partial cut (ignored if no cutter)
  return b;
}

/// Native printer QR code (GS ( k), supported by most thermal printers.
List<int> _qr(String data) {
  final d = _ascii(data);
  final len = d.length + 3;
  return [
    0x1D, 0x28, 0x6B, 4, 0, 0x31, 0x41, 0x32, 0x00, // model 2
    0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x43, 6, // module size
    0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x45, 0x31, // error correction M
    0x1D, 0x28, 0x6B, len % 256, len ~/ 256, 0x31, 0x50, 0x30, ...d, // store
    0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x51, 0x30, // print
  ];
}

List<int> _ascii(String s) =>
    s.runes.map((c) => c >= 32 && c < 127 ? c : 0x3F).toList();

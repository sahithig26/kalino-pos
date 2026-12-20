import 'package:flutter/material.dart';

const appVersion = '1.0.0';

/// Colours taken from the EZO screens the owner shared.
class Ezo {
  static const header = Color(0xFF4B33D1); // top bar / drawer header
  static const purple = Color(0xFF4B33D1); // buttons, numbers, selected
  static const bg = Color(0xFFF3F3F3); // page background
  static const cyan = Color(0xFF39B6E6); // Reports card border
  static const blue = Color(0xFF2196F3); // "Sale: ₹"
  static const green = Color(0xFF43A047); // "MoneyIn: ₹"
}

/// Box with a dotted border, like EZO's "TABLE NO.1" label.
class DottedBox extends StatelessWidget {
  final Widget child;
  final Color color;
  const DottedBox({super.key, required this.child, this.color = const Color(0xFF4B33D1)});

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _DotPainter(color),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: child,
        ),
      );
}

class _DotPainter extends CustomPainter {
  final Color color;
  _DotPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    const dash = 3.0, gap = 3.0;
    void line(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (double d = 0; d < len; d += dash + gap) {
        final e = d + dash > len ? len : d + dash;
        canvas.drawLine(a + dir * d, a + dir * e, p);
      }
    }

    line(Offset.zero, Offset(size.width, 0));
    line(Offset(size.width, 0), Offset(size.width, size.height));
    line(Offset(size.width, size.height), Offset(0, size.height));
    line(Offset(0, size.height), Offset.zero);
  }

  @override
  bool shouldRepaint(covariant _DotPainter old) => old.color != color;
}

/// Two joined tab buttons, e.g. "PARTIES (22) | CATEGORIES".
class EzoTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const EzoTabs({super.key, required this.labels, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Ezo.purple.withValues(alpha: .25), width: 1.5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: InkWell(
                onTap: () => onChanged(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: i == index ? const Color(0xFF6F5BD9) : Colors.white,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  alignment: Alignment.center,
                  child: Text(labels[i],
                      style: TextStyle(
                          fontSize: 17,
                          color: i == index ? Colors.white : Colors.black87,
                          letterSpacing: .3)),
                ),
              ),
            ),
        ]),
      );
}

/// Big purple rounded button used at the bottom of EZO screens (SAVE, NEW SALE...).
class EzoPill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const EzoPill(this.label, {super.key, this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: onTap == null ? Colors.grey : Ezo.purple,
        elevation: 6,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
            child: Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 19, letterSpacing: 2.5)),
          ),
        ),
      );
}

/// White outlined box used for form fields, like EZO's inputs.
InputDecoration ezoField(String hint, {Widget? suffix, String? label}) => InputDecoration(
      hintText: hint,
      labelText: label,
      filled: true,
      fillColor: Colors.white,
      suffixIcon: suffix,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      hintStyle: const TextStyle(fontSize: 19, color: Colors.black45),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: Ezo.purple.withValues(alpha: .25), width: 1.5)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: Ezo.purple, width: 1.8)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
    );

/// "ADDRESS (OPTIONAL)" style button that reveals more fields.
class EzoExpand extends StatefulWidget {
  final String label;
  final bool dark;
  final List<Widget> children;
  final bool initiallyOpen;
  const EzoExpand(
      {super.key, required this.label, required this.children, this.dark = false, this.initiallyOpen = false});
  @override
  State<EzoExpand> createState() => _EzoExpandState();
}

class _EzoExpandState extends State<EzoExpand> {
  late bool _open = widget.initiallyOpen;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white,
            side: BorderSide(color: Colors.black.withValues(alpha: .12), width: 1.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            padding: const EdgeInsets.symmetric(vertical: 18),
          ),
          onPressed: () => setState(() => _open = !_open),
          child: Text(widget.label,
              style: TextStyle(
                  fontSize: 18,
                  letterSpacing: 2.5,
                  color: widget.dark ? Colors.black87 : Ezo.purple)),
        ),
        if (_open) ...[const SizedBox(height: 12), ...widget.children],
      ]);
}

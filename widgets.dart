import 'package:flutter/material.dart';

import '../util/format.dart';

Future<bool> confirm(BuildContext context, String title, String message,
    {String yes = 'Yes'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
      ],
    ),
  );
  return r ?? false;
}

void toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

/// Green square = veg, red = non-veg (Indian menu convention).
class VegMark extends StatelessWidget {
  final bool veg;
  const VegMark(this.veg, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = veg ? Colors.green.shade700 : Colors.red.shade700;
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(border: Border.all(color: c, width: 1.5)),
      alignment: Alignment.center,
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState(this.icon, this.text, {super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: Colors.grey),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
          ]),
        ),
      );
}

/// Limits very wide screens (web/tablet) to a readable width.
class MaxWidth extends StatelessWidget {
  final double width;
  final Widget child;
  const MaxWidth({super.key, this.width = 720, required this.child});
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: width), child: child),
      );
}

/// Small coloured summary card.
class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  final String? sub;
  const StatCard(this.label, this.value, {super.key, this.color, this.sub});
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
            ),
            if (sub != null)
              Text(sub!, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- Date ranges

enum Range { today, yesterday, week, month, lastMonth, all, custom }

extension RangeLabel on Range {
  String get label => switch (this) {
        Range.today => 'Today',
        Range.yesterday => 'Yesterday',
        Range.week => '7 days',
        Range.month => 'This month',
        Range.lastMonth => 'Last month',
        Range.all => 'All',
        Range.custom => 'Custom',
      };
}

class DateSpan {
  final DateTime from; // inclusive
  final DateTime to; // exclusive
  const DateSpan(this.from, this.to);
  bool has(DateTime d) => !d.isBefore(from) && d.isBefore(to);
  String get label {
    final last = to.subtract(const Duration(days: 1));
    if (from.year < 2001) return 'All time';
    return fmtDate(from) == fmtDate(last) ? fmtDate(from) : '${fmtDate(from)} to ${fmtDate(last)}';
  }
}

DateSpan spanFor(Range r, {DateTimeRange? custom}) {
  final now = DateTime.now();
  final today = startOfDay(now);
  final tomorrow = today.add(const Duration(days: 1));
  return switch (r) {
    Range.today => DateSpan(today, tomorrow),
    Range.yesterday => DateSpan(today.subtract(const Duration(days: 1)), today),
    Range.week => DateSpan(today.subtract(const Duration(days: 6)), tomorrow),
    Range.month => DateSpan(DateTime(now.year, now.month), tomorrow),
    Range.lastMonth =>
      DateSpan(DateTime(now.year, now.month - 1), DateTime(now.year, now.month)),
    Range.all => DateSpan(DateTime(2000), DateTime(2200)),
    Range.custom => custom == null
        ? DateSpan(today, tomorrow)
        : DateSpan(startOfDay(custom.start),
            startOfDay(custom.end).add(const Duration(days: 1))),
  };
}

/// Horizontal chips: Today / 7 days / This month / ... / Custom.
class RangeBar extends StatelessWidget {
  final Range value;
  final DateTimeRange? custom;
  final void Function(Range r, DateTimeRange? custom) onChanged;
  final List<Range> options;
  const RangeBar({
    super.key,
    required this.value,
    required this.onChanged,
    this.custom,
    this.options = const [Range.today, Range.week, Range.month, Range.all, Range.custom],
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          children: [
            for (final r in options)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(r == Range.custom && value == Range.custom && custom != null
                      ? spanFor(r, custom: custom).label
                      : r.label),
                  selected: value == r,
                  onSelected: (_) async {
                    if (r != Range.custom) {
                      onChanged(r, null);
                      return;
                    }
                    final now = DateTime.now();
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(now.year + 1),
                      initialDateRange: custom ??
                          DateTimeRange(
                              start: now.subtract(const Duration(days: 7)), end: now),
                    );
                    if (picked != null) onChanged(Range.custom, picked);
                  },
                ),
              ),
          ],
        ),
      );
}

/// Picks a date (defaults to today).
Future<DateTime?> pickDate(BuildContext context, DateTime initial) => showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

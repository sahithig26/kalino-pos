import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// A list you rearrange by press-and-hold, then drag. Nothing to open or save:
/// [onOrder] gets the new order as soon as the item is dropped.
class DragList extends StatelessWidget {
  final List<String> ids;
  final Widget Function(String id) builder;
  final void Function(List<String> ids) onOrder;
  final bool enabled;
  final Widget? header;
  final Widget? footer;
  final EdgeInsets padding;
  final Axis axis;
  const DragList({
    super.key,
    required this.ids,
    required this.builder,
    required this.onOrder,
    required this.enabled,
    required this.padding,
    this.header,
    this.footer,
    this.axis = Axis.vertical,
  });

  @override
  Widget build(BuildContext context) => ReorderableListView.builder(
        buildDefaultDragHandles: false,
        scrollDirection: axis,
        padding: padding,
        header: header,
        footer: footer,
        itemCount: ids.length,
        itemBuilder: (context, i) => enabled
            ? ReorderableDelayedDragStartListener(
                key: ValueKey(ids[i]), index: i, child: builder(ids[i]))
            : KeyedSubtree(key: ValueKey(ids[i]), child: builder(ids[i])),
        onReorderStart: (_) => HapticFeedback.mediumImpact(),
        onReorder: (from, to) {
          final l = [...ids];
          final moved = l.removeAt(from);
          l.insert(to > from ? to - 1 : to, moved);
          onOrder(l);
        },
      );
}

/// One quiet line that tells the owner how to change the order.
class DragHint extends StatelessWidget {
  const DragHint({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(4, 4, 4, 2),
        child: Text('Hold and drag to change the order',
            style: TextStyle(fontSize: 12, color: Colors.black54)),
      );
}

/// Press-and-hold dragging for things in a grid or in rows of chips, where
/// [DragList] can't be used. Drop one on another of the same [group] to take its
/// place; near the top or bottom edge the page scrolls by itself.
class HoldDrag extends StatefulWidget {
  final String id;
  final String group;
  final bool enabled;
  final Size? size; // size of the picture under the finger
  final void Function(String dragged) onDrop;
  final Widget child;
  const HoldDrag({
    super.key,
    required this.id,
    required this.group,
    required this.enabled,
    required this.onDrop,
    required this.child,
    this.size,
  });
  @override
  State<HoldDrag> createState() => _HoldDragState();
}

class _HoldDragState extends State<HoldDrag> with AutomaticKeepAliveClientMixin {
  Timer? _timer;
  ScrollableState? _scrollable;
  double? _y;

  /// Stays alive while dragged, even if the page scrolls far away from it.
  @override
  bool get wantKeepAlive => _timer != null;

  void _start() {
    _y = null;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 16), (_) => _edgeScroll());
    updateKeepAlive();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    updateKeepAlive();
  }

  void _edgeScroll() {
    final s = _scrollable, y = _y;
    if (s == null || y == null || !s.mounted) return;
    final box = s.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    const edge = 60.0;
    final step = y < top + edge ? -9.0 : (y > top + box.size.height - edge ? 9.0 : 0.0);
    if (step == 0) return;
    final p = s.position;
    final to = (p.pixels + step).clamp(p.minScrollExtent, p.maxScrollExtent).toDouble();
    if (to != p.pixels) p.jumpTo(to);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.enabled) return widget.child;
    _scrollable = Scrollable.maybeOf(context);
    return DragTarget<(String, String)>(
      onWillAcceptWithDetails: (d) => d.data.$1 == widget.group && d.data.$2 != widget.id,
      onAcceptWithDetails: (d) => widget.onDrop(d.data.$2),
      builder: (context, over, _) => LongPressDraggable<(String, String)>(
        data: (widget.group, widget.id),
        onDragStarted: _start,
        onDragUpdate: (d) => _y = d.globalPosition.dy,
        onDragEnd: (_) => _stop(),
        feedback: Material(
          elevation: 8,
          color: Colors.transparent,
          child: SizedBox(
              width: widget.size?.width, height: widget.size?.height, child: widget.child),
        ),
        childWhenDragging: Opacity(opacity: .3, child: widget.child),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: over.isEmpty ? null : Border.all(color: const Color(0xFF1D9E75), width: 4),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../models/category_model.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import 'entry_list.dart';
import 'motion.dart';
import 'transaction_tile.dart';

/// Several entries of one category on one day (see [bundleByCategory]) as a
/// single row with their total. Tapping it unfolds the entries below.
class CategoryBundle extends StatefulWidget {
  final List<DisplayEntry> entries;
  final CategoryModel? Function(String id) categoryResolver;
  final Widget Function(DisplayEntry entry) tile;

  /// False inside a [DaySection], whose header already says which day.
  final bool showDate;

  const CategoryBundle({
    super.key,
    required this.entries,
    required this.categoryResolver,
    required this.tile,
    this.showDate = true,
  });

  /// One widget per bundle; a bundle of one is just its own [tile].
  static List<Widget> rows({
    required List<List<DisplayEntry>> bundles,
    required CategoryModel? Function(String id) categoryResolver,
    required Widget Function(DisplayEntry entry) tile,
    bool showDate = true,
  }) =>
      [
        for (final b in bundles)
          if (b.length == 1)
            tile(b.single)
          else
            CategoryBundle(
              key: ValueKey((DateUtils.dateOnly(b.first.date), b.first.bundleKind)),
              entries: b,
              categoryResolver: categoryResolver,
              tile: tile,
              showDate: showDate,
            ),
      ];

  @override
  State<CategoryBundle> createState() => _CategoryBundleState();
}

class _CategoryBundleState extends State<CategoryBundle> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = widget.entries.first;
    final cat = widget.categoryResolver(first.primary.categoryId);
    final (color, icon) = entryStyle(first, cat);
    final total = widget.entries.fold(0.0, (s, e) => s + e.totalAmount);
    final id = first.groupId ?? first.primary.id;
    // A trip's notes are mostly automatic, so they'd say nothing here.
    final notes = {
      if (!first.isGrabTrip)
        for (final e in widget.entries)
          if (e.primary.note?.trim() case final note? when note.isNotEmpty) note,
    };
    return Column(
      children: [
        NewRowFlash(
          key: ValueKey('flash $id'),
          id: id,
          child: EntryRow(
            onTap: () => setState(() => _open = !_open),
            icon: icon,
            color: color,
            title: first.groupTitle ?? cat?.name ?? 'Transaksi',
            subtitle: [
              if (widget.showDate) formatDayLabel(first.date),
              first.isGrabTrip ? '${totalTrips(widget.entries)} trip' : '${widget.entries.length} catatan',
              if (notes.isNotEmpty) notes.join(', '),
            ].join(' · '),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SignedAmount(amount: total, isIncome: total >= 0),
                const SizedBox(width: 2),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: kMotion,
                  child: Icon(Icons.expand_more, size: 18, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: kMotion,
          curve: kMotionCurve,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Material(
                  color: scheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Column(children: [for (final e in widget.entries) widget.tile(e)]),
                  ),
                ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:provider/provider.dart';
import '../models/category_model.dart';
import '../providers/asset_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import '../utils/icon_catalog.dart';
import 'debt_tile.dart';
import 'entry_list.dart';
import 'grab_trip_breakdown.dart';
import 'motion.dart';

/// Color and icon of [entry]'s row; trips look like the Grab tab's Bike/Food
/// bubbles.
(Color, IconData) entryStyle(DisplayEntry entry, CategoryModel? category) {
  if (entry.isGrabTrip) {
    return entry.isGrabFood
        ? (Colors.deepOrange, Icons.fastfood_outlined)
        : (Colors.green.shade700, Icons.two_wheeler);
  }
  return category == null
      ? (Colors.grey, Icons.category)
      : (Color(category.colorValue), iconFromCodePoint(category.iconCodePoint));
}

class TransactionTile extends StatelessWidget {
  final DisplayEntry entry;
  final CategoryModel? Function(String id) categoryResolver;
  final VoidCallback? onTap;

  /// Shows the delete confirmation and performs the delete, resolving to
  /// whether it actually happened — used both by the revealed "Hapus"
  /// button and, if the swipe is carried all the way through, by
  /// [DismissiblePane] (which only plays the dismiss animation when this
  /// resolves true).
  final Future<bool> Function()? onDelete;

  /// Optional small badge shown inline next to the title — e.g. the Grab
  /// tab's Tunai/Non-Tunai pill — so it doesn't add extra height.
  final Widget? titleBadge;

  /// Optional small note shown under the amount — e.g. "Tip Rp700" or
  /// "Kurang Rp200" on a Grab trip.
  final String? trailingNote;

  /// Optional icon shown before [trailingNote].
  final IconData? trailingNoteIcon;

  /// Optional color for [trailingNoteIcon] — e.g. red for a shortage,
  /// blue for a tip. Defaults to a muted grey when not given.
  final Color? trailingNoteColor;

  /// False inside a [DaySection], whose header already says which day.
  final bool showDate;

  const TransactionTile({
    super.key,
    required this.entry,
    required this.categoryResolver,
    this.onTap,
    this.onDelete,
    this.titleBadge,
    this.trailingNote,
    this.trailingNoteIcon,
    this.trailingNoteColor,
    this.showDate = true,
  });

  @override
  Widget build(BuildContext context) {
    final primaryCat = categoryResolver(entry.primary.categoryId);
    // A single transaction is income/expense exactly as tagged; a group
    // (e.g. a Grab trip's fare+tip alongside its admin-fee expense) goes
    // by the net sign instead, since it can legitimately mix both types.
    final isIncome = entry.isGroup ? entry.totalAmount >= 0 : entry.primary.type == TxType.income;
    final (color, icon) = entryStyle(entry, primaryCat);

    // groupTitle wins whenever this row actually has a groupId — including
    // a single-transaction "group" (e.g. a Grab trip that's just a fare
    // with no tip/top-up/admin-fee legs), which used to fall back to the
    // category name ("Grab") instead of "GrabBike", reading as a
    // different, inconsistent kind of row. A standalone BBM/Makan entry
    // also carries groupLabel 'Trip Grab' (just for filtering elsewhere)
    // but has no groupId, so it's unaffected and still shows its own
    // category name.
    final title = entry.groupTitle ?? primaryCat?.name ?? 'Transaksi';

    // When, then how many trips a combined GrabFood order counts as, then
    // the note — always one line.
    final note = entry.primary.note;
    final subtitle = [
      showDate ? formatDateTimeLabel(entry.date) : formatTime(entry.date),
      if (entry.isGrabFood && entry.tripCount > 1) '${entry.tripCount} trip',
      if (note != null && note.isNotEmpty) note,
    ].join(' · ');
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    final id = entry.groupId ?? entry.primary.id;
    final row = EntryRow(
      onTap: () => _showDetailSheet(context, title, icon, color, isIncome),
      icon: icon,
      color: color,
      title: title,
      badge: titleBadge,
      subtitle: subtitle,
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SignedAmount(amount: entry.totalAmount, isIncome: isIncome),
          if (trailingNoteIcon != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(trailingNoteIcon, size: 13, color: trailingNoteColor ?? muted),
                  if (trailingNote != null) ...[
                    const SizedBox(width: 3),
                    Text(trailingNote!, style: TextStyle(fontSize: 11, color: muted)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );

    final tile = NewRowFlash(key: ValueKey('flash $id'), id: id, child: row);

    final actions = <Widget>[
      if (onTap != null)
        SlidableAction(
          onPressed: (_) => onTap!(),
          backgroundColor: Colors.blue,
          foregroundColor: Colors.white,
          icon: Icons.edit,
          label: 'Edit',
        ),
      if (onDelete != null)
        SlidableAction(
          onPressed: (_) => onDelete!(),
          backgroundColor: Colors.red,
          foregroundColor: Colors.white,
          icon: Icons.delete,
          label: 'Hapus',
        ),
    ];

    if (actions.isEmpty) return tile;

    // First swipe reveals the action buttons (Edit/Hapus) and stops; only
    // carrying the swipe all the way through past that triggers an actual
    // delete, via the same confirmation dialog as tapping "Hapus" itself.
    return Slidable(
      key: ValueKey(id),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: (0.25 * actions.length).clamp(0.25, 0.5),
        dismissible: onDelete == null
            ? null
            : DismissiblePane(
                confirmDismiss: () async => await onDelete!(),
                onDismissed: () {},
              ),
        children: actions,
      ),
      child: tile,
    );
  }

  /// A clean detail view for the tapped row — time, title, note, amount —
  /// shown instead of jumping straight into the edit form. Editing is now
  /// one deliberate extra tap away, via the button inside.
  void _showDetailSheet(BuildContext context, String title, IconData icon, Color color, bool isIncome) {
    final note = entry.primary.note;
    final time = '${entry.date.hour.toString().padLeft(2, '0')}:${entry.date.minute.toString().padLeft(2, '0')}';
    final fullDate = '${formatLongDate(entry.date)} • $time';

    // Side rows alone (one dompet's history) can't tell the whole story.
    final hasBreakdown = entry.isGrabTrip && entry.primary.billedAmount != null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TintedIcon(icon, color, size: 48),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 18)),
                        const SizedBox(height: 2),
                        Text(
                          '${isIncome ? '+' : '-'}${formatRupiah(entry.totalAmount.abs())}',
                          style: TextStyle(
                            fontSize: 15,
                            color: isIncome ? Colors.green.shade700 : Colors.red.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _detailRow(ctx, Icons.schedule_outlined, fullDate),
              if (note != null && note.isNotEmpty) ...[
                const SizedBox(height: 12),
                _detailRow(ctx, Icons.notes_outlined, note),
              ],
              if (entry.isSplitPayment) ...[
                const SizedBox(height: 14),
                for (final t in [...entry.transactions]..sort((a, b) => a.id.compareTo(b.id)))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            debtTitle(ctx.read<AssetProvider>().debtForPayment(t.id)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(formatRupiah(t.amount), style: const TextStyle(fontSize: 15)),
                      ],
                    ),
                  ),
              ],
              if (hasBreakdown) GrabTripBreakdown(entry: entry),
              // A trip's tip is already in the breakdown; a shortage isn't.
              if (trailingNote != null && !(hasBreakdown && trailingNoteIcon == Icons.card_giftcard)) ...[
                const SizedBox(height: 12),
                _detailRow(ctx, trailingNoteIcon ?? Icons.info_outline, trailingNote!),
              ],
              if (onTap != null) ...[
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onTap!();
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(BuildContext context, IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
      ],
    );
  }
}

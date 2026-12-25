import 'package:flutter/material.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import 'motion.dart';

/// Building blocks of every transaction list, so they all look the same.

/// "+Rp 5.000" in green or "-Rp 5.000" in red.
class SignedAmount extends StatelessWidget {
  final double amount;
  final bool isIncome;
  final double fontSize;

  const SignedAmount({super.key, required this.amount, required this.isIncome, this.fontSize = 15});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      '${isIncome ? '+' : '-'}${formatRupiah(amount.abs())}',
      style: TextStyle(
        fontSize: fontSize,
        color: isIncome
            ? (dark ? Colors.green.shade300 : Colors.green.shade700)
            : (dark ? Colors.red.shade300 : Colors.red.shade700),
      ),
    );
  }
}

/// Rounded square with [icon] on a light tint of [color].
class TintedIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const TintedIcon(this.icon, this.color, {super.key, this.size = 42});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(size * 0.31),
        ),
        child: Icon(icon, color: color, size: size / 2),
      );
}

/// Small white label on solid [color], e.g. Tunai or Gabungan.
class SolidPill extends StatelessWidget {
  final String text;
  final Color color;

  const SolidPill(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: Text(
          text,
          // Small and bold on purpose, unlike the rest of the app's text.
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white),
        ),
      );
}

/// Heading above a list, with an optional button on the right.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? action;

  const SectionTitle(this.text, {super.key, this.action});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Row(
            children: [Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)), ?action],
          ),
        ),
      );
}

/// Shown in place of a list with nothing in it.
class EmptyNote extends StatelessWidget {
  final String text;
  final IconData icon;

  const EmptyNote(this.text, {super.key, this.icon = Icons.inbox_outlined});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Column(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: scheme.surfaceContainerHigh,
            child: Icon(icon, size: 26, color: scheme.outline),
          ),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// One slice of a total: name and amount over a bar as long as its share.
class ShareRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String? hint;
  final String amount;
  final Color? amountColor;

  /// 0 to 1.
  final double share;

  const ShareRow({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    this.hint,
    required this.amount,
    this.amountColor,
    required this.share,
  });

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          TintedIcon(icon, color, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(text: label, children: [if (hint != null) TextSpan(text: '  $hint', style: small)]),
                        style: const TextStyle(fontSize: 15),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(amount, style: TextStyle(fontSize: 15, color: amountColor)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: GrowBar(share: share, color: color)),
                    SizedBox(
                      width: 42,
                      child: Text('${(share * 100).toStringAsFixed(0)}%', textAlign: TextAlign.end, style: small),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One row: tinted icon, title over a one-line subtitle, amount on the
/// right. Always the same height, note or not.
class EntryRow extends StatelessWidget {
  final IconData icon;
  final Color color;

  /// Replaces the tinted [icon], e.g. a dompet's logo.
  final Widget? leading;
  final String title;
  final Widget? badge;
  final String? subtitle;
  final Widget trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const EntryRow({
    super.key,
    required this.icon,
    required this.color,
    this.leading,
    required this.title,
    this.badge,
    this.subtitle,
    required this.trailing,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              leading ?? TintedIcon(icon, color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15),
                          ),
                        ),
                        ?badge,
                      ],
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              trailing,
            ],
          ),
        ),
      );
}

/// Rounded box around a run of [EntryRow]s.
class EntryCard extends StatelessWidget {
  final List<Widget> children;

  const EntryCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Column(children: children)),
      );
}

/// An [EntryCard] for lists that can get long: only the rows on screen are
/// built. Goes in a [CustomScrollView]; fades in whenever [id] changes.
class LazyEntryCard extends StatelessWidget {
  final Object id;
  final List<DisplayEntry> entries;
  final Widget Function(DisplayEntry entry) tile;

  const LazyEntryCard({super.key, required this.id, required this.entries, required this.tile});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        key: ValueKey(id),
        tween: Tween(begin: 0, end: 1),
        duration: kMotion,
        curve: kMotionCurve,
        builder: (_, opacity, sliver) => SliverOpacity(opacity: opacity, sliver: sliver),
        child: DecoratedSliver(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
          ),
          sliver: SliverPadding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            sliver: SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (_, i) => Material(
                key: ValueKey(entries[i].groupId ?? entries[i].primary.id),
                type: MaterialType.transparency,
                child: tile(entries[i]),
              ),
            ),
          ),
        ),
      );
}

/// Every entry of one day under a header with a big day number.
class DaySection extends StatelessWidget {
  final List<DisplayEntry> entries;
  final Widget Function(DisplayEntry entry) tile;

  /// Shows the day's net. Leave off when [entries] may miss some of the day.
  final bool showTotal;

  /// Replaces the default one [tile] per entry, e.g. to bundle some.
  final List<Widget>? rows;

  const DaySection({super.key, required this.entries, required this.tile, this.showTotal = true, this.rows});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final date = entries.first.date;
    final total = entries.fold(0.0, (s, e) => s + e.totalAmount);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 14, 7),
            child: Row(
              children: [
                SizedBox(
                  width: 38,
                  child: Text(
                    '${date.day}',
                    style: const TextStyle(fontSize: 18, height: 1.1),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_dayName(date), style: const TextStyle(fontSize: 13)),
                      Text(
                        '${shortMonths[date.month - 1]} ${date.year}',
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                    ],
                  ),
                ),
                if (showTotal && total != 0) SignedAmount(amount: total, isIncome: total > 0, fontSize: 13),
              ],
            ),
          ),
          EntryCard(children: rows ?? [for (final e in entries) tile(e)]),
        ],
      ),
    );
  }

  static String _dayName(DateTime d) {
    final now = nowWib();
    // Counted in UTC so every day is exactly 24 hours.
    final ago = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
    return switch (ago) { 0 => 'Hari ini', 1 => 'Kemarin', _ => dayNames[d.weekday - 1] };
  }
}

/// Splits date-sorted [entries] into one list per day.
List<List<DisplayEntry>> splitByDay(List<DisplayEntry> entries) {
  final days = <List<DisplayEntry>>[];
  for (final e in entries) {
    if (days.isEmpty || !DateUtils.isSameDay(days.last.first.date, e.date)) days.add([]);
    days.last.add(e);
  }
  return days;
}

/// Rounded search box.
class SearchField extends StatelessWidget {
  final TextEditingController controller;

  /// Called with the trimmed, lower-case query.
  final ValueChanged<String> onChanged;

  final String hint;

  const SearchField({super.key, required this.controller, required this.onChanged, this.hint = 'Cari'});

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none);
    return TextField(
      controller: controller,
      onChanged: (v) => onChanged(v.trim().toLowerCase()),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainer,
        hintText: hint,
        prefixIcon: const Icon(Icons.search, size: 21),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: border,
        enabledBorder: border,
        focusedBorder: border,
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close, size: 19),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
      ),
    );
  }
}

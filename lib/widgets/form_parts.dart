import 'package:flutter/material.dart';
import 'category_picker_sheet.dart';
import '../utils/icon_catalog.dart';
import '../models/category_model.dart';
import '../models/wallet_model.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import 'amount_field.dart';
import 'motion.dart';

/// Building blocks every entry form is made of, so they all look the same.

/// Coin denominations "Pisahkan Koin" counts in.
const double kLogamValue = 1000;
const double kGopekValue = 500;

/// Closes the keyboard for good. A plain unfocus() lets the field take the
/// focus back, keyboard and all, once a sheet or dialog on top is closed.
void dropFocus(BuildContext context) => FocusScope.of(context).requestFocus(FocusNode());

/// Page of an entry form: date in the app bar, [bar] fixed at the bottom.
class FormPage extends StatelessWidget {
  final String title;

  /// Null for a form without a date.
  final DateTime? date;
  final ValueChanged<DateTime>? onDate;

  /// Last day that can be picked; tomorrow when left out.
  final DateTime? lastDate;
  final List<Widget> actions;
  final List<Widget> children;
  final Widget bar;

  const FormPage({
    super.key,
    required this.title,
    this.date,
    this.onDate,
    this.lastDate,
    this.actions = const [],
    required this.children,
    required this.bar,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            if (date case final date?)
              TextButton.icon(
                onPressed: () => _pickDate(context, date),
                icon: const Icon(Icons.calendar_today, size: 15),
                label: Text(formatShortDate(date)),
              ),
            ...actions,
            const SizedBox(width: 8),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
            bar,
          ],
        ),
      );

  Future<void> _pickDate(BuildContext context, DateTime date) async {
    dropFocus(context);
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2015),
      lastDate: lastDate ?? nowWib().add(const Duration(days: 1)),
    );
    if (picked == null || !context.mounted) return;
    onDate?.call(DateTime(picked.year, picked.month, picked.day, date.hour, date.minute));
  }
}

/// Rounded box holding one part of the form.
class FormCard extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final List<Widget> children;

  const FormCard({super.key, this.title, this.trailing, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      // A Material, so taps on what's inside still show their ripple.
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: SizedBox(
                    height: 32,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(title!, style: const TextStyle(fontSize: 15)),
                        ),
                        ?trailing,
                      ],
                    ),
                  ),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Label on the left, amount box on the right.
class MoneyRow extends StatefulWidget {
  final String label;
  final String? hint;
  final TextEditingController controller;

  /// False for a plain count, which never needs the 000 button.
  final bool thousands;

  /// Set together with [onNegative] for an amount that can go below zero.
  final bool negative;
  final ValueChanged<bool>? onNegative;

  const MoneyRow({
    super.key,
    required this.label,
    this.hint,
    required this.controller,
    this.thousands = true,
    this.negative = false,
    this.onNegative,
  });

  @override
  State<MoneyRow> createState() => _MoneyRowState();
}

class _MoneyRowState extends State<MoneyRow> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: 1.5));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(widget.label, style: const TextStyle(fontSize: 15))),
          if (widget.thousands && _focus.hasFocus) ThousandButton(controller: widget.controller),
          if (widget.onNegative != null)
            IconButton(
              tooltip: 'Minus',
              isSelected: widget.negative,
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                foregroundColor: widget.negative ? scheme.onError : scheme.outline,
                backgroundColor: widget.negative ? scheme.error : null,
              ),
              onPressed: () => widget.onNegative!(!widget.negative),
              icon: const Icon(Icons.remove, size: 18),
            ),
          SizedBox(
            width: 150,
            child: TextField(
              key: ValueKey(widget.label),
              controller: widget.controller,
              focusNode: _focus,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.right,
              inputFormatters: [ThousandsSeparatorInputFormatter()],
              style: const TextStyle(fontSize: 15),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: scheme.surface,
                hintText: widget.hint ?? '0',
                hintStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.normal, color: scheme.outline),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                border: border(Colors.transparent),
                enabledBorder: border(Colors.transparent),
                focusedBorder: border(scheme.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Adds "000" to the amount in one tap.
class ThousandButton extends StatelessWidget {
  final TextEditingController controller;

  const ThousandButton({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => appendThreeZeros(controller),
        style: TextButton.styleFrom(minimumSize: const Size(44, 40), padding: EdgeInsets.zero),
        child: const Text('000'),
      );
}

/// The one number every entry needs, big and centered.
class AmountHero extends StatelessWidget {
  final String label;
  final String? caption;
  final Color color;
  final TextEditingController controller;

  const AmountHero({super.key, required this.label, this.caption, required this.color, required this.controller});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Color.lerp(color, Colors.white, 0.7)! : Color.lerp(color, Colors.black, 0.35)!;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.22 : 0.10),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: fg)),
          Row(
            children: [
              // Balances the 000 button so the amount stays centered.
              const SizedBox(width: 44),
              Expanded(
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => TextField(
                    key: ValueKey(label),
                    controller: controller,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    style: TextStyle(
                      fontSize: controller.text.length > 10 ? 25 : 30,
                      color: fg,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      hintText: 'Rp 0',
                      hintStyle: TextStyle(color: fg.withValues(alpha: 0.35)),
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ),
              ThousandButton(controller: controller),
            ],
          ),
          if (caption != null) Text(caption!, style: TextStyle(fontSize: 12, color: fg.withValues(alpha: 0.7))),
        ],
      ),
    );
  }
}

/// Small sliding switch between a few choices.
class PillToggle<T> extends StatelessWidget {
  final Map<T, String> options;
  final T value;

  /// Null locks the current choice.
  final ValueChanged<T>? onChanged;

  const PillToggle({super.key, required this.options, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final keys = options.keys.toList();
    final index = keys.indexOf(value);
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(20)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (index >= 0)
            AnimatedAlign(
              duration: kMotion,
              curve: kMotionCurve,
              alignment: Alignment(keys.length < 2 ? 0 : 2 * index / (keys.length - 1) - 1, 0),
              child: FractionallySizedBox(
                widthFactor: 1 / keys.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: onChanged == null ? 0.5 : 1),
                    borderRadius: BorderRadius.circular(17),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final o in options.entries)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: o.key == value,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onChanged == null ? null : () => onChanged!(o.key),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: kMotion,
                          style: DefaultTextStyle.of(context).style.copyWith(
                                fontSize: 13,
                                color: o.key == value ? scheme.onPrimary : scheme.onSurfaceVariant,
                              ),
                          child: Text(o.value, maxLines: 1),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Label on the left, - count + on the right.
class StepperRow extends StatelessWidget {
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  const StepperRow({super.key, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
          IconButton(
            tooltip: 'Kurangi',
            visualDensity: VisualDensity.compact,
            onPressed: value > 1 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_circle_outline, size: 22),
          ),
          Text('$value', style: const TextStyle(fontSize: 15)),
          IconButton(
            tooltip: 'Tambah',
            visualDensity: VisualDensity.compact,
            onPressed: () => onChanged(value + 1),
            icon: const Icon(Icons.add_circle_outline, size: 22),
          ),
        ],
      );
}

/// Picks a category of [type]; locked when [onChanged] is null.
class CategoryRow extends StatelessWidget {
  final CategoryModel? category;
  final TxType type;
  final ValueChanged<CategoryModel>? onChanged;

  /// Bought on credit. BBM Grab isn't offered then: the Grab tab treats
  /// those rows as paid from a dompet.
  final bool onCredit;

  const CategoryRow({
    super.key,
    required this.category,
    required this.type,
    required this.onChanged,
    this.onCredit = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final category = this.category;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onChanged == null
          ? null
          : () async {
              dropFocus(context);
              final picked = await showCategoryPicker(context, type, exclude: onCredit ? const {'bensin_grab'} : const {});
              if (picked != null) onChanged!(picked);
            },
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            const Text('Kategori', style: TextStyle(fontSize: 15)),
            const SizedBox(width: 16),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (category != null) ...[
                    Icon(iconFromCodePoint(category.iconCodePoint), size: 18, color: Color(category.colorValue)),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      category?.name ?? 'Pilih',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, color: category == null ? scheme.outline : null),
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 22, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// Label on the left, dompet picker on the right.
class WalletRow extends StatelessWidget {
  final String label;
  final List<WalletModel> wallets;
  final String value;
  final ValueChanged<String> onChanged;

  const WalletRow({
    super.key,
    this.label = 'Dompet',
    required this.wallets,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
          SizedBox(
            width: 170,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: wallets.any((w) => w.id == value) ? value : null,
                isExpanded: true,
                alignment: AlignmentDirectional.centerEnd,
                borderRadius: BorderRadius.circular(14),
                items: [
                  for (final w in wallets)
                    DropdownMenuItem(
                      value: w.id,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        w.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) onChanged(v);
                },
              ),
            ),
          ),
        ],
      );
}

/// Counts coins to move out of Cash, one tap per coin.
class CoinFields extends StatelessWidget {
  final int logam;
  final int gopek;
  final void Function(int logam, int gopek) onChanged;

  const CoinFields({super.key, required this.logam, required this.gopek, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        Expanded(
          child: _coinTile(
            icon: Icons.monetization_on_outlined,
            label: 'Logam',
            valueLabel: 'Rp${formatPlainThousands(kLogamValue)}',
            count: logam,
            color: color,
            onTap: () => onChanged(logam + 1, gopek),
            onReset: logam > 0 ? () => onChanged(0, gopek) : null,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _coinTile(
            icon: Icons.paid_outlined,
            label: 'Gopek',
            valueLabel: 'Rp${formatPlainThousands(kGopekValue)}',
            count: gopek,
            color: color,
            onTap: () => onChanged(logam, gopek + 1),
            onReset: gopek > 0 ? () => onChanged(logam, 0) : null,
          ),
        ),
      ],
    );
  }
}

/// A slim tappable "coin" tile — each tap adds one coin to the count.
/// A small "x" appears once [count] >
/// 0 to reset it back to zero in one tap instead of tapping the tile
/// itself down one at a time.
Widget _coinTile({
  required IconData icon,
  required String label,
  required String valueLabel,
  required int count,
  required Color color,
  required VoidCallback onTap,
  required VoidCallback? onReset,
}) {
  final active = count > 0;
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      decoration: BoxDecoration(
        color: active ? color.withValues(alpha: 0.12) : null,
        border: Border.all(color: active ? color : Colors.grey.shade400),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: active ? color : Colors.grey),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: TextStyle(fontSize: 13, color: active ? color : null)),
                Text(valueLabel, style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ],
            ),
          ),
          Text(
            '$count',
            style: TextStyle(fontSize: 15, color: active ? color : Colors.grey),
          ),
          if (onReset != null) ...[
            const SizedBox(width: 2),
            InkWell(
              onTap: onReset,
              customBorder: const CircleBorder(),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.close, size: 14, color: Colors.grey),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Text box in the style of [MoneyRow].
class FormTextField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final TextCapitalization textCapitalization;

  const FormTextField({
    super.key,
    this.label = 'Catatan',
    required this.controller,
    this.focusNode,
    this.textCapitalization = TextCapitalization.sentences,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: TextField(
          key: ValueKey(label),
          controller: controller,
          focusNode: focusNode,
          textCapitalization: textCapitalization,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Theme.of(context).colorScheme.surface,
            hintText: label,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
      );
}

/// Opens an optional part of the form. Closing it should clear that part,
/// so nothing hidden gets saved.
class ExtraChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool open;
  final ValueChanged<bool>? onChanged;

  const ExtraChip({super.key, required this.label, required this.icon, required this.open, required this.onChanged});

  @override
  Widget build(BuildContext context) => FilterChip(
        avatar: Icon(open ? Icons.close : icon, size: 16),
        label: Text(label),
        selected: open,
        showCheckmark: false,
        shape: const StadiumBorder(),
        onSelected: onChanged,
      );
}

/// The row of [ExtraChip]s.
class ExtraChips extends StatelessWidget {
  final List<Widget> children;

  const ExtraChips({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(spacing: 8, runSpacing: 4, children: children),
      );
}

/// Slides [child] open and shut.
class Reveal extends StatelessWidget {
  final bool open;
  final Widget Function() child;

  const Reveal({super.key, required this.open, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: open ? child() : const SizedBox(width: double.infinity),
      );
}

/// Small remark under a row.
class FormHint extends StatelessWidget {
  final String text;
  final Color? color;

  const FormHint(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text(
          text,
          textAlign: TextAlign.right,
          style: TextStyle(fontSize: 12, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
}

/// Save button fixed at the bottom. With a [value], the result is shown
/// next to it, and tapping that opens [details].
class SaveBar extends StatefulWidget {
  /// What's still missing; null when the form can be saved.
  final String? problem;
  final String label;
  final double? value;
  final Widget Function()? details;
  final Future<void> Function() onSave;

  const SaveBar({
    super.key,
    required this.problem,
    this.label = 'Bersih',
    this.value,
    this.details,
    required this.onSave,
  });

  @override
  State<SaveBar> createState() => _SaveBarState();
}

class _SaveBarState extends State<SaveBar> {
  /// Set while saving, so a double tap can't record the same thing twice.
  bool _saving = false;

  Future<void> _save() async {
    // The button stays tappable until the next frame.
    if (_saving) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final route = ModalRoute.of(context);
    setState(() => _saving = true);
    try {
      await widget.onSave();
      // Only a form that saved closes itself; a refused one stays open.
      if (route != null && !route.isActive && overlay.mounted) showSavedMark(overlay);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showDetails() {
    dropFocus(context);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: widget.details!(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final problem = widget.problem;
    final value = widget.value;
    final canOpen = problem == null && widget.details != null;
    final onPressed = problem == null && !_saving ? _save : null;
    return Material(
      color: scheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: value == null
              ? PressScale(
                  child: FilledButton(
                    onPressed: onPressed,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    child: Text(problem ?? 'Simpan'),
                  ),
                )
              : Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: canOpen ? _showDetails : null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    problem ?? widget.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                                  ),
                                ),
                                if (canOpen) Icon(Icons.expand_less, size: 16, color: scheme.onSurfaceVariant),
                              ],
                            ),
                            AnimatedAmount(
                              value,
                              format: (v) => v < 0 ? '-${formatRupiah(-v)}' : formatRupiah(v),
                              style: TextStyle(
                                fontSize: 18,
                                color: problem == null ? null : scheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    PressScale(
                      child: FilledButton(
                        onPressed: onPressed,
                        style: FilledButton.styleFrom(minimumSize: const Size(130, 50)),
                        child: const Text('Simpan'),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

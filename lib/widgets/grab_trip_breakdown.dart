import 'package:flutter/material.dart';
import '../models/category_model.dart';
import '../models/food_order.dart';
import '../utils/currency_formatter.dart';
import '../utils/grouping.dart';
import 'entry_list.dart';

/// A GrabBike trip still being typed in.
typedef BikePreview = ({double ongkos, String? hint, double tip, double admin, double cash, double coins, double saldo});

/// How a Grab trip's money adds up, shown when its row is tapped — one box
/// per question: what was ordered, what was earned, which dompet moved.
class GrabTripBreakdown extends StatelessWidget {
  final DisplayEntry? entry;
  final FoodOrder? order;
  final BikePreview? bike;

  const GrabTripBreakdown({super.key, required DisplayEntry this.entry})
      : order = null,
        bike = null;

  /// For a GrabFood order still being typed in.
  const GrabTripBreakdown.order(FoodOrder this.order, {super.key})
      : entry = null,
        bike = null;

  const GrabTripBreakdown.bike(BikePreview this.bike, {super.key})
      : entry = null,
        order = null;

  @override
  Widget build(BuildContext context) {
    final foodData = entry?.primary.foodData;
    final food = order ?? (foodData == null ? null : FoodOrder.decode(foodData));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: bike != null
          ? _preview(context, bike!)
          : food != null
              ? _food(context, food)
              : _bike(context, entry!),
    );
  }

  List<Widget> _food(BuildContext context, FoodOrder o) {
    final tip = o.cashTip + o.appTip;
    final parkirBack = o.parkirFromSistem + o.parkirFromTunai;
    final parkirBy = o.parkirBy == ParkirReimburse.sistem ? 'sistem' : 'tunai';
    return [
      _section(context, 'Pesanan', trailing: '${o.deliveries.length} antar · ${o.restoCount} resto', [
        for (final (i, d) in o.deliveries.indexed)
          _row(
            context,
            'Antar ${i + 1}',
            d.isCash ? formatRupiah(d.billed) : '',
            pill: _paymentPill(d.isCash),
            hint: d.received != d.billed ? 'Uang diterima ${formatRupiah(d.received)}' : null,
          ),
      ]),
      _section(context, 'Pendapatan', [
        _row(context, 'Ongkos', formatRupiah(o.ongkos)),
        if (tip > 0) _change(context, 'Tip', tip),
        if (o.shortage > 0) _change(context, 'Kurang bayar', -o.shortage),
        if (o.parkir > 0 || parkirBack > 0)
          _change(
            context,
            'Parkir',
            parkirBack - o.parkir,
            hint: 'Dibayar ${formatRupiah(o.parkir)} · '
                '${parkirBack > 0 ? 'diganti $parkirBy ${formatRupiah(parkirBack)}' : 'tidak diganti'}',
          ),
        _total(context, o.net),
      ]),
      _section(context, 'Perubahan Dompet', [
        _change(context, 'Cash', o.cashEffect),
        if (o.coins > 0) _change(context, 'Logam/Gopek', o.coins),
        _change(context, 'Saldo Grab', o.saldoGrabEffect),
      ]),
    ];
  }

  List<Widget> _preview(BuildContext context, BikePreview b) => [
        _section(context, 'Pendapatan', [
          _row(context, 'Ongkos', formatRupiah(b.ongkos), hint: b.hint),
          if (b.tip > 0) _change(context, 'Tip', b.tip),
          if (b.admin > 0) _change(context, 'Potongan Grab', -b.admin),
          _total(context, b.ongkos + b.tip - b.admin),
        ]),
        _section(context, 'Perubahan Dompet', [
          _change(context, 'Cash', b.cash),
          if (b.coins > 0) _change(context, 'Logam/Gopek', b.coins),
          _change(context, 'Saldo Grab', b.saldo),
        ]),
      ];

  List<Widget> _bike(BuildContext context, DisplayEntry entry) {
    double sum(String categoryId) => entry.transactions
        .where((t) => t.categoryId == categoryId && !t.isTransfer)
        .fold(0.0, (s, t) => s + (t.type == TxType.income ? t.amount : -t.amount));
    final fare = entry.primary;
    final tip = sum('tip');
    final admin = sum('biaya_admin');
    return [
      _section(
        context,
        'Pendapatan',
        trailing: entry.isGrabSlot ? '${entry.tripCount} trip' : null,
        [
          _row(
            context,
            'Ongkos',
            formatRupiah(sum('grab')),
            pill: fare.isCash == null ? null : _paymentPill(fare.isCash!),
            hint: fare.isOffline ?? false ? 'Offline' : null,
          ),
          if (tip != 0) _change(context, 'Tip', tip),
          if (admin != 0) _change(context, 'Potongan Grab', admin),
          _total(context, sum('grab') + tip + admin),
        ],
      ),
    ];
  }

  Widget _section(BuildContext context, String title, List<Widget> rows, {String? trailing}) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Row(
              children: [
                Expanded(child: Text(title, style: style)),
                if (trailing != null) Text(trailing, style: style.copyWith(fontWeight: FontWeight.normal)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(14)),
            child: Column(children: rows),
          ),
        ],
      ),
    );
  }

  Widget _total(BuildContext context, double value) => Column(
        children: [
          Divider(height: 10, color: Theme.of(context).colorScheme.outlineVariant),
          _row(context, 'Bersih', formatRupiah(value)),
        ],
      );

  /// A signed amount — green when it adds, red when it takes away.
  Widget _change(BuildContext context, String label, double v, {String? hint}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = v == 0
        ? null
        : v > 0
            ? (dark ? Colors.green.shade300 : Colors.green.shade700)
            : (dark ? Colors.red.shade300 : Colors.red.shade700);
    final sign = v == 0 ? '' : (v > 0 ? '+' : '-');
    return _row(context, label, '$sign${formatRupiah(v.abs())}', hint: hint, valueColor: color);
  }

  Widget _paymentPill(bool isCash) =>
      isCash ? const SolidPill('Tunai', Colors.green) : const SolidPill('Non-Tunai', Colors.blue);

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    String? hint,
    Widget? pill,
    Color? valueColor,
  }) {
    const size = 15.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        style: TextStyle(fontSize: size),
                      ),
                    ),
                    if (pill != null) ...[const SizedBox(width: 8), pill],
                  ],
                ),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      hint,
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: size,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

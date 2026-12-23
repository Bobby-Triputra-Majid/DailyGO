import 'package:flutter/material.dart';
import '../../models/food_order.dart';
import '../../utils/currency_formatter.dart';
import '../../widgets/form_parts.dart';
import 'food_form_controller.dart';

/// Payment (and, for cash, the amounts) of one delivery point.
class DeliveryFields extends StatelessWidget {
  final FoodFormController form;
  final int index;

  const DeliveryFields({super.key, required this.form, required this.index});

  @override
  Widget build(BuildContext context) {
    final d = form.deliveries[index];
    final value = d.value;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 62,
              child: Text('Antar ${index + 1}', style: const TextStyle(fontSize: 15)),
            ),
            Expanded(
              child: PillToggle<bool>(
                options: const {true: 'Tunai', false: 'Non-Tunai'},
                value: d.isCash,
                onChanged: (v) => form.update(() => d.isCash = v),
              ),
            ),
            if (form.deliveries.length > 1)
              IconButton(
                tooltip: 'Hapus titik antar',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => form.removeDelivery(d),
              ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: !d.isCash
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 4),
                    MoneyRow(label: 'Tagihan', controller: d.billed),
                    MoneyRow(label: 'Uang Diterima', hint: 'Pas', controller: d.received),
                    // Spelled out so change given back isn't booked as a tip.
                    if (value.tip > 0)
                      FormHint('Lebih ${formatRupiah(value.tip)} dicatat sebagai tip', color: Colors.green.shade700),
                    if (value.shortage > 0) FormHint('Kurang ${formatRupiah(value.shortage)}', color: scheme.error),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Every delivery point, then "+ Antar" and the restaurant count.
class DeliveryList extends StatelessWidget {
  final FoodFormController form;

  const DeliveryList({super.key, required this.form});

  @override
  Widget build(BuildContext context) {
    final line = Divider(height: 20, color: Theme.of(context).colorScheme.outlineVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < form.deliveries.length; i++) ...[
          DeliveryFields(key: ObjectKey(form.deliveries[i]), form: form, index: i),
          line,
        ],
        Row(
          children: [
            TextButton.icon(
              onPressed: form.addDelivery,
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Antar'),
            ),
            const Spacer(),
            const Text('Resto', style: TextStyle(fontSize: 15)),
            IconButton(
              tooltip: 'Kurangi resto',
              visualDensity: VisualDensity.compact,
              onPressed: form.restoCount > 1 ? () => form.update(() => form.restoCount--) : null,
              icon: const Icon(Icons.remove_circle_outline, size: 22),
            ),
            Text('${form.restoCount}', style: const TextStyle(fontSize: 15)),
            IconButton(
              tooltip: 'Tambah resto',
              visualDensity: VisualDensity.compact,
              onPressed: () => form.update(() => form.restoCount++),
              icon: const Icon(Icons.add_circle_outline, size: 22),
            ),
          ],
        ),
      ],
    );
  }
}

class ParkirFields extends StatelessWidget {
  final FoodFormController form;

  const ParkirFields({super.key, required this.form});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyRow(label: 'Dibayar', controller: form.parkir),
          if (form.parkirBy != ParkirReimburse.tidak)
            MoneyRow(label: 'Diganti', hint: 'Sama', controller: form.parkirGanti),
          const SizedBox(height: 6),
          PillToggle<ParkirReimburse>(
            options: const {
              ParkirReimburse.sistem: 'Sistem',
              ParkirReimburse.tunai: 'Tunai',
              ParkirReimburse.tidak: 'Tidak diganti',
            },
            value: form.parkirBy,
            onChanged: (v) => form.update(() => form.parkirBy = v),
          ),
        ],
      );
}

class TipFields extends StatelessWidget {
  final FoodFormController form;

  const TipFields({super.key, required this.form});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyRow(label: 'Tip', controller: form.tip),
          const SizedBox(height: 6),
          PillToggle<bool>(
            options: const {false: 'Saldo Grab', true: 'Cash'},
            value: form.tipIsCash,
            onChanged: (v) => form.update(() => form.tipIsCash = v),
          ),
        ],
      );
}

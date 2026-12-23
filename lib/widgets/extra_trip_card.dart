import 'package:flutter/material.dart';
import '../providers/finance_provider.dart';
import '../utils/currency_formatter.dart';
import 'amount_field.dart';
import 'form_parts.dart';
import 'grab_trip_breakdown.dart';

enum BikePay { tunai, nonTunai, offline }

/// A further trip typed in under the main one of the Bike form; saved as its
/// own row.
class ExtraTrip {
  final net = TextEditingController();
  final billed = TextEditingController();
  final received = TextEditingController();
  final focus = FocusNode();
  BikePay pay;

  /// Folding away after ×; no longer counted.
  bool removed = false;

  ExtraTrip(this.pay, VoidCallback onChanged) {
    for (final c in [net, billed, received]) {
      c.addListener(onChanged);
    }
  }

  bool get isTunai => pay == BikePay.tunai;
  double get netAmount => parseFormattedAmount(net.text);

  /// Same rules as the main trip: a blank Tagihan is the same as Uang Bersih,
  /// and a blank Uang Diterima means it was paid exactly.
  double get fare {
    final b = isTunai ? parseFormattedAmount(billed.text) : 0.0;
    return b > 0 ? b : netAmount;
  }

  double get receivedAmount {
    final r = isTunai ? parseFormattedAmount(received.text) : 0.0;
    return r > 0 ? r : fare;
  }

  /// Left empty, so it isn't saved.
  bool get isBlank => netAmount <= 0 && (!isTunai || (billed.text.isEmpty && received.text.isEmpty));

  /// What [FinanceProvider.addGrabTrip] will book for this trip.
  BikePreview get preview {
    if (pay == BikePay.offline) {
      return (ongkos: fare, hint: null, tip: 0, admin: 0, cash: fare, coins: 0, saldo: 0);
    }
    final (ongkos, tip) = FinanceProvider.resolveFareAndTip(fare, receivedAmount);
    if (!isTunai) return (ongkos: ongkos, hint: null, tip: tip, admin: 0, cash: 0, coins: 0, saldo: ongkos + tip);
    final topUp = (kGrabMinimumFare - fare).clamp(0.0, kGrabMinimumFare);
    final admin = (ongkos - netAmount).clamp(0.0, double.infinity);
    return (
      ongkos: ongkos,
      hint: null,
      tip: tip,
      admin: admin,
      cash: ongkos + tip - topUp,
      coins: 0,
      saldo: topUp - admin,
    );
  }

  void dispose() {
    for (final c in [net, billed, received]) {
      c.dispose();
    }
    focus.dispose();
  }
}

class ExtraTripCard extends StatelessWidget {
  final int number;
  final ExtraTrip trip;
  final ValueChanged<BikePay> onPay;
  final VoidCallback onRemove;

  const ExtraTripCard({
    super.key,
    required this.number,
    required this.trip,
    required this.onPay,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final filled = trip.netAmount > 0;
    final tip = trip.preview.tip;
    return FormCard(
      title: 'Trip $number',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 208,
            child: PillToggle<BikePay>(
              options: const {BikePay.tunai: 'Tunai', BikePay.nonTunai: 'Non-Tunai', BikePay.offline: 'Offline'},
              value: trip.pay,
              onChanged: onPay,
            ),
          ),
          SizedBox(
            width: 32,
            child: IconButton(
              tooltip: 'Hapus Trip $number',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.close, size: 18),
              onPressed: onRemove,
            ),
          ),
        ],
      ),
      children: [
        Row(
          children: [
            _field('Bersih', trip.net, focus: trip.focus),
            if (trip.isTunai) ...[
              const SizedBox(width: 12),
              _field('Tagihan', trip.billed, hint: 'Sama'),
              const SizedBox(width: 12),
              _field('Diterima', trip.received, hint: 'Pas'),
            ],
          ],
        ),
        // Spelled out so change given back isn't booked as a tip.
        if (filled && tip > 0)
          FormHint('Lebih ${formatRupiah(tip)} dicatat sebagai tip', color: Colors.green.shade700),
        if (filled && trip.receivedAmount < trip.fare)
          FormHint(
            'Kurang ${formatRupiah(trip.fare - trip.receivedAmount)}',
            color: Theme.of(context).colorScheme.error,
          ),
      ],
    );
  }

  Widget _field(String label, TextEditingController controller, {String hint = '0', FocusNode? focus}) => Expanded(
        child: TextField(
          key: ValueKey('$label $number'),
          controller: controller,
          focusNode: focus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          inputFormatters: [ThousandsSeparatorInputFormatter()],
          decoration: InputDecoration(
            isDense: true,
            labelText: label,
            hintText: hint,
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
        ),
      );
}

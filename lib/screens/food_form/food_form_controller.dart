import 'package:flutter/material.dart';
import '../../models/food_order.dart';
import '../../models/transaction_model.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/date_period.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/form_parts.dart';

/// One delivery point being typed in.
class DeliveryInput {
  bool isCash;
  final billed = TextEditingController();
  final received = TextEditingController();

  DeliveryInput({this.isCash = true});

  FoodDelivery get value {
    if (!isCash) return const FoodDelivery.nonCash();
    final b = parseFormattedAmount(billed.text);
    final r = parseFormattedAmount(received.text);
    // Left blank = paid exactly.
    return FoodDelivery.cash(billed: b, received: r > 0 ? r : b);
  }

  void dispose() {
    billed.dispose();
    received.dispose();
  }
}

/// Everything typed into the GrabFood form.
class FoodFormController extends ChangeNotifier {
  final ongkos = TextEditingController();
  final parkir = TextEditingController();
  final parkirGanti = TextEditingController();
  final tip = TextEditingController();
  final note = TextEditingController();
  final List<DeliveryInput> deliveries = [];
  int restoCount = 1;
  int logamCount = 0;
  int gopekCount = 0;
  ParkirReimburse parkirBy = ParkirReimburse.sistem;
  bool tipIsCash = false;
  DateTime date = nowWib();

  FoodFormController([TransactionModel? main]) {
    final data = main?.foodData;
    if (data == null) {
      deliveries.add(_listen(DeliveryInput()));
    } else {
      final o = FoodOrder.decode(data);
      restoCount = o.restoCount;
      ongkos.text = formatPlainThousands(o.ongkos);
      if (o.parkir > 0) parkir.text = formatPlainThousands(o.parkir);
      if (o.parkirGanti != null) parkirGanti.text = formatPlainThousands(o.parkirGanti!);
      parkirBy = o.parkirBy;
      if (o.extraTip > 0) tip.text = formatPlainThousands(o.extraTip);
      tipIsCash = o.extraTipIsCash;
      logamCount = (o.logam / kLogamValue).round();
      gopekCount = (o.gopek / kGopekValue).round();
      date = main!.date;
      note.text = main.note ?? '';
      for (final d in o.deliveries) {
        final input = DeliveryInput(isCash: d.isCash);
        if (d.isCash) {
          input.billed.text = formatPlainThousands(d.billed);
          if (d.received != d.billed) input.received.text = formatPlainThousands(d.received);
        }
        deliveries.add(_listen(input));
      }
    }
    for (final c in [ongkos, parkir, parkirGanti, tip]) {
      c.addListener(notifyListeners);
    }
  }

  DeliveryInput _listen(DeliveryInput d) {
    d.billed.addListener(notifyListeners);
    d.received.addListener(notifyListeners);
    return d;
  }

  /// Applies [change] and rebuilds the form.
  void update(VoidCallback change) {
    change();
    notifyListeners();
  }

  void addDelivery() => update(() => deliveries.add(_listen(DeliveryInput())));

  void removeDelivery(DeliveryInput d) {
    update(() => deliveries.remove(d));
    // Its fields are still mounted until this frame ends.
    WidgetsBinding.instance.addPostFrameCallback((_) => d.dispose());
  }

  void clearParkir() {
    parkir.clear();
    parkirGanti.clear();
    update(() => parkirBy = ParkirReimburse.sistem);
  }

  void clearTip() {
    tip.clear();
    update(() => tipIsCash = false);
  }

  void clearCoins() => update(() => logamCount = gopekCount = 0);

  FoodOrder get order {
    final ganti = parseFormattedAmount(parkirGanti.text);
    return FoodOrder(
      restoCount: restoCount,
      deliveries: [for (final d in deliveries) d.value],
      ongkos: parseFormattedAmount(ongkos.text),
      parkir: parseFormattedAmount(parkir.text),
      // Left blank = paid back exactly what was paid.
      parkirGanti: parkirBy != ParkirReimburse.tidak && ganti > 0 ? ganti : null,
      parkirBy: parkirBy,
      extraTip: parseFormattedAmount(tip.text),
      extraTipIsCash: tipIsCash,
      logam: logamCount * kLogamValue,
      gopek: gopekCount * kGopekValue,
    );
  }

  /// What's still missing among the deliveries, null when complete.
  String? get orderProblem {
    for (final (i, d) in deliveries.indexed) {
      if (d.isCash && d.value.billed <= 0) return 'Isi tagihan Antar ${i + 1}';
    }
    return null;
  }

  /// What's still missing in the money part, null when complete.
  String? get moneyProblem {
    final o = order;
    if (o.ongkos <= 0) return 'Isi ongkos bersih';
    if (o.coins > o.cashReceived) return 'Koin melebihi uang tunai';
    return null;
  }

  String? get problem => moneyProblem ?? orderProblem;

  @override
  void dispose() {
    for (final c in [ongkos, parkir, parkirGanti, tip, note]) {
      c.dispose();
    }
    for (final d in deliveries) {
      d.dispose();
    }
    super.dispose();
  }
}

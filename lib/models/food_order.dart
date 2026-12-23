import 'dart:convert';

/// Who paid back the parking money the driver fronted at the restaurant.
enum ParkirReimburse {
  /// Included in what Grab credits for the trip.
  sistem,

  /// Handed back in cash (by the customer or restaurant).
  tunai,

  /// Never paid back — a real cost.
  tidak,
}

/// One delivery point (customer) of a GrabFood trip.
class FoodDelivery {
  final bool isCash;

  /// Cash only — the bill, which Grab takes from the driver's credit.
  final double billed;

  /// Cash only — what the customer actually handed over.
  final double received;

  const FoodDelivery.nonCash()
      : isCash = false,
        billed = 0,
        received = 0;
  const FoodDelivery.cash({required this.billed, required this.received}) : isCash = true;

  double get tip => received > billed ? received - billed : 0;
  double get shortage => received < billed ? billed - received : 0;
}

/// Everything typed in for one GrabFood trip — possibly a combined order
/// (several restaurants and/or customers, one single payout). Kept as JSON
/// on the trip's main row so it can be edited later.
class FoodOrder {
  final int restoCount;
  final List<FoodDelivery> deliveries;

  /// Net fare for the whole trip, without any parking money.
  final double ongkos;

  /// Parking actually paid at the restaurant.
  final double parkir;

  /// Parking paid back, when it differs from [parkir] — e.g. Grab pays a
  /// flat 2.000 while the restaurant only charged 1.000. Null = the same.
  final double? parkirGanti;
  final ParkirReimburse parkirBy;

  /// Tip besides the extra cash of cash customers.
  final double extraTip;
  final bool extraTipIsCash;

  /// Part of the cash received that goes to the coin-jar dompets.
  final double logam;
  final double gopek;

  const FoodOrder({
    this.restoCount = 1,
    required this.deliveries,
    required this.ongkos,
    this.parkir = 0,
    this.parkirGanti,
    this.parkirBy = ParkirReimburse.sistem,
    this.extraTip = 0,
    this.extraTipIsCash = false,
    this.logam = 0,
    this.gopek = 0,
  });

  Iterable<FoodDelivery> get _cash => deliveries.where((d) => d.isCash);

  double get _parkirBack => parkirBy == ParkirReimburse.tidak ? 0 : (parkirGanti ?? parkir);
  double get parkirFromSistem => parkirBy == ParkirReimburse.sistem ? _parkirBack : 0;
  double get parkirFromTunai => parkirBy == ParkirReimburse.tunai ? _parkirBack : 0;

  /// Everything Grab credits for the trip: fare plus parking it pays back.
  double get payout => ongkos + parkirFromSistem;
  double get billedCash => _cash.fold(0.0, (s, d) => s + d.billed);
  double get cashTip => _cash.fold(0.0, (s, d) => s + d.tip) + (extraTipIsCash ? extraTip : 0);
  double get appTip => extraTipIsCash ? 0 : extraTip;
  double get shortage => _cash.fold(0.0, (s, d) => s + d.shortage);

  /// Parking not (fully) paid back — a cost.
  double get parkirCost => parkir > _parkirBack ? parkir - _parkirBack : 0;

  /// Parking paid back above what it cost — earned.
  double get parkirSurplus => _parkirBack > parkir ? _parkirBack - parkir : 0;

  double get coins => logam + gopek;

  /// Physical cash handed over on this trip — the most [coins] can be.
  double get cashReceived => billedCash - shortage + cashTip + parkirFromTunai;

  /// Net effect on each dompet and on earnings.
  double get cashEffect => cashReceived - parkir - coins;
  double get saldoGrabEffect => payout - billedCash + appTip;
  double get net => ongkos + cashTip + appTip - shortage - parkirCost + parkirSurplus;

  bool get isValid =>
      deliveries.isNotEmpty && ongkos > 0 && coins <= cashReceived && _cash.every((d) => d.billed > 0);

  String encode() => jsonEncode({
        'resto': restoCount,
        'antar': [
          for (final d in deliveries) {'tunai': d.isCash, 'tagihan': d.billed, 'diterima': d.received},
        ],
        'ongkos': ongkos,
        'parkir': parkir,
        'parkirGanti': parkirGanti,
        'parkirBy': parkirBy.name,
        'tip': extraTip,
        'tipTunai': extraTipIsCash,
        'logam': logam,
        'gopek': gopek,
      });

  factory FoodOrder.decode(String source) {
    final m = jsonDecode(source) as Map<String, dynamic>;
    final parkir = (m['parkir'] as num).toDouble();
    final parkirGanti = (m['parkirGanti'] as num?)?.toDouble();
    final parkirBy = ParkirReimburse.values.byName(m['parkirBy'] as String);
    // Older entries stored the total including parking paid back by Grab.
    final ongkos = (m['ongkos'] as num?)?.toDouble() ??
        (m['payout'] as num).toDouble() - (parkirBy == ParkirReimburse.sistem ? parkirGanti ?? parkir : 0);
    return FoodOrder(
      restoCount: m['resto'] as int,
      deliveries: [
        for (final d in (m['antar'] as List).cast<Map<String, dynamic>>())
          d['tunai'] as bool
              ? FoodDelivery.cash(
                  billed: (d['tagihan'] as num).toDouble(), received: (d['diterima'] as num).toDouble())
              : const FoodDelivery.nonCash(),
      ],
      ongkos: ongkos,
      parkir: parkir,
      parkirGanti: parkirGanti,
      parkirBy: parkirBy,
      extraTip: (m['tip'] as num).toDouble(),
      extraTipIsCash: m['tipTunai'] as bool,
      logam: (m['logam'] as num? ?? 0).toDouble(),
      gopek: (m['gopek'] as num? ?? 0).toDouble(),
    );
  }
}

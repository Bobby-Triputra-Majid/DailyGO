import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../providers/finance_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import '../widgets/amount_field.dart';
import '../widgets/extra_trip_card.dart';
import '../widgets/form_parts.dart';
import '../widgets/grab_trip_breakdown.dart';
import '../widgets/motion.dart';
import 'grab_slot_form.dart';

/// Quick-entry screen for a Grab trip.
///
/// - Tunai (cash): driver types what the trip earned ("Uang Bersih"), and
///   if they differ, what was billed and handed over; any extra cash (e.g. billed 7.000, given 7.700, no
///   change given back) is booked as a Tip.
/// - Non-Tunai (cashless): there's no separate billing step — the app
///   just records exactly what was received — so this just asks for
///   that amount, plus an optional manual Tip field (left blank = 0)
///   for any in-app tip Grab reports separately.
/// - Grab guarantees a minimum fare ([kGrabMinimumFare]). If the billed
///   amount is below that, the recorded "Ongkos Grab" is topped up to the
///   minimum automatically — this isn't a tip or a bonus, it's just how
///   Grab's payout works.
/// - Tunai trips can also have a system cut that isn't visible in the
///   cash itself — e.g. billed 16.000, customer hands over 17.000 cash,
///   but Grab's system only credits 14.000 as the fare. The gap
///   to "Uang Bersih" is booked as Grab's cut from Saldo Grab, while the
///   Tip (here, 1.000 — 17.000 minus the 16.000 billed) is still worked
///   out from the cash alone.
///
/// Saving the trip returns to the previous screen right away.
/// Tunai/Non-Tunai/Offline is a single choice — Offline (flagged down
/// directly) is always paid in cash and never goes through Grab's own
/// billing (no minimum fare guarantee, no system cut), so it uses the
/// same simple amount+Tip form as Non-Tunai but still routes money like
/// Tunai.
enum _TripType { tunai, nonTunai, offline }

class GrabEntryScreen extends StatefulWidget {
  /// When set, edits this trip in place (same fare/tip transaction ids,
  /// same groupId) instead of recording a brand-new one.
  final DisplayEntry? existing;

  const GrabEntryScreen({super.key, this.existing});

  @override
  State<GrabEntryScreen> createState() => _GrabEntryScreenState();
}

class _GrabEntryScreenState extends State<GrabEntryScreen> {
  /// The big field: Uang Bersih, what the trip really earned.
  final _mainCtrl = TextEditingController();
  final _receivedCtrl = TextEditingController();
  final _billedCtrl = TextEditingController();
  final _nonTunaiTipCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  DateTime _date = nowWib();
  _TripType _tripType = _TripType.tunai;

  /// Offline is always cash — there's no in-app non-cash channel for a
  /// trip that never touched the app. Otherwise follows the chosen type.
  bool get _isCash => _tripType != _TripType.nonTunai;

  bool get _isOffline => _tripType == _TripType.offline;

  /// Whether to show the Tunai-specific fields (billed/received/quick
  /// chips/Uang Bersih) — only for a cash trip that went through the
  /// app. Offline is cash too, but skips all of that (no separate
  /// billing step, no minimum fare, no system cut), so it uses the same
  /// simple amount+Tip form as Non-Tunai.
  bool get _showTunaiFields => _tripType == _TripType.tunai;

  /// Non-tunai/Offline only — whether the Tip itself was handed over as physical
  /// cash (goes to dompet Cash) or through the app like the fare (goes
  /// to dompet Saldo Grab, pending withdrawal like the rest of the trip).
  bool _tipIsCash = false;

  /// New trips only (cash ones) — tapping the Logam/Gopek tile below adds
  /// one coin each tap. A non-zero count here splits part of the cash just
  /// collected off into the Logam/Gopek coin-jar wallets via an ordinary
  /// dompet transfer right after the trip is saved, so Cash only ends up
  /// holding what's left as paper money. See [_coinTotal].
  int _logamCount = 0;
  int _gopekCount = 0;

  bool get _pisahkanKoin => _isCash && (_logamCount > 0 || _gopekCount > 0);

  bool get _isEdit => widget.existing != null;

  // Which optional parts are open.
  bool _tipOpen = false;
  bool _koinOpen = false;
  bool _catatanOpen = false;

  /// A whole time block of trips entered as one row (see [GrabSlotForm])
  /// instead of trip by trip. Fixed by the entry itself when editing.
  bool _slotMode = false;

  /// New trips only: more trips saved together with this one, each as its
  /// own row.
  final _extras = <ExtraTrip>[];

  Iterable<ExtraTrip> get _activeExtras => _extras.where((t) => !t.removed);

  Iterable<ExtraTrip> get _filledExtras => _activeExtras.where((t) => !t.isBlank);

  /// The trip's existing tip transaction, if it had one — null for a
  /// brand-new trip, or an edited trip that never had a tip.
  TransactionModel? get _existingTip {
    final existing = widget.existing;
    if (existing == null) return null;
    for (final t in existing.transactions) {
      if (t.categoryId == 'tip') return t;
    }
    return null;
  }

  /// The trip's "Biaya Admin Grab" row, if it had one — Grab's commission
  /// on a cash trip with a known system cut (see
  /// [FinanceProvider.addGrabTrip]).
  TransactionModel? get _existingAdminFee {
    final existing = widget.existing;
    if (existing == null) return null;
    for (final t in existing.transactions) {
      if (t.categoryId == 'biaya_admin') return t;
    }
    return null;
  }

  /// The trip's minimum-fare top-up row, if it had one — the other
  /// 'grab'-category transaction in the group besides the fare itself
  /// (which [existing.primary] always resolves to; see
  /// [DisplayEntry.primary]).
  TransactionModel? get _existingTopUp {
    final existing = widget.existing;
    if (existing == null) return null;
    final fareId = existing.primary.id;
    for (final t in existing.transactions) {
      if (t.categoryId == 'grab' && t.id != fareId) return t;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null && existing.isGrabSlot) {
      _slotMode = true;
      return;
    }
    if (existing != null) {
      final fare = existing.primary;
      final billedFare = fare.billedAmount ?? fare.amount;
      final tipAmount = _existingTip?.amount ?? 0;
      // Older trips saved before this field existed don't have it — fall
      // back to the old (shortage-unaware) reconstruction for those.
      final receivedAmount = fare.receivedAmount ?? (billedFare + tipAmount);
      if (fare.isOffline ?? false) {
        _tripType = _TripType.offline;
      } else {
        _tripType = (fare.isCash ?? true) ? _TripType.tunai : _TripType.nonTunai;
      }
      _date = fare.date;
      _noteCtrl.text = fare.note ?? '';
      if (_showTunaiFields) {
        _billedCtrl.text = formatPlainThousands(billedFare);
        if (receivedAmount != billedFare) _receivedCtrl.text = formatPlainThousands(receivedAmount);
        // Without a known cut, all of the fare was the driver's.
        final net = fare.netPayoutAmount ?? FinanceProvider.resolveFareAndTip(billedFare, receivedAmount).$1;
        _mainCtrl.text = formatPlainThousands(net);
      } else {
        _mainCtrl.text = formatPlainThousands(billedFare);
      }
      if (!_showTunaiFields && tipAmount > 0) {
        _nonTunaiTipCtrl.text = formatPlainThousands(tipAmount);
        _tipIsCash = _existingTip?.walletId == kWalletCash;
        _tipOpen = true;
      }
      _catatanOpen = _noteCtrl.text.isNotEmpty;
    }
    for (final c in [_mainCtrl, _receivedCtrl, _billedCtrl, _nonTunaiTipCtrl]) {
      c.addListener(() => setState(() {}));
    }
  }

  double get _main => parseFormattedAmount(_mainCtrl.text);

  /// What the customer was billed. On a Tunai trip it has its own field,
  /// and leaving that blank means Grab took no cut.
  double get _fare {
    final billed = _showTunaiFields ? parseFormattedAmount(_billedCtrl.text) : 0.0;
    return billed > 0 ? billed : _main;
  }

  double get _received => parseFormattedAmount(_receivedCtrl.text);

  /// What to treat as "received" for both the preview and the actual
  /// save — if the field is still empty, assume exact payment (no tip,
  /// no shortage) rather than treating it as the customer paying zero.
  double get _receivedForCalc => _received > 0 ? _received : _fare;

  /// Cash trips only — what Grab's system actually credits as net fare,
  /// when that's less than the billed amount suggests (Grab took a
  /// commission not reflected in the cash handed over). The cash collected (Ongkos Grab +
  /// Tip) is never reduced by this — see [_adminFee] for where the gap
  /// actually gets booked.
  double? get _netPayout => _main > 0 ? _main : null;

  /// Grab's commission on this trip — the gap between the fare actually
  /// booked ([_effectiveFare], which a shortage can top up above the raw
  /// billed amount) and [_netPayout], when known. Booked as a separate
  /// expense from Saldo Grab (not subtracted from the cash fare/tip),
  /// since the full cash was still collected from the passenger. Never
  /// applies to Offline — it never goes through Grab's billing at all.
  double get _adminFee {
    final netPayout = _netPayout;
    if (!_showTunaiFields || netPayout == null) return 0;
    final diff = _effectiveFare - netPayout;
    return diff > 0 ? diff : 0;
  }

  /// Cash trips (through the app) billed below [kGrabMinimumFare] only —
  /// the part of "Ongkos Grab" that's Grab's own top-up to the floor, not
  /// cash the passenger handed over. Booked separately to Saldo Grab so
  /// Cash only ever reflects real money received. Never applies to
  /// Offline — there's no minimum-fare guarantee outside the app.
  double get _topUp {
    if (!_showTunaiFields) return 0;
    final diff = kGrabMinimumFare - _fare;
    return diff > 0 ? diff : 0;
  }

  /// For non-cash/Offline, there's no separate billing step, so [_fare]
  /// is already what was received and the tip is just whatever was typed
  /// in the manual Tip field. For a Tunai trip through the app, the
  /// actual fare/tip split (which accounts for a possible shortage)
  /// comes from the same formula the provider uses to save, so the
  /// preview always matches what's booked.
  double get _effectiveFare {
    if (_showTunaiFields) {
      return FinanceProvider.resolveFareAndTip(_fare, _receivedForCalc).$1;
    }
    // Offline skips the minimum-fare guarantee — that's Grab's system, and
    // an offline trip never goes through it.
    if (_isOffline) return _fare;
    return _fare < kGrabMinimumFare ? kGrabMinimumFare : _fare;
  }

  double get _tip {
    if (_showTunaiFields) {
      return FinanceProvider.resolveFareAndTip(_fare, _receivedForCalc).$2;
    }
    return parseFormattedAmount(_nonTunaiTipCtrl.text);
  }

  double get _logamTotal => _logamCount * kLogamValue;
  double get _gopekTotal => _gopekCount * kGopekValue;
  double get _coinTotal => _logamTotal + _gopekTotal;

  /// What actually lands in Cash from this trip (fare's cash portion plus
  /// tip) — the
  /// most [_coinTotal] can be, since coins can't come from money that was
  /// never physically handed over.
  double get _cashFromThisTrip => _isCash ? (_effectiveFare + _tip - _topUp) : 0;

  bool get _coinExceedsCash => _pisahkanKoin && _coinTotal > _cashFromThisTrip;

  @override
  void dispose() {
    _mainCtrl.dispose();
    _receivedCtrl.dispose();
    _billedCtrl.dispose();
    _nonTunaiTipCtrl.dispose();
    _noteCtrl.dispose();
    for (final t in _extras) {
      t.dispose();
    }
    super.dispose();
  }

  /// Where the money ends up, for the breakdown.
  BikePreview get _preview {
    // Coins split off when the trip was first recorded stay split off.
    final coins = _isEdit
        ? widget.existing!.transactions
            .where((t) => t.isTransfer && (t.walletId == kWalletLogam || t.walletId == kWalletGopek))
            .fold(0.0, (s, t) => s + t.amount)
        : (_pisahkanKoin ? _coinTotal : 0.0);
    final cashTip = _tipIsCash ? _tip : 0.0;
    return (
      ongkos: _effectiveFare,
      hint: _topUp > 0 ? 'Termasuk subsidi ${formatRupiah(_topUp)}' : null,
      tip: _tip,
      admin: _adminFee,
      cash: _isCash ? _cashFromThisTrip - coins : cashTip,
      coins: coins,
      saldo: _isCash ? _topUp - _adminFee : _effectiveFare + _tip - cashTip,
    );
  }

  /// [_preview] plus every extra trip.
  BikePreview get _totalPreview => _filledExtras.map((t) => t.preview).fold(
        _preview,
        (a, b) => (
          ongkos: a.ongkos + b.ongkos,
          hint: a.hint,
          tip: a.tip + b.tip,
          admin: a.admin + b.admin,
          cash: a.cash + b.cash,
          coins: a.coins + b.coins,
          saldo: a.saldo + b.saldo,
        ),
      );

  void _addExtra() {
    final last = _activeExtras.isNotEmpty
        ? _activeExtras.last.pay
        : switch (_tripType) {
            _TripType.tunai => BikePay.tunai,
            _TripType.nonTunai => BikePay.nonTunai,
            _TripType.offline => BikePay.offline,
          };
    setState(() => _extras.add(ExtraTrip(last, () => setState(() {}))));
  }

  void _removeExtra(ExtraTrip trip) {
    setState(() => _extras.remove(trip));
    // Its card still uses the controllers until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => trip.dispose());
  }

  String? get _problem {
    if (_main <= 0) return 'Isi uang bersih';
    if (_coinExceedsCash) return 'Koin melebihi uang tunai';
    for (final (i, t) in _activeExtras.indexed) {
      if (!t.isBlank && t.netAmount <= 0) return 'Isi uang bersih Trip ${i + 2}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_slotMode) {
      return GrabSlotForm(existing: widget.existing, header: _isEdit ? null : _modeSwitcher());
    }
    final scheme = Theme.of(context).colorScheme;
    final total = _totalPreview;
    final shortage = _showTunaiFields && _received > 0 && _received < _fare;

    return FormPage(
      title: _isEdit ? 'Edit GrabBike' : 'GrabBike',
      date: _date,
      onDate: (d) => setState(() => _date = d),
      bar: SaveBar(
        problem: _problem,
        label: _filledExtras.isEmpty ? 'Bersih' : 'Bersih · ${_filledExtras.length + 1} trip',
        value: _main > 0 ? total.ongkos + total.tip - total.admin : 0,
        details: () => GrabTripBreakdown.bike(total),
        onSave: _save,
      ),
      children: [
        if (!_isEdit) ...[_modeSwitcher(), const SizedBox(height: 12)],
        AmountHero(label: 'Uang Bersih', color: Colors.green, controller: _mainCtrl),
        FormCard(
          children: [
            PillToggle<_TripType>(
              options: const {
                _TripType.tunai: 'Tunai',
                _TripType.nonTunai: 'Non-Tunai',
                _TripType.offline: 'Offline',
              },
              value: _tripType,
              onChanged: (v) => setState(() => _tripType = v),
            ),
            Reveal(
              open: _showTunaiFields,
              child: () => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 6),
                  MoneyRow(label: 'Tagihan', hint: 'Sama', controller: _billedCtrl),
                  // Grab paying out more than it billed isn't booked.
                  if (_main > _effectiveFare && !shortage)
                    FormHint('Dihitung ${formatRupiah(_effectiveFare)}, sesuai tagihan', color: scheme.error),
                  MoneyRow(label: 'Uang Diterima', hint: 'Pas', controller: _receivedCtrl),
                  // Spelled out so change given back isn't booked as a tip.
                  if (_fare > 0 && _tip > 0)
                    FormHint('Lebih ${formatRupiah(_tip)} dicatat sebagai tip', color: Colors.green.shade700),
                  if (shortage) FormHint('Kurang ${formatRupiah(_fare - _received)}', color: scheme.error),
                ],
              ),
            ),
          ],
        ),
        ExtraChips(
          children: [
            if (!_showTunaiFields)
              ExtraChip(
                label: 'Tip',
                icon: Icons.card_giftcard,
                open: _tipOpen,
                onChanged: (v) {
                  if (!v) _nonTunaiTipCtrl.clear();
                  setState(() {
                    _tipOpen = v;
                    if (!v) _tipIsCash = false;
                  });
                },
              ),
            if (_isCash && !_isEdit)
              ExtraChip(
                label: 'Koin',
                icon: Icons.monetization_on_outlined,
                open: _koinOpen,
                onChanged: (v) => setState(() {
                  _koinOpen = v;
                  if (!v) _logamCount = _gopekCount = 0;
                }),
              ),
            ExtraChip(
              label: 'Catatan',
              icon: Icons.notes,
              open: _catatanOpen,
              onChanged: (v) {
                if (!v) _noteCtrl.clear();
                setState(() => _catatanOpen = v);
              },
            ),
          ],
        ),
        Reveal(
          open: _tipOpen && !_showTunaiFields,
          child: () => FormCard(
            title: 'Tip',
            children: [
              MoneyRow(label: 'Tip', controller: _nonTunaiTipCtrl),
              // Offline is always cash, so there's no dompet to choose.
              if (!_isOffline) ...[
                const SizedBox(height: 6),
                PillToggle<bool>(
                  options: const {false: 'Saldo Grab', true: 'Cash'},
                  value: _tipIsCash,
                  onChanged: (v) => setState(() => _tipIsCash = v),
                ),
              ],
            ],
          ),
        ),
        Reveal(
          open: _koinOpen && _isCash,
          child: () => FormCard(
            title: 'Pisahkan Koin',
            children: [
              CoinFields(
                logam: _logamCount,
                gopek: _gopekCount,
                onChanged: (logam, gopek) => setState(() {
                  _logamCount = logam;
                  _gopekCount = gopek;
                }),
              ),
            ],
          ),
        ),
        Reveal(open: _catatanOpen, child: () => FormCard(children: [FormTextField(controller: _noteCtrl)])),
        for (final (i, t) in _extras.indexed)
          Collapsible(
            key: ObjectKey(t),
            visible: !t.removed,
            // Ready to type once there's a field to scroll to.
            onShown: () => t.focus.requestFocus(),
            onHidden: () => _removeExtra(t),
            child: ExtraTripCard(
              number: 2 + _extras.take(i).where((e) => !e.removed).length,
              trip: t,
              onPay: (v) => setState(() => t.pay = v),
              onRemove: () {
                dropFocus(context);
                setState(() => t.removed = true);
              },
            ),
          ),
        if (!_isEdit)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              onPressed: _addExtra,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Tambah Trip'),
            ),
          ),
      ],
    );
  }

  /// Mode switch shown at the top of a new entry.
  Widget _modeSwitcher() => PillToggle<bool>(
        options: const {false: 'Trip', true: 'Slot'},
        value: _slotMode,
        onChanged: (v) => setState(() => _slotMode = v),
      );

  Future<void> _save() async {
    final provider = context.read<FinanceProvider>();
    final receivedAmount = _showTunaiFields ? _receivedForCalc : (_fare + _tip);
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
    final netPayoutAmount = _showTunaiFields ? _netPayout : null;

    if (_isEdit) {
      final existing = widget.existing!;
      await provider.updateGrabTrip(
        existingFare: existing.primary,
        groupId: existing.groupId!,
        existingTip: _existingTip,
        existingAdminFee: _existingAdminFee,
        existingTopUp: _existingTopUp,
        fareAmount: _fare,
        receivedAmount: receivedAmount,
        date: _date,
        isCash: _isCash,
        note: note,
        netPayoutAmount: netPayoutAmount,
        tipIsCash: _tipIsCash,
        isOffline: _isOffline,
      );
      if (mounted) Navigator.pop(context);
      return;
    }

    final tripGroupId = await provider.addGrabTrip(
      fareAmount: _fare,
      receivedAmount: receivedAmount,
      date: _date,
      isCash: _isCash,
      note: note,
      netPayoutAmount: netPayoutAmount,
      tipIsCash: _tipIsCash,
      isOffline: _isOffline,
    );
    if (_pisahkanKoin && !_coinExceedsCash) {
      if (_logamTotal > 0) {
        await provider.transferBetweenWallets(
          fromWalletId: kWalletCash,
          toWalletId: kWalletLogam,
          amount: _logamTotal,
          date: _date,
          note: 'Pisahkan uang logam dari trip Grab',
          groupId: tripGroupId,
          groupLabel: 'Trip Grab',
        );
      }
      if (_gopekTotal > 0) {
        await provider.transferBetweenWallets(
          fromWalletId: kWalletCash,
          toWalletId: kWalletGopek,
          amount: _gopekTotal,
          date: _date,
          note: 'Pisahkan uang gopek dari trip Grab',
          groupId: tripGroupId,
          groupLabel: 'Trip Grab',
        );
      }
    }
    for (final (i, t) in _filledExtras.toList().indexed) {
      await provider.addGrabTrip(
        fareAmount: t.fare,
        receivedAmount: t.receivedAmount,
        // A millisecond apart, so the list keeps the order they were typed in.
        date: _date.add(Duration(milliseconds: i + 1)),
        isCash: t.pay != BikePay.nonTunai,
        netPayoutAmount: t.isTunai ? t.netAmount : null,
        tipIsCash: false,
        isOffline: t.pay == BikePay.offline,
      );
    }
    if (mounted) Navigator.pop(context);
  }
}

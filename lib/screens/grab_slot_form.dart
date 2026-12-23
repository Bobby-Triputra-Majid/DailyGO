import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/wallet_model.dart';
import '../providers/finance_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import '../widgets/amount_field.dart';
import '../widgets/form_parts.dart';
import '../widgets/grab_trip_breakdown.dart';

/// "Slot" entry: every trip in one of Grab's time slots entered as a
/// single lump — trip count plus the slot's net total (after Grab's cut)
/// — instead of trip by trip, because Grab's own per-trip Tunai/Non-Tunai
/// label is unreliable. The cash/Saldo Grab split is worked out from the
/// Saldo Grab balance the driver reads off the Grab app right now (Saldo
/// Kredit + Saldo Tunai, either of which can be negative):
///
///   Masuk Saldo Grab = saldo now (Kredit + Tunai) − Saldo Grab recorded here
///   Masuk Tunai      = total − Masuk Saldo Grab
///
/// For that to hold, every other Saldo Grab movement (withdrawal, top-up,
/// bonus, ...) must already be recorded — a negative Tunai result is the
/// tell-tale sign one is missing, so saving is blocked then. See
/// [FinanceProvider.saveGrabSlot] for how it's booked.
class GrabSlotForm extends StatefulWidget {
  final DisplayEntry? existing;
  final Widget? header;

  const GrabSlotForm({super.key, this.existing, this.header});

  @override
  State<GrabSlotForm> createState() => _GrabSlotFormState();
}

class _GrabSlotFormState extends State<GrabSlotForm> {
  final _tripCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  final _kreditCtrl = TextEditingController();
  final _saldoTunaiCtrl = TextEditingController();
  final _tipCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _kreditNegative = false;
  bool _saldoTunaiNegative = false;
  DateTime _date = nowWib();
  int _logamCount = 0;
  int _gopekCount = 0;

  // Which optional parts are open.
  late bool _tipOpen = _tipCtrl.text.isNotEmpty;
  late bool _catatanOpen = _noteCtrl.text.isNotEmpty;
  bool _koinOpen = false;

  bool get _isEdit => widget.existing != null;

  /// How much this slot itself already moved Saldo Grab (0 for a new one).
  double get _ownSaldoEffect =>
      _isEdit ? FinanceProvider.saldoGrabEffectOf(widget.existing!.transactions) : 0;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      final main = existing.primary;
      _tripCtrl.text = '${existing.tripCount}';
      _totalCtrl.text = formatPlainThousands(main.billedAmount ?? 0);
      _date = main.date;
      _noteCtrl.text = main.note ?? '';
      final tip = existing.transactions.where((t) => t.categoryId == 'tip').fold(0.0, (s, t) => s + t.amount);
      if (tip > 0) _tipCtrl.text = formatPlainThousands(tip);
    }
    for (final c in [_tripCtrl, _totalCtrl, _kreditCtrl, _saldoTunaiCtrl, _tipCtrl]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _tripCtrl.dispose();
    _totalCtrl.dispose();
    _kreditCtrl.dispose();
    _saldoTunaiCtrl.dispose();
    _tipCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  int get _trips => int.tryParse(_tripCtrl.text) ?? 0;
  double get _total => parseFormattedAmount(_totalCtrl.text);
  double get _tip => parseFormattedAmount(_tipCtrl.text);

  bool get _kreditFilled => _kreditCtrl.text.trim().isNotEmpty;
  bool get _saldoTunaiFilled => _saldoTunaiCtrl.text.trim().isNotEmpty;

  /// Both saldo fields filled — only then is the entered total trusted. A
  /// forgotten Saldo Tunai must not silently count as 0 (it would shift
  /// the whole difference into the cash/Saldo Grab split); type 0 if it
  /// really is empty.
  bool get _hasSaldoInput => _kreditFilled && _saldoTunaiFilled;

  /// Exactly one of the two saldo fields filled.
  bool get _saldoIncomplete => _kreditFilled != _saldoTunaiFilled;

  double get _enteredSaldo =>
      parseFormattedAmount(_kreditCtrl.text) * (_kreditNegative ? -1 : 1) +
      parseFormattedAmount(_saldoTunaiCtrl.text) * (_saldoTunaiNegative ? -1 : 1);

  /// Saldo Grab as recorded here, minus this slot's own effect — what the
  /// balance was "before" this slot as far as the app knows.
  double _baseline(WalletProvider wallets) => wallets.balanceFor(kWalletSaldoGrab) - _ownSaldoEffect;

  /// How much this slot moved Saldo Grab — from the saldo just entered,
  /// or (editing, saldo left blank) the split it already had.
  double? _delta(WalletProvider wallets) {
    if (_hasSaldoInput) return _enteredSaldo - _baseline(wallets);
    if (_saldoIncomplete) return null;
    if (_isEdit) return _ownSaldoEffect;
    return null;
  }

  double get _logamTotal => _logamCount * kLogamValue;
  double get _gopekTotal => _gopekCount * kGopekValue;
  double get _coinTotal => _isEdit ? _existingCoins : _logamTotal + _gopekTotal;

  /// Coins split off when the slot was first recorded.
  double get _existingCoins => widget.existing!.transactions
      .where((t) => t.isTransfer && (t.walletId == kWalletLogam || t.walletId == kWalletGopek))
      .fold(0.0, (s, t) => s + t.amount);

  @override
  Widget build(BuildContext context) {
    final wallets = context.watch<WalletProvider>();
    final scheme = Theme.of(context).colorScheme;
    final delta = _delta(wallets);
    final cash = _total - (delta ?? 0);
    final coinExceedsCash = !_isEdit && _coinTotal > 0 && _coinTotal > cash + _tip;
    final problem = _trips <= 0
        ? 'Isi jumlah trip'
        : _total <= 0
            ? 'Isi total bersih'
            : delta == null
                ? 'Isi Kredit dan Tunai'
                : cash < 0
                    ? 'Saldo Grab naik melebihi total'
                    : coinExceedsCash
                        ? 'Koin melebihi uang tunai'
                        : null;

    return FormPage(
      title: _isEdit ? 'Edit Slot' : 'Slot GrabBike',
      date: _date,
      onDate: (d) => setState(() => _date = d),
      bar: SaveBar(
        problem: problem,
        value: _total + _tip,
        details: () => GrabTripBreakdown.bike((
          ongkos: _total,
          hint: 'Rata-rata ${formatRupiah(_total / _trips)} / trip',
          tip: _tip,
          admin: 0,
          cash: cash + _tip - _coinTotal,
          coins: _coinTotal,
          saldo: delta!,
        )),
        onSave: () => _save(delta!),
      ),
      children: [
        if (widget.header != null) ...[widget.header!, const SizedBox(height: 12)],
        AmountHero(label: 'Total Bersih', color: Colors.green, controller: _totalCtrl),
        FormCard(children: [MoneyRow(label: 'Jumlah Trip', controller: _tripCtrl, thousands: false)]),
        FormCard(
          title: 'Saldo di Aplikasi Grab',
          children: [
            MoneyRow(
              label: 'Kredit',
              controller: _kreditCtrl,
              negative: _kreditNegative,
              onNegative: (v) => setState(() => _kreditNegative = v),
            ),
            MoneyRow(
              label: 'Tunai',
              controller: _saldoTunaiCtrl,
              negative: _saldoTunaiNegative,
              onNegative: (v) => setState(() => _saldoTunaiNegative = v),
            ),
            if (_hasSaldoInput) FormHint('Total ${_signedRupiah(_enteredSaldo)}'),
            FormHint(
              _isEdit ? 'Sebelumnya ${_signedRupiah(_ownSaldoEffect)}' : 'Tercatat ${_signedRupiah(_baseline(wallets))}',
            ),
            if (_total > 0 && delta != null && cash < 0)
              FormHint('Naik ${formatRupiah(delta)}, total slot ${formatRupiah(_total)}', color: scheme.error),
          ],
        ),
        ExtraChips(
          children: [
            ExtraChip(
              label: 'Tip Tunai',
              icon: Icons.card_giftcard,
              open: _tipOpen,
              onChanged: (v) {
                if (!v) _tipCtrl.clear();
                setState(() => _tipOpen = v);
              },
            ),
            if (!_isEdit)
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
        Reveal(open: _tipOpen, child: () => FormCard(children: [MoneyRow(label: 'Tip', controller: _tipCtrl)])),
        Reveal(
          open: _koinOpen,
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
      ],
    );
  }

  String _signedRupiah(double v) => v < 0 ? '-${formatRupiah(-v)}' : formatRupiah(v);

  Future<void> _save(double delta) async {
    final provider = context.read<FinanceProvider>();
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
    final groupId = await provider.saveGrabSlot(
      groupId: widget.existing?.groupId,
      tripCount: _trips,
      totalNet: _total,
      saldoGrabDelta: delta,
      cashTip: _tip,
      date: _date,
      note: note,
    );
    if (!_isEdit) {
      if (_logamTotal > 0) {
        await provider.transferBetweenWallets(
          fromWalletId: kWalletCash,
          toWalletId: kWalletLogam,
          amount: _logamTotal,
          date: _date,
          note: 'Pisahkan uang logam dari slot Grab',
          groupId: groupId,
          groupLabel: 'Trip Grab',
        );
      }
      if (_gopekTotal > 0) {
        await provider.transferBetweenWallets(
          fromWalletId: kWalletCash,
          toWalletId: kWalletGopek,
          amount: _gopekTotal,
          date: _date,
          note: 'Pisahkan uang gopek dari slot Grab',
          groupId: groupId,
          groupLabel: 'Trip Grab',
        );
      }
    }
    if (mounted) Navigator.pop(context);
  }
}

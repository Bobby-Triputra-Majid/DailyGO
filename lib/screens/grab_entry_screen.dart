import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/category_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../providers/finance_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import '../widgets/amount_field.dart';

/// Quick-entry screen for a Grab trip.
///
/// - Tunai (cash): driver types what was billed and what the customer
///   handed over; any extra cash (e.g. billed 7.000, given 7.700, no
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
///   but Grab's system only credits 14.000 as the fare. The optional
///   "Uang Bersih" field books that real net payout as the fare while the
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

/// Coin denominations "Pisahkan Koin" counts in.
const double kLogamValue = 1000;
const double kGopekValue = 500;

class GrabEntryScreen extends StatefulWidget {
  /// When set, edits this trip in place (same fare/tip transaction ids,
  /// same groupId) instead of recording a brand-new one.
  final DisplayEntry? existing;

  const GrabEntryScreen({super.key, this.existing});

  @override
  State<GrabEntryScreen> createState() => _GrabEntryScreenState();
}

class _GrabEntryScreenState extends State<GrabEntryScreen> {
  final _fareCtrl = TextEditingController();
  final _receivedCtrl = TextEditingController();
  final _netPayoutCtrl = TextEditingController();
  final _nonTunaiTipCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _makanCtrl = TextEditingController();
  final _fareFocus = FocusNode();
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
  bool _catatMakan = false;
  bool _telur = false;
  int _telurCount = 1;

  /// New trips only (cash ones) — tapping the Logam/Gopek tile below adds
  /// one coin each tap. A non-zero count here splits part of the cash just
  /// collected off into the Logam/Gopek coin-jar wallets via an ordinary
  /// dompet transfer right after the trip is saved, so Cash only ends up
  /// holding what's left as paper money. See [_coinTotal].
  int _logamCount = 0;
  int _gopekCount = 0;

  bool get _pisahkanKoin => _logamCount > 0 || _gopekCount > 0;

  bool get _isEdit => widget.existing != null;

  /// "Per Slot" mode — a whole time block of trips entered as one lump
  /// total (see [_GrabSlotForm]) instead of trip by trip. Fixed by the
  /// entry itself when editing.
  bool _slotMode = false;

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

  static const List<double> _quickAmounts = [7000, 7700];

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
      _fareCtrl.text = formatPlainThousands(billedFare);
      if (_showTunaiFields) {
        _receivedCtrl.text = formatPlainThousands(receivedAmount);
        if (fare.netPayoutAmount != null) {
          _netPayoutCtrl.text = formatPlainThousands(fare.netPayoutAmount!);
        }
      } else if (tipAmount > 0) {
        _nonTunaiTipCtrl.text = formatPlainThousands(tipAmount);
        _tipIsCash = _existingTip?.walletId == kWalletCash;
      }
    }
  }

  double get _fare => parseFormattedAmount(_fareCtrl.text);
  double get _received => parseFormattedAmount(_receivedCtrl.text);

  /// What to treat as "received" for both the preview and the actual
  /// save — if the field is still empty, assume exact payment (no tip,
  /// no shortage) rather than treating it as the customer paying zero.
  double get _receivedForCalc => _received > 0 ? _received : _fare;

  /// Cash trips only — what Grab's system actually credits as net fare,
  /// when that's less than the billed amount suggests (Grab took a
  /// commission not reflected in the cash handed over). Left blank = no
  /// known commission on this trip. The cash collected (Ongkos Grab +
  /// Tip) is never reduced by this — see [_adminFee] for where the gap
  /// actually gets booked.
  double? get _netPayout {
    final v = parseFormattedAmount(_netPayoutCtrl.text);
    return v > 0 ? v : null;
  }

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
  double get _makanAmount => parseFormattedAmount(_makanCtrl.text);

  double get _logamTotal => _logamCount * kLogamValue;
  double get _gopekTotal => _gopekCount * kGopekValue;
  double get _coinTotal => _logamTotal + _gopekTotal;

  /// What actually lands in Cash from this trip (fare's cash portion plus
  /// tip, same figure the "Total Cash Diterima" row below shows) — the
  /// most [_coinTotal] can be, since coins can't come from money that was
  /// never physically handed over.
  double get _cashFromThisTrip => _isCash ? (_effectiveFare + _tip - _topUp) : 0;

  bool get _coinExceedsCash => _pisahkanKoin && _coinTotal > _cashFromThisTrip;

  @override
  void dispose() {
    _fareCtrl.dispose();
    _receivedCtrl.dispose();
    _netPayoutCtrl.dispose();
    _nonTunaiTipCtrl.dispose();
    _noteCtrl.dispose();
    _makanCtrl.dispose();
    _fareFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_slotMode) {
      return Scaffold(
        appBar: AppBar(title: Text(_isEdit ? 'Edit Slot Grab' : 'Slot Grab')),
        body: _GrabSlotForm(existing: widget.existing, header: _isEdit ? null : _modeSwitcher()),
      );
    }
    final provider = context.read<FinanceProvider>();
    final shortage = _showTunaiFields && _received > 0 && _received < _fare;
    final colorScheme = Theme.of(context).colorScheme;
    final total = _effectiveFare + _tip;
    final hargaTelur = provider.hargaTelur;
    final totalMakan = _makanAmount + (_telur ? _telurCount * hargaTelur : 0);

    // Meal cost only needs recording once a day — if a "Makan" expense
    // already exists for the selected date, lock the checkbox instead of
    // prompting for it again on every trip that day.
    final dayStart = DateTime(_date.year, _date.month, _date.day);
    final dayRange = PeriodRange(dayStart, dayStart.add(const Duration(days: 1)), '');
    final todaysMakan = provider.transactionsInRange(dayRange, categoryId: 'makan');
    final alreadyRecordedMakan = todaysMakan.isNotEmpty;
    final existingMakanTotal = todaysMakan.fold(0.0, (s, t) => s + t.amount);

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit Trip Grab' : 'Trip Grab')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_isEdit) ...[_modeSwitcher(), const SizedBox(height: 16)],
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: colorScheme.primaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: colorScheme.onPrimaryContainer, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _isOffline
                        ? 'Trip offline (di luar aplikasi) — selalu tunai, cukup isi jumlah yang diterima, tidak ada minimal ongkos/potongan sistem.'
                        : 'Isi tagihan trip. Minimal ongkos Rp${formatPlainThousands(kGrabMinimumFare)} otomatis dari sistem. Kalau bayar tunai dan ada kelebihan uang, otomatis jadi Tip.',
                    style: TextStyle(color: colorScheme.onPrimaryContainer, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text('Jenis Trip', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          SegmentedButton<_TripType>(
            style: ButtonStyle(
              textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12.5)),
              padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 4)),
              visualDensity: VisualDensity.compact,
            ),
            segments: const [
              ButtonSegment(value: _TripType.tunai, label: Text('Tunai'), icon: Icon(Icons.payments_outlined, size: 16)),
              ButtonSegment(value: _TripType.nonTunai, label: Text('Non-Tunai'), icon: Icon(Icons.credit_card, size: 16)),
              ButtonSegment(value: _TripType.offline, label: Text('Offline'), icon: Icon(Icons.handshake_outlined, size: 16)),
            ],
            selected: {_tripType},
            onSelectionChanged: (s) => setState(() => _tripType = s.first),
          ),
          const SizedBox(height: 20),
          AmountField(
            controller: _fareCtrl,
            label: _showTunaiFields ? 'Tagihan ke Customer' : 'Uang yang Didapat',
            focusNode: _fareFocus,
            onChanged: (_) => setState(() {}),
          ),
          if (_showTunaiFields) ...[
            const SizedBox(height: 20),
            AmountField(
              controller: _receivedCtrl,
              label: 'Uang Diterima dari Customer',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  label: const Text('Pas (tanpa tip)'),
                  onPressed: _fare <= 0 ? null : () => setState(() => _receivedCtrl.text = formatPlainThousands(_fare)),
                ),
                ..._quickAmounts.map(
                  (amt) => ActionChip(
                    label: Text(formatRupiah(amt, withSymbol: false)),
                    onPressed: () => setState(() => _receivedCtrl.text = formatPlainThousands(amt)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            AmountField(
              controller: _netPayoutCtrl,
              label: 'Uang Bersih (opsional)',
              onChanged: (_) => setState(() {}),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Isi kalau pendapatan bersih yang dikredit sistem Grab lebih kecil dari tagihan. Selisihnya dicatat sebagai Biaya Admin Grab (mengurangi Saldo Grab) — uang cash yang Anda terima (Ongkos + Tip) tetap dicatat penuh. Kosongkan kalau tidak ada potongan.',
                style: TextStyle(fontSize: 11.5, color: Colors.grey),
              ),
            ),
          ] else ...[
            const SizedBox(height: 20),
            AmountField(
              controller: _nonTunaiTipCtrl,
              label: 'Tip',
              onChanged: (_) => setState(() {}),
            ),
            // Offline is always cash — fare and tip both land in Cash
            // regardless, so there's no "which dompet" choice to make.
            if (!_isOffline) ...[
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _tipIsCash,
                onChanged: (v) => setState(() => _tipIsCash = v),
                title: const Text('Tip diterima tunai', style: TextStyle(fontSize: 14)),
                subtitle: Text(
                  _tipIsCash ? 'Masuk dompet Cash' : 'Masuk dompet Saldo Grab (lewat aplikasi)',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ],
          if (_isCash && !_isEdit) ...[
            const SizedBox(height: 20),
            const Text('Pisahkan Uang Logam/Gopek', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _coinTapTile(
                    icon: Icons.monetization_on_outlined,
                    label: 'Logam',
                    valueLabel: 'Rp${formatPlainThousands(kLogamValue)}',
                    count: _logamCount,
                    color: colorScheme.primary,
                    onTap: () => setState(() => _logamCount++),
                    onReset: _logamCount > 0 ? () => setState(() => _logamCount = 0) : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _coinTapTile(
                    icon: Icons.paid_outlined,
                    label: 'Gopek',
                    valueLabel: 'Rp${formatPlainThousands(kGopekValue)}',
                    count: _gopekCount,
                    color: colorScheme.primary,
                    onTap: () => setState(() => _gopekCount++),
                    onReset: _gopekCount > 0 ? () => setState(() => _gopekCount = 0) : null,
                  ),
                ),
              ],
            ),
            if (_pisahkanKoin) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Total Koin: ${formatRupiah(_coinTotal)}',
                    style: TextStyle(fontWeight: FontWeight.w600, color: _coinExceedsCash ? colorScheme.error : null),
                  ),
                ),
              ),
              if (_coinExceedsCash)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Total koin melebihi cash trip ini (${formatRupiah(_cashFromThisTrip)}).',
                    style: TextStyle(color: colorScheme.error, fontSize: 12),
                  ),
                ),
            ],
          ],
          const SizedBox(height: 20),
          InkWell(
            onTap: _pickDate,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  Icon(Icons.calendar_today, size: 16, color: colorScheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Text(formatShortDate(_date)),
                ],
              ),
            ),
          ),
          if (!_isEdit && provider.aktifCatatMakan) ...[
          const SizedBox(height: 20),
          Container(
            decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                CheckboxListTile(
                  value: _catatMakan && !alreadyRecordedMakan,
                  onChanged: alreadyRecordedMakan ? null : (v) => setState(() => _catatMakan = v ?? false),
                  title: const Text('Catat Biaya Makan'),
                  subtitle: alreadyRecordedMakan ? Text('Sudah dicatat hari ini: ${formatRupiah(existingMakanTotal)}') : null,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                if (_catatMakan && !alreadyRecordedMakan) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: AmountField(controller: _makanCtrl, label: 'Biaya Makan', onChanged: (_) => setState(() {})),
                  ),
                  CheckboxListTile(
                    value: _telur,
                    onChanged: (v) => setState(() => _telur = v ?? false),
                    title: Text('+ Telur (Rp${formatPlainThousands(hargaTelur)} / butir), bisa diubah di Pengaturan'),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                  if (_telur)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          const Text('Jumlah telur'),
                          const Spacer(),
                          IconButton(
                            onPressed: _telurCount > 1 ? () => setState(() => _telurCount--) : null,
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Text('$_telurCount', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          IconButton(
                            onPressed: () => setState(() => _telurCount++),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ),
                  if (totalMakan > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text('Total Makan: ${formatRupiah(totalMakan)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ),
                ],
              ],
            ),
          ),
          ],
          const SizedBox(height: 20),
          if (shortage) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: colorScheme.errorContainer, borderRadius: BorderRadius.circular(10)),
              child: Text(
                'Uang yang diterima kurang ${formatRupiah(_fare - _received)} dari tagihan — tetap bisa disimpan.',
                style: TextStyle(color: colorScheme.onErrorContainer, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_fare > 0)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _breakdownRow('Ongkos Grab', _effectiveFare, colorScheme.onTertiaryContainer),
                  if (_tip > 0) ...[
                    const SizedBox(height: 8),
                    _breakdownRow('Tip', _tip, colorScheme.onTertiaryContainer),
                  ],
                  Divider(height: 20, color: colorScheme.onTertiaryContainer.withOpacity(0.25)),
                  _breakdownRow('Total Cash Diterima', total - _topUp, colorScheme.onTertiaryContainer, bold: true),
                  if (_topUp > 0) ...[
                    const SizedBox(height: 8),
                    _breakdownRow('Subsidi ke Saldo Grab (bukan cash)', _topUp, colorScheme.onTertiaryContainer),
                  ],
                  if (_adminFee > 0) ...[
                    const SizedBox(height: 8),
                    _breakdownRow('Biaya Admin Grab (dari Saldo Grab)', -_adminFee, colorScheme.onTertiaryContainer),
                    Divider(height: 20, color: colorScheme.onTertiaryContainer.withOpacity(0.25)),
                    _breakdownRow('Pendapatan Bersih', total - _adminFee, colorScheme.onTertiaryContainer, bold: true),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 24),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'Catatan',
              isDense: true,
              contentPadding: EdgeInsets.only(bottom: 8),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: (_fare <= 0 || _coinExceedsCash) ? null : () => _save(context, provider),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  /// Per Trip / Per Slot switch shown at the top of a new entry.
  Widget _modeSwitcher() {
    return SegmentedButton<bool>(
      segments: const [
        ButtonSegment(value: false, label: Text('Per Trip'), icon: Icon(Icons.local_taxi_outlined, size: 16)),
        ButtonSegment(value: true, label: Text('Per Slot'), icon: Icon(Icons.view_agenda_outlined, size: 16)),
      ],
      selected: {_slotMode},
      onSelectionChanged: (s) => setState(() => _slotMode = s.first),
    );
  }

  Widget _breakdownRow(String label, double value, Color color, {bool bold = false}) {
    final text = value < 0 ? '-${formatRupiah(-value)}' : formatRupiah(value);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(color: color, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        Text(text, style: TextStyle(color: color, fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
      ],
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: nowWib().add(const Duration(days: 1)),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day, _date.hour, _date.minute));
    }
  }

  Future<void> _save(BuildContext context, FinanceProvider provider) async {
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
      if (context.mounted) Navigator.pop(context);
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
    final dayStart = DateTime(_date.year, _date.month, _date.day);
    final dayRange = PeriodRange(dayStart, dayStart.add(const Duration(days: 1)), '');
    final alreadyRecordedMakan = provider.transactionsInRange(dayRange, categoryId: 'makan').isNotEmpty;
    final totalMakan = _makanAmount + (_telur ? _telurCount * provider.hargaTelur : 0);
    if (_catatMakan && !alreadyRecordedMakan && totalMakan > 0) {
      final telurNote = _telurCount == 1 ? 'Telur' : '$_telurCount Telur';
      await provider.addTransaction(TransactionModel(
        id: provider.generateId(),
        type: TxType.expense,
        amount: totalMakan,
        categoryId: 'makan',
        date: _date,
        note: _telur ? 'Makan + $telurNote' : 'Makan',
        groupLabel: 'Trip Grab',
        walletId: kWalletCash,
      ));
    }
    if (context.mounted) Navigator.pop(context);
  }
}

/// A slim tappable "coin" tile — each tap adds one coin to the count
/// (see [_logamCount]/[_gopekCount]). A small "x" appears once [count] >
/// 0 to reset it back to zero in one tap instead of tapping the tile
/// itself down one at a time.
Widget _coinTapTile({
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
        color: active ? color.withOpacity(0.12) : null,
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
                Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: active ? color : null)),
                Text(valueLabel, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
              ],
            ),
          ),
          Text(
            '$count',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: active ? color : Colors.grey),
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

/// "Per Slot" entry: every trip in one of Grab's time slots entered as a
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
class _GrabSlotForm extends StatefulWidget {
  final DisplayEntry? existing;
  final Widget? header;

  const _GrabSlotForm({this.existing, this.header});

  @override
  State<_GrabSlotForm> createState() => _GrabSlotFormState();
}

class _GrabSlotFormState extends State<_GrabSlotForm> {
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
  double get _coinTotal => _logamTotal + _gopekTotal;

  @override
  Widget build(BuildContext context) {
    final wallets = context.watch<WalletProvider>();
    final colorScheme = Theme.of(context).colorScheme;
    final delta = _delta(wallets);
    final cash = delta == null ? null : _total - delta;
    final cashNegative = cash != null && cash < 0;
    final cashInHand = (cash ?? 0) + _tip;
    final coinExceedsCash = _coinTotal > 0 && _coinTotal > cashInHand;
    final canSave = _trips > 0 && _total > 0 && delta != null && !cashNegative && !coinExceedsCash;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.header != null) ...[widget.header!, const SizedBox(height: 16)],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: colorScheme.primaryContainer, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: colorScheme.onPrimaryContainer, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Isi jumlah trip & total pendapatan bersih satu slot, lalu Saldo Kredit + Saldo Tunai yang tampil di aplikasi Grab sekarang. '
                  'Pembagian Tunai/Saldo Grab dihitung otomatis. Pastikan tarik saldo/top up/bonus sudah dicatat dulu.',
                  style: TextStyle(color: colorScheme.onPrimaryContainer, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _tripCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          decoration: const InputDecoration(labelText: 'Jumlah Trip', hintText: '0', suffixText: 'trip'),
        ),
        const SizedBox(height: 20),
        AmountField(controller: _totalCtrl, label: 'Total Pendapatan Bersih Slot', onChanged: (_) => setState(() {})),
        const SizedBox(height: 24),
        const Text('Saldo Grab Saat Ini (di aplikasi Grab)', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          _isEdit
              ? 'Kosongkan kalau hanya mengubah jumlah trip/total — pembagian Saldo Grab sebelumnya '
                  '(${_signedRupiah(_ownSaldoEffect)}) dipertahankan.'
              : 'Saldo Grab tercatat di aplikasi ini: ${_signedRupiah(_baseline(wallets))}',
          style: const TextStyle(fontSize: 11.5, color: Colors.grey),
        ),
        const SizedBox(height: 12),
        _signedAmountField(
          controller: _kreditCtrl,
          label: 'Saldo Kredit',
          negative: _kreditNegative,
          onNegativeChanged: (v) => setState(() => _kreditNegative = v),
        ),
        const SizedBox(height: 16),
        _signedAmountField(
          controller: _saldoTunaiCtrl,
          label: 'Saldo Tunai',
          negative: _saldoTunaiNegative,
          onNegativeChanged: (v) => setState(() => _saldoTunaiNegative = v),
        ),
        if (_hasSaldoInput)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text('Total Saldo Grab: ${_signedRupiah(_enteredSaldo)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
        const SizedBox(height: 20),
        AmountField(controller: _tipCtrl, label: 'Tip Tunai (opsional)', onChanged: (_) => setState(() {})),
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'Tip yang diberikan tunai (tidak termasuk di total Grab). Masuk dompet Cash.',
            style: TextStyle(fontSize: 11.5, color: Colors.grey),
          ),
        ),
        if (!_isEdit) ...[
          const SizedBox(height: 20),
          const Text('Pisahkan Uang Logam/Gopek', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _coinTapTile(
                  icon: Icons.monetization_on_outlined,
                  label: 'Logam',
                  valueLabel: 'Rp${formatPlainThousands(kLogamValue)}',
                  count: _logamCount,
                  color: colorScheme.primary,
                  onTap: () => setState(() => _logamCount++),
                  onReset: _logamCount > 0 ? () => setState(() => _logamCount = 0) : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _coinTapTile(
                  icon: Icons.paid_outlined,
                  label: 'Gopek',
                  valueLabel: 'Rp${formatPlainThousands(kGopekValue)}',
                  count: _gopekCount,
                  color: colorScheme.primary,
                  onTap: () => setState(() => _gopekCount++),
                  onReset: _gopekCount > 0 ? () => setState(() => _gopekCount = 0) : null,
                ),
              ),
            ],
          ),
          if (coinExceedsCash)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Total koin ${formatRupiah(_coinTotal)} melebihi uang tunai slot ini (${formatRupiah(cashInHand)}).',
                style: TextStyle(color: colorScheme.error, fontSize: 12),
              ),
            ),
        ],
        const SizedBox(height: 20),
        InkWell(
          onTap: _pickDate,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Icon(Icons.calendar_today, size: 16, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Text(formatShortDate(_date)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (cashNegative) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: colorScheme.errorContainer, borderRadius: BorderRadius.circular(10)),
            child: Text(
              'Saldo Grab naik ${formatRupiah(delta ?? 0)}, lebih besar dari total slot ${formatRupiah(_total)}. '
              'Kemungkinan ada bonus/insentif/top up yang belum dicatat, atau saldo/total salah ketik.',
              style: TextStyle(color: colorScheme.onErrorContainer, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (delta == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _saldoIncomplete
                  ? 'Isi Saldo Kredit dan Saldo Tunai dua-duanya (ketik 0 kalau memang kosong).'
                  : 'Isi Saldo Kredit dan Saldo Tunai untuk menghitung pembagian Tunai/Saldo Grab.',
              style: TextStyle(fontSize: 12, color: _saldoIncomplete ? colorScheme.error : colorScheme.onSurfaceVariant),
            ),
          ),
        if (_total > 0 && delta != null && cash != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: colorScheme.tertiaryContainer, borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row('Pratinjau', null, colorScheme.onTertiaryContainer, bold: true),
                const SizedBox(height: 10),
                if (delta >= 0)
                  _row('Masuk Saldo Grab', delta, colorScheme.onTertiaryContainer)
                else
                  _row('Potongan dari Saldo Grab', delta, colorScheme.onTertiaryContainer),
                const SizedBox(height: 8),
                _row('Masuk Tunai', cash, colorScheme.onTertiaryContainer),
                if (_tip > 0) ...[
                  const SizedBox(height: 8),
                  _row('Tip Tunai', _tip, colorScheme.onTertiaryContainer),
                ],
                Divider(height: 20, color: colorScheme.onTertiaryContainer.withOpacity(0.25)),
                _row('Pendapatan Bersih', _total + _tip, colorScheme.onTertiaryContainer, bold: true),
                if (_coinTotal > 0 && !coinExceedsCash) ...[
                  const SizedBox(height: 8),
                  _row('Dipisah ke Logam/Gopek', _coinTotal, colorScheme.onTertiaryContainer),
                ],
                if (_trips > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Rata-rata ${formatRupiah(_total / _trips)} / trip',
                    style: TextStyle(fontSize: 12, color: colorScheme.onTertiaryContainer),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 24),
        TextField(
          controller: _noteCtrl,
          decoration: const InputDecoration(
            labelText: 'Catatan (mis. Slot 07.00–10.00)',
            isDense: true,
            contentPadding: EdgeInsets.only(bottom: 8),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: canSave ? () => _save(context, delta) : null,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          child: const Text('Simpan'),
        ),
      ],
    );
  }

  /// An [AmountField] with a "Minus" toggle — Grab's Saldo Tunai (and
  /// occasionally Saldo Kredit) can go below zero, which the digits-only
  /// field can't express on its own.
  Widget _signedAmountField({
    required TextEditingController controller,
    required String label,
    required bool negative,
    required ValueChanged<bool> onNegativeChanged,
  }) {
    return Row(
      children: [
        FilterChip(
          label: const Text('Minus'),
          selected: negative,
          onSelected: onNegativeChanged,
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 10),
        Expanded(child: AmountField(controller: controller, label: label, onChanged: (_) => setState(() {}))),
      ],
    );
  }

  String _signedRupiah(double v) => v < 0 ? '-${formatRupiah(-v)}' : formatRupiah(v);

  Widget _row(String label, double? value, Color color, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(color: color, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        if (value != null)
          Text(_signedRupiah(value), style: TextStyle(color: color, fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
      ],
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: nowWib().add(const Duration(days: 1)),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day, _date.hour, _date.minute));
    }
  }

  Future<void> _save(BuildContext context, double delta) async {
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
    if (context.mounted) Navigator.pop(context);
  }
}

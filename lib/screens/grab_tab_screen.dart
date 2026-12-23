import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/category_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../providers/finance_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import '../widgets/amount_field.dart';
import '../widgets/gradient_stat_card.dart';
import '../widgets/motion.dart';
import '../widgets/period_selector.dart';
import '../widgets/entry_list.dart';
import '../widgets/transaction_tile.dart';
import 'add_transaction_screen.dart';
import 'grab_entry_screen.dart';
import 'grab_food_entry_screen.dart';
import 'grab_fuel_entry_screen.dart';
import 'grab_service_entry_screen.dart';

/// Dedicated tab for Grab trips: quick access to add a trip or a
/// Grab-related fuel expense, see how much was earned/spent in the
/// selected period, and browse past entries. Everything recorded here is
/// an ordinary income/expense transaction, so it's already included in
/// the Beranda (dashboard) totals automatically — "BBM Grab" is kept as
/// its own category, separate from the everyday "BBM" category, so fuel
/// bought for Grab work doesn't get mixed into daily fuel spending.
class GrabTabScreen extends StatefulWidget {
  const GrabTabScreen({super.key});

  @override
  State<GrabTabScreen> createState() => _GrabTabScreenState();
}

class _GrabTabScreenState extends State<GrabTabScreen> with SingleTickerProviderStateMixin {
  PeriodType _periodType = PeriodType.day;
  DateTime _anchor = nowWib();

  /// BBM is usually bought in one lump sum that lasts several days, so
  /// subtracting it (and Makan) in full from whichever single day it was
  /// bought/eaten makes that day's Pendapatan Bersih look misleadingly low
  /// (and every other day look misleadingly high). Off by default so the
  /// figure reflects the day's trip earnings on their own; turn on to see
  /// the real net after BBM + Makan.
  bool _includeCostsInNet = false;

  /// Drives the + button's Bike/Food bubbles: 0 = hidden, 1 = shown.
  late final AnimationController _addAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 180),
  );

  void _toggleAdd() => _addAnim.isForwardOrCompleted ? _addAnim.reverse() : _addAnim.forward();

  @override
  void dispose() {
    _addAnim.dispose();
    super.dispose();
  }

  /// Costs that belong to one trip itself: Grab's cut, and GrabFood
  /// parking nobody paid back.
  static bool _isTripCost(TransactionModel t) => t.categoryId == 'biaya_admin' || t.categoryId == 'parkir';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FinanceProvider>();
    final range = PeriodUtils.rangeFor(_periodType, _anchor);
    final listId = (range.start, _periodType);
    final txsInRange = provider.transactionsInRange(range);
    // 'biaya_admin' (Grab's commission on a cash trip with a system cut)
    // is included here too, purely so grouping nets it against the
    // fare/tip it belongs to — each trip's card then shows what was
    // actually earned net of that commission, not just the gross cash
    // collected. fareTotal/tipTotal below still filter to their own
    // exact category, so the stat card above isn't affected by this.
    final grabTxs = txsInRange
        .where((t) =>
            t.groupLabel == 'Trip Grab' && (t.categoryId == 'grab' || t.categoryId == 'tip' || _isTripCost(t)))
        .toList();
    final fuelTxs = txsInRange.where((t) => t.categoryId == 'bensin_grab').toList();
    // "Makan" recorded from a Trip Grab entry is a Grab work cost, so it's
    // tagged the same way and lives here — not on Beranda's quick list —
    // and comes out of Pendapatan Bersih below.
    final makanTxs = txsInRange.where((t) => t.categoryId == 'makan' && t.groupLabel == 'Trip Grab').toList();
    final serviceTxs = txsInRange.where((t) => t.categoryId == 'servis' && t.groupLabel == 'Trip Grab').toList();
    final tripEntries = groupTransactions(grabTxs);
    final fuelEntries = groupTransactions(fuelTxs);
    final makanEntries = groupTransactions(makanTxs);
    final serviceEntries = groupTransactions(serviceTxs);

    final fareTotal = grabTxs.where((t) => t.categoryId == 'grab').fold(0.0, (s, t) => s + t.amount);
    final tipTotal = grabTxs.where((t) => t.categoryId == 'tip').fold(0.0, (s, t) => s + t.amount);
    final adminFeeTotal = grabTxs.where(_isTripCost).fold(0.0, (s, t) => s + t.amount);
    final costTotal = txsInRange.where(isGrabRunningCost).fold(0.0, (s, t) => s + t.amount);
    // Grab's commission always comes out — unlike BBM/Makan, it's a direct
    // cost of the trip itself, not a lump sum that would distort a single
    // day — so it's subtracted regardless of the eye toggle, and also shown
    // as its own stat chip below so the gap from Ongkos+Tip isn't a mystery.
    final netTotal = fareTotal + tipTotal - adminFeeTotal - (_includeCostsInNet ? costTotal : 0);

    // Net total for the equivalent previous period (e.g. yesterday, for
    // the "stonk" up/down trend badge on the card).
    final previousRange = PeriodUtils.rangeFor(_periodType, PeriodUtils.shift(_periodType, _anchor, -1));
    final previousTxs = provider.transactionsInRange(previousRange);
    final previousGrabTxs = previousTxs
        .where((t) => t.groupLabel == 'Trip Grab' && (t.categoryId == 'grab' || t.categoryId == 'tip'))
        .toList();
    final previousCostTotal = previousTxs.where(isGrabRunningCost).fold(0.0, (s, t) => s + t.amount);
    final previousAdminFeeTotal = previousTxs
        .where((t) => _isTripCost(t) && t.groupLabel == 'Trip Grab')
        .fold(0.0, (s, t) => s + t.amount);
    final previousFareTotal = previousGrabTxs.where((t) => t.categoryId == 'grab').fold(0.0, (s, t) => s + t.amount);
    final previousTipTotal = previousGrabTxs.where((t) => t.categoryId == 'tip').fold(0.0, (s, t) => s + t.amount);
    final previousNetTotal = previousFareTotal +
        previousTipTotal -
        previousAdminFeeTotal -
        (_includeCostsInNet ? previousCostTotal : 0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Grab'),
        actions: [
          if (provider.aktifCatatMakan)
            IconButton(
              tooltip: 'Catat Makan',
              icon: const Icon(Icons.restaurant_outlined),
              onPressed: () => _showMakanSheet(context, provider),
            ),
          IconButton(
            tooltip: 'Servis Motor',
            icon: const Icon(Icons.build_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const GrabServiceEntryScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Isi BBM',
            icon: const Icon(Icons.local_gas_station_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const GrabFuelEntryScreen()),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _addAnim,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!_addAnim.isDismissed) ...[
              _addBubble('Food', Icons.fastfood_outlined, Colors.deepOrange, 0.25, const GrabFoodEntryScreen()),
              const SizedBox(height: 10),
              _addBubble('Bike', Icons.two_wheeler, Colors.green.shade700, 0, const GrabEntryScreen()),
              const SizedBox(height: 14),
            ],
            PressScale(
              child: FloatingActionButton(
                heroTag: 'fab_grab_add',
                tooltip: _addAnim.isForwardOrCompleted ? 'Tutup' : 'Tambah Trip',
                onPressed: _toggleAdd,
                // An eighth of a turn makes the + an x.
                child: RotationTransition(
                  turns: Tween(begin: 0.0, end: 0.125).animate(CurvedAnimation(parent: _addAnim, curve: Curves.easeOutCubic)),
                  child: const Icon(Icons.add),
                ),
              ),
            ),
          ],
        ),
      ),
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverList.list(
                      children: [
                      PeriodSelector(
                        type: _periodType,
                        range: range,
                        onTypeChanged: (t) => setState(() => _periodType = t),
                        onPrev: () => setState(() => _anchor = PeriodUtils.shift(_periodType, _anchor, -1)),
                        onNext: () => setState(() => _anchor = PeriodUtils.shift(_periodType, _anchor, 1)),
                        onToday: () => setState(() => _anchor = nowWib()),
                      ),
                      const SizedBox(height: 16),
                      GradientStatCard(
                        title: 'Pendapatan Bersih',
                        mainValue: netTotal,
                        previousValue: previousNetTotal,
                        subtitle: '${totalTrips(tripEntries)} trip',
                        toggleOn: _includeCostsInNet,
                        onToggle: () => setState(() => _includeCostsInNet = !_includeCostsInNet),
                        toggleTooltip: _includeCostsInNet
                            ? 'Tanpa biaya'
                            : 'Dikurangi BBM, makan & servis',
                        stats: [
                          // Shown net of Biaya Admin (Grab's commission) so this chip
                          // plus Tip always adds up to Pendapatan Bersih above, instead
                          // of the gross fare leaving an unexplained gap.
                          StatItemData(
                            icon: Icons.local_taxi,
                            label: 'Ongkos',
                            value: fareTotal - adminFeeTotal,
                            color: kStatIncomeColor,
                          ),
                          StatItemData(icon: Icons.card_giftcard, label: 'Tip', value: tipTotal, color: kStatIncomeColor),
                          StatItemData(
                            icon: Icons.arrow_upward,
                            label: 'Biaya',
                            value: _includeCostsInNet ? costTotal : 0,
                            color: kStatExpenseColor,
                          ),
                        ],
                      ),
                        const SizedBox(height: 8),
                        const SectionTitle('Daftar Trip'),
                        if (tripEntries.isEmpty) const EmptyNote('Belum ada trip', icon: Icons.two_wheeler),
                      ],
                    ),
                    if (tripEntries.isNotEmpty)
                      LazyEntryCard(
                        id: listId,
                        entries: tripEntries,
                        tile: (e) => _tripTile(provider, e),
                      ),
                    for (final (title, entries, onDelete) in [
                      ('BBM', fuelEntries, _confirmDeleteFuel),
                      ('Makan', makanEntries, _confirmDeleteMakan),
                      ('Servis', serviceEntries, _confirmDeleteService),
                    ])
                      if (entries.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: Padding(padding: const EdgeInsets.only(top: 8), child: SectionTitle(title)),
                        ),
                        LazyEntryCard(
                          id: (title, listId),
                          entries: entries,
                          tile: (e) => TransactionTile(
                            entry: e,
                            categoryResolver: provider.categoryById,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => AddTransactionScreen(existing: e.primary)),
                            ),
                            onDelete: () => onDelete(context, provider, e),
                          ),
                        ),
                      ],
                  ],
                ),
              ),
            ],
          ),
          // Tapping anywhere else closes the bubbles.
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _addAnim,
              builder: (context, child) => IgnorePointer(ignoring: !_addAnim.isForwardOrCompleted, child: child),
              child: GestureDetector(
                onTap: _addAnim.reverse,
                child: FadeTransition(opacity: _addAnim, child: const ColoredBox(color: Colors.black26)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tripTile(FinanceProvider provider, DisplayEntry e) {
    final note = _tripTrailingNote(e);
    return TransactionTile(
      entry: e,
      categoryResolver: provider.categoryById,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => e.isGrabFood ? GrabFoodEntryScreen(existing: e) : GrabEntryScreen(existing: e),
        ),
      ),
      onDelete: () => _confirmDeleteTrip(context, provider, e),
      titleBadge: _paymentBadge(e),
      trailingNote: note?.$1,
      trailingNoteIcon: note?.$2,
      trailingNoteColor: note?.$3,
    );
  }

  /// One choice of the + button. Every bubble has the same fixed size;
  /// [delay] (0-1) staggers when it slides in.
  Widget _addBubble(String label, IconData icon, Color color, double delay, Widget screen) {
    final scheme = Theme.of(context).colorScheme;
    final t = CurvedAnimation(parent: _addAnim, curve: Interval(delay, 1, curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: t,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(t),
        child: SizedBox(
          width: 116,
          height: 48,
          child: Material(
            color: scheme.surface,
            elevation: 2,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                _addAnim.reverse();
                Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: color),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 15)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Pill right next to the trip's title: Gabungan, Slot, or how it was
  /// paid. Trips recorded before [TransactionModel.isCash] existed have none.
  Widget? _paymentBadge(DisplayEntry e) {
    final isCash = e.primary.isCash;
    final pills = [
      if (e.isGrabFood && e.tripCount > 1)
        const SolidPill('Gabungan', Colors.deepOrange)
      else if (e.isGrabSlot)
        SolidPill('Slot · ${e.tripCount} trip', Colors.deepPurple)
      else if (isCash != null) ...[
        isCash ? const SolidPill('Tunai', Colors.green) : const SolidPill('Non-Tunai', Colors.blue),
        if (e.primary.isOffline ?? false) const SolidPill('Offline', Colors.orange),
      ],
    ];
    if (pills.isEmpty) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [for (final p in pills) Padding(padding: const EdgeInsets.only(left: 6), child: p)],
    );
  }

  /// Small icon under a trip's amount — a tip, or a cash shortage (the
  /// passenger paid less than billed). At most one applies at a time:
  /// [FinanceProvider.resolveFareAndTip] never books both on the same
  /// trip. Trips recorded before these fields existed show neither.
  (String, IconData, Color)? _tripTrailingNote(DisplayEntry e) {
    final fare = e.primary;
    final tipAmount = e.transactions.where((t) => t.categoryId == 'tip').fold(0.0, (s, t) => s + t.amount);
    if (tipAmount > 0) return (formatRupiah(tipAmount), Icons.card_giftcard, Colors.blue);

    final billed = fare.billedAmount;
    final received = fare.receivedAmount;
    if (billed != null && received != null && received < billed) {
      return (formatRupiah(billed - received), Icons.money_off, Colors.red);
    }
    return null;
  }

  void _showMakanSheet(BuildContext context, FinanceProvider provider) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _MakanQuickSheet(provider: provider),
    );
  }

  Future<bool> _confirmDeleteTrip(BuildContext context, FinanceProvider provider, DisplayEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Trip'),
        content: const Text('Hapus trip Grab ini?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(
            onPressed: () {
              provider.deleteGroup(entry.groupId!);
              Navigator.pop(ctx, true);
            },
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<bool> _confirmDeleteMakan(BuildContext context, FinanceProvider provider, DisplayEntry entry) =>
      _confirmDeleteCost(context, provider, entry, 'Hapus biaya makan ini?');

  Future<bool> _confirmDeleteFuel(BuildContext context, FinanceProvider provider, DisplayEntry entry) =>
      _confirmDeleteCost(context, provider, entry, 'Hapus catatan BBM ini?');

  Future<bool> _confirmDeleteService(BuildContext context, FinanceProvider provider, DisplayEntry entry) =>
      _confirmDeleteCost(context, provider, entry, 'Hapus catatan servis ini?');

  Future<bool> _confirmDeleteCost(
    BuildContext context,
    FinanceProvider provider,
    DisplayEntry entry,
    String question,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Catatan'),
        content: Text(question),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(
            onPressed: () {
              provider.deleteTransaction(entry.primary.id);
              Navigator.pop(ctx, true);
            },
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

/// Quick "Catat Makan" sheet opened from the Grab tab's app bar, usable as
/// many times a day as needed. Books straight to the "makan" category
/// under "Trip Grab" like any other Grab-related cost.
class _MakanQuickSheet extends StatefulWidget {
  final FinanceProvider provider;

  const _MakanQuickSheet({required this.provider});

  @override
  State<_MakanQuickSheet> createState() => _MakanQuickSheetState();
}

class _MakanQuickSheetState extends State<_MakanQuickSheet> {
  final _amountCtrl = TextEditingController();
  bool _telur = false;
  int _telurCount = 1;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hargaTelur = widget.provider.hargaTelur;
    final makanAmount = parseFormattedAmount(_amountCtrl.text);
    final total = makanAmount + (_telur ? _telurCount * hargaTelur : 0);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Catat Makan', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          AmountField(
            controller: _amountCtrl,
            label: 'Biaya Makan',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 4),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _telur,
            onChanged: (v) => setState(() => _telur = v ?? false),
            title: Text('+ Telur (Rp${formatPlainThousands(hargaTelur)} / butir)'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          if (_telur)
            Row(
              children: [
                const Text('Jumlah telur'),
                const Spacer(),
                IconButton(
                  onPressed: _telurCount > 1 ? () => setState(() => _telurCount--) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('$_telurCount', style: const TextStyle(fontSize: 15)),
                IconButton(
                  onPressed: () => setState(() => _telurCount++),
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
          const SizedBox(height: 8),
          if (total > 0)
            Align(
              alignment: Alignment.centerRight,
              child: Text('Total: ${formatRupiah(total)}'),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: total <= 0 ? null : () => _save(total),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  Future<void> _save(double total) async {
    final telurNote = _telurCount == 1 ? 'Telur' : '$_telurCount Telur';
    await widget.provider.addTransaction(TransactionModel(
      id: widget.provider.generateId(),
      type: TxType.expense,
      amount: total,
      categoryId: 'makan',
      date: nowWib(),
      note: _telur ? 'Makan + $telurNote' : 'Makan',
      groupLabel: 'Trip Grab',
      walletId: kWalletCash,
    ));
    if (mounted) Navigator.pop(context);
  }
}

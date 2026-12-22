import 'package:flutter/foundation.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/investment_model.dart';
import '../models/transaction_model.dart';
import 'finance_provider.dart';

/// Investments live outside the income/expense ledger: moving money in or
/// out books an isTransfer wallet row (so the dompet balance is right) but
/// never counts as Pemasukan/Pengeluaran, and gains only show up here —
/// so "Pemasukan" on Beranda stays what was actually earned.
class InvestmentProvider extends ChangeNotifier {
  int _counter = 0;
  String _id() => 'inv_${DateTime.now().microsecondsSinceEpoch}_${_counter++}';

  /// Tells listeners to rebuild — used after a backup restore writes
  /// straight into Hive.
  void refresh() => notifyListeners();

  /// Active ones first (biggest value first), then fully-withdrawn ones.
  List<InvestmentModel> get investments {
    final list = HiveBoxes.investments.values.toList();
    list.sort((a, b) {
      if (a.isClosed != b.isClosed) return a.isClosed ? 1 : -1;
      return b.currentValue.compareTo(a.currentValue);
    });
    return list;
  }

  InvestmentModel? byId(String id) => HiveBoxes.investments.get(id);

  double get totalValue => HiveBoxes.investments.values.fold(0.0, (s, i) => s + i.currentValue);
  double get totalDeposited => HiveBoxes.investments.values.fold(0.0, (s, i) => s + i.totalDeposited);
  double get totalProfit => HiveBoxes.investments.values.fold(0.0, (s, i) => s + i.profit);
  double get totalProfitPercent => totalDeposited <= 0 ? 0 : totalProfit / totalDeposited * 100;

  Future<TransactionModel> _bookWalletRow({
    required InvestmentModel inv,
    required InvestmentEntryKind kind,
    required double amount,
    required String walletId,
    required DateTime date,
    required FinanceProvider finance,
    String? note,
  }) async {
    final isDeposit = kind == InvestmentEntryKind.deposit;
    final tx = TransactionModel(
      id: finance.generateId(),
      type: isDeposit ? TxType.expense : TxType.income,
      amount: amount,
      categoryId: isDeposit ? kCatInvestasiMasuk : kCatInvestasiCair,
      date: date,
      note: note ?? (isDeposit ? 'Ke investasi ${inv.name}' : 'Cair dari investasi ${inv.name}'),
      walletId: walletId,
      isTransfer: true,
    );
    await finance.addTransaction(tx);
    return tx;
  }

  Future<InvestmentModel> addInvestment({
    required String name,
    required InvestmentKind kind,
    required double initialAmount,
    required DateTime date,
    required FinanceProvider finance,
    String? walletId,
    String? note,
  }) async {
    final inv = InvestmentModel(id: _id(), name: name.trim(), kind: kind, createdAt: date, note: note);
    if (initialAmount > 0) {
      // No walletId = money that was already invested before it was
      // tracked here, so no dompet is touched.
      final tx = walletId == null
          ? null
          : await _bookWalletRow(
              inv: inv,
              kind: InvestmentEntryKind.deposit,
              amount: initialAmount,
              walletId: walletId,
              date: date,
              finance: finance,
            );
      inv.entries.add(InvestmentEntry(
        id: _id(),
        kind: InvestmentEntryKind.deposit,
        amount: initialAmount,
        date: date,
        note: walletId == null ? 'Modal awal (sudah ada sebelumnya)' : 'Modal awal',
        walletId: walletId,
        transactionId: tx?.id,
      ));
    }
    await HiveBoxes.investments.put(inv.id, inv);
    notifyListeners();
    return inv;
  }

  Future<void> updateInfo(InvestmentModel inv, {required String name, required InvestmentKind kind, String? note}) async {
    inv
      ..name = name.trim()
      ..kind = kind
      ..note = note;
    await HiveBoxes.investments.put(inv.id, inv);
    notifyListeners();
  }

  /// Tambah Dana (deposit) or Tarik Dana (withdraw): moves [amount] out of
  /// / into [walletId] and records it on the investment.
  Future<void> moveMoney(
    InvestmentModel inv, {
    required InvestmentEntryKind kind,
    required double amount,
    required String walletId,
    required DateTime date,
    required FinanceProvider finance,
    String? note,
  }) async {
    assert(kind != InvestmentEntryKind.valuation);
    if (amount <= 0) return;
    final tx = await _bookWalletRow(
      inv: inv,
      kind: kind,
      amount: amount,
      walletId: walletId,
      date: date,
      finance: finance,
    );
    inv.entries = [
      ...inv.entries,
      InvestmentEntry(
        id: _id(),
        kind: kind,
        amount: amount,
        date: date,
        note: note,
        walletId: walletId,
        transactionId: tx.id,
      ),
    ];
    await HiveBoxes.investments.put(inv.id, inv);
    notifyListeners();
  }

  /// Update Nilai: "on [date] it was worth [value]". Touches no dompet.
  Future<void> addValuation(InvestmentModel inv, {required double value, required DateTime date, String? note}) async {
    inv.entries = [
      ...inv.entries,
      InvestmentEntry(id: _id(), kind: InvestmentEntryKind.valuation, amount: value, date: date, note: note),
    ];
    await HiveBoxes.investments.put(inv.id, inv);
    notifyListeners();
  }

  /// The value the investment had just before [date] — what a new
  /// valuation on that date is compared against.
  double valueBefore(InvestmentModel inv, DateTime date) {
    var last = 0.0;
    for (final p in inv.valueHistory) {
      if (DateTime(p.date.year, p.date.month, p.date.day).isAfter(date)) break;
      last = p.value;
    }
    return last;
  }

  /// Why this entry can't be added, or null when it can.
  String? checkAdd(InvestmentModel inv, InvestmentEntryKind kind, double amount, DateTime date) =>
      inv.problemWith([...inv.entries, InvestmentEntry(id: '', kind: kind, amount: amount, date: date)]);

  /// Why [entry] can't be deleted, or null when it can.
  String? checkDelete(InvestmentModel inv, InvestmentEntry entry) =>
      inv.problemWith(inv.entries.where((e) => e.id != entry.id).toList()) == null
          ? null
          : 'Hapus dulu riwayat setelahnya';

  Future<void> deleteEntry(InvestmentModel inv, InvestmentEntry entry, FinanceProvider finance) async {
    if (entry.transactionId != null) await finance.deleteTransaction(entry.transactionId!);
    inv.entries = inv.entries.where((e) => e.id != entry.id).toList();
    await HiveBoxes.investments.put(inv.id, inv);
    notifyListeners();
  }

  /// Removes the investment and every wallet row it booked, so the dompets
  /// go back to how they were before it existed.
  Future<void> deleteInvestment(InvestmentModel inv, FinanceProvider finance) async {
    for (final e in inv.entries) {
      if (e.transactionId != null) await finance.deleteTransaction(e.transactionId!);
    }
    await HiveBoxes.investments.delete(inv.id);
    notifyListeners();
  }
}

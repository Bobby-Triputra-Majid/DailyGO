import 'package:flutter/foundation.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/titipan_model.dart';
import '../models/transaction_model.dart';
import 'finance_provider.dart';

/// Titipan: money received only to be passed on. Every wallet row it books
/// is isTransfer, so dompet balances are right but Pemasukan/Pengeluaran
/// and Penghasilan never see it.
class TitipanProvider extends ChangeNotifier {
  int _counter = 0;
  String _id() => 'titip_${DateTime.now().microsecondsSinceEpoch}_${_counter++}';

  void refresh() => notifyListeners();

  List<TitipanModel> get _all => HiveBoxes.titipan.values.toList();

  /// Not fully passed on yet, oldest first (the one waiting longest on top).
  List<TitipanModel> get pending => _all.where((t) => !t.isDone).toList()..sort((a, b) => a.date.compareTo(b.date));

  /// Fully passed on, most recently finished first.
  List<TitipanModel> get done =>
      _all.where((t) => t.isDone).toList()..sort((a, b) => (b.doneDate ?? b.date).compareTo(a.doneDate ?? a.date));

  double get totalPending => pending.fold(0.0, (s, t) => s + t.remaining);

  List<String> get knownNames {
    final seen = <String, String>{};
    for (final t in _all) {
      seen.putIfAbsent(t.personName.trim().toLowerCase(), () => t.personName.trim());
    }
    return seen.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<void> add({
    required String personName,
    required double amount,
    required String walletId,
    required DateTime date,
    required FinanceProvider finance,
    String? note,
  }) async {
    final name = personName.trim();
    final tx = TransactionModel(
      id: finance.generateId(),
      type: TxType.income,
      amount: amount,
      categoryId: kCatTitipanMasuk,
      date: date,
      note: note == null ? 'Titipan dari $name' : 'Titipan dari $name · $note',
      walletId: walletId,
      isTransfer: true,
    );
    await finance.addTransaction(tx);
    final t = TitipanModel(
      id: _id(),
      personName: name,
      amount: amount,
      date: date,
      walletId: walletId,
      note: note,
      transactionId: tx.id,
    );
    await HiveBoxes.titipan.put(t.id, t);
    notifyListeners();
  }

  /// "Sudah di-TF": passes [amount] (clamped to what's left) on from
  /// [walletId].
  Future<void> forward(
    TitipanModel t, {
    required double amount,
    required String walletId,
    required DateTime date,
    required FinanceProvider finance,
  }) async {
    final pay = amount > t.remaining ? t.remaining : amount;
    if (pay <= 0) return;
    final tx = TransactionModel(
      id: finance.generateId(),
      type: TxType.expense,
      amount: pay,
      categoryId: kCatTitipanKeluar,
      date: date,
      note: 'Titipan ${t.personName} diteruskan',
      walletId: walletId,
      isTransfer: true,
    );
    await finance.addTransaction(tx);
    t.forwards = [
      ...t.forwards,
      TitipanForward(id: _id(), amount: pay, date: date, walletId: walletId, transactionId: tx.id),
    ];
    await HiveBoxes.titipan.put(t.id, t);
    notifyListeners();
  }

  /// Undoes one "Sudah di-TF" — the money goes back into its dompet and
  /// the titipan is pending again.
  Future<void> undoForward(TitipanModel t, TitipanForward f, FinanceProvider finance) async {
    await finance.deleteTransaction(f.transactionId);
    t.forwards = t.forwards.where((x) => x.id != f.id).toList();
    await HiveBoxes.titipan.put(t.id, t);
    notifyListeners();
  }

  /// Removes the titipan and every wallet row it booked.
  Future<void> delete(TitipanModel t, FinanceProvider finance) async {
    await finance.deleteTransaction(t.transactionId);
    for (final f in t.forwards) {
      await finance.deleteTransaction(f.transactionId);
    }
    await HiveBoxes.titipan.delete(t.id);
    notifyListeners();
  }
}

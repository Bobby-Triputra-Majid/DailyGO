import 'package:flutter/foundation.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/debt_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../utils/date_period.dart';
import 'finance_provider.dart';

/// Tracks utang/piutang (debt/receivable), kept separate from the
/// income/expense ledger so Saldo and Laporan only reflect money actually
/// earned or spent, not money just owed. A debt only turns into a real
/// transaction once it's marked Lunas (paid off).
class AssetProvider extends ChangeNotifier {
  /// Tells listeners to rebuild without changing anything itself — used
  /// after a bulk restore (e.g. importing a backup) writes straight into
  /// Hive, bypassing the usual add/update/delete methods.
  void refresh() {
    _sortedDebtsCache = null;
    notifyListeners();
  }

  // Same reasoning as FinanceProvider's transaction cache: debts is read
  // several times per build (unpaid, by-person, totals, ...), so the sort
  // is cached and invalidated only by the write methods below.
  List<DebtModel>? _sortedDebtsCache;

  List<DebtModel> get debts {
    return _sortedDebtsCache ??= (HiveBoxes.debts.values.toList()..sort((a, b) => b.date.compareTo(a.date)));
  }

  List<DebtModel> get unpaidDebts => debts.where((d) => !d.isPaid).toList();

  /// All debt records for one person (matched case/whitespace-insensitively),
  /// newest first.
  List<DebtModel> debtsForPerson(String personName) {
    final key = personName.trim().toLowerCase();
    return debts.where((d) => d.personName.trim().toLowerCase() == key).toList();
  }

  /// Debts grouped into one bubble per person, so someone with several
  /// records (e.g. borrowed on different days) shows up once instead of
  /// as separate rows. People with something still unpaid are listed
  /// first, then alphabetically.
  List<DebtPersonSummary> get debtsByPerson {
    final grouped = <String, List<DebtModel>>{};
    for (final d in debts) {
      grouped.putIfAbsent(d.personName.trim().toLowerCase(), () => []).add(d);
    }
    final list = grouped.values.map((entries) => DebtPersonSummary(entries)).toList();
    list.sort((a, b) {
      if (a.hasUnpaid != b.hasUnpaid) return a.hasUnpaid ? -1 : 1;
      return a.personName.toLowerCase().compareTo(b.personName.toLowerCase());
    });
    return list;
  }

  /// Distinct, alphabetically-sorted person names seen so far — used to
  /// let the user quickly pick an existing person instead of retyping
  /// (and risking a typo that would create a separate, unmerged group).
  List<String> get knownPersonNames {
    final names = debtsByPerson.map((p) => p.personName).toList();
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  }

  double get totalReceivable => unpaidDebts
      .where((d) => d.direction == DebtDirection.theyOweMe)
      .fold(0.0, (s, d) => s + d.remaining);

  double get totalPayable => unpaidDebts
      .where((d) => d.direction == DebtDirection.iOweThem)
      .fold(0.0, (s, d) => s + d.remaining);

  String _generateId() => '${DateTime.now().microsecondsSinceEpoch}_${_counter++}';
  int _counter = 0;

  /// Creates or updates the single wallet transaction standing for this
  /// debt's own creation — e.g. lending Rp100.000 out (piutang) really
  /// does take Rp100.000 out of some dompet right now, same as borrowing
  /// (utang) really does put money into one. Tagged [TransactionModel.isTransfer]
  /// so it still moves [DebtModel.walletId]'s balance without counting as
  /// real income/expense in Pemasukan/Laporan — lending cash out isn't a
  /// loss, it's just turning cash into a receivable. Only used by
  /// [addDebt]; edits go through [updateDebt], which deliberately leaves
  /// the booked amount alone.
  Future<void> _syncOriginTransaction(DebtModel debt, FinanceProvider financeProvider) async {
    final walletId = debt.walletId;
    if (walletId == null) return;
    final isReceivable = debt.direction == DebtDirection.theyOweMe;
    final existing = debt.originTransactionId == null ? null : HiveBoxes.transactions.get(debt.originTransactionId);
    final tx = existing ??
        TransactionModel(
          id: financeProvider.generateId(),
          type: TxType.expense,
          amount: 0,
          categoryId: '',
          date: debt.date,
        );
    tx
      ..type = isReceivable ? TxType.expense : TxType.income
      ..amount = debt.amount
      ..categoryId = isReceivable ? 'piutang_keluar' : 'utang_masuk'
      ..date = debt.date
      ..note = isReceivable ? 'Piutang ke ${debt.personName}' : 'Utang dari ${debt.personName}'
      ..walletId = walletId
      ..isTransfer = true;
    if (existing == null) {
      await financeProvider.addTransaction(tx);
      debt.originTransactionId = tx.id;
    } else {
      await financeProvider.updateTransaction(tx);
    }
  }

  Future<DebtModel> addDebt({
    required String personName,
    required double amount,
    required DebtDirection direction,
    required DateTime date,
    required String walletId,
    required FinanceProvider financeProvider,
    String? note,
  }) async {
    final debt = DebtModel(
      id: _generateId(),
      personName: personName,
      amount: amount,
      direction: direction,
      date: date,
      note: note,
      walletId: walletId,
    );
    await _syncOriginTransaction(debt, financeProvider);
    await HiveBoxes.debts.put(debt.id, debt);
    _sortedDebtsCache = null;
    notifyListeners();
    return debt;
  }

  /// Saves edits to a debt record. By default editing is bookkeeping, not
  /// new money changing hands, so it never creates a wallet transaction
  /// and leaves the amount of the one booked at creation alone — e.g. an
  /// utang that grows from Rp700.000 to Rp800.000 (interest) doesn't
  /// mean another Rp100.000 landed in the dompet. The origin row's
  /// dompet/date/direction/label still follow the edit.
  ///
  /// [walletAmountDelta] is for the other case — the amount was simply
  /// mistyped (e.g. 1.000.000 instead of 100.000) — and shifts the origin
  /// row by that same difference so the dompet follows the correction.
  /// It's applied as a difference, not by overwriting with the new total,
  /// so earlier "Tambah Tagihan"/note-only changes (already in the debt's
  /// amount but never in the dompet) stay out of the dompet.
  ///
  /// A legacy debt with no origin row stays without one (previously an
  /// edit booked its full amount into Cash as if it were just borrowed).
  Future<void> updateDebt(DebtModel debt, FinanceProvider financeProvider, {double walletAmountDelta = 0}) async {
    final origin = debt.originTransactionId == null ? null : HiveBoxes.transactions.get(debt.originTransactionId);
    if (origin == null) {
      debt.originTransactionId = null;
      debt.walletId = null;
    } else {
      final isReceivable = debt.direction == DebtDirection.theyOweMe;
      origin
        ..type = isReceivable ? TxType.expense : TxType.income
        ..categoryId = isReceivable ? 'piutang_keluar' : 'utang_masuk'
        ..date = debt.date
        ..note = isReceivable ? 'Piutang ke ${debt.personName}' : 'Utang dari ${debt.personName}'
        ..walletId = debt.walletId ?? origin.walletId;
      if (walletAmountDelta != 0) {
        origin.amount = (origin.amount + walletAmountDelta).clamp(0.0, double.infinity);
      }
      await financeProvider.updateTransaction(origin);
    }
    await HiveBoxes.debts.put(debt.id, debt);
    _sortedDebtsCache = null;
    notifyListeners();
  }

  /// Deletes a debt record, along with the wallet transaction booked for
  /// its creation and every payment transaction ever booked toward it —
  /// otherwise those entries would keep showing up in Riwayat Transaksi
  /// and dompet balances after the debt itself is gone.
  Future<void> deleteDebt(String id, FinanceProvider financeProvider) async {
    final debt = HiveBoxes.debts.get(id);
    if (debt != null) {
      for (final txId in debt.settlementTransactionIds) {
        await financeProvider.deleteTransaction(txId);
      }
      if (debt.originTransactionId != null) {
        await financeProvider.deleteTransaction(debt.originTransactionId!);
      }
    }
    await HiveBoxes.debts.delete(id);
    _sortedDebtsCache = null;
    notifyListeners();
  }

  /// Deletes every debt record for one person at once — used when the
  /// whole bubble is swiped away from the Piutang list. See [deleteDebt]
  /// for why [financeProvider] matters.
  Future<void> deletePersonDebts(String personName, FinanceProvider financeProvider) async {
    final matching = debtsForPerson(personName);
    for (final d in matching) {
      for (final txId in d.settlementTransactionIds) {
        await financeProvider.deleteTransaction(txId);
      }
      if (d.originTransactionId != null) {
        await financeProvider.deleteTransaction(d.originTransactionId!);
      }
    }
    for (final d in matching) {
      await HiveBoxes.debts.delete(d.id);
    }
    _sortedDebtsCache = null;
    notifyListeners();
  }

  /// "Tambah Tagihan" — grows an existing utang (e.g. another purchase
  /// on Spaylater this month) instead of creating a new record. No dompet
  /// moves: the goods were bought on credit, and the money only leaves a
  /// dompet when the utang is paid (Bayar Sebagian / Tandai Lunas books
  /// that as a real expense). The origin wallet row, if any, is left
  /// alone for the same reason.
  Future<void> addToDebt(DebtModel debt, double amount, {String? note}) async {
    if (debt.isPaid || amount <= 0) return;
    final trimmed = note?.trim();
    debt.amount += amount;
    debt.additions = [
      ...debt.additions,
      DebtAddition(amount: amount, date: nowWib(), note: (trimmed == null || trimmed.isEmpty) ? null : trimmed),
    ];
    await HiveBoxes.debts.put(debt.id, debt);
    _sortedDebtsCache = null;
    notifyListeners();
  }

  /// Marks a debt as fully paid off in one go — just pays whatever is
  /// still [DebtModel.remaining].
  Future<void> markDebtPaid(DebtModel debt, FinanceProvider financeProvider, {String walletId = kWalletCash}) {
    return payDebt(debt, debt.remaining, financeProvider, walletId: walletId);
  }

  /// Books a payment toward a debt — the full remaining balance, or only
  /// part of it (e.g. owed Rp100.000, pays Rp70.000 now, Rp30.000 stays
  /// owed). If it was money owed *to* the user, this books an income
  /// transaction ("Pelunasan"/"Pembayaran"); if the user owed someone
  /// else, an expense — either way it's the first time this money is
  /// recognised as actually changing hands. [amount] is clamped to what's
  /// actually still owed, and amounts that pay it off fully mark it Lunas.
  /// [walletId] defaults to Cash since there's no wallet picker for this
  /// yet — without it, the payment would reduce Saldo but never show up
  /// in any dompet's balance/history.
  Future<void> payDebt(DebtModel debt, double amount, FinanceProvider financeProvider, {String walletId = kWalletCash}) async {
    if (debt.isPaid || amount <= 0) return;
    final payment = amount > debt.remaining ? debt.remaining : amount;
    final isFullPayment = payment >= debt.remaining;
    final paidAt = nowWib();

    final tx = TransactionModel(
      id: financeProvider.generateId(),
      type: debt.direction == DebtDirection.theyOweMe ? TxType.income : TxType.expense,
      amount: payment,
      categoryId: debt.direction == DebtDirection.theyOweMe ? 'piutang_lunas' : 'bayar_utang',
      date: paidAt,
      note: debt.direction == DebtDirection.theyOweMe
          ? (isFullPayment ? 'Pelunasan dari ${debt.personName}' : 'Pembayaran sebagian dari ${debt.personName}')
          : (isFullPayment ? 'Pelunasan ke ${debt.personName}' : 'Pembayaran sebagian ke ${debt.personName}'),
      walletId: walletId,
    );
    await financeProvider.addTransaction(tx);

    debt.paidAmount += payment;
    debt.settlementTransactionIds = [...debt.settlementTransactionIds, tx.id];
    if (isFullPayment) {
      debt.isPaid = true;
      debt.paidDate = paidAt;
    }
    await HiveBoxes.debts.put(debt.id, debt);
    _sortedDebtsCache = null;
    notifyListeners();
  }
}

/// A read-only view combining every debt record that belongs to one
/// person, for the grouped "one bubble per person" list.
class DebtPersonSummary {
  final List<DebtModel> entries;

  DebtPersonSummary(this.entries);

  String get personName => entries.first.personName;
  bool get hasUnpaid => entries.any((d) => !d.isPaid);

  double get unpaidReceivable => entries
      .where((d) => !d.isPaid && d.direction == DebtDirection.theyOweMe)
      .fold(0.0, (s, d) => s + d.remaining);

  double get unpaidPayable => entries
      .where((d) => !d.isPaid && d.direction == DebtDirection.iOweThem)
      .fold(0.0, (s, d) => s + d.remaining);

  double get net => unpaidReceivable - unpaidPayable;
}

import 'package:flutter/foundation.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/debt_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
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

  /// Everyone who ever owed the user, to pick from when splitting a bill.
  List<String> get borrowerNames => [
        for (final name in knownPersonNames)
          if (debtsForPerson(name).any((d) => d.direction == DebtDirection.theyOweMe)) name,
      ];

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

  // ---- Goods bought on credit ----
  //
  // Two rows sharing a groupId, both in [kWalletKredit]: the usual
  // 'utang_masuk' row (the debt's origin or addition points at it) and an
  // ordinary expense. The only other debt rows with a groupId are the
  // payments of [payDebts], which are never transfers.

  TransactionModel? _groupRow(String? groupId, {required bool transfer}) {
    if (groupId == null) return null;
    for (final t in HiveBoxes.transactions.values) {
      if (t.groupId == groupId && t.isTransfer == transfer) return t;
    }
    return null;
  }

  /// The expense booked together with utang row [txId]; null when that was
  /// money borrowed.
  TransactionModel? purchaseOf(String? txId) =>
      _groupRow(txId == null ? null : HiveBoxes.transactions.get(txId)?.groupId, transfer: false);

  bool hasPurchase(DebtModel debt) =>
      purchaseOf(debt.originTransactionId) != null || debt.additions.any((a) => purchaseOf(a.transactionId) != null);

  /// The debt that expense [txId] was bought on, or null.
  DebtModel? debtForPurchase(String txId) {
    final row = _groupRow(HiveBoxes.transactions.get(txId)?.groupId, transfer: true);
    if (row == null || row.categoryId != 'utang_masuk') return null;
    for (final d in HiveBoxes.debts.values) {
      if (d.originTransactionId == row.id || d.additions.any((a) => a.transactionId == row.id)) return d;
    }
    return null;
  }

  /// Category of the latest thing bought from [personName], to suggest it
  /// again; null when the latest utang was money.
  String? lastPurchaseCategory(String personName) {
    for (final d in debtsForPerson(personName)) {
      if (d.direction != DebtDirection.iOweThem) continue;
      for (final id in [...d.additions.reversed.map((a) => a.transactionId), d.originTransactionId]) {
        if (id != null) return purchaseOf(id)?.categoryId;
      }
    }
    return null;
  }

  /// Makes utang row [row] a purchase in [categoryId], or updates the one it
  /// already is.
  Future<void> _syncPurchase(
    TransactionModel row,
    String categoryId,
    String? note,
    FinanceProvider financeProvider,
  ) async {
    row
      ..groupId ??= financeProvider.generateId()
      ..walletId = kWalletKredit;
    await financeProvider.updateTransaction(row);
    final expense = _groupRow(row.groupId, transfer: false) ??
        TransactionModel(
          id: financeProvider.generateId(),
          type: TxType.expense,
          amount: 0,
          categoryId: categoryId,
          date: row.date,
          groupId: row.groupId,
          walletId: kWalletKredit,
        );
    expense
      ..amount = row.amount
      ..categoryId = categoryId
      ..date = row.date
      ..note = note;
    await financeProvider.updateTransaction(expense);
  }

  /// [purchaseCategoryId] is for something bought on credit: it's booked as
  /// an expense right away and no dompet moves ([walletId] is ignored).
  Future<DebtModel> addDebt({
    required String personName,
    required double amount,
    required DebtDirection direction,
    required DateTime date,
    required String walletId,
    required FinanceProvider financeProvider,
    String? note,
    String? purchaseCategoryId,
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
    if (purchaseCategoryId != null) {
      debt.walletId = null;
      await _syncPurchase(
          HiveBoxes.transactions.get(debt.originTransactionId)!, purchaseCategoryId, note, financeProvider);
    }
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
  /// so earlier note-only changes (already in the debt's amount but never
  /// in the dompet) stay out of the dompet. A reduction bigger than the
  /// origin row itself spills over into the "Tambah Utang" rows.
  ///
  /// A legacy debt with no origin row stays without one (previously an
  /// edit booked its full amount into Cash as if it were just borrowed).
  ///
  /// [purchaseCategoryId] says whether the debt's first row is something
  /// bought on credit; leaving it null makes it money borrowed into
  /// [DebtModel.walletId].
  Future<void> updateDebt(
    DebtModel debt,
    FinanceProvider financeProvider, {
    double walletAmountDelta = 0,
    String? purchaseCategoryId,
  }) async {
    final isReceivable = debt.direction == DebtDirection.theyOweMe;
    var delta = walletAmountDelta;
    final origin = debt.originTransactionId == null ? null : HiveBoxes.transactions.get(debt.originTransactionId);
    if (origin == null) {
      debt.originTransactionId = null;
      debt.walletId = null;
    } else {
      origin
        ..type = isReceivable ? TxType.expense : TxType.income
        ..categoryId = isReceivable ? 'piutang_keluar' : 'utang_masuk'
        ..date = debt.date
        ..note = isReceivable ? 'Piutang ke ${debt.personName}' : 'Utang dari ${debt.personName}'
        ..walletId = debt.walletId ?? origin.walletId;
      if (delta != 0) {
        final target = origin.amount + delta;
        origin.amount = target < 0 ? 0 : target;
        delta = target < 0 ? target : 0;
      }
      if (purchaseCategoryId != null) {
        debt.walletId = null;
        await _syncPurchase(origin, purchaseCategoryId, debt.note, financeProvider);
      } else {
        final purchase = purchaseOf(origin.id);
        origin.groupId = null;
        await financeProvider.updateTransaction(origin);
        if (purchase != null) await financeProvider.deleteTransaction(purchase.id);
      }
    }
    for (final a in debt.additions) {
      final tx = a.transactionId == null ? null : HiveBoxes.transactions.get(a.transactionId);
      if (tx == null) continue;
      tx
        ..type = isReceivable ? TxType.expense : TxType.income
        ..categoryId = isReceivable ? 'piutang_keluar' : 'utang_masuk'
        ..note = _additionLabel(debt, a.note);
      if (delta < 0) {
        final target = tx.amount + delta;
        tx.amount = target < 0 ? 0 : target;
        delta = target < 0 ? target : 0;
      }
      await financeProvider.updateTransaction(tx);
      final purchase = purchaseOf(tx.id);
      if (purchase != null) await _syncPurchase(tx, purchase.categoryId, a.note, financeProvider);
    }
    // Editing the amount can settle a partly-paid debt, or reopen a paid one.
    _refreshPaidStatus(debt);
    await HiveBoxes.debts.put(debt.id, debt);
    _sortedDebtsCache = null;
    notifyListeners();
  }

  void _refreshPaidStatus(DebtModel debt) {
    final settled = debt.paidAmount > 0 && debt.remaining <= 0;
    if (settled == debt.isPaid) return;
    debt.isPaid = settled;
    debt.paidDate = settled ? nowWib() : null;
  }

  /// The debt that transaction [txId] is a payment for, or null when it's
  /// an ordinary transaction.
  DebtModel? debtForPayment(String txId) {
    for (final d in HiveBoxes.debts.values) {
      if (d.settlementTransactionIds.contains(txId)) return d;
    }
    return null;
  }

  /// Deletes a transaction from a transaction list. If it was a payment
  /// toward a debt, that amount becomes owed again; if it was bought on
  /// credit, it's no longer owed.
  Future<void> deleteTransaction(String txId, FinanceProvider financeProvider) async {
    final boughtOn = debtForPurchase(txId);
    if (boughtOn != null) return _deletePurchase(txId, boughtOn, financeProvider);
    final debt = debtForPayment(txId);
    final amount = HiveBoxes.transactions.get(txId)?.amount ?? 0;
    await financeProvider.deleteTransaction(txId);
    if (debt == null) return;
    debt.settlementTransactionIds = debt.settlementTransactionIds.where((id) => id != txId).toList();
    await _changePaid(debt, -amount);
  }

  /// Deletes everything a list row stands for, putting back what it did to
  /// any debt.
  Future<void> deleteEntry(DisplayEntry entry, FinanceProvider financeProvider) async {
    final groupId = entry.groupId;
    if (groupId != null && debtForPayment(entry.primary.id) != null) {
      // The list may be filtered, so take every row of the payment.
      final ids = HiveBoxes.transactions.values.where((t) => t.groupId == groupId).map((t) => t.id).toList();
      for (final id in ids) {
        await deleteTransaction(id, financeProvider);
      }
    } else if (entry.isGroup || entry.isGrabTrip) {
      await financeProvider.deleteGroup(groupId!);
    } else {
      await deleteTransaction(entry.primary.id, financeProvider);
    }
  }

  /// What to ask before [deleteTransaction].
  String deleteQuestion(String txId) =>
      debtForPurchase(txId) != null
          ? 'Hapus belanja ini? Utangnya ikut berkurang.'
          : debtForPayment(txId) != null
              ? 'Hapus pembayaran ini? Utangnya kembali belum dibayar.'
              : 'Hapus transaksi ini?';

  Future<void> _deletePurchase(String txId, DebtModel debt, FinanceProvider financeProvider) async {
    final expense = HiveBoxes.transactions.get(txId)!;
    final row = _groupRow(expense.groupId, transfer: true)!;
    await financeProvider.deleteGroup(expense.groupId!);
    if (debt.originTransactionId == row.id) {
      debt.originTransactionId = null;
    } else {
      debt.additions = debt.additions.where((a) => a.transactionId != row.id).toList();
    }
    final left = debt.amount - expense.amount;
    debt.amount = left < debt.paidAmount ? debt.paidAmount : left;
    if (debt.amount <= 0) {
      await deleteDebt(debt.id, financeProvider);
    } else {
      await _changePaid(debt, 0);
    }
  }

  /// Saves an edited transaction whose amount used to be [oldAmount]. If
  /// it's a payment toward a debt, or was bought on one, what's still owed
  /// follows the change.
  Future<void> updateTransaction(TransactionModel tx, double oldAmount, FinanceProvider financeProvider) async {
    await financeProvider.updateTransaction(tx);
    final boughtOn = debtForPurchase(tx.id);
    if (boughtOn != null) {
      final row = _groupRow(tx.groupId, transfer: true)!
        ..amount = tx.amount
        ..date = tx.date;
      await financeProvider.updateTransaction(row);
      boughtOn.amount += tx.amount - oldAmount;
      if (boughtOn.originTransactionId == row.id) {
        boughtOn
          ..date = tx.date
          ..note = tx.note;
      } else {
        boughtOn.additions = [
          for (final a in boughtOn.additions)
            a.transactionId == row.id
                ? DebtAddition(amount: tx.amount, date: tx.date, note: tx.note, transactionId: row.id)
                : a,
        ];
      }
      return _changePaid(boughtOn, 0);
    }
    final debt = debtForPayment(tx.id);
    if (debt != null) await _changePaid(debt, tx.amount - oldAmount);
  }

  Future<void> _changePaid(DebtModel debt, double delta) async {
    debt.paidAmount = (debt.paidAmount + delta).clamp(0.0, debt.amount);
    _refreshPaidStatus(debt);
    await HiveBoxes.debts.put(debt.id, debt);
    _sortedDebtsCache = null;
    notifyListeners();
  }

  String _additionLabel(DebtModel debt, String? note) {
    final base = debt.direction == DebtDirection.theyOweMe
        ? 'Tambah piutang ke ${debt.personName}'
        : 'Tambah utang dari ${debt.personName}';
    return note == null ? base : '$base ($note)';
  }

  /// Removes every wallet transaction booked for [debt]: its creation, each
  /// "Tambah Utang", and each payment.
  Future<void> _deleteDebtTransactions(DebtModel debt, FinanceProvider financeProvider) async {
    // One by one: the rest of a [payDebts] payment belongs to other debts.
    for (final id in debt.settlementTransactionIds) {
      await financeProvider.deleteTransaction(id);
    }
    final ids = [
      ?debt.originTransactionId,
      for (final a in debt.additions) ?a.transactionId,
    ];
    for (final id in ids) {
      // Takes the expense along when it was bought on credit.
      final groupId = HiveBoxes.transactions.get(id)?.groupId;
      await (groupId == null ? financeProvider.deleteTransaction(id) : financeProvider.deleteGroup(groupId));
    }
  }

  /// Deletes a debt record, along with the wallet transaction booked for
  /// its creation and every payment transaction ever booked toward it —
  /// otherwise those entries would keep showing up in Riwayat Transaksi
  /// and dompet balances after the debt itself is gone.
  Future<void> deleteDebt(String id, FinanceProvider financeProvider) async {
    final debt = HiveBoxes.debts.get(id);
    if (debt != null) await _deleteDebtTransactions(debt, financeProvider);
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
      await _deleteDebtTransactions(d, financeProvider);
    }
    for (final d in matching) {
      await HiveBoxes.debts.delete(d.id);
    }
    _sortedDebtsCache = null;
    notifyListeners();
  }

  /// "Tambah Utang" — grows an existing utang instead of creating a new
  /// record. The borrowed money lands in [walletId], booked as its own
  /// transfer-tagged row like the one made at creation. Pass a null
  /// [walletId] when no money was received: then only the utang grows and
  /// no dompet moves. Goods bought on credit have a [purchaseCategoryId]
  /// instead, see [addDebt].
  Future<void> addToDebt(
    DebtModel debt,
    double amount,
    FinanceProvider financeProvider, {
    required String? walletId,
    String? note,
    String? purchaseCategoryId,
  }) async {
    if (debt.isPaid || amount <= 0) return;
    final trimmed = note?.trim();
    final cleanNote = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    final date = nowWib();
    String? transactionId;
    if (walletId != null || purchaseCategoryId != null) {
      final isReceivable = debt.direction == DebtDirection.theyOweMe;
      transactionId = financeProvider.generateId();
      await financeProvider.addTransaction(TransactionModel(
        id: transactionId,
        type: isReceivable ? TxType.expense : TxType.income,
        amount: amount,
        categoryId: isReceivable ? 'piutang_keluar' : 'utang_masuk',
        date: date,
        note: _additionLabel(debt, cleanNote),
        walletId: walletId,
        isTransfer: true,
      ));
      if (purchaseCategoryId != null) {
        await _syncPurchase(
            HiveBoxes.transactions.get(transactionId)!, purchaseCategoryId, cleanNote, financeProvider);
      }
    }
    debt.amount += amount;
    debt.additions = [
      ...debt.additions,
      DebtAddition(amount: amount, date: date, note: cleanNote, transactionId: transactionId),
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
    final kind = payment >= debt.remaining ? 'Pelunasan' : 'Pembayaran sebagian';
    await _bookPayment(debt, payment, financeProvider,
        walletId: walletId, date: nowWib(), note: _paymentNote(kind, debt));
    _sortedDebtsCache = null;
    notifyListeners();
  }

  /// How [amount] is spread over [debts]: each is paid off in the order
  /// given until the money runs out.
  static List<double> splitPayment(List<DebtModel> debts, double amount) {
    var left = amount;
    return [
      for (final d in debts)
        () {
          final part = left <= 0 ? 0.0 : (left < d.remaining ? left : d.remaining);
          left -= part;
          return part;
        }(),
    ];
  }

  /// One payment covering several of one person's debts, all in the same
  /// direction, see [splitPayment]. Every debt gets its own row, tied
  /// together by a groupId so they read as a single payment. Does nothing
  /// when [amount] is more than what's owed.
  Future<void> payDebts(
    List<DebtModel> debts,
    double amount,
    FinanceProvider financeProvider, {
    required String walletId,
    required DateTime date,
  }) async {
    final total = debts.fold(0.0, (s, d) => s + d.remaining);
    if (amount <= 0 || amount > total || debts.any((d) => d.direction != debts.first.direction)) return;
    final split = splitPayment(debts, amount);
    final note = _paymentNote(amount == total ? 'Pelunasan' : 'Cicilan', debts.first);
    final groupId = split.where((p) => p > 0).length > 1 ? financeProvider.generateId() : null;
    for (final (i, d) in debts.indexed) {
      if (split[i] <= 0) continue;
      await _bookPayment(d, split[i], financeProvider, walletId: walletId, date: date, note: note, groupId: groupId);
    }
    _sortedDebtsCache = null;
    notifyListeners();
  }

  String _paymentNote(String kind, DebtModel debt) =>
      '$kind ${debt.direction == DebtDirection.theyOweMe ? 'dari' : 'ke'} ${debt.personName}';

  Future<void> _bookPayment(
    DebtModel debt,
    double payment,
    FinanceProvider financeProvider, {
    required String walletId,
    required DateTime date,
    required String note,
    String? groupId,
  }) async {
    final isReceivable = debt.direction == DebtDirection.theyOweMe;
    final settles = payment >= debt.remaining;
    final tx = TransactionModel(
      id: financeProvider.generateId(),
      type: isReceivable ? TxType.income : TxType.expense,
      amount: payment,
      categoryId: isReceivable ? 'piutang_lunas' : 'bayar_utang',
      date: date,
      note: note,
      groupId: groupId,
      walletId: walletId,
    );
    await financeProvider.addTransaction(tx);

    debt.paidAmount = settles ? debt.amount : debt.paidAmount + payment;
    debt.settlementTransactionIds = [...debt.settlementTransactionIds, tx.id];
    if (settles) {
      debt.isPaid = true;
      debt.paidDate = date;
    }
    await HiveBoxes.debts.put(debt.id, debt);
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

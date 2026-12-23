import 'dart:convert';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/debt_model.dart';
import '../models/investment_model.dart';
import '../models/titipan_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import 'date_period.dart';

/// Serializes/restores everything in Hive (categories, transactions,
/// debts) as plain JSON, so the user has a way to back their data up and
/// bring it back later — local storage alone can be wiped by an app
/// uninstall or a cleared browser cache.
class BackupService {
  static const int _version = 1;

  static String exportToJson() {
    final data = {
      'version': _version,
      'exportedAt': nowWib().toIso8601String(),
      'categories': HiveBoxes.categories.values.map(_categoryToMap).toList(),
      'transactions': HiveBoxes.transactions.values.map(_transactionToMap).toList(),
      'debts': HiveBoxes.debts.values.map(_debtToMap).toList(),
      'wallets': HiveBoxes.wallets.values.map(_walletToMap).toList(),
      'investments': HiveBoxes.investments.values.map(_investmentToMap).toList(),
      'titipan': HiveBoxes.titipan.values.map(_titipanToMap).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Replaces everything currently stored with the contents of [jsonStr].
  static Future<void> importFromJson(String jsonStr) async {
    final data = jsonDecode(jsonStr) as Map<String, dynamic>;

    final categories = (data['categories'] as List? ?? [])
        .map((m) => _categoryFromMap(m as Map<String, dynamic>))
        .toList();
    final transactions = (data['transactions'] as List? ?? [])
        .map((m) => _transactionFromMap(m as Map<String, dynamic>))
        .toList();
    final debts = (data['debts'] as List? ?? [])
        .map((m) => _debtFromMap(m as Map<String, dynamic>))
        .toList();
    // Older backups (made before wallets were included) have no 'wallets'
    // key at all — restoring one of those must leave the current wallets
    // box alone, not wipe it down to nothing.
    final walletsData = data['wallets'] as List?;
    final wallets = walletsData?.map((m) => _walletFromMap(m as Map<String, dynamic>)).toList();

    // A backup made before investments existed has none — and its
    // transactions have none of the investment wallet rows either, so
    // keeping today's investments would leave them pointing at rows that
    // no longer exist. Restoring is a full snapshot: no key = no
    // investments.
    final investmentsData = data['investments'] as List?;
    final investments = investmentsData?.map((m) => _investmentFromMap(m as Map<String, dynamic>)).toList();

    final titipan = (data['titipan'] as List?)?.map((m) => _titipanFromMap(m as Map<String, dynamic>)).toList();

    await HiveBoxes.categories.clear();
    await HiveBoxes.transactions.clear();
    await HiveBoxes.debts.clear();

    for (final c in categories) {
      await HiveBoxes.categories.put(c.id, c);
    }
    for (final t in transactions) {
      await HiveBoxes.transactions.put(t.id, t);
    }
    for (final d in debts) {
      await HiveBoxes.debts.put(d.id, d);
    }
    await HiveBoxes.investments.clear();
    for (final i in investments ?? const <InvestmentModel>[]) {
      await HiveBoxes.investments.put(i.id, i);
    }
    // Categories added in later app versions (e.g. titipan/investasi)
    // aren't in an older backup — put them back right away instead of
    // only on the next app start.
    // Same reasoning as investments: no key = the snapshot had none.
    await HiveBoxes.titipan.clear();
    for (final t in titipan ?? const <TitipanModel>[]) {
      await HiveBoxes.titipan.put(t.id, t);
    }
    await HiveBoxes.seedDefaults();
    if (wallets != null) {
      await HiveBoxes.wallets.clear();
      for (final w in wallets) {
        await HiveBoxes.wallets.put(w.id, w);
      }
      // Grab trip entry assumes these 3 exist by id — restore them even if
      // a corrupted/edited backup was missing one.
      const defaults = {kWalletCash: 'Cash', kWalletSaldoGrab: 'Saldo Grab', kWalletBank: 'Bank'};
      for (final entry in defaults.entries) {
        if (!HiveBoxes.wallets.containsKey(entry.key)) {
          await HiveBoxes.wallets.put(entry.key, WalletModel(id: entry.key, name: entry.value, isDefault: true));
        }
      }
    }
  }

  static Map<String, dynamic> _categoryToMap(CategoryModel c) => {
        'id': c.id,
        'name': c.name,
        'type': c.type.index,
        'colorValue': c.colorValue,
        'iconCodePoint': c.iconCodePoint,
        'isDefault': c.isDefault,
        'isHidden': c.isHidden,
      };

  static CategoryModel _categoryFromMap(Map<String, dynamic> m) => CategoryModel(
        id: m['id'] as String,
        name: m['name'] as String,
        type: TxType.values[m['type'] as int],
        colorValue: m['colorValue'] as int,
        iconCodePoint: m['iconCodePoint'] as int,
        isDefault: m['isDefault'] as bool? ?? false,
        isHidden: m['isHidden'] as bool? ?? false,
      );

  static Map<String, dynamic> _transactionToMap(TransactionModel t) => {
        'id': t.id,
        'type': t.type.index,
        'amount': t.amount,
        'categoryId': t.categoryId,
        'date': t.date.toIso8601String(),
        'note': t.note,
        'groupId': t.groupId,
        'groupLabel': t.groupLabel,
        'isCash': t.isCash,
        'billedAmount': t.billedAmount,
        'receivedAmount': t.receivedAmount,
        'netPayoutAmount': t.netPayoutAmount,
        'walletId': t.walletId,
        'isTransfer': t.isTransfer,
        'isOffline': t.isOffline,
        'tripCount': t.tripCount,
        'foodData': t.foodData,
      };

  static TransactionModel _transactionFromMap(Map<String, dynamic> m) => TransactionModel(
        id: m['id'] as String,
        type: TxType.values[m['type'] as int],
        amount: (m['amount'] as num).toDouble(),
        categoryId: m['categoryId'] as String,
        date: DateTime.parse(m['date'] as String),
        note: m['note'] as String?,
        groupId: m['groupId'] as String?,
        groupLabel: m['groupLabel'] as String?,
        isCash: m['isCash'] as bool?,
        billedAmount: (m['billedAmount'] as num?)?.toDouble(),
        receivedAmount: (m['receivedAmount'] as num?)?.toDouble(),
        netPayoutAmount: (m['netPayoutAmount'] as num?)?.toDouble(),
        walletId: m['walletId'] as String?,
        isTransfer: m['isTransfer'] as bool? ?? false,
        isOffline: m['isOffline'] as bool?,
        tripCount: (m['tripCount'] as num?)?.toInt(),
        foodData: m['foodData'] as String?,
      );

  static Map<String, dynamic> _walletToMap(WalletModel w) => {
        'id': w.id,
        'name': w.name,
        'isDefault': w.isDefault,
        'imagePath': w.imagePath,
      };

  static WalletModel _walletFromMap(Map<String, dynamic> m) => WalletModel(
        id: m['id'] as String,
        name: m['name'] as String,
        isDefault: m['isDefault'] as bool? ?? false,
        imagePath: m['imagePath'] as String?,
      );

  static Map<String, dynamic> _investmentToMap(InvestmentModel i) => {
        'id': i.id,
        'name': i.name,
        'kind': i.kind.index,
        'createdAt': i.createdAt.toIso8601String(),
        'note': i.note,
        'entries': i.entries
            .map((e) => {
                  'id': e.id,
                  'kind': e.kind.index,
                  'amount': e.amount,
                  'date': e.date.toIso8601String(),
                  'note': e.note,
                  'walletId': e.walletId,
                  'transactionId': e.transactionId,
                })
            .toList(),
      };

  static InvestmentModel _investmentFromMap(Map<String, dynamic> m) => InvestmentModel(
        id: m['id'] as String,
        name: m['name'] as String,
        kind: InvestmentKind.values[m['kind'] as int],
        createdAt: DateTime.parse(m['createdAt'] as String),
        note: m['note'] as String?,
        entries: (m['entries'] as List? ?? [])
            .map((e) => InvestmentEntry(
                  id: e['id'] as String,
                  kind: InvestmentEntryKind.values[e['kind'] as int],
                  amount: (e['amount'] as num).toDouble(),
                  date: DateTime.parse(e['date'] as String),
                  note: e['note'] as String?,
                  walletId: e['walletId'] as String?,
                  transactionId: e['transactionId'] as String?,
                ))
            .toList(),
      );

  static Map<String, dynamic> _titipanToMap(TitipanModel t) => {
        'id': t.id,
        'personName': t.personName,
        'amount': t.amount,
        'date': t.date.toIso8601String(),
        'walletId': t.walletId,
        'note': t.note,
        'transactionId': t.transactionId,
        'forwards': t.forwards
            .map((f) => {
                  'id': f.id,
                  'amount': f.amount,
                  'date': f.date.toIso8601String(),
                  'walletId': f.walletId,
                  'transactionId': f.transactionId,
                })
            .toList(),
      };

  static TitipanModel _titipanFromMap(Map<String, dynamic> m) => TitipanModel(
        id: m['id'] as String,
        personName: m['personName'] as String,
        amount: (m['amount'] as num).toDouble(),
        date: DateTime.parse(m['date'] as String),
        walletId: m['walletId'] as String,
        note: m['note'] as String?,
        transactionId: m['transactionId'] as String,
        forwards: (m['forwards'] as List? ?? [])
            .map((f) => TitipanForward(
                  id: f['id'] as String,
                  amount: (f['amount'] as num).toDouble(),
                  date: DateTime.parse(f['date'] as String),
                  walletId: f['walletId'] as String,
                  transactionId: f['transactionId'] as String,
                ))
            .toList(),
      );

  static Map<String, dynamic> _debtToMap(DebtModel d) => {
        'id': d.id,
        'personName': d.personName,
        'amount': d.amount,
        'direction': d.direction.index,
        'date': d.date.toIso8601String(),
        'note': d.note,
        'isPaid': d.isPaid,
        'paidDate': d.paidDate?.toIso8601String(),
        'paidAmount': d.paidAmount,
        'settlementTransactionIds': d.settlementTransactionIds,
        'walletId': d.walletId,
        'originTransactionId': d.originTransactionId,
        'additions': d.additions
            .map((a) => {
                  'amount': a.amount,
                  'date': a.date.toIso8601String(),
                  'note': a.note,
                  'transactionId': a.transactionId,
                })
            .toList(),
      };

  static DebtModel _debtFromMap(Map<String, dynamic> m) => DebtModel(
        id: m['id'] as String,
        personName: m['personName'] as String,
        amount: (m['amount'] as num).toDouble(),
        direction: DebtDirection.values[m['direction'] as int],
        date: DateTime.parse(m['date'] as String),
        note: m['note'] as String?,
        isPaid: m['isPaid'] as bool? ?? false,
        paidDate: m['paidDate'] == null ? null : DateTime.parse(m['paidDate'] as String),
        paidAmount: (m['paidAmount'] as num?)?.toDouble() ?? 0.0,
        settlementTransactionIds:
            (m['settlementTransactionIds'] as List?)?.map((e) => e as String).toList() ?? const [],
        walletId: m['walletId'] as String?,
        originTransactionId: m['originTransactionId'] as String?,
        additions: (m['additions'] as List?)
                ?.map((e) => DebtAddition(
                      amount: (e['amount'] as num).toDouble(),
                      date: DateTime.parse(e['date'] as String),
                      note: e['note'] as String?,
                      transactionId: e['transactionId'] as String?,
                    ))
                .toList() ??
            const [],
      );
}

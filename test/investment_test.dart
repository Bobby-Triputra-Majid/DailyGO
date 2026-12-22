import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:manajemen_keuangan/data/hive_boxes.dart';
import 'package:manajemen_keuangan/models/debt_model.dart';
import 'package:manajemen_keuangan/models/investment_model.dart';
import 'package:manajemen_keuangan/models/wallet_model.dart';
import 'package:manajemen_keuangan/providers/asset_provider.dart';
import 'package:manajemen_keuangan/providers/finance_provider.dart';
import 'package:manajemen_keuangan/providers/investment_provider.dart';
import 'package:manajemen_keuangan/providers/wallet_provider.dart';
import 'package:manajemen_keuangan/utils/backup_service.dart';
import 'package:manajemen_keuangan/utils/date_period.dart';
import 'package:manajemen_keuangan/utils/income_summary.dart';
import 'package:manajemen_keuangan/widgets/amount_field.dart';

import 'memory_hive.dart';

void main() {
  late FinanceProvider finance;
  late InvestmentProvider investments;
  final wallets = WalletProvider();
  const deposit = InvestmentEntryKind.deposit;
  const withdraw = InvestmentEntryKind.withdraw;
  const valuation = InvestmentEntryKind.valuation;

  setUp(() async {
    await openMemoryHive();
    finance = FinanceProvider();
    investments = InvestmentProvider();
  });
  tearDown(Hive.close);

  Future<InvestmentModel> start({double amount = 1000000, String? wallet = kWalletBank}) => investments.addInvestment(
        name: 'RDPU',
        kind: InvestmentKind.reksadana,
        initialAmount: amount,
        walletId: wallet,
        date: DateTime(2026, 12, 10, 14),
        finance: finance,
      );
  Future<void> move(InvestmentModel i, InvestmentEntryKind k, double a, DateTime d) =>
      investments.moveMoney(i, kind: k, amount: a, walletId: kWalletBank, date: d, finance: finance);

  test('alur lengkap: modal, update nilai, tarik semua, hapus', () async {
    final inv = await start();
    expect(wallets.balanceFor(kWalletBank), -1000000);
    final des = PeriodUtils.rangeFor(PeriodType.month, DateTime(2026, 12));
    expect(finance.totalForType(des, HiveBoxes.categories.get('bensin')!.type), 0, reason: 'bukan pengeluaran');

    await investments.addValuation(inv, value: 1100000, date: DateTime(2026, 12, 12));
    expect(inv.profit, 100000);
    expect(inv.profitPercent, closeTo(10, 1e-9));
    expect(wallets.balanceFor(kWalletBank), -1000000);
    expect(IncomeSummary.compute(des, finance, investments).total, 100000);

    await move(inv, withdraw, 1100000, DateTime(2026, 12, 13));
    expect(inv.isClosed, isTrue);
    expect(inv.profit, 100000);
    expect(wallets.balanceFor(kWalletBank), 100000);
    expect(IncomeSummary.compute(des, finance, investments).total, 100000, reason: 'pencairan bukan penghasilan');

    await investments.deleteInvestment(inv, finance);
    expect(finance.allTimeBalance, 0);
  });

  test('uang yang sudah ada sebelumnya tidak mengubah dompet', () async {
    await start(wallet: null);
    expect(finance.allTimeBalance, 0);
    expect(investments.totalValue, 1000000);
  });

  test('update nilai di hari yang sama dihitung setelah modal, walau jamnya lebih awal', () async {
    final inv = await start();
    final sameDayEarlier = DateTime(2026, 12, 10, 9);
    expect(investments.valueBefore(inv, sameDayEarlier), 1000000);
    await investments.addValuation(inv, value: 1050000, date: sameDayEarlier);
    expect(inv.currentValue, 1050000);
    expect(inv.profit, 50000);
  });

  test('entri yang membuat untung palsu ditolak', () async {
    final inv = await start();
    await move(inv, deposit, 500000, DateTime(2026, 12, 15));
    expect(investments.checkAdd(inv, valuation, 5, DateTime(2026, 12, 9)), isNotNull);
    expect(investments.checkAdd(inv, withdraw, 1200000, DateTime(2026, 12, 11)), isNotNull);
    expect(investments.checkAdd(inv, withdraw, 1500000, DateTime(2026, 12, 16)), isNull);
    // Back-dated, but would leave too little for a later withdrawal.
    await move(inv, withdraw, 1400000, DateTime(2026, 12, 16));
    expect(investments.checkAdd(inv, withdraw, 200000, DateTime(2026, 12, 11)), isNotNull);
    expect(investments.checkDelete(inv, inv.entries.first), isNotNull);
    expect(investments.checkDelete(inv, inv.entries.last), isNull);
  });

  test('backup dan pulihkan menjaga investasi dan tautan tambahan utang', () async {
    final assets = AssetProvider();
    final inv = await start();
    await investments.addValuation(inv, value: 900000, date: DateTime(2026, 12, 12));
    final debt = await assets.addDebt(
      personName: 'Budi',
      amount: 100000,
      direction: DebtDirection.iOweThem,
      date: DateTime(2026, 12, 1),
      walletId: kWalletCash,
      financeProvider: finance,
    );
    await assets.addToDebt(debt, 50000, finance, walletId: kWalletCash);
    final balance = finance.allTimeBalance;

    final json = BackupService.exportToJson();
    await BackupService.importFromJson(json);
    finance.refresh();
    assets.refresh();

    expect(finance.allTimeBalance, balance);
    expect(investments.totalProfit, -100000);
    await assets.deleteDebt(debt.id, finance);
    expect(wallets.balanceFor(kWalletCash), 0);
  });

  test('edit jumlah utang mengatur ulang status lunas', () async {
    final assets = AssetProvider();
    final debt = await assets.addDebt(
      personName: 'Budi',
      amount: 100000,
      direction: DebtDirection.iOweThem,
      date: DateTime(2026, 12, 1),
      walletId: kWalletCash,
      financeProvider: finance,
    );
    await assets.payDebt(debt, 70000, finance);
    debt.amount = 70000;
    await assets.updateDebt(debt, finance);
    expect(debt.isPaid, isTrue);
    debt.amount = 90000;
    await assets.updateDebt(debt, finance);
    expect(debt.isPaid, isFalse);
    expect(assets.totalPayable, 20000);
  });

  test('hapus/edit pembayaran mengembalikan sisa utang', () async {
    final assets = AssetProvider();
    final debt = await assets.addDebt(
      personName: 'Budi',
      amount: 100000,
      direction: DebtDirection.iOweThem,
      date: DateTime(2026, 12, 1),
      walletId: kWalletCash,
      financeProvider: finance,
    );
    await assets.payDebt(debt, 30000, finance);
    await assets.payDebt(debt, 70000, finance);
    expect(debt.isPaid, isTrue);

    final first = HiveBoxes.transactions.get(debt.settlementTransactionIds.first)!;
    first.amount = 10000;
    await assets.updateTransaction(first, 30000, finance);
    expect(debt.isPaid, isFalse);
    expect(debt.remaining, 20000);

    await assets.deleteTransaction(debt.settlementTransactionIds.last, finance);
    expect(debt.remaining, 90000);
    expect(debt.settlementTransactionIds, [first.id]);
    expect(wallets.balanceFor(kWalletCash), 90000);

    // An ordinary transaction leaves debts alone.
    final other = await start();
    await assets.deleteTransaction(other.entries.single.transactionId!, finance);
    expect(debt.remaining, 90000);
  });

  test('nominal terlalu panjang diabaikan, bukan error', () {
    const old = TextEditingValue(text: '999.999.999.999.999');
    final result = ThousandsSeparatorInputFormatter()
        .formatEditUpdate(old, const TextEditingValue(text: '999.999.999.999.99999999999'));
    expect(result, old);
  });
}

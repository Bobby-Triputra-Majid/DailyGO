import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:manajemen_keuangan/data/hive_boxes.dart';
import 'package:manajemen_keuangan/models/debt_model.dart';
import 'package:manajemen_keuangan/models/transaction_model.dart';
import 'package:manajemen_keuangan/models/wallet_model.dart';
import 'package:manajemen_keuangan/providers/asset_provider.dart';
import 'package:manajemen_keuangan/providers/finance_provider.dart';
import 'package:manajemen_keuangan/providers/wallet_provider.dart';
import 'package:manajemen_keuangan/widgets/gradient_stat_card.dart';

void main() {
  group('Tambah Utang', () {
    late Directory dir;
    final wallets = WalletProvider();
    late FinanceProvider finance;
    late AssetProvider assets;

    setUpAll(() {
      Hive.registerAdapter(TransactionModelAdapter());
      Hive.registerAdapter(DebtModelAdapter());
    });

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('keuangan_test');
      Hive.init(dir.path);
      await Hive.openBox<TransactionModel>(HiveBoxes.transactionsBoxName);
      await Hive.openBox<DebtModel>(HiveBoxes.debtsBoxName);
      finance = FinanceProvider();
      assets = AssetProvider();
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    Future<DebtModel> newDebt() => assets.addDebt(
          personName: 'Budi',
          amount: 100000,
          direction: DebtDirection.iOweThem,
          date: DateTime(2026, 1, 1),
          walletId: kWalletCash,
          financeProvider: finance,
        );

    test('masuk ke dompet yang dipilih dan ikut terhapus', () async {
      final debt = await newDebt();
      await assets.addToDebt(debt, 50000, finance, walletId: kWalletBank);
      expect(debt.remaining, 150000);
      expect(wallets.balanceFor(kWalletCash), 100000);
      expect(wallets.balanceFor(kWalletBank), 50000);
      expect(finance.allTimeBalance, 150000);

      // The link to the wallet row must survive an app restart.
      await Hive.box<DebtModel>(HiveBoxes.debtsBoxName).close();
      await Hive.openBox<DebtModel>(HiveBoxes.debtsBoxName);
      assets.refresh();
      await assets.deleteDebt(debt.id, finance);
      expect(finance.allTimeBalance, 0);
    });

    test('belanja kredit tidak mengubah dompet', () async {
      final debt = await newDebt();
      await assets.addToDebt(debt, 50000, finance, walletId: null);
      expect(debt.remaining, 150000);
      expect(finance.allTimeBalance, 100000);
    });

    test('koreksi yang melebihi baris awal diteruskan ke tambahan', () async {
      final debt = await newDebt();
      await assets.addToDebt(debt, 500000, finance, walletId: kWalletCash);
      debt.amount = 150000;
      await assets.updateDebt(debt, finance, walletAmountDelta: -450000);
      expect(finance.allTimeBalance, 150000);
    });
  });

  testWidgets('kartu saldo menyembunyikan nominal sampai ikon mata ditekan', (tester) async {
    var hidden = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, setState) => GradientStatCard(
            title: 'Saldo',
            mainValue: 123456,
            hidden: hidden,
            onToggleHidden: () => setState(() => hidden = !hidden),
            stats: const [StatItemData(icon: Icons.add, label: 'Pemasukan', value: 98765)],
          ),
        ),
      ),
    ));
    expect(find.textContaining('123.456'), findsNothing);
    expect(find.textContaining('98.765'), findsNothing);
    final eyeBefore = tester.getCenter(find.byIcon(Icons.visibility_off));
    await tester.tap(find.byIcon(Icons.visibility_off));
    await tester.pump();
    expect(tester.getCenter(find.byIcon(Icons.visibility)), eyeBefore);
    expect(find.textContaining('123.456'), findsOneWidget);
    expect(find.textContaining('98.765'), findsOneWidget);
  });
}

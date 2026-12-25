// Entries of one category on one day fold into a single row.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:manajemen_keuangan/models/category_model.dart';
import 'package:manajemen_keuangan/models/transaction_model.dart';
import 'package:manajemen_keuangan/models/wallet_model.dart';
import 'package:manajemen_keuangan/providers/asset_provider.dart';
import 'package:manajemen_keuangan/providers/finance_provider.dart';
import 'package:manajemen_keuangan/providers/wallet_provider.dart';
import 'package:manajemen_keuangan/screens/history_screen.dart';
import 'package:manajemen_keuangan/utils/date_period.dart';
import 'package:manajemen_keuangan/utils/grouping.dart';
import 'package:manajemen_keuangan/widgets/category_bundle.dart';
import 'package:provider/provider.dart';

import 'memory_hive.dart';

TransactionModel _tx(String id, String category, double amount, DateTime date, {String? note, String? groupId}) =>
    TransactionModel(
      id: id,
      type: TxType.expense,
      amount: amount,
      categoryId: category,
      date: date,
      note: note,
      groupId: groupId,
      walletId: kWalletCash,
    );

void main() {
  tearDown(Hive.close);

  test('hanya kategori dan hari yang sama digabung', () {
    final day = DateTime(2026, 12, 25, 22);
    final yesterday = DateTime(2026, 12, 24, 22);
    final bundles = bundleByCategory(groupTransactions([
      _tx('1', 'makan', 1, day),
      _tx('2', 'bensin', 2, day),
      _tx('3', 'makan', 3, day),
      _tx('4', 'makan', 4, day, groupId: 'g'),
      _tx('5', 'makan', 5, yesterday),
    ]));
    expect([for (final b in bundles) [for (final e in b) e.primary.id].join(',')], ['1,3', '2', '4', '5']);
  });

  test('trip GrabBike sehari digabung, jumlah trip ikut slot', () {
    final day = DateTime(2026, 12, 25, 22);
    TransactionModel trip(String id, {int? count}) => TransactionModel(
          id: id,
          type: TxType.income,
          amount: 8000,
          categoryId: 'grab',
          date: day,
          groupId: 'g$id',
          groupLabel: 'Trip Grab',
          billedAmount: 8000,
          tripCount: count,
        );
    final bundles = bundleByCategory(groupTransactions([trip('1'), _tx('2', 'makan', 1, day), trip('3', count: 4)]));
    expect(bundles.map((b) => b.length), [2, 1]);
    expect(totalTrips(bundles.first), 5);
  });

  testWidgets('di luar Riwayat baris grup menyebut harinya', (tester) async {
    Future<void> show(DateTime date) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: CategoryBundle(
              entries: groupTransactions([_tx('1', 'makan', 1, date), _tx('2', 'makan', 2, date)]),
              categoryResolver: (_) => null,
              tile: (_) => const SizedBox(),
            ),
          ),
        ));
    await show(nowWib());
    expect(find.text('Hari ini · 2 catatan'), findsOneWidget);
    await show(DateTime(2026, 1, 5));
    expect(find.text('5 Jan 2026 · 2 catatan'), findsOneWidget);
  });

  testWidgets('Riwayat: tergabung, dibuka, dan saat dicari tampil satu-satu', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await openMemoryHive();
    final finance = FinanceProvider();
    final now = nowWib();
    await finance.addTransaction(_tx('1', 'makan', 13000, now, note: 'Wafle'));
    await finance.addTransaction(_tx('2', 'bensin', 5000, now));
    await finance.addTransaction(_tx('3', 'makan', 7500, now, note: 'Martabak'));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: finance),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => WalletProvider()),
      ],
      child: const MaterialApp(home: HistoryScreen()),
    ));
    await tester.pumpAndSettle();

    final name = finance.categoryById('makan')!.name;
    expect(find.text(name), findsOneWidget);
    expect(find.text('-Rp 20.500'), findsOneWidget);
    expect(find.text('-Rp 13.000'), findsNothing);

    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    expect(find.text('-Rp 13.000'), findsOneWidget);
    expect(find.text('-Rp 7.500'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'wafle');
    await tester.pumpAndSettle();
    expect(find.textContaining('catatan'), findsNothing);
    expect(find.text('-Rp 13.000'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

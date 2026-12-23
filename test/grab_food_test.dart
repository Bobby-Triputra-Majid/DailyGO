import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:manajemen_keuangan/data/hive_boxes.dart';
import 'package:manajemen_keuangan/models/category_model.dart';
import 'package:manajemen_keuangan/models/food_order.dart';
import 'package:manajemen_keuangan/models/transaction_model.dart';
import 'package:manajemen_keuangan/models/wallet_model.dart';
import 'package:manajemen_keuangan/providers/finance_provider.dart';
import 'package:manajemen_keuangan/providers/wallet_provider.dart';
import 'package:manajemen_keuangan/screens/grab_food_entry_screen.dart';
import 'package:manajemen_keuangan/screens/grab_tab_screen.dart';
import 'package:manajemen_keuangan/providers/asset_provider.dart';
import 'package:manajemen_keuangan/screens/history_screen.dart';
import 'package:manajemen_keuangan/utils/backup_service.dart';
import 'package:manajemen_keuangan/utils/currency_formatter.dart';
import 'package:manajemen_keuangan/utils/grouping.dart';
import 'package:provider/provider.dart';

import 'memory_hive.dart';

void main() {
  late FinanceProvider finance;
  final wallets = WalletProvider();
  final date = DateTime(2026, 12, 23, 10);

  setUpAll(() => initializeDateFormatting('id_ID'));
  setUp(() async {
    await openMemoryHive();
    finance = FinanceProvider();
  });
  tearDown(Hive.close);

  double cash() => wallets.balanceFor(kWalletCash);
  double saldo() => wallets.balanceFor(kWalletSaldoGrab);
  double earned() =>
      finance.totalAllTime(TxType.income) - finance.totalAllTime(TxType.expense);

  Future<String> save(FoodOrder o, {String? groupId}) async {
    final id = await finance.saveGrabFood(order: o, date: date, groupId: groupId);
    expect(cash(), o.cashEffect);
    expect(saldo(), o.saldoGrabEffect);
    expect(earned(), o.net);
    return id;
  }

  test('tunai: tagihan pindah dari Saldo Grab ke Cash, hanya ongkos jadi penghasilan', () async {
    await save(const FoodOrder(
      deliveries: [FoodDelivery.cash(billed: 63260, received: 63260)],
      ongkos: 10000,
    ));
    expect(cash(), 63260);
    expect(saldo(), -53260);
    expect(earned(), 10000);
  });

  test('gabungan campur: 1 baris, 2 trip, tip dan parkir sistem dipisah', () async {
    await save(const FoodOrder(
      restoCount: 2,
      deliveries: [FoodDelivery.cash(billed: 63260, received: 65000), FoodDelivery.nonCash()],
      ongkos: 16000,
      parkir: 2000,
    ));
    expect(cash(), 63000);
    expect(saldo(), -45260);
    expect(earned(), 17740);
    final entries = groupTransactions(finance.allTransactions);
    expect(entries.length, 1);
    expect(totalTrips(entries), 2);
    expect(entries.single.isGrabSlot, isFalse);
  });

  test('parkir diganti tunai netral, tidak diganti jadi pengeluaran; kurang bayar dihitung', () async {
    const deliveries = [FoodDelivery.cash(billed: 50000, received: 49500)];
    final id = await save(const FoodOrder(
        deliveries: deliveries, ongkos: 10000, parkir: 2000, parkirBy: ParkirReimburse.tunai));
    expect(earned(), 9500);
    await save(
        const FoodOrder(deliveries: deliveries, ongkos: 10000, parkir: 2000, parkirBy: ParkirReimburse.tidak),
        groupId: id);
    expect(earned(), 7500);
    await finance.deleteGroup(id);
    expect(HiveBoxes.transactions, isEmpty);
  });

  test('parkir diganti sistem 2rb, bayar 1rb: lebihan 1rb jadi penghasilan', () async {
    final id = await save(const FoodOrder(
        deliveries: [FoodDelivery.nonCash()], ongkos: 10000, parkir: 1000, parkirGanti: 2000));
    expect(cash(), -1000);
    expect(saldo(), 12000);
    expect(earned(), 11000);
    expect(totalTrips(groupTransactions(finance.allTransactions)), 1);
    // Diganti kurang dari yang dibayar, lalu lebihan yang diganti tunai.
    await save(
        const FoodOrder(deliveries: [FoodDelivery.nonCash()], ongkos: 10000, parkir: 3000, parkirGanti: 2000),
        groupId: id);
    expect(earned(), 9000);
    await save(
        const FoodOrder(
            deliveries: [FoodDelivery.nonCash()],
            ongkos: 10000,
            parkir: 1000,
            parkirGanti: 2000,
            parkirBy: ParkirReimburse.tunai),
        groupId: id);
    expect(cash(), 1000);
    expect(earned(), 11000);
  });

  test('koin pindah dari Cash, tidak dobel saat diedit, dan dibatasi uang tunai', () async {
    const o = FoodOrder(
      deliveries: [FoodDelivery.cash(billed: 20000, received: 23500)],
      ongkos: 10000,
      logam: 3000,
      gopek: 500,
    );
    final id = await save(o);
    await save(o, groupId: id);
    expect(cash(), 20000);
    expect(wallets.balanceFor(kWalletLogam), 3000);
    expect(wallets.balanceFor(kWalletGopek), 500);
    expect(o.isValid, isTrue);
    expect(const FoodOrder(deliveries: [FoodDelivery.nonCash()], ongkos: 10000, logam: 1000).isValid, isFalse);
  });

  test('nama baris: GrabBike dan GrabFood, juga di riwayat satu dompet', () async {
    await finance.addGrabTrip(fareAmount: 10000, receivedAmount: 10000, date: date, isCash: true);
    expect(groupTransactions(finance.allTransactions).single.groupTitle, 'GrabBike');
    final id = await finance.saveGrabFood(
      order: const FoodOrder(deliveries: [FoodDelivery.cash(billed: 20000, received: 20000)], ongkos: 9000),
      date: date,
    );
    final cashRows = finance.allTransactions.where((t) => t.groupId == id && t.walletId == kWalletCash).toList();
    expect(groupTransactions(cashRows).single.groupTitle, 'GrabFood');
  });

  test('data lama (total termasuk parkir sistem) terbaca sebagai ongkos tanpa parkir', () {
    String old(String by, String ganti) =>
        '{"resto":1,"antar":[{"tunai":false,"tagihan":0,"diterima":0}],"payout":18000,"parkir":1000,'
        '$ganti"parkirBy":"$by","tip":0,"tipTunai":false}';
    final o = FoodOrder.decode(old('sistem', '"parkirGanti":2000,'));
    expect((o.ongkos, o.payout, o.net), (16000, 18000, 17000));
    expect(FoodOrder.decode(old('sistem', '')).ongkos, 17000);
    expect(FoodOrder.decode(old('tunai', '')).ongkos, 18000);
  });

  test('300 order acak: dompet selalu cocok, termasuk edit, backup, dan hapus', () async {
    final rnd = Random(7);
    double amt(int max) => rnd.nextInt(max) * 500.0;
    String? id;
    for (var i = 0; i < 300; i++) {
      final o = FoodOrder(
        restoCount: 1 + rnd.nextInt(3),
        deliveries: [
          for (var d = 0; d <= rnd.nextInt(3); d++)
            rnd.nextBool()
                ? FoodDelivery.cash(billed: 500 + amt(200), received: 500 + amt(200))
                : const FoodDelivery.nonCash(),
        ],
        ongkos: 500 + amt(60),
        parkir: amt(6),
        parkirGanti: rnd.nextBool() ? amt(6) : null,
        parkirBy: ParkirReimburse.values[rnd.nextInt(3)],
        extraTip: amt(10),
        extraTipIsCash: rnd.nextBool(),
      );
      id = await save(o, groupId: id);
      expect(o.cashEffect + o.saldoGrabEffect + o.coins, o.net);
      expect(finance.allTimeBalance, o.net);
      final trip = groupTransactions(finance.allTransactions).single;
      expect(trip.totalAmount, o.net);
      expect(FoodOrder.decode(trip.primary.foodData!).encode(), o.encode());
    }
    final before = (cash(), saldo(), earned());
    await BackupService.importFromJson(BackupService.exportToJson());
    finance.refresh();
    expect((cash(), saldo(), earned()), before);
    expect(groupTransactions(finance.allTransactions).single.isGrabFood, isTrue);
    await finance.deleteGroup(id!);
    expect((cash(), saldo()), (0, 0));
  });

  test('data food tetap utuh setelah disimpan', () {
    const o = FoodOrder(
      restoCount: 2,
      deliveries: [FoodDelivery.nonCash(), FoodDelivery.cash(billed: 100, received: 120)],
      ongkos: 9000,
      parkir: 1000,
      parkirGanti: 2000,
      logam: 1000,
      gopek: 500,
      parkirBy: ParkirReimburse.tunai,
      extraTip: 500,
      extraTipIsCash: true,
    );
    expect(FoodOrder.decode(o.encode()).encode(), o.encode());
  });

  Future<void> pump(WidgetTester tester, Widget home, {double width = 440}) async {
    // Lebih lebar dari HP asli karena huruf di tes jauh lebih lebar.
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: finance),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
      ],
      child: MaterialApp(key: UniqueKey(), home: home),
    ));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byKey(ValueKey(label));

  for (final food in [true, false]) {
    testWidgets('Riwayat: ${food ? 'GrabFood tunai' : 'GrabBike dengan koin'} diedit dan dihapus utuh', (tester) async {
      await tester.runAsync(() async {
        if (food) {
          await finance.saveGrabFood(
            order: const FoodOrder(deliveries: [FoodDelivery.cash(billed: 63260, received: 63260)], ongkos: 10000),
            date: DateTime.now(),
          );
        } else {
          final id = await finance.addGrabTrip(
              fareAmount: 10000, receivedAmount: 10000, date: DateTime.now(), isCash: true);
          await finance.transferBetweenWallets(
              fromWalletId: kWalletCash,
              toWalletId: kWalletLogam,
              amount: 1000,
              date: DateTime.now(),
              groupId: id,
              groupLabel: 'Trip Grab');
        }
      });
      await pump(tester, const HistoryScreen(), width: food ? 400 : 600);
      final title = food ? 'GrabFood' : 'GrabBike';
      expect(find.byIcon(food ? Icons.fastfood_outlined : Icons.two_wheeler), findsOneWidget);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text('Bersih'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit $title'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.drag(find.text(title), const Offset(-180, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus').last);
      await tester.pumpAndSettle();
      expect(HiveBoxes.transactions, isEmpty);
      expect((cash(), saldo()), (0, 0));
    });
  }

  testWidgets('parkir gratis tapi tetap diganti sistem', (tester) async {
    await pump(tester, const GrabFoodEntryScreen());
    await tester.tap(find.text('Non-Tunai'));
    await tester.tap(find.text('Parkir'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Ongkos Bersih'), '10000');
    await tester.enterText(field('Diganti'), '2000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect((cash(), saldo(), earned()), (0, 12000, 12000));
  });

  testWidgets('food: isi, simpan, buka edit, simpan lagi hasilnya sama', (tester) async {
    await pump(tester, const GrabFoodEntryScreen());
    await tester.enterText(field('Tagihan'), '20000');
    await tester.enterText(field('Uang Diterima'), '23500');
    await tester.pumpAndSettle();
    expect(find.textContaining('dicatat sebagai tip'), findsOneWidget);
    for (final chip in ['Parkir', 'Tip', 'Koin']) {
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();
    }
    await tester.enterText(field('Ongkos Bersih'), '10000');
    await tester.enterText(field('Dibayar'), '1000');
    await tester.enterText(field('Diganti'), '2000');
    await tester.enterText(field('Tip'), '500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gopek'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    // Cash: 23.500 - parkir 1.000 - koin 500. Saldo: 10.000 + 2.000 + 500 - 20.000.
    expect((cash(), saldo(), earned()), (22000, -7500, 15000));

    final entry = groupTransactions(finance.allTransactions).single;
    final data = entry.primary.foodData;
    await pump(tester, GrabFoodEntryScreen(existing: entry));
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(groupTransactions(finance.allTransactions).single.primary.foodData, data);
    expect((cash(), saldo(), earned()), (22000, -7500, 15000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('food: menutup Parkir mengosongkan isinya', (tester) async {
    await pump(tester, const GrabFoodEntryScreen());
    await tester.tap(find.text('Non-Tunai'));
    await tester.enterText(field('Ongkos Bersih'), '10000');
    await tester.tap(find.text('Parkir'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Dibayar'), '3000');
    await tester.tap(find.widgetWithText(FilterChip, 'Parkir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect((cash(), saldo()), (0, 10000));
  });

  testWidgets('form: isi gabungan, simpan, lalu edit', (tester) async {
    await pump(tester, const GrabTabScreen());
    expect(find.text('Bike'), findsNothing);
    await tester.tap(find.byTooltip('Tambah Trip'));
    await tester.pumpAndSettle();
    Size bubble(String label) =>
        tester.getSize(find.ancestor(of: find.text(label), matching: find.byType(Material)).first);
    expect(bubble('Bike'), bubble('Food'));
    await tester.tap(find.text('Bike'));
    await tester.pumpAndSettle();
    expect(find.text('GrabBike'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Food'), findsNothing);
    await tester.tap(find.byTooltip('Tambah Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Tagihan'), '63260');
    await tester.tap(find.text('Antar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Non-Tunai').last);
    await tester.enterText(field('Ongkos Bersih'), '16000');
    await tester.tap(find.text('Parkir'));
    await tester.tap(find.text('Koin'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Dibayar'), '1000');
    await tester.pumpAndSettle();
    await tester.enterText(field('Diganti'), '2000');
    await tester.tap(find.text('Logam'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bersih'));
    await tester.pumpAndSettle();
    expect(find.text('Perubahan Dompet'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(cash(), 61260);
    expect(saldo(), -45260);

    await pump(tester, const GrabTabScreen());
    // Sejajar dengan judul, bukan di baris sendiri.
    expect((tester.getCenter(find.text('Gabungan')).dy - tester.getCenter(find.text('GrabFood')).dy).abs(), lessThan(4));
    expect(find.byIcon(Icons.fastfood_outlined), findsOneWidget);
    expect(find.textContaining(' · 2 trip'), findsOneWidget);
    await tester.tap(find.text('GrabFood'));
    await tester.pumpAndSettle();
    for (final text in [
      '2 antar · 1 resto',
      formatRupiah(63260),
      'Dibayar ${formatRupiah(1000)} · diganti sistem ${formatRupiah(2000)}',
      'Perubahan Dompet',
      '-${formatRupiah(45260)}',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text(formatRupiah(17000)), findsWidgets);
    expect(tester.takeException(), isNull);

    final entry = groupTransactions(finance.allTransactions).single;
    await pump(tester, GrabFoodEntryScreen(existing: entry));
    expect(find.text('Antar 2'), findsOneWidget);
    expect(tester.widget<TextField>(field('Diganti')).controller!.text, '2.000');
    await tester.tap(find.byTooltip('Hapus titik antar').last);
    await tester.pumpAndSettle();
    expect(find.text('Antar 2'), findsNothing);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    final List<TransactionModel> all = finance.allTransactions;
    expect(totalTrips(groupTransactions(all)), 1);
    expect(cash(), 61260);
    expect(tester.takeException(), isNull);
  });
}

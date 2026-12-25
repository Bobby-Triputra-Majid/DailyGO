import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:manajemen_keuangan/data/hive_boxes.dart';
import 'package:manajemen_keuangan/models/category_model.dart';
import 'package:manajemen_keuangan/models/wallet_model.dart';
import 'package:manajemen_keuangan/providers/asset_provider.dart';
import 'package:manajemen_keuangan/providers/finance_provider.dart';
import 'package:manajemen_keuangan/providers/titipan_provider.dart';
import 'package:manajemen_keuangan/providers/wallet_provider.dart';
import 'package:manajemen_keuangan/screens/add_transaction_screen.dart';
import 'package:manajemen_keuangan/screens/debt_entry_screen.dart';
import 'package:manajemen_keuangan/screens/grab_entry_screen.dart';
import 'package:manajemen_keuangan/screens/grab_fuel_entry_screen.dart';
import 'package:manajemen_keuangan/screens/wallet_transfer_screen.dart';
import 'package:manajemen_keuangan/utils/currency_formatter.dart';
import 'package:manajemen_keuangan/utils/grouping.dart';
import 'package:manajemen_keuangan/widgets/extra_trip_card.dart';
import 'package:provider/provider.dart';

import 'memory_hive.dart';

void main() {
  late FinanceProvider finance;
  final wallets = WalletProvider();

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    // Huruf asli, supaya lebar layar bisa disamakan dengan HP.
    final dir = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final loader = FontLoader('Roboto');
    for (final name in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
      loader.addFont(Future.value(ByteData.sublistView(File('$dir/$name').readAsBytesSync())));
    }
    await loader.load();
  });
  setUp(() async {
    await openMemoryHive();
    finance = FinanceProvider();
  });
  tearDown(Hive.close);

  double balance(String id) => wallets.balanceFor(id);
  double net() => finance.totalAllTime(TxType.income) - finance.totalAllTime(TxType.expense);
  Finder field(String label) => find.byKey(ValueKey(label));

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: finance),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => WalletProvider()),
        ChangeNotifierProvider(create: (_) => TitipanProvider()),
      ],
      child: MaterialApp(key: UniqueKey(), home: home),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, Map<String, String> values) async {
    for (final e in values.entries) {
      await tester.enterText(field(e.key), e.value);
      await tester.pumpAndSettle();
    }
  }

  String signed(double v) => '${v == 0 ? '' : (v > 0 ? '+' : '-')}${formatRupiah(v.abs())}';

  /// Rincian sebelum disimpan harus sama dengan yang benar-benar tercatat,
  /// lalu simpan ulang lewat edit tidak boleh mengubah apa pun.
  Future<void> saveAndCheck(WidgetTester tester, {required double cash, required double saldo, required double bersih}) async {
    await tap(tester, 'Bersih');
    expect(find.text(signed(cash)), findsWidgets, reason: 'cash');
    expect(find.text(signed(saldo)), findsWidgets, reason: 'saldo');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse, reason: 'keyboard muncul lagi');
    await tap(tester, 'Simpan');
    void check() => expect((balance(kWalletCash), balance(kWalletSaldoGrab), net()), (cash, saldo, bersih));
    check();
    await pump(tester, GrabEntryScreen(existing: groupTransactions(finance.allTransactions).single));
    await tap(tester, 'Bersih');
    expect(find.text(signed(cash)), findsWidgets, reason: 'cash saat edit');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tap(tester, 'Simpan');
    check();
    expect(tester.takeException(), isNull);
  }

  testWidgets('bike tunai: tip, potongan Grab, dan koin', (tester) async {
    await pump(tester, const GrabEntryScreen());
    expect(find.text('Isi uang bersih'), findsOneWidget);
    expect(find.text('7.700'), findsNothing);
    expect(find.text('Makan'), findsNothing);
    expect(tester.getTopLeft(field('Uang Bersih')).dy, lessThan(tester.getTopLeft(field('Tagihan')).dy));
    expect(tester.getTopLeft(field('Tagihan')).dy, lessThan(tester.getTopLeft(field('Uang Diterima')).dy));
    await fill(tester, {'Tagihan': '16000', 'Uang Diterima': '17000', 'Uang Bersih': '14000'});
    expect(find.textContaining('dicatat sebagai tip'), findsOneWidget);
    await tap(tester, 'Koin');
    await tap(tester, 'Logam');
    await saveAndCheck(tester, cash: 16000, saldo: -2000, bersih: 15000);
    expect(balance(kWalletLogam), 1000);
  });

  testWidgets('bike tunai di bawah minimum dan kurang bayar', (tester) async {
    await pump(tester, const GrabEntryScreen());
    await fill(tester, {'Uang Bersih': '8000', 'Tagihan': '7000', 'Uang Diterima': '6500'});
    expect(find.textContaining('Kurang'), findsOneWidget);
    await saveAndCheck(tester, cash: 6500, saldo: 1000, bersih: 7500);
  });

  testWidgets('bike non-tunai dengan tip tunai', (tester) async {
    await pump(tester, const GrabEntryScreen());
    // Koin yang sempat diisi tidak boleh menahan simpan setelah ganti jenis.
    await tap(tester, 'Koin');
    await tap(tester, 'Logam');
    await tap(tester, 'Non-Tunai');
    await fill(tester, {'Uang Bersih': '12000'});
    await tap(tester, 'Tip');
    await fill(tester, {'Tip': '3000'});
    await tap(tester, 'Cash');
    await saveAndCheck(tester, cash: 3000, saldo: 12000, bersih: 15000);
    expect(balance(kWalletLogam), 0);
  });

  testWidgets('bike tunai: cukup isi uang bersih', (tester) async {
    await pump(tester, const GrabEntryScreen());
    await fill(tester, {'Uang Bersih': '7000'});
    await saveAndCheck(tester, cash: 7000, saldo: 0, bersih: 7000);
  });

  testWidgets('bike tunai: trip lama tanpa uang bersih tidak berubah saat diedit', (tester) async {
    for (final (billed, received) in [(7000.0, 7700.0), (7000.0, 6000.0), (16000.0, 15000.0), (12000.0, 12000.0)]) {
      late String id;
      await tester.runAsync(() async => id = await finance.addGrabTrip(
          fareAmount: billed, receivedAmount: received, date: DateTime(2026, 12, 23), isCash: true));
      final before = (balance(kWalletCash), balance(kWalletSaldoGrab), net());
      await pump(tester, GrabEntryScreen(existing: groupTransactions(finance.allTransactions).single));
      await tap(tester, 'Simpan');
      expect((balance(kWalletCash), balance(kWalletSaldoGrab), net()), before, reason: '$billed/$received');
      await tester.runAsync(() => finance.deleteGroup(id));
    }
  });

  testWidgets('bike offline tanpa minimum', (tester) async {
    await pump(tester, const GrabEntryScreen());
    await tap(tester, 'Offline');
    await fill(tester, {'Uang Bersih': '5000'});
    await saveAndCheck(tester, cash: 5000, saldo: 0, bersih: 5000);
  });

  testWidgets('bike: card trip tambahan jadi baris sendiri', (tester) async {
    await pump(tester, const GrabEntryScreen());
    // Kena potongan dan tip, kurang bayar di bawah minimum, non-tunai,
    // offline; Trip 5 dibiarkan kosong dan Trip 6 dihapus.
    await fill(tester, {'Uang Bersih': '14000', 'Tagihan': '16000', 'Uang Diterima': '17000'});
    for (var n = 2; n <= 6; n++) {
      await tester.ensureVisible(find.text('Tambah Trip'));
      await tester.pumpAndSettle();
      await tap(tester, 'Tambah Trip');
    }
    await fill(tester, {'Tagihan 2': '7000'});
    expect(find.text('Isi uang bersih Trip 2'), findsOneWidget);
    await fill(tester, {'Bersih 2': '8000', 'Diterima 2': '6500'});
    Future<void> pay(int n, String type) async {
      final chip = find.descendant(
        of: find.ancestor(of: field('Bersih $n'), matching: find.byType(ExtraTripCard)),
        matching: find.text(type),
      );
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    await pay(3, 'Non-Tunai');
    expect(field('Tagihan 3'), findsNothing);
    await fill(tester, {'Bersih 3': '5000'});
    await pay(4, 'Offline');
    await fill(tester, {'Bersih 4': '5000', 'Bersih 6': '99000'});
    await tester.ensureVisible(find.byTooltip('Hapus Trip 6'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hapus Trip 6'));
    await tester.pumpAndSettle();

    // 15.000 + 7.500 + 8.000 (minimum) + 5.000
    expect(find.text(formatRupiah(35500)), findsOneWidget);
    await tap(tester, 'Bersih · 4 trip');
    expect(find.text(signed(28500)), findsOneWidget);
    expect(find.text(signed(7000)), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tap(tester, 'Simpan');
    expect((net(), balance(kWalletCash), balance(kWalletSaldoGrab)), (35500, 28500, 7000));
    final trips = groupTransactions(finance.allTransactions);
    expect([for (final t in trips.reversed) t.totalAmount], [15000, 7500, 8000, 5000]);
    // Tanda centang sudah hilang sendiri.
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    // Edit hanya untuk satu trip.
    await pump(tester, GrabEntryScreen(existing: trips.first));
    expect(find.text('Tambah Trip'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('slot: saldo minus, tip, lalu edit', (tester) async {
    await pump(tester, const GrabEntryScreen());
    await tap(tester, 'Slot');
    expect(find.text('Isi jumlah trip'), findsOneWidget);
    await fill(tester, {'Jumlah Trip': '4', 'Total Bersih': '40000', 'Kredit': '5000'});
    expect(find.text('Isi Kredit dan Tunai'), findsOneWidget);
    await fill(tester, {'Tunai': '15000'});
    await tester.tap(find.byTooltip('Minus').last);
    await tester.pumpAndSettle();
    await tap(tester, 'Tip Tunai');
    await fill(tester, {'Tip': '2000'});
    await saveAndCheck(tester, cash: 52000, saldo: -10000, bersih: 42000);
    expect(totalTrips(groupTransactions(finance.allTransactions)), 4);
  });

  testWidgets('pengeluaran dibagi: bagian sendiri dan piutang', (tester) async {
    Future<void> addPerson(String name) async {
      await tap(tester, 'Orang lain');
      await fill(tester, {'Nama Orang': name});
      await tap(tester, 'Tambah');
    }

    await pump(tester, const AddTransactionScreen(initialType: TxType.expense, initialCategoryId: 'makan'));
    await fill(tester, {'Jumlah': '20000', 'Catatan': 'Sosis'});
    await tap(tester, 'Bagi dengan orang lain');
    expect(find.text('Pilih orangnya'), findsOneWidget);
    await addPerson('Sari');
    expect(find.text('Pengeluaran saya Rp 10.000'), findsOneWidget);
    await tap(tester, 'Simpan');
    final debt = HiveBoxes.debts.values.single;
    expect((debt.personName, debt.amount, debt.note, debt.walletId), ('Sari', 10000.0, 'Sosis', kWalletCash));
    final spent = HiveBoxes.transactions.values.where((t) => !t.isTransfer).single;
    expect((spent.amount, spent.categoryId, spent.note), (10000.0, 'makan', 'Sosis (bagi 2)'));
    expect(balance(kWalletCash), -20000);

    // Bertiga: satu bagian diketik, sisanya tetap rata.
    await pump(tester, const AddTransactionScreen(initialType: TxType.expense, initialCategoryId: 'makan'));
    await fill(tester, {'Jumlah': '20000'});
    await tap(tester, 'Bagi dengan orang lain');
    await tap(tester, 'Sari');
    await addPerson('Budi');
    expect(find.text('Pengeluaran saya Rp 6.668'), findsOneWidget);
    await fill(tester, {'Piutang Sari': '5000'});
    expect(find.text('Pengeluaran saya Rp 7.500'), findsOneWidget);
    await fill(tester, {'Piutang Sari': '20000'});
    expect(find.text('Isi bagian Budi'), findsOneWidget);
    await tap(tester, 'Budi');
    expect(find.text('Bagian orang lain terlalu besar'), findsOneWidget);
    // Pindah ke Pemasukan: tidak ada yang dibagi.
    await tap(tester, 'Pemasukan');
    expect(find.text('Bagi dengan orang lain'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('transaksi baru, transfer, utang, dan BBM', (tester) async {
    await pump(tester, const AddTransactionScreen(initialType: TxType.expense, initialCategoryId: 'makan'));
    expect(find.text('Isi jumlah'), findsOneWidget);
    await fill(tester, {'Jumlah': '15000', 'Catatan': 'Nasi'});
    await tap(tester, 'Simpan');
    expect(balance(kWalletCash), -15000);
    expect(HiveBoxes.transactions.values.single.note, 'Nasi');

    await pump(tester, const AddTransactionScreen());
    await fill(tester, {'Jumlah': '5000'});
    expect(find.text('Pilih kategori'), findsOneWidget);

    await pump(tester, const WalletTransferScreen(fromWalletId: kWalletBank, toWalletId: kWalletCash));
    await fill(tester, {'Jumlah': '50000', 'Biaya Admin': '1000'});
    expect(find.text(formatRupiah(49000)), findsOneWidget);
    await tap(tester, 'Simpan');
    expect(balance(kWalletBank), -50000);
    expect(balance(kWalletCash), 34000);

    await pump(tester, const DebtEntryScreen());
    await fill(tester, {'Jumlah': '10000'});
    expect(find.text('Isi nama orang'), findsOneWidget);
    await fill(tester, {'Nama Orang': 'Budi'});
    await tap(tester, 'Simpan');
    expect(balance(kWalletCash), 44000);

    final before = balance(kWalletCash) + balance(kWalletSaldoGrab);
    await pump(tester, const GrabFuelEntryScreen());
    await fill(tester, {'Jumlah': '20000'});
    await tap(tester, 'Simpan');
    expect(balance(kWalletCash) + balance(kWalletSaldoGrab), before - 20000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BBM ke kampus', (tester) async {
    await finance.setAktifKeKampus(true);
    await pump(tester, const GrabFuelEntryScreen());
    await fill(tester, {'Jumlah': '1'});
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Biaya ke kampus melebihi total'), findsOneWidget);
    await fill(tester, {'Jumlah': '50000'});
    expect(find.text(formatRupiah(50000 - finance.hargaKeKampus)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

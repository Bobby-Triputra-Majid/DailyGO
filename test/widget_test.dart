// Runs the real app on in-memory data: the opening animation, every tab,
// and the investasi/utang flows as the user would tap through them.

import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:manajemen_keuangan/app.dart';
import 'package:manajemen_keuangan/data/hive_boxes.dart';
import 'package:manajemen_keuangan/models/transaction_model.dart';
import 'package:manajemen_keuangan/models/category_model.dart';
import 'package:manajemen_keuangan/models/debt_model.dart';
import 'package:manajemen_keuangan/models/investment_model.dart';
import 'package:manajemen_keuangan/models/wallet_model.dart';
import 'package:manajemen_keuangan/providers/asset_provider.dart';
import 'package:manajemen_keuangan/providers/finance_provider.dart';
import 'package:manajemen_keuangan/providers/investment_provider.dart';
import 'package:manajemen_keuangan/providers/lock_provider.dart';
import 'package:manajemen_keuangan/providers/theme_provider.dart';
import 'package:manajemen_keuangan/providers/titipan_provider.dart';
import 'package:manajemen_keuangan/providers/wallet_provider.dart';
import 'package:manajemen_keuangan/widgets/debt_tile.dart';
import 'package:manajemen_keuangan/widgets/gradient_stat_card.dart';
import 'package:manajemen_keuangan/utils/backup_service.dart';
import 'package:manajemen_keuangan/widgets/category_picker_sheet.dart';
import 'package:manajemen_keuangan/utils/date_period.dart';
import 'package:manajemen_keuangan/utils/grouping.dart';
import 'package:manajemen_keuangan/utils/income_summary.dart';
import 'package:provider/provider.dart';

import 'memory_hive.dart';

/// The default test font is far wider than the real one, which makes
/// layouts overflow that are fine on a phone.
Future<void> _loadRoboto() async {
  final dir = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final name in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    loader.addFont(Future.value(ByteData.sublistView(File('$dir/$name').readAsBytesSync())));
  }
  await loader.load();
}

Future<void> _boot(WidgetTester tester, {LockProvider? lock}) async {
  // Same logical size as the user's phone (720x1600 at 2x).
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  if (!Hive.isBoxOpen(HiveBoxes.settingsBoxName)) await openMemoryHive();
  final theme = ThemeProvider();
  await theme.init();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => FinanceProvider()),
      ChangeNotifierProvider(create: (_) => AssetProvider()),
      ChangeNotifierProvider(create: (_) => WalletProvider()),
      ChangeNotifierProvider(create: (_) => InvestmentProvider()),
      ChangeNotifierProvider(create: (_) => TitipanProvider()),
      ChangeNotifierProvider.value(value: lock ?? LockProvider()),
      ChangeNotifierProvider.value(value: theme),
    ],
    child: const KeuanganApp(),
  ));
  for (var i = 0; i < 42; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

Future<void> _tapNav(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  // Buttons below the fold of a long form aren't built until scrolled to.
  if (find.text(text).evaluate().isEmpty) {
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && (w.key == ValueKey(label) || w.decoration?.labelText == label));

void main() {
  setUpAll(_loadRoboto);
  tearDown(Hive.close);

  testWidgets('aplikasi terbuka di Transaksi dan semua tab bisa dibuka', (tester) async {
    await _boot(tester);
    expect(find.text('Rp ••••••'), findsOneWidget);
    for (final tab in ['Grab', 'Investasi', 'Utang', 'Laporan', 'Transaksi']) {
      await _tapNav(tester, tab);
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.byTooltip('Penghasilan'));
    await tester.pumpAndSettle();
    expect(find.text('Total Penghasilan'), findsOneWidget);
    await _tapText(tester, 'Atur Sumber');
    expect(find.text('Untung Investasi'), findsOneWidget);
  });

  testWidgets('investasi: validasi, buat, update nilai, tarik', (tester) async {
    await _boot(tester);
    await _tapNav(tester, 'Investasi');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Isi modal awal'), findsOneWidget);
    await tester.enterText(_field('Modal Awal'), '1000000');
    await tester.pumpAndSettle();
    expect(find.text('Isi nama investasi'), findsOneWidget);
    await tester.enterText(_field('Nama Investasi'), 'RDPU');
    await tester.pumpAndSettle();
    await _tapText(tester, 'Simpan');
    expect(find.text('Saldo tidak cukup'), findsOneWidget);
    await _tapText(tester, 'Lanjutkan');
    expect(HiveBoxes.investments.length, 1);

    await _tapText(tester, 'RDPU');
    await _tapText(tester, 'Update Nilai');
    await tester.enterText(_field('Nilai Sekarang'), '1100000');
    await tester.pump();
    expect(find.textContaining('+10,00%'), findsOneWidget);
    // Two taps before the page closes must record only one entry.
    await tester.tap(find.text('Simpan'));
    await tester.tap(find.text('Simpan'), warnIfMissed: false);
    await tester.pumpAndSettle();
    final inv = HiveBoxes.investments.values.single;
    expect(inv.entries.length, 2);
    expect(inv.profit, 100000);

    await _tapText(tester, 'Tarik Dana');
    await tester.enterText(_field('Jumlah'), '9000000');
    await tester.pumpAndSettle();
    expect(find.text('Maksimal Rp 1.100.000'), findsOneWidget);
    expect(find.text('Simpan'), findsNothing);
    expect(inv.entries.length, 2);
    await tester.tap(find.textContaining('Tarik semua'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Simpan');
    expect(inv.isClosed, isTrue);
    expect(WalletProvider().balanceFor(kWalletBank), 100000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('utang: tambah di baris yang sama masuk dompet, edit dibatasi', (tester) async {
    await _boot(tester);
    await _tapNav(tester, 'Utang');
    expect(find.text('Titipan'), findsNothing);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Nama Orang'), 'Budi');
    await tester.enterText(_field('Jumlah'), '100000');
    await tester.pump();
    await _tapText(tester, 'Simpan');
    await _tapText(tester, 'Budi');

    await tester.tap(find.byType(DebtTile));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Tambah Utang');
    await tester.enterText(_field('Jumlah tambahan'), '50000');
    await tester.pump();
    expect(find.text('Total utang: Rp 150.000'), findsOneWidget);
    await _tapText(tester, 'Tambah');
    expect(WalletProvider().balanceFor(kWalletCash), 150000);

    await tester.tap(find.byType(DebtTile));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Tambah Utang');
    await tester.enterText(_field('Jumlah tambahan'), '25000');
    await tester.pump();
    await _tapText(tester, 'Beli Barang');
    await _tapText(tester, 'Kategori');
    await _tapText(tester, 'Makan');
    await tester.pumpAndSettle();
    await _tapText(tester, 'Tambah');
    expect(HiveBoxes.debts.values.single.amount, 175000);
    expect(WalletProvider().balanceFor(kWalletCash), 150000);

    await tester.tap(find.byType(DebtTile));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Bayar Sebagian');
    await tester.enterText(_field('Jumlah bayar'), '75000');
    await tester.pump();
    await _tapText(tester, 'Bayar');
    // Paying defaults to the first dompet in the list, Bank.
    expect(WalletProvider().balanceFor(kWalletBank), -75000);
    expect(WalletProvider().balanceFor(kWalletCash), 150000);

    await tester.tap(find.byType(DebtTile));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Edit');
    await tester.enterText(_field('Jumlah'), '50000');
    await tester.pump();
    expect(find.text('Minimal Rp 75.000 (sudah dibayar)'), findsOneWidget);

    // Edit, then delete, that payment from the Transaksi tab.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapNav(tester, 'Transaksi');
    // Total Kekayaan = saldo 75.000 + investasi 40.000 - utang 100.000.
    await tester.element(find.byType(NavigationBar)).read<InvestmentProvider>().addInvestment(
          name: 'Emas',
          kind: InvestmentKind.values.first,
          initialAmount: 40000,
          date: DateTime(2026, 12, 1),
          finance: tester.element(find.byType(NavigationBar)).read<FinanceProvider>(),
        );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.visibility_off));
    await tester.pumpAndSettle();
    expect(find.text('Rp 75.000'), findsOneWidget);
    await _tapText(tester, 'Saldo');
    expect(find.text('Total Kekayaan'), findsOneWidget);
    expect(find.text('Rp 15.000'), findsOneWidget);
    await _tapText(tester, 'Bayar Utang');
    await _tapText(tester, 'Edit');
    await tester.enterText(_field('Jumlah'), '200000');
    await _tapText(tester, 'Simpan');
    expect(find.text('Maksimal Rp 175.000'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Jumlah'), '60000');
    await _tapText(tester, 'Simpan');
    expect(HiveBoxes.debts.values.single.remaining, 115000);
    await _tapText(tester, 'Bayar Utang');
    await _tapText(tester, 'Edit');
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Hapus');
    expect(HiveBoxes.debts.values.single.remaining, 175000);
    expect(WalletProvider().balanceFor(kWalletBank), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kunci aplikasi: gagal tetap terkunci, berhasil terbuka', (tester) async {
    await openMemoryHive();
    var accept = true;
    var supported = false;
    final lock = LockProvider(isSupported: () async => supported, authenticate: () async => accept);
    expect(await lock.setEnabled(true), isNotNull);
    expect(lock.enabled, isFalse);
    supported = true;
    expect(await lock.setEnabled(true), isNull);

    accept = false;
    await _boot(tester, lock: lock);
    expect(find.text('Buka'), findsOneWidget);
    expect(find.text('Transaksi Terbaru'), findsNothing);
    await _tapText(tester, 'Buka');
    expect(lock.locked, isTrue);
    expect(await lock.setEnabled(false), isNotNull);
    expect(lock.enabled, isTrue);

    accept = true;
    await _tapText(tester, 'Buka');
    expect(find.text('Buka'), findsNothing);
    expect(find.text('Transaksi Terbaru'), findsOneWidget);

    // Short trips away don't lock; longer ones do.
    final t = DateTime(2026);
    lock.onLeave(t);
    lock.onReturn(t.add(const Duration(seconds: 30)));
    expect(lock.locked, isFalse);
    lock.onLeave(t);
    lock.onReturn(t.add(const Duration(minutes: 2)));
    expect(lock.locked, isTrue);
  });

  testWidgets('Riwayat hanya berisi yang sudah lunas semua', (tester) async {
    await _boot(tester);
    final context = tester.element(find.byType(NavigationBar));
    final assets = context.read<AssetProvider>();
    final finance = context.read<FinanceProvider>();
    for (final name in ['Belum', 'Sudah']) {
      final d = await assets.addDebt(
        personName: name,
        amount: 1000,
        direction: DebtDirection.iOweThem,
        date: DateTime(2026, 12, 13),
        walletId: kWalletCash,
        financeProvider: finance,
      );
      if (name == 'Sudah') await assets.markDebtPaid(d, finance);
    }
    await _tapNav(tester, 'Utang');
    await tester.tap(find.byTooltip('Riwayat'));
    await tester.pumpAndSettle();
    expect(find.text('Sudah'), findsOneWidget);
    expect(find.text('Belum'), findsNothing);
    await _tapText(tester, 'Sudah');
    expect(find.text('Utang 13 Des 2026'), findsOneWidget);
  });

  testWidgets('kategori dinonaktifkan: hilang dari pilihan, riwayat tetap', (tester) async {
    await _boot(tester);
    final finance = tester.element(find.byType(NavigationBar)).read<FinanceProvider>();
    final lama = await finance.addCategory(
      name: 'Aaa Lama',
      type: TxType.expense,
      colorValue: 0xFF000000,
      iconCodePoint: Icons.category.codePoint,
    );
    await finance.addTransaction(TransactionModel(
      id: finance.generateId(),
      type: TxType.expense,
      amount: 5000,
      categoryId: lama.id,
      date: DateTime(2026, 12, 13),
      walletId: kWalletCash,
    ));
    expect(await finance.deleteCategory(lama.id), isFalse);
    expect(await finance.deleteCategory('servis'), isFalse);

    await tester.tap(find.byTooltip('Pengaturan'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Kategori');
    await _tapText(tester, 'Pengeluaran');
    // Deleting one that's in use offers to switch it off instead.
    await tester.tap(find.byTooltip('Hapus'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Nonaktifkan');
    expect(lama.isHidden, isTrue);
    expect(find.text('Nonaktif', skipOffstage: false), findsOneWidget);

    // Survives a backup and restore.
    await tester.runAsync(() => BackupService.importFromJson(BackupService.exportToJson()));
    finance.refresh();
    await tester.pumpAndSettle();
    final restored = finance.categoryById(lama.id)!;
    expect(restored.isHidden, isTrue);
    expect(finance.categoryById('makan')!.isHidden, isFalse);
    expect(finance.categoryInUse(lama.id), isTrue);
    expect(WalletProvider().balanceFor(kWalletCash), -5000);

    Future<void> openPicker(Matcher matcher) async {
      final context = tester.element(find.byType(Scaffold).last);
      showCategoryPicker(context, TxType.expense);
      await tester.pumpAndSettle();
      final grid = find.byType(GridView);
      expect(find.descendant(of: grid, matching: find.text('Makan')), findsOneWidget);
      expect(find.descendant(of: grid, matching: find.text('Aaa Lama')), matcher);
      Navigator.pop(context);
      await tester.pumpAndSettle();
    }

    await openPicker(findsNothing);
    final toggle = find.descendant(
      of: find.byKey(ValueKey(lama.id), skipOffstage: false),
      matching: find.byType(Switch, skipOffstage: false),
      skipOffstage: false,
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(restored.isHidden, isFalse);
    await openPicker(findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('servis motor: biaya Grab, dompet terpotong, bisa dihitung ke bersih', (tester) async {
    await _boot(tester);
    final context = tester.element(find.byType(NavigationBar));
    final finance = context.read<FinanceProvider>();
    await _tapNav(tester, 'Grab');
    await tester.tap(find.byTooltip('Servis Motor'));
    await tester.pumpAndSettle();
    expect(find.text('Isi jumlah'), findsOneWidget);
    await tester.enterText(_field('Jumlah'), '55000');
    await tester.pump();
    await _tapText(tester, 'Ganti Oli');
    await _tapText(tester, 'Simpan');

    final tx = finance.allTransactions.single;
    expect((tx.categoryId, tx.groupLabel, tx.note), ('servis', 'Trip Grab', 'Ganti Oli'));
    expect(WalletProvider().balanceFor(kWalletCash), -55000);
    expect(find.text('Servis Kendaraan'), findsOneWidget);
    // Like BBM, only taken off Pendapatan Bersih when asked.
    expect(find.text('Rp 0'), findsOneWidget);
    await tester.tap(find.byTooltip('Dikurangi BBM, makan & servis'));
    await tester.pumpAndSettle();
    expect(find.text('Rp -55.000'), findsOneWidget);
    final income = IncomeSummary.compute(
      PeriodUtils.rangeFor(PeriodType.month, nowWib()),
      finance,
      context.read<InvestmentProvider>(),
    );
    expect(income.total, -55000);

    await _tapNav(tester, 'Laporan');
    expect(find.text('Rp -55.000'), findsOneWidget);
    await _tapText(tester, 'Keluar');
    expect(tester.takeException(), isNull);
  });

  testWidgets('laporan pas dengan saldo dompet, termasuk utang piutang', (tester) async {
    await _boot(tester);
    final context = tester.element(find.byType(NavigationBar));
    final assets = context.read<AssetProvider>();
    final finance = context.read<FinanceProvider>();
    final investments = context.read<InvestmentProvider>();
    final titipan = context.read<TitipanProvider>();
    final now = nowWib();
    final month = PeriodUtils.rangeFor(PeriodType.month, now);
    final lastMonth = PeriodUtils.shift(PeriodType.month, now, -1);
    Future<void> tx(TxType type, double amount, String category, DateTime date) => finance.addTransaction(
          TransactionModel(
            id: finance.generateId(),
            type: type,
            amount: amount,
            categoryId: category,
            date: date,
            walletId: kWalletCash,
          ),
        );
    Future<DebtModel> debt(double amount, DebtDirection direction, DateTime date) => assets.addDebt(
          personName: 'Budi',
          amount: amount,
          direction: direction,
          date: date,
          walletId: kWalletCash,
          financeProvider: finance,
        );
    await tx(TxType.income, 500000, 'grab', lastMonth);
    // Dipinjamkan bulan lalu, kembali bulan ini.
    final old = await debt(70000, DebtDirection.theyOweMe, lastMonth);
    await assets.markDebtPaid(old, finance);
    // Pinjam lalu kembali di bulan yang sama: hasilnya nol.
    final lent = await debt(100000, DebtDirection.theyOweMe, now);
    await assets.markDebtPaid(lent, finance);
    final borrowed = await debt(50000, DebtDirection.iOweThem, now);
    await assets.payDebt(borrowed, 20000, finance);
    await tx(TxType.expense, 12000, 'kategori_hilang', now);
    await finance.transferBetweenWallets(
        fromWalletId: kWalletCash, toWalletId: kWalletBank, amount: 40000, date: now, adminFee: 2500);
    await titipan.add(personName: 'Ani', amount: 30000, walletId: kWalletCash, date: now, finance: finance);
    await investments.addInvestment(
        name: 'Emas', kind: InvestmentKind.values.first, initialAmount: 25000, date: now, finance: finance, walletId: kWalletCash);

    double sum(List<(CategoryModel, double)> l) => l.fold(0.0, (s, e) => s + e.$2);
    final flow = finance.cashFlow(month);
    expect(flow.opening, 430000);
    // Yang dipinjamkan lalu kembali tidak tercatat di masuk maupun keluar.
    expect(sum(flow.income), 0);
    expect(sum(flow.expense), 12000 + 2500);
    expect(flow.debts, 70000 + (100000 - 100000) + (50000 - 20000));
    expect(flow.others, 30000 - 25000);
    expect(flow.opening - 14500 + flow.debts + flow.others, finance.allTimeBalance);
    expect(finance.allTimeBalance, WalletProvider().totalAcrossWallets);
    final before = finance.cashFlow(PeriodUtils.rangeFor(PeriodType.month, lastMonth));
    expect(before.opening + sum(before.income) - sum(before.expense) + before.debts, flow.opening);

    await tester.pumpAndSettle();
    // Home: angka yang sama dengan Laporan, tanpa pelunasan dan utang.
    double stat(String label) => tester
        .widgetList<HeroCard>(find.byType(HeroCard))
        .expand((c) => c.stats)
        .singleWhere((s) => s.label == label)
        .value;
    expect((stat('Pemasukan'), stat('Pengeluaran')), (0, 14500));
    await _tapNav(tester, 'Laporan');
    expect((stat('Masuk'), stat('Keluar')), (0, 14500));
    expect(find.text('Rp 430.000'), findsOneWidget);
    expect(find.text('Rp 520.500'), findsOneWidget);
    expect(find.text('+Rp 100.000'), findsOneWidget);
    expect(find.text('Pelunasan Piutang'), findsNothing);
    await _tapText(tester, 'Keluar');
    expect(find.text('Tanpa Kategori'), findsOneWidget);
    expect(find.text('Bayar Utang'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('yang lunas terlipat di bawah, bisa dibuka tutup', (tester) async {
    await _boot(tester);
    final context = tester.element(find.byType(NavigationBar));
    final assets = context.read<AssetProvider>();
    final finance = context.read<FinanceProvider>();
    for (final note in ['Sudah', 'Belum']) {
      final d = await assets.addDebt(
        personName: 'Budi',
        amount: 1000,
        direction: DebtDirection.iOweThem,
        date: DateTime(2026, 12, 13),
        walletId: kWalletCash,
        financeProvider: finance,
        note: note,
      );
      if (note == 'Sudah') await assets.markDebtPaid(d, finance);
    }
    for (var i = 0; i < 2; i++) {
      await assets.addDebt(
        personName: 'Budi',
        amount: 1000,
        direction: DebtDirection.theyOweMe,
        date: DateTime(2026, 12, 13),
        walletId: kWalletCash,
        financeProvider: finance,
      );
    }
    await _tapNav(tester, 'Utang');
    // Yang lunas tidak ikut dihitung, dan tiap tab menghitung sisinya sendiri.
    expect(find.text('1 transaksi'), findsOneWidget);
    await _tapText(tester, 'Piutang');
    expect(find.text('2 transaksi'), findsOneWidget);
    await _tapText(tester, 'Budi');
    expect(find.text('Belum'), findsOneWidget);
    expect(find.text('Sudah'), findsNothing);
    await _tapText(tester, 'Lunas (1)');
    expect(tester.getTopLeft(find.text('Sudah')).dy, greaterThan(tester.getTopLeft(find.text('Belum')).dy));
    await _tapText(tester, 'Lunas (1)');
    expect(find.text('Sudah'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('beli barang pakai utang: jadi pengeluaran, dompet tetap', (tester) async {
    await _boot(tester);
    final context = tester.element(find.byType(NavigationBar));
    final assets = context.read<AssetProvider>();
    final finance = context.read<FinanceProvider>();
    final wallets = context.read<WalletProvider>();
    Finder field(String label) => find.byKey(ValueKey(label));
    double spent() => finance
        .cashFlow(PeriodUtils.rangeFor(PeriodType.month, nowWib()))
        .expense
        .fold(0.0, (s, e) => s + e.$2);
    void check(double owed, double expense, {double cash = 0}) {
      expect((assets.totalPayable, spent()), (owed, expense));
      expect((finance.allTimeBalance, wallets.balanceFor(kWalletCash)), (cash, cash));
      expect(wallets.totalAcrossWallets, cash);
    }

    await _tapNav(tester, 'Utang');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Beli Barang');
    await tester.enterText(field('Jumlah'), '30000');
    await tester.enterText(field('Nama Orang'), 'Spaylater');
    await tester.pumpAndSettle();
    expect(find.text('Pilih kategori'), findsOneWidget);
    await _tapText(tester, 'Kategori');
    await _tapText(tester, 'Makan');
    await _tapText(tester, 'Simpan');
    check(30000, 30000);

    // Tambahan ikut pilihan terakhir, lalu ikut tersimpan di backup.
    final debt = assets.debts.single;
    expect(assets.lastPurchaseCategory('spaylater'), 'makan');
    await assets.addToDebt(debt, 12000, finance, walletId: null, note: 'Adaptor', purchaseCategoryId: 'pulsa');
    check(42000, 42000);
    await BackupService.importFromJson(BackupService.exportToJson());
    finance.refresh();
    assets.refresh();
    check(42000, 42000);

    // Diedit dan dihapus dari daftar transaksi: utangnya ikut.
    TransactionModel row(String category) => finance.allTransactions.singleWhere((t) => t.categoryId == category);
    final extra = row('pulsa')..amount = 10000;
    await assets.updateTransaction(extra, 12000, finance);
    check(40000, 40000);
    expect(assets.debts.single.additions.single.amount, 10000);
    await assets.deleteTransaction(extra.id, finance);
    check(30000, 30000);

    // Form transaksi biasa tidak boleh memindahkannya ke Cash.
    await tester.pumpAndSettle();
    await _tapNav(tester, 'Transaksi');
    await _tapText(tester, 'Makan');
    await _tapText(tester, 'Edit');
    expect(find.text('Dompet'), findsNothing);
    await tester.enterText(field('Jumlah'), '25000');
    await tester.pumpAndSettle();
    await _tapText(tester, 'Simpan');
    check(25000, 25000);

    // Pinjam uang <-> beli barang.
    final d = assets.debts.single..walletId = kWalletCash;
    await assets.updateDebt(d, finance);
    check(25000, 0, cash: 25000);
    await assets.updateDebt(d, finance, purchaseCategoryId: 'makan');
    check(25000, 25000);

    // Bayar: baru sekarang uangnya keluar, pengeluaran tidak dobel.
    await assets.payDebt(d, 5000, finance);
    check(20000, 25000, cash: -5000);
    await assets.deleteDebt(d.id, finance);
    check(0, 0);
    expect(HiveBoxes.transactions.values, isEmpty);
    expect(tester.takeException(), isNull);
  });

  Future<List<DebtModel>> lend(AssetProvider assets, FinanceProvider finance, List<double> amounts,
          {DebtDirection direction = DebtDirection.theyOweMe}) async =>
      [
        for (final (i, a) in amounts.indexed)
          await assets.addDebt(
            personName: 'Budi',
            amount: a,
            direction: direction,
            date: DateTime(2026, 12, 1 + i),
            walletId: kWalletBank,
            financeProvider: finance,
            note: 'B${i + 1}',
          ),
      ];

  testWidgets('bayar cicilan dibagi ke beberapa baris, lalu dihapus', (tester) async {
    await _boot(tester);
    final context = tester.element(find.byType(NavigationBar));
    final assets = context.read<AssetProvider>();
    final finance = context.read<FinanceProvider>();
    final cash = WalletProvider();
    final debts = await lend(assets, finance, [500000, 700000, 1300000, 3500000]);
    await lend(assets, finance, [90000], direction: DebtDirection.iOweThem);
    List<double> left() => [for (final d in debts) HiveBoxes.debts.get(d.id)!.remaining];

    await tester.pumpAndSettle();
    await _tapNav(tester, 'Utang');
    await _tapText(tester, 'Budi');
    await _tapText(tester, 'Bayar');
    expect(find.text('Isi jumlah'), findsOneWidget);
    await tester.enterText(_field('Bayar'), '6000001');
    await tester.pumpAndSettle();
    expect(find.text('Maksimal Rp 6.000.000'), findsOneWidget);
    await tester.enterText(_field('Bayar'), '1500000');
    await tester.pumpAndSettle();
    expect(find.text('Lunas'), findsNWidgets(2));
    expect(find.text('Dibayar 300.000 · sisa 1.000.000'), findsOneWidget);
    expect(find.text('Rp 4.500.000'), findsOneWidget);
    await _tapText(tester, 'Simpan');
    expect(left(), [0, 0, 1000000, 3500000]);
    expect(cash.balanceFor(kWalletCash), 1500000);
    expect(assets.totalPayable, 90000);

    // Centang baris terakhir: didahulukan.
    await _tapText(tester, 'Bayar');
    await tester.ensureVisible(find.text('B4').last);
    await tester.pumpAndSettle();
    await _tapText(tester, 'B4');
    await tester.enterText(_field('Bayar'), '3600000');
    await tester.pumpAndSettle();
    await _tapText(tester, 'Simpan');
    expect(left(), [0, 0, 900000, 0]);

    // Home: satu baris per pembayaran, tanpa Edit; dihapus = semua kembali.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapNav(tester, 'Transaksi');
    expect(find.text('Pelunasan Piutang'), findsNWidgets(2));
    await _tapText(tester, '+Rp 3.600.000');
    expect(find.text('B4'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.drag(find.text('+Rp 3.600.000'), const Offset(-150, 0));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Hapus');
    expect(find.text('Hapus pembayaran ini? Utangnya kembali belum dibayar.'), findsOneWidget);
    await _tapText(tester, 'Hapus');
    expect(left(), [0, 0, 1000000, 3500000]);

    // Hapus dari Riwayat juga mengembalikan semua baris.
    await _tapText(tester, 'Lihat Semua');
    await tester.drag(find.text('+Rp 1.500.000').last, const Offset(-150, 0));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Hapus');
    await _tapText(tester, 'Hapus');
    expect(left(), [500000, 700000, 1300000, 3500000]);
    expect(cash.balanceFor(kWalletCash), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bayar cicilan acak: sisa, dompet, dan backup selalu cocok', (tester) async {
    await _boot(tester);
    final context = tester.element(find.byType(NavigationBar));
    final assets = context.read<AssetProvider>();
    final finance = context.read<FinanceProvider>();
    final wallets = context.read<WalletProvider>();
    final random = Random(7);
    for (var round = 0; round < 60; round++) {
      final direction = DebtDirection.values[round % 2];
      final sign = direction == DebtDirection.theyOweMe ? 1 : -1;
      final amounts = [for (var i = 0; i <= random.nextInt(6); i++) 1.0 + random.nextInt(900000)];
      var debts = await lend(assets, finance, amounts, direction: direction);
      final total = amounts.fold(0.0, (s, a) => s + a);
      var paid = 0.0;
      while (paid < total) {
        final left = total - paid;
        final pay = random.nextInt(4) == 0 ? left : 1.0 + random.nextInt(left.toInt());
        final open = debts.where((d) => !d.isPaid).toList()..shuffle(random);
        // Kelebihan ditolak tanpa mencatat apa pun.
        final rows = HiveBoxes.transactions.length;
        await assets.payDebts(open, left + 1, finance, walletId: kWalletCash, date: nowWib());
        expect(HiveBoxes.transactions.length, rows);
        await assets.payDebts(open, pay, finance, walletId: kWalletCash, date: nowWib());
        paid += pay;
        expect(debts.fold(0.0, (s, d) => s + d.remaining), total - paid);
        expect(wallets.balanceFor(kWalletCash), sign * paid);
        expect(debts.every((d) => d.isPaid == (d.remaining == 0)), isTrue);
        if (random.nextInt(4) == 0) {
          await BackupService.importFromJson(BackupService.exportToJson());
          finance.refresh();
          assets.refresh();
          debts = assets.debts;
        }
        if (random.nextInt(3) == 0) {
          final entry = groupTransactions(finance.allTransactions.where((t) => !t.isTransfer).toList()).first;
          paid -= entry.totalAmount.abs();
          await assets.deleteEntry(entry, finance);
          expect(debts.fold(0.0, (s, d) => s + d.remaining), total - paid);
          expect(wallets.balanceFor(kWalletCash), sign * paid);
        }
      }
      // Menghapus satu utang tidak mengganggu pembayaran utang lain.
      final gone = debts.first;
      await assets.deleteDebt(gone.id, finance);
      expect(wallets.balanceFor(kWalletCash), sign * (total - gone.amount));
      await assets.deletePersonDebts('Budi', finance);
      expect(HiveBoxes.transactions.values, isEmpty);
    }
  });
}

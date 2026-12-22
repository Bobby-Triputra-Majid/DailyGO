import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:manajemen_keuangan/data/hive_boxes.dart';
import 'package:manajemen_keuangan/models/category_model.dart';
import 'package:manajemen_keuangan/models/debt_model.dart';
import 'package:manajemen_keuangan/models/investment_model.dart';
import 'package:manajemen_keuangan/models/titipan_model.dart';
import 'package:manajemen_keuangan/models/transaction_model.dart';
import 'package:manajemen_keuangan/models/wallet_model.dart';

/// Opens every box in memory (no files), empty except for the default
/// categories and dompets.
Future<void> openMemoryHive() async {
  if (!Hive.isAdapterRegistered(CategoryModelAdapter().typeId)) {
    Hive.registerAdapter(CategoryModelAdapter());
    Hive.registerAdapter(TransactionModelAdapter());
    Hive.registerAdapter(DebtModelAdapter());
    Hive.registerAdapter(WalletModelAdapter());
    Hive.registerAdapter(InvestmentModelAdapter());
    Hive.registerAdapter(TitipanModelAdapter());
  }
  await Hive.openBox<CategoryModel>(HiveBoxes.categoriesBoxName, bytes: Uint8List(0));
  await Hive.openBox<TransactionModel>(HiveBoxes.transactionsBoxName, bytes: Uint8List(0));
  await Hive.openBox<DebtModel>(HiveBoxes.debtsBoxName, bytes: Uint8List(0));
  await Hive.openBox<WalletModel>(HiveBoxes.walletsBoxName, bytes: Uint8List(0));
  await Hive.openBox<InvestmentModel>(HiveBoxes.investmentsBoxName, bytes: Uint8List(0));
  await Hive.openBox<TitipanModel>(HiveBoxes.titipanBoxName, bytes: Uint8List(0));
  await Hive.openBox(HiveBoxes.settingsBoxName, bytes: Uint8List(0));
  await HiveBoxes.seedDefaults();
  for (final (id, name) in const [(kWalletCash, 'Cash'), (kWalletSaldoGrab, 'Saldo Grab'), (kWalletBank, 'Bank')]) {
    await HiveBoxes.wallets.put(id, WalletModel(id: id, name: name, isDefault: true));
  }
}

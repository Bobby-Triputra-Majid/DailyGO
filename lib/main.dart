import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'data/hive_boxes.dart';
import 'providers/asset_provider.dart';
import 'providers/finance_provider.dart';
import 'providers/investment_provider.dart';
import 'providers/lock_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/titipan_provider.dart';
import 'providers/wallet_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await HiveBoxes.init();
  final themeProvider = ThemeProvider();
  await themeProvider.init();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => FinanceProvider()),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => WalletProvider()),
        ChangeNotifierProvider(create: (_) => InvestmentProvider()),
        ChangeNotifierProvider(create: (_) => TitipanProvider()),
        ChangeNotifierProvider(create: (_) => LockProvider()),
        ChangeNotifierProvider.value(value: themeProvider),
      ],
      child: const KeuanganApp(),
    ),
  );
}

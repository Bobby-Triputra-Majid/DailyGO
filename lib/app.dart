import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'providers/theme_provider.dart';
import 'screens/splash_screen.dart';
import 'widgets/lock_gate.dart';
import 'widgets/motion.dart';

// Sampled from the DailyGO logo's circle so the app's whole Material 3
// palette (buttons, cards, the gradient stat cards, ...) is derived from
// the same blue as the brand mark instead of an unrelated color.
const _seed = Color(0xFF0E5EB3);

/// One look for all text: thin, evenly spaced, and with every digit the same
/// width. Sizes used in the app: 11, 12, 13, 15, 18, and 30.
TextStyle _text(double size) => TextStyle(
      fontSize: size,
      fontWeight: FontWeight.normal,
      letterSpacing: 0,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

ThemeData _buildTheme(Brightness brightness) {
  final colorScheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  final isDark = brightness == Brightness.dark;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
    textTheme: TextTheme(
      titleLarge: _text(20),
      titleMedium: _text(15),
      titleSmall: _text(13),
      bodyLarge: _text(15),
      bodyMedium: _text(15),
      bodySmall: _text(12),
      labelLarge: _text(15),
      labelMedium: _text(12),
      labelSmall: _text(11),
    ),
    listTileTheme: ListTileThemeData(
      subtitleTextStyle: _text(12).copyWith(color: colorScheme.onSurfaceVariant),
      leadingAndTrailingTextStyle: _text(15).copyWith(color: colorScheme.onSurface),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: SmoothPageTransitions()},
    ),
    scaffoldBackgroundColor: isDark ? const Color(0xFF101418) : const Color(0xFFF5F7FA),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      // Can't be guessed from a transparent bar: without this the clock and
      // battery icons stay white on the light background.
      systemOverlayStyle: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      foregroundColor: colorScheme.onSurface,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: false,
      border: UnderlineInputBorder(borderSide: BorderSide(color: colorScheme.outlineVariant)),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: colorScheme.outlineVariant)),
      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: colorScheme.primary, width: 2)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colorScheme.surfaceContainerLow,
      elevation: 8,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colorScheme.surface,
    ),
    dividerColor: colorScheme.outlineVariant,
  );
}

class KeuanganApp extends StatelessWidget {
  const KeuanganApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    return MaterialApp(
      title: 'DailyGO',
      debugShowCheckedModeBanner: false,
      themeMode: themeProvider.themeMode,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      builder: (_, child) => LockGate(child: child!),
      home: const SplashScreen(),
    );
  }
}

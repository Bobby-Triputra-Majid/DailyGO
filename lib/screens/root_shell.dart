import 'package:flutter/material.dart';
import 'dashboard_screen.dart';
import 'grab_tab_screen.dart';
import 'investment_screen.dart';
import 'piutang_screen.dart';
import 'reports_screen.dart';
import '../widgets/motion.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _index = 0;

  /// 1 when the last tab change went right, -1 when it went left.
  int _direction = 1;

  final _screens = const [
    DashboardScreen(),
    GrabTabScreen(),
    InvestmentScreen(),
    PiutangScreen(),
    ReportsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Only the open tab is kept, so Beranda hides its amounts again on
      // every visit.
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: kMotionCurve,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
        // The new tab comes from the side it's on in the bar; the old one
        // leaves the other way.
        transitionBuilder: (child, animation) {
          final side = child.key == ValueKey(_index) ? _direction : -_direction;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: Offset(0.3 * side, 0), end: Offset.zero).animate(animation),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(key: ValueKey(_index), child: _screens[_index]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          if (i == _index) return;
          _direction = i > _index ? 1 : -1;
          _index = i;
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Transaksi'),
          NavigationDestination(icon: Icon(Icons.local_taxi_outlined), selectedIcon: Icon(Icons.local_taxi), label: 'Grab'),
          NavigationDestination(icon: Icon(Icons.candlestick_chart_outlined), selectedIcon: Icon(Icons.candlestick_chart), label: 'Investasi'),
          // Shortened from 'Utang/Piutang' — with 5 tabs the long label
          // no longer fits on a phone-width bar.
          NavigationDestination(icon: Icon(Icons.handshake_outlined), selectedIcon: Icon(Icons.handshake), label: 'Utang'),
          NavigationDestination(icon: Icon(Icons.pie_chart_outline), selectedIcon: Icon(Icons.pie_chart), label: 'Laporan'),
        ],
      ),
    );
  }
}

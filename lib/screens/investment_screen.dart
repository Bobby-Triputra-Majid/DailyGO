import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/investment_model.dart';
import '../providers/finance_provider.dart';
import '../providers/investment_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/icon_catalog.dart';
import '../utils/income_summary.dart';
import '../widgets/entry_list.dart';
import '../widgets/gradient_stat_card.dart';
import '../widgets/motion.dart';
import '../widgets/period_selector.dart';
import 'investment_detail_screen.dart';
import 'investment_form_screen.dart';

/// Green for a gain (or flat), red for a loss — same pair the rest of the
/// app uses for income/expense.
Color profitColor(double profit) => profit >= 0 ? kStatIncomeColor : kStatExpenseColor;

IconData profitIcon(double profit) => profit >= 0 ? Icons.trending_up : Icons.trending_down;

/// Trend arrow + signed amount and/or percentage, as plain colored text.
/// [onGradient] switches to lighter tones that stay readable on the blue
/// header card.
class ProfitPill extends StatelessWidget {
  final double profit;
  final double percent;
  final bool showAmount;
  final double fontSize;
  final bool onGradient;

  const ProfitPill({
    super.key,
    required this.profit,
    required this.percent,
    this.showAmount = true,
    this.fontSize = 13,
    this.onGradient = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = showAmount ? '${formatSignedRupiah(profit)}  (${formatPercent(percent)})' : formatPercent(percent);
    final color = onGradient
        ? (profit >= 0 ? const Color(0xFFB9F6CA) : const Color(0xFFFFCDD2))
        : profitColor(profit);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(profitIcon(profit), size: fontSize + 3, color: color),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(color: color, fontSize: fontSize)),
      ],
    );
  }
}

/// Gradient header shared by the Investasi tab and an investment's detail
/// page — same look as [GradientStatCard], plus a profit pill under the
/// main figure.
class InvestmentHeaderCard extends StatelessWidget {
  final String title;
  final double value;
  final double profit;
  final double percent;
  final List<StatItemData> stats;
  final bool showPill;

  const InvestmentHeaderCard({
    super.key,
    required this.title,
    required this.value,
    this.profit = 0,
    this.percent = 0,
    this.stats = const [],
    this.showPill = true,
  });

  @override
  Widget build(BuildContext context) {
    return HeroCard(
      stats: stats,
      children: [
        Text(title, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13)),
        const SizedBox(height: 4),
        HeroAmount(value),
        if (showPill) ...[
          const SizedBox(height: 6),
          ProfitPill(profit: profit, percent: percent, onGradient: true),
        ],
      ],
    );
  }
}

/// Bottom-nav tab showing the investment portfolio.
class InvestmentScreen extends StatelessWidget {
  const InvestmentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Investasi')),
      floatingActionButton: PressScale(
        child: FloatingActionButton(
          heroTag: 'fab_investasi',
          tooltip: 'Investasi Baru',
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InvestmentFormScreen())),
          child: const Icon(Icons.add),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: const [_PortfolioView()],
      ),
    );
  }
}

/// What was actually earned each month, by source — opened from the icon
/// next to Dompet on the Transaksi tab.
class IncomeScreen extends StatefulWidget {
  const IncomeScreen({super.key});

  @override
  State<IncomeScreen> createState() => _IncomeScreenState();
}

class _IncomeScreenState extends State<IncomeScreen> {
  DateTime _month = nowWib();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Penghasilan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _IncomeView(
            month: _month,
            onShift: (d) => setState(() => _month = PeriodUtils.shift(PeriodType.month, _month, d)),
          ),
        ],
      ),
    );
  }
}

class _PortfolioView extends StatelessWidget {
  const _PortfolioView();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InvestmentProvider>();
    final all = provider.investments;
    final active = all.where((i) => !i.isClosed).toList();
    final closed = all.where((i) => i.isClosed).toList();
    final totalValue = provider.totalValue;
    final modal = all.fold(0.0, (s, i) => s + i.netCapital);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InvestmentHeaderCard(
          title: 'Total Nilai Investasi',
          value: totalValue,
          profit: provider.totalProfit,
          percent: provider.totalProfitPercent,
          stats: [
            StatItemData(icon: Icons.account_balance_wallet, label: 'Modal', value: modal),
            StatItemData(
              icon: profitIcon(provider.totalProfit),
              label: provider.totalProfit >= 0 ? 'Keuntungan' : 'Kerugian',
              value: provider.totalProfit.abs(),
              color: profitColor(provider.totalProfit),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (all.isEmpty)
          const EmptyNote('Belum ada investasi', icon: Icons.candlestick_chart_outlined)
        else ...[
          const SectionTitle('Portofolio'),
          if (active.isEmpty)
            const EmptyNote('Semua investasi sudah dicairkan', icon: Icons.check)
          else
            EntryCard(children: [for (final i in active) InvestmentTile(investment: i)]),
          if (closed.isNotEmpty) ...[
            const SizedBox(height: 8),
            const SectionTitle('Sudah Dicairkan'),
            EntryCard(children: [for (final i in closed) InvestmentTile(investment: i)]),
          ],
        ],
      ],
    );
  }
}

class _IncomeView extends StatelessWidget {
  final DateTime month;
  final ValueChanged<int> onShift;

  const _IncomeView({required this.month, required this.onShift});

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final investments = context.watch<InvestmentProvider>();
    final range = PeriodUtils.rangeFor(PeriodType.month, month);
    final summary = IncomeSummary.compute(range, finance, investments);
    final total = summary.total;
    final now = nowWib();
    final isCurrentMonth = month.year == now.year && month.month == now.month;

    // Last 6 months, oldest first, for the bar chart.
    final history = [
      for (var i = 5; i >= 0; i--)
        () {
          final m = PeriodUtils.shift(PeriodType.month, month, -i);
          return (m, IncomeSummary.compute(PeriodUtils.rangeFor(PeriodType.month, m), finance, investments).total);
        }(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PeriodStepper(
          label: range.label,
          onPrev: () => onShift(-1),
          onNext: isCurrentMonth ? null : () => onShift(1),
        ),
        const SizedBox(height: 8),
        InvestmentHeaderCard(title: 'Total Penghasilan', value: total, showPill: false),
        const SizedBox(height: 8),
        SectionTitle(
          'Sumber Penghasilan',
          action: TextButton.icon(
            icon: const Icon(Icons.tune, size: 18),
            label: const Text('Atur Sumber'),
            onPressed: () => _showSourceSettings(context),
          ),
        ),
        SmoothSwap(
          id: range.start,
          child: summary.lines.isEmpty
              ? const EmptyNote('Belum ada penghasilan', icon: Icons.payments_outlined)
              : EntryCard(
                  children: [
                    for (final l in summary.lines)
                      ShareRow(
                        icon: l.icon,
                        color: l.color,
                        label: l.label,
                        hint: l.hint,
                        amount: l.amount < 0 ? formatSignedRupiah(l.amount) : formatRupiah(l.amount),
                        amountColor: l.amount < 0 ? kStatExpenseColor : null,
                        share: total <= 0 || l.amount < 0 ? 0 : (l.amount / total).clamp(0.0, 1.0),
                      ),
                  ],
                ),
        ),
        if (history.any((h) => h.$2 != 0)) ...[
          const SizedBox(height: 8),
          const SectionTitle('6 Bulan Terakhir'),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
              child: SizedBox(height: 170, child: _IncomeBarChart(history: history)),
            ),
          ),
        ],
      ],
    );
  }
}

/// "Atur Sumber": which income sources count as Penghasilan.
void _showSourceSettings(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => Consumer<FinanceProvider>(
      builder: (ctx, finance, _) {
        final excluded = finance.penghasilanExcluded;
        Widget item(String id, IconData icon, Color color, String label) => CheckboxListTile(
              value: !excluded.contains(id),
              onChanged: (v) => finance.setPenghasilanIncluded(id, v ?? true),
              secondary: CircleAvatar(
                radius: 16,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(icon, size: 16, color: color),
              ),
              title: Text(label),
            );
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('Sumber Penghasilan', style: TextStyle(fontSize: 18)),
                ),
                item(FinanceProvider.penghasilanGrabId, Icons.local_taxi, IncomeSummary.grabColor, 'Grab (bersih)'),
                item(FinanceProvider.penghasilanInvestasiId, Icons.candlestick_chart, IncomeSummary.investColor,
                    'Untung Investasi'),
                const Divider(),
                ...IncomeSummary.selectableCategories(finance).map(
                  (c) => item(c.id, iconFromCodePoint(c.iconCodePoint), Color(c.colorValue), c.name),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _IncomeBarChart extends StatelessWidget {
  final List<(DateTime, double)> history;
  const _IncomeBarChart({required this.history});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final maxY = history.fold(0.0, (m, h) => h.$2 > m ? h.$2 : m);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: kMotionCurve,
      builder: (_, grow, _) => BarChart(
        BarChartData(
          maxY: maxY <= 0 ? 1 : maxY * 1.15,
          minY: 0,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(color: colorScheme.outlineVariant.withValues(alpha: 0.5), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (value, meta) {
                  if (value == meta.max) return const SizedBox.shrink();
                  return Text(compactRupiah(value), style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant));
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, meta) {
                  final i = value.toInt();
                  if (i < 0 || i >= history.length) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(shortMonths[history[i].$1.month - 1],
                        style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant)),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => colorScheme.inverseSurface,
              getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                formatRupiah(rod.toY),
                TextStyle(color: colorScheme.onInverseSurface, fontSize: 11),
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < history.length; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: history[i].$2 < 0 ? 0 : history[i].$2 * grow,
                  width: 18,
                  color: i == history.length - 1 ? colorScheme.primary : colorScheme.primary.withValues(alpha: 0.4),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                ),
              ]),
          ],
        ),
        duration: Duration.zero,
      ),
    );
  }
}

class InvestmentTile extends StatelessWidget {
  final InvestmentModel investment;
  const InvestmentTile({super.key, required this.investment});

  @override
  Widget build(BuildContext context) {
    final inv = investment;
    final colorScheme = Theme.of(context).colorScheme;
    final kindColor = inv.isClosed ? colorScheme.outline : inv.kind.color;
    return EntryRow(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => InvestmentDetailScreen(investmentId: inv.id)),
      ),
      icon: inv.kind.icon,
      color: kindColor,
      title: inv.name,
      subtitle: inv.isClosed ? '${inv.kind.label} · Selesai' : '${inv.kind.label} · Modal ${formatRupiah(inv.netCapital)}',
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            inv.isClosed ? formatSignedRupiah(inv.profit) : formatRupiah(inv.currentValue),
            style: TextStyle(
              color: inv.isClosed ? profitColor(inv.profit) : null,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(profitIcon(inv.profit), size: 14, color: profitColor(inv.profit)),
              const SizedBox(width: 3),
              Text(
                formatPercent(inv.profitPercent),
                style: TextStyle(fontSize: 12, color: profitColor(inv.profit)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

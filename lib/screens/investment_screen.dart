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
import '../widgets/gradient_stat_card.dart';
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
        Text(text, style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600)),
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
    final colorScheme = Theme.of(context).colorScheme;
    final statRow = <Widget>[];
    for (var i = 0; i < stats.length; i++) {
      statRow.add(Expanded(child: _HeaderStat(data: stats[i])));
      if (i != stats.length - 1) statRow.add(Container(width: 1, height: 36, color: Colors.white24));
    }
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [colorScheme.primary, colorScheme.primary.withValues(alpha: 0.72)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatRupiah(value),
              style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
            ),
          ),
          if (showPill) ...[
            const SizedBox(height: 8),
            ProfitPill(profit: profit, percent: percent, onGradient: true),
          ],
          if (statRow.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(children: statRow),
          ],
        ],
      ),
    );
  }
}

class _HeaderStat extends StatelessWidget {
  final StatItemData data;
  const _HeaderStat({required this.data});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: data.color ?? Colors.white.withValues(alpha: 0.15),
            child: Icon(data.icon, size: 12, color: Colors.white),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(data.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatRupiah(data.value, withSymbol: false),
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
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
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab_investasi',
        tooltip: 'Investasi Baru',
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InvestmentFormScreen())),
        child: const Icon(Icons.add),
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
    final colorScheme = Theme.of(context).colorScheme;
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
        const SizedBox(height: 20),
        if (all.isEmpty)
          _EmptyState(colorScheme: colorScheme)
        else ...[
          Text('Portofolio', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (active.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text('Semua investasi sudah dicairkan', style: TextStyle(color: colorScheme.onSurfaceVariant)),
            )
          else
            Card(child: Column(children: active.map((i) => InvestmentTile(investment: i)).toList())),
          if (closed.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Sudah Dicairkan', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(child: Column(children: closed.map((i) => InvestmentTile(investment: i)).toList())),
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
    final colorScheme = Theme.of(context).colorScheme;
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
        Row(
          children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => onShift(-1)),
            Expanded(
              child: Text(
                range.label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: isCurrentMonth ? null : () => onShift(1)),
          ],
        ),
        const SizedBox(height: 8),
        InvestmentHeaderCard(title: 'Total Penghasilan', value: total, showPill: false),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text('Sumber Penghasilan', style: Theme.of(context).textTheme.titleMedium)),
            TextButton.icon(
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Atur Sumber'),
              onPressed: () => _showSourceSettings(context),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (summary.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text('Belum ada penghasilan', style: TextStyle(color: colorScheme.onSurfaceVariant)),
            ),
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Column(children: summary.lines.map((l) => _IncomeLineRow(line: l, total: total)).toList()),
            ),
          ),
        if (history.any((h) => h.$2 != 0)) ...[
          const SizedBox(height: 20),
          Text('6 Bulan Terakhir', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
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
                  child: Text('Sumber Penghasilan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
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

class _IncomeLineRow extends StatelessWidget {
  final IncomeLine line;
  final double total;
  const _IncomeLineRow({required this.line, required this.total});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isNegative = line.amount < 0;
    final share = total <= 0 || isNegative ? 0.0 : (line.amount / total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: line.color.withValues(alpha: 0.15),
            child: Icon(line.icon, size: 17, color: line.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: line.label,
                          children: [
                            if (line.hint != null)
                              TextSpan(
                                text: '  ${line.hint}',
                                style: TextStyle(fontSize: 10.5, color: colorScheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                        style: const TextStyle(fontSize: 13.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      isNegative ? formatSignedRupiah(line.amount) : formatRupiah(line.amount),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isNegative ? kStatExpenseColor : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: share,
                          minHeight: 5,
                          color: line.color,
                          backgroundColor: colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IncomeBarChart extends StatelessWidget {
  final List<(DateTime, double)> history;
  const _IncomeBarChart({required this.history});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final maxY = history.fold(0.0, (m, h) => h.$2 > m ? h.$2 : m);
    return BarChart(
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
                return Text(compactRupiah(value), style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant));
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
                      style: TextStyle(fontSize: 10.5, color: colorScheme.onSurfaceVariant)),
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
              TextStyle(color: colorScheme.onInverseSurface, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < history.length; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: history[i].$2 < 0 ? 0 : history[i].$2,
                width: 18,
                color: i == history.length - 1 ? colorScheme.primary : colorScheme.primary.withValues(alpha: 0.4),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
              ),
            ]),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final ColorScheme colorScheme;
  const _EmptyState({required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 12),
      child: Column(
        children: [
          CircleAvatar(
            radius: 36,
            backgroundColor: colorScheme.primaryContainer,
            child: Icon(Icons.candlestick_chart, size: 36, color: colorScheme.onPrimaryContainer),
          ),
          const SizedBox(height: 16),
          const Text('Belum ada investasi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ],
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
    return ListTile(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => InvestmentDetailScreen(investmentId: inv.id)),
      ),
      leading: CircleAvatar(
        backgroundColor: kindColor.withValues(alpha: 0.15),
        child: Icon(inv.kind.icon, color: kindColor, size: 20),
      ),
      title: Text(inv.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        inv.isClosed ? '${inv.kind.label} · Selesai' : '${inv.kind.label} · Modal ${formatRupiah(inv.netCapital)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            inv.isClosed ? formatSignedRupiah(inv.profit) : formatRupiah(inv.currentValue),
            style: TextStyle(
              fontWeight: FontWeight.bold,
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
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: profitColor(inv.profit)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

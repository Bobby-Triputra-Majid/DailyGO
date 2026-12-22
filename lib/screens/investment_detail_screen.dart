import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/investment_model.dart';
import '../providers/finance_provider.dart';
import '../providers/investment_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/gradient_stat_card.dart';
import 'investment_form_screen.dart';
import 'investment_screen.dart';

class InvestmentDetailScreen extends StatelessWidget {
  final String investmentId;
  const InvestmentDetailScreen({super.key, required this.investmentId});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InvestmentProvider>();
    final inv = provider.byId(investmentId);
    if (inv == null) return Scaffold(appBar: AppBar());
    final walletProvider = context.watch<WalletProvider>();
    final colorScheme = Theme.of(context).colorScheme;

    // Newest first, each paired with the value right before it so a
    // valuation row can show how much it moved.
    final sorted = inv.sortedEntries;
    final history = inv.valueHistory;
    final rows = <(InvestmentEntry, double before, double after)>[];
    for (var i = 0; i < sorted.length; i++) {
      rows.add((sorted[i], i == 0 ? 0.0 : history[i - 1].value, history[i].value));
    }
    final timeline = rows.reversed.toList();

    void open(InvestmentEntryKind kind) => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => InvestmentActionScreen(investmentId: inv.id, kind: kind)),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(inv.name),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => InvestmentFormScreen(existing: inv)),
            ),
          ),
          IconButton(
            tooltip: 'Hapus',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDeleteInvestment(context, inv),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          InvestmentHeaderCard(
            title: '${inv.kind.label} · Nilai Sekarang',
            value: inv.currentValue,
            profit: inv.profit,
            percent: inv.profitPercent,
            stats: [
              StatItemData(icon: Icons.south_east, label: 'Total Masuk', value: inv.totalDeposited),
              StatItemData(icon: Icons.north_west, label: 'Ditarik', value: inv.totalWithdrawn),
              StatItemData(
                icon: profitIcon(inv.profit),
                label: inv.profit >= 0 ? 'Untung' : 'Rugi',
                value: inv.profit.abs(),
                color: profitColor(inv.profit),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  icon: Icons.query_stats,
                  label: 'Update Nilai',
                  primary: true,
                  onTap: () => open(InvestmentEntryKind.valuation),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionButton(
                  icon: Icons.add_circle_outline,
                  label: 'Tambah Dana',
                  onTap: () => open(InvestmentEntryKind.deposit),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionButton(
                  icon: Icons.output,
                  label: 'Tarik Dana',
                  onTap: inv.currentValue > 0 ? () => open(InvestmentEntryKind.withdraw) : null,
                ),
              ),
            ],
          ),
          if (history.length >= 2) ...[
            const SizedBox(height: 20),
            Text('Perkembangan Nilai', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
                child: SizedBox(height: 170, child: _ValueChart(points: history, profit: inv.profit)),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text('Riwayat', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (timeline.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text('Belum ada riwayat', style: TextStyle(color: colorScheme.onSurfaceVariant)),
            )
          else
            Card(
              child: Column(
                children: timeline
                    .map((r) => _EntryTile(
                          entry: r.$1,
                          before: r.$2,
                          after: r.$3,
                          walletName: r.$1.walletId == null ? null : walletProvider.byId(r.$1.walletId!)?.name,
                          onDelete: () => _confirmDeleteEntry(context, inv, r.$1),
                        ))
                    .toList(),
              ),
            ),
          if (inv.note != null) ...[
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.notes_outlined, size: 18, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(child: Text(inv.note!, style: TextStyle(color: colorScheme.onSurfaceVariant))),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDeleteInvestment(BuildContext context, InvestmentModel inv) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Investasi'),
        content: Text(
          'Hapus "${inv.name}" beserta riwayatnya? Saldo dompet akan dikembalikan.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final finance = context.read<FinanceProvider>();
    Navigator.pop(context);
    await context.read<InvestmentProvider>().deleteInvestment(inv, finance);
  }

  Future<void> _confirmDeleteEntry(BuildContext context, InvestmentModel inv, InvestmentEntry entry) async {
    final problem = context.read<InvestmentProvider>().checkDelete(inv, entry);
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final movesWallet = entry.transactionId != null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Riwayat'),
        content: Text(movesWallet ? 'Hapus riwayat ini? Saldo dompet akan dikembalikan.' : 'Hapus riwayat ini?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await context.read<InvestmentProvider>().deleteEntry(inv, entry, context.read<FinanceProvider>());
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  const _ActionButton({required this.icon, required this.label, required this.onTap, this.primary = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final bg = primary ? colorScheme.primary : colorScheme.secondaryContainer;
    final fg = primary ? colorScheme.onPrimary : colorScheme.onSecondaryContainer;
    return Material(
      color: enabled ? bg : colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Icon(icon, color: enabled ? fg : colorScheme.outline),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: enabled ? fg : colorScheme.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  final InvestmentEntry entry;
  final double before;
  final double after;
  final String? walletName;
  final VoidCallback onDelete;

  const _EntryTile({
    required this.entry,
    required this.before,
    required this.after,
    required this.walletName,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (IconData icon, Color color, String title) = switch (entry.kind) {
      InvestmentEntryKind.deposit => (Icons.add_circle, colorScheme.primary, 'Tambah Dana'),
      InvestmentEntryKind.withdraw => (Icons.output, const Color(0xFF6A1B9A), 'Tarik Dana'),
      InvestmentEntryKind.valuation => (
          after >= before ? Icons.trending_up : Icons.trending_down,
          profitColor(after - before),
          'Update Nilai'
        ),
    };

    final subtitleParts = <String>[formatShortDate(entry.date)];
    if (walletName != null) {
      subtitleParts.add(entry.kind == InvestmentEntryKind.withdraw ? 'ke $walletName' : 'dari $walletName');
    }
    final change = after - before;
    final pct = before <= 0 ? 0.0 : change / before * 100;

    Widget trailing;
    if (entry.kind == InvestmentEntryKind.valuation) {
      trailing = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(formatRupiah(after), style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(profitIcon(change), size: 13, color: profitColor(change)),
              const SizedBox(width: 3),
              Text(
                '${formatSignedRupiah(change)} (${formatPercent(pct)})',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: profitColor(change)),
              ),
            ],
          ),
        ],
      );
    } else {
      final isIn = entry.kind == InvestmentEntryKind.deposit;
      trailing = Text(
        '${isIn ? '+' : '-'}${formatRupiah(entry.amount)}',
        style: TextStyle(fontWeight: FontWeight.bold, color: isIn ? colorScheme.primary : const Color(0xFF6A1B9A)),
      );
    }

    return Dismissible(
      key: ValueKey(entry.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        color: Colors.red.shade400,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        onDelete();
        return false;
      },
      child: ListTile(
        onLongPress: onDelete,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(icon, color: color, size: 20),
        ),
        title: Text(title),
        subtitle: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitleParts.join(' · '), style: const TextStyle(fontSize: 12)),
            if (entry.note != null && entry.note!.isNotEmpty)
              Text(entry.note!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant)),
          ],
        ),
        trailing: trailing,
      ),
    );
  }
}

class _ValueChart extends StatelessWidget {
  final List<InvestmentPoint> points;
  final double profit;

  const _ValueChart({required this.points, required this.profit});

  @override
  Widget build(BuildContext context) {
    final color = profitColor(profit);
    final colorScheme = Theme.of(context).colorScheme;
    final spots = [for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].value)];
    final values = points.map((p) => p.value);
    final minY = values.reduce((a, b) => a < b ? a : b);
    final maxY = values.reduce((a, b) => a > b ? a : b);
    final pad = (maxY - minY) == 0 ? (maxY == 0 ? 1.0 : maxY * 0.1) : (maxY - minY) * 0.15;

    return LineChart(
      LineChartData(
        minY: (minY - pad).clamp(0, double.infinity).toDouble(),
        maxY: maxY + pad,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(color: colorScheme.outlineVariant.withValues(alpha: 0.5), strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (value, meta) {
                if (value == meta.min || value == meta.max) return const SizedBox.shrink();
                return Text(compactRupiah(value), style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant));
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => colorScheme.inverseSurface,
            getTooltipItems: (spots) => spots.map((s) {
              final p = points[s.x.toInt()];
              return LineTooltipItem(
                '${formatShortDate(p.date)}\n${formatRupiah(p.value)}',
                TextStyle(color: colorScheme.onInverseSurface, fontSize: 11, fontWeight: FontWeight.w600),
              );
            }).toList(),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            preventCurveOverShooting: true,
            color: color,
            barWidth: 2.5,
            dotData: FlDotData(show: points.length <= 12),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color.withValues(alpha: 0.25), color.withValues(alpha: 0.0)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

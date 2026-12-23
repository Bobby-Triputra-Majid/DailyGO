import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/category_model.dart';
import '../providers/finance_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/icon_catalog.dart';
import '../widgets/entry_list.dart';
import '../widgets/form_parts.dart';
import '../widgets/gradient_stat_card.dart';
import '../widgets/motion.dart';
import '../widgets/period_selector.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  PeriodType _periodType = PeriodType.month;
  DateTime _anchor = nowWib();
  TxType _type = TxType.income;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FinanceProvider>();
    final range = PeriodUtils.rangeFor(_periodType, _anchor);
    final flow = provider.cashFlow(range);
    double sum(List<(CategoryModel, double)> l) => l.fold(0.0, (s, e) => s + e.$2);
    final totalIncome = sum(flow.income);
    final totalExpense = sum(flow.expense);
    final slices = _type == TxType.income ? flow.income : flow.expense;
    final total = _type == TxType.income ? totalIncome : totalExpense;
    double share(double v) => total <= 0 ? 0 : (v / total).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(title: const Text('Laporan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          PeriodSelector(
            type: _periodType,
            range: range,
            onTypeChanged: (t) => setState(() => _periodType = t),
            onPrev: () => setState(() => _anchor = PeriodUtils.shift(_periodType, _anchor, -1)),
            onNext: () => setState(() => _anchor = PeriodUtils.shift(_periodType, _anchor, 1)),
            onToday: () => setState(() => _anchor = nowWib()),
          ),
          const SizedBox(height: 12),
          GradientStatCard(
            title: 'Masuk − Keluar',
            mainValue: totalIncome - totalExpense,
            stats: [
              StatItemData(icon: Icons.arrow_downward, label: 'Masuk', value: totalIncome, color: kStatIncomeColor),
              StatItemData(icon: Icons.arrow_upward, label: 'Keluar', value: totalExpense, color: kStatExpenseColor),
            ],
          ),
          const SizedBox(height: 12),
          FormCard(
            children: [
              _saldoRow('Saldo di awal', flow.opening),
              _saldoRow('Masuk − Keluar', totalIncome - totalExpense, change: true),
              if (flow.debts != 0) _saldoRow('Utang & piutang', flow.debts, change: true),
              if (flow.others != 0) _saldoRow('Titipan & investasi', flow.others, change: true),
              _saldoRow('Saldo di akhir', flow.opening + totalIncome - totalExpense + flow.debts + flow.others),
            ],
          ),
          PillToggle<TxType>(
            options: const {TxType.income: 'Masuk', TxType.expense: 'Keluar'},
            value: _type,
            onChanged: (v) => setState(() => _type = v),
          ),
          const SizedBox(height: 14),
          SmoothSwap(
            id: (range.start, _periodType, _type),
            child: slices.isEmpty
                ? const EmptyNote('Belum ada data', icon: Icons.pie_chart_outline)
                : EntryCard(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: SplitBar(
                            parts: [for (final e in slices) (share(e.$2), Color(e.$1.colorValue))],
                          ),
                        ),
                      ),
                      for (final (i, e) in slices.indexed)
                        StaggerIn(
                          index: i,
                          child: ShareRow(
                            icon: iconFromCodePoint(e.$1.iconCodePoint),
                            color: Color(e.$1.colorValue),
                            label: e.$1.name,
                            amount: formatRupiah(e.$2),
                            share: share(e.$2),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// [change] marks what was added to or taken from the Saldo.
  Widget _saldoRow(String label, double value, {bool change = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            AnimatedAmount(
              value,
              format: (v) => '${v < 0 ? '-' : (change && v > 0 ? '+' : '')}${formatRupiah(v.abs())}',
              style: TextStyle(
                fontSize: 15,
                color: !change || value == 0 ? null : (value > 0 ? Colors.green.shade700 : Colors.red.shade700),
              ),
            ),
          ],
        ),
      );
}

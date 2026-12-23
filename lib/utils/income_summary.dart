import 'package:flutter/material.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/investment_model.dart';
import '../providers/finance_provider.dart';
import '../providers/investment_provider.dart';
import 'date_period.dart';
import 'grouping.dart';
import 'icon_catalog.dart';

/// One source line of [IncomeSummary] (Gaji, Grab bersih, ...).
class IncomeLine {
  final String label;
  final IconData icon;
  final Color color;
  final double amount;

  /// Shown under the label — e.g. that investment gains may not be
  /// cashed out yet.
  final String? hint;

  const IncomeLine({required this.label, required this.icon, required this.color, required this.amount, this.hint});
}

/// What the user actually *earned* in a period, by source — unlike
/// Beranda's Pemasukan, which is every income row. Left out on purpose:
/// titipan, transfers, investment moves (all isTransfer), utang received
/// (borrowed, not earned) and piutang repaid (own money coming back).
class IncomeSummary {
  final List<IncomeLine> lines;

  const IncomeSummary(this.lines);

  double get total => lines.fold(0.0, (s, l) => s + l.amount);

  static const Color grabColor = Color(0xFF1565C0);
  static const Color investColor = Color(0xFF283593);

  /// Income categories that are never "earned" — on top of every
  /// isTransfer row, which is skipped already.
  static const Set<String> _notEarned = {'piutang_lunas', 'utang_masuk'};

  /// Income categories the user can switch on/off in "Atur Sumber" —
  /// Grab/Tip are covered by the Grab line, and system/not-earned ones
  /// never count anyway.
  static List<CategoryModel> selectableCategories(FinanceProvider finance) => finance
      .categoriesOfType(TxType.income)
      .where((c) => c.id != 'grab' && c.id != 'tip' && !_notEarned.contains(c.id) && !kSystemCategoryIds.contains(c.id))
      .toList();

  static IncomeSummary compute(PeriodRange range, FinanceProvider finance, InvestmentProvider investments) {
    final txs = finance.transactionsInRange(range);
    final excluded = finance.penghasilanExcluded;

    // Grab bersih — same formula as the Grab tab's Pendapatan Bersih with
    // its running costs subtracted: Ongkos + Tip − potongan Grab − Parkir −
    // BBM − Makan − Servis.
    var grabNet = 0.0;
    var hasGrab = false;
    final byCategory = <String, double>{};
    for (final t in txs) {
      final isTripGrab = t.groupLabel == 'Trip Grab';
      if (isTripGrab && (t.categoryId == 'grab' || t.categoryId == 'tip')) {
        grabNet += t.amount;
        hasGrab = true;
      } else if ((isTripGrab && (t.categoryId == 'biaya_admin' || t.categoryId == 'parkir')) || isGrabRunningCost(t)) {
        grabNet -= t.amount;
        hasGrab = true;
      } else if (t.type == TxType.income && !_notEarned.contains(t.categoryId) && !excluded.contains(t.categoryId)) {
        byCategory[t.categoryId] = (byCategory[t.categoryId] ?? 0) + t.amount;
      }
    }

    final lines = <IncomeLine>[];
    if (hasGrab && !excluded.contains(FinanceProvider.penghasilanGrabId)) {
      lines.add(IncomeLine(label: 'Grab (bersih)', icon: Icons.local_taxi, color: grabColor, amount: grabNet));
    }
    for (final entry in byCategory.entries) {
      final cat = finance.categoryById(entry.key);
      lines.add(IncomeLine(
        label: cat?.name ?? 'Lainnya',
        icon: cat == null ? Icons.attach_money : iconFromCodePoint(cat.iconCodePoint),
        color: cat == null ? Colors.blueGrey : Color(cat.colorValue),
        amount: entry.value,
      ));
    }

    // Untung investasi — how much "Update Nilai" moved each investment
    // within the period (can be negative in a losing month).
    var invGain = 0.0;
    var hasValuation = false;
    for (final inv in investments.investments) {
      final sorted = inv.sortedEntries;
      final history = inv.valueHistory;
      for (var i = 0; i < sorted.length; i++) {
        final e = sorted[i];
        if (!range.contains(e.date)) continue;
        if (e.kind == InvestmentEntryKind.valuation) {
          invGain += history[i].value - (i == 0 ? 0.0 : history[i - 1].value);
          hasValuation = true;
        }
      }
    }
    if (hasValuation && !excluded.contains(FinanceProvider.penghasilanInvestasiId)) {
      lines.add(IncomeLine(
        label: 'Untung Investasi',
        icon: Icons.candlestick_chart,
        color: investColor,
        amount: invGain,
        hint: 'Belum dicairkan',
      ));
    }

    lines.sort((a, b) => b.amount.compareTo(a.amount));
    return IncomeSummary(lines);
  }
}

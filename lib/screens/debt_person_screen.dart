import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/debt_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../widgets/debt_tile.dart';
import '../widgets/entry_list.dart';
import '../widgets/form_parts.dart';
import '../widgets/gradient_stat_card.dart';
import '../widgets/motion.dart';
import 'debt_entry_screen.dart';
import 'debt_payment_screen.dart';

/// All debt records for one person, grouped together instead of showing
/// as separate bubbles in the Transaksi tab.
class DebtPersonScreen extends StatefulWidget {
  final String personName;

  const DebtPersonScreen({super.key, required this.personName});

  @override
  State<DebtPersonScreen> createState() => _DebtPersonScreenState();
}

class _DebtPersonScreenState extends State<DebtPersonScreen> {
  /// Whether the settled ones are shown. Until tapped they're folded away,
  /// unless there's nothing else on the page.
  bool? _showPaid;

  @override
  Widget build(BuildContext context) {
    final personName = widget.personName;
    final assetProvider = context.watch<AssetProvider>();
    final financeProvider = context.read<FinanceProvider>();
    final entries = assetProvider.debtsForPerson(personName);
    final unpaid = entries.where((d) => !d.isPaid).toList();
    final paid = entries.where((d) => d.isPaid).toList();
    final showPaid = _showPaid ?? unpaid.isEmpty;
    Widget card(List<DebtModel> debts) => EntryCard(
          children: [
            for (final d in debts)
              DebtTile(debt: d, onTap: () => showDebtActions(context, assetProvider, financeProvider, d)),
          ],
        );

    final receivable = entries
        .where((d) => !d.isPaid && d.direction == DebtDirection.theyOweMe)
        .fold(0.0, (s, d) => s + d.remaining);
    final payable = entries
        .where((d) => !d.isPaid && d.direction == DebtDirection.iOweThem)
        .fold(0.0, (s, d) => s + d.remaining);

    return Scaffold(
      appBar: AppBar(title: Text(personName)),
      floatingActionButton: PressScale(
        child: FloatingActionButton(
          heroTag: 'fab_debt_person',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => DebtEntryScreen(initialName: personName)),
          ),
          child: const Icon(Icons.add),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          if (receivable == 0 && payable == 0)
            const EmptyNote('Semua sudah lunas', icon: Icons.check)
          else if (receivable > 0 && payable > 0)
            GradientStatCard(
              title: 'Selisih',
              mainValue: receivable - payable,
              stats: [
                StatItemData(icon: Icons.call_received, label: 'Piutang', value: receivable, color: kStatIncomeColor),
                StatItemData(icon: Icons.call_made, label: 'Utang', value: payable, color: kStatExpenseColor),
              ],
            )
          else
            GradientStatCard(
              title: receivable > 0 ? 'Sisa Piutang' : 'Sisa Utang',
              mainValue: receivable + payable,
            ),
          if (unpaid.isNotEmpty) ...[
            const SizedBox(height: 12),
            PressScale(
              child: FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => DebtPaymentScreen(personName: personName)),
                ),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.payments_outlined, size: 20),
                label: const Text('Bayar'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (unpaid.isNotEmpty) card(unpaid),
          if (paid.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _showPaid = !showPaid),
              child: SectionTitle(
                'Lunas (${paid.length})',
                action: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: AnimatedRotation(
                    turns: showPaid ? 0.5 : 0,
                    duration: kMotion,
                    curve: kMotionCurve,
                    child: const Icon(Icons.expand_more),
                  ),
                ),
              ),
            ),
            Reveal(open: showPaid, child: () => card(paid)),
          ],
        ],
      ),
    );
  }
}

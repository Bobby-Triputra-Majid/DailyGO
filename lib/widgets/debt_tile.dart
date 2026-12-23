import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/category_model.dart';
import '../models/debt_model.dart';
import '../models/wallet_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/wallet_provider.dart';
import '../screens/debt_entry_screen.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/entry_list.dart';
import '../widgets/form_parts.dart';
import '../widgets/wallet_dropdown.dart';

/// The note, or without one which day it's from.
String debtTitle(DebtModel? debt) {
  if (debt == null) return 'Utang';
  final note = debt.note;
  if (note != null && note.isNotEmpty) return note;
  return '${debt.direction == DebtDirection.theyOweMe ? 'Piutang' : 'Utang'} ${formatShortDate(debt.date)}';
}

/// One row for a single debt record (used in the per-person detail list).
class DebtTile extends StatelessWidget {
  final DebtModel debt;
  final VoidCallback onTap;

  const DebtTile({super.key, required this.debt, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isReceivable = debt.direction == DebtDirection.theyOweMe;
    final color = isReceivable ? Colors.green.shade700 : Colors.red.shade700;
    final hasPartialPayment = debt.paidAmount > 0 && !debt.isPaid;

    // Without a note the date is the title, so it isn't repeated below.
    final hasNote = debt.note != null && debt.note!.isNotEmpty;
    final subtitle = [
      if (hasNote) formatShortDate(debt.date),
      if (debt.isPaid)
        'Lunas'
      else if (hasPartialPayment)
        'Dibayar ${formatRupiah(debt.paidAmount)} dari ${formatRupiah(debt.amount)}'
      else if (!hasNote)
        'Belum dibayar',
      if (debt.additions.isNotEmpty) '${debt.additions.length}x tambah utang',
    ].join(' · ');

    final settled = colorScheme.onSurfaceVariant;
    return EntryRow(
      onTap: onTap,
      icon: debt.isPaid ? Icons.check : (isReceivable ? Icons.call_received : Icons.call_made),
      color: debt.isPaid ? settled : color,
      title: debtTitle(debt),
      subtitle: subtitle,
      trailing: Text(
        formatRupiah(debt.isPaid ? debt.amount : debt.remaining),
        style: TextStyle(
          fontSize: 15,
          color: debt.isPaid ? settled : color,
          decoration: debt.isPaid ? TextDecoration.lineThrough : null,
        ),
      ),
    );
  }
}

/// Bottom sheet with actions for one debt record: pay it off (fully or
/// in part), edit it, or delete it.
void showDebtActions(BuildContext context, AssetProvider assetProvider, FinanceProvider financeProvider, DebtModel debt) {
  showModalBottomSheet(
    context: context,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(debt.personName),
                subtitle: Text(
                  debt.paidAmount > 0 && !debt.isPaid
                      ? 'Sisa ${formatRupiah(debt.remaining)} dari ${formatRupiah(debt.amount)}'
                      : formatRupiah(debt.amount),
                ),
              ),
              if (!debt.isPaid) ...[
                if (debt.direction == DebtDirection.iOweThem)
                  ListTile(
                    leading: const Icon(Icons.add_circle_outline),
                    title: const Text('Tambah Utang'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showAddToDebtDialog(context, assetProvider, financeProvider, debt);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: const Text('Tandai Lunas'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showMarkPaidDialog(context, assetProvider, financeProvider, debt);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.payments_outlined),
                  title: const Text('Bayar Sebagian'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showPartialPaymentDialog(context, assetProvider, financeProvider, debt);
                  },
                ),
              ],
              if (debt.additions.isNotEmpty)
                ExpansionTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text('Riwayat tambah utang (${debt.additions.length})'),
                  children: [
                    for (final a in debt.additions.reversed)
                      ListTile(
                        dense: true,
                        title: Text(a.note ?? 'Tambah utang'),
                        subtitle: Text('${formatShortDate(a.date)}${a.transactionId == null ? ' • tidak masuk dompet' : (assetProvider.purchaseOf(a.transactionId) != null ? ' • belanja' : '')}'),
                        trailing: Text('+${formatRupiah(a.amount)}'),
                      ),
                  ],
                ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => DebtEntryScreen(existing: debt)));
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Hapus', style: TextStyle(color: Colors.red)),
                onTap: () {
                  assetProvider.deleteDebt(debt.id, financeProvider);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Asks which dompet the full remaining amount lands in (or comes out
/// of, for a utang) before settling the debt.
void _showMarkPaidDialog(BuildContext context, AssetProvider assetProvider, FinanceProvider financeProvider, DebtModel debt) {
  final wallets = context.read<WalletProvider>().wallets;
  var walletId = wallets.isNotEmpty ? wallets.first.id : kWalletCash;
  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        return AlertDialog(
          title: const Text('Tandai Lunas'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Jumlah: ${formatRupiah(debt.remaining)}'),
              const SizedBox(height: 14),
              WalletDropdown(wallets: wallets, value: walletId, onChanged: (v) => setState(() => walletId = v)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                assetProvider.markDebtPaid(debt, financeProvider, walletId: walletId);
                Navigator.pop(ctx);
              },
              child: const Text('Tandai Lunas'),
            ),
          ],
        );
      },
    ),
  );
}

/// Asks how much is being paid now (e.g. owed Rp100.000, pays Rp70.000) —
/// capped at what's still owed; paying the full remaining amount here
/// settles the debt exactly like "Tandai Lunas" would. Also asks which
/// dompet the money moves through, same as "Tandai Lunas".
void _showPartialPaymentDialog(BuildContext context, AssetProvider assetProvider, FinanceProvider financeProvider, DebtModel debt) {
  final ctrl = TextEditingController();
  final wallets = context.read<WalletProvider>().wallets;
  var walletId = wallets.isNotEmpty ? wallets.first.id : kWalletCash;
  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final entered = parseFormattedAmount(ctrl.text);
        final tooMuch = entered > debt.remaining;
        return AlertDialog(
          title: const Text('Bayar Sebagian'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sisa utang: ${formatRupiah(debt.remaining)}'),
              const SizedBox(height: 12),
              AmountField(controller: ctrl, label: 'Jumlah bayar', onChanged: (_) => setState(() {})),
              const SizedBox(height: 14),
              WalletDropdown(wallets: wallets, value: walletId, onChanged: (v) => setState(() => walletId = v)),
              if (tooMuch)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Melebihi sisa utang', style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12)),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: (entered <= 0 || tooMuch)
                  ? null
                  : () {
                      assetProvider.payDebt(debt, entered, financeProvider, walletId: walletId);
                      Navigator.pop(ctx);
                    },
              child: const Text('Bayar'),
            ),
          ],
        );
      },
    ),
  );
}

/// Asks how much to add onto an existing utang and which dompet the money
/// lands in — or, for a credit purchase (e.g. Spaylater), which category
/// was bought.
void _showAddToDebtDialog(BuildContext context, AssetProvider assetProvider, FinanceProvider financeProvider, DebtModel debt) {
  final wallets = context.read<WalletProvider>().wallets;
  var walletId = wallets.any((w) => w.id == debt.walletId)
      ? debt.walletId!
      : (wallets.isNotEmpty ? wallets.first.id : kWalletCash);
  final lastCategory = assetProvider.lastPurchaseCategory(debt.personName);
  var buying = lastCategory != null;
  var category = lastCategory == null ? null : financeProvider.categoryById(lastCategory);
  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final entered = parseFormattedAmount(amountCtrl.text);
        return AlertDialog(
          scrollable: true,
          title: const Text('Tambah Utang'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sisa utang: ${formatRupiah(debt.remaining)}'),
              const SizedBox(height: 12),
              AmountField(controller: amountCtrl, label: 'Jumlah tambahan', onChanged: (_) => setState(() {})),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Catatan'),
              ),
              const SizedBox(height: 4),
              const SizedBox(height: 8),
              PillToggle<bool>(
                options: const {false: 'Pinjam Uang', true: 'Beli Barang'},
                value: buying,
                onChanged: (v) => setState(() => buying = v),
              ),
              if (buying)
                CategoryRow(
                  category: category,
                  type: TxType.expense,
                  onCredit: true,
                  onChanged: (c) => setState(() => category = c),
                )
              else ...[
                const SizedBox(height: 12),
                WalletDropdown(
                  wallets: wallets,
                  value: walletId,
                  label: 'Masuk ke dompet',
                  onChanged: (v) => setState(() => walletId = v),
                ),
              ],
              if (entered > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'Total utang: ${formatRupiah(debt.remaining + entered)}',
                    style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: entered <= 0 || (buying && category == null)
                  ? null
                  : () {
                      assetProvider.addToDebt(
                        debt,
                        entered,
                        financeProvider,
                        walletId: buying ? null : walletId,
                        purchaseCategoryId: buying ? category!.id : null,
                        note: noteCtrl.text,
                      );
                      Navigator.pop(ctx);
                    },
              child: const Text('Tambah'),
            ),
          ],
        );
      },
    ),
  );
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/titipan_model.dart';
import '../providers/finance_provider.dart';
import '../providers/titipan_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/gradient_stat_card.dart';
import '../widgets/wallet_dropdown.dart';

const Color _titipanColor = Color(0xFF546E7A);

/// The "Titipan" part of the Utang tab: money held for someone else until
/// it's passed on. Pending ones on top with a "Sudah di-TF" button; fully
/// passed-on ones collapse into a history list below.
class TitipanView extends StatefulWidget {
  final String query;
  const TitipanView({super.key, this.query = ''});

  @override
  State<TitipanView> createState() => _TitipanViewState();
}

class _TitipanViewState extends State<TitipanView> {
  bool _showDone = false;

  bool _matches(TitipanModel t) => widget.query.isEmpty || t.personName.toLowerCase().contains(widget.query);

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TitipanProvider>();
    final colorScheme = Theme.of(context).colorScheme;
    final pending = provider.pending.where(_matches).toList();
    final done = provider.done.where(_matches).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GradientStatCard(
          title: 'Titipan Belum Diteruskan',
          mainValue: provider.totalPending,
          subtitle: provider.pending.isEmpty
              ? ''
              : '${provider.pending.length} titipan',
          stats: const [],
        ),
        const SizedBox(height: 20),
        if (pending.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                widget.query.isNotEmpty ? 'Tidak ada nama yang cocok' : 'Belum ada titipan',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else
          Card(child: Column(children: pending.map((t) => _TitipanTile(titipan: t)).toList())),
        if (done.isNotEmpty) ...[
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _showDone = !_showDone),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Row(
                children: [
                  Text('Sudah Diteruskan (${done.length})', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  Icon(_showDone ? Icons.expand_less : Icons.expand_more, color: colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          if (_showDone) Card(child: Column(children: done.map((t) => _TitipanTile(titipan: t)).toList())),
        ],
      ],
    );
  }
}

class _TitipanTile extends StatelessWidget {
  final TitipanModel titipan;
  const _TitipanTile({required this.titipan});

  @override
  Widget build(BuildContext context) {
    final t = titipan;
    final colorScheme = Theme.of(context).colorScheme;
    final walletName = context.read<WalletProvider>().byId(t.walletId)?.name ?? '-';
    final partial = !t.isDone && t.forwarded > 0;
    final subtitle = t.isDone
        ? 'Diteruskan ${formatShortDate(t.doneDate ?? t.date)} · ${formatRupiah(t.amount)}'
        : '${formatShortDate(t.date)} · masuk ke $walletName${partial ? ' · sisa dari ${formatRupiah(t.amount)}' : ''}';

    return ListTile(
      onTap: () => _showDetail(context, t),
      leading: CircleAvatar(
        backgroundColor: (t.isDone ? colorScheme.outline : _titipanColor).withValues(alpha: 0.15),
        child: Icon(t.isDone ? Icons.task_alt : Icons.move_to_inbox, color: t.isDone ? colorScheme.outline : _titipanColor, size: 20),
      ),
      title: Text(t.personName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
      trailing: t.isDone
          ? Icon(Icons.check_circle, color: kStatIncomeColor.withValues(alpha: 0.8))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(formatRupiah(t.remaining), style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: () => showForwardSheet(context, t),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 34),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Sudah di-TF'),
                ),
              ],
            ),
    );
  }
}

/// "Sudah di-TF": how much was passed on (default: all that's left) and
/// from which dompet (default: the one it came into).
Future<void> showForwardSheet(BuildContext context, TitipanModel t) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _ForwardSheet(titipan: t),
  );
}

class _ForwardSheet extends StatefulWidget {
  final TitipanModel titipan;
  const _ForwardSheet({required this.titipan});

  @override
  State<_ForwardSheet> createState() => _ForwardSheetState();
}

class _ForwardSheetState extends State<_ForwardSheet> {
  late final _amountCtrl = TextEditingController(text: formatPlainThousands(widget.titipan.remaining));
  late String _walletId = widget.titipan.walletId;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.titipan;
    final walletProvider = context.watch<WalletProvider>();
    final wallets = walletProvider.wallets;
    final amount = parseFormattedAmount(_amountCtrl.text);
    final rest = (t.remaining - amount).clamp(0.0, t.remaining);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Teruskan titipan ${t.personName}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Sisa: ${formatRupiah(t.remaining)}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 16),
          AmountField(controller: _amountCtrl, label: 'Jumlah', onChanged: (_) => setState(() {})),
          if (amount > 0 && amount < t.remaining)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Sisa ${formatRupiah(rest)}',
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 16),
          WalletDropdown(
            wallets: wallets,
            value: _walletId,
            onChanged: (v) => setState(() => _walletId = v),
            label: 'Dari dompet',
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              'Saldo: ${formatRupiah(walletProvider.balanceFor(_walletId))}',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: amount <= 0
                ? null
                : () async {
                    if (amount > t.remaining) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Maksimal ${formatRupiah(t.remaining)}')),
                      );
                      return;
                    }
                    await context.read<TitipanProvider>().forward(
                          t,
                          amount: amount,
                          walletId: _walletId,
                          date: nowWib(),
                          finance: context.read<FinanceProvider>(),
                        );
                    if (context.mounted) Navigator.pop(context);
                  },
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            icon: const Icon(Icons.task_alt),
            label: Text(amount >= t.remaining ? 'Teruskan' : 'Simpan Sebagian'),
          ),
        ],
      ),
    );
  }
}

void _showDetail(BuildContext context, TitipanModel t) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => Consumer2<TitipanProvider, WalletProvider>(
      builder: (ctx, provider, wallets, _) {
        final colorScheme = Theme.of(ctx).colorScheme;
        String wName(String id) => wallets.byId(id)?.name ?? '-';
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: _titipanColor.withValues(alpha: 0.15),
                      child: const Icon(Icons.move_to_inbox, color: _titipanColor),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Titipan ${t.personName}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                          Text(
                            t.isDone ? 'Sudah diteruskan semua' : 'Sisa ${formatRupiah(t.remaining)}',
                            style: TextStyle(color: t.isDone ? kStatIncomeColor : colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.call_received, color: kStatIncomeColor),
                  title: Text('Masuk ${formatRupiah(t.amount)}'),
                  subtitle: Text('${formatShortDate(t.date)} · ke ${wName(t.walletId)}${t.note == null ? '' : ' · ${t.note}'}'),
                ),
                ...t.forwards.map((f) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: const Icon(Icons.call_made, color: kStatExpenseColor),
                      title: Text('Di-TF ${formatRupiah(f.amount)}'),
                      subtitle: Text('${formatShortDate(f.date)} · dari ${wName(f.walletId)}'),
                      trailing: IconButton(
                        tooltip: 'Batalkan',
                        icon: const Icon(Icons.undo),
                        onPressed: () => provider.undoForward(t, f, ctx.read<FinanceProvider>()),
                      ),
                    )),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _confirmDelete(ctx, t),
                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                        label: const Text('Hapus', style: TextStyle(color: Colors.red)),
                      ),
                    ),
                    if (!t.isDone) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            showForwardSheet(context, t);
                          },
                          icon: const Icon(Icons.task_alt),
                          label: const Text('Sudah di-TF'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _confirmDelete(BuildContext sheetContext, TitipanModel t) async {
  final ok = await showDialog<bool>(
    context: sheetContext,
    builder: (ctx) => AlertDialog(
      title: const Text('Hapus Titipan'),
      content: Text('Hapus titipan ${t.personName}? Saldo dompet akan dikembalikan.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus', style: TextStyle(color: Colors.red))),
      ],
    ),
  );
  if (ok != true || !sheetContext.mounted) return;
  final finance = sheetContext.read<FinanceProvider>();
  final provider = sheetContext.read<TitipanProvider>();
  Navigator.pop(sheetContext);
  await provider.delete(t, finance);
}

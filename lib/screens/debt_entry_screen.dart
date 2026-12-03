import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/debt_model.dart';
import '../models/wallet_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/wallet_dropdown.dart';

class DebtEntryScreen extends StatefulWidget {
  final String? initialName;
  final DebtModel? existing;

  /// Which side is pre-selected for a brand-new record (ignored when
  /// [existing] is set) — e.g. the Utang tab's FAB passes [iOweThem] so
  /// adding from there doesn't default to Piutang first.
  final DebtDirection initialDirection;

  const DebtEntryScreen({super.key, this.initialName, this.existing, this.initialDirection = DebtDirection.iOweThem});

  @override
  State<DebtEntryScreen> createState() => _DebtEntryScreenState();
}

class _DebtEntryScreenState extends State<DebtEntryScreen> {
  late final _nameCtrl = TextEditingController(text: widget.existing?.personName ?? widget.initialName ?? '');
  late final _amountCtrl = TextEditingController(
    text: widget.existing != null ? formatPlainThousands(widget.existing!.amount) : '',
  );
  late final _noteCtrl = TextEditingController(text: widget.existing?.note ?? '');
  late DebtDirection _direction = widget.existing?.direction ?? widget.initialDirection;
  late DateTime _date = widget.existing?.date ?? nowWib();
  late String _walletId = widget.existing?.walletId ?? kWalletCash;

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final amount = parseFormattedAmount(_amountCtrl.text);
    final canSave = _nameCtrl.text.trim().isNotEmpty && amount > 0;
    final knownNames =
        (!_isEdit && widget.initialName == null) ? context.watch<AssetProvider>().knownPersonNames : const <String>[];

    final title = _isEdit ? 'Edit Utang/Piutang' : (_direction == DebtDirection.theyOweMe ? 'Tambah Piutang' : 'Tambah Utang');

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: _isEdit
            ? [
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _confirmDelete,
                ),
              ]
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<DebtDirection>(
            segments: const [
              ButtonSegment(value: DebtDirection.iOweThem, label: Text('Utang')),
              ButtonSegment(value: DebtDirection.theyOweMe, label: Text('Piutang')),
            ],
            selected: {_direction},
            onSelectionChanged: (s) => setState(() => _direction = s.first),
          ),
          const SizedBox(height: 6),
          Text(
            _direction == DebtDirection.theyOweMe ? 'Piutang: orang lain berutang ke Anda' : 'Utang: Anda berutang ke orang lain',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Nama Orang'),
            onChanged: (_) => setState(() {}),
          ),
          if (knownNames.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Atau pilih yang sudah ada:', style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12.5)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: knownNames
                  .map((name) => ActionChip(
                        label: Text(name),
                        onPressed: () => setState(() => _nameCtrl.text = name),
                      ))
                  .toList(),
            ),
          ],
          const SizedBox(height: 20),
          AmountField(controller: _amountCtrl, label: 'Jumlah', onChanged: (_) => setState(() {})),
          if (_isEdit)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                widget.existing!.originTransactionId != null
                    ? 'Kalau jumlah diubah, Anda akan ditanya: koreksi salah ketik (saldo dompet ikut disesuaikan) atau hanya ubah catatan.'
                    : 'Catatan lama tanpa dompet — mengubah jumlah tidak mengubah saldo dompet.',
                style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
              ),
            ),
          // An old debt recorded before dompet tracking has no wallet
          // transaction to move, so picking a dompet here would do nothing.
          if (!_isEdit || widget.existing!.originTransactionId != null) ...[
            const SizedBox(height: 20),
            WalletDropdown(
              wallets: context.watch<WalletProvider>().wallets,
              value: _walletId,
              label: _direction == DebtDirection.theyOweMe ? 'Diambil dari dompet' : 'Masuk ke dompet',
              onChanged: (v) => setState(() => _walletId = v),
            ),
          ],
          const SizedBox(height: 20),
          InkWell(
            onTap: _pickDate,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  Icon(Icons.calendar_today, size: 16, color: colorScheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Text(formatShortDate(_date)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(labelText: 'Catatan'),
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: canSave ? _save : null,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: nowWib().add(const Duration(days: 1)),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day, _date.hour, _date.minute));
    }
  }

  Future<void> _save() async {
    final provider = context.read<AssetProvider>();
    final financeProvider = context.read<FinanceProvider>();
    if (_isEdit) {
      final debt = widget.existing!;
      final newAmount = parseFormattedAmount(_amountCtrl.text);
      final amountDelta = newAmount - debt.amount;
      // Only a debt with a wallet row can have its dompet corrected.
      var syncWallet = false;
      if (amountDelta != 0 && debt.originTransactionId != null) {
        final choice = await _askAmountChangeKind(debt.amount, newAmount);
        if (choice == null) return; // dialog dismissed — don't save
        syncWallet = choice;
      }
      debt.personName = _nameCtrl.text.trim();
      debt.amount = parseFormattedAmount(_amountCtrl.text);
      debt.direction = _direction;
      debt.date = _date;
      debt.note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
      debt.walletId = _walletId;
      await provider.updateDebt(debt, financeProvider, walletAmountDelta: syncWallet ? amountDelta : 0);
    } else {
      await provider.addDebt(
        personName: _nameCtrl.text.trim(),
        amount: parseFormattedAmount(_amountCtrl.text),
        direction: _direction,
        date: _date,
        walletId: _walletId,
        financeProvider: financeProvider,
        note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      );
    }
    if (mounted) Navigator.pop(context);
  }

  /// Asks what an amount edit means: true = the original amount was a
  /// typo, so the dompet should follow the correction; false = only the
  /// record changes (interest, an extra charge, ...), no money moved.
  /// Null when dismissed.
  Future<bool?> _askAmountChangeKind(double oldAmount, double newAmount) {
    final isReceivable = _direction == DebtDirection.theyOweMe;
    final diff = (newAmount - oldAmount).abs();
    // Piutang: lending less than recorded puts money back in the dompet.
    // Utang: borrowing less than recorded takes money out of it.
    final walletUp = isReceivable ? newAmount < oldAmount : newAmount > oldAmount;
    final walletEffect = 'Saldo dompet ${walletUp ? 'bertambah' : 'berkurang'} ${formatRupiah(diff)}';
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Jumlah diubah'),
        content: Text('Dari ${formatRupiah(oldAmount)} menjadi ${formatRupiah(newAmount)}. Ini karena apa?'),
        actions: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('Salah ketik — sesuaikan dompet\n($walletEffect)', textAlign: TextAlign.center),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Hanya ubah catatan\n(saldo dompet tetap)', textAlign: TextAlign.center),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ],
          ),
        ],
      ),
    );
  }

  void _confirmDelete() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Catatan'),
        content: const Text('Catatan utang/piutang ini akan dihapus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          TextButton(
            onPressed: () {
              context.read<AssetProvider>().deleteDebt(widget.existing!.id, context.read<FinanceProvider>());
              Navigator.pop(ctx);
              Navigator.pop(context);
            },
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}

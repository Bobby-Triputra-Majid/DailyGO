import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/titipan_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/icon_catalog.dart';
import '../widgets/amount_field.dart';
import '../widgets/category_picker_sheet.dart';

class AddTransactionScreen extends StatefulWidget {
  final TransactionModel? existing;

  /// Pre-select a type and category on a brand-new entry (ignored when
  /// [existing] is set) — e.g. opening straight into "Pengeluaran / BBM
  /// Grab" from the Grab tab instead of making the user pick it.
  final TxType? initialType;
  final String? initialCategoryId;

  /// Open a new entry with "Uang titipan" already on — used by the
  /// Titipan list's + button.
  final bool initialTitipan;

  const AddTransactionScreen({
    super.key,
    this.existing,
    this.initialType,
    this.initialCategoryId,
    this.initialTitipan = false,
  });

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  late TxType _type;
  late TextEditingController _amountCtrl;
  late TextEditingController _noteCtrl;
  late DateTime _date;
  CategoryModel? _category;
  bool _categoryLoaded = false;
  late String _walletId;

  /// Someone else's money just passing through ("nitip transfer") —
  /// booked as an isTransfer row so it moves the dompet but never counts
  /// as Pemasukan/Pengeluaran.
  late bool _isTitipan;
  late final bool _wasTitipan;
  /// The Autocomplete's own text controller for "Titipan dari siapa?".
  TextEditingController? _personCtrl;

  static bool _isTitipanTx(TransactionModel? t) =>
      t != null && t.isTransfer && (t.categoryId == kCatTitipanMasuk || t.categoryId == kCatTitipanKeluar);

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? widget.initialType ?? TxType.income;
    _amountCtrl = TextEditingController(text: e != null ? formatPlainThousands(e.amount) : '');
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    _date = e?.date ?? nowWib();
    _walletId = e?.walletId ?? kWalletCash;
    _isTitipan = _isTitipanTx(e) || (e == null && widget.initialTitipan);
    _wasTitipan = _isTitipanTx(e);
    if (e == null && widget.initialTitipan) _type = TxType.income;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<FinanceProvider>();
    if (!_categoryLoaded) {
      final presetId = widget.existing?.categoryId ?? widget.initialCategoryId;
      if (presetId != null && !_isTitipan) _category = provider.categoryById(presetId);
      _categoryLoaded = true;
    }
    final isEdit = widget.existing != null;
    // A utang/piutang payment keeps its type and category, or the debt it
    // pays off would no longer make sense.
    final isPayment = isEdit && context.read<AssetProvider>().debtForPayment(widget.existing!.id) != null;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Edit Transaksi' : 'Transaksi Baru'),
        actions: isEdit
            ? [
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _confirmDelete(context, provider),
                ),
              ]
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<TxType>(
            segments: const [
              ButtonSegment(value: TxType.income, label: Text('Pemasukan'), icon: Icon(Icons.arrow_downward)),
              ButtonSegment(value: TxType.expense, label: Text('Pengeluaran'), icon: Icon(Icons.arrow_upward)),
            ],
            selected: {_type},
            onSelectionChanged: isPayment ? null : (s) => setState(() {
              _type = s.first;
              _category = null;
              // A new titipan always starts as money coming in; passing
              // it on is done from the Titipan list ("Sudah di-TF").
              if (!isEdit && _type == TxType.expense) _isTitipan = false;
            }),
          ),
          const SizedBox(height: 20),
          AmountField(controller: _amountCtrl, label: 'Jumlah'),
          // Only for editing titipan rows recorded earlier.
          if (_wasTitipan) ...[
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: _isTitipan ? colorScheme.secondaryContainer : null,
              border: Border.all(color: _isTitipan ? Colors.transparent : colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(14),
            ),
            child: SwitchListTile(
              value: _isTitipan,
              onChanged: (v) => setState(() => _isTitipan = v),
              secondary: Icon(_type == TxType.income ? Icons.move_to_inbox : Icons.outbox),
              title: const Text('Titipan'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          ],
          if (_isTitipan && !isEdit) ...[
            const SizedBox(height: 16),
            Autocomplete<String>(
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                final names = context.read<TitipanProvider>().knownNames;
                return q.isEmpty ? names : names.where((n) => n.toLowerCase().contains(q));
              },
              fieldViewBuilder: (context, ctrl, focus, onSubmit) {
                _personCtrl = ctrl;
                return TextField(
                  controller: ctrl,
                  focusNode: focus,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama Penitip',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                );
              },
            ),
          ],
          if (!_isTitipan) ...[
          const SizedBox(height: 20),
          const Text('Kategori', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          InkWell(
            onTap: isPayment ? null : () async {
              final cat = await showCategoryPicker(context, _type);
              if (cat != null) setState(() => _category = cat);
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  if (_category != null) ...[
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: Color(_category!.colorValue).withOpacity(0.15),
                      child: Icon(iconFromCodePoint(_category!.iconCodePoint), size: 16, color: Color(_category!.colorValue)),
                    ),
                    const SizedBox(width: 10),
                    Text(_category!.name),
                  ] else
                    Text('Pilih kategori', style: TextStyle(color: colorScheme.onSurfaceVariant)),
                  const Spacer(),
                  Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          ],
          const SizedBox(height: 20),
          const Text('Dompet', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Consumer<WalletProvider>(
            builder: (context, walletProvider, _) {
              final wallets = walletProvider.wallets;
              if (!wallets.any((w) => w.id == _walletId) && wallets.isNotEmpty) {
                _walletId = wallets.first.id;
              }
              return DropdownButtonFormField<String>(
                value: _walletId,
                decoration: InputDecoration(
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                ),
                items: wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (v) => setState(() => _walletId = v ?? _walletId),
              );
            },
          ),
          const SizedBox(height: 20),
          const Text('Tanggal', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          InkWell(
            onTap: _pickDate,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  Text(formatShortDate(_date)),
                  const Spacer(),
                  Icon(Icons.calendar_today, size: 18, color: colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(labelText: 'Catatan'),
            maxLines: 2,
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: () => _submit(context, provider),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: Text(isEdit ? 'Simpan Perubahan' : 'Simpan Transaksi'),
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

  /// Set while saving, so a double tap can't record the same thing twice.
  bool _saving = false;

  Future<void> _submit(BuildContext context, FinanceProvider provider) async {
    if (_saving) return;
    _saving = true;
    try {
      await _save(context, provider);
    } finally {
      _saving = false;
    }
  }

  Future<void> _save(BuildContext context, FinanceProvider provider) async {
    final amount = parseFormattedAmount(_amountCtrl.text);
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Jumlah wajib diisi')));
      return;
    }
    final categoryId = _isTitipan
        ? (_type == TxType.income ? kCatTitipanMasuk : kCatTitipanKeluar)
        : _category?.id;
    if (categoryId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kategori wajib dipilih')));
      return;
    }

    if (widget.existing == null && _isTitipan) {
      final name = _personCtrl?.text.trim() ?? '';
      if (name.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nama penitip wajib diisi')));
        return;
      }
      final note = _noteCtrl.text.trim();
      await context.read<TitipanProvider>().add(
            personName: name,
            amount: amount,
            walletId: _walletId,
            date: _date,
            note: note.isEmpty ? null : note,
            finance: provider,
          );
      if (context.mounted) Navigator.pop(context);
      return;
    }

    if (widget.existing != null) {
      final tx = widget.existing!;
      final assets = context.read<AssetProvider>();
      final oldAmount = tx.amount;
      final debt = assets.debtForPayment(tx.id);
      if (debt != null && amount > debt.remaining + oldAmount) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Maksimal ${formatRupiah(debt.remaining + oldAmount)}')),
        );
        return;
      }
      tx.type = _type;
      tx.amount = amount;
      tx.categoryId = categoryId;
      if (_isTitipan) {
        tx.isTransfer = true;
      } else if (_wasTitipan) {
        // Switched from titipan back to an ordinary income/expense.
        tx.isTransfer = false;
      }
      tx.date = _date;
      tx.note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
      tx.walletId = _walletId;
      await assets.updateTransaction(tx, oldAmount, provider);
    } else {
      final tx = TransactionModel(
        id: provider.generateId(),
        type: _type,
        amount: amount,
        categoryId: categoryId,
        date: _date,
        note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        walletId: _walletId,
        isTransfer: _isTitipan,
      );
      await provider.addTransaction(tx);
    }
    if (context.mounted) Navigator.pop(context);
  }

  void _confirmDelete(BuildContext context, FinanceProvider provider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Transaksi'),
        content: const Text('Hapus transaksi ini?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          TextButton(
            onPressed: () async {
              await context.read<AssetProvider>().deleteTransaction(widget.existing!.id, provider);
              if (context.mounted) {
                Navigator.pop(ctx);
                Navigator.pop(context);
              }
            },
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/category_model.dart';
import '../models/debt_model.dart';
import '../models/wallet_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/form_parts.dart';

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

  /// Bought something on credit instead of borrowing money.
  bool _isPurchase = false;
  CategoryModel? _category;

  bool get _isEdit => widget.existing != null;

  /// Same choice as the last utang to this person.
  void _suggestFor(String name) {
    final id = context.read<AssetProvider>().lastPurchaseCategory(name);
    _isPurchase = id != null;
    if (id != null) _category = context.read<FinanceProvider>().categoryById(id);
  }

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      final purchase = context.read<AssetProvider>().purchaseOf(widget.existing!.originTransactionId);
      _isPurchase = purchase != null;
      if (purchase != null) _category = context.read<FinanceProvider>().categoryById(purchase.categoryId);
    } else if (widget.initialName != null) {
      _suggestFor(widget.initialName!);
    }
    for (final c in [_nameCtrl, _amountCtrl]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = parseFormattedAmount(_amountCtrl.text);
    final paid = widget.existing?.paidAmount ?? 0;
    final knownNames =
        (!_isEdit && widget.initialName == null) ? context.watch<AssetProvider>().knownPersonNames : const <String>[];
    final isPiutang = _direction == DebtDirection.theyOweMe;
    // An old debt recorded before dompet tracking has no wallet
    // transaction to move, so picking a dompet here would do nothing.
    final hasRow = !_isEdit || widget.existing!.originTransactionId != null;
    final buying = _isPurchase && !isPiutang && hasRow;
    final directionLocked = paid > 0 || (_isEdit && context.read<AssetProvider>().hasPurchase(widget.existing!));

    return FormPage(
      title: _isEdit ? 'Edit' : (isPiutang ? 'Piutang' : 'Utang'),
      date: _date,
      onDate: (d) => setState(() => _date = d),
      actions: [
        if (_isEdit)
          IconButton(tooltip: 'Hapus', icon: const Icon(Icons.delete_outline), onPressed: _confirmDelete),
      ],
      bar: SaveBar(
        problem: amount <= 0
            ? 'Isi jumlah'
            : amount < paid
                ? 'Minimal ${formatRupiah(paid)} (sudah dibayar)'
                : _nameCtrl.text.trim().isEmpty
                    ? 'Isi nama orang'
                    : (buying && _category == null ? 'Pilih kategori' : null),
        onSave: _save,
      ),
      children: [
        PillToggle<DebtDirection>(
          options: const {DebtDirection.iOweThem: 'Utang', DebtDirection.theyOweMe: 'Piutang'},
          value: _direction,
          // Payments already booked only make sense in the original direction.
          onChanged: directionLocked ? null : (v) => setState(() => _direction = v),
        ),
        Reveal(
          open: !isPiutang && hasRow,
          child: () => Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PillToggle<bool>(
              options: const {false: 'Pinjam Uang', true: 'Beli Barang'},
              value: _isPurchase,
              onChanged: (v) => setState(() => _isPurchase = v),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Lending takes money out of the dompet, borrowing brings it in.
        AmountHero(
          label: 'Jumlah',
          color: isPiutang || buying ? Colors.red : Colors.green,
          controller: _amountCtrl,
        ),
        FormCard(
          children: [
            FormTextField(
              label: 'Nama Orang',
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
            ),
            if (knownNames.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  for (final name in knownNames)
                    ActionChip(
                      label: Text(name),
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                      onPressed: () {
                        _nameCtrl.text = name;
                        setState(() => _suggestFor(name));
                      },
                    ),
                ],
              ),
            if (buying)
              CategoryRow(
                category: _category,
                type: TxType.expense,
                onCredit: true,
                onChanged: (c) => setState(() => _category = c),
              )
            else if (hasRow)
              WalletRow(
                label: isPiutang ? 'Dari dompet' : 'Masuk dompet',
                wallets: context.watch<WalletProvider>().wallets,
                value: _walletId,
                onChanged: (v) => setState(() => _walletId = v),
              ),
            FormTextField(controller: _noteCtrl),
          ],
        ),
      ],
    );
  }

  Future<void> _save() async {
    final provider = context.read<AssetProvider>();
    final financeProvider = context.read<FinanceProvider>();
    final purchaseCategoryId = _isPurchase && _direction == DebtDirection.iOweThem ? _category?.id : null;
    if (_isEdit) {
      final debt = widget.existing!;
      final newAmount = parseFormattedAmount(_amountCtrl.text);
      final amountDelta = newAmount - debt.amount;
      // Only a debt with a wallet row can have its dompet corrected.
      var syncWallet = false;
      if (amountDelta != 0 && debt.originTransactionId != null) {
        final choice = await _askAmountChangeKind(debt.amount, newAmount, purchaseCategoryId != null);
        if (choice == null) return; // dialog dismissed — don't save
        syncWallet = choice;
      }
      debt.personName = _nameCtrl.text.trim();
      debt.amount = parseFormattedAmount(_amountCtrl.text);
      debt.direction = _direction;
      debt.date = _date;
      debt.note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
      debt.walletId = _walletId;
      await provider.updateDebt(debt, financeProvider, walletAmountDelta: syncWallet ? amountDelta : 0, purchaseCategoryId: purchaseCategoryId);
    } else {
      await provider.addDebt(
        personName: _nameCtrl.text.trim(),
        amount: parseFormattedAmount(_amountCtrl.text),
        direction: _direction,
        date: _date,
        walletId: _walletId,
        financeProvider: financeProvider,
        note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        purchaseCategoryId: purchaseCategoryId,
      );
    }
    if (mounted) Navigator.pop(context);
  }

  /// Asks what an amount edit means: true = the original amount was a
  /// typo, so the dompet should follow the correction; false = only the
  /// record changes (interest, an extra charge, ...), no money moved.
  /// Null when dismissed.
  Future<bool?> _askAmountChangeKind(double oldAmount, double newAmount, bool buying) {
    final isReceivable = _direction == DebtDirection.theyOweMe;
    final diff = (newAmount - oldAmount).abs();
    // Piutang: lending less than recorded puts money back in the dompet.
    // Utang: borrowing less than recorded takes money out of it.
    final walletUp = isReceivable ? newAmount < oldAmount : newAmount > oldAmount;
    final walletEffect = 'Saldo dompet ${walletUp ? 'bertambah' : 'berkurang'} ${formatRupiah(diff)}';
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubah Jumlah'),
        content: Text('${formatRupiah(oldAmount)} → ${formatRupiah(newAmount)}'),
        actions: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  buying ? 'Harga belanja salah\n(Pengeluaran ikut berubah)' : 'Sesuaikan dompet\n($walletEffect)',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  'Ubah catatan saja\n(${buying ? 'Pengeluaran' : 'Saldo dompet'} tetap)',
                  textAlign: TextAlign.center,
                ),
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
        content: const Text('Hapus catatan ini? Saldo dompet akan disesuaikan.'),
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

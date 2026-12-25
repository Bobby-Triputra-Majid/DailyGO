import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../models/debt_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/titipan_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/form_parts.dart';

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

/// Someone's part of a bill the user paid.
class _Share {
  final String name;
  final amountCtrl = TextEditingController();

  /// What the form filled in; anything else was typed by the user.
  String filled = '';
  bool typed = false;

  _Share(this.name);

  double get amount => parseFormattedAmount(amountCtrl.text);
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
  /// Paid for others too: only the user's own part is an expense, the rest
  /// becomes piutang.
  bool _split = false;
  final _shares = <_Share>[];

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
    _amountCtrl.addListener(() => setState(_fillShares));
  }

  bool get _splitting => _split && _type == TxType.expense && widget.existing == null && !_isTitipan;

  double get _ownPart => parseFormattedAmount(_amountCtrl.text) - _shares.fold(0.0, (s, e) => s + e.amount);

  /// Spreads what's left evenly over the user and everyone whose part wasn't
  /// typed in. Rupiah that don't divide are the user's.
  void _fillShares() {
    final open = _shares.where((s) => !s.typed).toList();
    final left = parseFormattedAmount(_amountCtrl.text) -
        _shares.where((s) => s.typed).fold(0.0, (sum, s) => sum + s.amount);
    final each = left <= 0 ? 0.0 : (left / (open.length + 1)).floorToDouble();
    for (final s in open) {
      s.filled = each <= 0 ? '' : formatPlainThousands(each);
      s.amountCtrl.text = s.filled;
    }
  }

  void _addShare(String name) {
    if (_shares.any((s) => s.name.toLowerCase() == name.toLowerCase())) return;
    final share = _Share(name);
    share.amountCtrl.addListener(() {
      // Also called when only the cursor moves, or by [_fillShares].
      if (share.amountCtrl.text == share.filled) return;
      setState(() {
        share.typed = true;
        share.filled = share.amountCtrl.text;
        _fillShares();
      });
    });
    setState(() {
      _shares.add(share);
      _fillShares();
    });
  }

  void _removeShare(_Share share) {
    setState(() {
      _shares.remove(share);
      _fillShares();
    });
    // Its field is still on screen until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => share.amountCtrl.dispose());
  }

  Future<void> _askName() async {
    dropFocus(context);
    var typed = '';
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nama Orang'),
        content: TextField(
          key: const ValueKey('Nama Orang'),
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onChanged: (v) => typed = v,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(ctx, typed), child: const Text('Tambah')),
        ],
      ),
    );
    if (mounted && name != null && name.trim().isNotEmpty) _addShare(name.trim());
  }

  String? get _splitProblem {
    if (!_splitting) return null;
    if (_shares.isEmpty) return 'Pilih orangnya';
    for (final s in _shares) {
      if (s.amount <= 0) return 'Isi bagian ${s.name}';
    }
    return _ownPart <= 0 ? 'Bagian orang lain terlalu besar' : null;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    for (final s in _shares) {
      s.amountCtrl.dispose();
    }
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
    // Bought on credit: no dompet, and it can only be an expense.
    final isPurchase = isEdit && context.read<AssetProvider>().debtForPurchase(widget.existing!.id) != null;
    final wallets = context.watch<WalletProvider>().wallets;
    if (!isPurchase && !wallets.any((w) => w.id == _walletId) && wallets.isNotEmpty) _walletId = wallets.first.id;

    return FormPage(
      title: isEdit ? 'Edit' : 'Transaksi',
      date: _date,
      onDate: (d) => setState(() => _date = d),
      actions: [
        if (isEdit)
          IconButton(
            tooltip: 'Hapus',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(context, provider),
          ),
      ],
      bar: SaveBar(
        problem: parseFormattedAmount(_amountCtrl.text) <= 0
            ? 'Isi jumlah'
            : (!_isTitipan && _category == null ? 'Pilih kategori' : _splitProblem),
        onSave: () => _save(context, provider),
      ),
      children: [
        PillToggle<TxType>(
          options: const {TxType.income: 'Pemasukan', TxType.expense: 'Pengeluaran'},
          value: _type,
          onChanged: isPayment || isPurchase
              ? null
              : (type) {
                  if (type == _type) return;
                  setState(() {
                    _type = type;
                    _category = null;
                    // A new titipan always starts as money coming in; passing
                    // it on is done from the Titipan list ("Sudah di-TF").
                    if (!isEdit && _type == TxType.expense) _isTitipan = false;
                  });
                },
        ),
        const SizedBox(height: 12),
        AmountHero(
          label: 'Jumlah',
          color: _type == TxType.income ? Colors.green : Colors.red,
          controller: _amountCtrl,
        ),
        FormCard(
          children: [
            // Only for editing titipan rows recorded earlier.
            if (_wasTitipan)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _isTitipan,
                onChanged: (v) => setState(() => _isTitipan = v),
                title: const Text('Titipan', style: TextStyle(fontSize: 15)),
              ),
            if (_isTitipan && !isEdit)
              Autocomplete<String>(
                optionsBuilder: (v) {
                  final q = v.text.trim().toLowerCase();
                  final names = context.read<TitipanProvider>().knownNames;
                  return q.isEmpty ? names : names.where((n) => n.toLowerCase().contains(q));
                },
                fieldViewBuilder: (context, ctrl, focus, onSubmit) {
                  _personCtrl = ctrl;
                  return FormTextField(
                    label: 'Nama Penitip',
                    controller: ctrl,
                    focusNode: focus,
                    textCapitalization: TextCapitalization.words,
                  );
                },
              ),
            if (!_isTitipan)
              CategoryRow(
                category: _category,
                type: _type,
                onCredit: isPurchase,
                onChanged: isPayment ? null : (c) => setState(() => _category = c),
              ),
            if (!isPurchase)
              WalletRow(wallets: wallets, value: _walletId, onChanged: (v) => setState(() => _walletId = v)),
            FormTextField(controller: _noteCtrl),
          ],
        ),
        Reveal(
          open: !isEdit && !_isTitipan && _type == TxType.expense,
          child: _splitCard,
        ),
      ],
    );
  }

  Widget _splitCard() {
    final names = context.watch<AssetProvider>().borrowerNames;
    _Share? shareOf(String name) =>
        _shares.where((s) => s.name.toLowerCase() == name.toLowerCase()).firstOrNull;
    return FormCard(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _split,
          onChanged: (v) => setState(() => _split = v),
          title: const Text('Bagi dengan orang lain', style: TextStyle(fontSize: 15)),
        ),
        Reveal(
          open: _split,
          child: () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final name in [
                    ...names,
                    for (final s in _shares)
                      if (!names.any((n) => n.toLowerCase() == s.name.toLowerCase())) s.name,
                  ])
                    FilterChip(
                      label: Text(name),
                      selected: shareOf(name) != null,
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                      onSelected: (_) {
                        final share = shareOf(name);
                        share == null ? _addShare(name) : _removeShare(share);
                      },
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: const Text('Orang lain'),
                    visualDensity: VisualDensity.compact,
                    shape: const StadiumBorder(),
                    onPressed: _askName,
                  ),
                ],
              ),
              for (final s in _shares)
                MoneyRow(key: ObjectKey(s), label: 'Piutang ${s.name}', controller: s.amountCtrl),
              if (_shares.isNotEmpty && _ownPart > 0)
                FormHint('Pengeluaran saya ${formatRupiah(_ownPart)}'),
            ],
          ),
        ),
      ],
    );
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
      final boughtOn = assets.debtForPurchase(tx.id);
      if (boughtOn != null && amount < oldAmount - boughtOn.remaining) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Minimal ${formatRupiah(oldAmount - boughtOn.remaining)}, utangnya sudah dibayar')),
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
      final typedNote = _noteCtrl.text.trim();
      final splitLabel = 'bagi ${_shares.length + 1}';
      final note = _splitting ? (typedNote.isEmpty ? splitLabel : '$typedNote ($splitLabel)') : typedNote;
      final assets = context.read<AssetProvider>();
      final shares = _splitting ? [..._shares] : const <_Share>[];
      final tx = TransactionModel(
        id: provider.generateId(),
        type: _type,
        amount: _splitting ? _ownPart : amount,
        categoryId: categoryId,
        date: _date,
        note: note.isEmpty ? null : note,
        walletId: _walletId,
        isTransfer: _isTitipan,
      );
      await provider.addTransaction(tx);
      for (final s in shares) {
        await assets.addDebt(
          personName: s.name,
          amount: s.amount,
          direction: DebtDirection.theyOweMe,
          date: _date,
          walletId: _walletId,
          financeProvider: provider,
          note: typedNote.isEmpty ? _category?.name : typedNote,
        );
      }
    }
    if (context.mounted) Navigator.pop(context);
  }

  void _confirmDelete(BuildContext context, FinanceProvider provider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Transaksi'),
        content: Text(context.read<AssetProvider>().deleteQuestion(widget.existing!.id)),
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

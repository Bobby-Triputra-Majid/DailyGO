import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/investment_model.dart';
import '../models/wallet_model.dart';
import '../providers/finance_provider.dart';
import '../providers/investment_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/wallet_dropdown.dart';
import 'investment_screen.dart';

/// Keeps the current time-of-day on a picked date, so entries made on the
/// same day still sort in the order they were added.
DateTime _withNowTime(DateTime day) {
  final now = nowWib();
  return DateTime(day.year, day.month, day.day, now.hour, now.minute, now.second);
}

Widget _dateField(BuildContext context, DateTime date, ValueChanged<DateTime> onPicked) {
  final colorScheme = Theme.of(context).colorScheme;
  return InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: () async {
      final picked = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2015),
        lastDate: nowWib(),
      );
      if (picked != null) onPicked(_withNowTime(picked));
    },
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: Border.all(color: colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(Icons.calendar_today, size: 18, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Text(formatShortDate(date)),
          const Spacer(),
          Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
        ],
      ),
    ),
  );
}

Widget _label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
    );

void _snack(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

/// Asks before an amount bigger than the dompet's balance goes through.
/// True when it's fine to continue.
Future<bool> _confirmBalance(BuildContext context, WalletProvider wallets, String walletId, double amount) async {
  final balance = wallets.balanceFor(walletId);
  if (amount <= balance) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Saldo tidak cukup'),
      content: Text(
        'Saldo ${wallets.byId(walletId)?.name ?? 'dompet'} ${formatRupiah(balance)}. Saldo akan minus. Lanjutkan?',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lanjutkan')),
      ],
    ),
  );
  return ok == true;
}

/// New investment (name, kind, modal awal from a dompet) — or, with
/// [existing], editing just its name/kind/note.
class InvestmentFormScreen extends StatefulWidget {
  final InvestmentModel? existing;
  const InvestmentFormScreen({super.key, this.existing});

  @override
  State<InvestmentFormScreen> createState() => _InvestmentFormScreenState();
}

class _InvestmentFormScreenState extends State<InvestmentFormScreen> {
  late final TextEditingController _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _noteCtrl = TextEditingController(text: widget.existing?.note ?? '');
  final _amountCtrl = TextEditingController();
  late InvestmentKind _kind = widget.existing?.kind ?? InvestmentKind.reksadana;
  String _walletId = kWalletBank;
  bool _fromWallet = true;
  DateTime _date = nowWib();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final walletProvider = context.watch<WalletProvider>();
    final wallets = walletProvider.wallets;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'Edit Investasi' : 'Investasi Baru')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nama Investasi'),
          ),
          const SizedBox(height: 20),
          _label('Jenis'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: InvestmentKind.values.map((k) {
              final selected = k == _kind;
              return ChoiceChip(
                selected: selected,
                showCheckmark: false,
                avatar: Icon(k.icon, size: 18, color: selected ? Colors.white : k.color),
                label: Text(k.label),
                labelStyle: TextStyle(color: selected ? Colors.white : null),
                selectedColor: k.color,
                onSelected: (_) => setState(() => _kind = k),
              );
            }).toList(),
          ),
          if (!isEdit) ...[
            const SizedBox(height: 20),
            AmountField(controller: _amountCtrl, label: 'Modal awal'),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _fromWallet,
              onChanged: (v) => setState(() => _fromWallet = v),
              title: const Text('Ambil dari dompet'),
            ),
            if (_fromWallet) ...[
              const SizedBox(height: 8),
              WalletDropdown(
                wallets: wallets,
                value: wallets.any((w) => w.id == _walletId) ? _walletId : (wallets.isEmpty ? '' : wallets.first.id),
                onChanged: (v) => setState(() => _walletId = v),
                label: 'Dari dompet',
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  'Saldo: ${formatRupiah(walletProvider.balanceFor(_walletId))}',
                  style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                ),
              ),
            ],
            const SizedBox(height: 20),
            _label('Tanggal'),
            _dateField(context, _date, (d) => setState(() => _date = d)),
          ],
          const SizedBox(height: 20),
          TextField(controller: _noteCtrl, decoration: const InputDecoration(labelText: 'Catatan (opsional)'), maxLines: 2),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: Text(isEdit ? 'Simpan Perubahan' : 'Mulai Investasi'),
          ),
        ],
      ),
    );
  }

  /// Set while saving, so a double tap can't record the same thing twice.
  bool _saving = false;

  Future<void> _submit() async {
    if (_saving) return;
    _saving = true;
    try {
      await _save();
    } finally {
      _saving = false;
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return _snack(context, 'Nama wajib diisi');
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
    final provider = context.read<InvestmentProvider>();

    if (widget.existing != null) {
      await provider.updateInfo(widget.existing!, name: name, kind: _kind, note: note);
      if (mounted) Navigator.pop(context);
      return;
    }

    final amount = parseFormattedAmount(_amountCtrl.text);
    if (amount <= 0) return _snack(context, 'Modal awal wajib diisi');
    final wallets = context.read<WalletProvider>();
    if (_fromWallet && !await _confirmBalance(context, wallets, _walletId, amount)) return;
    if (!mounted) return;
    await provider.addInvestment(
      name: name,
      kind: _kind,
      initialAmount: amount,
      walletId: _fromWallet ? _walletId : null,
      date: _date,
      note: note,
      finance: context.read<FinanceProvider>(),
    );
    if (mounted) Navigator.pop(context);
  }
}

/// Update Nilai / Tambah Dana / Tarik Dana on one investment.
class InvestmentActionScreen extends StatefulWidget {
  final String investmentId;
  final InvestmentEntryKind kind;
  const InvestmentActionScreen({super.key, required this.investmentId, required this.kind});

  @override
  State<InvestmentActionScreen> createState() => _InvestmentActionScreenState();
}

class _InvestmentActionScreenState extends State<InvestmentActionScreen> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  DateTime _date = nowWib();
  String _walletId = kWalletBank;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String get _title => switch (widget.kind) {
        InvestmentEntryKind.valuation => 'Update Nilai',
        InvestmentEntryKind.deposit => 'Tambah Dana',
        InvestmentEntryKind.withdraw => 'Tarik Dana',
      };

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InvestmentProvider>();
    final inv = provider.byId(widget.investmentId);
    if (inv == null) return Scaffold(appBar: AppBar(title: Text(_title)));
    final colorScheme = Theme.of(context).colorScheme;
    final walletProvider = context.watch<WalletProvider>();
    final wallets = walletProvider.wallets;
    final before = provider.valueBefore(inv, _date);
    final amount = parseFormattedAmount(_amountCtrl.text);

    final children = <Widget>[
      // Context card: which investment, and its value right now.
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: inv.kind.color.withValues(alpha: 0.15),
              child: Icon(inv.kind.icon, color: inv.kind.color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(inv.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('Nilai sekarang ${formatRupiah(inv.currentValue)}',
                      style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
    ];

    if (widget.kind == InvestmentEntryKind.valuation) {
      final change = amount - before;
      final pct = before <= 0 ? 0.0 : change / before * 100;
      children.addAll([
        AmountField(
          controller: _amountCtrl,
          label: 'Nilai Sekarang',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        if (_amountCtrl.text.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: profitColor(change).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: profitColor(change).withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(formatRupiah(before), style: TextStyle(color: colorScheme.onSurfaceVariant)),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.arrow_forward, size: 16)),
                    Expanded(
                      child: Text(formatRupiah(amount),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ProfitPill(profit: change, percent: pct),
              ],
            ),
          ),
      ]);
    } else {
      final isWithdraw = widget.kind == InvestmentEntryKind.withdraw;
      children.addAll([
        AmountField(
          controller: _amountCtrl,
          label: 'Jumlah',
          onChanged: (_) => setState(() {}),
        ),
        if (isWithdraw)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.select_all, size: 18),
              label: Text('Tarik semua (${formatRupiah(inv.currentValue)})'),
              onPressed: () => setState(() => _amountCtrl.text = formatPlainThousands(inv.currentValue)),
            ),
          ),
        const SizedBox(height: 12),
        WalletDropdown(
          wallets: wallets,
          value: wallets.any((w) => w.id == _walletId) ? _walletId : (wallets.isEmpty ? '' : wallets.first.id),
          onChanged: (v) => setState(() => _walletId = v),
          label: isWithdraw ? 'Masuk ke dompet' : 'Dari dompet',
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 4),
          child: Text(
            'Saldo: ${formatRupiah(walletProvider.balanceFor(_walletId))}',
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
          ),
        ),
      ]);
    }

    children.addAll([
      const SizedBox(height: 20),
      _label('Tanggal'),
      _dateField(context, _date, (d) => setState(() => _date = d)),
      const SizedBox(height: 20),
      TextField(controller: _noteCtrl, decoration: const InputDecoration(labelText: 'Catatan (opsional)'), maxLines: 2),
      const SizedBox(height: 32),
      FilledButton(
        onPressed: () => _submit(inv),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        child: const Text('Simpan'),
      ),
    ]);

    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: ListView(padding: const EdgeInsets.all(16), children: children),
    );
  }

  /// Set while saving, so a double tap can't record the same thing twice.
  bool _saving = false;

  Future<void> _submit(InvestmentModel inv) async {
    if (_saving) return;
    _saving = true;
    try {
      await _save(inv);
    } finally {
      _saving = false;
    }
  }

  Future<void> _save(InvestmentModel inv) async {
    final provider = context.read<InvestmentProvider>();
    final amount = parseFormattedAmount(_amountCtrl.text);
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
    // A value of 0 is valid: the investment lost everything.
    final isValuation = widget.kind == InvestmentEntryKind.valuation;
    if (isValuation ? _amountCtrl.text.isEmpty : amount <= 0) return _snack(context, 'Jumlah wajib diisi');

    if (widget.kind == InvestmentEntryKind.withdraw && amount > inv.currentValue) {
      return _snack(context, 'Maksimal ${formatRupiah(inv.currentValue)}');
    }
    final problem = provider.checkAdd(inv, widget.kind, amount, _date);
    if (problem != null) return _snack(context, problem);

    switch (widget.kind) {
      case InvestmentEntryKind.valuation:
        await provider.addValuation(inv, value: amount, date: _date, note: note);
      case InvestmentEntryKind.deposit:
      case InvestmentEntryKind.withdraw:
        final finance = context.read<FinanceProvider>();
        if (widget.kind == InvestmentEntryKind.deposit &&
            !await _confirmBalance(context, context.read<WalletProvider>(), _walletId, amount)) {
          return;
        }
        await provider.moveMoney(
          inv,
          kind: widget.kind,
          amount: amount,
          walletId: _walletId,
          date: _date,
          note: note,
          finance: finance,
        );
    }
    if (mounted) Navigator.pop(context);
  }
}

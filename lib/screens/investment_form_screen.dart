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
import '../widgets/form_parts.dart';
import 'investment_screen.dart';

/// Keeps the current time-of-day on a picked date, so entries made on the
/// same day still sort in the order they were added.
DateTime _withNowTime(DateTime day) {
  final now = nowWib();
  return DateTime(day.year, day.month, day.day, now.hour, now.minute, now.second);
}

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
  void initState() {
    super.initState();
    for (final c in [_nameCtrl, _amountCtrl]) {
      c.addListener(() => setState(() {}));
    }
  }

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
    if (!wallets.any((w) => w.id == _walletId) && wallets.isNotEmpty) _walletId = wallets.first.id;

    return FormPage(
      title: isEdit ? 'Edit Investasi' : 'Investasi Baru',
      date: isEdit ? null : _date,
      onDate: (d) => setState(() => _date = _withNowTime(d)),
      lastDate: nowWib(),
      bar: SaveBar(
        problem: !isEdit && parseFormattedAmount(_amountCtrl.text) <= 0
            ? 'Isi modal awal'
            : _nameCtrl.text.trim().isEmpty
                ? 'Isi nama investasi'
                : null,
        onSave: _save,
      ),
      children: [
        if (!isEdit) AmountHero(label: 'Modal Awal', color: Colors.indigo, controller: _amountCtrl),
        FormCard(
          children: [
            FormTextField(
              label: 'Nama Investasi',
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 5),
            _KindGrid(value: _kind, onChanged: (k) => setState(() => _kind = k)),
            const SizedBox(height: 4),
          ],
        ),
        FormCard(
          children: [
            if (!isEdit) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _fromWallet,
                onChanged: (v) => setState(() => _fromWallet = v),
                title: const Text('Ambil dari dompet', style: TextStyle(fontSize: 15)),
              ),
              if (_fromWallet) ...[
                WalletRow(wallets: wallets, value: _walletId, onChanged: (v) => setState(() => _walletId = v)),
                FormHint('Saldo ${formatRupiah(walletProvider.balanceFor(_walletId))}'),
              ],
            ],
            FormTextField(controller: _noteCtrl),
          ],
        ),
      ],
    );
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
    final provider = context.read<InvestmentProvider>();

    if (widget.existing != null) {
      await provider.updateInfo(widget.existing!, name: name, kind: _kind, note: note);
      if (mounted) Navigator.pop(context);
      return;
    }

    final amount = parseFormattedAmount(_amountCtrl.text);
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

/// The investment kinds as equal tiles, three to a row.
class _KindGrid extends StatelessWidget {
  final InvestmentKind value;
  final ValueChanged<InvestmentKind> onChanged;

  const _KindGrid({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const perRow = 3;
    const kinds = InvestmentKind.values;
    return Column(
      children: [
        for (var row = 0; row < kinds.length; row += perRow)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 8),
            child: Row(
              children: [
                for (var i = row; i < row + perRow; i++) ...[
                  if (i > row) const SizedBox(width: 8),
                  Expanded(child: i < kinds.length ? _tile(context, kinds[i]) : const SizedBox()),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _tile(BuildContext context, InvestmentKind kind) {
    final scheme = Theme.of(context).colorScheme;
    final selected = kind == value;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? kind.color : scheme.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(kind),
          child: SizedBox(
            height: 62,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(kind.icon, size: 21, color: selected ? Colors.white : kind.color),
                const SizedBox(height: 5),
                Text(
                  kind.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: selected ? Colors.white : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
  void initState() {
    super.initState();
    for (final c in [_amountCtrl]) {
      c.addListener(() => setState(() {}));
    }
  }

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
    final scheme = Theme.of(context).colorScheme;
    final walletProvider = context.watch<WalletProvider>();
    final wallets = walletProvider.wallets;
    if (!wallets.any((w) => w.id == _walletId) && wallets.isNotEmpty) _walletId = wallets.first.id;
    final amount = parseFormattedAmount(_amountCtrl.text);
    final isValuation = widget.kind == InvestmentEntryKind.valuation;
    final isWithdraw = widget.kind == InvestmentEntryKind.withdraw;
    final before = provider.valueBefore(inv, _date);
    final change = amount - before;

    return FormPage(
      title: _title,
      date: _date,
      onDate: (d) => setState(() => _date = _withNowTime(d)),
      lastDate: nowWib(),
      bar: SaveBar(
        // A value of 0 is valid: the investment lost everything.
        problem: isValuation
            ? (_amountCtrl.text.isEmpty ? 'Isi nilai sekarang' : null)
            : amount <= 0
                ? 'Isi jumlah'
                : isWithdraw && amount > inv.currentValue
                    ? 'Maksimal ${formatRupiah(inv.currentValue)}'
                    : null,
        onSave: () => _save(inv),
      ),
      children: [
        AmountHero(
          label: isValuation ? 'Nilai Sekarang' : 'Jumlah',
          caption: '${inv.name} · ${formatRupiah(inv.currentValue)}',
          color: Colors.indigo,
          controller: _amountCtrl,
        ),
        if (isWithdraw)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActionChip(
                label: Text('Tarik semua (${formatRupiah(inv.currentValue)})'),
                visualDensity: VisualDensity.compact,
                shape: const StadiumBorder(),
                onPressed: () => _amountCtrl.text = formatPlainThousands(inv.currentValue),
              ),
            ),
          ),
        FormCard(
          children: [
            if (isValuation && _amountCtrl.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Dari ${formatRupiah(before)}',
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                      ),
                    ),
                    ProfitPill(profit: change, percent: before <= 0 ? 0.0 : change / before * 100),
                  ],
                ),
              ),
            if (!isValuation) ...[
              WalletRow(
                label: isWithdraw ? 'Masuk dompet' : 'Dari dompet',
                wallets: wallets,
                value: _walletId,
                onChanged: (v) => setState(() => _walletId = v),
              ),
              FormHint('Saldo ${formatRupiah(walletProvider.balanceFor(_walletId))}'),
            ],
            FormTextField(controller: _noteCtrl),
          ],
        ),
      ],
    );
  }

  Future<void> _save(InvestmentModel inv) async {
    final provider = context.read<InvestmentProvider>();
    final amount = parseFormattedAmount(_amountCtrl.text);
    final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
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

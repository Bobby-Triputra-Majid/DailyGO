import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/finance_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/form_parts.dart';

/// Moves money between two dompets. The admin fee field is pre-filled
/// automatically from whatever default was configured in Pengaturan for
/// that exact dompet pair (e.g. Bank -> OVO always costs Rp1.000) — and
/// re-filled whenever either dropdown changes, since the right default
/// depends on exactly which two dompets are involved.
class WalletTransferScreen extends StatefulWidget {
  final String fromWalletId;
  final String toWalletId;
  final String title;

  const WalletTransferScreen({
    super.key,
    required this.fromWalletId,
    required this.toWalletId,
    this.title = 'Transfer',
  });

  @override
  State<WalletTransferScreen> createState() => _WalletTransferScreenState();
}

class _WalletTransferScreenState extends State<WalletTransferScreen> {
  late String _fromId = widget.fromWalletId;
  late String _toId = widget.toWalletId;
  final _amountCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  DateTime _date = nowWib();

  double get _amount => parseFormattedAmount(_amountCtrl.text);
  double get _fee => parseFormattedAmount(_feeCtrl.text);

  @override
  void initState() {
    super.initState();
    _applyDefaultFee();
    for (final c in [_amountCtrl, _feeCtrl]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _feeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wallets = context.watch<WalletProvider>().wallets;
    return FormPage(
      title: widget.title,
      date: _date,
      onDate: (d) => setState(() => _date = d),
      bar: SaveBar(
        problem: _amount <= 0
            ? 'Isi jumlah'
            : _fromId == _toId
                ? 'Pilih dompet yang berbeda'
                : null,
        label: 'Diterima',
        value: _amount > 0 ? _amount - _fee : 0,
        onSave: _save,
      ),
      children: [
        AmountHero(label: 'Jumlah', color: Colors.indigo, controller: _amountCtrl),
        FormCard(
          children: [
            WalletRow(label: 'Dari', wallets: wallets, value: _fromId, onChanged: (v) => _pickWallets(from: v)),
            WalletRow(label: 'Ke', wallets: wallets, value: _toId, onChanged: (v) => _pickWallets(to: v)),
            MoneyRow(label: 'Biaya Admin', controller: _feeCtrl),
            FormTextField(controller: _noteCtrl),
          ],
        ),
      ],
    );
  }

  void _pickWallets({String? from, String? to}) => setState(() {
        _fromId = from ?? _fromId;
        _toId = to ?? _toId;
        _applyDefaultFee();
      });

  /// Re-fills the fee field with whatever default was configured in
  /// Pengaturan for the currently-selected dompet pair (0/none clears
  /// it) — called once for the initial pair and again every time either
  /// dropdown changes.
  void _applyDefaultFee() {
    final fee = context.read<WalletProvider>().adminFeeFor(_fromId, _toId);
    _feeCtrl.text = fee > 0 ? formatPlainThousands(fee) : '';
  }

  Future<void> _save() async {
    final finance = context.read<FinanceProvider>();
    await finance.transferBetweenWallets(
      fromWalletId: _fromId,
      toWalletId: _toId,
      amount: _amount,
      date: _date,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      adminFee: _fee,
    );
    if (mounted) Navigator.pop(context);
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/category_model.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../providers/finance_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/form_parts.dart';

/// Quick entry for motorbike service paid for Grab work. Tagged 'Trip Grab'
/// so it counts as a Grab cost, unlike an everyday "Servis Kendaraan".
class GrabServiceEntryScreen extends StatefulWidget {
  const GrabServiceEntryScreen({super.key});

  @override
  State<GrabServiceEntryScreen> createState() => _GrabServiceEntryScreenState();
}

class _GrabServiceEntryScreenState extends State<GrabServiceEntryScreen> {
  static const _kinds = ['Ganti Oli', 'Servis Rutin', 'Ban', 'Rem'];

  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _picked = <String>{};
  DateTime _date = nowWib();
  String _walletId = kWalletCash;

  double get _amount => parseFormattedAmount(_amountCtrl.text);

  @override
  void initState() {
    super.initState();
    _amountCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
        title: 'Servis Motor',
        date: _date,
        onDate: (d) => setState(() => _date = d),
        bar: SaveBar(problem: _amount <= 0 ? 'Isi jumlah' : null, onSave: _save),
        children: [
          AmountHero(label: 'Jumlah', color: Colors.red, controller: _amountCtrl),
          FormCard(
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final kind in _kinds)
                    FilterChip(
                      label: Text(kind),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                      selected: _picked.contains(kind),
                      onSelected: (on) => setState(() => on ? _picked.add(kind) : _picked.remove(kind)),
                    ),
                ],
              ),
              WalletRow(
                wallets: context.watch<WalletProvider>().wallets,
                value: _walletId,
                onChanged: (v) => setState(() => _walletId = v),
              ),
              FormTextField(controller: _noteCtrl),
            ],
          ),
        ],
      );

  Future<void> _save() async {
    final provider = context.read<FinanceProvider>();
    final note = [
      if (_picked.isNotEmpty) _kinds.where(_picked.contains).join(', '),
      if (_noteCtrl.text.trim().isNotEmpty) _noteCtrl.text.trim(),
    ].join(' · ');
    await provider.addTransaction(TransactionModel(
      id: provider.generateId(),
      type: TxType.expense,
      amount: _amount,
      categoryId: 'servis',
      date: _date,
      note: note.isEmpty ? null : note,
      groupLabel: 'Trip Grab',
      walletId: _walletId,
    ));
    if (mounted) Navigator.pop(context);
  }
}

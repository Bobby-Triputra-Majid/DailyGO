import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/finance_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../widgets/amount_field.dart';
import '../widgets/form_parts.dart';

/// Quick-entry screen for a BBM Grab fill-up.
///
/// Fuel isn't always topped up every day, so when a fill-up also covers
/// riding "ke kampus" (to campus) on days in between, checking "Ke
/// Kampus" splits off `hariKeKampus * hargaKeKampus` as a personal "BBM"
/// expense (shown on Beranda like any everyday expense) and books the
/// rest as "BBM Grab". The price per trip is set in Pengaturan.
class GrabFuelEntryScreen extends StatefulWidget {
  const GrabFuelEntryScreen({super.key});

  @override
  State<GrabFuelEntryScreen> createState() => _GrabFuelEntryScreenState();
}

class _GrabFuelEntryScreenState extends State<GrabFuelEntryScreen> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  DateTime _date = nowWib();
  bool _keKampus = false;
  int _hariKeKampus = 1;

  double get _total => parseFormattedAmount(_amountCtrl.text);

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
  Widget build(BuildContext context) {
    final provider = context.read<FinanceProvider>();
    final kampusAmount = _keKampus ? _hariKeKampus * provider.hargaKeKampus : 0.0;

    return FormPage(
      title: 'BBM Grab',
      date: _date,
      onDate: (d) => setState(() => _date = d),
      bar: SaveBar(
        problem: _total <= 0
            ? 'Isi jumlah'
            : kampusAmount > _total
                ? 'Biaya ke kampus melebihi total'
                : null,
        label: 'BBM Grab',
        value: _keKampus ? _total - kampusAmount : null,
        onSave: _save,
      ),
      children: [
        AmountHero(label: 'Jumlah', color: Colors.orange, controller: _amountCtrl),
        FormCard(
          children: [
            if (provider.aktifKeKampus) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _keKampus,
                onChanged: (v) => setState(() => _keKampus = v),
                title: const Text('Ke Kampus', style: TextStyle(fontSize: 15)),
                subtitle: Text('${formatRupiah(provider.hargaKeKampus)} / hari'),
              ),
              if (_keKampus) ...[
                StepperRow(
                  label: 'Jumlah hari',
                  value: _hariKeKampus,
                  onChanged: (v) => setState(() => _hariKeKampus = v),
                ),
                FormHint('BBM pribadi ${formatRupiah(kampusAmount)}'),
              ],
            ],
            FormTextField(controller: _noteCtrl),
          ],
        ),
      ],
    );
  }

  Future<void> _save() async {
    await context.read<FinanceProvider>().addGrabFuel(
      totalAmount: _total,
      date: _date,
      kampusCount: _keKampus ? _hariKeKampus : 0,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
    );
    if (mounted) Navigator.pop(context);
  }
}

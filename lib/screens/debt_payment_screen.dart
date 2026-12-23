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
import '../widgets/debt_tile.dart';
import '../widgets/form_parts.dart';

/// One payment from (or to) a person, spread over their unpaid records:
/// ticked ones first, then oldest first. The split is shown before saving.
class DebtPaymentScreen extends StatefulWidget {
  final String personName;

  const DebtPaymentScreen({super.key, required this.personName});

  @override
  State<DebtPaymentScreen> createState() => _DebtPaymentScreenState();
}

class _DebtPaymentScreenState extends State<DebtPaymentScreen> {
  final _amountCtrl = TextEditingController();
  DateTime _date = nowWib();
  String _walletId = kWalletCash;

  /// Null until chosen; only matters for someone with both kinds.
  DebtDirection? _direction;
  final _first = <String>{};

  @override
  void initState() {
    super.initState();
    _amountCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  List<DebtModel> _ordered(List<DebtModel> debts) => debts
    ..sort((a, b) {
      final ticked = (_first.contains(a.id) ? 0 : 1) - (_first.contains(b.id) ? 0 : 1);
      if (ticked != 0) return ticked;
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

  @override
  Widget build(BuildContext context) {
    final assets = context.watch<AssetProvider>();
    final walletProvider = context.watch<WalletProvider>();
    final wallets = walletProvider.wallets;
    if (!wallets.any((w) => w.id == _walletId) && wallets.isNotEmpty) _walletId = wallets.first.id;

    final unpaid = assets.debtsForPerson(widget.personName).where((d) => !d.isPaid).toList();
    final kinds = {for (final d in unpaid) d.direction};
    final direction =
        kinds.contains(_direction) ? _direction! : (kinds.contains(DebtDirection.theyOweMe) ? DebtDirection.theyOweMe : DebtDirection.iOweThem);
    final isPiutang = direction == DebtDirection.theyOweMe;
    final debts = _ordered(unpaid.where((d) => d.direction == direction).toList());

    final total = debts.fold(0.0, (s, d) => s + d.remaining);
    final amount = parseFormattedAmount(_amountCtrl.text);
    final split = AssetProvider.splitPayment(debts, amount);
    final balance = walletProvider.balanceFor(_walletId);
    final scheme = Theme.of(context).colorScheme;

    return FormPage(
      title: widget.personName,
      date: _date,
      onDate: (d) => setState(() => _date = d),
      bar: SaveBar(
        problem: amount <= 0
            ? 'Isi jumlah'
            : amount > total
                ? 'Maksimal ${formatRupiah(total)}'
                : null,
        label: 'Sisa setelah bayar',
        value: (total - amount).clamp(0.0, total),
        onSave: () async {
          final finance = context.read<FinanceProvider>();
          await assets.payDebts(debts, amount, finance, walletId: _walletId, date: _date);
          if (context.mounted) Navigator.pop(context);
        },
      ),
      children: [
        if (kinds.length > 1) ...[
          PillToggle<DebtDirection>(
            options: const {DebtDirection.theyOweMe: 'Piutang', DebtDirection.iOweThem: 'Utang'},
            value: direction,
            onChanged: (v) => setState(() => _direction = v),
          ),
          const SizedBox(height: 12),
        ],
        AmountHero(label: 'Bayar', color: isPiutang ? Colors.green : Colors.red, controller: _amountCtrl),
        FormCard(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${isPiutang ? 'Sisa Piutang' : 'Sisa Utang'} ${formatRupiah(total)}',
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    dropFocus(context);
                    _amountCtrl.text = formatPlainThousands(total);
                  },
                  child: const Text('Semua'),
                ),
              ],
            ),
            WalletRow(
              label: isPiutang ? 'Masuk dompet' : 'Dari dompet',
              wallets: wallets,
              value: _walletId,
              onChanged: (v) => setState(() => _walletId = v),
            ),
            if (!isPiutang && amount > balance)
              FormHint('Saldo dompet ini ${formatRupiah(balance)}', color: scheme.error),
          ],
        ),
        FormCard(
          title: 'Dibagi ke',
          children: [
            Text(
              'Paling lama dulu. Centang yang mau didahulukan.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            for (final (i, d) in debts.indexed) _row(d, split[i], scheme),
          ],
        ),
      ],
    );
  }

  Widget _row(DebtModel d, double paid, ColorScheme scheme) {
    final left = d.remaining - paid;
    final (String text, Color color) = paid <= 0
        ? ('Belum dibayar', scheme.onSurfaceVariant)
        : left <= 0
            ? ('Lunas', Colors.green.shade700)
            : ('Dibayar ${formatPlainThousands(paid)} · sisa ${formatPlainThousands(left)}', Colors.orange.shade800);
    void toggle() => setState(() => _first.contains(d.id) ? _first.remove(d.id) : _first.add(d.id));
    return InkWell(
      key: ValueKey('bayar ${d.id}'),
      borderRadius: BorderRadius.circular(12),
      onTap: toggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: Checkbox(
                value: _first.contains(d.id),
                visualDensity: VisualDensity.compact,
                onChanged: (_) => toggle(),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    debtTitle(d),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(text, style: TextStyle(fontSize: 12, color: color)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(formatRupiah(d.remaining), style: const TextStyle(fontSize: 15)),
          ],
        ),
      ),
    );
  }
}

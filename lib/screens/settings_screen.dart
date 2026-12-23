import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/finance_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/currency_formatter.dart';
import '../widgets/amount_field.dart';
import '../widgets/entry_list.dart';
import 'admin_fee_screen.dart';
import 'backup_screen.dart';
import 'categories_screen.dart';
import 'wallet_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _sectionHeader(context, 'Data'),
          _sectionCard([
            ListTile(
              leading: const TintedIcon(Icons.account_balance_wallet_outlined, Colors.blue, size: 38),
              title: const Text('Dompet'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen())),
            ),
            ListTile(
              leading: const TintedIcon(Icons.category_outlined, Colors.purple, size: 38),
              title: const Text('Kategori'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CategoriesScreen())),
            ),
            ListTile(
              leading: const TintedIcon(Icons.backup_outlined, Colors.teal, size: 38),
              title: const Text('Backup & Pulihkan'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupScreen())),
            ),
          ]),
          const SizedBox(height: 24),
          _sectionHeader(context, 'Grab'),
          _sectionCard([
            Consumer<FinanceProvider>(
              builder: (context, financeProvider, _) => ListTile(
                leading: const TintedIcon(Icons.school_outlined, Colors.indigo, size: 38),
                title: const Text('Ke Kampus'),
                subtitle: Text('Rp${formatPlainThousands(financeProvider.hargaKeKampus)} / hari'),
                onTap: () => _editHargaKeKampus(context, financeProvider),
                trailing: Switch(
                  value: financeProvider.aktifKeKampus,
                  onChanged: (v) => financeProvider.setAktifKeKampus(v),
                ),
              ),
            ),
            Consumer<FinanceProvider>(
              builder: (context, financeProvider, _) => ListTile(
                leading: const TintedIcon(Icons.restaurant_outlined, Colors.orange, size: 38),
                title: const Text('Catat Makan'),
                subtitle: Text('Telur Rp${formatPlainThousands(financeProvider.hargaTelur)} / butir'),
                onTap: () => _editHargaTelur(context, financeProvider),
                trailing: Switch(
                  value: financeProvider.aktifCatatMakan,
                  onChanged: (v) => financeProvider.setAktifCatatMakan(v),
                ),
              ),
            ),
            Consumer<WalletProvider>(
              builder: (context, walletProvider, _) => ListTile(
                leading: const TintedIcon(Icons.account_balance_outlined, Colors.green, size: 38),
                title: const Text('Biaya Admin Transfer'),
                subtitle: Text(
                  walletProvider.configuredAdminFees.isEmpty
                      ? 'Belum diatur'
                      : '${walletProvider.configuredAdminFees.length} pasangan dompet',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminFeeScreen())),
              ),
            ),
          ]),
          const SizedBox(height: 24),
          _sectionHeader(context, 'Keamanan'),
          _sectionCard([
            Consumer<LockProvider>(
              builder: (context, lock, _) => SwitchListTile(
                secondary: const TintedIcon(Icons.fingerprint, Colors.red, size: 38),
                title: const Text('Kunci Aplikasi'),
                value: lock.enabled,
                onChanged: (v) async {
                  final problem = await lock.setEnabled(v);
                  if (problem != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
                  }
                },
              ),
            ),
          ]),
          const SizedBox(height: 24),
          _sectionHeader(context, 'Tampilan'),
          _sectionCard([
            Consumer<ThemeProvider>(
              builder: (context, themeProvider, _) => SwitchListTile(
                secondary: TintedIcon(
                  themeProvider.isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                  Colors.amber.shade800,
                  size: 38,
                ),
                title: const Text('Mode Gelap'),
                value: themeProvider.isDark,
                onChanged: (_) => themeProvider.toggle(),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _sectionCard(List<Widget> children) {
    return EntryCard(children: children);
  }

  void _editHargaKeKampus(BuildContext context, FinanceProvider provider) {
    final ctrl = TextEditingController(text: formatPlainThousands(provider.hargaKeKampus));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Harga Ke Kampus'),
        content: AmountField(controller: ctrl, label: 'Harga per hari'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final value = parseFormattedAmount(ctrl.text);
              if (value > 0) provider.setHargaKeKampus(value);
              Navigator.pop(ctx);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  void _editHargaTelur(BuildContext context, FinanceProvider provider) {
    final ctrl = TextEditingController(text: formatPlainThousands(provider.hargaTelur));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Harga Telur (Add On)'),
        content: AmountField(controller: ctrl, label: 'Harga add on'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final value = parseFormattedAmount(ctrl.text);
              if (value > 0) provider.setHargaTelur(value);
              Navigator.pop(ctx);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }
}

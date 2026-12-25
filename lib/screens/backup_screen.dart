import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/investment_provider.dart';
import '../providers/titipan_provider.dart';
import '../providers/wallet_provider.dart';
import '../utils/backup_service.dart';
import '../utils/date_period.dart';
import '../widgets/entry_list.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final trailing = _busy
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(Icons.chevron_right);
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & Pulihkan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          EntryCard(
            children: [
              EntryRow(
                icon: Icons.save_alt,
                color: Colors.blue,
                title: 'Simpan ke HP',
                trailing: trailing,
                onTap: _busy ? null : _saveToDevice,
              ),
              EntryRow(
                icon: Icons.share_outlined,
                color: Colors.indigo,
                title: 'Bagikan Backup',
                trailing: trailing,
                onTap: _busy ? null : _share,
              ),
              EntryRow(
                icon: Icons.download_outlined,
                color: Colors.teal,
                title: 'Pulihkan Data',
                trailing: trailing,
                onTap: _busy ? null : _import,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// e.g. "DailyGO_backup_2026-12-25_2300.json".
  static String _fileName() {
    final now = nowWib();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'DailyGO_backup_${now.year}-${two(now.month)}-${two(now.day)}_${two(now.hour)}${two(now.minute)}.json';
  }

  /// Asks where to put the file, then writes it there.
  Future<void> _saveToDevice() async {
    setState(() => _busy = true);
    try {
      final path = await FilePicker.platform.saveFile(
        fileName: _fileName(),
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: utf8.encode(BackupService.exportToJson()),
      );
      if (path != null) _message('Backup tersimpan');
    } catch (_) {
      _message('Backup gagal disimpan');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final name = _fileName();
      final file = XFile.fromData(utf8.encode(BackupService.exportToJson()), mimeType: 'application/json', name: name);
      await SharePlus.instance.share(ShareParams(
        files: [file],
        // XFile.fromData drops its name on Android.
        fileNameOverrides: [name],
        text: 'Backup data DailyGO',
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _import() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    final picked = result?.files.single;
    if (picked?.bytes == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pulihkan Data?'),
        content: const Text(
          'Semua data saat ini akan diganti dengan isi file.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Pulihkan', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      final content = utf8.decode(picked!.bytes!);
      await BackupService.importFromJson(content);
      if (mounted) {
        context.read<FinanceProvider>().refresh();
        context.read<AssetProvider>().refresh();
        context.read<WalletProvider>().refresh();
        context.read<InvestmentProvider>().refresh();
        context.read<TitipanProvider>().refresh();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Data berhasil dipulihkan')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('File backup tidak valid')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

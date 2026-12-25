import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/category_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_period.dart';
import '../utils/grouping.dart';
import '../utils/icon_catalog.dart';
import '../widgets/category_bundle.dart';
import '../widgets/period_selector.dart';
import '../widgets/entry_list.dart';
import '../widgets/transaction_tile.dart';
import 'add_transaction_screen.dart';
import 'grab_entry_screen.dart';
import 'grab_food_entry_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  PeriodType _periodType = PeriodType.month;
  DateTime _anchor = nowWib();
  TxType? _typeFilter;
  String? _categoryFilter;
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FinanceProvider>();
    final range = PeriodUtils.rangeFor(_periodType, _anchor);
    var txs = provider.transactionsInRange(range, type: _typeFilter, categoryId: _categoryFilter);
    if (_query.isNotEmpty) {
      txs = txs.where((t) => t.note != null && t.note!.toLowerCase().contains(_query)).toList();
    }
    final entries = groupTransactions(txs);

    final days = splitByDay(entries);

    final categoryOptions = _typeFilter != null ? provider.categoriesOfType(_typeFilter!) : provider.categories;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Riwayat')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          children: [
            PeriodSelector(
              type: _periodType,
              range: range,
              onTypeChanged: (t) => setState(() => _periodType = t),
              onPrev: () => setState(() => _anchor = PeriodUtils.shift(_periodType, _anchor, -1)),
              onNext: () => setState(() => _anchor = PeriodUtils.shift(_periodType, _anchor, 1)),
              onToday: () => setState(() => _anchor = nowWib()),
            ),
            const SizedBox(height: 10),
            SearchField(controller: _searchCtrl, onChanged: (q) => setState(() => _query = q)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _FilterDropdown<TxType?>(
                    value: _typeFilter,
                    items: const {null: 'Semua Jenis', TxType.income: 'Pemasukan', TxType.expense: 'Pengeluaran'},
                    onChanged: (v) => setState(() {
                      _typeFilter = v;
                      _categoryFilter = null;
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FilterDropdown<String?>(
                    value: _categoryFilter,
                    items: {
                      null: 'Semua Kategori',
                      for (final c in categoryOptions) c.id: c.name,
                    },
                    onChanged: (v) => setState(() => _categoryFilter = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Text(
                        _query.isNotEmpty ? 'Tidak ada catatan yang cocok' : 'Belum ada transaksi',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 8, bottom: 16),
                      itemCount: days.length,
                      itemBuilder: (context, index) {
                        Widget tile(DisplayEntry e) => TransactionTile(
                              entry: e,
                              showDate: false,
                              categoryResolver: provider.categoryById,
                              onTap: e.isSplitPayment ? null : () => _openEntry(context, e),
                              onDelete: () => _confirmDelete(context, provider, e),
                            );
                        return DaySection(
                          entries: days[index],
                          tile: tile,
                          // Searching or picking a category means looking
                          // for the entries themselves, so show them all.
                          rows: _query.isNotEmpty || _categoryFilter != null
                              ? null
                              : CategoryBundle.rows(
                                  bundles: bundleByCategory(days[index]),
                                  categoryResolver: provider.categoryById,
                                  tile: tile,
                                  showDate: false,
                                ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _openEntry(BuildContext context, DisplayEntry entry) {
    if (entry.isGrabTrip) {
      // The list may be filtered, so load every row of the trip.
      final trip = DisplayEntry(context
          .read<FinanceProvider>()
          .allTransactions
          .where((t) => t.groupId == entry.groupId && !t.isTransfer)
          .toList());
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => trip.isGrabFood ? GrabFoodEntryScreen(existing: trip) : GrabEntryScreen(existing: trip),
        ),
      );
      return;
    }
    if (entry.isGroup) {
      _showGroupDetail(context, entry);
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => AddTransactionScreen(existing: entry.primary)));
  }

  void _showGroupDetail(BuildContext context, DisplayEntry entry) {
    final provider = context.read<FinanceProvider>();
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.groupTitle ?? 'Detail', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                ...entry.transactions.map((t) {
                  final c = provider.categoryById(t.categoryId);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: c != null ? Color(c.colorValue).withOpacity(0.15) : null,
                      child: Icon(c != null ? iconFromCodePoint(c.iconCodePoint) : Icons.circle),
                    ),
                    title: Text(c?.name ?? '-'),
                    trailing: Text(
                      '${t.type == TxType.income ? '+' : '-'}${formatRupiah(t.amount)}',
                      style: TextStyle(color: t.type == TxType.income ? Colors.green.shade700 : Colors.red.shade700),
                    ),
                  );
                }),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Total'),
                  trailing: Text(
                    '${entry.totalAmount >= 0 ? '+' : '-'}${formatRupiah(entry.totalAmount.abs())}',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<bool> _confirmDelete(BuildContext context, FinanceProvider provider, DisplayEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Transaksi'),
        content: Text((entry.isGroup && !entry.isSplitPayment) || entry.isGrabTrip ? 'Hapus semua catatan trip ini?'
            : context.read<AssetProvider>().deleteQuestion(entry.primary.id)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(
            onPressed: () {
              context.read<AssetProvider>().deleteEntry(entry, provider);
              Navigator.pop(ctx, true);
            },
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

class _FilterDropdown<T> extends StatelessWidget {
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  const _FilterDropdown({required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          items: items.entries
              .map((e) => DropdownMenuItem<T>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: (v) => onChanged(v as T),
        ),
      ),
    );
  }
}

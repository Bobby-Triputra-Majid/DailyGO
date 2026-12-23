import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/hive_boxes.dart';
import '../models/category_model.dart';
import '../providers/finance_provider.dart';
import '../utils/icon_catalog.dart';
import '../widgets/entry_list.dart';
import 'category_edit_screen.dart';
import '../widgets/motion.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> with SingleTickerProviderStateMixin {
  late TabController _tab;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FinanceProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kategori'),
        bottom: TabBar(controller: _tab, tabs: const [Tab(text: 'Pemasukan'), Tab(text: 'Pengeluaran')]),
      ),
      floatingActionButton: PressScale(
        child: FloatingActionButton(
          heroTag: 'fab_categories',
          onPressed: () {
            final type = _tab.index == 0 ? TxType.income : TxType.expense;
            Navigator.push(context, MaterialPageRoute(builder: (_) => CategoryEditScreen(initialType: type)));
          },
          child: const Icon(Icons.add),
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          _CategoryList(categories: provider.categoriesOfType(TxType.income)),
          _CategoryList(categories: provider.categoriesOfType(TxType.expense)),
        ],
      ),
    );
  }
}

class _CategoryList extends StatelessWidget {
  final List<CategoryModel> categories;

  const _CategoryList({required this.categories});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<FinanceProvider>();
    if (categories.isEmpty) {
      return Center(
        child: Text('Belum ada kategori', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
    }
    final active = categories.where((c) => !c.isHidden).toList();
    final hidden = categories.where((c) => c.isHidden).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        if (active.isNotEmpty) EntryCard(children: [for (final c in active) _row(context, provider, c)]),
        if (hidden.isNotEmpty) ...[
          const SizedBox(height: 8),
          const SectionTitle('Nonaktif'),
          EntryCard(children: [for (final c in hidden) _row(context, provider, c)]),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, FinanceProvider provider, CategoryModel c) => EntryRow(
        key: ValueKey(c.id),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CategoryEditScreen(existing: c))),
        icon: iconFromCodePoint(c.iconCodePoint),
        color: c.isHidden ? Colors.grey : Color(c.colorValue),
        title: c.name,
        subtitle: c.isDefault ? 'Kategori bawaan' : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!c.isDefault)
              IconButton(
                tooltip: 'Hapus',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(context, provider, c),
              ),
            // The app books these itself; they're never offered as a choice.
            if (!kSystemCategoryIds.contains(c.id))
              Switch(value: !c.isHidden, onChanged: (on) => provider.setCategoryHidden(c, !on)),
          ],
        ),
      );

  Future<void> _delete(BuildContext context, FinanceProvider provider, CategoryModel c) async {
    if (provider.categoryInUse(c.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Kategori sudah dipakai'),
          action: c.isHidden
              ? null
              : SnackBarAction(label: 'Nonaktifkan', onPressed: () => provider.setCategoryHidden(c, true)),
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Kategori'),
        content: Text('Hapus kategori "${c.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) await provider.deleteCategory(c.id);
  }
}

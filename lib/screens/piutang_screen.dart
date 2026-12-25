import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/debt_model.dart';
import '../providers/asset_provider.dart';
import '../providers/finance_provider.dart';
import '../utils/currency_formatter.dart';
import '../widgets/entry_list.dart';
import '../widgets/form_parts.dart';
import '../widgets/gradient_stat_card.dart';
import '../widgets/motion.dart';
import 'debt_entry_screen.dart';
import 'debt_person_screen.dart';

class PiutangScreen extends StatefulWidget {
  const PiutangScreen({super.key});

  @override
  State<PiutangScreen> createState() => _PiutangScreenState();
}

class _PiutangScreenState extends State<PiutangScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  /// Which side of utang/piutang this screen is currently showing —
  /// toggled with the segmented control below the search bar.
  DebtDirection _direction = DebtDirection.iOweThem;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assetProvider = context.watch<AssetProvider>();
    final isPiutang = _direction == DebtDirection.theyOweMe;

    final total = isPiutang ? assetProvider.totalReceivable : assetProvider.totalPayable;
    // Only people with something still unpaid on the selected side show up
    // here. Once it's fully paid off, they move to Riwayat — reachable
    // from the app bar — instead of cluttering this list.
    var people = assetProvider.debtsByPerson
        .where((p) => isPiutang ? p.unpaidReceivable > 0 : p.unpaidPayable > 0)
        .toList();
    if (_query.isNotEmpty) {
      people = people.where((p) => p.personName.toLowerCase().contains(_query)).toList();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isPiutang ? 'Piutang' : 'Utang'),
        actions: [
          IconButton(
            tooltip: 'Riwayat',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PiutangRiwayatScreen())),
          ),
        ],
      ),
      floatingActionButton: PressScale(
        child: FloatingActionButton(
          heroTag: 'fab_piutang',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DebtEntryScreen(initialDirection: _direction),
            ),
          ),
          child: const Icon(Icons.add),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          PillToggle<DebtDirection>(
            options: const {DebtDirection.iOweThem: 'Utang', DebtDirection.theyOweMe: 'Piutang'},
            value: _direction,
            onChanged: (v) => setState(() => _direction = v),
          ),
          const SizedBox(height: 14),
          GradientStatCard(
            title: isPiutang ? 'Belum dibayar ke kamu' : 'Belum kamu bayar',
            mainValue: total,
            subtitle: people.isEmpty || _query.isNotEmpty ? null : '${people.length} orang',
          ),
          const SizedBox(height: 16),
          SearchField(
            controller: _searchCtrl,
            hint: 'Cari nama',
            onChanged: (q) => setState(() => _query = q),
          ),
          const SizedBox(height: 14),
          SmoothSwap(
            id: _direction,
            child: people.isEmpty
            ? EmptyNote(
                  _query.isNotEmpty
                      ? 'Tidak ada nama yang cocok'
                      : (isPiutang ? 'Belum ada piutang' : 'Belum ada utang'),
              icon: Icons.handshake_outlined,
            )
: EntryCard(
              children: people
                    .map((p) => _PersonBubble(
                          summary: p,
                          direction: _direction,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => DebtPersonScreen(personName: p.personName)),
                          ),
                          onDelete: () => confirmDeletePerson(context, assetProvider, p.personName),
                        ))
                    .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Everyone whose utang and piutang are all paid off, so they're no longer
/// in the Utang or Piutang list.
class PiutangRiwayatScreen extends StatefulWidget {
  const PiutangRiwayatScreen({super.key});

  @override
  State<PiutangRiwayatScreen> createState() => _PiutangRiwayatScreenState();
}

class _PiutangRiwayatScreenState extends State<PiutangRiwayatScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assetProvider = context.watch<AssetProvider>();

    var people = assetProvider.debtsByPerson.where((p) => !p.hasUnpaid).toList();
    if (_query.isNotEmpty) {
      people = people.where((p) => p.personName.toLowerCase().contains(_query)).toList();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Riwayat')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SearchField(
            controller: _searchCtrl,
            hint: 'Cari nama',
            onChanged: (q) => setState(() => _query = q),
          ),
          const SizedBox(height: 16),
          if (people.isEmpty)
            EmptyNote(
                  _query.isEmpty ? 'Belum ada riwayat' : 'Tidak ada nama yang cocok',
              icon: Icons.handshake_outlined,
            )
          else
            EntryCard(
              children: people
                    .map((p) => _PersonBubble(
                          summary: p,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => DebtPersonScreen(personName: p.personName)),
                          ),
                          onDelete: () => confirmDeletePerson(context, assetProvider, p.personName),
                        ))
                    .toList(),
            ),
        ],
      ),
    );
  }
}

void confirmDeletePerson(BuildContext context, AssetProvider provider, String personName) {
  final financeProvider = context.read<FinanceProvider>();
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Hapus Data'),
      content: Text('Hapus semua utang/piutang "$personName" beserta pembayarannya?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
        TextButton(
          onPressed: () {
            provider.deletePersonDebts(personName, financeProvider);
            Navigator.pop(ctx);
          },
          child: const Text('Hapus', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

/// One bubble per person, combining all of their debt records so the
/// list doesn't repeat the same name over and over.
class _PersonBubble extends StatelessWidget {
  final DebtPersonSummary summary;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  /// On the focused Piutang/Utang list, every person shown already has a
  /// balance on this specific side — so the bubble reads just that side,
  /// ignoring any separate balance they might have on the other one. Null
  /// (used on Riwayat, which mixes both) falls back to the combined net.
  final DebtDirection? direction;

  const _PersonBubble({required this.summary, required this.onTap, required this.onDelete, this.direction});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final net = switch (direction) {
      DebtDirection.theyOweMe => summary.unpaidReceivable,
      DebtDirection.iOweThem => -summary.unpaidPayable,
      null => summary.net,
    };
    // Only what's still open on this side, like the amount next to it. In
    // Riwayat everything is paid, so there it's all of them.
    final count = direction == null
        ? summary.entries.length
        : summary.entries.where((d) => !d.isPaid && d.direction == direction).length;
    final initial = summary.personName.isNotEmpty ? summary.personName[0].toUpperCase() : '?';

    String trailingText;
    Color trailingColor;
    if (net > 0) {
      trailingText = formatRupiah(net);
      trailingColor = Colors.green.shade700;
    } else if (net < 0) {
      trailingText = formatRupiah(net.abs());
      trailingColor = Colors.red.shade700;
    } else {
      trailingText = 'Lunas';
      trailingColor = colorScheme.onSurfaceVariant;
    }

    return Dismissible(
      key: ValueKey(summary.personName),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        color: Colors.red.shade400,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        onDelete();
        return false;
      },
      child: EntryRow(
        onTap: onTap,
        icon: Icons.person_outline,
        color: trailingColor,
        leading: Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: colorScheme.primaryContainer, borderRadius: BorderRadius.circular(13)),
          child: Text(initial, style: TextStyle(fontSize: 18, color: colorScheme.onPrimaryContainer)),
        ),
        title: summary.personName,
        subtitle: '$count transaksi',
        trailing: Text(trailingText, style: TextStyle(fontSize: 15, color: trailingColor)),
      ),
    );
  }
}

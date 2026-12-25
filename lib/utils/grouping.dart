import '../models/category_model.dart';
import '../models/transaction_model.dart';

/// A single row to display in a transaction list. Transactions that share
/// a `groupId` (e.g. a Grab fare + its auto-detected tip) are collapsed
/// into one entry so they read as a single trip in the UI.
class DisplayEntry {
  final List<TransactionModel> transactions;

  DisplayEntry(this.transactions);

  bool get isGroup => transactions.length > 1;

  /// The transaction whose icon/category/note represents the whole group
  /// — the Grab fare when there is one, since a trip's tip/admin-fee/
  /// minimum-fare-top-up legs share the same date and would otherwise end
  /// up first (and so become the shown icon/note) depending on sort
  /// order, which made the row's icon and text flicker between runs. The
  /// fare itself is identified by [TransactionModel.billedAmount] being
  /// set, not just by category — a cash trip billed below the minimum
  /// fare also books its top-up under the 'grab' category (in a
  /// different dompet), so category alone can't tell the two apart.
  /// Falls back to the first transaction for every other kind of group
  /// (e.g. a wallet transfer).
  TransactionModel get primary {
    for (final t in transactions) {
      if (t.categoryId == 'grab' && t.billedAmount != null) return t;
    }
    for (final t in transactions) {
      if (t.categoryId == 'grab') return t;
    }
    return transactions.first;
  }

  /// How many Grab trips this entry stands for — a slot entry covers
  /// several (see [TransactionModel.tripCount]); anything else counts as 1.
  int get tripCount => primary.tripCount ?? 1;

  /// Whether this is a Grab slot entry rather than a single trip.
  bool get isGrabSlot => primary.tripCount != null && !isGrabFood;

  /// Whether this is a GrabFood trip (counts one trip per delivery point).
  /// A single dompet's history can hold only the trip's side rows (bill,
  /// parking, coins), without the main one — those are recognised by their
  /// automatic note.
  bool get isGrabFood =>
      primary.foodData != null ||
      (groupLabel == 'Trip Grab' &&
          transactions.every((t) => t.billedAmount == null) &&
          transactions.any((t) => t.note?.contains('GrabFood') ?? false));

  /// Whether this belongs to one Grab trip. Its dompet transfers (bill,
  /// coins) may be hidden from the current list, so even a single visible
  /// row must be edited/deleted as the whole trip.
  bool get isGrabTrip => groupId != null && groupLabel == 'Trip Grab';

  /// One payment spread over several debts (see AssetProvider.payDebts).
  bool get isSplitPayment => isGroup && const {'piutang_lunas', 'bayar_utang'}.contains(primary.categoryId);

  /// Name shown for a grouped row, null when it isn't one. 'Trip Grab' is
  /// only the stored tag shared by every Grab row, never shown as is.
  String? get groupTitle {
    if (groupId == null) return null;
    if (groupLabel != 'Trip Grab') return groupLabel;
    return isGrabFood ? 'GrabFood' : 'GrabBike';
  }

  /// What [bundleByCategory] puts together: entries of one day with the same
  /// kind. Null for one that always stands alone.
  String? get bundleKind => isGrabTrip
      ? groupTitle
      : (isGroup || groupId != null ? null : '${primary.type.index} ${primary.categoryId}');

  DateTime get date => primary.date;
  String? get groupLabel => primary.groupLabel;
  String? get groupId => primary.groupId;

  /// Net of every transaction in the group — income added, expense
  /// subtracted — so a group that mixes the two (e.g. a Grab trip's fare
  /// and tip alongside its "Biaya Admin Grab" expense) nets out to the
  /// real bottom line instead of just summing every amount regardless of
  /// sign.
  double get totalAmount =>
      transactions.fold(0.0, (sum, t) => sum + (t.type == TxType.income ? t.amount : -t.amount));
}

/// Running costs of Grab work: BBM, and Makan or Servis recorded from the
/// Grab tab. Not tied to one trip.
bool isGrabRunningCost(TransactionModel t) =>
    t.categoryId == 'bensin_grab' ||
    (t.groupLabel == 'Trip Grab' && (t.categoryId == 'makan' || t.categoryId == 'servis'));

/// [transactions] must already be sorted (typically newest first).
List<DisplayEntry> groupTransactions(List<TransactionModel> transactions) {
  final Map<String, List<TransactionModel>> grouped = {};
  for (final t in transactions) {
    if (t.groupId != null) {
      grouped.putIfAbsent(t.groupId!, () => []).add(t);
    }
  }

  final result = <DisplayEntry>[];
  final seenGroups = <String>{};
  for (final t in transactions) {
    if (t.groupId != null) {
      if (seenGroups.contains(t.groupId)) continue;
      seenGroups.add(t.groupId!);
      result.add(DisplayEntry(grouped[t.groupId]!));
    } else {
      result.add(DisplayEntry([t]));
    }
  }
  return result;
}

/// Total Grab trips across [entries] — a slot entry counts as all the
/// trips it covers, every other entry as one.
int totalTrips(Iterable<DisplayEntry> entries) => entries.fold(0, (s, e) => s + e.tripCount);

/// Puts entries of one category on the same day together, at the place of
/// the first of them, e.g. four Jajan become one list of four. GrabBike and
/// GrabFood trips each go together too. Anything else (transfers, split
/// payments) stays on its own.
/// [entries] must be date-sorted. Only for display: nothing is stored.
List<List<DisplayEntry>> bundleByCategory(List<DisplayEntry> entries) {
  final bundles = <List<DisplayEntry>>[];
  final open = <(int, int, int, String), List<DisplayEntry>>{};
  for (final e in entries) {
    final kind = e.bundleKind;
    if (kind == null) {
      bundles.add([e]);
      continue;
    }
    final key = (e.date.year, e.date.month, e.date.day, kind);
    final bundle = open[key];
    if (bundle != null) {
      bundle.add(e);
    } else {
      bundles.add(open[key] = [e]);
    }
  }
  return bundles;
}

import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

/// What kind of instrument an investment is — only drives its icon and
/// color, never any math.
enum InvestmentKind { saham, reksadana, emas, crypto, deposito, lainnya }

extension InvestmentKindInfo on InvestmentKind {
  String get label => switch (this) {
        InvestmentKind.saham => 'Saham',
        InvestmentKind.reksadana => 'Reksa Dana',
        InvestmentKind.emas => 'Emas',
        InvestmentKind.crypto => 'Crypto',
        InvestmentKind.deposito => 'Deposito',
        InvestmentKind.lainnya => 'Lainnya',
      };

  IconData get icon => switch (this) {
        InvestmentKind.saham => Icons.candlestick_chart,
        InvestmentKind.reksadana => Icons.pie_chart,
        InvestmentKind.emas => Icons.diamond,
        InvestmentKind.crypto => Icons.currency_bitcoin,
        InvestmentKind.deposito => Icons.account_balance,
        InvestmentKind.lainnya => Icons.savings,
      };

  Color get color => switch (this) {
        InvestmentKind.saham => const Color(0xFF1565C0),
        InvestmentKind.reksadana => const Color(0xFF6A1B9A),
        InvestmentKind.emas => const Color(0xFFF9A825),
        InvestmentKind.crypto => const Color(0xFFEF6C00),
        InvestmentKind.deposito => const Color(0xFF00897B),
        InvestmentKind.lainnya => const Color(0xFF37474F),
      };
}

/// One line in an investment's timeline:
/// - [deposit]: money moved in from a dompet (modal / top-up);
/// - [withdraw]: money taken back out to a dompet;
/// - [valuation]: "on this date it was worth X" — the only kind that
///   doesn't move any dompet, it just records how the value changed.
enum InvestmentEntryKind { deposit, withdraw, valuation }

class InvestmentEntry {
  final String id;
  final InvestmentEntryKind kind;

  /// Deposit/withdraw: the money moved. Valuation: the total value of the
  /// investment on [date].
  final double amount;
  final DateTime date;
  final String? note;

  /// Deposit/withdraw only — which dompet the money came from / went to,
  /// and the (isTransfer) wallet transaction booked for it, so deleting
  /// this entry also undoes its effect on the dompet.
  final String? walletId;
  final String? transactionId;

  const InvestmentEntry({
    required this.id,
    required this.kind,
    required this.amount,
    required this.date,
    this.note,
    this.walletId,
    this.transactionId,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.index,
        'amount': amount,
        'date': date.millisecondsSinceEpoch,
        'note': note,
        'walletId': walletId,
        'transactionId': transactionId,
      };

  factory InvestmentEntry.fromMap(Map m) => InvestmentEntry(
        id: m['id'] as String,
        kind: InvestmentEntryKind.values[m['kind'] as int],
        amount: (m['amount'] as num).toDouble(),
        date: DateTime.fromMillisecondsSinceEpoch(m['date'] as int),
        note: m['note'] as String?,
        walletId: m['walletId'] as String?,
        transactionId: m['transactionId'] as String?,
      );
}

/// A point on an investment's value-over-time line, after replaying every
/// entry up to that moment.
class InvestmentPoint {
  final DateTime date;
  final double value;
  const InvestmentPoint(this.date, this.value);
}

/// An investment the user moves money into (Bibit, saham, emas, ...).
/// Its value is never typed in directly — it's replayed from [entries]:
/// deposits add to the value, withdrawals subtract, and a valuation sets
/// it to whatever the user saw in their app on that date. Profit is then
/// simply "what it's worth + what I already took out - what I put in".
class InvestmentModel extends HiveObject {
  String id;
  String name;
  InvestmentKind kind;
  DateTime createdAt;
  String? note;
  List<InvestmentEntry> entries;

  InvestmentModel({
    required this.id,
    required this.name,
    required this.kind,
    required this.createdAt,
    this.note,
    List<InvestmentEntry>? entries,
  }) : entries = entries ?? [];

  /// Oldest day first; entries on the same day keep their insertion order,
  /// so a deposit and a valuation on one date replay as they were added.
  /// The time of day is ignored on purpose: a back-dated entry only carries
  /// the time it was typed in, which says nothing about its real order.
  List<InvestmentEntry> get sortedEntries {
    final indexed = entries.asMap().entries.toList()
      ..sort((a, b) {
        final c = _dayOf(a.value.date).compareTo(_dayOf(b.value.date));
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Why [candidate] can't be this investment's entries, or null when it's
  /// fine. Without this, a history that takes out more than was there (or
  /// has a value before any money went in) would show up as fake profit.
  String? problemWith(List<InvestmentEntry> candidate) {
    final sorted = InvestmentModel(id: id, name: name, kind: kind, createdAt: createdAt, entries: candidate).sortedEntries;
    if (sorted.isEmpty) return null;
    if (sorted.first.kind != InvestmentEntryKind.deposit) return 'Tanggal sebelum modal awal';
    var value = 0.0;
    for (final e in sorted) {
      switch (e.kind) {
        case InvestmentEntryKind.deposit:
          value += e.amount;
        case InvestmentEntryKind.withdraw:
          // Half a rupiah of slack: amounts are typed in whole rupiah.
          if (e.amount > value + 0.5) return 'Penarikan melebihi nilai pada tanggal itu';
          value -= e.amount;
        case InvestmentEntryKind.valuation:
          value = e.amount;
      }
      if (value < 0) value = 0;
    }
    return null;
  }

  /// The value right after each entry, oldest first.
  List<InvestmentPoint> get valueHistory {
    var value = 0.0;
    final points = <InvestmentPoint>[];
    for (final e in sortedEntries) {
      switch (e.kind) {
        case InvestmentEntryKind.deposit:
          value += e.amount;
        case InvestmentEntryKind.withdraw:
          value -= e.amount;
        case InvestmentEntryKind.valuation:
          value = e.amount;
      }
      if (value < 0) value = 0;
      points.add(InvestmentPoint(e.date, value));
    }
    return points;
  }

  double get currentValue {
    final h = valueHistory;
    return h.isEmpty ? 0 : h.last.value;
  }

  double get totalDeposited =>
      entries.where((e) => e.kind == InvestmentEntryKind.deposit).fold(0.0, (s, e) => s + e.amount);

  double get totalWithdrawn =>
      entries.where((e) => e.kind == InvestmentEntryKind.withdraw).fold(0.0, (s, e) => s + e.amount);

  /// Money still "in" the investment from the user's own pocket — what was
  /// put in minus what was already taken back out (never below 0).
  double get netCapital => (totalDeposited - totalWithdrawn).clamp(0.0, double.infinity);

  /// Total gain/loss so far, realized (already withdrawn) and not.
  double get profit => currentValue + totalWithdrawn - totalDeposited;

  /// [profit] as a percentage of everything ever put in.
  double get profitPercent => totalDeposited <= 0 ? 0 : profit / totalDeposited * 100;

  /// Fully withdrawn — nothing left in it, but its history is kept.
  bool get isClosed => entries.isNotEmpty && currentValue <= 0;
}

class InvestmentModelAdapter extends TypeAdapter<InvestmentModel> {
  @override
  final int typeId = 4;

  @override
  InvestmentModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return InvestmentModel(
      id: fields[0] as String,
      name: fields[1] as String,
      kind: InvestmentKind.values[fields[2] as int],
      createdAt: DateTime.fromMillisecondsSinceEpoch(fields[3] as int),
      note: fields[4] as String?,
      entries: (fields[5] as List?)?.map((e) => InvestmentEntry.fromMap(e as Map)).toList() ?? [],
    );
  }

  @override
  void write(BinaryWriter writer, InvestmentModel obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.kind.index)
      ..writeByte(3)
      ..write(obj.createdAt.millisecondsSinceEpoch)
      ..writeByte(4)
      ..write(obj.note)
      ..writeByte(5)
      ..write(obj.entries.map((e) => e.toMap()).toList());
  }
}

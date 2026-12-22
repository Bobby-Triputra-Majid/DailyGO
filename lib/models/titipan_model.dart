import 'package:hive/hive.dart';

/// One "Sudah di-TF" — part (or all) of a titipan passed on to whoever it
/// was meant for.
class TitipanForward {
  final String id;
  final double amount;
  final DateTime date;
  final String walletId;

  /// The isTransfer "Titipan Keluar" row that took this out of [walletId].
  final String transactionId;

  const TitipanForward({
    required this.id,
    required this.amount,
    required this.date,
    required this.walletId,
    required this.transactionId,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'amount': amount,
        'date': date.millisecondsSinceEpoch,
        'walletId': walletId,
        'transactionId': transactionId,
      };

  factory TitipanForward.fromMap(Map m) => TitipanForward(
        id: m['id'] as String,
        amount: (m['amount'] as num).toDouble(),
        date: DateTime.fromMillisecondsSinceEpoch(m['date'] as int),
        walletId: m['walletId'] as String,
        transactionId: m['transactionId'] as String,
      );
}

/// Someone else's money that landed in one of the user's dompets only to
/// be passed on ("nitip transfer"). Stays in the Titipan list until every
/// rupiah of it has been forwarded. Neither side ever counts as
/// Pemasukan/Pengeluaran — both wallet rows are isTransfer.
class TitipanModel extends HiveObject {
  String id;
  String personName;
  double amount;
  DateTime date;
  String walletId;
  String? note;

  /// The isTransfer "Titipan Masuk" row that put [amount] into [walletId].
  String transactionId;
  List<TitipanForward> forwards;

  TitipanModel({
    required this.id,
    required this.personName,
    required this.amount,
    required this.date,
    required this.walletId,
    required this.transactionId,
    this.note,
    List<TitipanForward>? forwards,
  }) : forwards = forwards ?? [];

  double get forwarded => forwards.fold(0.0, (s, f) => s + f.amount);
  double get remaining => (amount - forwarded).clamp(0.0, amount);
  bool get isDone => remaining <= 0;

  /// When it was fully passed on — the last forward's date.
  DateTime? get doneDate => isDone && forwards.isNotEmpty ? forwards.last.date : null;
}

class TitipanModelAdapter extends TypeAdapter<TitipanModel> {
  @override
  final int typeId = 5;

  @override
  TitipanModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return TitipanModel(
      id: fields[0] as String,
      personName: fields[1] as String,
      amount: fields[2] as double,
      date: DateTime.fromMillisecondsSinceEpoch(fields[3] as int),
      walletId: fields[4] as String,
      note: fields[5] as String?,
      transactionId: fields[6] as String,
      forwards: (fields[7] as List?)?.map((e) => TitipanForward.fromMap(e as Map)).toList() ?? [],
    );
  }

  @override
  void write(BinaryWriter writer, TitipanModel obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.personName)
      ..writeByte(2)
      ..write(obj.amount)
      ..writeByte(3)
      ..write(obj.date.millisecondsSinceEpoch)
      ..writeByte(4)
      ..write(obj.walletId)
      ..writeByte(5)
      ..write(obj.note)
      ..writeByte(6)
      ..write(obj.transactionId)
      ..writeByte(7)
      ..write(obj.forwards.map((f) => f.toMap()).toList());
  }
}

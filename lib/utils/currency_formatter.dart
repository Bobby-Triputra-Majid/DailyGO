import 'package:intl/intl.dart';

final NumberFormat _plainFormat = NumberFormat.decimalPattern('id_ID');

String formatRupiah(num value, {bool withSymbol = true}) {
  final formatted = _plainFormat.format(value.round());
  return withSymbol ? 'Rp $formatted' : formatted;
}

/// Thousands-separated digits only, no "Rp" prefix. Used to prefill
/// editable amount fields.
String formatPlainThousands(num value) => _plainFormat.format(value.round());

final NumberFormat _percentFormat = NumberFormat('#,##0.00', 'id_ID');

/// Signed percentage in Indonesian style, e.g. "+4,25%" / "-1,50%".
String formatPercent(double value) {
  final sign = value > 0 ? '+' : (value < 0 ? '-' : '');
  return '$sign${_percentFormat.format(value.abs())}%';
}

/// Signed Rupiah, e.g. "+Rp 120.000" / "-Rp 5.000".
String formatSignedRupiah(double value) {
  final sign = value > 0 ? '+' : (value < 0 ? '-' : '');
  return '$sign${formatRupiah(value.abs())}';
}

/// "1,2jt" / "350rb" — for chart axes with no room for full Rupiah.
String compactRupiah(double v) {
  final a = v.abs();
  final sign = v < 0 ? '-' : '';
  if (a >= 1e9) return '$sign${(a / 1e9).toStringAsFixed(1).replaceAll('.', ',')}M';
  if (a >= 1e6) return '$sign${(a / 1e6).toStringAsFixed(1).replaceAll('.', ',')}jt';
  if (a >= 1e3) return '$sign${(a / 1e3).toStringAsFixed(0)}rb';
  return '$sign${a.toStringAsFixed(0)}';
}

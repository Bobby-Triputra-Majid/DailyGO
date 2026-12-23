import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Longest amount that can be typed (999 triliun) — beyond this the number
/// no longer fits an int/double exactly.
const int _maxDigits = 15;

class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  final NumberFormat _formatter = NumberFormat.decimalPattern('id_ID');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digitsOnly = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) {
      return newValue.copyWith(text: '');
    }
    if (digitsOnly.length > _maxDigits) return oldValue;
    final number = int.parse(digitsOnly);
    final newText = _formatter.format(number);
    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
  }
}

double parseFormattedAmount(String text) {
  final digitsOnly = text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digitsOnly.isEmpty) return 0;
  return double.parse(digitsOnly);
}

/// Appends "000" to whatever digits are already typed — e.g. "7" becomes
/// "7000" in one tap — so a round number doesn't need three extra key
/// presses on the plain numeric keyboard.
void appendThreeZeros(TextEditingController controller) {
  final digits = controller.text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty || digits.length + 3 > _maxDigits) return;
  final newText = NumberFormat.decimalPattern('id_ID').format(int.parse('${digits}000'));
  controller.value = TextEditingValue(text: newText, selection: TextSelection.collapsed(offset: newText.length));
}

class AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final FocusNode? focusNode;

  const AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.onChanged,
    this.autofocus = false,
    this.focusNode,
  });

  void _addThreeZeros() {
    appendThreeZeros(controller);
    onChanged?.call(controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      inputFormatters: [ThousandsSeparatorInputFormatter()],
      onChanged: onChanged,
      style: const TextStyle(fontSize: 18),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint ?? '0',
        prefixText: 'Rp ',
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Align(
            alignment: Alignment.centerRight,
            widthFactor: 1,
            child: TextButton(
              onPressed: _addThreeZeros,
              style: TextButton.styleFrom(minimumSize: Size.zero, padding: const EdgeInsets.symmetric(horizontal: 10)),
              child: const Text('000'),
            ),
          ),
        ),
      ),
    );
  }
}

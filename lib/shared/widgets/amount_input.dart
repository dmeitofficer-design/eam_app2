// lib/shared/widgets/amount_input.dart

import 'package:flutter/services.dart';

/// Only an amount can be typed: digits and one point, up to 2 decimals. The
/// commas of a pasted "1,234.50" are dropped.
class AmountInput extends TextInputFormatter {
  const AmountInput();
  static final _amount = RegExp(r'^\d{0,12}(\.\d{0,2})?$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue next) {
    final text = next.text.replaceAll(RegExp(r'[,\s]'), '');
    if (!_amount.hasMatch(text)) {
      // An amount filled in with more decimals can still be deleted.
      final deleting = text.length < old.text.length && RegExp(r'^[\d.]*$').hasMatch(text);
      return deleting ? next : old;
    }
    return text == next.text
        ? next
        : TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

const amountKeyboard = TextInputType.numberWithOptions(decimal: true);

/// Taka typed by the user -> paisa; null when nothing (or only a point) is typed.
int? parsePaisa(String s) {
  final v = double.tryParse(s.replaceAll(',', '').trim());
  return v == null ? null : (v * 100).round();
}

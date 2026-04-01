import 'package:flutter/services.dart';

/// Formata a digitação para CNPJ no padrão 00.000.000/0000-00
class CnpjInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    var result = '';
    for (var i = 0; i < digits.length && i < 14; i++) {
      result += digits[i];
      if (i == 1 || i == 4) result += '.';
      if (i == 7) result += '/';
      if (i == 11) result += '-';
    }
    return TextEditingValue(text: result, selection: TextSelection.collapsed(offset: result.length));
  }
}

/// Formata a digitação para CPF no padrão 000.000.000-00
class CpfInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    var result = '';
    for (var i = 0; i < digits.length && i < 11; i++) {
      result += digits[i];
      if (i == 2 || i == 5) result += '.';
      if (i == 8) result += '-';
    }
    return TextEditingValue(text: result, selection: TextSelection.collapsed(offset: result.length));
  }
}

/// Formata a digitação para CEP no padrão 00000-000
class CepInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    var result = '';
    for (var i = 0; i < digits.length && i < 8; i++) {
      result += digits[i];
      if (i == 4) result += '-';
    }
    return TextEditingValue(text: result, selection: TextSelection.collapsed(offset: result.length));
  }
}

/// Formata número do cartão no padrão "0000 0000 0000 0000".
///
/// Mantém apenas dígitos e insere um espaço a cada 4 dígitos.
class CreditCardNumberInputFormatter extends TextInputFormatter {
  const CreditCardNumberInputFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final buffer = StringBuffer();
    for (int i = 0; i < digits.length && i < 19; i++) {
      if (i != 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(digits[i]);
    }
    final result = buffer.toString();
    return TextEditingValue(text: result, selection: TextSelection.collapsed(offset: result.length));
  }
}

/// Utilitário: retorna apenas os dígitos
String onlyDigits(String input) => input.replaceAll(RegExp(r'\D'), '');

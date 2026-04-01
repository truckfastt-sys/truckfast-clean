import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Resultado de uma consulta de CEP.
class CepResult {
  final String cep;
  final String logradouro;
  final String bairro;
  final String cidade;
  final String uf;

  const CepResult({
    required this.cep,
    required this.logradouro,
    required this.bairro,
    required this.cidade,
    required this.uf,
  });
}

class CepService {
  /// Faz a busca do CEP no ViaCEP. Retorna [CepResult] ou lança [Exception].
  static Future<CepResult> fetch(String cepDigits) async {
    final digits = cepDigits.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 8) {
      throw ArgumentError('CEP inválido');
    }
    final uri = Uri.parse('https://viacep.com.br/ws/$digits/json/');
    try {
      final res = await http.get(uri);
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final data = json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      if (data['erro'] == true) throw Exception('CEP não encontrado');
      return CepResult(
        cep: (data['cep'] as String?) ?? _formatCep(digits),
        logradouro: (data['logradouro'] as String?) ?? '',
        bairro: (data['bairro'] as String?) ?? '',
        cidade: (data['localidade'] as String?) ?? '',
        uf: ((data['uf'] as String?) ?? '').toUpperCase(),
      );
    } catch (e) {
      debugPrint('CepService.fetch error: $e');
      rethrow;
    }
  }

  static String _formatCep(String d) => '${d.substring(0, 5)}-${d.substring(5)}';
}

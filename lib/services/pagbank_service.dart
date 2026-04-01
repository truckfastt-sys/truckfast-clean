import 'package:cloud_functions/cloud_functions.dart' as fbfn;
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart';
import 'dart:convert';

/// Service responsável por chamar a Cloud Function `createPix`.
///
/// Importante: a function é *callable* e exige autenticação (request.auth).
class PagBankService {
  PagBankService({fbfn.FirebaseFunctions? functions})
      : _functions = functions ?? fbfn.FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  final fbfn.FirebaseFunctions _functions;

  /// Extrai o código Pix "copia e cola" (BR Code / EMV), geralmente algo que
  /// começa com `000201...`.
  ///
  /// O PagBank pode retornar o código em caminhos diferentes dependendo do
  /// endpoint/forma de pagamento. Exemplos comuns:
  /// - `result.response.qr_codes[0].text`
  /// - `result.response.charges[0].payment_method.pix.qr_codes[0].text`
  /// - `result.response.charges[0].payment_method.qr_codes[0].text`
  ///
  /// Retorna `null` se não encontrar.
  static String? tryExtractPixCopyPasteCode(Map<String, dynamic> resp) {
    try {
      Map? _tryParseMap(dynamic value) {
        if (value is Map) return value;
        if (value is String) {
          try {
            final decoded = jsonDecode(value);
            if (decoded is Map) return decoded;
          } catch (_) {
            return null;
          }
        }
        return null;
      }

      // Algumas functions retornam no formato { result: { ... } }, outras podem
      // retornar diretamente o corpo. Suportamos os dois.
      final dynamic rootDynamic = resp['result'] ?? resp;
      final Map? root = _tryParseMap(rootDynamic);
      if (root == null) return null;

      final dynamic responseDynamic = root['response'] ?? root;
      final Map? response = _tryParseMap(responseDynamic);
      if (response == null) return null;

      String? fromDirectQrCodes(Map response) {
        final qrCodes = response['qr_codes'];
        if (qrCodes is! List || qrCodes.isEmpty) return null;
        final first = qrCodes.first;
        if (first is! Map) return null;
        final text = first['text'] ?? first['emv'];
        if (text is! String) return null;
        final trimmed = text.trim();
        return trimmed.isEmpty ? null : trimmed;
      }

      // 1) Tentativa direta: result.response.qr_codes
      // Importante: aqui a gente NÃO exige a heurística do BR Code, porque o
      // usuário explicitamente precisa do `qr_codes[0].text` para copiar.
      final direct = fromDirectQrCodes(response);
      if (direct != null) return direct;

      // 2) Tentativa via charges[0].payment_method[.pix].qr_codes
      final charges = response['charges'];
      if (charges is List && charges.isNotEmpty) {
        final firstCharge = charges.first;
        if (firstCharge is Map) {
          final pm = firstCharge['payment_method'];
          if (pm is Map) {
            final pix = pm['pix'];
            if (pix is Map) {
              final code = fromDirectQrCodes(pix);
              if (code != null) return code;
            }
            final code = fromDirectQrCodes(pm);
            if (code != null) return code;
          }
        }
      }

      // 3) Fallback 1: busca recursiva por qualquer nó que contenha `qr_codes`.
      final fromAnyQrCodes = _deepSearchForQrCodes(response);
      if (fromAnyQrCodes != null) return fromAnyQrCodes;

      // 4) Fallback 2: busca recursiva por "text"/"emv" que pareça BR Code.
      return _deepSearchForPixEmv(response);
    } catch (_) {
      return null;
    }
  }

  static String? _deepSearchForQrCodes(Object? node, {int depth = 0}) {
    if (node == null) return null;
    if (depth > 12) return null;

    String? fromDirectQrCodes(Map response) {
      final qrCodes = response['qr_codes'];
      if (qrCodes is! List || qrCodes.isEmpty) return null;
      final first = qrCodes.first;
      if (first is! Map) return null;
      final text = first['text'] ?? first['emv'];
      if (text is! String) return null;
      final trimmed = text.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    if (node is Map) {
      // Se esse próprio Map tem qr_codes, tenta extrair.
      final direct = fromDirectQrCodes(node);
      if (direct != null) return direct;

      for (final entry in node.entries) {
        final found = _deepSearchForQrCodes(entry.value, depth: depth + 1);
        if (found != null) return found;
      }
      return null;
    }

    if (node is List) {
      for (final item in node) {
        final found = _deepSearchForQrCodes(item, depth: depth + 1);
        if (found != null) return found;
      }
      return null;
    }

    return null;
  }

  static bool _looksLikePixEmv(String? value) {
    if (value == null) return false;
    final v = value.trim();
    if (v.isEmpty) return false;
    // A maioria dos BR Codes começa com 000201. Aceitamos também se for longo.
    return v.startsWith('000201') || v.length >= 60;
  }

  static String? _deepSearchForPixEmv(Object? node, {int depth = 0}) {
    if (node == null) return null;
    if (depth > 12) return null;

    if (node is String) return _looksLikePixEmv(node) ? node.trim() : null;

    if (node is Map) {
      for (final entry in node.entries) {
        final key = entry.key;
        final value = entry.value;

        if (key is String && (key == 'text' || key == 'emv')) {
          if (value is String && _looksLikePixEmv(value)) return value.trim();
        }

        final found = _deepSearchForPixEmv(value, depth: depth + 1);
        if (found != null) return found;
      }
      return null;
    }

    if (node is List) {
      for (final item in node) {
        final found = _deepSearchForPixEmv(item, depth: depth + 1);
        if (found != null) return found;
      }
      return null;
    }

    return null;
  }

  Future<Map<String, dynamic>> createPix({required Map<String, dynamic> payload}) async {
    final user = fb_auth.FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Usuário não autenticado. Faça login para gerar o Pix.');

    try {
      final callable = _functions.httpsCallable('createPix');
      final result = await callable.call(<String, dynamic>{'payload': payload});
      final data = result.data;
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      throw Exception('Resposta inválida da função createPix.');
    } on fbfn.FirebaseFunctionsException catch (e) {
      debugPrint('PagBankService.createPix FirebaseFunctionsException: code=${e.code} message=${e.message} details=${e.details}');
      String detailsText = '';
      try {
        if (e.details != null) detailsText = ' details=${jsonEncode(e.details)}';
      } catch (_) {
        detailsText = ' details=${e.details}';
      }
      throw Exception('${e.message ?? 'Falha ao chamar createPix (${e.code}).'}$detailsText');
    } catch (e) {
      debugPrint('PagBankService.createPix unexpected error: $e');
      rethrow;
    }
  }

  /// Cloud Function: `getCardPublicKey`.
  ///
  /// Retorna o JSON do PagBank (ex.: `{ public_key: "..." }`).
  Future<Map<String, dynamic>> getCardPublicKey() async {
    final user = fb_auth.FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Usuário não autenticado. Faça login para gerar a chave pública.');

    try {
      final callable = _functions.httpsCallable('getCardPublicKey');
      final result = await callable.call(<String, dynamic>{});
      final data = result.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw Exception('Resposta inválida da função getCardPublicKey.');
    } on fbfn.FirebaseFunctionsException catch (e) {
      debugPrint('PagBankService.getCardPublicKey FirebaseFunctionsException: code=${e.code} message=${e.message} details=${e.details}');
      throw Exception(e.message ?? 'Falha ao chamar getCardPublicKey (${e.code}).');
    } catch (e) {
      debugPrint('PagBankService.getCardPublicKey unexpected error: $e');
      rethrow;
    }
  }

  /// Cloud Function: `createCardOrder`.
  ///
  /// Espera receber o payload completo do pedido (Order) já com
  /// `charges[0].payment_method.card.encrypted` preenchido.
  Future<Map<String, dynamic>> createCardOrder({required Map<String, dynamic> payload}) async {
    final user = fb_auth.FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Usuário não autenticado. Faça login para pagar com cartão.');

    try {
      final callable = _functions.httpsCallable('createCardOrder');
      final result = await callable.call(<String, dynamic>{'payload': payload});
      final data = result.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw Exception('Resposta inválida da função createCardOrder.');
    } on fbfn.FirebaseFunctionsException catch (e) {
      debugPrint('PagBankService.createCardOrder FirebaseFunctionsException: code=${e.code} message=${e.message} details=${e.details}');
      String detailsText = '';
      try {
        if (e.details != null) {
          detailsText = ' details=${jsonEncode(e.details)}';
        }
      } catch (_) {
        detailsText = ' details=${e.details}';
      }
      throw Exception('${e.message ?? 'Falha ao chamar createCardOrder (${e.code}).'}$detailsText');
    } catch (e) {
      debugPrint('PagBankService.createCardOrder unexpected error: $e');
      rethrow;
    }
  }

  /// Cloud Function: `calculateCardFees`.
  ///
  /// Calcula opções de parcelamento para cartão com base no valor (em centavos)
  /// e no BIN (primeiros 6 dígitos do cartão).
  Future<Map<String, dynamic>> calculateCardFees({
    required int valueCents,
    required String creditCardBin,
    int maxInstallments = 12,
    int maxInstallmentsNoInterest = 3,
  }) async {
    final user = fb_auth.FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Usuário não autenticado. Faça login para simular parcelas.');

    try {
      final callable = _functions.httpsCallable('calculateCardFees');
      final result = await callable.call(<String, dynamic>{
        'value': valueCents,
        'max_installments': maxInstallments,
        'max_installments_no_interest': maxInstallmentsNoInterest,
        'credit_card_bin': creditCardBin,
      });
      final data = result.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw Exception('Resposta inválida da função calculateCardFees.');
    } on fbfn.FirebaseFunctionsException catch (e) {
      debugPrint('PagBankService.calculateCardFees FirebaseFunctionsException: code=${e.code} message=${e.message} details=${e.details}');
      String detailsText = '';
      try {
        if (e.details != null) detailsText = ' details=${jsonEncode(e.details)}';
      } catch (_) {
        detailsText = ' details=${e.details}';
      }
      throw Exception('${e.message ?? 'Falha ao chamar calculateCardFees (${e.code}).'}$detailsText');
    } catch (e) {
      debugPrint('PagBankService.calculateCardFees unexpected error: $e');
      rethrow;
    }
  }
}

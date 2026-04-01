import 'package:flutter/foundation.dart';

/// Uma opção de parcelamento retornada pelo endpoint `charges/fees/calculate`.
@immutable
class PagBankInstallmentOption {
  const PagBankInstallmentOption({
    required this.quantity,
    this.installmentAmountCents,
    this.totalAmountCents,
    this.interestFree,
    this.buyerInterestTotalCents,
    this.buyerInterestInstallments,
  });

  final int quantity;
  final int? installmentAmountCents;
  final int? totalAmountCents;
  final bool? interestFree;
  /// Taxa/juros total (em centavos) repassada ao comprador.
  ///
  /// Vem do bloco `amount.fees.buyer.interest.total` do endpoint
  /// `charges/fees/calculate`.
  final int? buyerInterestTotalCents;

  /// Número de parcelas sobre as quais o comprador pagará juros.
  ///
  /// Vem do bloco `amount.fees.buyer.interest.installments`.
  final int? buyerInterestInstallments;

  static int? _asInt(dynamic v) {
    if (v is Map) {
      // PagBank costuma retornar totais como `amount: { value: 450000, currency: 'BRL' }`.
      final dynamic inner = v['value'] ?? v['amount'] ?? v['total'] ?? v['installment_value'] ?? v['installmentValue'];
      if (!identical(inner, v)) return _asInt(inner);
    }
    if (v is int) return v;
    if (v is double) return v.round();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static bool? _asBool(dynamic v) {
    if (v is bool) return v;
    if (v is String) {
      final s = v.trim().toLowerCase();
      if (s == 'true') return true;
      if (s == 'false') return false;
    }
    return null;
  }

  static PagBankInstallmentOption? tryFromMap(Map<dynamic, dynamic> m) {
    final q = _asInt(m['installments'] ?? m['quantity'] ?? m['installment'] ?? m['installment_quantity']);
    if (q == null || q < 1) return null;

    // Preferimos `installment_value` (campo oficial do endpoint) e só depois caímos em heurísticas.
    // Importante: não podemos usar `m['amount']` diretamente no `??` porque ele é um Map e “bloqueia”
    // o fallback para `installment_value`.
    final installmentAmount = _asInt(
      m['installment_value'] ??
          m['installmentValue'] ??
          m['installment_amount'] ??
          m['installmentAmount'] ??
          m['per_installment'] ??
          m['perInstallment'] ??
          m['value'],
    );

    // Total do plano normalmente vem em `amount.value`.
    final totalAmount = _asInt(
      m['total_amount'] ?? m['totalAmount'] ?? m['total'] ?? m['total_value'] ?? m['amount'],
    );
    final noInterest = _asBool(m['interest_free'] ?? m['no_interest'] ?? m['without_interest']);

    // Alguns retornos trazem explicitamente a taxa a ser repassada ao comprador
    // no bloco `amount.fees.buyer.interest`.
    int? interestTotal;
    int? interestInstallments;
    try {
      final dynamic amountNode = m['amount'];
      if (amountNode is Map) {
        final dynamic fees = amountNode['fees'];
        if (fees is Map) {
          final dynamic buyer = fees['buyer'];
          if (buyer is Map) {
            final dynamic interest = buyer['interest'];
            if (interest is Map) {
              interestTotal = _asInt(interest['total']);
              interestInstallments = _asInt(interest['installments']);
            }
          }
        }
      }
    } catch (_) {}

    return PagBankInstallmentOption(
      quantity: q,
      installmentAmountCents: installmentAmount,
      totalAmountCents: totalAmount,
      interestFree: noInterest,
      buyerInterestTotalCents: interestTotal,
      buyerInterestInstallments: interestInstallments,
    );
  }
}

/// Parser resiliente (heurístico) para extrair opções de parcela do retorno do
/// PagBank `charges/fees/calculate`.
class PagBankInstallmentsParser {
  static List<PagBankInstallmentOption> tryParse(Map<String, dynamic> resp) {
    try {
      final dynamic root = resp['response'] ?? resp['result'] ?? resp;
      final found = _deepFindInstallments(root);
      if (found == null) return const [];

      final options = <PagBankInstallmentOption>[];
      for (final item in found) {
        if (item is Map) {
          final opt = PagBankInstallmentOption.tryFromMap(item);
          if (opt != null) options.add(opt);
        }
      }
      options.sort((a, b) => a.quantity.compareTo(b.quantity));
      return options;
    } catch (_) {
      return const [];
    }
  }

  static List<dynamic>? _deepFindInstallments(dynamic node, {int depth = 0}) {
    if (node == null) return null;
    if (depth > 12) return null;

    // Padrões comuns.
    if (node is Map) {
      for (final key in const ['installments', 'installment_options', 'options', 'simulation', 'installment_plans']) {
        final v = node[key];
        if (v is List && v.isNotEmpty && v.first is Map) {
          // Se a lista já parece conter as parcelas, retornamos.
          final maybe = PagBankInstallmentOption.tryFromMap(v.first as Map);
          if (maybe != null) return v;
        }
      }

      // Alguns retornos podem vir como payment_methods -> CREDIT_CARD -> installments
      final pm = node['payment_methods'] ?? node['paymentMethods'];
      if (pm is List) {
        for (final item in pm) {
          final found = _deepFindInstallments(item, depth: depth + 1);
          if (found != null) return found;
        }
      }

      for (final entry in node.entries) {
        final found = _deepFindInstallments(entry.value, depth: depth + 1);
        if (found != null) return found;
      }
      return null;
    }

    if (node is List) {
      for (final item in node) {
        final found = _deepFindInstallments(item, depth: depth + 1);
        if (found != null) return found;
      }
      return null;
    }

    return null;
  }
}

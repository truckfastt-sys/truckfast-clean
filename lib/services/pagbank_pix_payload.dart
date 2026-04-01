import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:truckfastapp/models/client.dart';

/// Helper para montar o payload (JSON) da criação de cobrança Pix no PagBank.
///
/// Importante: este arquivo **não** faz chamada HTTP. Ele apenas constrói o Map
/// no formato esperado pela API.
class PagBankPixPayload {
  static Map<String, dynamic> build({
    required String referenceId,
    required String itemName,
    required int quantity,
    required int unitAmountCents,
    Client? client,
    DateTime? expiration,
    List<String> notificationUrls = const <String>[],
  }) {
    final exp = _formatIso8601WithOffset(expiration ?? DateTime.now().toLocal().add(const Duration(minutes: 30)));
    final customer = _buildCustomer(client);
    final shipping = _buildShipping(client);

    return {
      'reference_id': referenceId,
      if (customer != null) 'customer': customer,
      'items': [
        {
          'name': itemName,
          'quantity': max(1, quantity),
          'unit_amount': max(0, unitAmountCents),
        },
      ],
      'qr_codes': [
        {
          'amount': {'value': max(0, unitAmountCents) * max(1, quantity)},
          'expiration_date': exp,
        },
      ],
      if (shipping != null) 'shipping': shipping,
      if (notificationUrls.isNotEmpty) 'notification_urls': notificationUrls,
    };
  }

  static Map<String, dynamic>? _buildCustomer(Client? client) {
    if (client == null) return null;

    final name = client.name.trim();
    final email = client.email.trim();
    final taxId = _digitsOnly(client.document ?? '');
    final phoneDigits = _digitsOnly(client.phone ?? '');

    Map<String, dynamic>? phone;
    if (phoneDigits.length >= 10) {
      final area = phoneDigits.substring(0, 2);
      final number = phoneDigits.substring(2);
      phone = {
        'country': '55',
        'area': area,
        'number': number,
        'type': 'MOBILE',
      };
    }

    final out = <String, dynamic>{
      if (name.isNotEmpty) 'name': name,
      if (email.isNotEmpty) 'email': email,
      if (taxId.isNotEmpty) 'tax_id': taxId,
      if (phone != null) 'phones': [phone],
    };
    return out.isEmpty ? null : out;
  }

  static Map<String, dynamic>? _buildShipping(Client? client) {
    final addr = client?.addressData;
    if (addr == null) return null;

    final postalCode = _digitsOnly(addr.cep ?? '');
    final regionCode = (addr.uf ?? '').trim().toUpperCase();

    final address = <String, dynamic>{
      if ((addr.logradouro ?? '').trim().isNotEmpty) 'street': (addr.logradouro ?? '').trim(),
      if ((addr.numero ?? '').trim().isNotEmpty) 'number': (addr.numero ?? '').trim(),
      if ((addr.complemento ?? '').trim().isNotEmpty) 'complement': (addr.complemento ?? '').trim(),
      if ((addr.bairro ?? '').trim().isNotEmpty) 'locality': (addr.bairro ?? '').trim(),
      if ((addr.cidade ?? '').trim().isNotEmpty) 'city': (addr.cidade ?? '').trim(),
      if (regionCode.isNotEmpty) 'region_code': regionCode,
      'country': 'BRA',
      if (postalCode.isNotEmpty) 'postal_code': postalCode,
    };

    if (address.isEmpty) return null;
    return {'address': address};
  }

  static String _digitsOnly(String input) => input.replaceAll(RegExp(r'\D'), '');

  /// PagBank exige ISO-8601 com timezone no formato `YYYY-MM-DDThh:mm:ssTZD`.
  /// Ex.: `2021-08-29T20:15:59-03:00`.
  static String _formatIso8601WithOffset(DateTime dateTime) {
    final dt = dateTime.toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');

    final off = dt.timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final totalMinutes = off.inMinutes.abs();
    final offH = (totalMinutes ~/ 60).toString().padLeft(2, '0');
    final offM = (totalMinutes % 60).toString().padLeft(2, '0');

    return '$y-$m-${d}T$hh:$mm:$ss$sign$offH:$offM';
  }

  /// Ajuda de debug para imprimir o payload sem estourar o limite de log.
  static void debugPrintJson(String label, String json) {
    const chunkSize = 800;
    debugPrint('$label (${json.length} chars)');
    for (var i = 0; i < json.length; i += chunkSize) {
      final end = (i + chunkSize < json.length) ? i + chunkSize : json.length;
      debugPrint(json.substring(i, end));
    }
  }
}

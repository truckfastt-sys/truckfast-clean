import 'package:truckfastapp/services/src/pagbank_card_encryptor_io.dart'
    if (dart.library.html) 'package:truckfastapp/services/src/pagbank_card_encryptor_web.dart' as impl;

class PagBankCardEncryptError {
  const PagBankCardEncryptError({required this.code, required this.message});
  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

class PagBankCardEncryptResult {
  const PagBankCardEncryptResult({required this.encryptedCard, required this.hasErrors, required this.errors});
  final String? encryptedCard;
  final bool hasErrors;
  final List<PagBankCardEncryptError> errors;

  bool get isOk => !hasErrors && (encryptedCard ?? '').trim().isNotEmpty;

  String errorsToMultilineText() {
    if (errors.isEmpty) return '';
    return errors.map((e) => e.toString()).join('\n');
  }
}

/// Wrapper para usar `PagSeguro.encryptCard(...)` no Flutter Web.
///
/// - No **Web**, usa o JS SDK (script em `web/index.html`).
/// - Em **Android/iOS/desktop**, retorna UnsupportedError (pois o SDK acima é web-only).
class PagBankCardEncryptor {
  const PagBankCardEncryptor();

  Future<PagBankCardEncryptResult> encryptCard({
    required String publicKey,
    required String holder,
    required String number,
    required String expMonth,
    required String expYear,
    required String securityCode,
  }) => impl.encryptCard(
    publicKey: publicKey,
    holder: holder,
    number: number,
    expMonth: expMonth,
    expYear: expYear,
    securityCode: securityCode,
  );
}

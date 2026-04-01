import 'package:truckfastapp/services/pagbank_card_encryptor.dart';

Future<PagBankCardEncryptResult> encryptCard({
  required String publicKey,
  required String holder,
  required String number,
  required String expMonth,
  required String expYear,
  required String securityCode,
}) async {
  // No mobile (iOS/Android/desktop), o SDK oficial de criptografia do PagBank
  // não está disponível via JS. Preferimos retornar um erro tratável em vez de
  // lançar exception, para evitar crash em produção.
  return const PagBankCardEncryptResult(
    encryptedCard: null,
    hasErrors: true,
    errors: [
      PagBankCardEncryptError(
        code: 'UNSUPPORTED_PLATFORM',
        message:
            'Pagamento com cartão via PagBank requer criptografia do cartão no cliente. No momento, este app suporta cartão apenas no Web. Use Pix ou finalize o pagamento em um navegador.',
      ),
    ],
  );
}

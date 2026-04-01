import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
// Payment methods are generated during checkout (Pix via PagBank) and do not
// require storing a manual Pix key.
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:truckfastapp/models/order.dart';
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/services/order_repository.dart';
import 'package:truckfastapp/services/client_repository.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/services/discount_code_repository.dart';
import 'package:truckfastapp/models/discount_code.dart';
import 'package:truckfastapp/models/pagbank_installment_option.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/services/pagbank_pix_payload.dart';
import 'package:truckfastapp/services/pagbank_service.dart';
import 'package:truckfastapp/services/pagbank_card_encryptor.dart';
import 'package:truckfastapp/config/app_keys.dart';
import 'package:truckfastapp/config/branding.dart';
import 'package:truckfastapp/utils/br_input_formatters.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class PaymentCheckoutPage extends StatefulWidget {
  const PaymentCheckoutPage({
    super.key,
    required this.title,
    required this.total,
    this.quantity = 1,
    this.imageUrl,
    this.partId,
    this.initialPaymentType,
  });
  final String title;
  final double total;
  final int quantity;
  final String? imageUrl;
  // Optional: when checkout comes from a single product flow, carry its id
  final String? partId;

  /// Optional: preselect payment method when opening via deep-link on Web.
  /// Accepted: 'pix' | 'card'.
  final String? initialPaymentType;

  @override
  State<PaymentCheckoutPage> createState() => _PaymentCheckoutPageState();
}

class _PaymentCheckoutPageState extends State<PaymentCheckoutPage> {
  String? _selectedType; // 'pix' | 'card' | 'whatsapp'
  bool _creatingPix = false;
  String? _pixCopyPasteCode;
  String? _pixCopyPasteCodeError;
  Map<String, dynamic>? _lastCreatePixResponse;
  late final OrderRepository _orderRepo;
  late final ClientRepository _clientRepo;
  late final DiscountCodeRepository _discountRepo;
  final PagBankService _pagBank = PagBankService();
  final _couponCtrl = TextEditingController();
  DiscountCode? _applied;
  double? _discountAmount;

  final _cardFormKey = GlobalKey<FormState>();
  final _publicKeyCtrl = TextEditingController();
  final _cardHolderCtrl = TextEditingController();
  final _cardNumberCtrl = TextEditingController();
  final _expMonthCtrl = TextEditingController();
  final _expYearCtrl = TextEditingController();
  final _securityCodeCtrl = TextEditingController();
  bool _payingWithCard = false;
  String? _cardError;
  String? _cardSuccess;

  bool _creatingOrderAfterPayment = false;
  String? _createdOrderId;

  // Parcelas (WhatsApp - link manual)
  int _whatsAppInstallments = 1;

  // Parcelas (Cartão)
  static const String _defaultCreditCardBin = '552100';
  // Mesma configuração usada na simulação `charges/fees/calculate`.
  static const int _maxInstallments = 12;
  static const int _maxInstallmentsNoInterest = 3;
  int _latestTotalCents = 0;
  int? _installmentsLastAutoRefreshTotalCents;
  bool _installmentsLoading = false;
  String? _installmentsError;
  List<PagBankInstallmentOption> _installmentOptions = const [];
  int _selectedInstallments = 1;
  int? _installmentsForTotalCents;
  String? _installmentsForBin;
  // Evita múltiplas chamadas simultâneas para os mesmos parâmetros.
  int? _installmentsInFlightForTotalCents;
  String? _installmentsInFlightForBin;
  int _installmentsRequestSeq = 0;

  static String _digitsOnly(String input) => input.replaceAll(RegExp(r'\D'), '');

  static String? _validateRequired(String? v) {
    final value = v?.trim() ?? '';
    return value.isEmpty ? 'Campo obrigatório' : null;
  }

  static String? _validateCardNumber(String? v) {
    final digits = _digitsOnly(v ?? '');
    if (digits.isEmpty) return 'Campo obrigatório';
    if (digits.length < 13 || digits.length > 19) return 'Número inválido';
    return null;
  }

  static String? _validateExpMonth(String? v) {
    final digits = _digitsOnly(v ?? '');
    if (digits.isEmpty) return 'Campo obrigatório';
    final month = int.tryParse(digits);
    if (month == null || month < 1 || month > 12) return 'Mês inválido';
    return null;
  }

  static String? _validateExpYear(String? v) {
    final digits = _digitsOnly(v ?? '');
    if (digits.isEmpty) return 'Campo obrigatório';
    final year = int.tryParse(digits);
    if (year == null) return 'Ano inválido';
    if (digits.length == 2) return null; // aceita YY
    if (digits.length == 4 && year >= 2000 && year <= 2100) return null;
    return 'Ano inválido';
  }

  static String? _validateCvv(String? v) {
    final digits = _digitsOnly(v ?? '');
    if (digits.isEmpty) return 'Campo obrigatório';
    if (digits.length < 3 || digits.length > 4) return 'CVV inválido';
    return null;
  }

  Future<void> _submitCardPayment({required double total}) async {
    if (_payingWithCard) return;
    setState(() {
      _cardError = null;
      _cardSuccess = null;
    });

    if (!kIsWeb) {
      setState(() {
        _cardError =
            'Cartão PagBank ainda não está disponível neste dispositivo. Para iOS/Android, use Pix (recomendado) ou finalize o pagamento no Web.';
      });
      return;
    }

    final formOk = _cardFormKey.currentState?.validate() ?? false;
    if (!formOk) {
      setState(() {
        _cardError = 'Revise os campos do cartão.';
      });
      return;
    }

    try {
      setState(() => _payingWithCard = true);
      debugPrint('Checkout(card): start total=$total');

      // Para o usuário final, a publicKey deve ser gerada automaticamente.
      // Se não estiver em cache no controller, buscamos agora via Cloud Function.
      var publicKey = _publicKeyCtrl.text.trim();
      if (publicKey.isEmpty) {
        debugPrint('Checkout(card): fetching public key...');
        publicKey = await _fetchAndCachePublicKey();
        if (publicKey.isEmpty) {
          setState(() => _cardError = 'Não foi possível gerar a chave pública do PagBank.');
          return;
        }
      }
      debugPrint('Checkout(card): public key ok (len=${publicKey.length})');
      final holder = _cardHolderCtrl.text.trim();
      final number = _digitsOnly(_cardNumberCtrl.text);
      final expMonth = _digitsOnly(_expMonthCtrl.text);
      var expYear = _digitsOnly(_expYearCtrl.text);
      final securityCode = _digitsOnly(_securityCodeCtrl.text);

      // Normaliza ano (aceita YY e converte para 20YY)
      if (expYear.length == 2) expYear = '20$expYear';

      // O SDK do PagBank espera expYear com 4 dígitos (YYYY).
      final expYearInt = int.tryParse(expYear);
      if (expYearInt == null || expYear.length != 4 || expYearInt < 1900 || expYearInt > 2099) {
        setState(() => _cardError = 'Ano de validade inválido. Use 4 dígitos (ex.: 2028).');
        return;
      }

      final expMonthInt = int.tryParse(expMonth);
      if (expMonthInt == null || expMonthInt < 1 || expMonthInt > 12) {
        setState(() => _cardError = 'Mês de validade inválido. Use 01 a 12.');
        return;
      }

      // Passo 1: criptografar localmente (Web) via PagSeguro.encryptCard.
      final encryptor = PagBankCardEncryptor();
      debugPrint('Checkout(card): encrypting card locally...');
      final enc = await encryptor.encryptCard(
        publicKey: publicKey,
        holder: holder,
        number: number,
        expMonth: expMonth,
        expYear: expYear,
        securityCode: securityCode,
      );
      
      if (!enc.isOk) {
        final msg = enc.errors.isEmpty ? 'Falha ao criptografar o cartão.' : enc.errorsToMultilineText();
        debugPrint('Checkout(card): encryption failed. hasErrors=${enc.hasErrors} encryptedLen=${enc.encryptedCard?.length ?? 0}\nErrors:\n$msg');
        setState(() => _cardError = msg);
        return;
      }

      final encrypted = enc.encryptedCard!;
      debugPrint('Checkout(card): encryption ok (len=${encrypted.length})');

      // Passo 2: montar Order payload (com encrypted) e enviar para Cloud Function.
      Client? client;
      try {
        final user = fb_auth.FirebaseAuth.instance.currentUser;
        if (user != null) {
          client = await _clientRepo.findByUid(user.uid);
          client ??= await _clientRepo.findByEmail(user.email ?? '');
        }
      } catch (e) {
        debugPrint('Checkout: failed to resolve client for card order: $e');
      }

      if (client == null) {
        setState(() => _cardError = 'Complete seu cadastro (cliente) antes de pagar com cartão.');
        return;
      }

      final cents = (total * 100).round();

      // Calcula a taxa que deve ser repassada ao comprador via
      // `charges.amount.fees.buyer.interest`.
      //
      // A API de simulação (`charges/fees/calculate`) retorna, para cada plano,
      // um total do plano (com juros/taxa) e se é `interest_free`.
      // - `total`: taxa total em centavos
      // - `installments`: número de parcelas que terão taxa para o comprador
      PagBankInstallmentOption? selectedOpt;
      try {
        selectedOpt = _installmentOptions.firstWhere((o) => o.quantity == _selectedInstallments);
      } catch (_) {
        selectedOpt = null;
      }

      // IMPORTANTE (PagBank): quando há juros, o valor total do pedido muda.
      // O `amount.value` deve ser o valor total do plano (retornado pela simulação),
      // e o bloco `amount.fees.buyer.interest` deve usar os valores retornados pela
      // própria API de parcelas.
      final int? planTotalCents = selectedOpt?.totalAmountCents;
      final bool isInterestFree = selectedOpt?.interestFree == true;
      final int amountValueCents = (!isInterestFree && planTotalCents != null && planTotalCents > 0) ? planTotalCents : cents;

      // Preferimos usar exatamente o que veio da API.
      final int? apiInterestTotalCents = selectedOpt?.buyerInterestTotalCents;
      final int? apiInterestInstallments = selectedOpt?.buyerInterestInstallments;

      // Fallback (mais seguro): se a API não trouxe, calculamos a diferença.
      // Ainda assim, só vamos enviar se fizer sentido (>0).
      final int computedFeeTotalCents = (isInterestFree || planTotalCents == null) ? 0 : (planTotalCents - cents).clamp(0, 1 << 31);
      final int computedFeeInstallments = (_selectedInstallments - _maxInstallmentsNoInterest).clamp(0, _selectedInstallments);

      final int feeTotalCents = (apiInterestTotalCents != null && apiInterestTotalCents > 0) ? apiInterestTotalCents : computedFeeTotalCents;
      final int feeInstallments = (apiInterestInstallments != null && apiInterestInstallments > 0)
          ? apiInterestInstallments
          : computedFeeInstallments;

      final user = fb_auth.FirebaseAuth.instance.currentUser;
      final seed = '${user?.uid ?? 'anon'}|${DateTime.now().microsecondsSinceEpoch}|card|${widget.title}|$cents|${Random().nextInt(0x7fffffff)}';
      final referenceId = 'cc_${_fnv1a32Hex(seed)}';

      final addr = client.addressData;
      final String taxId = (client.document ?? '').trim();

      final orderPayload = <String, dynamic>{
        'reference_id': referenceId,
        'customer': {
          'name': client.name,
          'email': client.email == "truckfastt@gmail.com" ? "fabio@gmail.com" : client.email,
          'tax_id': taxId,
          if ((client.phone ?? '').trim().isNotEmpty)
            'phones': [
              {
                'country': '55',
                'area': _digitsOnly((client.phone ?? '').trim()).length >= 10 ? _digitsOnly((client.phone ?? '').trim()).substring(0, 2) : '11',
                'number': _digitsOnly((client.phone ?? '').trim()).length >= 10 ? _digitsOnly((client.phone ?? '').trim()).substring(2) : '999999999',
                'type': 'MOBILE',
              }
            ],
        },
        'items': [
          {
            'reference_id': widget.partId ?? 'item-1',
            'name': widget.title,
            'quantity': widget.quantity,
            'unit_amount': (cents / (widget.quantity <= 0 ? 1 : widget.quantity)).round(),
          }
        ],
        if (addr != null)
          'shipping': {
            'address': {
              'street': addr.logradouro ?? '',
              'number': addr.numero ?? '',
              if ((addr.complemento ?? '').trim().isNotEmpty) 'complement': addr.complemento,
              'locality': addr.bairro ?? '',
              'city': addr.cidade ?? '',
              'region_code': addr.uf ?? '',
              'country': 'BRA',
              'postal_code': _digitsOnly(addr.cep ?? ''),
            }
          },
        'charges': [
          {
            'reference_id': 'charge_$referenceId',
            'description': 'Compra: ${widget.title}',
            'amount': {
              'value': amountValueCents,
              if (!isInterestFree && feeTotalCents > 0 && feeInstallments > 0)
                'fees': {
                  'buyer': {
                    'interest': {
                      'total': feeTotalCents,
                      'installments': feeInstallments,
                    }
                  }
                },
              'currency': 'BRL',
            },
            'payment_method': {
              'type': 'CREDIT_CARD',
              'installments': _selectedInstallments,
              'capture': true,
              'card': {'encrypted': encrypted, 'store': false},
              'holder': {'name': client.name, 'tax_id': taxId},
            },
          }
        ],
      };

      debugPrint(
        'Checkout(card): installments=$_selectedInstallments planTotalCents=$planTotalCents amountValueCents=$amountValueCents feeTotalCents=$feeTotalCents feeInstallments=$feeInstallments interestFree=$isInterestFree apiInterestTotalCents=$apiInterestTotalCents apiInterestInstallments=$apiInterestInstallments',
      );

      debugPrint('Checkout(card): calling createCardOrder...');
      final resp = await _pagBank.createCardOrder(payload: orderPayload);
      debugPrint('Checkout(card): createCardOrder response: $resp');
      if (!mounted) return;

      // Importante: a Cloud Function retorna `ok=true` quando o endpoint /orders
      // respondeu 2xx. Porém, em cartão, o pedido pode ser criado e ainda assim
      // a charge vir como DECLINED/FAILED. Então validamos o status da charge.
      final okHttp = resp['ok'] == true;
      final approved = okHttp && _isCardChargeApproved(resp);
      final String? apiMessage = _extractApiErrorMessage(resp);
      final String? declineMessage = _extractCardDeclineMessage(resp);

      if (approved) {
        setState(() {
          _cardSuccess = 'Compra realizada com sucesso';
          _cardError = null;
        });

        // Cria o pedido automaticamente no Firestore (sem botão manual).
        // Observação: aqui entendemos que o pagamento foi aprovado.
        await _finalizeOrderAfterPayment(
          total: total,
          discountCode: _applied?.code,
          discountPercent: _applied?.percent,
          discountAmount: _discountAmount,
          paymentType: 'card',
          paymentLabel: 'Cartão • ${_selectedInstallments}x',
          paymentProvider: 'pagbank',
          // Align with PagBank order reference_id (order_{id}) to match webhooks.
          paymentProviderRef: 'order_$referenceId',
        );

        // A finalização navega para o histórico. Evita continuar o fluxo daqui.
        return;
      } else {
        final msg = (declineMessage?.trim().isNotEmpty ?? false)
            ? declineMessage
            : ((apiMessage?.trim().isNotEmpty ?? false) ? apiMessage : 'Falha ao processar o pagamento no cartão.');
        setState(() {
          _cardError = msg;
          _cardSuccess = null;
        });
      }

      final messenger = AppKeys.scaffoldMessengerKey.currentState ?? ScaffoldMessenger.maybeOf(context);
      if (messenger != null) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              backgroundColor: Theme.of(context).colorScheme.inverseSurface,
              duration: const Duration(seconds: 6),
              content: Text(
                approved ? 'Compra realizada com sucesso' : (_cardError ?? 'Falha ao processar pagamento.'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onInverseSurface),
              ),
            ),
          );
      }
    } catch (e, st) {
      debugPrint('Checkout: card submit failed: $e');
      debugPrint(st.toString());
      if (!mounted) return;
      setState(() {
        _cardSuccess = null;
        _cardError = _humanizeError(e);
      });
    } finally {
      if (mounted) setState(() => _payingWithCard = false);
    }
  }

  Widget _buildInstallmentsField({required ThemeData theme, required NumberFormat currency}) {
    final bin = _defaultCreditCardBin;

    if (_installmentsLoading) {
      return Container(
        key: const ValueKey('installments_loading'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: theme.colorScheme.primary)),
          const SizedBox(width: 10),
          Expanded(child: Text('Calculando parcelas...', style: theme.textTheme.bodySmall)),
        ]),
      );
    }

    if (_installmentsError != null) {
      return Container(
        key: const ValueKey('installments_error'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.error_outline, color: theme.colorScheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Não foi possível calcular as parcelas.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(_installmentsError!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _installmentsLoading
                    ? null
                    : () {
                        // Permite retry manual: destrava o auto-refresh.
                        setState(() {
                          _installmentsForTotalCents = null;
                          _installmentsForBin = null;
                          _installmentsError = null;
                        });
                        _loadInstallments(totalCents: _latestTotalCents, creditCardBin: bin);
                      },
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ]),
          ),
        ]),
      );
    }

    // Se não retornou opções, caímos para 1x.
    final options = _installmentOptions;
    if (options.isEmpty) {
      return DropdownButtonFormField<int>(
        key: const ValueKey('installments_fallback'),
        value: 1,
        items: const [DropdownMenuItem(value: 1, child: Text('1x'))],
        onChanged: (v) => setState(() => _selectedInstallments = 1),
        decoration: const InputDecoration(labelText: 'Parcelas'),
      );
    }

    String labelFor(PagBankInstallmentOption o) {
      final ia = o.installmentAmountCents;
      final ta = o.totalAmountCents;
      final interest = o.interestFree == true ? ' sem juros' : '';
      if (ia != null) {
        final per = currency.format(ia / 100.0);
        if (ta != null) {
          final total = currency.format(ta / 100.0);
          return '${o.quantity}x de $per$interest (total $total)';
        }
        return '${o.quantity}x de $per$interest';
      }
      return '${o.quantity}x$interest';
    }

    return DropdownButtonFormField<int>(
      key: const ValueKey('installments_dropdown'),
      value: options.any((o) => o.quantity == _selectedInstallments) ? _selectedInstallments : options.first.quantity,
      items: [
        for (final o in options) DropdownMenuItem(value: o.quantity, child: Text(labelFor(o), overflow: TextOverflow.ellipsis)),
      ],
      onChanged: _payingWithCard
          ? null
          : (v) {
              if (v == null) return;
              setState(() => _selectedInstallments = v);
            },
      decoration: const InputDecoration(labelText: 'Parcelas'),
    );
  }

  static String _humanizeError(Object e) {
    final s = e.toString().trim();
    if (s.startsWith('Exception:')) return s.replaceFirst('Exception:', '').trim();
    if (s.startsWith('FirebaseFunctionsException:')) return s.replaceFirst('FirebaseFunctionsException:', '').trim();
    return s;
  }

  /// Tenta extrair uma mensagem de erro retornada pela API/PagBank dentro da
  /// resposta da Cloud Function.
  static String? _extractApiErrorMessage(Map<String, dynamic> resp) {
    try {
      final direct = (resp['message'] ?? resp['error'] ?? resp['description'])?.toString();
      if (direct != null && direct.trim().isNotEmpty) return direct.trim();

      final dynamic result = resp['result'] ?? resp['response'] ?? resp;
      if (result is Map) {
        final m1 = (result['message'] ?? result['error'] ?? result['description'])?.toString();
        if (m1 != null && m1.trim().isNotEmpty) return m1.trim();

        final dynamic errors = result['errors'] ?? result['error_messages'];
        if (errors is List && errors.isNotEmpty) {
          final first = errors.first;
          if (first is Map) {
            final d = (first['description'] ?? first['message'] ?? first['error'])?.toString();
            if (d != null && d.trim().isNotEmpty) return d.trim();
          }
          final d = first.toString().trim();
          if (d.isNotEmpty) return d;
        }
      }
    } catch (e) {
      debugPrint('Checkout(card): failed to extract api error message: $e');
    }
    return null;
  }

  /// Determina se a charge do cartão foi aprovada.
  ///
  /// PagBank pode responder 2xx para criação do pedido, mas a charge pode vir
  /// com `status` como `DECLINED` / `FAILED`.
  static bool _isCardChargeApproved(Map<String, dynamic> resp) {
    try {
      final dynamic root = resp['response'] ?? resp['result'] ?? resp;
      if (root is! Map) return resp['ok'] == true;
      final charges = root['charges'];
      if (charges is! List || charges.isEmpty) return resp['ok'] == true;
      final first = charges.first;
      if (first is! Map) return resp['ok'] == true;

      final status = (first['status'] ?? '').toString().trim().toUpperCase();
      if (status.isEmpty) return resp['ok'] == true;

      // Status típicos do PagBank (pode variar por ambiente/conta):
      // - PAID (capturado)
      // - AUTHORIZED (autorizado)
      // - IN_ANALYSIS (em análise)
      // - DECLINED / CANCELED / FAILED
      const approved = {'PAID', 'AUTHORIZED', 'IN_ANALYSIS'};
      const denied = {'DECLINED', 'FAILED', 'CANCELED', 'CANCELLED'};
      if (approved.contains(status)) return true;
      if (denied.contains(status)) return false;
      // Fallback conservador: se vier um status desconhecido, não marcamos como
      // sucesso automático.
      return false;
    } catch (e) {
      debugPrint('Checkout(card): failed to evaluate charge approval: $e');
      return false;
    }
  }

  /// Extrai uma mensagem mais específica quando a charge do cartão não foi
  /// aprovada (ex.: dados inválidos, não autorizado, etc.).
  static String? _extractCardDeclineMessage(Map<String, dynamic> resp) {
    try {
      final dynamic root = resp['response'] ?? resp['result'] ?? resp;
      if (root is! Map) return null;
      final charges = root['charges'];
      if (charges is! List || charges.isEmpty) return null;
      final first = charges.first;
      if (first is! Map) return null;

      final status = (first['status'] ?? '').toString().trim();
      final paymentResponse = first['payment_response'];
      if (paymentResponse is Map) {
        final msg = (paymentResponse['message'] ?? paymentResponse['description'] ?? paymentResponse['error'])?.toString();
        final code = (paymentResponse['code'] ?? paymentResponse['reason_code'])?.toString();
        if (msg != null && msg.trim().isNotEmpty) {
          if (code != null && code.trim().isNotEmpty) return '$code: ${msg.trim()}';
          return msg.trim();
        }
      }

      final summary = first['description']?.toString();
      if (status.isNotEmpty) {
        // Ex.: "Pagamento não aprovado (DECLINED)"
        return 'Pagamento não aprovado ($status)${(summary ?? '').trim().isNotEmpty ? ': $summary' : ''}';
      }
    } catch (e) {
      debugPrint('Checkout(card): failed to extract decline message: $e');
    }
    return null;
  }

  Future<String> _fetchAndCachePublicKey() async {
    try {
      final resp = await _pagBank.getCardPublicKey();
      final dynamic rootDynamic = resp['result'] ?? resp;
      final Map<String, dynamic> root = rootDynamic is Map ? Map<String, dynamic>.from(rootDynamic) : <String, dynamic>{};
      final dynamic responseDynamic = root['response'] ?? root;
      final Map<String, dynamic> response = responseDynamic is Map ? Map<String, dynamic>.from(responseDynamic) : <String, dynamic>{};
      final pk = (response['public_key'] ?? response['publicKey'] ?? '').toString().trim();
      if (pk.isEmpty) return '';
      _publicKeyCtrl.text = pk;
      return pk;
    } catch (e) {
      debugPrint('Checkout: fetch public key failed: $e');
      return '';
    }
  }

  static String _snackBarJsonPreview(String prettyJson, {int maxLines = 6}) {
    final lines = prettyJson.split('\n');
    if (lines.length <= maxLines) return prettyJson;
    return '${lines.take(maxLines).join('\n')}\n...';
  }

  void _showPixGeneratedSuccess({String? prettyJson}) {
    if (!mounted) return;
    final theme = Theme.of(context);

    final messenger = AppKeys.scaffoldMessengerKey.currentState ?? ScaffoldMessenger.maybeOf(context);
    if (messenger == null) {
      debugPrint('Checkout: no ScaffoldMessenger available to show Pix JSON SnackBar');
      return;
    }

    final String? preview = prettyJson == null ? null : _snackBarJsonPreview(prettyJson);
    debugPrint('Checkout: showing Pix generated SnackBar (json=${prettyJson != null})');
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: theme.colorScheme.inverseSurface,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          duration: Duration(seconds: prettyJson == null ? 3 : 10),
          action: prettyJson == null
              ? null
              : SnackBarAction(
                  label: 'Copiar',
                  textColor: theme.colorScheme.primary,
                  onPressed: () async {
                    try {
                      await Clipboard.setData(ClipboardData(text: prettyJson));
                    } catch (e) {
                      debugPrint('Checkout: failed to copy PagBank JSON to clipboard: $e');
                    }
                  },
                ),
          content: Text(
            preview == null ? 'Pix gerado com sucesso' : 'Pix gerado com sucesso\n$preview',
            maxLines: preview == null ? 2 : 8,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onInverseSurface, height: 1.25, fontFamily: 'monospace'),
          ),
        ),
      );
  }

  Future<void> _generateAndCreatePagBankPix({required double total}) async {
    debugPrint('Checkout: _generateAndCreatePagBankPix start total=$total');
    if (_creatingPix) return;
    try {
      setState(() => _creatingPix = true);

      // Limpa o código anterior para não confundir o usuário em múltiplas tentativas.
      _pixCopyPasteCode = null;
      _pixCopyPasteCodeError = null;
      _lastCreatePixResponse = null;

      Client? client;
      try {
        final user = fb_auth.FirebaseAuth.instance.currentUser;
        if (user != null) {
          client = await _clientRepo.findByUid(user.uid);
          client ??= await _clientRepo.findByEmail(user.email ?? '');
        }
      } catch (e) {
        debugPrint('Checkout: failed to resolve client for PagBank JSON: $e');
      }

      final cents = (total * 100).round();
      final user = fb_auth.FirebaseAuth.instance.currentUser;
      // No Flutter Web (dart2js), shifts grandes como (1 << 32) podem gerar valores inválidos
      // quando viram operações bitwise em JS. Mantemos o max dentro de 31 bits.
      final seed = '${user?.uid ?? 'anon'}|${DateTime.now().microsecondsSinceEpoch}|${widget.title}|$cents|${Random().nextInt(0x7fffffff)}';
      final referenceId = 'pix_${_fnv1a32Hex(seed)}';

      final payload = PagBankPixPayload.build(
        referenceId: referenceId,
        itemName: widget.title,
        quantity: widget.quantity,
        unitAmountCents: (cents / (widget.quantity <= 0 ? 1 : widget.quantity)).round(),
        client: client,
        expiration: DateTime.now().toLocal().add(const Duration(minutes: 30)),
        // Avoid placeholder URLs in production builds; leaving empty until you
        // configure a real PagBank notification/webhook endpoint.
        notificationUrls: const <String>[],
      );

      final pretty = const JsonEncoder.withIndent('  ').convert(payload);
      PagBankPixPayload.debugPrintJson('PagBank Pix payload', pretty);
      if (!mounted) return;

      // Chama a Cloud Function createPix usando o payload (sem modificar o JSON).
       final resp = await _pagBank.createPix(payload: payload);
      debugPrint('Checkout: createPix response: $resp');

      if (!mounted) return;

       final pixCode = PagBankService.tryExtractPixCopyPasteCode(resp);
      setState(() {
        _lastCreatePixResponse = resp;
        _pixCopyPasteCode = pixCode;
        _pixCopyPasteCodeError = pixCode == null ? 'Não consegui extrair result.response.qr_codes[0].text.' : null;
      });

       // Cria o pedido automaticamente no Firestore assim que a cobrança Pix for criada.
       // Isso remove a necessidade do usuário clicar em "Finalizar pedido".
       if (resp['ok'] == true) {
         await _finalizeOrderAfterPayment(
           total: total,
           discountCode: _applied?.code,
           discountPercent: _applied?.percent,
           discountAmount: _discountAmount,
           paymentType: 'pix',
           paymentLabel: 'Pix • PagBank',
           paymentProvider: 'pagbank',
           paymentProviderRef: referenceId,
           navigateToHistory: false,
         );
       }

      // Mantém o comportamento atual (mostra o JSON) + adiciona confirmação da chamada.
      _showPixGeneratedSuccess(prettyJson: pretty);
      (AppKeys.scaffoldMessengerKey.currentState ?? ScaffoldMessenger.of(context))
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            backgroundColor: Theme.of(context).colorScheme.inverseSurface,
            content: Text(
              resp['ok'] == true ? 'createPix: cobrança criada com sucesso.' : 'createPix: resposta recebida.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onInverseSurface),
            ),
          ),
        );
    } catch (e, st) {
      debugPrint('Checkout: failed generating/calling createPix: $e');
      debugPrint(st.toString());
      if (!mounted) return;
      (AppKeys.scaffoldMessengerKey.currentState ?? ScaffoldMessenger.of(context))
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            backgroundColor: Theme.of(context).colorScheme.errorContainer,
            content: Text(
              'Erro ao chamar createPix: $e',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onErrorContainer),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _creatingPix = false);
    }
  }

  Future<void> _copyPixCode() async {
    final code = _pixCopyPasteCode;
    if (code == null || code.trim().isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Código Pix copiado')));
    } catch (e) {
      debugPrint('Checkout: failed to copy Pix code: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao copiar o código Pix')));
    }
  }

  Future<void> _copyLastCreatePixResponse() async {
    final resp = _lastCreatePixResponse;
    if (resp == null) return;
    try {
      final pretty = const JsonEncoder.withIndent('  ').convert(resp);
      await Clipboard.setData(ClipboardData(text: pretty));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Retorno da API copiado')));
    } catch (e) {
      debugPrint('Checkout: failed to copy createPix response: $e');
    }
  }

  /// Hash leve (FNV-1a 32-bit) para gerar um reference_id curto sem dependências.
  static String _fnv1a32Hex(String input) {
    const int fnvPrime = 0x01000193;
    int hash = 0x811c9dc5;
    final bytes = utf8.encode(input);
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * fnvPrime) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  @override
  void initState() {
    super.initState();
    _orderRepo = OrderRepository(FirebaseFirestore.instance);
    _clientRepo = ClientRepository(FirebaseFirestore.instance);
    _discountRepo = DiscountCodeRepository(FirebaseFirestore.instance);
    // PagBankService uses Cloud Functions; no Firestore instance needed here.

    final initial = (widget.initialPaymentType ?? '').trim().toLowerCase();
    if (initial == 'pix' || initial == 'card') {
      _selectedType = initial;
    }
  }

  Uri _buildWebCheckoutUri({required String method}) {
    final base = Branding.publicWebAppBaseUrl;
    final qp = <String, String>{
      'method': method,
      'title': widget.title,
      'total': widget.total.toStringAsFixed(2),
      'quantity': widget.quantity.toString(),
      if ((widget.imageUrl ?? '').trim().isNotEmpty) 'imageUrl': widget.imageUrl!.trim(),
      if ((widget.partId ?? '').trim().isNotEmpty) 'partId': widget.partId!.trim(),
    };

    // Web uses HashUrlStrategy -> /#/checkout
    final query = Uri(queryParameters: qp).query;
    return Uri.parse('$base/#/checkout?$query');
  }

  Future<void> _openCardOnWeb() async {
    try {
      final uri = _buildWebCheckoutUri(method: 'card');
      debugPrint('Checkout(card): opening Web fallback uri=$uri');

      final ok = await launchUrl(
        uri,
        // Keep user inside the app when possible on iOS/Android.
        mode: LaunchMode.inAppBrowserView,
      );
      if (!ok) throw Exception('launchUrl returned false');
    } catch (e, st) {
      debugPrint('Checkout(card): failed to open web checkout: $e');
      debugPrint(st.toString());
      if (!mounted) return;
      setState(() {
        _cardError = 'Não foi possível abrir o checkout no navegador: ${_humanizeError(e)}';
      });
    }
  }

  Future<int?> _showWhatsAppInstallmentsSheet({required ThemeData theme}) async {
    int temp = _whatsAppInstallments;
    return showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: theme.colorScheme.surface,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            Widget tile({required int value, required String title, required String subtitle}) {
              return RadioListTile<int>(
                value: value,
                groupValue: temp,
                onChanged: (v) => setModalState(() => temp = v ?? temp),
                title: Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                subtitle: Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.25)),
              );
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Como o cliente vai pagar?', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Text('Escolha as parcelas para eu incluir na solicitação do WhatsApp.', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.dividerColor.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      children: [
                        tile(value: 1, title: '1x', subtitle: 'À vista'),
                        tile(value: 3, title: '3x sem juros', subtitle: 'Parcelamento sem juros'),
                        tile(value: 12, title: '12x com juros', subtitle: 'Parcelamento com juros'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => context.pop(null),
                          child: const Text('Cancelar'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => context.pop(temp),
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('Continuar'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _whatsAppPaymentLabel(int installments) {
    if (installments == 3) return 'WhatsApp • Link • 3x sem juros';
    if (installments == 12) return 'WhatsApp • Link • 12x com juros';
    return 'WhatsApp • Link • 1x';
  }

  Future<void> _openWhatsAppLinkRequest({
    required String orderId,
    required String orderTitle,
    required double total,
    required int quantity,
    required int distinctItems,
    required String buyerName,
    required String buyerPhone,
    required int installments,
  }) async {
    try {
      final email = fb_auth.FirebaseAuth.instance.currentUser?.email ?? '';
      final brl = total.toStringAsFixed(2);

      final installmentsText = (installments == 3)
          ? '3x sem juros'
          : (installments == 12)
              ? '12x com juros'
              : '1x (à vista)';

      final msg = [
        'Olá! Preciso de um link de pagamento para este pedido:',
        'Pedido: $orderId',
        'Pedido/Resumo: $orderTitle',
        if (distinctItems > 1) 'Itens: $distinctItems produtos',
        'Quantidade total: $quantity',
        'Total: R\$ $brl',
        'Parcelas: $installmentsText',
        if (buyerName.trim().isNotEmpty) 'Cliente: ${buyerName.trim()}',
        if (buyerPhone.trim().isNotEmpty) 'WhatsApp do cliente: ${buyerPhone.trim()}',
        if (email.trim().isNotEmpty) 'E-mail: ${email.trim()}',
        '',
        'Por favor, gere o link e me envie para finalizar a compra.',
      ].join('\n');

      final phone = Branding.supportWhatsAppPhone.trim();
      final encoded = Uri.encodeComponent(msg);

      // Prefer the native WhatsApp scheme on mobile (opens the conversation directly).
      // Fallback to the universal wa.me link.
      final Uri schemeUri = (phone.isNotEmpty)
          ? Uri.parse('whatsapp://send?phone=$phone&text=$encoded')
          : Uri.parse('whatsapp://send?text=$encoded');
      final Uri webUri = (phone.isNotEmpty)
          ? Uri.parse('https://wa.me/$phone?text=$encoded')
          : Uri.parse('https://wa.me/?text=$encoded');

      final ok = await launchUrl(schemeUri, mode: LaunchMode.externalNonBrowserApplication).catchError((_) => false);
      if (!ok) {
        final ok2 = await launchUrl(webUri, mode: LaunchMode.externalApplication);
        if (!ok2) throw Exception('launchUrl returned false');
      }
    } catch (e, st) {
      debugPrint('Checkout(whatsapp): failed to open WhatsApp: $e');
      debugPrint(st.toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')));
    }
  }

  Future<void> _requestWhatsAppPaymentLink({required double total}) async {
    if (_creatingOrderAfterPayment) return;
    final theme = Theme.of(context);

    final chosen = await _showWhatsAppInstallmentsSheet(theme: theme);
    if (chosen == null) return;
    if (!mounted) return;
    setState(() => _whatsAppInstallments = chosen);

    try {
      setState(() => _creatingOrderAfterPayment = true);

      final user = fb_auth.FirebaseAuth.instance.currentUser;
      if (user == null || user.isAnonymous) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Faça login para solicitar o link.')));
        context.go('/login');
        return;
      }

      Client? client;
      try {
        client = await _clientRepo.findByUid(user.uid);
        client ??= await _clientRepo.findByEmail(user.email ?? '');
      } catch (e) {
        debugPrint('Checkout(whatsapp): failed to resolve client: $e');
      }

      if (client == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Complete seu cadastro (cliente) antes de solicitar o link.')));
        context.push('/cadastro-cliente');
        return;
      }

      final app = context.read<AppState>();
      final Map<String, int> items = <String, int>{};
      if ((widget.partId ?? '').isNotEmpty) {
        items[widget.partId!] = widget.quantity;
      } else {
        items.addAll(app.cartItems);
      }

      final int distinctItems = items.length;
      final int totalQuantity = items.values.fold<int>(0, (sum, v) => sum + v);

      final String orderTitle = (distinctItems <= 1)
          ? widget.title
          : 'Carrinho ($distinctItems produtos)';

      final addr = client.addressData;
      final order = OrderInfo(
        id: 'tmp',
        userId: '-',
        userEmail: '-',
        orderTitle: orderTitle,
        items: items,
        imageUrl: widget.imageUrl,
        quantity: totalQuantity,
        total: total,
        createdAt: DateTime.now(),
        discountCode: _applied?.code,
        discountPercent: _applied?.percent,
        discountAmount: _discountAmount,
        paymentType: 'whatsapp_link',
        paymentLabel: _whatsAppPaymentLabel(chosen),
        paymentProvider: 'whatsapp',
        paymentProviderRef: '',
        paymentStatus: 'awaiting_whatsapp_link',
        nomeRazao: client.name,
        cpfCnpj: client.document ?? '',
        inscricaoEstadual: client.ie,
        telefone: client.phone ?? '',
        cep: addr?.cep ?? '',
        endereco: addr?.logradouro ?? (client.address ?? ''),
        numero: addr?.numero ?? '',
        complemento: addr?.complemento,
        bairro: addr?.bairro ?? '',
        cidade: addr?.cidade ?? '',
        estado: addr?.uf ?? '',
      );

      final orderId = await _orderRepo.create(order);
      _createdOrderId = orderId;

      if (!mounted) return;
      await _openWhatsAppLinkRequest(
        orderId: orderId,
        orderTitle: orderTitle,
        total: total,
        quantity: totalQuantity,
        distinctItems: distinctItems,
        buyerName: client.name,
        buyerPhone: client.phone ?? '',
        installments: chosen,
      );

      if (!mounted) return;
      context.go('/purchase-history?show=${Uri.encodeComponent(orderId)}');
    } catch (e, st) {
      debugPrint('Checkout(whatsapp): request flow failed: $e');
      debugPrint(st.toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao solicitar o link. Tente novamente.')));
    } finally {
      if (mounted) setState(() => _creatingOrderAfterPayment = false);
    }
  }

  @override
  void dispose() {
    _couponCtrl.dispose();
    _publicKeyCtrl.dispose();
    _cardHolderCtrl.dispose();
    _cardNumberCtrl.dispose();
    _expMonthCtrl.dispose();
    _expYearCtrl.dispose();
    _securityCodeCtrl.dispose();
    super.dispose();
  }

  void _scheduleInstallmentsRefreshIfNeeded({bool force = false}) {
    if (_selectedType != 'card') return;
    if (_latestTotalCents <= 0) return;
    if (!force && _installmentsLastAutoRefreshTotalCents == _latestTotalCents) return;
    _installmentsLastAutoRefreshTotalCents = _latestTotalCents;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshInstallmentsIfNeeded();
    });
  }

  void _refreshInstallmentsIfNeeded() {
    if (_selectedType != 'card') return;
    if (_latestTotalCents <= 0) return;
    final bin = _defaultCreditCardBin;

    // Se já existe uma chamada em andamento para o mesmo BIN/total, não repetir.
    if (_installmentsLoading && _installmentsInFlightForTotalCents == _latestTotalCents && _installmentsInFlightForBin == bin) return;

    // Se já tentamos para esse BIN/total, não repetir automaticamente (mesmo se deu erro).
    if (_installmentsForTotalCents == _latestTotalCents && _installmentsForBin == bin) return;
    _loadInstallments(totalCents: _latestTotalCents, creditCardBin: bin);
  }

  Future<void> _loadInstallments({required int totalCents, required String creditCardBin}) async {
    final seq = ++_installmentsRequestSeq;
    setState(() {
      _installmentsLoading = true;
      _installmentsError = null;
      _installmentsInFlightForTotalCents = totalCents;
      _installmentsInFlightForBin = creditCardBin;
    });
    try {
      final resp = await _pagBank.calculateCardFees(
        valueCents: totalCents,
        creditCardBin: creditCardBin,
        maxInstallments: _maxInstallments,
        maxInstallmentsNoInterest: _maxInstallmentsNoInterest,
      );
      if (!mounted || seq != _installmentsRequestSeq) return;

      final options = PagBankInstallmentsParser.tryParse(resp);
      setState(() {
        _installmentOptions = options;
        _installmentsForTotalCents = totalCents;
        _installmentsForBin = creditCardBin;
        _installmentsInFlightForTotalCents = null;
        _installmentsInFlightForBin = null;
        _installmentsLoading = false;
        if (options.isNotEmpty) {
          final valid = options.any((o) => o.quantity == _selectedInstallments);
          if (!valid) _selectedInstallments = options.first.quantity;
        } else {
          _selectedInstallments = 1;
        }
      });
    } catch (e) {
      debugPrint('Checkout(card): calculateCardFees failed: $e');
      if (!mounted || seq != _installmentsRequestSeq) return;
      setState(() {
        _installmentsLoading = false;
        _installmentsError = _humanizeError(e);
        _installmentOptions = const [];
        _selectedInstallments = 1;
        // Marca que já tentamos esse BIN/total para evitar repetir automaticamente.
        _installmentsForTotalCents = totalCents;
        _installmentsForBin = creditCardBin;
        _installmentsInFlightForTotalCents = null;
        _installmentsInFlightForBin = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final theme = Theme.of(context);
    return Scaffold(
      appBar: const BackAppBar(title: Text('Pagamento')),
      body: Builder(
        builder: (context) {
          _selectedType ??= 'pix';
          final total = (_applied == null ? widget.total : (widget.total - (_discountAmount ?? 0))).clamp(0.0, double.infinity).toDouble();

          // Mantém o total (em centavos) atualizado para o cálculo de parcelas.
          _latestTotalCents = (total * 100).round();
          _scheduleInstallmentsRefreshIfNeeded();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              // Resumo do pedido
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Resumo do pedido', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Text(widget.title, style: theme.textTheme.bodyMedium)),
                      Text('x${widget.quantity}', style: theme.textTheme.labelMedium),
                    ]),
                    const SizedBox(height: 12),
                    if (_applied != null) ...[
                      Row(children: [
                        Text('Subtotal', style: theme.textTheme.bodyMedium),
                        const Spacer(),
                        Text(currency.format(widget.total)),
                      ]),
                      const SizedBox(height: 6),
                      Row(children: [
                        Text('Desconto (${_applied!.percent}%)', style: theme.textTheme.bodyMedium?.copyWith(color: Colors.green)),
                        const Spacer(),
                        Text('-${currency.format(_discountAmount ?? 0)}', style: theme.textTheme.bodyMedium?.copyWith(color: Colors.green)),
                      ]),
                      const Divider(height: 16),
                    ],
                    Row(children: [
                      Text('Total', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(currency.format(total),
                          style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w800)),
                    ]),
                  ]),
                ),
              ),

              const SizedBox(height: 16),

              // Cupom de desconto
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.sell_outlined, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Cupom de desconto', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _couponCtrl,
                          enabled: _applied == null,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            hintText: 'Digite seu código',
                            suffixIcon: _applied != null
                                ? IconButton(
                                    onPressed: () => setState(() {
                                          _applied = null;
                                          _discountAmount = null;
                                          _couponCtrl.clear();
                                        }),
                                    icon: const Icon(Icons.close))
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _applied != null ? null : _applyCoupon,
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Aplicar'),
                      ),
                    ]),
                    if (_applied != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Código aplicado: ${_applied!.code}',
                            style: theme.textTheme.labelMedium?.copyWith(color: Colors.green)),
                      ),
                  ]),
                ),
              ),

              // Pagamento via Pix
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.qr_code_2, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Pagar com Pix', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                      Radio<String>(
                        value: 'pix',
                        groupValue: _selectedType,
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _selectedType = v);
                        },
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        'Somente Pix via PagBank (QR Code e copia-e-cola).',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _creatingPix ? null : () => _generateAndCreatePagBankPix(total: total),
                        icon: _creatingPix
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.qr_code_2),
                        label: Text(_creatingPix ? 'Criando cobrança...' : 'Gerar QR Code Pix (PagBank)'),
                      ),
                      if (_pixCopyPasteCodeError != null || _pixCopyPasteCode != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: theme.dividerColor.withValues(alpha: 0.35)),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Icon(Icons.content_paste_go, color: theme.colorScheme.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Pix copia e cola',
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              if (_pixCopyPasteCode != null)
                                IconButton(
                                  tooltip: 'Copiar código Pix',
                                  onPressed: _copyPixCode,
                                  icon: Icon(Icons.copy, color: theme.colorScheme.primary),
                                ),
                            ]),
                            const SizedBox(height: 8),
                            if (_pixCopyPasteCode != null)
                              SelectableText(
                                _pixCopyPasteCode!,
                                style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.25),
                              )
                            else
                              Text(
                                _pixCopyPasteCodeError ?? 'Não foi possível obter o código Pix.',
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                              ),
                            if (_pixCopyPasteCode == null && _lastCreatePixResponse != null) ...[
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _copyLastCreatePixResponse,
                                icon: const Icon(Icons.copy_all),
                                label: const Text('Copiar retorno (debug)'),
                              ),
                            ],
                          ]),
                        ),
                      ],
                    ]),
                  ]),
                ),
              ),

              const SizedBox(height: 16),

              // Pagamento via Cartão
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.credit_card, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Cartão de crédito', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                      Radio<String>(
                        value: 'card',
                        groupValue: _selectedType,
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _selectedType = v);
                          _scheduleInstallmentsRefreshIfNeeded(force: true);
                        },
                      ),
                    ]),
                    const SizedBox(height: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      child: _selectedType == 'card'
                          ? (!kIsWeb
                              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: theme.dividerColor.withValues(alpha: 0.35)),
                                    ),
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Row(children: [
                                        Icon(Icons.info_outline, color: theme.colorScheme.primary),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Cartão no iPhone/iPad',
                                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                          ),
                                        ),
                                      ]),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Nesta versão, o PagBank exige criptografia do cartão no cliente e isso está disponível apenas no Web. Você pode continuar pelo checkout web (abre no navegador).',
                                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3),
                                      ),
                                      const SizedBox(height: 12),
                                      FilledButton.icon(
                                        onPressed: _openCardOnWeb,
                                        icon: const Icon(Icons.open_in_new),
                                        label: const Text('Pagar com cartão no navegador'),
                                      ),
                                    ]),
                                  ),
                                  if (_cardError != null) ...[
                                    const SizedBox(height: 10),
                                    Text(_cardError!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                                  ],
                                ])
                              : Form(
                              key: _cardFormKey,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                // A publicKey é gerada automaticamente no clique do pagamento.
                                TextFormField(
                                  controller: _cardHolderCtrl,
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(
                                     labelText: 'Nome completo',
                                     hintText: 'Nome completo do portador',
                                  ),
                                  validator: _validateRequired,
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _cardNumberCtrl,
                                  keyboardType: TextInputType.number,
                                  textInputAction: TextInputAction.next,
                                  inputFormatters: const [CreditCardNumberInputFormatter()],
                                  decoration: const InputDecoration(
                                     labelText: 'Número do cartão',
                                     hintText: 'Número do cartão',
                                  ),
                                  validator: _validateCardNumber,
                                ),
                                const SizedBox(height: 12),

                                // Parcelas
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  switchInCurve: Curves.easeOut,
                                  switchOutCurve: Curves.easeIn,
                                  child: _buildInstallmentsField(theme: theme, currency: currency),
                                ),
                                const SizedBox(height: 12),
                                Row(children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _expMonthCtrl,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.next,
                                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                                       decoration: const InputDecoration(labelText: 'Mês', hintText: 'MM'),
                                      validator: _validateExpMonth,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _expYearCtrl,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.next,
                                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                                       decoration: const InputDecoration(labelText: 'Ano', hintText: 'AA ou AAAA'),
                                      validator: _validateExpYear,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _securityCodeCtrl,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.done,
                                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                                       decoration: const InputDecoration(labelText: 'CVV', hintText: 'CVV'),
                                      validator: _validateCvv,
                                      obscureText: true,
                                    ),
                                  ),
                                ]),
                                if (_cardError != null) ...[
                                  const SizedBox(height: 10),
                                  Text(_cardError!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                                ],
                                if (_cardSuccess != null) ...[
                                  const SizedBox(height: 10),
                                  Row(children: [
                                    Icon(Icons.check_circle_outline, color: theme.colorScheme.primary),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(_cardSuccess!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700))),
                                  ]),
                                ],
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: _payingWithCard ? null : () => _submitCardPayment(total: total),
                                  icon: _payingWithCard
                                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                      : const Icon(Icons.lock_outline),
                                  label: Text(_payingWithCard ? 'Processando...' : 'Pagar com cartão'),
                                ),
                              ]),
                              ))
                          : const SizedBox.shrink(),
                    ),
                  ]),
                ),
              ),

              const SizedBox(height: 16),

              // Pagamento via WhatsApp (link manual)
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.chat_bubble_outline, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Solicitar link de pagamento (WhatsApp)',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Radio<String>(
                        value: 'whatsapp',
                        groupValue: _selectedType,
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _selectedType = v);
                        },
                      ),
                    ]),
                    const SizedBox(height: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      child: _selectedType == 'whatsapp'
                          ? Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: theme.dividerColor.withValues(alpha: 0.35)),
                              ),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Icon(Icons.info_outline, color: theme.colorScheme.primary),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Você receberá uma solicitação no WhatsApp',
                                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ]),
                                const SizedBox(height: 8),
                                Text(
                                  'Ao continuar, o app vai perguntar as parcelas e abrir o WhatsApp com uma mensagem pronta (valor + produto) para você gerar o link e enviar ao cliente.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3),
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: _creatingOrderAfterPayment ? null : () => _requestWhatsAppPaymentLink(total: total),
                                  icon: _creatingOrderAfterPayment
                                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                      : const Icon(Icons.send_rounded),
                                  label: const Text('Solicitar link no WhatsApp'),
                                ),
                              ]),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // External opening removed to prevent unintended redirects (e.g., WhatsApp). Users can copy the link instead.

  Future<void> _finalizeOrderAfterPayment({
    required double total,
    required String paymentType,
    required String paymentLabel,
    required String paymentProvider,
    required String paymentProviderRef,
    bool navigateToHistory = true,
    String? discountCode,
    int? discountPercent,
    double? discountAmount,
  }) async {
    try {
      final isPix = paymentType.toLowerCase() == 'pix';
      if (_createdOrderId != null) {
        debugPrint('PaymentFinalize: order already created id=$_createdOrderId');
        if (navigateToHistory && mounted) {
          final q = isPix ? 'pending=' : 'show=';
          context.go('/purchase-history?$q' + Uri.encodeComponent(_createdOrderId!));
        }
        return;
      }
      if (_creatingOrderAfterPayment) return;
      setState(() {
        _creatingOrderAfterPayment = true;
      });

      // Idempotency guard: if an order already exists for this payment reference,
      // reuse it instead of creating a second order.
      try {
        final existing = await _orderRepo.findMineByPaymentRef(paymentProvider: paymentProvider, paymentProviderRef: paymentProviderRef);
        if (existing != null) {
          _createdOrderId = existing;
          debugPrint('PaymentFinalize: existing order found for paymentRef=$paymentProvider/$paymentProviderRef -> $existing');
          if (!mounted) return;
          if (navigateToHistory) {
            final q = isPix ? 'pending=' : 'show=';
            context.go('/purchase-history?$q' + Uri.encodeComponent(existing));
          }
          return;
        }
      } catch (e) {
        debugPrint('PaymentFinalize: idempotency lookup failed (continuing): $e');
      }

      final user = fb_auth.FirebaseAuth.instance.currentUser;
      if (user == null || (user.isAnonymous)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Faça login para finalizar o pedido.')));
        context.go('/login');
        return;
      }

      // Prefer client profile to populate fiscal/shipping data
      Client? client;
      try {
        client = await _clientRepo.findByUid(user.uid);
      } catch (e) {
        debugPrint('PaymentFinalize: findByUid failed: $e');
      }

      if (client == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Complete seu cadastro para finalizar.')));
        // levar ao cadastro rápido
        context.push('/cadastro-cliente');
        return;
      }

      // Map Client -> OrderInfo fields
      final addr = client.addressData;
      final app = context.read<AppState>();
      final Map<String, int> items = <String, int>{};
      if ((widget.partId ?? '').isNotEmpty) {
        items[widget.partId!] = widget.quantity;
      } else {
        items.addAll(app.cartItems);
      }
      final order = OrderInfo(
        id: 'tmp',
        userId: '-',
        userEmail: '-',
        orderTitle: widget.title,
        items: items,
        imageUrl: widget.imageUrl,
        quantity: widget.quantity,
        total: total,
        createdAt: DateTime.now(),
        discountCode: discountCode,
        discountPercent: discountPercent,
        discountAmount: discountAmount,
        paymentType: paymentType,
        paymentLabel: paymentLabel,
        paymentProvider: paymentProvider,
        paymentProviderRef: paymentProviderRef,
        // Important: we only mark orders as confirmed after PagBank server-side
        // confirmation (webhook). Creating here means "pedido criado".
        paymentStatus: (paymentType.toLowerCase() == 'pix') ? 'awaiting_pix' : 'pending',
        nomeRazao: client.name,
        cpfCnpj: client.document ?? '',
        inscricaoEstadual: client.ie,
        telefone: client.phone ?? '',
        cep: addr?.cep ?? '',
        endereco: addr?.logradouro ?? (client.address ?? ''),
        numero: addr?.numero ?? '',
        complemento: addr?.complemento,
        bairro: addr?.bairro ?? '',
        cidade: addr?.cidade ?? '',
        estado: addr?.uf ?? '',
      );

      // Create order
      String orderId = '';
      try {
        orderId = await _orderRepo.create(order);
        _createdOrderId = orderId;
      } catch (e) {
        debugPrint('PaymentFinalize: order create failed: $e');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao finalizar. Tente novamente.')));
        return;
      }

       // IMPORTANT:
       // - For Pix, we must NOT treat the purchase as finalized client-side.
       //   We also must NOT clear the cart yet, because payment can still fail/expire.
       //   The order will move to "confirmed" only after PagBank webhook confirmation.
       // - For card/online, we can clear the cart after the payment attempt completes.
       if (!isPix && (widget.partId ?? '').isEmpty && app.cartItems.isNotEmpty) {
         app.clearCart();
       }

      if (!mounted) return;
       ScaffoldMessenger.of(context).showSnackBar(
         SnackBar(content: Text(isPix ? 'Pedido criado. Aguardando confirmação do Pix.' : 'Pedido criado!')),
       );
       if (navigateToHistory) {
         final q = isPix ? 'pending=' : 'show=';
         context.go('/purchase-history?$q' + Uri.encodeComponent(orderId));
       }
    } catch (e) {
      debugPrint('PaymentFinalize unexpected error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ocorreu um erro ao finalizar.')));
    } finally {
      if (mounted) {
        setState(() {
          _creatingOrderAfterPayment = false;
        });
      }
    }
  }

  Future<void> _applyCoupon() async {
    try {
      final raw = _couponCtrl.text.trim();
      if (raw.isEmpty) return;
      final found = await _discountRepo.getByCode(raw);
      if (found == null || !found.isValidNow) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Código inválido ou expirado.')));
        }
        return;
      }
      final amount = (widget.total * (found.percent / 100)).toDouble();
      setState(() {
        _applied = found;
        _discountAmount = amount;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Cupom aplicado: ${found.percent}% de desconto')));
      }
    } catch (e) {
      debugPrint('apply coupon failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao validar código.')));
      }
    }
  }
}

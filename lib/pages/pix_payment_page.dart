import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/config/app_keys.dart';
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/models/discount_code.dart';
import 'package:truckfastapp/services/client_repository.dart';
import 'package:truckfastapp/services/discount_code_repository.dart';
import 'package:truckfastapp/services/pagbank_pix_payload.dart';
import 'package:truckfastapp/services/pagbank_service.dart';

class PixPaymentPage extends StatefulWidget {
  const PixPaymentPage({super.key, required this.title, required this.total, this.quantity = 1, this.imageUrl, this.auctionId, this.partId, this.orderId});
  final String title;
  final double total;
  final int quantity;
  final String? imageUrl;
  final String? auctionId;
  // Opcional: quando o pagamento refere-se a um item do marketplace, propagar o id
  final String? partId;
  // Opcional: quando o pagamento vem de um pedido já criado (ex.: leilão encerrado)
  final String? orderId;

  @override
  State<PixPaymentPage> createState() => _PixPaymentPageState();
}

class _PixPaymentPageState extends State<PixPaymentPage> {
  final ScrollController _scrollController = ScrollController();
  late final DiscountCodeRepository _discountRepo;
  final _couponCtrl = TextEditingController();
  DiscountCode? _applied;
  double? _discountAmount;

  final PagBankService _pagBank = PagBankService();
  bool _creatingPix = false;
  String? _pixCopyPasteCode;
  String? _pixCopyPasteCodeError;
  String? _pagBankReferenceId;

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
      debugPrint('PixPayment: no ScaffoldMessenger available to show Pix JSON SnackBar');
      return;
    }

    final String? preview = prettyJson == null ? null : _snackBarJsonPreview(prettyJson);

    debugPrint('PixPayment: showing Pix generated SnackBar (json=${prettyJson != null})');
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
                      debugPrint('PixPayment: failed to copy JSON to clipboard: $e');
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

  // ignore: unused_element
  Future<void> _showPixCopyPasteBottomSheet({required String code}) async {
    if (!mounted) return;
    try {
      // Microtask: evita competir com SnackBar/State updates no mesmo frame.
      await Future<void>.microtask(() {});
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        // `useRootNavigator` pode falhar dependendo de como o app está montando
        // Navigators com go_router; o default costuma ser mais robusto.
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheetContext) {
          final theme = Theme.of(sheetContext);
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.of(sheetContext).viewInsets.bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pix (copia e cola)', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(
                    'Copie o código abaixo e cole no app do seu banco.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.45),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: SelectableText(code, style: theme.textTheme.bodySmall?.copyWith(height: 1.35, fontFamily: 'monospace')),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            try {
                              await Clipboard.setData(ClipboardData(text: code));
                              if (!sheetContext.mounted) return;
                              ScaffoldMessenger.of(sheetContext).showSnackBar(const SnackBar(content: Text('Código Pix copiado')));
                            } catch (e) {
                              debugPrint('PixPayment: failed to copy Pix code: $e');
                            }
                          },
                          icon: const Icon(Icons.copy_all),
                          label: const Text('Copiar código'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => sheetContext.pop(),
                          icon: const Icon(Icons.close),
                          label: const Text('Fechar'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    } catch (e) {
      debugPrint('PixPayment: failed to open Pix copy/paste sheet: $e');
    }
  }

  Future<void> _generateAndCreatePagBankPix({required double total}) async {
    debugPrint('PixPayment: _generateAndCreatePagBankPix start total=$total');
    if (_creatingPix) return;
    try {
      setState(() => _creatingPix = true);

    // 1) Busca (opcional) do cliente do usuário logado.
    Client? client;
    try {
      final user = fb_auth.FirebaseAuth.instance.currentUser;
      if (user != null) {
        final clients = ClientRepository(FirebaseFirestore.instance, FirebaseStorage.instance);
        client = await clients.findByUid(user.uid);
        client ??= await clients.findByEmail(user.email ?? '');
      }
    } catch (e) {
      debugPrint('PixPayment: failed to resolve client for PagBank JSON: $e');
    }

    // 2) Monta payload (sem chamada externa).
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

    // 3) Envia o payload para a callable createPix (sem alterar o JSON).
    final resp = await _pagBank.createPix(payload: payload);
    debugPrint('PixPayment: createPix response: $resp');

    if (!mounted) return;

    final pixCode = PagBankService.tryExtractPixCopyPasteCode(resp);
    if (pixCode != null) {
      debugPrint('PixPayment: extracted Pix code length=${pixCode.length}');
      setState(() {
        _pixCopyPasteCode = pixCode;
        _pixCopyPasteCodeError = null;
        _pagBankReferenceId = referenceId;
      });
      _scrollToPixCodeIfNeeded();

      // 4) Feedback de sucesso.
      // Obs: SnackBar não é ideal para payload grande; o JSON completo fica no Debug Console.
      _showPixGeneratedSuccess();
    } else {
      setState(() {
        _pixCopyPasteCode = null;
        _pixCopyPasteCodeError = 'Não consegui extrair result.response.qr_codes[0].text.';
        _pagBankReferenceId = null;
      });
      debugPrint('PixPayment: could not find Pix copy/paste code in createPix response');
      (AppKeys.scaffoldMessengerKey.currentState ?? ScaffoldMessenger.of(context))
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            backgroundColor: Theme.of(context).colorScheme.inverseSurface,
            content: Text(
              'Não encontrei o código Pix (copia e cola) na resposta. Veja o Debug Console para o JSON completo.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onInverseSurface),
            ),
          ),
        );
    }
    } catch (e, st) {
      debugPrint('PixPayment: failed generating/calling createPix: $e');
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

  // ignore: unused_element
  Future<void> _showPagBankJsonPreview({required String pretty, required String referenceId}) async {
    if (!mounted) return;
    try {
      await Future<void>.delayed(Duration.zero);
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        debugPrint('PixPayment: opening JSON preview bottom sheet (rootNavigator=true)');
        try {
          await showModalBottomSheet<void>(
            context: context,
            useRootNavigator: true,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (sheetContext) {
              final theme = Theme.of(sheetContext);
              return SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.of(sheetContext).viewInsets.bottom),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('JSON PagBank (prévia)', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text('Reference ID: $referenceId', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.55),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(12),
                            child: SelectableText(pretty, style: theme.textTheme.bodySmall?.copyWith(height: 1.35, fontFamily: 'monospace')),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: pretty));
                                if (!sheetContext.mounted) return;
                                ScaffoldMessenger.of(sheetContext).showSnackBar(const SnackBar(content: Text('JSON copiado')));
                              },
                              icon: const Icon(Icons.copy_all),
                              label: const Text('Copiar JSON'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => sheetContext.pop(),
                              icon: const Icon(Icons.close),
                              label: const Text('Fechar'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
          debugPrint('PixPayment: JSON preview bottom sheet closed');
        } catch (e, st) {
          debugPrint('PixPayment: failed to show JSON bottom sheet (inside postFrame): $e');
          debugPrint(st.toString());
          await Clipboard.setData(ClipboardData(text: pretty));
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir a prévia. JSON copiado.')));
        }
      });
    } catch (e, st) {
      debugPrint('PixPayment: failed to schedule JSON bottom sheet: $e');
      debugPrint(st.toString());
      await Clipboard.setData(ClipboardData(text: pretty));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir a prévia. JSON copiado.')));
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
    _discountRepo = DiscountCodeRepository(FirebaseFirestore.instance);
  }

  @override
  void dispose() {
    _couponCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToPixCodeIfNeeded() {
    if (!mounted) return;
    if (_pixCopyPasteCode == null) return;
    if (!_scrollController.hasClients) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final double total = (_applied == null ? widget.total : (widget.total - (_discountAmount ?? 0))).clamp(0.0, double.infinity).toDouble();
    return Scaffold(
      appBar: const BackAppBar(title: Text('Pagamento via Pix')),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.assignment, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(widget.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                  Text(currency.format(total), style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w800)),
                ]),
                if (_applied != null) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Text('Subtotal: ', style: theme.textTheme.bodySmall),
                    Text(currency.format(widget.total), style: theme.textTheme.bodySmall),
                    const Spacer(),
                    Text('-${currency.format(_discountAmount ?? 0)}', style: theme.textTheme.bodySmall?.copyWith(color: Colors.green)),
                  ]),
                ],
                if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(widget.imageUrl!, height: 120, width: double.infinity, fit: BoxFit.cover),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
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
                  OutlinedButton.icon(onPressed: _applied != null ? null : _applyCoupon, icon: const Icon(Icons.check_circle_outline), label: const Text('Aplicar')),
                ]),
                if (_applied != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Código aplicado: ${_applied!.code}', style: theme.textTheme.labelMedium?.copyWith(color: Colors.green)),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.qr_code_2, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Text('Pix via PagBank', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _creatingPix ? null : () => _generateAndCreatePagBankPix(total: total),
                  icon: _creatingPix ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.qr_code_2),
                  label: Text(_creatingPix ? 'Criando cobrança...' : 'Gerar QR Code Pix (PagBank)'),
                ),
                if (_pixCopyPasteCode == null && _pixCopyPasteCodeError != null) ...[
                  const SizedBox(height: 14),
                  DecoratedBox(
                    decoration: BoxDecoration(color: theme.colorScheme.errorContainer.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(Icons.info_outline, color: theme.colorScheme.onErrorContainer),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_pixCopyPasteCodeError!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onErrorContainer, height: 1.35))),
                      ]),
                    ),
                  ),
                ],
                if (_pixCopyPasteCode != null) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    Icon(Icons.qr_code, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Pix (copia e cola)', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
                  ]),
                  const SizedBox(height: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: SelectableText(_pixCopyPasteCode!, style: theme.textTheme.bodySmall?.copyWith(height: 1.35, fontFamily: 'monospace')),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final code = _pixCopyPasteCode;
                      if (code == null) return;
                      try {
                        await Clipboard.setData(ClipboardData(text: code));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Código Pix copiado')));
                      } catch (e) {
                        debugPrint('PixPayment: failed to copy Pix code (inline): $e');
                      }
                    },
                    icon: const Icon(Icons.copy_all),
                    label: const Text('Copiar código Pix'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: (_pagBankReferenceId == null) ? null : () {
                      final ref = _pagBankReferenceId;
                      final code = _pixCopyPasteCode;
                      if (ref == null || code == null) return;

                      context.push(
                        '/checkout-info',
                        extra: {
                          'title': widget.title,
                          'total': total,
                          'quantity': widget.quantity,
                          if ((widget.imageUrl ?? '').isNotEmpty) 'imageUrl': widget.imageUrl,
                          if ((widget.partId ?? '').isNotEmpty) 'partId': widget.partId,
                          if ((widget.auctionId ?? '').isNotEmpty) 'auctionId': widget.auctionId,
                          if ((widget.orderId ?? '').isNotEmpty) 'orderId': widget.orderId,
                          'paymentType': 'pix',
                          'paymentLabel': 'Pix • PagBank',
                          'paymentProvider': 'pagbank',
                          'paymentProviderRef': ref,
                          if (_applied != null) 'discountCode': _applied!.code,
                          if (_applied != null) 'discountPercent': _applied!.percent,
                          if (_discountAmount != null) 'discountAmount': _discountAmount,
                        },
                      );
                    },
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Continuar'),
                  ),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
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

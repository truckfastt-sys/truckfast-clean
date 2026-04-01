import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/models/order.dart';
import 'package:truckfastapp/services/order_repository.dart';
import 'package:truckfastapp/config/branding.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/services/client_repository.dart';
import 'package:truckfastapp/services/cep_service.dart';
import 'package:truckfastapp/utils/br_input_formatters.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/services/part_repository.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';

class CheckoutInfoPage extends StatefulWidget {
  const CheckoutInfoPage({
    super.key,
    required this.title,
    required this.total,
    required this.quantity,
    this.imageUrl,
    this.paymentType,
    this.paymentLabel,
    this.paymentProvider,
    this.paymentProviderRef,
    this.existingOrderId,
    this.discountCode,
    this.discountPercent,
    this.discountAmount,
    this.partId,
    this.auctionId,
  });
  final String title;
  final double total;
  final int quantity;
  final String? imageUrl;
  final String? paymentType;
  final String? paymentLabel;
  final String? paymentProvider;
  final String? paymentProviderRef;
  // Se o pedido já foi criado anteriormente (ex.: QR Pix gerado), passamos o id
  // para apenas atualizar os dados fiscais/endereço e evitar duplicação.
  final String? existingOrderId;
  final String? discountCode;
  final int? discountPercent;
  final double? discountAmount;
  // Optional: when checkout refers to a single part
  final String? partId;
  final String? auctionId;

  @override
  State<CheckoutInfoPage> createState() => _CheckoutInfoPageState();
}

class _CheckoutInfoPageState extends State<CheckoutInfoPage> {
  final _formKey = GlobalKey<FormState>();
  late final OrderRepository _repo;
  late final ClientRepository _clientRepo;
  late final PartRepository _partRepo;

  // Controllers
  final _nomeRazaoCtrl = TextEditingController();
  final _cpfCnpjCtrl = TextEditingController();
  final _ieCtrl = TextEditingController();
  final _telCtrl = TextEditingController();
  final _cepCtrl = TextEditingController();
  final _endCtrl = TextEditingController();
  final _numCtrl = TextEditingController();
  final _compCtrl = TextEditingController();
  final _bairroCtrl = TextEditingController();
  final _cidadeCtrl = TextEditingController();
  final _estadoCtrl = TextEditingController();

  bool _saving = false;
  bool _lookingUpCep = false;
  Timer? _cepDebounce;

  @override
  void initState() {
    super.initState();
    _repo = OrderRepository(FirebaseFirestore.instance);
    _clientRepo = ClientRepository(FirebaseFirestore.instance, FirebaseStorage.instance);
    _partRepo = PartRepository(FirebaseFirestore.instance);
  }

  @override
  void dispose() {
    _nomeRazaoCtrl.dispose();
    _cpfCnpjCtrl.dispose();
    _ieCtrl.dispose();
    _telCtrl.dispose();
    _cepCtrl.dispose();
    _endCtrl.dispose();
    _numCtrl.dispose();
    _compCtrl.dispose();
    _bairroCtrl.dispose();
    _cidadeCtrl.dispose();
    _estadoCtrl.dispose();
    _cepDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: const BackAppBar(title: Text('Dados para NF e Envio')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              // Resumo
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Resumo', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(widget.title, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 4),
                    Row(children: [
                      Text('Qtd: ${widget.quantity}', style: theme.textTheme.labelMedium),
                      const Spacer(),
                      Text('Total: R\$ ${widget.total.toStringAsFixed(2)}', style: theme.textTheme.labelMedium),
                    ]),
                    if ((widget.discountCode ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(children: [
                        Text('Cupom: ${widget.discountCode} (${widget.discountPercent}%)', style: theme.textTheme.labelMedium),
                        const Spacer(),
                        Text('-R\$ ${(widget.discountAmount ?? 0).toStringAsFixed(2)}', style: theme.textTheme.labelMedium?.copyWith(color: Colors.green)),
                      ]),
                    ],
                    if ((widget.paymentType ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(children: [
                          Icon(Icons.payments, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Expanded(child: Text('Forma de pagamento: ${widget.paymentLabel ?? widget.paymentType}', style: theme.textTheme.bodyMedium)),
                        ]),
                      ),
                  ]),
                ),
              ),

              const SizedBox(height: 16),

              Text('Dados Fiscais', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _LabeledField(
                label: 'Nome/Razão Social',
                controller: _nomeRazaoCtrl,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o nome/razão social' : null,
              ),
              _LabeledField(
                label: 'CPF ou CNPJ',
                controller: _cpfCnpjCtrl,
                keyboardType: TextInputType.number,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o CPF/CNPJ' : null,
              ),
              _LabeledField(label: 'Inscrição Estadual (opcional)', controller: _ieCtrl),
              _LabeledField(
                label: 'WhatsApp',
                controller: _telCtrl,
                keyboardType: TextInputType.phone,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o WhatsApp' : null,
              ),

              const SizedBox(height: 12),
              Text('Endereço de Envio', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              // CEP com busca automática (sem botão de lupa)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: _cepCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, CepInputFormatter()],
                  decoration: InputDecoration(
                    labelText: 'CEP',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    suffixIcon: _lookingUpCep
                        ? const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : null,
                  ),
                  validator: (v) => (v == null || onlyDigits(v).length != 8) ? 'Informe um CEP válido' : null,
                  onChanged: _onCepChanged,
                  onFieldSubmitted: (_) => _lookupCep(),
                ),
              ),
              _LabeledField(
                label: 'Endereço',
                controller: _endCtrl,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o endereço' : null,
              ),
              Row(children: [
                Expanded(
                  child: _LabeledField(
                    label: 'Número',
                    controller: _numCtrl,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o número' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: _LabeledField(label: 'Complemento (opcional)', controller: _compCtrl)),
              ]),
              _LabeledField(
                label: 'Bairro',
                controller: _bairroCtrl,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o bairro' : null,
              ),
              Row(children: [
                Expanded(
                  child: _LabeledField(
                    label: 'Cidade',
                    controller: _cidadeCtrl,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe a cidade' : null,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 96,
                  child: _LabeledField(
                    label: 'UF',
                    controller: _estadoCtrl,
                    textCapitalization: TextCapitalization.characters,
                    validator: (v) => (v == null || v.trim().length != 2) ? 'UF' : null,
                  ),
                ),
              ]),

              const SizedBox(height: 16),

              FilledButton.icon(
                onPressed: _saving ? null : _onSubmit,
                icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check_circle),
                label: const Text('Enviar dados'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onSubmit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final payType = (widget.paymentType ?? '').trim().toLowerCase();
      final payProvider = (widget.paymentProvider ?? '').trim().toLowerCase();
      // IMPORTANT:
      // Creating the order at this stage means only "pedido criado".
      // For PagBank (Pix or Card), the purchase must only be finalized after
      // server-side confirmation (webhook). So we MUST persist a pending status.
      String? initialPaymentStatus;
      if (payProvider == 'pagbank') {
        if (payType == 'pix') {
          initialPaymentStatus = 'awaiting_pix';
        } else if (payType.isNotEmpty) {
          initialPaymentStatus = 'pending';
        }
      } else if (payProvider == 'whatsapp' || payType.startsWith('whatsapp')) {
        initialPaymentStatus = 'awaiting_whatsapp_link';
      }

      // Monta o objeto com os dados do formulário (id temporário)
      var info = OrderInfo(
        id: 'tmp',
        userId: '-',
        userEmail: '-',
        orderTitle: widget.title,
        imageUrl: widget.imageUrl,
        auctionId: widget.auctionId,
        quantity: widget.quantity,
        total: widget.total,
        createdAt: DateTime.now(),
        discountCode: widget.discountCode,
        discountPercent: widget.discountPercent,
        discountAmount: widget.discountAmount,
        paymentType: widget.paymentType,
        paymentLabel: widget.paymentLabel,
        paymentProvider: widget.paymentProvider,
        paymentProviderRef: widget.paymentProviderRef,
        paymentStatus: initialPaymentStatus,
        nomeRazao: _nomeRazaoCtrl.text.trim(),
        cpfCnpj: _cpfCnpjCtrl.text.trim(),
        inscricaoEstadual: _ieCtrl.text.trim().isEmpty ? null : _ieCtrl.text.trim(),
        telefone: _telCtrl.text.trim(),
        cep: _cepCtrl.text.trim(),
        endereco: _endCtrl.text.trim(),
        numero: _numCtrl.text.trim(),
        complemento: _compCtrl.text.trim().isEmpty ? null : _compCtrl.text.trim(),
        bairro: _bairroCtrl.text.trim(),
        cidade: _cidadeCtrl.text.trim(),
        estado: _estadoCtrl.text.trim().toUpperCase(),
      );

      // 1) Persistência no Firestore (create OU update existente para evitar duplicação)
      final existingId = widget.existingOrderId;
      if (existingId != null && existingId.isNotEmpty) {
        // Atualiza somente campos relevantes; não sobrescreveremos createdAt, userId/email, total/quantity
        try {
          final updates = <String, dynamic>{
            'nomeRazao': info.nomeRazao,
            'cpfCnpj': info.cpfCnpj,
            'inscricaoEstadual': info.inscricaoEstadual,
            'telefone': info.telefone,
            'cep': info.cep,
            'endereco': info.endereco,
            'numero': info.numero,
            'complemento': info.complemento,
            'bairro': info.bairro,
            'cidade': info.cidade,
            'estado': info.estado,
            if ((widget.paymentType ?? '').isNotEmpty) 'paymentType': widget.paymentType,
            if ((widget.paymentLabel ?? '').isNotEmpty) 'paymentLabel': widget.paymentLabel,
            if ((widget.paymentProvider ?? '').isNotEmpty) 'paymentProvider': widget.paymentProvider,
            if ((widget.paymentProviderRef ?? '').isNotEmpty) 'paymentProviderRef': widget.paymentProviderRef,
            if ((widget.discountCode ?? '').isNotEmpty) 'discountCode': widget.discountCode,
            if (widget.discountPercent != null) 'discountPercent': widget.discountPercent,
            if (widget.discountAmount != null) 'discountAmount': widget.discountAmount,
            'updatedAt': FieldValue.serverTimestamp(),
          };
          debugPrint('CheckoutInfo: updating existing order id=$existingId to avoid duplicate');
          await _repo.update(existingId, updates);
          info = info.copyWith(id: existingId);
        } catch (e) {
          debugPrint('CheckoutInfo: update existing order failed, falling back to create. Error: $e');
          // Fallback seguro: cria um novo (ainda que raro), para não travar o fluxo do cliente
          final savedId = await _repo.create(info);
          info = info.copyWith(id: savedId);
          debugPrint('CheckoutInfo: fallback created new order id=$savedId');
        }
      } else {
        // Fluxo original: criar novo pedido
        try {
          final savedId = await _repo.create(info);
          info = info.copyWith(id: savedId);
          debugPrint('Order info created id=$savedId');
        } catch (e) {
          debugPrint('Falha ao salvar no Firestore (orders): $e');
          rethrow;
        }
      }

      // 2) Upsert automático em Cadastro de Clientes
      try {
        await _upsertClientFrom(info);
      } catch (e) {
        debugPrint('Falha ao salvar cliente automaticamente: $e');
      }

      // 3) Debitar estoque (single item ou itens do carrinho)
      // IMPORTANT: for Pix (PagBank), we only debit inventory after server-side
      // confirmation. The PagBank webhook should confirm payment and then perform
      // any finalization steps.
      final shouldDebitNow = !((payType == 'pix' && payProvider == 'pagbank') || payType.startsWith('whatsapp') || payProvider == 'whatsapp');
      if (shouldDebitNow) {
        try {
          await _debitInventory();
        } catch (e) {
          debugPrint('CheckoutInfo: falha ao debitar estoque: $e');
          // Não bloqueia o fluxo principal
        }
      } else {
        debugPrint('CheckoutInfo: skipping inventory debit because Pix is not confirmed yet');
      }

      if (!mounted) return;
      final snackText = payType.startsWith('whatsapp')
          ? 'Pedido criado. Abrindo WhatsApp para solicitar o link...'
          : (shouldDebitNow ? 'Dados enviados com sucesso.' : 'Dados enviados. Aguardando confirmação do Pix.');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(snackText)));

      // Para WhatsApp, abre mensagem para o número configurado e depois segue para o histórico.
      if (payType.startsWith('whatsapp')) {
        await _openWhatsAppLinkRequest(orderId: info.id, orderTitle: info.orderTitle, total: info.total, quantity: info.quantity, buyerName: info.nomeRazao, buyerPhone: info.telefone);
      }

      context.go('/purchase-history');
    } catch (e) {
      debugPrint('submit order info error (inesperado): $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao enviar dados. Tente novamente.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openWhatsAppLinkRequest({
    required String orderId,
    required String orderTitle,
    required double total,
    required int quantity,
    required String buyerName,
    required String buyerPhone,
  }) async {
    try {
      final auth = fb_auth.FirebaseAuth.instance;
      final email = auth.currentUser?.email ?? '';

      // Try to resolve orderNumber (optional) for a nicer message
      String orderNumber = '';
      try {
        final snap = await FirebaseFirestore.instance.collection('orders').doc(orderId).get();
        final data = snap.data();
        if (data != null && data['orderNumber'] is String) {
          orderNumber = (data['orderNumber'] as String).trim();
        }
      } catch (e) {
        debugPrint('CheckoutInfo: failed to fetch orderNumber for WhatsApp message: $e');
      }

      final brl = total.toStringAsFixed(2);
      final orderRef = orderNumber.isNotEmpty ? orderNumber : orderId;

      final msg = [
        'Olá! Preciso de um link de pagamento para este pedido:',
        'Pedido: $orderRef',
        'Produto: $orderTitle',
        'Quantidade: $quantity',
        'Total: R\$ $brl',
        if (buyerName.trim().isNotEmpty) 'Cliente: ${buyerName.trim()}',
        if (buyerPhone.trim().isNotEmpty) 'WhatsApp do cliente: ${buyerPhone.trim()}',
        if (email.trim().isNotEmpty) 'E-mail: ${email.trim()}',
        '',
        'Por favor, gere o link e me envie para finalizar a compra.',
      ].join('\n');

      final phone = Branding.supportWhatsAppPhone.trim();
      final encoded = Uri.encodeComponent(msg);
      final uri = (phone.isNotEmpty)
          ? Uri.parse('https://wa.me/$phone?text=$encoded')
          : Uri.parse('https://wa.me/?text=$encoded');

      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        debugPrint('CheckoutInfo: launchUrl returned false for WhatsApp uri=$uri');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')));
      }
    } catch (e) {
      debugPrint('CheckoutInfo: WhatsApp link request failed: $e');
    }
  }

  Future<void> _upsertClientFrom(OrderInfo info) async {
    final auth = fb_auth.FirebaseAuth.instance;
    final uid = auth.currentUser?.uid;
    final email = auth.currentUser?.email ?? '';

    // Monta endereço consolidado em uma única string
    final comp = info.complemento?.isNotEmpty == true ? ' - ${info.complemento}' : '';
    final address = '${info.endereco}, ${info.numero}$comp — ${info.bairro}, ${info.cidade}/${info.estado} — CEP ${info.cep}';

    // Tenta localizar cliente existente por UID > Documento > E-mail
    Client? existing;
    if (uid != null) {
      existing = await _clientRepo.findByUid(uid);
    }
    if (existing == null && info.cpfCnpj.isNotEmpty) {
      existing = await _clientRepo.findByDocument(info.cpfCnpj);
    }
    if (existing == null && email.isNotEmpty) {
      existing = await _clientRepo.findByEmail(email);
    }

    if (existing != null) {
      final updated = existing.copyWith(
        name: info.nomeRazao,
        email: email.isNotEmpty ? email : existing.email,
        phone: info.telefone.isNotEmpty ? info.telefone : existing.phone,
        document: info.cpfCnpj.isNotEmpty ? info.cpfCnpj : existing.document,
        address: address,
      );
      await _clientRepo.update(updated);
      debugPrint('Cliente atualizado automaticamente (id=${existing.id})');
    } else {
      final toCreate = Client(
        id: 'new',
        name: info.nomeRazao,
        email: email, // pode ser vazio se não autenticado
        phone: info.telefone.isNotEmpty ? info.telefone : null,
        document: info.cpfCnpj.isNotEmpty ? info.cpfCnpj : null,
        address: address,
        notes: null,
      );
      final newId = await _clientRepo.add(toCreate, uid: uid);
      debugPrint('Cliente criado automaticamente (id=$newId)');
      }
   }

  Future<void> _debitInventory() async {
    try {
      final app = context.read<AppState>();
      final Map<String, int> items = <String, int>{};
      if ((widget.partId ?? '').isNotEmpty) {
        items[widget.partId!] = widget.quantity;
      } else {
        items.addAll(app.cartItems);
      }
      if (items.isEmpty) return;
      await _partRepo.decrementStockBatch(items);
      // Limpa carrinho quando aplicável
      if ((widget.partId ?? '').isEmpty && app.cartItems.isNotEmpty) {
        app.clearCart();
      }
    } catch (e) {
      rethrow;
    }
  }
 
  // WhatsApp redirection removed as requested — data is saved directly in Admin Clients

  void _onCepChanged(String _) {
    _cepDebounce?.cancel();
    _cepDebounce = Timer(const Duration(milliseconds: 400), () {
      final d = onlyDigits(_cepCtrl.text);
      if (d.length == 8) {
        _lookupCep();
      }
    });
  }

  Future<void> _lookupCep() async {
    final digits = onlyDigits(_cepCtrl.text);
    if (digits.length != 8) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe um CEP válido (8 dígitos)')));
      return;
    }
    setState(() => _lookingUpCep = true);
    try {
      final r = await CepService.fetch(digits);
      _endCtrl.text = r.logradouro;
      _bairroCtrl.text = r.bairro;
      _cidadeCtrl.text = r.cidade;
      _estadoCtrl.text = r.uf.toUpperCase();
      _cepCtrl.text = r.cep;
    } catch (e) {
      debugPrint('Falha ao buscar CEP: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível buscar o CEP')));
      }
    } finally {
      if (mounted) setState(() => _lookingUpCep = false);
    }
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.controller,
    this.keyboardType,
    this.validator,
    this.textCapitalization = TextCapitalization.none,
  });

  final String label;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        textCapitalization: textCapitalization,
        decoration: InputDecoration(labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
        validator: validator,
      ),
    );
  }
}

import 'package:cloud_firestore/cloud_firestore.dart';

/// Dados de faturamento e envio submetidos após a compra
class OrderInfo {
  final String id;
  final String userId;
  final String userEmail;
  final String orderTitle;
  /// Items purchased in this order. Key is `partId`, value is quantity.
  ///
  /// This is used to debit inventory server-side.
  final Map<String, int> items;
  // Número/código do pedido, gerado automaticamente (ex.: 05032026-0001)
  final String? orderNumber;
  // Optional image thumbnail for the purchased item
  final String? imageUrl;
  // Optional: reference to the auction this order came from
  final String? auctionId;
  final int quantity;
  final double total;
  final DateTime createdAt;

  // Desconto aplicado (opcional)
  final String? discountCode; // ex.: TRUCK10
  final int? discountPercent; // 1..100
  final double? discountAmount; // valor abatido do total original

  // Pagamento (opcional)
  final String? paymentType; // ex: 'pix', 'pagbank', 'card'
  final String? paymentLabel; // ex: 'Pix • 10529581000107'
  final String? paymentProvider; // ex: 'manual', 'pagbank'
  final String? paymentProviderRef; // ex: link do pagbank ou chave pix

  /// Payment lifecycle status (optional)
  /// Examples:
  /// - 'awaiting_pix' (order created, awaiting payment)
  /// - 'confirmed'
  final String? paymentStatus;

  // Dados fiscais
  final String nomeRazao;
  final String cpfCnpj;
  final String? inscricaoEstadual; // opcional
  final String telefone;

  // Endereço envio
  final String cep;
  final String endereco;
  final String numero;
  final String? complemento;
  final String bairro;
  final String cidade;
  final String estado;

  // Envio (admin)
  // Status de envio: 'aguardando_envio' | 'postado' | 'em_transporte' | 'entregue'
  final String? shippingStatus;
  // Código de rastreio (ex: Correios: LB123456789BR)
  final String? trackingCode;
  // Valor do frete definido pelo admin
  final double? shippingCost;
  // Cobrança automática do frete
  final String? shippingPaymentType; // 'pix' | 'pagbank'
  final String? shippingPaymentRef; // chave pix ou link
  final bool shippingPaid; // se o cliente confirmou pagamento do frete
  final DateTime? shippingChargeCreatedAt;

  const OrderInfo({
    required this.id,
    required this.userId,
    required this.userEmail,
    required this.orderTitle,
    this.items = const <String, int>{},
    this.orderNumber,
    this.imageUrl,
    this.auctionId,
    required this.quantity,
    required this.total,
    required this.createdAt,
    this.discountCode,
    this.discountPercent,
    this.discountAmount,
    this.paymentType,
    this.paymentLabel,
    this.paymentProvider,
    this.paymentProviderRef,
    this.paymentStatus,
    required this.nomeRazao,
    required this.cpfCnpj,
    this.inscricaoEstadual,
    required this.telefone,
    required this.cep,
    required this.endereco,
    required this.numero,
    this.complemento,
    required this.bairro,
    required this.cidade,
    required this.estado,
    this.shippingStatus,
    this.trackingCode,
    this.shippingCost,
    this.shippingPaymentType,
    this.shippingPaymentRef,
    this.shippingPaid = false,
    this.shippingChargeCreatedAt,
  });

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'userEmail': userEmail,
        'orderTitle': orderTitle,
        if (items.isNotEmpty)
          'items': items.map((k, v) => MapEntry(k, v)),
        if (orderNumber != null) 'orderNumber': orderNumber,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (auctionId != null) 'auctionId': auctionId,
        'quantity': quantity,
        'total': total,
        'createdAt': Timestamp.fromDate(createdAt),
        if (discountCode != null) 'discountCode': discountCode,
        if (discountPercent != null) 'discountPercent': discountPercent,
        if (discountAmount != null) 'discountAmount': discountAmount,
        'paymentType': paymentType,
        'paymentLabel': paymentLabel,
        'paymentProvider': paymentProvider,
        'paymentProviderRef': paymentProviderRef,
        if (paymentStatus != null) 'paymentStatus': paymentStatus,
        'nomeRazao': nomeRazao,
        'cpfCnpj': cpfCnpj,
        'inscricaoEstadual': inscricaoEstadual,
        'telefone': telefone,
        'cep': cep,
        'endereco': endereco,
        'numero': numero,
        'complemento': complemento,
        'bairro': bairro,
        'cidade': cidade,
        'estado': estado,
        'shippingStatus': shippingStatus,
        'trackingCode': trackingCode,
        'shippingCost': shippingCost,
        'shippingPaymentType': shippingPaymentType,
        'shippingPaymentRef': shippingPaymentRef,
        'shippingPaid': shippingPaid,
        'shippingChargeCreatedAt': shippingChargeCreatedAt == null ? null : Timestamp.fromDate(shippingChargeCreatedAt!),
      };

  static DateTime _parseFirestoreDate(dynamic v) {
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    if (v is int) {
      // millisecondsSinceEpoch
      try {
        return DateTime.fromMillisecondsSinceEpoch(v);
      } catch (_) {
        return DateTime.now();
      }
    }
    if (v is String) {
      // Try ISO-8601 first
      final iso = DateTime.tryParse(v);
      if (iso != null) return iso;
      // Try milliseconds encoded as string
      final ms = int.tryParse(v);
      if (ms != null) {
        try {
          return DateTime.fromMillisecondsSinceEpoch(ms);
        } catch (_) {
          return DateTime.now();
        }
      }
    }
    return DateTime.now();
  }

  factory OrderInfo.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? <String, dynamic>{};

    Map<String, int> parsedItems = const <String, int>{};
    try {
      final raw = data['items'];
      if (raw is Map) {
        final m = <String, int>{};
        raw.forEach((key, value) {
          final k = key?.toString() ?? '';
          if (k.isEmpty) return;
          final n = (value is num)
              ? value.toInt()
              : (value is String)
                  ? int.tryParse(value)
                  : null;
          if (n == null || n <= 0) return;
          m[k] = n;
        });
        parsedItems = Map<String, int>.unmodifiable(m);
      }
    } catch (_) {}

    return OrderInfo(
      id: doc.id,
      userId: data['userId'] as String? ?? '',
      userEmail: data['userEmail'] as String? ?? '',
      orderTitle: data['orderTitle'] as String? ?? '',
      items: parsedItems,
      orderNumber: data['orderNumber'] as String?,
      imageUrl: data['imageUrl'] as String?,
      auctionId: data['auctionId'] as String?,
      quantity: (data['quantity'] as num?)?.toInt() ?? 1,
      total: (data['total'] as num?)?.toDouble() ?? 0,
      createdAt: _parseFirestoreDate(data['createdAt']),
      discountCode: data['discountCode'] as String?,
      discountPercent: (data['discountPercent'] as num?)?.toInt(),
      discountAmount: (data['discountAmount'] as num?)?.toDouble(),
      paymentType: data['paymentType'] as String?,
      paymentLabel: data['paymentLabel'] as String?,
      paymentProvider: data['paymentProvider'] as String?,
      paymentProviderRef: data['paymentProviderRef'] as String?,
      paymentStatus: data['paymentStatus'] as String?,
      nomeRazao: data['nomeRazao'] as String? ?? '',
      cpfCnpj: data['cpfCnpj'] as String? ?? '',
      inscricaoEstadual: data['inscricaoEstadual'] as String?,
      telefone: data['telefone'] as String? ?? '',
      cep: data['cep'] as String? ?? '',
      endereco: data['endereco'] as String? ?? '',
      numero: data['numero'] as String? ?? '',
      complemento: data['complemento'] as String?,
      bairro: data['bairro'] as String? ?? '',
      cidade: data['cidade'] as String? ?? '',
      estado: data['estado'] as String? ?? '',
      shippingStatus: data['shippingStatus'] as String?,
      trackingCode: data['trackingCode'] as String?,
      shippingCost: (data['shippingCost'] as num?)?.toDouble(),
      shippingPaymentType: data['shippingPaymentType'] as String?,
      shippingPaymentRef: data['shippingPaymentRef'] as String?,
      shippingPaid: data['shippingPaid'] as bool? ?? false,
      shippingChargeCreatedAt: (data['shippingChargeCreatedAt'] is Timestamp)
          ? (data['shippingChargeCreatedAt'] as Timestamp).toDate()
          : null,
    );
  }

  OrderInfo copyWith({
    String? id,
    String? userId,
    String? userEmail,
    String? orderTitle,
    Map<String, int>? items,
    String? orderNumber,
    String? imageUrl,
    String? auctionId,
    int? quantity,
    double? total,
    DateTime? createdAt,
    String? discountCode,
    int? discountPercent,
    double? discountAmount,
    String? paymentType,
    String? paymentLabel,
    String? paymentProvider,
    String? paymentProviderRef,
    String? paymentStatus,
    String? nomeRazao,
    String? cpfCnpj,
    String? inscricaoEstadual,
    String? telefone,
    String? cep,
    String? endereco,
    String? numero,
    String? complemento,
    String? bairro,
    String? cidade,
    String? estado,
    String? shippingStatus,
    String? trackingCode,
    double? shippingCost,
    String? shippingPaymentType,
    String? shippingPaymentRef,
    bool? shippingPaid,
    DateTime? shippingChargeCreatedAt,
  }) => OrderInfo(
        id: id ?? this.id,
        userId: userId ?? this.userId,
        userEmail: userEmail ?? this.userEmail,
        orderTitle: orderTitle ?? this.orderTitle,
        items: items ?? this.items,
        orderNumber: orderNumber ?? this.orderNumber,
        imageUrl: imageUrl ?? this.imageUrl,
        auctionId: auctionId ?? this.auctionId,
        quantity: quantity ?? this.quantity,
        total: total ?? this.total,
        createdAt: createdAt ?? this.createdAt,
        discountCode: discountCode ?? this.discountCode,
        discountPercent: discountPercent ?? this.discountPercent,
        discountAmount: discountAmount ?? this.discountAmount,
        paymentType: paymentType ?? this.paymentType,
        paymentLabel: paymentLabel ?? this.paymentLabel,
        paymentProvider: paymentProvider ?? this.paymentProvider,
        paymentProviderRef: paymentProviderRef ?? this.paymentProviderRef,
        paymentStatus: paymentStatus ?? this.paymentStatus,
        nomeRazao: nomeRazao ?? this.nomeRazao,
        cpfCnpj: cpfCnpj ?? this.cpfCnpj,
        inscricaoEstadual: inscricaoEstadual ?? this.inscricaoEstadual,
        telefone: telefone ?? this.telefone,
        cep: cep ?? this.cep,
        endereco: endereco ?? this.endereco,
        numero: numero ?? this.numero,
        complemento: complemento ?? this.complemento,
        bairro: bairro ?? this.bairro,
        cidade: cidade ?? this.cidade,
        estado: estado ?? this.estado,
        shippingStatus: shippingStatus ?? this.shippingStatus,
        trackingCode: trackingCode ?? this.trackingCode,
        shippingCost: shippingCost ?? this.shippingCost,
        shippingPaymentType: shippingPaymentType ?? this.shippingPaymentType,
        shippingPaymentRef: shippingPaymentRef ?? this.shippingPaymentRef,
        shippingPaid: shippingPaid ?? this.shippingPaid,
        shippingChargeCreatedAt: shippingChargeCreatedAt ?? this.shippingChargeCreatedAt,
      );
}

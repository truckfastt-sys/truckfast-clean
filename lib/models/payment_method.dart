import 'package:cloud_firestore/cloud_firestore.dart';

enum PaymentMethodType { card, pix, boleto }

class PaymentMethod {
  final String id;
  final PaymentMethodType type;
  final String label; // e.g., Visa •••• 4242 or Chave Pix
  final String? brand; // card brand, if applicable
  final String? last4; // last four digits, if applicable
  final bool isDefault;
  final String provider; // e.g., 'stripe', 'mercado_pago', 'manual'
  final String? providerRef; // customer/payment_method id in provider
  final DateTime createdAt;

  PaymentMethod({
    required this.id,
    required this.type,
    required this.label,
    this.brand,
    this.last4,
    this.isDefault = false,
    this.provider = 'manual',
    this.providerRef,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'type': type.name,
        'label': label,
        'brand': brand,
        'last4': last4,
        'isDefault': isDefault,
        'provider': provider,
        'providerRef': providerRef,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  factory PaymentMethod.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final ts = data['createdAt'];
    DateTime created;
    if (ts is Timestamp) {
      created = ts.toDate();
    } else if (ts is String) {
      created = DateTime.tryParse(ts) ?? DateTime.now();
    } else {
      created = DateTime.now();
    }
    return PaymentMethod(
      id: doc.id,
      type: _typeFromString(data['type'] as String? ?? 'card'),
      label: data['label'] as String? ?? '',
      brand: data['brand'] as String?,
      last4: data['last4'] as String?,
      isDefault: data['isDefault'] as bool? ?? false,
      provider: data['provider'] as String? ?? 'manual',
      providerRef: data['providerRef'] as String?,
      createdAt: created,
    );
  }

  static PaymentMethodType _typeFromString(String v) {
    switch (v) {
      case 'pix':
        return PaymentMethodType.pix;
      case 'boleto':
        return PaymentMethodType.boleto;
      default:
        return PaymentMethodType.card;
    }
  }

  PaymentMethod copyWith({
    String? id,
    PaymentMethodType? type,
    String? label,
    String? brand,
    String? last4,
    bool? isDefault,
    String? provider,
    String? providerRef,
    DateTime? createdAt,
  }) => PaymentMethod(
        id: id ?? this.id,
        type: type ?? this.type,
        label: label ?? this.label,
        brand: brand ?? this.brand,
        last4: last4 ?? this.last4,
        isDefault: isDefault ?? this.isDefault,
        provider: provider ?? this.provider,
        providerRef: providerRef ?? this.providerRef,
        createdAt: createdAt ?? this.createdAt,
      );
}

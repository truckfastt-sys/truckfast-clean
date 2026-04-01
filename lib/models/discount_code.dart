import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:truckfastapp/utils/time_utils.dart';

/// Discount code that can be applied at checkout (marketplace and auction)
class DiscountCode {
  final String id;
  final String code; // uppercase human code, e.g., TRUCK10
  final int percent; // 1..100
  final DateTime validUntil; // inclusive, end-of-day local
  final String createdBy; // uid
  final DateTime createdAt;
  final bool active; // allow manual deactivation

  const DiscountCode({
    required this.id,
    required this.code,
    required this.percent,
    required this.validUntil,
    required this.createdBy,
    required this.createdAt,
    this.active = true,
  });

  bool get isExpired {
    final spNow = TimeUtils.nowInSaoPaulo();
    final spUntil = TimeUtils.toSaoPaulo(validUntil);
    return spNow.isAfter(spUntil);
  }
  bool get isValidNow => active && !isExpired;

  Map<String, dynamic> toMap() => {
        'code': code.toUpperCase().trim(),
        'percent': percent,
        'validUntil': Timestamp.fromDate(validUntil),
        'createdBy': createdBy,
        'createdAt': Timestamp.fromDate(createdAt),
        'active': active,
      };

  factory DiscountCode.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? <String, dynamic>{};
    return DiscountCode(
      id: doc.id,
      code: (d['code'] as String? ?? '').toUpperCase(),
      percent: (d['percent'] as num?)?.toInt() ?? 0,
      validUntil: (d['validUntil'] is Timestamp)
          ? (d['validUntil'] as Timestamp).toDate()
          : DateTime.now(),
      createdBy: d['createdBy'] as String? ?? '',
      createdAt: (d['createdAt'] is Timestamp)
          ? (d['createdAt'] as Timestamp).toDate()
          : DateTime.now(),
      active: d['active'] as bool? ?? true,
    );
  }

  DiscountCode copyWith({
    String? id,
    String? code,
    int? percent,
    DateTime? validUntil,
    String? createdBy,
    DateTime? createdAt,
    bool? active,
  }) => DiscountCode(
        id: id ?? this.id,
        code: (code ?? this.code).toUpperCase(),
        percent: percent ?? this.percent,
        validUntil: validUntil ?? this.validUntil,
        createdBy: createdBy ?? this.createdBy,
        createdAt: createdAt ?? this.createdAt,
        active: active ?? this.active,
      );
}

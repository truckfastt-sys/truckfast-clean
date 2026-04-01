import 'package:cloud_firestore/cloud_firestore.dart';

enum ItemCondition { newPart, used, refurbished }

class Part {
  final String id;
  final String title;
  final String description;
  final double price;
  final String imageUrl;
  final String sellerName;
  final ItemCondition condition;
  final String category;
  // Optional available stock. When null, treat as unlimited
  final int? stock;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Part({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.imageUrl,
    required this.sellerName,
    required this.condition,
    required this.category,
    this.stock,
    this.createdAt,
    this.updatedAt,
  });

  String get conditionLabel {
    switch (condition) {
      case ItemCondition.newPart:
        return 'Novo';
      case ItemCondition.used:
        return 'Usado';
      case ItemCondition.refurbished:
        return 'Recondicionado';
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'price': price,
    'imageUrl': imageUrl,
    'sellerName': sellerName,
    'condition': condition.name,
    'category': category,
    if (stock != null) 'stock': stock,
    if (createdAt != null) 'createdAt': Timestamp.fromDate(createdAt!),
    if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt!),
  };

  factory Part.fromJson(Map<String, dynamic> json) => Part(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    description: json['description'] as String? ?? '',
    price: (json['price'] as num?)?.toDouble() ?? 0,
    imageUrl: json['imageUrl'] as String? ?? '',
    sellerName: json['sellerName'] as String? ?? 'Vendedor',
    condition: ItemCondition.values.firstWhere(
      (e) => e.name == json['condition'],
      orElse: () => ItemCondition.used,
    ),
    category: json['category'] as String? ?? 'Outros',
    stock: _parseAnyStock(json),
    createdAt: json['createdAt'] is Timestamp
      ? (json['createdAt'] as Timestamp).toDate()
      : null,
    updatedAt: json['updatedAt'] is Timestamp
      ? (json['updatedAt'] as Timestamp).toDate()
      : null,
  );

  static int? _parseStock(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  static int? _parseAnyStock(Map<String, dynamic> data) {
    const keys = ['stock', 'quantity', 'qty', 'quantidade', 'qtd', 'available', 'estoque', 'inventory'];
    for (final k in keys) {
      if (data.containsKey(k)) {
        final n = _parseStock(data[k]);
        if (n != null) return n;
      }
    }
    return null;
  }

  Part copyWith({
    String? id,
    String? title,
    String? description,
    double? price,
    String? imageUrl,
    String? sellerName,
    ItemCondition? condition,
    String? category,
    int? stock,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Part(
    id: id ?? this.id,
    title: title ?? this.title,
    description: description ?? this.description,
    price: price ?? this.price,
    imageUrl: imageUrl ?? this.imageUrl,
    sellerName: sellerName ?? this.sellerName,
    condition: condition ?? this.condition,
    category: category ?? this.category,
    stock: stock ?? this.stock,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

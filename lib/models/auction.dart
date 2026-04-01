import 'package:cloud_firestore/cloud_firestore.dart';

class Auction {
  final String id;
  final String title;
  final String description;
  final double currentBid;
  final DateTime endTime;
  final String imageUrl;
  final String sellerName;
  final int bidCount;
  // Último usuário que deu lance (se disponível no documento)
  final String? lastBidderId;
  // Nome do último usuário que deu lance (para evitar precisar ler /users/{uid})
  final String? lastBidderName;
  // Optional: link back to marketplace item and its reference price
  final String? partId;
  final double? marketPrice;
  // Lista de participantes (uids) que já deram lances neste leilão
  final List<String> participantIds;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Auction({
    required this.id,
    required this.title,
    required this.description,
    required this.currentBid,
    required this.endTime,
    required this.imageUrl,
    required this.sellerName,
    required this.bidCount,
    this.lastBidderId,
    this.lastBidderName,
    this.partId,
    this.marketPrice,
    this.participantIds = const <String>[],
    this.createdAt,
    this.updatedAt,
  });

  bool get isEnded => DateTime.now().isAfter(endTime);

  Duration get timeLeft => isEnded ? Duration.zero : endTime.difference(DateTime.now());

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'currentBid': currentBid,
    'endTime': Timestamp.fromDate(endTime),
    'imageUrl': imageUrl,
    'sellerName': sellerName,
    'bidCount': bidCount,
    if (lastBidderId != null) 'lastBidderId': lastBidderId,
    if (lastBidderName != null) 'lastBidderName': lastBidderName,
    if (partId != null) 'partId': partId,
    if (marketPrice != null) 'marketPrice': marketPrice,
    'participantIds': participantIds,
    if (createdAt != null) 'createdAt': Timestamp.fromDate(createdAt!),
    if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt!),
  };

  factory Auction.fromJson(Map<String, dynamic> json) => Auction(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    description: json['description'] as String? ?? '',
    currentBid: (() {
      final v = (json['currentBid'] as num?)?.toDouble() ?? 0;
      return v < 100 ? 100.0 : v;
    })(),
    endTime: json['endTime'] is Timestamp
      ? (json['endTime'] as Timestamp).toDate()
      : json['endTime'] is String
        ? DateTime.parse(json['endTime'] as String)
        : DateTime.now(),
    imageUrl: json['imageUrl'] as String? ?? '',
    sellerName: json['sellerName'] as String? ?? 'Vendedor',
    bidCount: (json['bidCount'] as num?)?.toInt() ?? 0,
    lastBidderId: json['lastBidderId'] as String?,
    lastBidderName: json['lastBidderName'] as String?,
    partId: json['partId'] as String?,
    marketPrice: _parseDouble(json['marketPrice']),
    participantIds: (json['participantIds'] as List?)?.whereType<String>().toList(growable: false) ?? const <String>[],
    createdAt: json['createdAt'] is Timestamp
      ? (json['createdAt'] as Timestamp).toDate()
      : null,
    updatedAt: json['updatedAt'] is Timestamp
      ? (json['updatedAt'] as Timestamp).toDate()
      : null,
  );

  Auction copyWith({
    String? id,
    String? title,
    String? description,
    double? currentBid,
    DateTime? endTime,
    String? imageUrl,
    String? sellerName,
    int? bidCount,
    String? lastBidderId,
    String? lastBidderName,
    String? partId,
    double? marketPrice,
    List<String>? participantIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Auction(
    id: id ?? this.id,
    title: title ?? this.title,
    description: description ?? this.description,
    currentBid: currentBid ?? this.currentBid,
    endTime: endTime ?? this.endTime,
    imageUrl: imageUrl ?? this.imageUrl,
    sellerName: sellerName ?? this.sellerName,
    bidCount: bidCount ?? this.bidCount,
    lastBidderId: lastBidderId ?? this.lastBidderId,
    lastBidderName: lastBidderName ?? this.lastBidderName,
    partId: partId ?? this.partId,
    marketPrice: marketPrice ?? this.marketPrice,
    participantIds: participantIds ?? this.participantIds,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  static double? _parseDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll(',', '.'));
    return null;
  }
}

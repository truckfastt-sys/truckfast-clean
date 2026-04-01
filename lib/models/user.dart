import 'package:cloud_firestore/cloud_firestore.dart';

enum UserType { buyer, seller, company }

class User {
  final String id;
  final String name;
  final String email;
  final UserType type;
  final String? companyName;
  final String? avatarUrl;
  // New: admin flag loaded from Firestore (users/<uid>.isAdmin)
  final bool admin;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  User({
    required this.id,
    required this.name,
    required this.email,
    required this.type,
    this.companyName,
    this.avatarUrl,
    this.admin = false,
    this.createdAt,
    this.updatedAt,
  });

  // Backward compatible: honor explicit admin flag OR fallback to hardcoded email (case-insensitive)
  bool get isAdmin => admin || email.toLowerCase() == 'truckfastt@gmail.com';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'type': type.name,
    'companyName': companyName,
    'avatarUrl': avatarUrl,
    'isAdmin': admin,
    if (createdAt != null) 'createdAt': Timestamp.fromDate(createdAt!),
    if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt!),
  };

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    type: UserType.values.firstWhere(
      (e) => e.name == json['type'],
      orElse: () => UserType.buyer,
    ),
    companyName: json['companyName'] as String?,
    avatarUrl: json['avatarUrl'] as String?,
    admin: (json['isAdmin'] as bool?) ?? false,
    createdAt: json['createdAt'] is Timestamp
      ? (json['createdAt'] as Timestamp).toDate()
      : null,
    updatedAt: json['updatedAt'] is Timestamp
      ? (json['updatedAt'] as Timestamp).toDate()
      : null,
  );

  User copyWith({
    String? id,
    String? name,
    String? email,
    UserType? type,
    String? companyName,
    String? avatarUrl,
    bool? admin,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => User(
    id: id ?? this.id,
    name: name ?? this.name,
    email: email ?? this.email,
    type: type ?? this.type,
    companyName: companyName ?? this.companyName,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    admin: admin ?? this.admin,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

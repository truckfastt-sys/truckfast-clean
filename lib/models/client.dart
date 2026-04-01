import 'package:cloud_firestore/cloud_firestore.dart';

/// Endereço estruturado do cliente.
class ClientAddress {
  final String? cep;
  final String? logradouro;
  final String? numero;
  final String? complemento;
  final String? bairro;
  final String? cidade;
  final String? uf;

  const ClientAddress({
    this.cep,
    this.logradouro,
    this.numero,
    this.complemento,
    this.bairro,
    this.cidade,
    this.uf,
  });

  ClientAddress copyWith({
    String? cep,
    String? logradouro,
    String? numero,
    String? complemento,
    String? bairro,
    String? cidade,
    String? uf,
  }) => ClientAddress(
        cep: cep ?? this.cep,
        logradouro: logradouro ?? this.logradouro,
        numero: numero ?? this.numero,
        complemento: complemento ?? this.complemento,
        bairro: bairro ?? this.bairro,
        cidade: cidade ?? this.cidade,
        uf: uf ?? this.uf,
      );

  Map<String, dynamic> toJson() => {
        if (cep != null) 'cep': cep,
        if (logradouro != null) 'logradouro': logradouro,
        if (numero != null) 'numero': numero,
        if (complemento != null) 'complemento': complemento,
        if (bairro != null) 'bairro': bairro,
        if (cidade != null) 'cidade': cidade,
        if (uf != null) 'uf': uf,
      };

  factory ClientAddress.fromJson(Map<String, dynamic> json) => ClientAddress(
        cep: json['cep'] as String?,
        logradouro: json['logradouro'] as String?,
        numero: json['numero'] as String?,
        complemento: json['complemento'] as String?,
        bairro: json['bairro'] as String?,
        cidade: json['cidade'] as String?,
        uf: json['uf'] as String?,
      );

  /// Representação em linha única para compatibilidade legada (campo `address`).
  String? toSingleLine() {
    final parts = <String>[];
    if ((logradouro ?? '').isNotEmpty) {
      final n = (numero ?? '').isNotEmpty ? ', $numero' : '';
      final comp = (complemento ?? '').isNotEmpty ? ' - $complemento' : '';
      parts.add('${logradouro!}$n$comp');
    }
    if ((bairro ?? '').isNotEmpty) parts.add(bairro!);
    final cityState = [cidade, uf].where((e) => (e ?? '').isNotEmpty).join('/');
    if (cityState.isNotEmpty) parts.add(cityState);
    if ((cep ?? '').isNotEmpty) parts.add('CEP $cep');
    if (parts.isEmpty) return null;
    return parts.join(' — ');
  }
}

/// Representa um cliente cadastrado no sistema.
class Client {
  final String id;
  final String name;
  final String email;
  final String? phone;
  final String? document; // CPF/CNPJ
  final String? ie; // Inscrição Estadual
  final String? address; // legado (linha única)
  final ClientAddress? addressData; // novo formato estruturado
  final bool? ieIsenta; // true quando IE é isenta
  final String? notes;
  final DateTime? createdAt;
  /// Tipo de pessoa: 'pf' (Pessoa Física) ou 'pj' (Pessoa Jurídica)
  final String? personType;

  const Client({
    required this.id,
    required this.name,
    required this.email,
    this.phone,
    this.document,
    this.ie,
    this.address,
    this.addressData,
    this.ieIsenta,
    this.notes,
    this.createdAt,
    this.personType,
  });

  Client copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? document,
    String? ie,
    String? address,
    ClientAddress? addressData,
    bool? ieIsenta,
    String? notes,
    DateTime? createdAt,
    String? personType,
  }) => Client(
        id: id ?? this.id,
        name: name ?? this.name,
        email: email ?? this.email,
        phone: phone ?? this.phone,
        document: document ?? this.document,
        ie: ie ?? this.ie,
        address: address ?? this.address,
        addressData: addressData ?? this.addressData,
        ieIsenta: ieIsenta ?? this.ieIsenta,
        notes: notes ?? this.notes,
        createdAt: createdAt ?? this.createdAt,
        personType: personType ?? this.personType,
      );

  Map<String, dynamic> toJsonForCreate() {
    final addrLine = address ?? addressData?.toSingleLine();
    return {
      'name': name,
      'email': email,
      if (phone != null) 'phone': phone,
      if (document != null) 'document': document,
      if (ie != null) 'ie': ie,
      if (ieIsenta != null) 'ieIsenta': ieIsenta,
      if (addrLine != null) 'address': addrLine,
      if (addressData != null) 'addressData': addressData!.toJson(),
      if (notes != null) 'notes': notes,
      if (personType != null) 'personType': personType,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  Map<String, dynamic> toJsonForUpdate() {
    final addrLine = address ?? addressData?.toSingleLine();
    return {
      'name': name,
      'email': email,
      'phone': phone,
      'document': document,
      'ie': ie,
      'ieIsenta': ieIsenta,
      'address': addrLine,
      'addressData': addressData?.toJson(),
      'notes': notes,
      'personType': personType,
    };
  }

  factory Client.fromJson(String id, Map<String, dynamic> json) {
    DateTime? created;
    final ts = json['createdAt'];
    if (ts is Timestamp) created = ts.toDate();
    return Client(
      id: id,
      name: json['name'] as String? ?? '',
      email: json['email'] as String? ?? '',
      phone: json['phone'] as String?,
      document: json['document'] as String?,
      ie: json['ie'] as String?,
      address: json['address'] as String?,
      addressData: json['addressData'] is Map<String, dynamic>
          ? ClientAddress.fromJson((json['addressData'] as Map).cast<String, dynamic>())
          : null,
      ieIsenta: json['ieIsenta'] as bool?,
      notes: json['notes'] as String?,
      createdAt: created,
      personType: json['personType'] as String?,
    );
  }
}

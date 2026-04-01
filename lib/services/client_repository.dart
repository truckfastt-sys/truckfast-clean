import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:truckfastapp/firebase_options.dart';
import 'dart:convert';
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/services/firestore_paths.dart';

class ClientRepository {
  ClientRepository(this._db, [this._storage]);
  final FirebaseFirestore _db;
  // ignore: unused_field
  final FirebaseStorage? _storage;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection(FirestorePaths.clients);

  /// Busca um cliente pelo e-mail (case-sensitive).
  Future<Client?> findByEmail(String email) async {
    try {
      final q = await _col.where('email', isEqualTo: email).limit(1).get();
      if (q.docs.isEmpty) return null;
      final d = q.docs.first;
      return Client.fromJson(d.id, d.data());
    } catch (e) {
      debugPrint('ClientRepository.findByEmail failed: $e');
      return null;
    }
  }

  /// Busca um cliente pelo documento (CPF/CNPJ), quando disponível.
  Future<Client?> findByDocument(String document) async {
    try {
      final q = await _col.where('document', isEqualTo: document).limit(1).get();
      if (q.docs.isEmpty) return null;
      final d = q.docs.first;
      return Client.fromJson(d.id, d.data());
    } catch (e) {
      debugPrint('ClientRepository.findByDocument failed: $e');
      return null;
    }
  }

  Stream<List<Client>> streamClients({int limit = 200}) => _col
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) {
            try {
              final data = d.data();
              return Client.fromJson(d.id, data);
            } catch (e) {
              debugPrint('ClientRepository.parse error for ${d.id}: $e');
              return null;
            }
          }).whereType<Client>().toList(growable: false));

  /// Attempts to fetch clients once via Firestore. If it fails with
  /// permission-denied, falls back to the HTTPS function `list_clients`.
  Future<List<Client>> fetchAllOnceWithFallback({int limit = 500}) async {
    try {
      final snap = await _col.limit(limit).get();
      return snap.docs.map((d) {
        try {
          return Client.fromJson(d.id, d.data());
        } catch (e) {
          debugPrint('ClientRepository.fetchAll parse error for ${d.id}: $e');
          return null;
        }
      }).whereType<Client>().toList(growable: false);
    } catch (e) {
      final msg = e.toString();
      final isPerm = msg.contains('permission-denied') || msg.contains('PERMISSION_DENIED') || msg.contains('Permission denied');
      debugPrint('ClientRepository.fetchAllOnceWithFallback Firestore failed (perm=$isPerm): $e');
      if (!isPerm) rethrow;
      // Fallback via HTTPS function (admin only)
      try {
        final projectId = DefaultFirebaseOptions.currentPlatform.projectId;
        const region = 'us-central1';
        final url = Uri.parse('https://$region-$projectId.cloudfunctions.net/list_clients?limit=$limit');
        final user = auth.FirebaseAuth.instance.currentUser;
        final token = await user?.getIdToken();
        if (token == null) throw Exception('Auth required');
        final res = await http.get(url, headers: {
          'Authorization': 'Bearer $token',
        });
        if (res.statusCode != 200) {
          debugPrint('list_clients http error: ${res.statusCode} ${res.body}');
          throw Exception('HTTP ${res.statusCode}');
        }
        final map = jsonDecode(res.body) as Map<String, dynamic>;
        final list = (map['clients'] as List<dynamic>? ?? const []);
        return list.map((raw) {
          try {
            final m = (raw as Map).cast<String, dynamic>();
            final createdMillis = m['createdAtMillis'];
            DateTime? created;
            if (createdMillis is int) created = DateTime.fromMillisecondsSinceEpoch(createdMillis);
            return Client(
              id: m['id'] as String? ?? '',
              name: m['name'] as String? ?? '',
              email: m['email'] as String? ?? '',
              phone: m['phone'] as String?,
              document: m['document'] as String?,
              ie: m['ie'] as String?,
              address: m['address'] as String?,
              addressData: null, // not parsed from HTTP here
              ieIsenta: m['ieIsenta'] as bool?,
              notes: m['notes'] as String?,
              createdAt: created,
            );
          } catch (pe) {
            debugPrint('ClientRepository.list_clients parse error: $pe');
            return null;
          }
        }).whereType<Client>().toList(growable: false);
      } catch (fe) {
        debugPrint('ClientRepository.fetchAllOnceWithFallback (function) failed: $fe');
        rethrow;
      }
    }
  }

  Future<String> add(Client c, {String? uid}) async {
    try {
      final doc = _col.doc();
      final data = c.copyWith(id: doc.id).toJsonForCreate();
      debugPrint('ClientRepository.add: start Firestore set id=${doc.id} uidParam=${uid ?? '(null)'}');
      if (uid != null && uid.isNotEmpty) {
        // Vincular o documento do cliente ao UID do usuário autenticado
        data['uid'] = uid;
        // Campo usado nas regras antigas; manter compatibilidade
        data['userId'] = uid;
        // Campos adicionais comuns em regras de segurança (fallbacks)
        data['ownerUid'] = uid;
        data['createdBy'] = uid;
      }
      // Gravar o documento no Firestore (Cloud Function cuidará do export para Storage)
      await doc.set(data);
      debugPrint('ClientRepository.add: Firestore set OK id=${doc.id}');
      return doc.id;
    } catch (e) {
      debugPrint('ClientRepository.add failed: $e');
      // Fallback: se for erro de permissão, tenta criar via Cloud Function (admin)
      final msg = e.toString();
      final isPerm = msg.contains('permission-denied') || msg.contains('PERMISSION_DENIED') || msg.contains('Permission denied');
      debugPrint('ClientRepository.add: permission match = $isPerm');
      if (isPerm) {
        try {
          debugPrint('ClientRepository.add: calling _createViaFunction fallback...');
          final id = await _createViaFunction(c, uidOverride: uid);
          debugPrint('ClientRepository.add: fallback via function OK id=$id');
          return id;
        } catch (fe) {
          debugPrint('ClientRepository.add fallback (function) failed: $fe');
        }
      }
      rethrow;
    }
  }

  Future<void> update(Client c) async {
    try {
      final data = c.toJsonForUpdate();
      // Always update the server timestamp for updates
      data['updatedAt'] = FieldValue.serverTimestamp();

      // Backfill ownership if missing: if the doc has no uid/ownerUid, set it to current user
      try {
        final uid = auth.FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) {
          final snap = await _col.doc(c.id).get();
          final existing = snap.data();
          final hasOwner = existing != null && (existing['uid'] != null || existing['ownerUid'] != null);
          if (!hasOwner) {
            data['uid'] = uid;
            data['ownerUid'] = uid;
            data['userId'] = uid;
          }
          // Se já existe owner, mas não há userId, preenche também para compatibilidade com regras
          if ((existing != null) && existing['userId'] == null) {
            data['userId'] = uid;
          }
        }
      } catch (e) {
        debugPrint('ClientRepository.update owner backfill check failed: $e');
      }

      await _col.doc(c.id).set(data, SetOptions(merge: true));
    } catch (e) {
      debugPrint('ClientRepository.update failed: $e');
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    try {
      await _col.doc(id).delete();
    } catch (e) {
      debugPrint('ClientRepository.delete failed: $e');
      rethrow;
    }
  }

  /// Busca um cliente pelo UID vinculado (quando disponível).
  Future<Client?> findByUid(String uid) async {
    try {
      final q = await _col.where('uid', isEqualTo: uid).limit(1).get();
      if (q.docs.isEmpty) return null;
      final d = q.docs.first;
      return Client.fromJson(d.id, d.data());
    } catch (e) {
      debugPrint('ClientRepository.findByUid failed: $e');
      return null;
    }
  }
}

extension _ClientRepositoryFunctions on ClientRepository {
  Future<String> _createViaFunction(Client c, {String? uidOverride}) async {
    try {
      final projectId = DefaultFirebaseOptions.currentPlatform.projectId;
      const region = 'us-central1';
      final url = Uri.parse('https://$region-$projectId.cloudfunctions.net/create_client');

      final user = auth.FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      if (token == null) throw Exception('Auth required');

      // Build a plain JSON body. Remove any Firestore-specific FieldValue which
      // cannot be JSON-encoded. The Cloud Function will set server timestamps.
      final raw = c.toJsonForCreate();
      final Map<String, dynamic> body = {};
      raw.forEach((key, value) {
        if (value is! FieldValue) {
          body[key] = value;
        }
      });
      if (uidOverride != null && uidOverride.isNotEmpty) {
        body['uidOverride'] = uidOverride;
      }

      final res = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      );

      if (res.statusCode != 200) {
        debugPrint('create_client http error: ${res.statusCode} ${res.body}');
        throw Exception('HTTP ${res.statusCode}');
      }
      final map = jsonDecode(res.body) as Map<String, dynamic>;
      final id = (map['id'] as String?) ?? '';
      if (id.isEmpty) throw Exception('Invalid id');
      return id;
    } catch (e) {
      debugPrint('_createViaFunction failed: $e');
      rethrow;
    }
  }

}

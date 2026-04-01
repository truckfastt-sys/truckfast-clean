import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart';
import 'package:truckfastapp/models/payment_method.dart';
import 'package:truckfastapp/services/firestore_paths.dart';

class PaymentRepository {
  PaymentRepository(this._db);
  final FirebaseFirestore _db;

  String? get _uid => fb_auth.FirebaseAuth.instance.currentUser?.uid;

  CollectionReference<Map<String, dynamic>>? get _col {
    final uid = _uid;
    if (uid == null) return null;
    return _db.collection(FirestorePaths.users).doc(uid).collection(FirestorePaths.paymentMethods);
  }

  Stream<List<PaymentMethod>> streamMethods() {
    final col = _col;
    if (col == null) return const Stream.empty();
    return col.orderBy('createdAt', descending: true).snapshots().map(
          (s) => s.docs.map((d) => PaymentMethod.fromDoc(d)).toList(growable: false),
        );
  }

  Future<void> addMethod(PaymentMethod method) async {
    try {
      final col = _col;
      if (col == null) throw Exception('User not logged in');
      final doc = col.doc();
      await doc.set(method.copyWith(id: doc.id).toMap());
    } catch (e) {
      debugPrint('addMethod error: $e');
      rethrow;
    }
  }

  Future<void> setDefault(String id) async {
    try {
      final col = _col;
      if (col == null) throw Exception('User not logged in');
      final batch = _db.batch();
      final snap = await col.get();
      for (final d in snap.docs) {
        batch.update(d.reference, {'isDefault': d.id == id});
      }
      await batch.commit();
    } catch (e) {
      debugPrint('setDefault error: $e');
      rethrow;
    }
  }

  Future<void> remove(String id) async {
    try {
      final col = _col;
      if (col == null) throw Exception('User not logged in');
      await col.doc(id).delete();
    } catch (e) {
      debugPrint('remove payment method error: $e');
      rethrow;
    }
  }
}

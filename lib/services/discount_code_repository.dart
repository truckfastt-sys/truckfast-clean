import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:truckfastapp/models/discount_code.dart';
import 'package:truckfastapp/services/firestore_paths.dart';

class DiscountCodeRepository {
  DiscountCodeRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection(FirestorePaths.discountCodes);

  Stream<List<DiscountCode>> streamAll({int limit = 200}) => _col
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) => DiscountCode.fromDoc(d)).toList(growable: false));

  Future<DiscountCode?> getByCode(String code) async {
    try {
      final q = await _col.where('code', isEqualTo: code.toUpperCase().trim()).limit(1).get();
      if (q.docs.isEmpty) return null;
      return DiscountCode.fromDoc(q.docs.first);
    } catch (e) {
      debugPrint('DiscountCodeRepository.getByCode error: $e');
      return null;
    }
  }

  Future<String> create({required String code, required int percent, required DateTime validUntil}) async {
    try {
      final uid = fb_auth.FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw Exception('Not authenticated');
      if (percent < 1 || percent > 100) throw Exception('Percent must be 1..100');
      final doc = _col.doc();
      final item = DiscountCode(
        id: doc.id,
        code: code.toUpperCase().trim(),
        percent: percent,
        validUntil: validUntil,
        createdBy: uid,
        createdAt: DateTime.now(),
        active: true,
      );
      await doc.set(item.toMap());
      return doc.id;
    } catch (e) {
      debugPrint('DiscountCodeRepository.create error: $e');
      rethrow;
    }
  }

  Future<void> update(String id, Map<String, dynamic> data) async {
    try {
      await _col.doc(id).update(data);
    } catch (e) {
      debugPrint('DiscountCodeRepository.update error: $e');
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    try {
      await _col.doc(id).delete();
    } catch (e) {
      debugPrint('DiscountCodeRepository.delete error: $e');
      rethrow;
    }
  }
}

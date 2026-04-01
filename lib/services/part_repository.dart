import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/services/firestore_paths.dart';

class PartRepository {
  PartRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection(FirestorePaths.parts);

  // Stream parts prioritizing newest first by creation time. Documents
  // without createdAt will naturally appear last in descending order.
  Stream<List<Part>> streamParts({int limit = 100}) => _col
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) {
        final list = s.docs.map((d) => _fromDoc(d)).whereType<Part>().toList(growable: false);
        // Debug-only: verify image URLs without spamming release builds.
        if (kDebugMode) {
          try {
            if (list.isNotEmpty) {
              final sample = list.take(5).map((p) {
                final url = p.imageUrl;
                final short = url.isEmpty ? '(empty)' : (url.length > 60 ? url.substring(0, 60) + '…' : url);
                return '${p.id}:${short}';
              }).join(', ');
              debugPrint('Parts stream sample: $sample');
            }
          } catch (_) {}
        }
        return list;
      });

  /// Stream only parts created by a specific owner (logged-in user).
  /// If Firestore returns a failed-precondition (composite index required),
  /// we automatically switch to a fallback query without orderBy so the UI
  /// continues working while the index isn't published yet.
  Stream<List<Part>> streamPartsByOwner({required String ownerId, int limit = 200}) {
    final primaryQuery = _col
        .where('ownerId', isEqualTo: ownerId)
        .orderBy('createdAt', descending: true)
        .limit(limit);

    final fallbackQuery = _col
        .where('ownerId', isEqualTo: ownerId)
        .limit(limit);

    final controller = StreamController<List<Part>>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;

    void listenTo(Query<Map<String, dynamic>> query, {required bool isFallback}) {
      sub?.cancel();
      sub = query.snapshots().listen((s) {
        final list = s.docs.map((d) => _fromDoc(d)).whereType<Part>().toList(growable: false);
        try {
          if (list.isNotEmpty) {
            final ids = list.take(5).map((p) => p.id).join(', ');
            debugPrint('My listings stream update${isFallback ? ' (fallback)' : ''}: count=${list.length} sampleIds=$ids');
          } else {
            debugPrint('My listings stream update${isFallback ? ' (fallback)' : ''}: empty');
          }
        } catch (_) {}
        controller.add(list);
      }, onError: (e, st) {
        final msg = e.toString().toLowerCase();
        debugPrint('My listings stream error: $e');
        final needsIndex = msg.contains('failed-precondition') || msg.contains('requires an index');
        if (!isFallback && needsIndex) {
          debugPrint('Switching to fallback query without orderBy (index not published yet)');
          listenTo(fallbackQuery, isFallback: true);
        } else {
          controller.addError(e, st);
        }
      });
    }

    controller.onListen = () => listenTo(primaryQuery, isFallback: false);
    controller.onCancel = () async {
      await sub?.cancel();
      await controller.close();
    };

    return controller.stream;
  }

  Future<String> addPart(Part part) async {
    try {
      final doc = _col.doc();
      final data = _toCreateMap(part.copyWith(id: doc.id));
      final img = (data['imageUrl'] as String?) ?? '';
      if (kDebugMode) {
        debugPrint('PartRepository.addPart: creating id=${doc.id} imageIsNetwork=${img.startsWith('http')} imageLen=${img.length}');
      }
      await doc.set(data);
      if (kDebugMode) {
        debugPrint('PartRepository.addPart: created id=${doc.id}');
      }
      // Write a bell notification so all users see the new marketplace post in the feed
      try {
        await _db.collection(FirestorePaths.notifications).doc('part_${doc.id}').set({
          'type': 'marketplace',
          'audience': 'global',
          'title': 'Novo anúncio: ${part.title}',
          'body': (part.sellerName.isNotEmpty)
              ? '${part.sellerName} publicou um novo anúncio. Veja agora!'
              : 'Um novo anúncio foi publicado. Veja agora!',
          'partId': doc.id,
          'route': '/part/${doc.id}',
          if ((part.imageUrl).isNotEmpty) 'imageUrl': part.imageUrl,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: false));
      } catch (e) {
        debugPrint('Failed to write bell notification for part ${doc.id}: $e');
      }
      return doc.id;
    } catch (e) {
      debugPrint('Failed to add part: $e');
      rethrow;
    }
  }

  Future<void> updatePart(Part part) async {
    try {
      final data = _toUpdateMap(part);
      final imgLen = (data['imageUrl'] is String) ? (data['imageUrl'] as String).length : -1;
      if (kDebugMode) {
        debugPrint('PartRepository.updatePart: attempting set(merge) id=${part.id} imageLen=$imgLen');
      }
      // Use set with merge to tolerate missing docs or schema changes
      await _col.doc(part.id).set(data, SetOptions(merge: true));
      if (kDebugMode) {
        debugPrint('PartRepository.updatePart: success id=${part.id}');
      }
    } catch (e) {
      debugPrint('Failed to update part: $e');
      rethrow;
    }
  }

  Future<void> deletePart(String id) async {
    try {
      await _col.doc(id).delete();
    } catch (e) {
      debugPrint('Failed to delete part: $e');
      rethrow;
    }
  }

  /// Sets the stock quantity for a given part id.
  /// If [stock] is null, removes the stock field (treated as unlimited).
  Future<void> setStock({required String id, int? stock}) async {
    try {
      final data = stock == null
          ? <String, Object?>{'stock': FieldValue.delete()}
          : <String, Object?>{'stock': stock};
      await _col.doc(id).set(data, SetOptions(merge: true));
      debugPrint('PartRepository.setStock: id=$id -> ${stock ?? 'unlimited'}');
    } catch (e) {
      debugPrint('PartRepository.setStock failed: $e');
      rethrow;
    }
  }

  /// Decrements stock for multiple items atomically using a Firestore transaction.
  /// Items with null stock (unlimited) are skipped.
  /// Throws if any item does not have sufficient stock.
  Future<void> decrementStockBatch(Map<String, int> items) async {
    assert(items.isNotEmpty);
    try {
      await _db.runTransaction((txn) async {
        // Read all docs first
        final refs = <DocumentReference<Map<String, dynamic>>>[];
        items.forEach((id, _) => refs.add(_col.doc(id)));
        final snaps = await Future.wait(refs.map((r) => txn.get(r)));

        // Validate and compute new values
        final toUpdate = <int, int>{}; // index in refs -> newStock
        for (var i = 0; i < snaps.length; i++) {
          final snap = snaps[i];
          if (!snap.exists) {
            throw Exception('Item não encontrado (id=${refs[i].id})');
          }
          final data = snap.data() ?? <String, dynamic>{};
          final current = PartRepository._parseAnyStock(data);
          final desired = items[refs[i].id] ?? 0;
          if (desired <= 0) continue;
          if (current == null) {
            // Unlimited → skip updates
            continue;
          }
          if (current < desired) {
            throw Exception('Estoque insuficiente para o item ${refs[i].id} (atual=$current, pedido=$desired)');
          }
          toUpdate[i] = current - desired;
        }

        // Apply updates
        toUpdate.forEach((idx, newStock) {
          final ref = refs[idx];
          txn.update(ref, {'stock': newStock});
        });
      });
      debugPrint('PartRepository.decrementStockBatch: success for ${items.length} item(s)');
    } catch (e) {
      debugPrint('PartRepository.decrementStockBatch failed: $e');
      rethrow;
    }
  }

  // Mappers
  Part? _fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    try {
      final data = doc.data();
      if (data == null) return null;
      // Be tolerant to legacy schemas: price may come as String/num
      final dynamic rawPrice = data['price'];
      double parsedPrice;
      if (rawPrice is num) {
        parsedPrice = rawPrice.toDouble();
      } else if (rawPrice is String) {
        parsedPrice = double.tryParse(rawPrice.replaceAll(',', '.')) ?? 0;
      } else {
        parsedPrice = 0;
      }
      return Part(
        id: doc.id,
        title: data['title'] as String? ?? '',
        description: data['description'] as String? ?? '',
        price: parsedPrice,
        imageUrl: data['imageUrl'] as String? ?? '',
        sellerName: data['sellerName'] as String? ?? 'Vendedor',
        condition: _conditionFromString(data['condition'] as String? ?? 'used'),
        category: data['category'] as String? ?? 'Outros',
        // Read stock from multiple possible keys for backward compatibility
        stock: _parseAnyStock(data),
      );
    } catch (e) {
      debugPrint('Failed to parse Part doc ${doc.id}: $e');
      return null;
    }
  }

  Map<String, dynamic> _toCreateMap(Part part) {
    final uid = auth.FirebaseAuth.instance.currentUser?.uid;
    return {
        'title': part.title,
        'description': part.description,
        'price': part.price,
        'imageUrl': part.imageUrl,
        'sellerName': part.sellerName,
        'condition': _conditionToString(part.condition),
        'category': part.category,
        if (part.stock != null) 'stock': part.stock,
        if (uid != null && uid.isNotEmpty) 'ownerId': uid,
        'createdAt': FieldValue.serverTimestamp(),
      };
  }

  Map<String, dynamic> _toUpdateMap(Part part) => {
        'title': part.title,
        'description': part.description,
        'price': part.price,
        'imageUrl': part.imageUrl,
        'sellerName': part.sellerName,
        'condition': _conditionToString(part.condition),
        'category': part.category,
        if (part.stock != null) 'stock': part.stock,
      };

  static ItemCondition _conditionFromString(String v) {
    switch (v) {
      case 'newPart':
      case 'new':
        return ItemCondition.newPart;
      case 'refurbished':
        return ItemCondition.refurbished;
      default:
        return ItemCondition.used;
    }
  }

  static String _conditionToString(ItemCondition c) {
    switch (c) {
      case ItemCondition.newPart:
        return 'newPart';
      case ItemCondition.used:
        return 'used';
      case ItemCondition.refurbished:
        return 'refurbished';
    }
  }

  static int? _parseStock(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  /// Attempts to read stock from various legacy keys found in older documents.
  /// Priority order: stock, quantity, qty, quantidade, qtd, available, estoque, inventory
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
}

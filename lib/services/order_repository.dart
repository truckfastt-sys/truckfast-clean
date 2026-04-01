import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart' as fbfn;
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart';
import 'package:truckfastapp/models/order.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:truckfastapp/services/notifications_service.dart';

class OrderRepository {
  OrderRepository(this._db);
  final FirebaseFirestore _db;

  String? get _uid => fb_auth.FirebaseAuth.instance.currentUser?.uid;
  String? get _email => fb_auth.FirebaseAuth.instance.currentUser?.email;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection(FirestorePaths.orders);

  /// Creates a placeholder order for a won auction so it immediately shows up
  /// as "Aguardando pagamento".
  ///
  /// The buyer can later complete the checkout info form which will update the
  /// same order (via `existingOrderId`) to avoid duplicates.
  Future<String?> createAuctionPendingOrderIfMissing({
    required String auctionId,
    required String orderTitle,
    required double total,
    String? imageUrl,
    String? partId,
  }) async {
    try {
      final uid = _uid;
      if (uid == null) return null;
      final existing = await findMineByAuctionId(auctionId);
      if (existing != null) return existing.id;

      final items = <String, int>{};
      if ((partId ?? '').trim().isNotEmpty) items[partId!.trim()] = 1;

      // Create with safe placeholders for required fields; the user will fill
      // the real data in CheckoutInfo.
      final draft = OrderInfo(
        id: 'tmp',
        userId: '-',
        userEmail: '-',
        orderTitle: orderTitle,
        items: items,
        imageUrl: imageUrl,
        auctionId: auctionId,
        quantity: 1,
        total: total,
        createdAt: DateTime.now(),
        paymentType: 'pix',
        paymentLabel: 'Pix • PagBank',
        paymentProvider: 'pagbank',
        paymentProviderRef: null,
        paymentStatus: 'awaiting_pix',
        nomeRazao: '-',
        cpfCnpj: '-',
        telefone: '-',
        cep: '-',
        endereco: '-',
        numero: '-',
        bairro: '-',
        cidade: '-',
        estado: '--',
        shippingStatus: 'aguardando_envio',
      );

      final id = await create(draft);
      debugPrint('OrderRepository: created auction pending order id=$id auctionId=$auctionId');
      return id;
    } catch (e) {
      debugPrint('OrderRepository.createAuctionPendingOrderIfMissing error: $e');
      return null;
    }
  }

  Future<String> create(OrderInfo info) async {
    try {
      final uid = _uid;
      final email = _email;
      if (uid == null || email == null) throw Exception('User not logged in');

      // Gera número do pedido no formato DDMMYYYY-#### via Cloud Function transacional.
      // Fallback: se falhar, tenta gerar sequência diária local consultando o último pedido do dia.
      String? generatedOrderNumber;
      try {
        // Use correct region for the callable to avoid fallback
        final functions = fbfn.FirebaseFunctions.instanceFor(region: 'southamerica-east1');
        // Prefer V2 (DDMMYYYY-0001). Keep old callable name as fallback.
        fbfn.HttpsCallable callable = functions.httpsCallable('nextOrderNumberV2');
        fbfn.HttpsCallableResult? result;
        try {
          result = await callable.call(<String, dynamic>{'tz': 'America/Sao_Paulo'});
        } catch (_) {
          callable = functions.httpsCallable('nextOrderNumber');
          result = await callable.call(<String, dynamic>{'tz': 'America/Sao_Paulo'});
        }
        final data = result.data;
        if (data is Map && data['orderNumber'] is String) {
          generatedOrderNumber = data['orderNumber'] as String;
          debugPrint('OrderRepository.create: using CLOUD orderNumber=$generatedOrderNumber');
        } else if (data is Map && data['date'] is String && data['sequence'] is int) {
          // Monta manualmente se vier fracionado
          final seqStr = (data['sequence'] as int).toString().padLeft(4, '0');
          generatedOrderNumber = '${data['date']}-$seqStr';
          debugPrint('OrderRepository.create: using CLOUD parts date=${data['date']} seq=$seqStr -> $generatedOrderNumber');
        }
      } catch (e) {
        debugPrint('OrderRepository.create: nextOrderNumber callable failed: $e');
      }

      // Fallback local: usa um contador transacional por usuário e por dia em users/{uid}/counters/orders_YYYYMMDD
      // Evita consultas (list) que podem ser bloqueadas por regras; apenas get/set em um doc conhecido.
      if (generatedOrderNumber == null) {
        try {
          final uid = _uid;
          if (uid == null) throw Exception('No UID at local fallback');
          final now = DateTime.now();
          final dd = now.day.toString().padLeft(2, '0');
          final mm = now.month.toString().padLeft(2, '0');
          final yyyy = now.year.toString();
          final ddMMyyyy = '$dd$mm$yyyy';
          final counterId = 'orders_${yyyy}${mm}${dd}';

          final ref = _db.collection(FirestorePaths.users).doc(uid).collection('counters').doc(counterId);
          int seq = 0;
          await _db.runTransaction((tx) async {
            final snap = await tx.get(ref);
            final last = (snap.exists && snap.data() != null && snap.data()!['last'] is int) ? (snap.data()!['last'] as int) : 0;
            seq = last + 1;
            tx.set(ref, {'last': seq, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
          });

          final seqStr = seq.toString().padLeft(4, '0');
          generatedOrderNumber = '$ddMMyyyy-$seqStr';
          debugPrint('OrderRepository.create: using LOCAL transactional counter orderNumber=$generatedOrderNumber');
        } catch (e) {
          // Último recurso: ainda preserva o formato DDMMYYYY-##### mas evita duplicidade
          // usando os últimos 4 dígitos do timestamp atual.
          // Observação: apenas a Cloud Function garante unicidade GLOBAL. Este fallback
          // serve para preservar o formato caso haja indisponibilidade temporária.
          final now = DateTime.now();
          final dd = now.day.toString().padLeft(2, '0');
          final mm = now.month.toString().padLeft(2, '0');
          final yyyy = now.year.toString();
          final msPart = (now.millisecondsSinceEpoch % 10000).toString().padLeft(4, '0');
          generatedOrderNumber = '$dd$mm$yyyy-$msPart';
          debugPrint('OrderRepository.create: LOCAL transactional fallback failed, defaulting to $generatedOrderNumber. Error: $e');
        }
      }

      final doc = _col.doc();
      final toSave = info
          .copyWith(
            id: doc.id,
            userId: uid,
            userEmail: email,
            createdAt: DateTime.now(),
            orderNumber: generatedOrderNumber,
          )
          .toMap();
      await doc.set(toSave);
      debugPrint('OrderRepository.create: wrote order id=${doc.id} orderNumber=$generatedOrderNumber title=${toSave['orderTitle']} total=${toSave['total']}');

      // Create an in-app bell notification (Firestore feed) for the buyer.
      // This is the fallback channel (works even if push is disabled/unavailable).
      try {
        final orderTitle = (toSave['orderTitle'] as String?) ?? '';
        final number = generatedOrderNumber.trim();
        final paymentStatus = (toSave['paymentStatus'] as String?) ?? '';
        final isPending = paymentStatus.toLowerCase().contains('await') || paymentStatus.toLowerCase().contains('pend');
        final bodyText = [
          if (number.isNotEmpty) isPending ? 'Pedido $number recebido.' : 'Pedido $number confirmado.',
          if (orderTitle.isNotEmpty) orderTitle,
          if (isPending) 'Aguardando confirmação do pagamento.',
        ].join(' ');
        await _db.collection(FirestorePaths.notifications).add({
          'type': 'order',
          'audience': 'user',
          'userId': uid,
          'orderId': doc.id,
          'kind': 'order_created',
          'title': isPending ? 'Pedido recebido 🧾' : 'Compra finalizada ✅',
          'body': bodyText,
          // Used by push fanout + local notification taps.
          'route': '/purchase-history?${isPending ? 'pending' : 'show'}=' + Uri.encodeComponent(doc.id),
          'createdAt': FieldValue.serverTimestamp(),
        });

        // Also trigger a local OS notification (Android/iOS) so the user is
        // notified immediately even if they're redirected to another screen.
        // Safe no-op on Web.
        // Route must match the banner semantics:
        // - pending/awaiting payments should NOT trigger the "Compra finalizada" banner.
        final routeQueryKey = isPending ? 'pending' : 'show';
        await NotificationsService.instance.showLocalNotificationNow(
          title: isPending ? 'Pedido recebido 🧾' : 'Compra finalizada ✅',
          body: bodyText.isNotEmpty ? bodyText : (isPending ? 'Recebemos seu pedido. Aguardando confirmação do pagamento.' : 'Seu pedido foi confirmado.'),
          route: '/purchase-history?$routeQueryKey=' + Uri.encodeComponent(doc.id),
        );
      } catch (e) {
        debugPrint('OrderRepository.create: failed to write order notification: $e');
      }

      return doc.id;
    } catch (e) {
      debugPrint('OrderRepository.create error: $e');
      rethrow;
    }
  }

  /// Attempts to find an existing order for the current user matching the same
  /// payment provider reference.
  ///
  /// This is used as an idempotency guard to avoid creating duplicate orders
  /// when a payment callback/flow is triggered more than once.
  ///
  /// We intentionally avoid composite queries (which may require indexes) by
  /// fetching a limited set of the user's orders and scanning in memory.
  Future<String?> findMineByPaymentRef({required String paymentProvider, required String paymentProviderRef, int lookback = 80}) async {
    try {
      final uid = _uid;
      if (uid == null) return null;
      if (paymentProviderRef.trim().isEmpty) return null;

      // Fast path (preferred): server-side filtering. This typically requires a composite index.
      // If the index isn't ready yet, we fall back to the lookback scan below.
      try {
        final snap = await _col
            .where('userId', isEqualTo: uid)
            .where('paymentProvider', isEqualTo: paymentProvider)
            .where('paymentProviderRef', isEqualTo: paymentProviderRef)
            .limit(1)
            .get();
        if (snap.docs.isNotEmpty) return snap.docs.first.id;
      } catch (e) {
        final msg = e.toString().toLowerCase();
        final needsIndex = msg.contains('failed-precondition') || msg.contains('requires an index');
        if (!needsIndex) {
          debugPrint('OrderRepository.findMineByPaymentRef fast-path failed (non-index): $e');
        }
      }

      // Fallback: minimal reads without depending on composite indexes.
      final snap = await _col.where('userId', isEqualTo: uid).limit(lookback).get();
      for (final d in snap.docs) {
        final data = d.data();
        final p = data['paymentProvider'] as String?;
        final r = data['paymentProviderRef'] as String?;
        if ((p ?? '') == paymentProvider && (r ?? '') == paymentProviderRef) return d.id;
      }
      return null;
    } catch (e) {
      debugPrint('OrderRepository.findMineByPaymentRef error: $e');
      return null;
    }
  }

  Stream<List<OrderInfo>> streamAll({int limit = 200}) => _col
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) => OrderInfo.fromDoc(d)).toList(growable: false));

  Stream<List<OrderInfo>> streamMine({int limit = 50}) {
    final uid = _uid;
    if (uid == null) return const Stream.empty();

    final primary = _col.where('userId', isEqualTo: uid).orderBy('createdAt', descending: true).limit(limit);
    final fallback = _col.where('userId', isEqualTo: uid).limit(limit);

    // Prefer indexed query; fallback to in-memory sort if index isn't available.
    final controller = StreamController<List<OrderInfo>>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;
    void listenTo(Query<Map<String, dynamic>> q, {required bool isFallback}) {
      sub?.cancel();
      sub = q.snapshots().listen((s) {
        final items = s.docs.map((d) => OrderInfo.fromDoc(d)).toList(growable: true);
        if (isFallback) {
          items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        }
        controller.add(List<OrderInfo>.unmodifiable(items));
      }, onError: (e, st) {
        final msg = e.toString().toLowerCase();
        final needsIndex = msg.contains('failed-precondition') || msg.contains('requires an index');
        if (!isFallback && needsIndex) {
          debugPrint('OrderRepository.streamMine: switching to fallback (missing index)');
          listenTo(fallback, isFallback: true);
        } else {
          controller.addError(e, st);
        }
      });
    }

    controller.onListen = () => listenTo(primary, isFallback: false);
    controller.onCancel = () async {
      await sub?.cancel();
      await controller.close();
    };
    return controller.stream;
  }

  /// Checks if the current user already has an order created for a given auctionId
  Future<bool> hasOrderForAuction(String auctionId, {int lookback = 50}) async {
    try {
      final uid = _uid;
      if (uid == null || auctionId.isEmpty) return false;

      // Fast path: server-side filter (may require composite index)
      try {
        final snap = await _col.where('userId', isEqualTo: uid).where('auctionId', isEqualTo: auctionId).limit(1).get();
        if (snap.docs.isNotEmpty) return true;
      } catch (e) {
        final msg = e.toString().toLowerCase();
        final needsIndex = msg.contains('failed-precondition') || msg.contains('requires an index');
        if (!needsIndex) debugPrint('OrderRepository.hasOrderForAuction fast-path failed: $e');
      }

      // Fallback: lookback scan
      final snap = await _col.where('userId', isEqualTo: uid).limit(lookback).get();
      for (final d in snap.docs) {
        final data = d.data();
        final aid = data['auctionId'] as String?;
        if (aid != null && aid == auctionId) return true;
      }
      return false;
    } catch (e) {
      debugPrint('OrderRepository.hasOrderForAuction error: $e');
      return false;
    }
  }

  /// Returns the current user's most recent order for an auction, if any.
  ///
  /// Uses an indexed query when available; otherwise falls back to a small
  /// lookback scan to avoid requiring composite indexes.
  Future<OrderInfo?> findMineByAuctionId(String auctionId, {int lookback = 80}) async {
    try {
      final uid = _uid;
      if (uid == null || auctionId.trim().isEmpty) return null;

      try {
        final snap = await _col
            .where('userId', isEqualTo: uid)
            .where('auctionId', isEqualTo: auctionId)
            .orderBy('createdAt', descending: true)
            .limit(1)
            .get();
        if (snap.docs.isNotEmpty) return OrderInfo.fromDoc(snap.docs.first);
      } catch (e) {
        final msg = e.toString().toLowerCase();
        final needsIndex = msg.contains('failed-precondition') || msg.contains('requires an index');
        if (!needsIndex) debugPrint('OrderRepository.findMineByAuctionId fast-path failed: $e');
      }

      final snap = await _col.where('userId', isEqualTo: uid).limit(lookback).get();
      OrderInfo? best;
      for (final d in snap.docs) {
        final data = d.data();
        final aid = (data['auctionId'] as String?) ?? '';
        if (aid != auctionId) continue;
        final candidate = OrderInfo.fromDoc(d);
        if (best == null || candidate.createdAt.isAfter(best.createdAt)) best = candidate;
      }
      return best;
    } catch (e) {
      debugPrint('OrderRepository.findMineByAuctionId error: $e');
      return null;
    }
  }

  Future<void> update(String id, Map<String, dynamic> data) async {
    try {
      await _col.doc(id).update(data);
    } catch (e) {
      debugPrint('OrderRepository.update error: $e');
      rethrow;
    }
  }

  /// Attempts to update the order directly; if blocked by Firestore rules
  /// (permission-denied), falls back to calling the adminUpdateOrder
  /// Cloud Function which performs the update with admin privileges.
  Future<void> updateWithAdminFallback(String id, Map<String, dynamic> data) async {
    try {
      await update(id, data);
      return;
    } catch (e) {
      final msg = e.toString().toLowerCase();
      final isPerm = msg.contains('permission-denied') || msg.contains('insufficient permissions');
      if (!isPerm) rethrow;
      try {
        // Prepare payload validating supported fields for the callable
        final fields = <String, dynamic>{};
        data.forEach((key, value) {
          switch (key) {
            case 'paymentStatus':
            case 'paymentApprovedBy':
              if (value is String) fields[key] = value;
              break;
            case 'paymentApprovedAt':
              // Our callable expects a flag to set server time
              fields['paymentApprovedAt'] = 'now';
              break;
            case 'shippingStatus':
            case 'trackingCode':
            case 'shippingPaymentType':
            case 'shippingPaymentRef':
            case 'shippingPaid':
              fields[key] = value;
              break;
            case 'shippingCost':
              if (value is num) fields[key] = value.toDouble();
              break;
            case 'shippingChargeCreatedAt':
              // Our callable expects a flag to set server time
              fields['shippingChargeCreatedAt'] = 'now';
              break;
            default:
              // ignore unsupported keys
              break;
          }
        });
        if (fields.isEmpty) return; // nothing to do
        final functions = fbfn.FirebaseFunctions.instanceFor(region: 'southamerica-east1');
        final callable = functions.httpsCallable('adminUpdateOrder');
        await callable.call(<String, dynamic>{'orderId': id, 'fields': fields});
        debugPrint('OrderRepository.updateWithAdminFallback: updated via function adminUpdateOrder for id=$id');
      } catch (fnErr) {
        debugPrint('OrderRepository.updateWithAdminFallback failed: $fnErr');
        rethrow;
      }
    }
  }

  Future<void> delete(String id) async {
    try {
      await _col.doc(id).delete();
    } catch (e) {
      debugPrint('OrderRepository.delete error: $e');
      rethrow;
    }
  }
}

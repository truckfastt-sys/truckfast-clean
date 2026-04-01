import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:truckfastapp/models/auction.dart';
import 'package:truckfastapp/services/firestore_paths.dart';

class AuctionRepository {
  AuctionRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection(FirestorePaths.auctions);

  // Prioritize auctions by creation time (newest first) per business request.
  // endTime is still available on each item for UI logic like countdowns.
  Stream<List<Auction>> streamAuctions({int limit = 100}) => _col
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) => _fromDoc(d)).whereType<Auction>().toList(growable: false));

  /// Stream a single auction by id in real time
  Stream<Auction?> streamAuctionById(String id) => _col.doc(id).snapshots().map(_fromDoc);

  Future<String> addAuction(Auction a) async {
    try {
      final doc = _col.doc();
      final double sanitizedStart = (a.currentBid.isNaN || a.currentBid < 100) ? 100.0 : a.currentBid;
      // Enforce business rule: endTime must be at 21:00 (local) on creation day,
      // or the next day at 21:00 when the current time is already past 21:00.
      DateTime _endAt21(DateTime base) {
        final endToday = DateTime(base.year, base.month, base.day, 21, 0);
        return base.isBefore(endToday) ? endToday : endToday.add(const Duration(days: 1));
      }
      final now = DateTime.now();
      final desiredEnd = _endAt21(now);
      // If the provided endTime is invalid/past, override to desiredEnd.
      final safeEnd = a.endTime.isAfter(now) ? a.endTime : desiredEnd;
      final auctionWithId = a.copyWith(id: doc.id, currentBid: sanitizedStart, endTime: safeEnd);
      await doc.set(_toMap(auctionWithId));
      // Write a bell feed notification immediately so users see it even if Cloud Functions are not deployed
      try {
        await _db.collection(FirestorePaths.notifications).doc('auction_${doc.id}').set({
          'type': 'auction',
          'audience': 'global',
          'title': 'Novo leilão: ${auctionWithId.title}',
          'body': (auctionWithId.sellerName.isNotEmpty)
              ? '${auctionWithId.sellerName} publicou um novo leilão. Confira agora!'
              : 'Um novo leilão foi publicado. Confira agora!',
          'auctionId': doc.id,
          'route': '/auction/${doc.id}',
          if (auctionWithId.imageUrl.isNotEmpty) 'imageUrl': auctionWithId.imageUrl,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: false));
      } catch (e) {
        debugPrint('Failed to write bell notification for auction ${doc.id}: $e');
      }
      return doc.id;
    } catch (e) {
      debugPrint('Failed to add auction: $e');
      rethrow;
    }
  }

  Future<void> updateAuction(Auction a) async {
    try {
      // Garante lance atual mínimo de 100 em qualquer atualização administrativa
      final sanitized = a.currentBid.isNaN || a.currentBid < 100 ? a.copyWith(currentBid: 100) : a;
      await _col.doc(a.id).update(_toMap(sanitized));
    } catch (e) {
      debugPrint('Failed to update auction: $e');
      rethrow;
    }
  }

  Future<void> deleteAuction(String id) async {
    try {
      await _col.doc(id).delete();
    } catch (e) {
      debugPrint('Failed to delete auction: $e');
      rethrow;
    }
  }

  /// Atomically place a bid using Firestore transaction
  Future<void> placeBid({
    required String auctionId,
    required double bidValue,
    String? bidderId,
    String? bidderName,
  }) async {
    try {
      bidderId = (bidderId != null && bidderId.trim().isNotEmpty)
          ? bidderId.trim()
          : auth.FirebaseAuth.instance.currentUser?.uid;
      debugPrint('placeBid: start auctionId=$auctionId bidValue=$bidValue bidderId=${(bidderId ?? '').isEmpty ? '(empty)' : bidderId}');
      if (bidderId == null || bidderId.isEmpty) {
        throw StateError('Usuário não autenticado');
      }

      final safeBidderName = (bidderName ?? '').trim();

      await _db.runTransaction((tx) async {
        final ref = _col.doc(auctionId);
        final snap = await tx.get(ref);
        if (!snap.exists) {
          throw StateError('Auction not found');
        }
        final data = snap.data() as Map<String, dynamic>;
        // Capture the previous leader before we update the auction, so we can notify them later
        final String? previousLeaderId = (data['lastBidderId'] as String?)?.trim();
        final current = (data['currentBid'] as num?)?.toDouble() ?? 0;
        final bidCount = (data['bidCount'] as num?)?.toInt() ?? 0;
        final existingParticipants = (data['participantIds'] is List)
            ? (data['participantIds'] as List).whereType<String>().toList(growable: false)
            : const <String>[];

        // Allow the first bid to match the starting price.
        // CurrentBid in this app represents the auction starting price until the first bid is placed.
        final isFirstBid = bidCount <= 0 && (previousLeaderId == null || previousLeaderId.isEmpty);
        final isValidValue = isFirstBid ? (bidValue >= current) : (bidValue > current);
        debugPrint('placeBid: current=$current bidCount=$bidCount previousLeaderId=$previousLeaderId isFirstBid=$isFirstBid isValid=$isValidValue');
        if (!isValidValue) {
          throw StateError('Lance inferior ao atual');
        }
        // Optional rule enforcement: multiples of 100
        final isMultipleOf100 = (bidValue / 100).remainder(1).abs() < 1e-6;
        if (!isMultipleOf100) {
          throw StateError('Lance deve ser múltiplo de 100');
        }

        // IMPORTANT (rules compatibility):
        // Avoid FieldValue.increment/arrayUnion/serverTimestamp in the auction doc update.
        // Those transforms are hard to validate in Firestore rules and can result in PERMISSION_DENIED.
        final nowClient = Timestamp.now();
        final nextBidCount = bidCount + 1;
        final nextParticipants = <String>{...existingParticipants, bidderId!}.toList(growable: false);
        tx.update(ref, {
          'currentBid': bidValue,
          'bidCount': nextBidCount,
          'lastBidAt': nowClient,
          'lastBidderId': bidderId,
          if (safeBidderName.isNotEmpty) 'lastBidderName': safeBidderName,
          'participantIds': nextParticipants,
          'updatedAt': nowClient,
        });

        // Persist this bid to a subcollection to enable "Meus Lances"
        try {
          final bidsRef = ref.collection('bids');
          final bidDoc = bidsRef.doc();
          tx.set(bidDoc, {
            'bidderId': bidderId,
            if (previousLeaderId != null && previousLeaderId.isNotEmpty) 'previousLeaderId': previousLeaderId,
            'value': bidValue,
            'createdAt': FieldValue.serverTimestamp(),
          });
        } catch (e) {
          // Do not fail the transaction for telemetry write issues
          debugPrint('placeBid: failed to enqueue bid record for $auctionId: $e');
        }
      });

      // Also mirror this bid under the user's private area so "Meus Lances" never disappears
      // This is outside the transaction (best-effort) and does not affect bidding success.
      try {
        await _db
            .collection(FirestorePaths.users)
            .doc(bidderId)
            .collection(FirestorePaths.userMyBids)
            .doc(auctionId)
            .set({'auctionId': auctionId, 'lastSeenAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      } catch (e) {
        debugPrint('placeBid: failed to mirror my_bids for $auctionId: $e');
      }

      // Notify previous leader that they've been outbid (in-app bell feed)
      // NOTE: we do NOT create the outbid notification client-side, because Firestore rules
      // correctly prevent users from writing notifications addressed to other users.
      // This is handled server-side by a Cloud Function triggered on /auctions/{id}/bids/{bidId}.
    } catch (e) {
      debugPrint('placeBid failed for $auctionId: $e');
      rethrow;
    }
  }

  Auction? _fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    try {
      final data = doc.data();
      if (data == null) return null;
      // Handle endTime stored as Timestamp or ISO8601 string
      DateTime parsedEndTime;
      final rawEnd = data['endTime'];
      if (kDebugMode) {
        debugPrint('Auction ${doc.id} endTime raw: $rawEnd type=${rawEnd.runtimeType}');
      }
      if (rawEnd is Timestamp) {
        parsedEndTime = rawEnd.toDate();
      } else if (rawEnd is String) {
        parsedEndTime = DateTime.tryParse(rawEnd) ?? DateTime.now();
      } else if (rawEnd is num) {
        // Support unix seconds/millis just in case
        parsedEndTime = DateTime.fromMillisecondsSinceEpoch(
          rawEnd > 10000000000 ? rawEnd.toInt() : (rawEnd.toInt() * 1000),
          isUtc: true,
        ).toLocal();
      } else {
        parsedEndTime = DateTime.now();
      }
      // Tolerant parse for marketPrice (can be num or string)
      double? marketPrice;
      final mp = data['marketPrice'];
      if (mp is num) {
        marketPrice = mp.toDouble();
      } else if (mp is String) {
        marketPrice = double.tryParse(mp.replaceAll(',', '.'));
      }
      final curr = (data['currentBid'] as num?)?.toDouble() ?? 0;
      final currentBid = curr < 100 ? 100.0 : curr;
      return Auction(
        id: doc.id,
        title: data['title'] as String? ?? '',
        description: data['description'] as String? ?? '',
        currentBid: currentBid,
        endTime: parsedEndTime,
        imageUrl: data['imageUrl'] as String? ?? '',
        sellerName: data['sellerName'] as String? ?? 'Vendedor',
        bidCount: (data['bidCount'] as num?)?.toInt() ?? 0,
        lastBidderId: data['lastBidderId'] as String?,
        lastBidderName: data['lastBidderName'] as String?,
        partId: data['partId'] as String?,
        marketPrice: marketPrice,
        participantIds: (data['participantIds'] is List)
            ? (data['participantIds'] as List).whereType<String>().toList(growable: false)
            : const <String>[],
      );
    } catch (e) {
      debugPrint('Failed to parse Auction doc ${doc.id}: $e');
      return null;
    }
  }

  Map<String, dynamic> _toMap(Auction a) {
    final uid = auth.FirebaseAuth.instance.currentUser?.uid;
    return {
      'title': a.title,
      'description': a.description,
      'currentBid': a.currentBid,
      'endTime': Timestamp.fromDate(a.endTime),
      'timezone': 'America/Sao_Paulo',
      'imageUrl': a.imageUrl,
      'sellerName': a.sellerName,
      'bidCount': a.bidCount,
      if (a.partId != null) 'partId': a.partId,
      if (a.marketPrice != null) 'marketPrice': a.marketPrice,
      if (uid != null && uid.isNotEmpty) 'ownerId': uid,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }
}

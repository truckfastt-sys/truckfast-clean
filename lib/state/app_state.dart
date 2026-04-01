import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:truckfastapp/models/auction.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/models/user.dart' as app_user;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:truckfastapp/services/part_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as fbfn;
import 'package:truckfastapp/services/auction_repository.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:truckfastapp/data/mock_data.dart';
import 'package:truckfastapp/config/app_config.dart';
import 'package:truckfastapp/services/favorites_service.dart';
import 'package:truckfastapp/services/notifications_service.dart';

class AppState extends ChangeNotifier {
  AppState() {
    // Default local state while backend initializes
    _currentUser = app_user.User(id: 'local', name: 'Convidado', email: 'convidado@truckfast.com.br', type: app_user.UserType.buyer, companyName: null, avatarUrl: null);
    _parts = const [];
    _auctions = const [];
    _initBackend();
    _listenToAuthChanges();
  }

  // ------ Main Tabs cross-widget coordination ------
  // Allows any widget (e.g., BackAppBar) to request a tab switch that
  // MainTabsPage will handle (without relying on router rebuilds).
  final StreamController<int> _tabSwitchController = StreamController<int>.broadcast();
  Stream<int> get tabSwitches => _tabSwitchController.stream;

  late List<Part> _parts;
  late List<Auction> _auctions;
  late app_user.User _currentUser;
  bool _adminMode = false;
  // Track main tabs navigation so back button on root tabs can switch tabs
  int _currentMainTabIndex = 0;
  int? _previousMainTabIndex;
  PartRepository? _partRepo;
  AuctionRepository? _auctionRepo;
  Stream<List<Part>>? _partsStream;
  Stream<List<Auction>>? _auctionsStream;
  bool _usingLocalData = false;
  bool _partsLoading = true;
  bool _auctionsLoading = true;
  StreamSubscription<auth.User?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _myBidsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _myBidsUserMirrorSub;
  // Simple in-memory cart: partId -> qty
  final Map<String, int> _cart = <String, int>{};
  // Favorites
  final FavoritesService _favorites = FavoritesService();
  Set<String> _favoritePartIds = <String>{};
  Set<String> _favoriteAuctionIds = <String>{};
  // Track membership for "Meus Lances" from two independent sources and use their union
  // 1) From collectionGroup('bids') where bidderId == uid
  Set<String> _myBidAuctionIdsFromBids = <String>{};
  // 2) From auctions documents where participantIds contains uid (kept by server when any bid is placed)
  Set<String> _myBidAuctionIdsFromParticipants = <String>{};

  // Winner notifications are created client-side as a fallback when Cloud Functions
  // aren't available. This set prevents repeated writes during a single session.
  final Set<String> _handledAuctionWins = <String>{};
  DateTime? _lastMyBidsEndedCheck;
  // 3) From users/{uid}/my_bids mirror written after each bid (user-private)
  Set<String> _myBidAuctionIdsFromUserMirror = <String>{};

  // Featured (Promoção do dia)
  String? _featuredPartId;
  Part? _featuredDirectPart; // Fallback when the featured item isn't in the current parts list
  bool _featuredLoading = true;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _featuredSub;
  // Alternate listener in case backend wrote a different path/name
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _featuredAltSub;
  bool _featuredFromAlt = false; // track if current featured comes from alternative path
  // Fallback when Firestore read is blocked by rules
  Timer? _featuredPoll;
  bool _featuredPermissionDenied = false;

  // Getters
  List<Part> get parts => List.unmodifiable(_parts);
  List<Auction> get auctions => List.unmodifiable(_auctions);
  app_user.User get currentUser => _currentUser;
  bool get adminMode => _adminMode;
  bool get usingLocalData => _usingLocalData;
  bool get partsLoading => _partsLoading;
  bool get auctionsLoading => _auctionsLoading;
  int get cartCount => _cart.values.fold<int>(0, (a, b) => a + b);
  int qtyInCart(String partId) => _cart[partId] ?? 0;
  Map<String, int> get cartItems => Map<String, int>.unmodifiable(_cart);
  Set<String> get myBidAuctionIds => {
    ..._myBidAuctionIdsFromBids,
    ..._myBidAuctionIdsFromParticipants,
    ..._myBidAuctionIdsFromUserMirror,
  };

  // Main tabs getters
  int get currentMainTabIndex => _currentMainTabIndex;
  int? get previousMainTabIndex => _previousMainTabIndex;

  /// Update current main tab index and remember the previous one
  void setMainTabIndex(int index) {
    try {
      if (index == _currentMainTabIndex) return;
      _previousMainTabIndex = _currentMainTabIndex;
      _currentMainTabIndex = index;
      debugPrint('[tabs] setMainTabIndex prev=${_previousMainTabIndex} -> current=$_currentMainTabIndex');
      // No notifyListeners needed for most UI, but keep it for anyone observing
      notifyListeners();
    } catch (e) {
      debugPrint('setMainTabIndex failed: $e');
    }
  }

  /// Request switching to a specific main tab. Consumers (MainTabsPage)
  /// listen to [tabSwitches] and perform the actual page change + URL sync.
  void switchToMainTab(int index) {
    try {
      debugPrint('[tabs] switchToMainTab -> $index');
      _tabSwitchController.add(index);
    } catch (e) {
      debugPrint('switchToMainTab failed: $e');
    }
  }
  // Favorites getters
  bool isFavoritePart(String id) => _favoritePartIds.contains(id);
  bool isFavoriteAuction(String id) => _favoriteAuctionIds.contains(id);
  List<Part> get favoriteParts => _parts.where((p) => _favoritePartIds.contains(p.id)).toList(growable: false);
  List<Auction> get favoriteAuctions => _auctions.where((a) => _favoriteAuctionIds.contains(a.id)).toList(growable: false);
  // Featured getters
  bool get featuredLoading => _featuredLoading;
  String? get featuredPartId => _featuredPartId;
  bool isFeatured(String id) => _featuredPartId != null && _featuredPartId == id;
  Part? get featuredPart {
    try {
      if (_featuredPartId == null) return null;
      final id = _featuredPartId!;
      final fromList = _parts.firstWhere((p) => p.id == id, orElse: () => _featuredDirectPart ?? (throw Exception('not found')));
      return fromList;
    } catch (_) {
      return _featuredDirectPart;
    }
  }
  int availableFor(Part p) {
    final stock = p.stock;
    if (stock == null) return 999999; // unlimited
    final inCart = _cart[p.id] ?? 0;
    final remaining = stock - inCart;
    return remaining < 0 ? 0 : remaining;
  }
  int addToCart(Part p, int qty) {
    try {
      final avail = availableFor(p);
      if (avail <= 0 || qty <= 0) return 0;
      final addable = qty > avail ? avail : qty;
      _cart[p.id] = (_cart[p.id] ?? 0) + addable;
      try {
        debugPrint('[cart] addToCart id=${p.id} +$addable -> qty=${_cart[p.id]} mapKeys=${_cart.keys.toList()}');
      } catch (_) {}
      notifyListeners();
      return addable;
    } catch (e) {
      debugPrint('addToCart failed: $e');
      return 0;
    }
  }
  void removeFromCart(String partId) {
    try {
      if (_cart.containsKey(partId)) {
        _cart.remove(partId);
        try {
          debugPrint('[cart] removeFromCart id=$partId -> count=${_cart.length}');
        } catch (_) {}
        notifyListeners();
      }
    } catch (e) {
      debugPrint('removeFromCart failed: $e');
    }
  }

  /// Set the desired quantity for a part in the cart (clamped to stock when present).
  /// If qty <= 0, the item is removed from the cart.
  void setCartQty(Part p, int qty) {
    try {
      if (qty <= 0) {
        removeFromCart(p.id);
        return;
      }
      int finalQty = qty;
      if (p.stock != null) {
        finalQty = qty > p.stock! ? p.stock! : qty;
      }
      _cart[p.id] = finalQty;
      try {
        debugPrint('[cart] setCartQty id=${p.id} -> qty=$finalQty');
      } catch (_) {}
      notifyListeners();
    } catch (e) {
      debugPrint('setCartQty failed: $e');
    }
  }
  void clearCart() {
    _cart.clear();
    debugPrint('[cart] clearCart');
    notifyListeners();
  }

  @override
  void dispose() {
    try { _tabSwitchController.close(); } catch (_) {}
    _authSub?.cancel();
    _myBidsSub?.cancel();
    _myBidsUserMirrorSub?.cancel();
    _featuredSub?.cancel();
    _featuredAltSub?.cancel();
    try { _featuredPoll?.cancel(); } catch (_) {}
    super.dispose();
  }

  void _listenToAuthChanges() {
    _authSub = auth.FirebaseAuth.instance.authStateChanges().listen((firebaseUser) {
      if (firebaseUser != null) {
        _updateCurrentUserFromFirebase(firebaseUser);
        _loadFavoritesForUid(firebaseUser.uid);
        _listenMyBidsForUid(firebaseUser.uid);
        _listenUserMyBids(firebaseUser.uid);
        // Compute participants-based membership from current auctions
        _recomputeMyBidAuctionsFromParticipants(uid: firebaseUser.uid);
      } else {
        _currentUser = app_user.User(
          id: 'local',
          name: 'Convidado',
          email: 'convidado@truckfast.com.br',
          type: app_user.UserType.buyer,
          companyName: null,
          avatarUrl: null,
        );
        // Disable admin mode when user logs out
        if (_adminMode) {
          _adminMode = false;
        }
        _loadFavoritesForUid('local');
        _myBidsSub?.cancel();
        _myBidsSub = null;
        _myBidsUserMirrorSub?.cancel();
        _myBidsUserMirrorSub = null;
        _myBidAuctionIdsFromBids = <String>{};
        _myBidAuctionIdsFromParticipants = <String>{};
        _myBidAuctionIdsFromUserMirror = <String>{};
        notifyListeners();
      }
    });
  }

  void _listenMyBidsForUid(String uid) {
    try {
      _myBidsSub?.cancel();
      // Listen to all bid documents by this user using a collection group query
      _myBidsSub = FirebaseFirestore.instance
          .collectionGroup('bids')
          .where('bidderId', isEqualTo: uid)
          .snapshots()
          .listen((snap) {
        final next = <String>{};
        for (final d in snap.docs) {
          try {
            // bids subcollection lives under auctions/{auctionId}/bids/{bidId}
            final parent = d.reference.parent.parent; // auctions/{auctionId}
            final auctionId = parent?.id;
            if (auctionId != null && auctionId.isNotEmpty) {
              next.add(auctionId);
            }
          } catch (e) {
            debugPrint('myBids: failed to resolve parent for ${d.id}: $e');
          }
        }
        _myBidAuctionIdsFromBids = next;
        debugPrint('myBids(stream): bids=${_myBidAuctionIdsFromBids.length} participants=${_myBidAuctionIdsFromParticipants.length} union=${myBidAuctionIds.length}');
        notifyListeners();
      }, onError: (e) {
        debugPrint('myBids stream error: $e');
        // On errors (e.g., rules), clear list but keep app usable
        _myBidAuctionIdsFromBids = <String>{};
        debugPrint('myBids(stream): cleared bids due to error; keeping participants=${_myBidAuctionIdsFromParticipants.length}');
        notifyListeners();
      });
    } catch (e) {
      debugPrint('_listenMyBidsForUid failed: $e');
    }
  }

  void _listenUserMyBids(String uid) {
    try {
      _myBidsUserMirrorSub?.cancel();
      _myBidsUserMirrorSub = FirebaseFirestore.instance
          .collection(FirestorePaths.users)
          .doc(uid)
          .collection(FirestorePaths.userMyBids)
          .snapshots()
          .listen((snap) {
        final next = <String>{};
        for (final d in snap.docs) {
          final auctionId = (d.data()['auctionId'] as String?) ?? d.id;
          if (auctionId.isNotEmpty) next.add(auctionId);
        }
        _myBidAuctionIdsFromUserMirror = next;
        debugPrint('myBids(userMirror): mirror=${_myBidAuctionIdsFromUserMirror.length} bids=${_myBidAuctionIdsFromBids.length} participants=${_myBidAuctionIdsFromParticipants.length} union=${myBidAuctionIds.length}');

        // Extra safety: ensure winner notifications can be generated even if the auction
        // is not present in the limited auctions list stream.
        _maybeCreateWinnerNotificationsFromMyBids(uid: uid, auctionIds: next);

        notifyListeners();
      }, onError: (e) {
        debugPrint('myBids(userMirror) stream error: $e');
        _myBidAuctionIdsFromUserMirror = <String>{};
        notifyListeners();
      });
    } catch (e) {
      debugPrint('_listenUserMyBids failed: $e');
    }
  }

  void _maybeCreateWinnerNotificationsFromMyBids({required String uid, required Set<String> auctionIds}) {
    try {
      if (_usingLocalData) return;
      if (uid.isEmpty) return;

      // Throttle: userMirror can fire a lot; avoid spamming Firestore reads.
      final now = DateTime.now();
      if (_lastMyBidsEndedCheck != null && now.difference(_lastMyBidsEndedCheck!).inSeconds < 20) return;
      _lastMyBidsEndedCheck = now;

      // Best-effort background checks.
      () async {
        try {
          final ids = auctionIds.take(40).toList(growable: false);
          for (final auctionId in ids) {
            // If we already have it in memory from the auctions stream, skip extra read.
            final inMemory = _auctions.any((a) => a.id == auctionId);
            if (inMemory) continue;

            final doc = await FirebaseFirestore.instance.collection(FirestorePaths.auctions).doc(auctionId).get();
            final data = doc.data();
            if (data == null) continue;
            final auction = Auction.fromJson({'id': doc.id, ...data});
            if (!auction.isEnded) continue;
            final winnerId = (auction.lastBidderId ?? '').trim();
            if (winnerId != uid) continue;
            final key = '${auction.id}_$uid';
            if (_handledAuctionWins.contains(key)) continue;
            _handledAuctionWins.add(key);
            await _createWinnerNotificationBestEffort(auction: auction, winnerId: uid);
          }
        } catch (e) {
          debugPrint('AppState: _maybeCreateWinnerNotificationsFromMyBids async failed: $e');
        }
      }();
    } catch (e) {
      debugPrint('AppState: _maybeCreateWinnerNotificationsFromMyBids failed: $e');
    }
  }

  void _recomputeMyBidAuctionsFromParticipants({String? uid}) {
    try {
      final userId = uid ?? auth.FirebaseAuth.instance.currentUser?.uid;
      if (userId == null || userId.isEmpty) return;
      final fromParticipants = _auctions
          .where((a) => a.participantIds.contains(userId))
          .map((a) => a.id)
          .toSet();
      _myBidAuctionIdsFromParticipants = fromParticipants;
      debugPrint('myBids(participants): participants=${_myBidAuctionIdsFromParticipants.length} bids=${_myBidAuctionIdsFromBids.length} union=${myBidAuctionIds.length}');
      notifyListeners();
    } catch (e) {
      debugPrint('_recomputeMyBidAuctionsFromParticipants error: $e');
    }
  }

  Future<void> _updateCurrentUserFromFirebase(auth.User firebaseUser) async {
    try {
      final userDoc = await FirebaseFirestore.instance
          .collection(FirestorePaths.users)
          .doc(firebaseUser.uid)
          .get();

      if (userDoc.exists) {
        // Merge Firestore data with Auth fallbacks to ensure email/name are present
        final data = Map<String, dynamic>.from(userDoc.data()!);
        data['email'] = (data['email'] as String?)?.toLowerCase() ?? (firebaseUser.email ?? '');
        final existingName = (data['name'] as String?)?.trim();
        final authName = (firebaseUser.displayName ?? '').trim();
        final email = (data['email'] as String?) ?? '';
        final emailFallback = email.contains('@') ? email.split('@').first.trim() : '';
        final resolvedName = (existingName != null && existingName.isNotEmpty)
            ? existingName
            : (authName.isNotEmpty ? authName : (emailFallback.isNotEmpty ? emailFallback : 'Usuário'));
        data['name'] = resolvedName;
        _currentUser = app_user.User.fromJson({'id': firebaseUser.uid, ...data});

        // Best-effort: if the name was missing/empty in Firestore, persist a sane value.
        // This helps admin panels and leaderboards that read /users/{uid}.name.
        if ((existingName == null || existingName.isEmpty) && resolvedName != 'Usuário') {
          try {
            await FirebaseFirestore.instance
                .collection(FirestorePaths.users)
                .doc(firebaseUser.uid)
                .set({'name': resolvedName, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
          } catch (e) {
            debugPrint('AppState: failed to backfill user name for ${firebaseUser.uid}: $e');
          }
        }
      } else {
        // Create a basic user if not found in Firestore
        _currentUser = app_user.User(
          id: firebaseUser.uid,
          name: firebaseUser.displayName ?? 'Usuário',
          email: (firebaseUser.email ?? '').toLowerCase(),
          type: app_user.UserType.buyer,
          companyName: null,
          avatarUrl: firebaseUser.photoURL,
        );
      }
    } catch (e) {
      // If we can't read Firestore (e.g., permission-denied), fall back to Auth user
      debugPrint('Error loading user data: $e');
      _currentUser = app_user.User(
        id: firebaseUser.uid,
        name: firebaseUser.displayName ?? 'Usuário',
        email: (firebaseUser.email ?? '').toLowerCase(),
        type: app_user.UserType.buyer,
        companyName: null,
        avatarUrl: firebaseUser.photoURL,
      );
    } finally {
      // Auto-disable admin mode if user is not admin
      if (_adminMode && !_currentUser.isAdmin) {
        _adminMode = false;
      }
      // Ensure participants membership is computed after user loads
      _recomputeMyBidAuctionsFromParticipants(uid: _currentUser.id);
      notifyListeners();
    }
  }

  Future<void> _loadFavoritesForUid(String uid) async {
    // Wrap the entire init in try/catch and ensure UI updates even on failure
    try {
      final parts = await _favorites.loadPartIds(uid);
      final auctions = await _favorites.loadAuctionIds(uid);
      _favoritePartIds = parts;
      _favoriteAuctionIds = auctions;
    } catch (e) {
      debugPrint('Failed to load favorites for $uid: $e');
      _favoritePartIds = <String>{};
      _favoriteAuctionIds = <String>{};
    } finally {
      notifyListeners();
    }
  }

  Future<void> toggleFavoritePart(String id) async {
    try {
      final uid = auth.FirebaseAuth.instance.currentUser?.uid ?? 'local';
      if (_favoritePartIds.contains(id)) {
        _favoritePartIds.remove(id);
      } else {
        _favoritePartIds.add(id);
      }
      notifyListeners();
      await _favorites.savePartIds(uid, _favoritePartIds);
    } catch (e) {
      debugPrint('toggleFavoritePart failed: $e');
    }
  }

  Future<void> toggleFavoriteAuction(String id) async {
    try {
      final uid = auth.FirebaseAuth.instance.currentUser?.uid ?? 'local';
      if (_favoriteAuctionIds.contains(id)) {
        _favoriteAuctionIds.remove(id);
      } else {
        _favoriteAuctionIds.add(id);
      }
      notifyListeners();
      await _favorites.saveAuctionIds(uid, _favoriteAuctionIds);
    } catch (e) {
      debugPrint('toggleFavoriteAuction failed: $e');
    }
  }

  // Admin mode
  void setAdminMode(bool value) {
    if (_adminMode == value) return;
    // Only allow admin mode for authorized email
    if (value && !_currentUser.isAdmin) {
      debugPrint('Admin mode denied: user ${_currentUser.email} is not authorized');
      return;
    }
    _adminMode = value;
    notifyListeners();
  }

  /// Public helper to seed marketplace example parts when empty
  Future<void> seedMarketplaceExamples() async {
    // Respect manual seed flag as well; if disabled, no-op.
    if (AppConfig.disableManualSeed) {
      debugPrint('seedMarketplaceExamples: manual seed disabled by AppConfig');
      return;
    }
    try {
      debugPrint('seedMarketplaceExamples: started');
      // If we're on local data, just load the mock list if empty
      if (_usingLocalData) {
        if (_parts.isEmpty && !AppConfig.disableMockData) {
          _parts = List<Part>.from(MockData.parts);
          notifyListeners();
          debugPrint('seedMarketplaceExamples: populated local mock parts');
        }
        return;
      }

      // If repository is not ready, fallback to local list immediately
      if (_partRepo == null) {
        if (!AppConfig.disableMockData) {
          _parts = List<Part>.from(MockData.parts);
          notifyListeners();
          debugPrint('seedMarketplaceExamples: repo null → fallback to local parts');
        } else {
          debugPrint('seedMarketplaceExamples: repo null and mock disabled → no-op');
        }
        return;
      }

      // With Firestore available, only seed if the collection is empty
      final snap = await FirebaseFirestore.instance.collection(FirestorePaths.parts).limit(1).get();
      if (snap.docs.isNotEmpty) {
        debugPrint('seedMarketplaceExamples: Firestore already has parts, skipping seed');
        // If UI is empty but backend has items (often due to legacy schema), hydrate from backend once
        if (_parts.isEmpty) {
          try {
            final hydrateSnap = await FirebaseFirestore.instance
                .collection(FirestorePaths.parts)
                // Avoid orderBy to prevent index/field issues with legacy docs
                .limit(24)
                .get();
            debugPrint('seedMarketplaceExamples: hydrate query returned ${hydrateSnap.docs.length} docs');
            final hydrated = hydrateSnap.docs.map((d) {
              final data = d.data();
              final dynamic rawPrice = data['price'];
              double price;
              if (rawPrice is num) {
                price = rawPrice.toDouble();
              } else if (rawPrice is String) {
                price = double.tryParse(rawPrice.replaceAll(',', '.')) ?? 0;
              } else {
                price = 0;
              }
              ItemCondition cond;
              switch ((data['condition'] as String? ?? 'used')) {
                case 'newPart':
                case 'new':
                  cond = ItemCondition.newPart;
                  break;
                case 'refurbished':
                  cond = ItemCondition.refurbished;
                  break;
                default:
                  cond = ItemCondition.used;
              }
              return Part(
                id: d.id,
                title: data['title'] as String? ?? '',
                description: data['description'] as String? ?? '',
                price: price,
                imageUrl: data['imageUrl'] as String? ?? '',
                sellerName: data['sellerName'] as String? ?? 'Vendedor',
                condition: cond,
                category: data['category'] as String? ?? 'Outros',
                stock: _parseAnyStock(data),
              );
            }).toList(growable: false);
            if (hydrated.isNotEmpty) {
              _parts = hydrated;
              notifyListeners();
              debugPrint('seedMarketplaceExamples: hydrated UI from existing Firestore parts');
            } else {
              debugPrint('seedMarketplaceExamples: hydration found 0 items');
            }
          } catch (e) {
            debugPrint('seedMarketplaceExamples: hydration from backend failed: $e');
          }
        }
        return;
      }

      for (final p in MockData.parts) {
        await _partRepo!.addPart(p);
      }
      debugPrint('seedMarketplaceExamples: Firestore seeded with mock parts');
    } catch (e) {
      debugPrint('seedMarketplaceExamples error: $e');
      // As a safety net, populate local list so the UI responds immediately
      if (_parts.isEmpty && !AppConfig.disableMockData) {
        _parts = List<Part>.from(MockData.parts);
        notifyListeners();
        debugPrint('seedMarketplaceExamples: fallback local list after error');
      }
    }
  }

  // Parts CRUD
  Future<void> addPart(Part p) async {
    try {
      debugPrint('AppState.addPart: start title="${p.title}"');
      if (_usingLocalData || _partRepo == null) {
        debugPrint('addPart skipped (using local data).');
        return;
      }
      await _partRepo!.addPart(p);
      debugPrint('AppState.addPart: success');
    } catch (e) {
      debugPrint('addPart error: $e');
    }
  }

  /// Fetch a single Part by id. Uses backend when available, otherwise local list.
  Future<Part?> fetchPartById(String id) async {
    try {
      // 1) Local/mock fallback
      if (_usingLocalData || _partRepo == null) {
        try {
          return _parts.firstWhere((p) => p.id == id);
        } catch (_) {
          return null;
        }
      }

      // 2) In-memory cache (fast path) to avoid repeated Firestore reads
      final now = DateTime.now();
      final cached = _partDocCache[id];
      if (cached != null && now.difference(cached.cachedAt) <= _partDocCacheTtl) {
        return cached.value;
      }

      // 3) In-flight dedupe (multiple callers asking the same id simultaneously)
      final inflight = _partDocInFlight[id];
      if (inflight != null) return await inflight;

      final future = () async {
        final doc = await FirebaseFirestore.instance.collection(FirestorePaths.parts).doc(id).get();
        if (!doc.exists) return null;
        final data = doc.data();
        if (data == null) return null;

        final Part parsed = _parsePartDoc(doc.id, data);
        _partDocCache[id] = _Cached<Part>(value: parsed, cachedAt: DateTime.now());
        // Keep cache from growing unbounded
        _evictOldestCacheEntries(_partDocCache, maxEntries: 200);
        return parsed;
      }();

      _partDocInFlight[id] = future;
      try {
        return await future;
      } finally {
        _partDocInFlight.remove(id);
      }
    } catch (e) {
      debugPrint('fetchPartById("$id") failed: $e');
      return null;
    }
  }

  // --- Lightweight document cache (parts) ---
  static const Duration _partDocCacheTtl = Duration(minutes: 8);
  final Map<String, _Cached<Part>> _partDocCache = <String, _Cached<Part>>{};
  final Map<String, Future<Part?>> _partDocInFlight = <String, Future<Part?>>{};

  Part _parsePartDoc(String id, Map<String, dynamic> data) {
    final dynamic rawPrice = data['price'];
    double price;
    if (rawPrice is num) {
      price = rawPrice.toDouble();
    } else if (rawPrice is String) {
      price = double.tryParse(rawPrice.replaceAll(',', '.')) ?? 0;
    } else {
      price = 0;
    }
    ItemCondition cond;
    switch ((data['condition'] as String? ?? 'used')) {
      case 'newPart':
      case 'new':
        cond = ItemCondition.newPart;
        break;
      case 'refurbished':
        cond = ItemCondition.refurbished;
        break;
      default:
        cond = ItemCondition.used;
    }
    return Part(
      id: id,
      title: data['title'] as String? ?? '',
      description: data['description'] as String? ?? '',
      price: price,
      imageUrl: data['imageUrl'] as String? ?? '',
      sellerName: data['sellerName'] as String? ?? 'Vendedor',
      condition: cond,
      category: data['category'] as String? ?? 'Outros',
      stock: _parseAnyStock(data),
    );
  }

  void _evictOldestCacheEntries<T>(Map<String, _Cached<T>> map, {required int maxEntries}) {
    if (map.length <= maxEntries) return;
    final entries = map.entries.toList(growable: false);
    entries.sort((a, b) => a.value.cachedAt.compareTo(b.value.cachedAt));
    final extra = map.length - maxEntries;
    for (var i = 0; i < extra; i++) {
      map.remove(entries[i].key);
    }
  }

  Future<void> updatePart(Part p) async {
    try {
      debugPrint('AppState.updatePart: start id=${p.id}');
      if (_usingLocalData || _partRepo == null) {
        debugPrint('updatePart skipped (using local data).');
        return;
      }
      await _partRepo!.updatePart(p);
      debugPrint('AppState.updatePart: success');
    } catch (e) {
      debugPrint('updatePart error: $e');
    }
  }

  Future<void> deletePart(String id) async {
    try {
      if (_usingLocalData || _partRepo == null) {
        debugPrint('deletePart skipped (using local data).');
        return;
      }
      await _partRepo!.deletePart(id);
    } catch (e) {
      debugPrint('deletePart error: $e');
      rethrow;
    }
  }

  // Auctions CRUD
  Future<void> addAuction(Auction a) async {
    try {
      if (_usingLocalData || _auctionRepo == null) {
        debugPrint('addAuction skipped (using local data).');
        return;
      }
      await _auctionRepo!.addAuction(a);
    } catch (e) {
      debugPrint('addAuction error: $e');
    }
  }

  /// Real-time stream for a single auction document
  Stream<Auction?> streamAuctionById(String id) {
    try {
      if (_usingLocalData || _auctionRepo == null) {
        // Local fallback: emit the item from in-memory list and keep emitting updates when list changes.
        // For simplicity in local mode, just return a single-value stream.
        try {
          final a = _auctions.firstWhere((e) => e.id == id);
          return Stream<Auction?>.value(a);
        } catch (_) {
          return const Stream<Auction?>.empty();
        }
      }
      return _auctionRepo!.streamAuctionById(id);
    } catch (e) {
      debugPrint('streamAuctionById("$id") error: $e');
      return const Stream<Auction?>.empty();
    }
  }

  Future<void> updateAuction(Auction a) async {
    try {
      if (_usingLocalData || _auctionRepo == null) {
        debugPrint('updateAuction skipped (using local data).');
        return;
      }
      await _auctionRepo!.updateAuction(a);
    } catch (e) {
      debugPrint('updateAuction error: $e');
    }
  }

  Future<void> deleteAuction(String id) async {
    try {
      if (_usingLocalData || _auctionRepo == null) {
        debugPrint('deleteAuction skipped (using local data).');
        return;
      }
      await _auctionRepo!.deleteAuction(id);
    } catch (e) {
      debugPrint('deleteAuction error: $e');
      rethrow;
    }
  }

  /// Place a bid with backend validation and transaction
  Future<void> placeBid({required String auctionId, required double value}) async {
    try {
      if (_usingLocalData || _auctionRepo == null) {
        // Local mode: update in-memory state to simulate real-time behavior
        final idx = _auctions.indexWhere((e) => e.id == auctionId);
        if (idx >= 0) {
          final current = _auctions[idx].currentBid;
          final isFirstBid = _auctions[idx].bidCount <= 0 && ((_auctions[idx].lastBidderId ?? '').trim().isEmpty);
          final ok = isFirstBid ? (value >= current) : (value > current);
          if (ok) {
            _auctions[idx] = _auctions[idx].copyWith(
              currentBid: value,
              bidCount: _auctions[idx].bidCount + 1,
            );
            // Track this auction as part of user's bids in local mode
            final uid = _currentUser.id;
            if (uid.isNotEmpty) {
              _myBidAuctionIdsFromBids = {..._myBidAuctionIdsFromBids, auctionId};
            }
            notifyListeners();
          }
        }
        return;
      }
      // Business rule: apenas usuários logados podem dar lances (sem anônimo)
      final authUser = auth.FirebaseAuth.instance.currentUser;
      if (authUser == null || (authUser.isAnonymous)) {
        debugPrint('placeBid blocked: user not logged in or anonymous');
        throw StateError('login-required');
      }
      final uid = authUser.uid;
      final bidderName = (_currentUser.name).trim().isNotEmpty
          ? _currentUser.name.trim()
          : (authUser.displayName ?? '').trim();
      await _auctionRepo!.placeBid(auctionId: auctionId, bidValue: value, bidderId: uid, bidderName: bidderName);
      // No need to manually add to _myBidAuctionIds; Firestore listener will pick it up
    } catch (e) {
      debugPrint('AppState.placeBid failed: $e');
      rethrow;
    }
  }

  void _listenParts() {
    if (_partRepo == null) return;
    _partsLoading = true;
    // Reduz o tamanho do primeiro lote para acelerar o primeiro paint no Web
    _partsStream = _partRepo!.streamParts(limit: 60);
    _partsStream!.listen((list) {
      _parts = list;
      if (_partsLoading) _partsLoading = false;
      debugPrint('Parts stream update: count=${list.length}');
      // Sync featured fallback with live list when available
      try {
        if (_featuredPartId != null) {
          final id = _featuredPartId!;
          final exists = _parts.any((p) => p.id == id);
          if (exists) {
            _featuredDirectPart = null; // prefer list-backed instance
          }
        }
      } catch (_) {}
      // Debug specific item reported by user: title contains "fabio"
      try {
        for (final p in list) {
          final t = p.title.toLowerCase();
          if (t.contains('fabio')) {
            final url = p.imageUrl;
            final short = url.isEmpty ? '(empty)' : (url.length > 80 ? url.substring(0, 80) + '…' : url);
            debugPrint('Debug(Fabio): part id=${p.id} title="${p.title}" imageUrl=$short');
          }
        }
      } catch (_) {}
      notifyListeners();
    }, onError: (e) {
      debugPrint('Parts stream error: $e');
      _handleFirestoreStreamError(e, source: 'parts');
    });
  }

  void _listenAuctions() {
    if (_auctionRepo == null) return;
    _auctionsLoading = true;
    // Reduz o tamanho do primeiro lote para acelerar o primeiro paint no Web
    _auctionsStream = _auctionRepo!.streamAuctions(limit: 60);
    _auctionsStream!.listen((list) {
      _auctions = list;
      if (_auctionsLoading) _auctionsLoading = false;
      // Ensure my bids include auctions where I am a participant (unioned with bids stream)
      _recomputeMyBidAuctionsFromParticipants();

      // In-app notification fallbacks (no Cloud Functions required):
      // - outbid: detect when current user was leader and someone else becomes leader.
      // - winner: detect when auction ends and current user is the lastBidderId.
      _maybeCreateOutbidNotifications(list);

      // Fallback: if an auction ended and the current user is the winner, ensure we
      // create the "you won" notification (with Pix deep-link info) even if the
      // user wasn't on the auction detail page when it ended.
      _maybeCreateWinnerNotifications(list);

      notifyListeners();
    }, onError: (e) {
      debugPrint('Auctions stream error: $e');
      _handleFirestoreStreamError(e, source: 'auctions');
    });
  }

  // Tracks the previous leader per auction so we can detect outbid transitions.
  final Map<String, String> _lastLeaderByAuction = <String, String>{};
  final Set<String> _handledOutbids = <String>{};

  void _maybeCreateOutbidNotifications(List<Auction> auctions) {
    try {
      if (_usingLocalData) return;
      final user = auth.FirebaseAuth.instance.currentUser;
      if (user == null || user.isAnonymous) return;
      final uid = user.uid;
      if (uid.isEmpty) return;

      for (final a in auctions) {
        final currentLeader = (a.lastBidderId ?? '').trim();
        final previousLeader = (_lastLeaderByAuction[a.id] ?? '').trim();

        // Update cache early to avoid repeated triggers on rebuilds.
        _lastLeaderByAuction[a.id] = currentLeader;

        if (a.isEnded) continue;
        if (previousLeader.isEmpty) continue;

        // If I was the leader and now someone else is leader, I was outbid.
        if (previousLeader == uid && currentLeader.isNotEmpty && currentLeader != uid) {
          final key = 'outbid_${a.id}_${a.bidCount}_$uid';
          if (_handledOutbids.contains(key)) continue;
          _handledOutbids.add(key);
          _createOutbidNotificationBestEffort(auction: a, userId: uid);
        }
      }
    } catch (e) {
      debugPrint('AppState: _maybeCreateOutbidNotifications failed: $e');
    }
  }

  Future<void> _createOutbidNotificationBestEffort({required Auction auction, required String userId}) async {
    try {
      final notifId = 'outbid_${auction.id}_${auction.bidCount}_$userId';
      final ref = FirebaseFirestore.instance.collection(FirestorePaths.notifications).doc(notifId);
      final localCreatedAt = Timestamp.now();

      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(ref);
        if (snap.exists) return;
        tx.set(ref, {
          'type': 'auction',
          'kind': 'outbid',
          'audience': 'user',
          'userId': userId,
          'title': 'Seu lance foi superado',
          'body': 'Outro participante deu um lance maior em "${auction.title}". Dê um novo lance!',
          'auctionId': auction.id,
          if (auction.imageUrl.isNotEmpty) 'imageUrl': auction.imageUrl,
          'route': '/auction/${auction.id}',
          'createdAt': localCreatedAt,
          'createdAtServer': FieldValue.serverTimestamp(),
        });
      });

      // Optional local OS notification as nudge (safe no-op on Web).
      try {
        await NotificationsService.instance.showLocalNotificationNow(
          title: 'Seu lance foi superado',
          body: 'Abra o leilão "${auction.title}" para dar um novo lance.',
          route: '/auction/${auction.id}',
        );
      } catch (e) {
        debugPrint('AppState: local notification for outbid failed: $e');
      }
    } catch (e) {
      debugPrint('AppState: _createOutbidNotificationBestEffort failed: $e');
    }
  }

  void _maybeCreateWinnerNotifications(List<Auction> auctions) {
    try {
      if (_usingLocalData) return;
      final user = auth.FirebaseAuth.instance.currentUser;
      if (user == null || user.isAnonymous) return;
      final uid = user.uid;
      if (uid.isEmpty) return;

      for (final a in auctions) {
        if (!a.isEnded) continue;
        final winnerId = (a.lastBidderId ?? '').trim();
        if (winnerId.isEmpty) continue;
        if (winnerId != uid) continue;

        final key = '${a.id}_$uid';
        if (_handledAuctionWins.contains(key)) continue;
        _handledAuctionWins.add(key);
        _createWinnerNotificationBestEffort(auction: a, winnerId: uid);
      }
    } catch (e) {
      debugPrint('AppState: _maybeCreateWinnerNotifications failed: $e');
    }
  }

  Future<void> _createWinnerNotificationBestEffort({required Auction auction, required String winnerId}) async {
    try {
      final notifId = 'auction_win_${auction.id}_$winnerId';
      final ref = FirebaseFirestore.instance.collection(FirestorePaths.notifications).doc(notifId);

      // Use a concrete timestamp to avoid disappearing docs in orderBy('createdAt')
      // queries while serverTimestamp is still pending.
      final localCreatedAt = Timestamp.now();

      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(ref);
        if (snap.exists) return;
        tx.set(ref, {
          'type': 'auction',
          'kind': 'auction_won',
          'audience': 'user',
          'userId': winnerId,
          'title': 'Você venceu o leilão! 🏁',
          'body': 'Parabéns! Você venceu "${auction.title}". Toque para pagar via Pix.',
          'auctionId': auction.id,
          'payTitle': 'Leilão: ${auction.title}',
          'total': auction.currentBid,
          if (auction.imageUrl.isNotEmpty) 'imageUrl': auction.imageUrl,
          if ((auction.partId ?? '').isNotEmpty) 'partId': auction.partId,
          'createdAt': localCreatedAt,
          'createdAtServer': FieldValue.serverTimestamp(),
        });
      });

      // Local OS notification as an extra nudge (safe no-op on Web).
      try {
        await NotificationsService.instance.showLocalNotificationNow(
          title: 'Você venceu o leilão!',
          body: 'Finalize o pagamento via Pix para "${auction.title}".',
          route: '/notifications',
        );
      } catch (e) {
        debugPrint('AppState: local notification for auction win failed: $e');
      }
    } catch (e) {
      debugPrint('AppState: _createWinnerNotificationBestEffort failed: $e');
    }
  }

  void _listenFeatured() {
    try {
      _featuredSub?.cancel();
      _featuredAltSub?.cancel();
      _featuredLoading = true;
      _featuredPermissionDenied = false;
      // Primary path
      _featuredSub = FirebaseFirestore.instance
          .collection(FirestorePaths.appConfig)
          .doc('daily_deal')
          .snapshots()
          .listen((doc) async {
        try {
          debugPrint('[featured] primary update exists=${doc.exists}');
          if (!doc.exists) {
            // Only clear if current source is primary
            if (!_featuredFromAlt) {
              _featuredPartId = null;
              _featuredDirectPart = null;
            }
            _featuredLoading = false;
            notifyListeners();
            return;
          }
          final data = doc.data() ?? <String, dynamic>{};
          final id = (data['partId'] as String?)?.trim();
          debugPrint('[featured] primary partId=$id');
          _featuredFromAlt = false; // primary always takes precedence
          _featuredPartId = (id != null && id.isNotEmpty) ? id : null;
          _featuredDirectPart = null;
          if (_featuredPartId != null) {
            final inList = _parts.any((p) => p.id == _featuredPartId);
            if (!inList) {
              final p = await fetchPartById(_featuredPartId!);
              if (p == null) {
                debugPrint('[featured] primary: fetchPartById returned null for $_featuredPartId');
              }
              _featuredDirectPart = p;
            }
          }
          _featuredLoading = false;
          notifyListeners();
        } catch (e) {
          debugPrint('_listenFeatured primary parse error: $e');
          _featuredLoading = false;
          notifyListeners();
        }
      }, onError: (e) {
        debugPrint('Featured stream error (primary): $e');
        final msg = e.toString().toLowerCase();
        if (msg.contains('permission-denied') || msg.contains('missing or insufficient permissions')) {
          _featuredPermissionDenied = true;
          _startFeaturedFunctionFallback();
        } else {
          _featuredLoading = false;
          notifyListeners();
        }
      });

      // Alternate path: common mistake is camelCase doc id
      _featuredAltSub = FirebaseFirestore.instance
          .collection(FirestorePaths.appConfig)
          .doc('dailyDeal')
          .snapshots()
          .listen((doc) async {
        try {
          debugPrint('[featured] alt update exists=${doc.exists}');
          if (!doc.exists) {
            if (_featuredFromAlt) {
              _featuredPartId = null;
              _featuredDirectPart = null;
              _featuredFromAlt = false;
              notifyListeners();
            }
            return;
          }
          final data = doc.data() ?? <String, dynamic>{};
          final id = (data['partId'] as String?)?.trim();
          debugPrint('[featured] alt partId=$id');
          // Only set from alt if primary hasn't set anything or if current source is alt
          if ((_featuredPartId == null) || _featuredFromAlt) {
            _featuredFromAlt = true;
            _featuredPartId = (id != null && id.isNotEmpty) ? id : null;
            _featuredDirectPart = null;
            if (_featuredPartId != null) {
              final inList = _parts.any((p) => p.id == _featuredPartId);
              if (!inList) {
                final p = await fetchPartById(_featuredPartId!);
                if (p == null) {
                  debugPrint('[featured] alt: fetchPartById returned null for $_featuredPartId');
                }
                _featuredDirectPart = p;
              }
            }
            _featuredLoading = false;
            notifyListeners();
          }
        } catch (e) {
          debugPrint('_listenFeatured alt parse error: $e');
        }
      }, onError: (e) {
        debugPrint('Featured stream error (alt): $e');
        final msg = e.toString().toLowerCase();
        if (msg.contains('permission-denied') || msg.contains('missing or insufficient permissions')) {
          _featuredPermissionDenied = true;
          _startFeaturedFunctionFallback();
        }
      });
    } catch (e) {
      debugPrint('_listenFeatured failed: $e');
      _featuredLoading = false;
      notifyListeners();
    }
  }

  void _startFeaturedFunctionFallback() {
    // Fetch once immediately and then poll occasionally for updates.
    _fetchFeaturedViaFunction();
    _featuredPoll ??= Timer.periodic(const Duration(seconds: 45), (_) => _fetchFeaturedViaFunction(silent: true));
  }

  Future<void> _fetchFeaturedViaFunction({bool silent = false}) async {
    try {
      final functions = fbfn.FirebaseFunctions.instanceFor(region: 'southamerica-east1');
      final callable = functions.httpsCallable('getDailyDeal');
      final resp = await callable.call(<String, dynamic>{});
      final data = Map<String, dynamic>.from(resp.data as Map);
      final String? id = (data['partId'] as String?)?.trim();
      final Map<String, dynamic>? partJson = data['part'] is Map ? Map<String, dynamic>.from(data['part'] as Map) : null;
      debugPrint('[featured] function result partId=$id partFromFn=${partJson != null}');
      _featuredPartId = (id != null && id.isNotEmpty) ? id : null;
      _featuredFromAlt = false;
      if (_featuredPartId == null) {
        _featuredDirectPart = null;
      } else {
        // If provided, build a Part from server; otherwise try to fetch directly
        if (partJson != null) {
          try {
            _featuredDirectPart = Part(
              id: partJson['id'] as String? ?? _featuredPartId!,
              title: partJson['title'] as String? ?? '',
              description: partJson['description'] as String? ?? '',
              price: (partJson['price'] is num) ? (partJson['price'] as num).toDouble() : 0,
              imageUrl: partJson['imageUrl'] as String? ?? '',
              sellerName: partJson['sellerName'] as String? ?? 'Vendedor',
              condition: (() {
                final c = (partJson['condition'] as String? ?? 'used');
                switch (c) {
                  case 'newPart':
                  case 'new':
                    return ItemCondition.newPart;
                  case 'refurbished':
                    return ItemCondition.refurbished;
                  default:
                    return ItemCondition.used;
                }
              })(),
              category: partJson['category'] as String? ?? 'Outros',
              stock: AppState._parseStock(partJson['stock']),
            );
          } catch (e) {
            debugPrint('[featured] function part parse failed: $e');
            _featuredDirectPart = await fetchPartById(_featuredPartId!);
          }
        } else {
          _featuredDirectPart = await fetchPartById(_featuredPartId!);
        }
      }
      _featuredLoading = false;
      if (!silent) notifyListeners(); else notifyListeners();
    } catch (e) {
      debugPrint('_fetchFeaturedViaFunction failed: $e');
      _featuredLoading = false;
      notifyListeners();
    }
  }

  Future<void> setFeaturedPart(String partId) async {
    try {
      await FirebaseFirestore.instance
          .collection(FirestorePaths.appConfig)
          .doc('daily_deal')
          .set({
        'partId': partId,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      debugPrint('Featured set to partId=$partId');
    } catch (e) {
      debugPrint('setFeaturedPart direct write failed: $e');
      // Fallback: call Cloud Function with admin privileges when rules block direct writes
      try {
        final msg = e.toString().toLowerCase();
        final isPerm = msg.contains('permission-denied') || msg.contains('insufficient permissions');
        if (!isPerm) rethrow; // if it's another error, propagate
        final functions = fbfn.FirebaseFunctions.instanceFor(region: 'southamerica-east1');
        final callable = functions.httpsCallable('setDailyDeal');
        await callable.call(<String, dynamic>{'partId': partId});
        debugPrint('setFeaturedPart: updated via Cloud Function setDailyDeal');
        // Refresh local cache via function in case the stream is blocked by rules
        if (_featuredPermissionDenied) {
          await _fetchFeaturedViaFunction();
        }
      } catch (fnErr) {
        debugPrint('setFeaturedPart fallback failed: $fnErr');
        rethrow;
      }
    }
  }

  Future<void> clearFeatured() async {
    try {
      await FirebaseFirestore.instance
          .collection(FirestorePaths.appConfig)
          .doc('daily_deal')
          .delete();
      debugPrint('Featured cleared');
    } catch (e) {
      debugPrint('clearFeatured direct delete failed: $e');
      // Fallback: call Cloud Function with admin privileges when rules block direct writes
      try {
        final msg = e.toString().toLowerCase();
        final isPerm = msg.contains('permission-denied') || msg.contains('insufficient permissions');
        if (!isPerm) rethrow; // if it's another error, propagate
        final functions = fbfn.FirebaseFunctions.instanceFor(region: 'southamerica-east1');
        final callable = functions.httpsCallable('clearDailyDeal');
        await callable.call(<String, dynamic>{});
        debugPrint('clearFeatured: cleared via Cloud Function clearDailyDeal');
        // Update local state immediately
        _featuredPartId = null;
        _featuredDirectPart = null;
        notifyListeners();
      } catch (fnErr) {
        debugPrint('clearFeatured fallback failed: $fnErr');
        rethrow;
      }
    }
  }

  Future<void> _seedInitialData() async {
    // Sample data seeding to Firebase is now permanently disabled
    debugPrint('_seedInitialData: sample data seeding to Firebase is disabled');
    return;
  }

  Future<void> _initBackend() async {
    try {
      // If Firebase failed to init in main(), apps will be empty on web
      if (Firebase.apps.isEmpty) {
        _switchToLocalData(reason: 'Firebase not initialized (apps empty)');
        return;
      }

      // Backend available → set up repositories and listeners
      _partRepo = PartRepository(FirebaseFirestore.instance);
      _auctionRepo = AuctionRepository(FirebaseFirestore.instance);
      _listenParts();
      _listenAuctions();
      _listenFeatured();
      await _seedInitialData();
      debugPrint('Backend initialized with Firestore.');
    } catch (e) {
      debugPrint('Backend init failed, using local data: $e');
      _switchToLocalData(reason: 'Exception during backend init');
    }
  }

  void _switchToLocalData({required String reason}) {
    _usingLocalData = true;
    _partsLoading = false;
    _auctionsLoading = false;
    if (!AppConfig.disableMockData) {
      _currentUser = MockData.currentUser;
      _parts = List<Part>.from(MockData.parts);
      _auctions = List<Auction>.from(MockData.auctions);
      debugPrint('Switched to local mock data: $reason');
    } else {
      // Keep default guest and empty lists when mock is disabled
      debugPrint('Local data mode without mock (disabled by AppConfig): $reason');
    }
    notifyListeners();
  }

  /// Handle Firestore stream errors by gracefully degrading to local data.
  /// This is especially important for permission-denied or rules-related errors,
  /// so the UI doesn't look empty.
  void _handleFirestoreStreamError(Object e, {required String source}) {
    try {
      final msg = e.toString().toLowerCase();
      final isPermission = msg.contains('permission-denied') || msg.contains('missing or insufficient permissions');
      if (isPermission) {
        _switchToLocalData(reason: 'Firestore $source stream blocked by rules');
        return;
      }
      // For any other error, at least stop loading spinners to avoid "empty forever"
      if (source == 'parts' && _partsLoading) _partsLoading = false;
      if (source == 'auctions' && _auctionsLoading) _auctionsLoading = false;
      notifyListeners();
    } catch (err) {
      debugPrint('Failed to handle stream error for $source: $err');
    }
  }

  // Helpers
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

class _Cached<T> {
  const _Cached({required this.value, required this.cachedAt});
  final T value;
  final DateTime cachedAt;
}

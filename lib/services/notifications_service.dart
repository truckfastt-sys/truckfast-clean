import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_app_badger/flutter_app_badger.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/config/app_keys.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:truckfastapp/utils/platform_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:truckfastapp/config/app_config.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// NotificationsService
/// - Requests notification permission
  /// - Subscribes users to global announcement topics
/// - Handles foreground messages and taps to open the notifications page
class NotificationsService {
  NotificationsService._();
  static final NotificationsService instance = NotificationsService._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();

  static const String _kAndroidChannelId = 'truckfast_high_importance';
  static const String _kAndroidChannelName = 'TruckFast Alerts';
  static const String _kAndroidChannelDescription = 'Notificações importantes do TruckFast (leilões, pedidos e avisos).';

  bool _initialized = false;
  bool _localReady = false;
  bool _notificationsFeedAttached = false;
  bool _backendBadgeListenerAttached = false;
  // For foreground snackbar gating (latest shown notification time)
  DateTime? _lastSeenCreatedAt;
  // For UI badges: last time user opened/cleared notifications
  DateTime? _lastSeenForBadge;
  // Public unread counter for UI badges
  final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);
  // Whether the current user is an admin. Loaded from Firestore users/{uid}.isAdmin
  bool _isAdmin = false;

  // Optional VAPID key for Web Push (configure via --dart-define)
  // Example: flutter run -d chrome --dart-define=FCM_VAPID_KEY=YOUR_PUBLIC_VAPID_KEY
  static const String _kFcmVapidKey = String.fromEnvironment('FCM_VAPID_KEY', defaultValue: '');

  Stream<auth.User?>? _authStream;
  bool _tokenRefreshAttached = false;
  String? _lastSavedToken;
  String? _lastAuthedUid;
  Timer? _tokenRetryTimer;
  int _tokenRetryAttempts = 0;
  String? _installationId;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ordersListenerSub;
  final Set<String> _orderIdsAlreadyUpgraded = <String>{};

  String _prefsKeyForUser(String uid) => 'notifications_last_seen_$uid';
  static const String _kPrefsInstallationId = 'notifications_installation_id';

  Future<String> _getOrCreateInstallationId() async {
    if (_installationId != null && _installationId!.trim().isNotEmpty) return _installationId!;
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = (prefs.getString(_kPrefsInstallationId) ?? '').trim();
      if (existing.isNotEmpty) {
        _installationId = existing;
        return existing;
      }
      final rnd = Random.secure();
      final bytes = List<int>.generate(18, (_) => rnd.nextInt(256));
      final created = base64UrlEncode(bytes).replaceAll('=', '');
      await prefs.setString(_kPrefsInstallationId, created);
      _installationId = created;
      return created;
    } catch (e) {
      debugPrint('NotificationsService: installation id create/read failed: $e');
      // Fall back to a volatile value (won't persist across restarts).
      final rnd = Random();
      final created = '${DateTime.now().millisecondsSinceEpoch}_${rnd.nextInt(1 << 32)}';
      _installationId = created;
      return created;
    }
  }

  Future<void> _loadLastSeenForBadgeFromStorage() async {
    try {
      final uid = auth.FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final millis = prefs.getInt(_prefsKeyForUser(uid));
      if (millis != null) {
        _lastSeenForBadge = DateTime.fromMillisecondsSinceEpoch(millis);
        debugPrint('NotificationsService: loaded lastSeenForBadge=${_lastSeenForBadge!.toIso8601String()}');
      } else {
        debugPrint('NotificationsService: no stored lastSeenForBadge');
      }
    } catch (e) {
      debugPrint('NotificationsService: load lastSeenForBadge failed: $e');
    }
  }

  Future<void> _persistLastSeenForBadge() async {
    try {
      final uid = auth.FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty || _lastSeenForBadge == null) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefsKeyForUser(uid), _lastSeenForBadge!.millisecondsSinceEpoch);
      debugPrint('NotificationsService: persisted lastSeenForBadge=${_lastSeenForBadge!.toIso8601String()}');
    } catch (e) {
      debugPrint('NotificationsService: persist lastSeenForBadge failed: $e');
    }
  }

  Future<void> initialize(BuildContext rootContext) async {
    if (!AppConfig.enablePushNotifications) {
      debugPrint('NotificationsService.initialize() skipped (push disabled).');
      return;
    }
    if (_initialized) return;
    _initialized = true;
    try {
      debugPrint('NotificationsService.initialize() start');

      // Keep FCM auto-init enabled whenever possible.
      try { await _messaging.setAutoInitEnabled(true); } catch (_) {}

      // iOS/Android: ask permission; Web: will prompt via the browser
      AuthorizationStatus? authorizationStatus;
      try {
        final settings = await _messaging.requestPermission(alert: true, badge: true, sound: true, provisional: false);
        authorizationStatus = settings.authorizationStatus;
        debugPrint('FCM permission: ${settings.authorizationStatus}');
      } catch (e) {
        debugPrint('Notification permission request failed: $e');
      }

      // iOS: allow notifications to be presented while app is in foreground.
      // This is required for APNs banners when using the system UI.
      // (We still show a local notification as a fallback.)
      if (!kIsWeb && isIOS) {
        try {
          await _messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
          debugPrint('iOS foreground notification presentation options set.');
        } catch (e) {
          debugPrint('iOS setForegroundNotificationPresentationOptions failed: $e');
        }
      }

      // Android 13+: request OS notification permission for local notifications plugin as well.
      // FirebaseMessaging.requestPermission covers FCM; this covers local notifications fallback.
      if (!kIsWeb && isAndroid) {
        try {
          final androidLocal = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
          final granted = await androidLocal?.requestNotificationsPermission();
          debugPrint('Android local notifications permission: ${granted == true ? 'granted' : 'not granted/unknown'}');
        } catch (e) {
          debugPrint('Android local notifications permission request failed: $e');
        }
      }

      // Android/iOS only: initialize local notifications (foreground display)
      // On Web this package is not supported and can throw runtime errors, so skip entirely.
       if (!kIsWeb && isMobile) {
        try {
          const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
          // iOS requires DarwinInitializationSettings for proper permissions/categories handling
          const iosInit = DarwinInitializationSettings(
            requestSoundPermission: false, // permissions are requested via FCM above
            requestBadgePermission: false,
            requestAlertPermission: false,
          );
          const initSettings = InitializationSettings(android: androidInit, iOS: iosInit);
            await _local.initialize(initSettings, onDidReceiveNotificationResponse: (resp) {
             final payload = resp.payload;
             if (payload == null || payload.trim().isEmpty) {
               _openNotifications(rootContext);
               return;
             }
             try {
               final decoded = jsonDecode(payload);
               if (decoded is Map<String, dynamic>) {
                 final route = (decoded['route'] as String?)?.trim();
                 final data = decoded['data'] as Map<String, dynamic>?;
                 _navigateFromRoute(rootContext, route: route, data: data);
                 return;
               }
             } catch (e) {
               debugPrint('Local notification payload decode failed: $e');
             }
             _openNotifications(rootContext);
           });

            _localReady = true;

           // Create Android channel (required for Android 8+).
           try {
             final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
             await android?.createNotificationChannel(
               const AndroidNotificationChannel(
                 _kAndroidChannelId,
                 _kAndroidChannelName,
                 description: _kAndroidChannelDescription,
                 importance: Importance.max,
               ),
             );
             debugPrint('Android notification channel ensured: $_kAndroidChannelId');
           } catch (e) {
             debugPrint('Android notification channel creation failed: $e');
           }
          debugPrint('Local notifications initialized (mobile).');
        } catch (e) {
          debugPrint('Local notifications init skipped/failed: $e');
           _localReady = false;
        }
      } else {
        debugPrint('Web detected: skipping local notifications initialization.');
         _localReady = false;
      }

      // Attach auth listener to keep token synced whenever the user logs in/out.
      // Also (re)subscribe to the per-user topic when the user changes.
      _authStream ??= auth.FirebaseAuth.instance.authStateChanges();
      _authStream!.listen((user) async {
        final uid = user?.uid;
        debugPrint('NotificationsService: authStateChanges user=$uid');
        await _handleUserChanged(uid);
      });

      // Load admin flag from Firestore to enable admin-only notifications in feed
      try {
        final uid = auth.FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) {
          final userDoc = await FirebaseFirestore.instance.collection(FirestorePaths.users).doc(uid).get();
          final data = userDoc.data();
          final authEmail = auth.FirebaseAuth.instance.currentUser?.email?.toLowerCase() ?? '';
          final docAdmin = (data != null ? (data['isAdmin'] as bool?) : null) ?? false;
          // Backward-compatible fallback: hardcoded admin email
          _isAdmin = docAdmin || authEmail == 'truckfastt@gmail.com';
          debugPrint('NotificationsService: isAdmin=$_isAdmin');
        }
      } catch (e) {
        debugPrint('NotificationsService: failed to load admin flag: $e');
      }

      // Subscribe everyone to announcement topics
      // Note: Topic subscription is not supported on Web by FCM JS SDK. Guard to avoid silent failures.
      if (!kIsWeb) {
        try {
          // New global topic for any new announcement (marketplace or auction)
          await _messaging.subscribeToTopic('announcements');
          debugPrint('Subscribed to FCM topic: announcements');
          // Backward compatibility: keep listening to legacy topic used previously
          await _messaging.subscribeToTopic('auctions');
          debugPrint('Subscribed to FCM topic: auctions (compat)');
          // Per-user topic is handled in _handleUserChanged so it also works when user logs in later.
        } catch (e) {
          debugPrint('Topic subscription failed: $e');
        }
      } else {
        debugPrint('Web detected: skipping subscribeToTopic (not supported on Web).');
      }

      // Handle messages while app is in foreground
      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        debugPrint('FCM onMessage: ${message.messageId} data=${message.data}');
        final title = message.notification?.title ?? 'Nova notificação';
        final body = message.notification?.body ?? '';

        // If backend provided an absolute badge count, apply it.
        // iOS may apply it automatically when delivered by APNs, but this keeps
        // the badge consistent while the app is foreground.
        final badgeFromData = int.tryParse((message.data['badgeCount'] as String?) ?? '');
        if (badgeFromData != null) {
          try {
            await _setAppIconBadge(badgeFromData);
          } catch (e) {
            debugPrint('Apply badgeCount from push failed: $e');
          }
        }

        if (!kIsWeb && isMobile) {
          try {
            const androidDetails = AndroidNotificationDetails(
              _kAndroidChannelId,
              _kAndroidChannelName,
              channelDescription: _kAndroidChannelDescription,
              importance: Importance.max,
              priority: Priority.high,
            );
            final iosDetails = badgeFromData != null ? DarwinNotificationDetails(badgeNumber: badgeFromData) : const DarwinNotificationDetails();
            final details = NotificationDetails(android: androidDetails, iOS: iosDetails);
            final payload = jsonEncode({
              'route': (message.data['route'] as String?) ?? '',
              'data': message.data,
            });
            // Use messageId hash when available to avoid overwriting visible notifications.
            final id = (message.messageId ?? DateTime.now().millisecondsSinceEpoch.toString()).hashCode;
            await _local.show(id, title, body, details, payload: payload);
          } catch (e) {
            debugPrint('Local notification show failed: $e');
            _showSnackBar(rootContext, title, body);
          }
        } else {
          // Web fallback: show a snackbar since web foreground notifications may not display
          _showSnackBar(rootContext, title, body);
        }
      });

      // When app opened from a notification
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        debugPrint('FCM onMessageOpenedApp: ${message.messageId}');
        _handleRemoteMessageTap(rootContext, message);
      });

      // If the app was launched by tapping a notification
      try {
        final initial = await _messaging.getInitialMessage();
        if (initial != null) {
          debugPrint('FCM getInitialMessage: ${initial.messageId}');
          _handleRemoteMessageTap(rootContext, initial);
        }
      } catch (e) {
        debugPrint('FCM getInitialMessage failed: $e');
      }

      // Keep user tokens updated over time.
      if (!_tokenRefreshAttached) {
        _tokenRefreshAttached = true;
        _messaging.onTokenRefresh.listen((t) {
          debugPrint('FCM token refreshed: ${t.isNotEmpty ? 'len=${t.length}' : '(empty)'}');
          _syncTokenToFirestore(token: t);
        });
      }

      // Try to get a token (useful for debugging). On web, only if permission granted.
      await _ensureTokenAcquiredAndSynced(authorizationStatus: authorizationStatus);

      // Load last seen timestamp for badge from storage (before attaching listeners)
      await _loadLastSeenForBadgeFromStorage();

      // Fallback channel (works on Web too): listen to Firestore notifications feed
      // We attach a live listener to the latest notification and surface a snackbar for new items.
      // This ensures users see the "bell" message even if push is unavailable on the current platform.
      _attachNotificationsFeedListener(rootContext);
      // Also attach unread counter listener used by UI badges
      _attachUnreadCounterListener();
      // Also sync app icon badge from backend `users/{uid}.badgeCount` (useful when push sets it).
      _attachBackendBadgeCountListener();
      // Ensure app icon badge starts clean until the counter computes
      try { await _setAppIconBadge(0); } catch (_) {}

      // Re-sync token when app resumes (common iOS case: token becomes available after APNs registration)
      try {
        WidgetsBinding.instance.addObserver(_NotificationsLifecycleObserver(onResumed: () {
          debugPrint('NotificationsService: app resumed -> ensure token sync');
          _ensureTokenAcquiredAndSynced();
        }));
      } catch (e) {
        debugPrint('NotificationsService: lifecycle observer attach failed: $e');
      }
    } catch (e) {
      debugPrint('NotificationsService initialize failed: $e');
    }
  }

  /// Shows an OS-level local notification immediately (Android/iOS).
  ///
  /// Safe no-op on Web or when local notifications aren't initialized.
  /// Use this for important user feedback like “Compra finalizada”.
  Future<void> showLocalNotificationNow({
    required String title,
    required String body,
    String route = '/notifications',
  }) async {
    try {
      if (kIsWeb) return;
      if (!isMobile) return;
      if (!_localReady) {
        debugPrint('NotificationsService.showLocalNotificationNow skipped (local not ready).');
        return;
      }

      final payload = jsonEncode({'route': route, 'data': <String, dynamic>{}});
      const androidDetails = AndroidNotificationDetails(
        _kAndroidChannelId,
        _kAndroidChannelName,
        channelDescription: _kAndroidChannelDescription,
        importance: Importance.max,
        priority: Priority.high,
      );
      // iOS badgeNumber is absolute; best-effort: use unreadCount+1.
      final nextBadge = (unreadCount.value + 1).clamp(0, 9999);
      final iosDetails = DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true, badgeNumber: nextBadge);
      final details = NotificationDetails(android: androidDetails, iOS: iosDetails);

      // Use a stable id derived from time to avoid overwriting previous ones.
      final id = DateTime.now().millisecondsSinceEpoch.remainder(1 << 31);
      await _local.show(id, title, body, details, payload: payload);

      // Mirror to app icon badge too.
      await _setAppIconBadge(nextBadge);
    } catch (e) {
      debugPrint('NotificationsService.showLocalNotificationNow failed: $e');
    }
  }

  Future<void> _ensureTokenAcquiredAndSynced({AuthorizationStatus? authorizationStatus}) async {
    if (!AppConfig.enablePushNotifications) return;
    final webDenied = kIsWeb && authorizationStatus != null && authorizationStatus != AuthorizationStatus.authorized;
    if (webDenied) {
      debugPrint('Web detected: skipping FCM getToken (permission not granted).');
      return;
    }

    try {
      if (!kIsWeb && isIOS) {
        try {
          final apns = await _messaging.getAPNSToken();
          debugPrint('APNs token: ${apns == null || apns.isEmpty ? '(null/empty)' : 'len=${apns.length}'}');
        } catch (e) {
          debugPrint('getAPNSToken failed: $e');
        }
      }

      final vapid = _kFcmVapidKey.trim();
      final token = await _messaging.getToken(vapidKey: kIsWeb && vapid.isNotEmpty ? vapid : null);
      final t = (token ?? '').trim();

      if (t.isEmpty) {
        debugPrint('FCM token is null/empty. Scheduling retry (attempt ${_tokenRetryAttempts + 1}).');
        _scheduleTokenRetry();
        return;
      }

      debugPrint('FCM token acquired: len=${t.length}');
      _tokenRetryTimer?.cancel();
      _tokenRetryTimer = null;
      _tokenRetryAttempts = 0;
      await _syncTokenToFirestore(token: t);
    } catch (e) {
      debugPrint('FCM getToken failed: $e');
      _scheduleTokenRetry();
    }
  }

  void _scheduleTokenRetry() {
    if (kIsWeb) return; // retries are mainly for mobile/APNs timing.
    if (_tokenRetryAttempts >= 6) return;
    _tokenRetryAttempts += 1;
    final seconds = (2 * _tokenRetryAttempts).clamp(2, 14);
    _tokenRetryTimer?.cancel();
    _tokenRetryTimer = Timer(Duration(seconds: seconds), () {
      _ensureTokenAcquiredAndSynced();
    });
  }

  Future<void> _handleUserChanged(String? uid) async {
    // Update per-user topic subscription whenever user changes.
    if (!kIsWeb) {
      try {
        final prev = _lastAuthedUid;
        if (prev != null && prev.isNotEmpty && prev != uid) {
          await _messaging.unsubscribeFromTopic('user_$prev');
          debugPrint('Unsubscribed from FCM topic: user_$prev');
        }
        if (uid != null && uid.isNotEmpty && uid != prev) {
          await _messaging.subscribeToTopic('user_$uid');
          debugPrint('Subscribed to FCM topic: user_$uid');
        }
      } catch (e) {
        debugPrint('Per-user topic subscription update failed: $e');
      }
    }
    _lastAuthedUid = uid;

    // If user logged out, clear unread/badge immediately to avoid stale iOS badge.
    if (uid == null || uid.trim().isEmpty) {
      try {
        _lastSeenForBadge = null;
        if (unreadCount.value != 0) unreadCount.value = 0;
        await _setAppIconBadge(0);
      } catch (e) {
        debugPrint('NotificationsService: failed to clear badge on logout: $e');
      }
      return;
    }

    // Keep in-app notification feed consistent with payment confirmations:
    // when an order becomes paid/confirmed, upgrade the previous “Pedido recebido”
    // notification to “Pedido finalizado”.
    _attachOrderFinalizationListener(uid);

    // Best-effort sync token whenever auth changes (login/logout).
    await _ensureTokenAcquiredAndSynced();
  }

  void _attachOrderFinalizationListener(String? uid) {
    try {
      _ordersListenerSub?.cancel();
      _ordersListenerSub = null;
      _orderIdsAlreadyUpgraded.clear();
      if (uid == null || uid.trim().isEmpty) return;

      _ordersListenerSub = FirebaseFirestore.instance
          .collection(FirestorePaths.orders)
          .where('userId', isEqualTo: uid)
          .limit(200)
          .snapshots()
          .listen((snap) {
        for (final doc in snap.docs) {
          final data = doc.data();
          final paymentStatus = (data['paymentStatus'] as String?)?.trim().toLowerCase() ?? '';
          if (!_isPaymentFinal(paymentStatus)) continue;
          if (_orderIdsAlreadyUpgraded.contains(doc.id)) continue;
          _orderIdsAlreadyUpgraded.add(doc.id);
          _upgradeOrderReceivedNotificationToFinalized(
            orderId: doc.id,
            userId: uid,
            orderNumber: (data['orderNumber'] as String?)?.trim(),
            orderTitle: (data['orderTitle'] as String?)?.trim(),
          );
        }
      }, onError: (e) {
        debugPrint('NotificationsService: orders listener failed: $e');
      });
    } catch (e) {
      debugPrint('NotificationsService: attach order finalization listener failed: $e');
    }
  }

  static bool _isPaymentFinal(String status) {
    if (status.isEmpty) return false;
    return status == 'confirmed' || status == 'paid' || status == 'approved' || status == 'completed';
  }

  Future<void> _upgradeOrderReceivedNotificationToFinalized({
    required String orderId,
    required String userId,
    String? orderNumber,
    String? orderTitle,
  }) async {
    try {
      // Avoid composite indexes by querying by orderId only and filtering locally.
      final snap = await FirebaseFirestore.instance
          .collection(FirestorePaths.notifications)
          .where('orderId', isEqualTo: orderId)
          .limit(25)
          .get();
      if (snap.docs.isEmpty) return;

      final number = (orderNumber ?? '').trim();
      final titleText = 'Pedido finalizado ✅';
      final bodyText = [
        if (number.isNotEmpty) 'Pagamento confirmado. Pedido $number finalizado.',
        if ((orderTitle ?? '').trim().isNotEmpty) (orderTitle ?? '').trim(),
      ].join(' ');

      final batch = FirebaseFirestore.instance.batch();
      var touched = 0;
      for (final d in snap.docs) {
        final data = d.data();
        final audience = (data['audience'] as String?) ?? '';
        final uid = (data['userId'] as String?) ?? '';
        if (audience != 'user' || uid != userId) continue;

        // Only upgrade the original “order created / received” notification.
        final kind = (data['kind'] as String?) ?? '';
        final currentTitle = (data['title'] as String?) ?? '';
        final isOrderCreated = kind == 'order_created' || kind.isEmpty;
        final looksLikeReceived = currentTitle.toLowerCase().contains('pedido recebido') || (data['body'] as String?)?.toLowerCase().contains('aguardando confirma') == true;
        if (!isOrderCreated || !looksLikeReceived) continue;

        batch.update(d.reference, {
          'title': titleText,
          'body': bodyText,
          'status': 'finalized',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        touched += 1;
      }
      if (touched == 0) return;
      await batch.commit();
      debugPrint('NotificationsService: upgraded $touched notification(s) for orderId=$orderId');
    } catch (e) {
      debugPrint('NotificationsService: failed to upgrade order notification (orderId=$orderId): $e');
    }
  }

  void _handleRemoteMessageTap(BuildContext context, RemoteMessage message) {
    try {
      final route = (message.data['route'] as String?)?.trim();
      _navigateFromRoute(context, route: route, data: message.data);
    } catch (e) {
      debugPrint('Handle remote message tap failed: $e');
      _openNotifications(context);
    }
  }

  void _navigateFromRoute(BuildContext context, {required String? route, Map<String, dynamic>? data}) {
    var r = route?.trim() ?? '';
    if (r.isEmpty) {
      _openNotifications(context);
      return;
    }
    try {
      // Use go_router; route must be a valid app location like "/notifications".
      if (!r.startsWith('/')) r = '/$r';
      context.push(r);
    } catch (e) {
      debugPrint('Navigation from notification route failed (route=$r, data=$data): $e');
      _openNotifications(context);
    }
  }

  void _openNotifications(BuildContext context) {
    try {
      // Use go_router; avoid Navigator directly
      context.push('/notifications');
    } catch (e) {
      debugPrint('Failed to open notifications page: $e');
    }
  }

  Future<void> _syncTokenToFirestore({String? token}) async {
    if (!AppConfig.enablePushNotifications) return;
    try {
      final uid = auth.FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) {
        debugPrint('FCM token sync skipped: no logged-in user.');
        return;
      }

      final t = (token ?? await _messaging.getToken(vapidKey: kIsWeb && _kFcmVapidKey.trim().isNotEmpty ? _kFcmVapidKey.trim() : null))?.trim() ?? '';
      if (t.isEmpty) {
        debugPrint('FCM token sync skipped: token is empty/null.');
        return;
      }
      if (_lastSavedToken == t) return;
      _lastSavedToken = t;

      final installationId = await _getOrCreateInstallationId();

      final now = FieldValue.serverTimestamp();
      final tokensCol = FirebaseFirestore.instance.collection(FirestorePaths.users).doc(uid).collection(FirestorePaths.userFcmTokens);

      // Stable doc id per installation (prevents unbounded growth on token refresh).
      await tokensCol.doc(installationId).set({
        'token': t,
        'installationId': installationId,
        'platform': kIsWeb ? 'web' : (isIOS ? 'ios' : isAndroid ? 'android' : 'other'),
        'updatedAt': now,
        'createdAt': now,
        'appVersion': const String.fromEnvironment('APP_VERSION', defaultValue: ''),
        'buildNumber': const String.fromEnvironment('APP_BUILD', defaultValue: ''),
      }, SetOptions(merge: true));

      // Backward-compatible: also write legacy doc keyed by token.
      // This helps any existing backends that were scanning docs by token id.
      if (!t.contains('/')) {
        await tokensCol.doc(t).set({
          'token': t,
          'installationId': installationId,
          'platform': kIsWeb ? 'web' : (isIOS ? 'ios' : isAndroid ? 'android' : 'other'),
          'updatedAt': now,
          'createdAt': now,
        }, SetOptions(merge: true));
      }

      // Convenience: keep the latest token on the user root doc as well.
      await FirebaseFirestore.instance.collection(FirestorePaths.users).doc(uid).set({
        'fcmToken': t,
        'fcmInstallationId': installationId,
        'fcmPlatform': kIsWeb ? 'web' : (isIOS ? 'ios' : isAndroid ? 'android' : 'other'),
        'fcmUpdatedAt': now,
      }, SetOptions(merge: true));

      debugPrint('FCM token saved to Firestore: users/$uid/${FirestorePaths.userFcmTokens}/$installationId');
    } catch (e) {
      debugPrint('FCM token sync failed: $e');
    }
  }

  /// Sends a push notification via Firebase Cloud Functions to the current device token.
  /// This is for manual testing.
  Future<String> sendTestPush({String title = 'TruckFast', String body = 'Notificação de teste', String route = '/notifications'}) async {
    try {
      if (!AppConfig.enablePushNotifications) return 'Push desabilitado (ENABLE_PUSH=false).';
      // On iOS it's common for the FCM token to become available only after APNs registration.
      // Ensure we tried to acquire/sync before sending.
      await _ensureTokenAcquiredAndSynced();
      final token = await _messaging.getToken(vapidKey: kIsWeb && _kFcmVapidKey.trim().isNotEmpty ? _kFcmVapidKey.trim() : null);
      if (token == null || token.trim().isEmpty) return 'Token FCM inexistente (permissão negada ou APNs/FCM não configurado).';

      final callable = FirebaseFunctions.instance.httpsCallable('send_test_push');
      final resp = await callable.call({
        'token': token,
        'title': title,
        'body': body,
        'route': route,
      });
      final data = resp.data;
      if (data is Map) {
        final msgId = (data['messageId'] as String?) ?? '';
        return msgId.isNotEmpty ? 'Enviado (messageId=$msgId)' : 'Enviado.';
      }
      return 'Enviado.';
    } catch (e) {
      debugPrint('sendTestPush failed: $e');
      return 'Falhou: $e';
    }
  }

  void _showSnackBar(BuildContext context, String title, String body) {
    try {
      final theme = Theme.of(context);
      final messenger = AppKeys.scaffoldMessengerKey.currentState ?? ScaffoldMessenger.maybeOf(context);
      if (messenger == null) {
        throw FlutterError('No ScaffoldMessenger available');
      }
      messenger.showSnackBar(
        SnackBar(
          content: Row(children: [
            Icon(Icons.notifications_active, color: theme.colorScheme.onInverseSurface),
            const SizedBox(width: 12),
            Expanded(child: Text('$title\n$body')),
          ]),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      debugPrint('Show snackbar failed: $e');
    }
  }

  void _attachNotificationsFeedListener(BuildContext context) {
    if (_notificationsFeedAttached) return;
    _notificationsFeedAttached = true;
    // Use a closure to keep context safely
    Future.microtask(() async {
      try {
        // If user is not authenticated, skip attaching listeners to avoid permission-denied logs when rules require auth.
        final uidAuth = auth.FirebaseAuth.instance.currentUser?.uid;
        if (uidAuth == null || uidAuth.isEmpty) {
          debugPrint('Notifications feed skipped (no auth).');
          return;
        }
        // Establish a baseline using the newest notification, then filter by audience in memory to
        // avoid requiring composite Firestore indexes (audience + createdAt).
        final uid = uidAuth;
        DateTime? latest;
        try {
          final snap = await FirebaseFirestore.instance
              .collection(FirestorePaths.notifications)
              .orderBy('createdAt', descending: true)
              // Use a wider window so user-specific notifications (like outbid) don't get pushed out
              // by many global notifications.
              .limit(100)
              .get();
          for (final d in snap.docs) {
            final data = d.data();
            final audience = (data['audience'] as String?) ?? '';
            final isMine = audience == 'user' && ((data['userId'] as String?) == uid);
            if (!isMine) continue;
            final ts = data['createdAt'];
            DateTime? dt;
            if (ts is Timestamp) dt = ts.toDate();
            if (ts is String) dt = DateTime.tryParse(ts);
            if (dt != null) { latest = dt; break; }
          }
        } catch (e) { debugPrint('Notifications baseline fetch failed: $e'); }
        _lastSeenCreatedAt = latest;
        // Do not override _lastSeenForBadge here; it comes from storage to preserve real unread state.

        // Single listener: newest first, then filter audience in memory.
        FirebaseFirestore.instance
            .collection(FirestorePaths.notifications)
            .orderBy('createdAt', descending: true)
            // Keep this relatively high to avoid missing user-targeted items when there are many globals.
            .limit(100)
            .snapshots()
            .listen((snap) {
          if (snap.docs.isEmpty) return;
          for (final doc in snap.docs) {
            final data = doc.data();
            final audience = (data['audience'] as String?) ?? '';
            final isMine = audience == 'user' && ((data['userId'] as String?) == uid);
            if (!isMine) continue;
            DateTime? createdAt;
            final ts = data['createdAt'];
            if (ts is Timestamp) createdAt = ts.toDate();
            if (ts is String) createdAt = DateTime.tryParse(ts);
            final isNew = createdAt != null && (_lastSeenCreatedAt == null || createdAt.isAfter(_lastSeenCreatedAt!));
            if (!isNew) continue;
            _lastSeenCreatedAt = createdAt;
            final title = (data['title'] as String?) ?? 'Nova notificação';
            final body = (data['body'] as String?) ?? '';
            _showSnackBar(context, title, body);
            break;
          }
        });
        debugPrint('Notifications feed listener attached (merged).');
      } catch (e) {
        debugPrint('Failed to attach notifications feed listener: $e');
      }
    });
  }

  /// Attaches a listener that updates [unreadCount] based on items created after [_lastSeenForBadge].
  void _attachUnreadCounterListener() {
    try {
      // If user is not authenticated, skip to avoid permission-denied logs.
      final uidAuth = auth.FirebaseAuth.instance.currentUser?.uid;
      if (uidAuth == null || uidAuth.isEmpty) {
        debugPrint('Unread counter listener skipped (no auth).');
        return;
      }
      int totalCount = 0;
      void _updateBadge() {
        if (unreadCount.value != totalCount) unreadCount.value = totalCount;
        // Mirror the unread counter to the OS app icon badge on iOS
        // On Android, launchers show a dot automatically when there are active notifications
        // so we don't force counts there to avoid inconsistent OEM behaviors.
        try { _setAppIconBadge(isIOS ? totalCount : 0); } catch (e) { debugPrint('setAppIconBadge failed: $e'); }
      }
      final uid = uidAuth;
      FirebaseFirestore.instance
          .collection(FirestorePaths.notifications)
          .orderBy('createdAt', descending: true)
          .limit(50)
          .snapshots()
          .listen((snap) {
        try {
          int count = 0;
          for (final d in snap.docs) {
            final data = d.data();
            final audience = (data['audience'] as String?) ?? '';
            final isMine = audience == 'user' && ((data['userId'] as String?) == uid);
            if (!isMine) continue;
            final ts = data['createdAt'];
            DateTime? createdAt;
            if (ts is Timestamp) createdAt = ts.toDate();
            if (ts is String) createdAt = DateTime.tryParse(ts);
            if (_lastSeenForBadge == null) {
              if (createdAt != null) count++;
            } else {
              if (createdAt != null && createdAt.isAfter(_lastSeenForBadge!)) count++;
            }
          }
          totalCount = count;
          _updateBadge();
        } catch (e) {
          debugPrint('Unread counter update failed: $e');
        }
      });
    } catch (e) {
      debugPrint('Attach unread counter listener failed: $e');
    }
  }

  void _attachBackendBadgeCountListener() {
    if (_backendBadgeListenerAttached) return;
    _backendBadgeListenerAttached = true;
    try {
      final uid = auth.FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return;

      FirebaseFirestore.instance.collection(FirestorePaths.users).doc(uid).snapshots().listen((doc) async {
        try {
          final data = doc.data();
          final n = data != null ? (data['badgeCount'] as num?) : null;
          final count = n != null ? n.toInt().clamp(0, 9999) : 0;
          // Only force-update on iOS to avoid inconsistent launcher behaviors on Android.
          if (isIOS) await _setAppIconBadge(count);
        } catch (e) {
          debugPrint('Backend badgeCount listener failed: $e');
        }
      });
    } catch (e) {
      debugPrint('Attach backend badgeCount listener failed: $e');
    }
  }

  /// Call when the user opens the notifications page to reset the unread badge.
  void markAllSeen() {
    try {
      _lastSeenForBadge = DateTime.now();
      if (unreadCount.value != 0) unreadCount.value = 0;
      // Clear app icon badge on iOS when the user visits the notifications page
      try { _setAppIconBadge(0); } catch (e) { debugPrint('clear badge failed: $e'); }
      // Persist last seen so the badge state survives app restarts
      _persistLastSeenForBadge();

      // Also reset backend badgeCount so iOS badge stays correct even when the app is closed.
      if (AppConfig.enablePushNotifications && !kIsWeb) {
        () async {
          try {
            final callable = FirebaseFunctions.instance.httpsCallable('reset_badge_count');
            await callable.call(<String, dynamic>{});
          } catch (e) {
            debugPrint('reset_badge_count callable failed: $e');
          }
        }();
      }
    } catch (e) {
      debugPrint('markAllSeen failed: $e');
    }
  }

  /// Updates the app icon badge number on supported platforms (iOS and some Android launchers).
  Future<void> _setAppIconBadge(int count) async {
    try {
      if (kIsWeb) return;
      final supported = await FlutterAppBadger.isAppBadgeSupported();
      if (!supported) return;
      final c = count.clamp(0, 9999);
      if (c == 0) {
        await FlutterAppBadger.removeBadge();
      } else {
        await FlutterAppBadger.updateBadgeCount(c);
      }
    } catch (e) {
      debugPrint('App icon badge update failed: $e');
    }
  }
}

class _NotificationsLifecycleObserver extends WidgetsBindingObserver {
  _NotificationsLifecycleObserver({required this.onResumed});

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResumed();
  }
}

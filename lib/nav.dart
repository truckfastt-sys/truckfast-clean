import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:truckfastapp/pages/main_tabs_page.dart';
import 'package:truckfastapp/pages/search_results_page.dart';
import 'package:truckfastapp/pages/add_part_page.dart';
import 'package:truckfastapp/pages/settings_page.dart';
import 'package:truckfastapp/pages/payment_methods_page.dart';
import 'package:truckfastapp/pages/payment_checkout_page.dart';
import 'package:truckfastapp/pages/cart_page.dart';
import 'package:truckfastapp/pages/pix_payment_page.dart';
import 'package:truckfastapp/pages/part_detail_page.dart';
import 'package:truckfastapp/pages/auction_detail_page.dart';
import 'package:truckfastapp/pages/login_page.dart';
import 'package:truckfastapp/pages/signup_page.dart';
import 'package:truckfastapp/pages/confirm_email_page.dart';
import 'package:truckfastapp/pages/checkout_info_page.dart';
import 'package:truckfastapp/pages/admin_orders_page.dart';
import 'package:truckfastapp/pages/admin_clients_page.dart';
import 'package:truckfastapp/pages/edit_client_page.dart';
import 'package:truckfastapp/pages/register_client_page.dart';
import 'package:truckfastapp/pages/notifications_page.dart';
import 'package:truckfastapp/pages/my_bids_page.dart';
import 'package:truckfastapp/pages/purchase_history_page.dart';
import 'package:truckfastapp/pages/favorites_page.dart';
import 'package:truckfastapp/pages/my_listings_page.dart';
import 'package:truckfastapp/pages/inventory_page.dart';
import 'package:truckfastapp/pages/privacy_policy_page.dart';
import 'package:truckfastapp/pages/data_privacy_page.dart';
import 'package:truckfastapp/pages/support_developer_page.dart';
import 'package:truckfastapp/pages/discount_codes_page.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';

class AuthNotifier extends ChangeNotifier {
  AuthNotifier() {
    _sub = FirebaseAuth.instance.authStateChanges().listen((_) => notifyListeners());
  }
  late final StreamSubscription<User?> _sub;

  /// True if we have *any* authenticated Firebase user (including anonymous).
  bool get hasSession => FirebaseAuth.instance.currentUser != null;

  /// True if the session is a full account (non-anonymous).
  bool get isFullAccount {
    final u = FirebaseAuth.instance.currentUser;
    return u != null && !u.isAnonymous;
  }

  /// Backwards-friendly alias used by router logs.
  bool get isLoggedIn => hasSession;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

class AppRouter {
  static final AuthNotifier _auth = AuthNotifier();

  static void _routerLog(String message) {
    if (kDebugMode) debugPrint(message);
  }

  static final GoRouter router = GoRouter(
    initialLocation: AppRoutes.home,
    refreshListenable: _auth,
    redirect: (context, state) async {
      // Debug logs to help diagnose route issues
      try {
        _routerLog('[router] redirect check: uri=${state.uri} fullPath=${state.fullPath} loggedIn=${_auth.isLoggedIn}');
      } catch (_) {}
      final hasSession = _auth.hasSession;
      final isFullAccount = _auth.isFullAccount;
      final loggingIn = state.fullPath == AppRoutes.login || state.fullPath == AppRoutes.signup;
      final verifyingPath = state.fullPath == AppRoutes.confirmEmail;
      // Permitir acesso às páginas de cadastro/edição do próprio cliente mesmo sem e-mail verificado
      final myClientPathsAllowed = state.fullPath == AppRoutes.clientOnboarding || state.fullPath == AppRoutes.registerClient || state.fullPath == AppRoutes.editMyClient;
      final user = FirebaseAuth.instance.currentUser;
      // Robust admin check: allow case-insensitive + trim match for the hardcoded admin email
      // Evita consulta ao Firestore no redirect (bloqueia o primeiro frame no Web).
      // Usa o flag do AppState (carregado em background) com fallback por e-mail.
      bool isAdminUser = ((user?.email ?? '').trim().toLowerCase() == 'truckfastt@gmail.com');
      try {
        final app = context.read<AppState>();
        if (app.currentUser.isAdmin) isAdminUser = true;
      } catch (_) {}
      // Guard route de admin
      if (state.fullPath == AppRoutes.adminOrders ||
          state.fullPath == AppRoutes.adminOrdersCompleted ||
          state.fullPath == AppRoutes.adminClients ||
          state.fullPath == AppRoutes.editClient ||
          state.fullPath == AppRoutes.settings ||
          state.fullPath == AppRoutes.inventory ||
          state.fullPath == AppRoutes.adminDiscountCodes ||
          (state.fullPath?.startsWith('/admin/parts/edit') ?? false)) {
        if (!isAdminUser) {
          return AppRoutes.home;
        }
      }

      if (!hasSession) {
        // Navegação pública liberada. Apenas rotas sensíveis exigem login.
        final accessingProtected =
            state.fullPath == AppRoutes.paymentMethods ||
            state.fullPath == AppRoutes.checkout ||
            state.fullPath == AppRoutes.pixPay ||
            state.fullPath == AppRoutes.checkoutInfo ||
            state.fullPath == AppRoutes.profile ||
            state.fullPath == AppRoutes.myBids ||
            state.fullPath == AppRoutes.purchaseHistory ||
            state.fullPath == AppRoutes.notifications ||
            state.fullPath == AppRoutes.favorites ||
            state.fullPath == AppRoutes.myListings ||
            state.fullPath == AppRoutes.addPart;
        if (accessingProtected) return AppRoutes.login;
        // Páginas públicas (home, marketplace, auctions, detalhes, busca, carrinho, políticas, etc.) seguem sem bloqueio
        return null;
      }

      // Guest sessions (anonymous) are allowed to browse and use lightweight features,
      // but we still protect areas that require identity, email, or payment.
      if (!isFullAccount) {
        final requiresFullAccount =
            state.fullPath == AppRoutes.paymentMethods ||
            state.fullPath == AppRoutes.checkout ||
            state.fullPath == AppRoutes.pixPay ||
            state.fullPath == AppRoutes.checkoutInfo ||
            state.fullPath == AppRoutes.profile ||
            state.fullPath == AppRoutes.myBids ||
            state.fullPath == AppRoutes.purchaseHistory ||
            state.fullPath == AppRoutes.notifications ||
            state.fullPath == AppRoutes.myListings ||
            state.fullPath == AppRoutes.addPart ||
            myClientPathsAllowed;
        if (requiresFullAccount) return AppRoutes.login;

        // If the user is anonymous and tries to go to email verification, bounce them home.
        if (verifyingPath) return AppRoutes.home;
        return null;
      }

      // Email verification is NOT required in this app.
      // If the user already has a session, avoid keeping them on login/signup pages.
      if (hasSession && loggingIn) return AppRoutes.home;

      // Onboarding não é mais obrigatório - o cadastro está disponível na tela de perfil para todos
      return null;
    },
    errorBuilder: (context, state) {
      _routerLog('[router] ERROR: ${state.error} for location ${state.uri}');
      return Scaffold(
        appBar: const BackAppBar(title: Text('Página não encontrada')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 12),
              Text('Não encontramos esta página (404).', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text('Caminho: ', style: Theme.of(context).textTheme.labelMedium),
              Text('${state.uri}', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => context.go(AppRoutes.home),
                icon: const Icon(Icons.home),
                label: const Text('Ir para início'),
              ),
            ]),
          ),
        ),
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.home,
        name: 'home',
        pageBuilder: (context, state) {
          _routerLog('[router] pageBuilder: home(main tabs)');
          return const NoTransitionPage(child: MainTabsPage(initialIndex: 0));
        },
      ),
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const LoginPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.signup,
        name: 'signup',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const SignupPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.confirmEmail,
        name: 'confirmEmail',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const ConfirmEmailPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        name: 'privacy',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const PrivacyPolicyPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.dataPrivacy,
        name: 'dataPrivacy',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const DataPrivacyPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.supportDeveloper,
        name: 'supportDeveloper',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const SupportDeveloperPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.marketplace,
        name: 'marketplace',
        pageBuilder: (context, state) {
          _routerLog('[router] pageBuilder: marketplace(main tabs)');
          return NoTransitionPage(
            child: MainTabsPage(
              initialIndex: 1,
              marketplaceInitialCategory: state.uri.queryParameters['category'],
              marketplaceInitialQuery: state.uri.queryParameters['q'],
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.search,
        name: 'search',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: SearchResultsPage(
            initialQuery: state.uri.queryParameters['q'],
          ),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.auctions,
        name: 'auctions',
        pageBuilder: (context, state) => NoTransitionPage(
          child: MainTabsPage(
            initialIndex: 2,
            auctionsInitialQuery: state.uri.queryParameters['q'],
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.partDetail,
        name: 'partDetail',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return CustomTransitionPage(
            child: PartDetailPage(partId: id),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.auctionDetail,
        name: 'auctionDetail',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return CustomTransitionPage(
            child: AuctionDetailPage(auctionId: id),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.addPart,
        name: 'addPart',
        pageBuilder: (context, state) {
          final extra = state.extra;
          Part? initial;
          bool startAsAuction = false;
          // Allow toggling auction mode from query param on web: /add-part?auction=1
          final q = state.uri.queryParameters;
          if (q['auction'] == '1') startAsAuction = true;
          if (extra is Part) {
            initial = extra;
          } else if (extra is Map) {
            final a = extra['auction'];
            if (a is bool) startAsAuction = a;
            final p = extra['part'];
            if (p is Part) initial = p;
          }
          return CustomTransitionPage(
            child: AddPartPage(initial: initial, startAsAuction: startAsAuction),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      // Admin-only: criar novo anúncio pelo caminho /admin/parts/new
      GoRoute(
        path: AppRoutes.adminNewPart,
        name: 'adminNewPart',
        pageBuilder: (context, state) {
          return CustomTransitionPage(
            child: const AddPartPage(),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.editPart,
        name: 'editPart',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return CustomTransitionPage(
            child: AddPartPage(partId: id),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.settings,
        name: 'settings',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const SettingsPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.adminDiscountCodes,
        name: 'adminDiscountCodes',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const DiscountCodesPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.inventory,
        name: 'inventory',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const InventoryPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.profile,
        name: 'profile',
        pageBuilder: (context, state) => const NoTransitionPage(
          child: MainTabsPage(initialIndex: 3),
        ),
      ),
      GoRoute(
        path: AppRoutes.myListings,
        name: 'myListings',
        pageBuilder: (context, state) {
          debugPrint('[router] pageBuilder: myListings');
          return CustomTransitionPage(
            child: const MyListingsPage(),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.myBids,
        name: 'myBids',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const MyBidsPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.purchaseHistory,
        name: 'purchaseHistory',
        pageBuilder: (context, state) => CustomTransitionPage(
            child: PurchaseHistoryPage(
              showOrderId: state.uri.queryParameters['show'],
              pendingOrderId: state.uri.queryParameters['pending'],
            ),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.notifications,
        name: 'notifications',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const NotificationsPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.favorites,
        name: 'favorites',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const FavoritesPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.cart,
        name: 'cart',
        pageBuilder: (context, state) {
          debugPrint('[router] pageBuilder: cart');
          return CustomTransitionPage(
            child: const CartPage(),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.paymentMethods,
        name: 'paymentMethods',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const PaymentMethodsPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.checkout,
        name: 'checkout',
        pageBuilder: (context, state) {
          debugPrint('[router] pageBuilder: checkout');
          final extra = state.extra;
          final qp = state.uri.queryParameters;
          String title = '';
          double total = 0;
          int quantity = 1;
          String? imageUrl;
          String? partId;
          String? initialPaymentType;

          // Support deep links via query parameters (useful when mobile opens the Web checkout).
          try {
            final qTitle = (qp['title'] ?? '').trim();
            if (qTitle.isNotEmpty) title = qTitle;
            final qTotal = double.tryParse((qp['total'] ?? '').replaceAll(',', '.'));
            if (qTotal != null) total = qTotal;
            final qQty = int.tryParse((qp['quantity'] ?? '').trim());
            if (qQty != null && qQty > 0) quantity = qQty;
            final qImg = (qp['imageUrl'] ?? '').trim();
            if (qImg.isNotEmpty) imageUrl = qImg;
            final qPid = (qp['partId'] ?? '').trim();
            if (qPid.isNotEmpty) partId = qPid;
            final qMethod = (qp['method'] ?? '').trim().toLowerCase();
            if (qMethod == 'pix' || qMethod == 'card') initialPaymentType = qMethod;
          } catch (e) {
            debugPrint('[router] checkout query parse failed: $e');
          }

          if (extra is Map) {
            final t = extra['title'];
            final tot = extra['total'];
            final q = extra['quantity'];
            final img = extra['imageUrl'];
            partId = extra['partId'] as String?;
            final method = extra['method'];
            if (t is String) title = t;
            if (tot is num) total = tot.toDouble();
            if (q is int) quantity = q;
            if (img is String) imageUrl = img;
            if (method is String) {
              final m = method.trim().toLowerCase();
              if (m == 'pix' || m == 'card') initialPaymentType = m;
            }
          }
          return CustomTransitionPage(
            child: PaymentCheckoutPage(
              title: title,
              total: total,
              quantity: quantity,
              imageUrl: imageUrl,
              partId: partId,
              initialPaymentType: initialPaymentType,
            ),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.pixPay,
        name: 'pixPay',
        pageBuilder: (context, state) {
          debugPrint('[router] building PixPaymentPage with extra=${state.extra}');
          final extra = state.extra;
          final qp = state.uri.queryParameters;
          String title = '';
          double total = 0;
          int quantity = 1;
          String? imageUrl;
          String? auctionId;
          String? partId;
          String? orderId;

          // Support deep-links via query parameters (useful for notifications)
          try {
            final qTitle = (qp['title'] ?? '').trim();
            if (qTitle.isNotEmpty) title = qTitle;
            final qTotal = double.tryParse((qp['total'] ?? '').replaceAll(',', '.'));
            if (qTotal != null) total = qTotal;
            final qQty = int.tryParse((qp['quantity'] ?? '').trim());
            if (qQty != null) quantity = qQty;
            final qImg = (qp['imageUrl'] ?? '').trim();
            if (qImg.isNotEmpty) imageUrl = qImg;
            final qAid = (qp['auctionId'] ?? '').trim();
            if (qAid.isNotEmpty) auctionId = qAid;
            final qPid = (qp['partId'] ?? '').trim();
            if (qPid.isNotEmpty) partId = qPid;
            final qOrderId = (qp['orderId'] ?? '').trim();
            if (qOrderId.isNotEmpty) orderId = qOrderId;
          } catch (e) {
            debugPrint('[router] pixPay query parse failed: $e');
          }

          if (extra is Map) {
            final t = extra['title'];
            final tot = extra['total'];
            final q = extra['quantity'];
            final img = extra['imageUrl'];
            auctionId = extra['auctionId'] as String?;
            partId = extra['partId'] as String?;
            orderId = extra['orderId'] as String?;
            if (t is String) title = t;
            if (tot is num) total = tot.toDouble();
            if (q is int) quantity = q;
            if (img is String) imageUrl = img;
          }
          return CustomTransitionPage(
            child: PixPaymentPage(title: title, total: total, quantity: quantity, imageUrl: imageUrl, auctionId: auctionId, partId: partId, orderId: orderId),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.checkoutInfo,
        name: 'checkoutInfo',
        pageBuilder: (context, state) {
          final extra = state.extra;
          String title = '';
          double total = 0;
          int quantity = 1;
          String? paymentType;
          String? paymentLabel;
          String? paymentProvider;
          String? paymentProviderRef;
          String? imageUrl;
          String? discountCode;
          int? discountPercent;
          double? discountAmount;
          String? partId;
          String? orderId;
          String? auctionId;
          if (extra is Map) {
            final t = extra['title'];
            final tot = extra['total'];
            final q = extra['quantity'];
            paymentType = extra['paymentType'] as String?;
            paymentLabel = extra['paymentLabel'] as String?;
            paymentProvider = extra['paymentProvider'] as String?;
            paymentProviderRef = extra['paymentProviderRef'] as String?;
            final img = extra['imageUrl'];
            discountCode = extra['discountCode'] as String?;
            partId = extra['partId'] as String?;
            orderId = extra['orderId'] as String?;
            auctionId = extra['auctionId'] as String?;
            final dp = extra['discountPercent'];
            if (dp is num) discountPercent = dp.toInt();
            final da = extra['discountAmount'];
            if (da is num) discountAmount = da.toDouble();
            if (t is String) title = t;
            if (tot is num) total = tot.toDouble();
            if (q is int) quantity = q;
            if (img is String) imageUrl = img;
          }
          return CustomTransitionPage(
            child: CheckoutInfoPage(
              title: title,
              total: total,
              quantity: quantity,
              imageUrl: imageUrl,
              paymentType: paymentType,
              paymentLabel: paymentLabel,
              paymentProvider: paymentProvider,
              paymentProviderRef: paymentProviderRef,
              existingOrderId: orderId,
              discountCode: discountCode,
              discountPercent: discountPercent,
              discountAmount: discountAmount,
              partId: partId,
                auctionId: auctionId,
            ),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.adminOrders,
        name: 'adminOrders',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const AdminOrdersPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.adminOrdersCompleted,
        name: 'adminOrdersCompleted',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const AdminOrdersPage(statusFilter: 'completed'),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.adminClients,
        name: 'adminClients',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const AdminClientsPage(),
          transitionsBuilder: _fadeScaleTransition,
        ),
      ),
      GoRoute(
        path: AppRoutes.editClient,
        name: 'editClient',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return CustomTransitionPage(
            child: EditClientPage(initial: extra is Client ? extra : null),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      // Edição dos próprios dados (rota não administrativa)
      GoRoute(
        path: AppRoutes.editMyClient,
        name: 'editMyClient',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return CustomTransitionPage(
            child: EditClientPage(initial: extra is Client ? extra : null),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      // Rota pública para cadastro de novo cliente (qualquer usuário pode acessar)
      GoRoute(
        path: AppRoutes.registerClient,
        name: 'registerClient',
        pageBuilder: (context, state) {
          return CustomTransitionPage(
            child: const RegisterClientPage(),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.clientOnboarding,
        name: 'clientOnboarding',
        pageBuilder: (context, state) {
          final u = FirebaseAuth.instance.currentUser;
          final initial = Client(
            id: 'new',
            name: u?.displayName ?? '',
            email: u?.email ?? '',
            phone: null,
            document: null,
            address: null,
            notes: null,
            personType: 'pf',
          );
          return CustomTransitionPage(
            child: EditClientPage(initial: initial, linkUid: u?.uid, goHomeOnSave: true),
            transitionsBuilder: _fadeScaleTransition,
          );
        },
      ),
    ],
  );
}

class AppRoutes {
  static const String home = '/';
  static const String login = '/login';
  static const String signup = '/signup';
  static const String confirmEmail = '/confirm-email';
  static const String privacy = '/privacy';
  static const String dataPrivacy = '/data-privacy';
  static const String supportDeveloper = '/support';
  static const String marketplace = '/marketplace';
  static const String search = '/search';
  static const String auctions = '/auctions';
  static const String addPart = '/add-part';
  static const String profile = '/profile';
  static const String settings = '/settings';
  static const String inventory = '/inventory';
  static const String myBids = '/my-bids';
  static const String purchaseHistory = '/purchase-history';
  static const String notifications = '/notifications';
  static const String favorites = '/favorites';
  static const String myListings = '/my-listings';
  static const String paymentMethods = '/payment-methods';
  static const String cart = '/cart';
  static const String checkout = '/checkout';
  static const String checkoutInfo = '/checkout-info';
  static const String pixPay = '/pix-pay';
  static const String partDetail = '/part/:id';
  static const String auctionDetail = '/auction/:id';
  static const String adminOrders = '/admin/orders';
  static const String adminOrdersCompleted = '/admin/orders/completed';
  static const String adminClients = '/admin/clients';
  static const String adminDiscountCodes = '/admin/discount-codes';
  static const String editClient = '/admin/clients/edit';
  static const String registerClient = '/cadastro-cliente';
  static const String editMyClient = '/me/edit-client';
  static const String editPart = '/admin/parts/edit/:id';
  static const String adminNewPart = '/admin/parts/new';
  static const String clientOnboarding = '/onboarding/client';
}

Widget _fadeScaleTransition(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
  final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  return FadeTransition(
    opacity: curved,
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.98, end: 1).animate(curved),
      child: child,
    ),
  );
}

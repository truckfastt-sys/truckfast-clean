import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:truckfastapp/firebase_options.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:truckfastapp/services/notifications_service.dart';
import 'package:truckfastapp/config/app_keys.dart';
import 'package:truckfastapp/config/app_config.dart';
import 'package:google_fonts/google_fonts.dart';
// Web URL strategy: enable hash routing to avoid 404 on static hosts
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

// Optional site keys for App Check on the web.
// Pass your real keys via --dart-define at build/run time.
// Example:
// flutter run -d chrome --dart-define=RECAPTCHA_V3_KEY=your_site_key
// flutter run -d chrome --dart-define=RECAPTCHA_ENTERPRISE_KEY=your_enterprise_key
const String kRecaptchaV3SiteKey = String.fromEnvironment('RECAPTCHA_V3_KEY', defaultValue: '');
const String kRecaptchaEnterpriseSiteKey = String.fromEnvironment('RECAPTCHA_ENTERPRISE_KEY', defaultValue: '');

/// Main entry point for the application
///
/// This sets up:
/// - Provider state management (ThemeProvider, CounterProvider)
/// - go_router navigation
/// - Material 3 theming with light/dark modes
Future<void> main() async {
  // Ensure bindings and initialize Firebase before running the app
  WidgetsFlutterBinding.ensureInitialized();
  // Google Fonts runtime fetching only on Web to avoid runtime downloads on iOS/Android releases.
  // For fully offline fonts on mobile, add TTF/OTF files under assets/fonts and declare them in pubspec.yaml.
  try { GoogleFonts.config.allowRuntimeFetching = kIsWeb; } catch (_) {}
  // Log all Flutter framework errors to the console so we can capture red screens in logs
  FlutterError.onError = (FlutterErrorDetails details) {
    try {
      debugPrint('FlutterError: ${details.exceptionAsString()}');
      final stack = details.stack;
      if (stack != null) debugPrint(stack.toString());
    } catch (_) {}
    // Preserve default behavior
    FlutterError.presentError(details);
  };
  // Catch uncaught async errors
  try {
    WidgetsBinding.instance.platformDispatcher.onError = (Object error, StackTrace stack) {
      debugPrint('Uncaught async error: ${error.toString()}');
      debugPrint(stack.toString());
      return true; // handled
    };
  } catch (_) {}
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    debugPrint('Firebase initialized.');

    // Must be registered as early as possible (before runApp).
    // Only relevant on mobile. On Web it is ignored.
    try {
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
      debugPrint('FCM background handler registered.');
    } catch (e) {
      debugPrint('FCM background handler registration failed/skipped: $e');
    }
    // On web, print the current origin to help configure Storage CORS correctly
    if (kIsWeb) {
      try {
        debugPrint('Web origin: ${Uri.base.origin}');
      } catch (e) {
        debugPrint('Failed to read web origin: $e');
      }
      // Use hash-based routing on web so deep links work without server rewrites
      try {
        setUrlStrategy(const HashUrlStrategy());
        debugPrint('Web URL strategy set to HashUrlStrategy (/#/...).');
      } catch (e) {
        debugPrint('Failed to set HashUrlStrategy: $e');
      }
    }
    // App Check é importante em produção (principalmente para Storage).
    // No Web, só ativamos se houver site key configurada via --dart-define.
    try {
      if (kIsWeb) {
        // Prefer Enterprise if provided; otherwise use v3. If none, skip to evitar 403 em dev.
        final String enterpriseKey = kRecaptchaEnterpriseSiteKey.trim();
        final String v3Key = kRecaptchaV3SiteKey.trim();
        if (enterpriseKey.isNotEmpty) {
          await FirebaseAppCheck.instance.activate(webProvider: ReCaptchaEnterpriseProvider(enterpriseKey));
          debugPrint('Firebase App Check (web) activated with reCAPTCHA Enterprise.');
        } else if (v3Key.isNotEmpty) {
          await FirebaseAppCheck.instance.activate(webProvider: ReCaptchaV3Provider(v3Key));
          debugPrint('Firebase App Check (web) activated with reCAPTCHA v3.');
        } else {
          debugPrint('App Check (web) skipped: no site key provided (use --dart-define).');
        }
      } else {
        await FirebaseAppCheck.instance.activate();
        debugPrint('Firebase App Check activated.');
      }
      try { await FirebaseAppCheck.instance.setTokenAutoRefreshEnabled(true); } catch (_) {}
    } catch (e) {
      debugPrint('Firebase App Check init skipped/failed: $e');
    }
    // Garanta que haja um usuário autenticado para operações que exigem auth (ex.: Storage uploads).
    // No Web, alguns buckets/rules exigem auth; sem isso, o upload falha e cai no fallback "imagem incorporada".
    // Para reduzir ruído e evitar erros quando o provedor anônimo não está habilitado, pulamos o sign-in anônimo no Web.
    try {
      if (!kIsWeb && auth.FirebaseAuth.instance.currentUser == null) {
        await auth.FirebaseAuth.instance.signInAnonymously();
        debugPrint('FirebaseAuth: signed in anonymously for guest session.');
      }
    } catch (e) {
      debugPrint('Anonymous sign-in skipped/failed: $e');
    }
    // Configure conservative retry times so uploads fail fast and UI can react
    try {
      // These calls are best-effort; not all platforms expose them.
      // If unsupported, they'll throw and we just log.
      // Shorter retry windows avoid long "travas" during poor connectivity.
      // ignore: deprecated_member_use
      FirebaseStorage.instance.setMaxUploadRetryTime(const Duration(seconds: 12));
      // ignore: deprecated_member_use
      FirebaseStorage.instance.setMaxOperationRetryTime(const Duration(seconds: 12));
      debugPrint('FirebaseStorage retry times configured.');
    } catch (e) {
      debugPrint('FirebaseStorage retry config skipped: $e');
    }
  } catch (e) {
    // If Firebase init fails, the app will gracefully fallback to local mock data via AppState
    debugPrint('Firebase init error: $e');
  }
  // Create a single AppState instance for the entire app lifecycle.
  // This prevents duplicated backend/auth listeners caused by accidental provider re-creation.
  final appState = AppState();
  runApp(MyApp(appState: appState));
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Background isolate: keep work minimal.
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (_) {}
  try {
    debugPrint('FCM background message: id=${message.messageId} data=${message.data}');
  } catch (_) {}
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, required this.appState});

  final AppState appState;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _notificationsInitialized = false;

  @override
  void initState() {
    super.initState();
    // Initialize push notifications once (never from build).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _notificationsInitialized) return;
      _notificationsInitialized = true;
      if (AppConfig.enablePushNotifications) {
        NotificationsService.instance.initialize(context);
      } else {
        debugPrint('Push notifications disabled (ENABLE_PUSH=false). Skipping NotificationsService.initialize().');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // MultiProvider wraps the app to provide state to all widgets
    // As you extend the app, use MultiProvider to wrap the app
    // and provide state to all widgets
    // Example:
    // return MultiProvider(
    //   providers: [
    //     ChangeNotifierProvider(create: (_) => ExampleProvider()),
    //   ],
    //   child: MaterialApp.router(
    //     title: 'Dreamflow Starter',
    //     debugShowCheckedModeBanner: false,
    //     routerConfig: AppRouter.router,
    //   ),
    // );
    return ChangeNotifierProvider.value(
      value: widget.appState,
      child: MaterialApp.router(
        title: 'TruckFastapp',
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: ThemeMode.dark,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        scaffoldMessengerKey: AppKeys.scaffoldMessengerKey,
        routerConfig: AppRouter.router,
      ),
    );
  }
}

/// Global runtime configuration flags for environment behavior.
///
/// Defaults:
/// - In debug/profile (development): keep seeding and mock data ENABLED for easier testing.
/// - In release (production): DISABLE seeding and mock fallbacks by default.
///
/// You can override defaults at build time with Dart environment variables:
/// - ENABLE_AUTO_SEED=true     -> forces auto seed ON even in release
/// - DISABLE_AUTO_SEED=true    -> forces auto seed OFF
/// - ENABLE_MOCK_DATA=true     -> forces mock data fallbacks ON
/// - DISABLE_MOCK_DATA=true    -> forces mock data fallbacks OFF
class AppConfig {
  AppConfig._();

  /// Allows overriding auction end time from the UI (QA/testing).
  ///
  /// Default: DISABLED.
  ///
  /// Enable at build time with:
  /// `--dart-define=ENABLE_MANUAL_AUCTION_END=true`
  static const bool enableManualAuctionEndForTests = bool.fromEnvironment('ENABLE_MANUAL_AUCTION_END', defaultValue: false);

  /// Push notifications (FCM/APNs).
  ///
  /// Default: ENABLED.
  ///
  /// You can override at build time with:
  /// - Disable: `--dart-define=DISABLE_PUSH=true`
  /// - Enable (explicit): `--dart-define=ENABLE_PUSH=true`
  ///
  /// Rationale: the app contains an in-app notifications feed, but push is a
  /// core feature on mobile. Keeping it enabled by default avoids accidental
  /// "Push desativado" builds when Dart defines are not provided.
  static const bool enablePushNotifications =
      bool.fromEnvironment('DISABLE_PUSH', defaultValue: false)
          ? false
          : bool.fromEnvironment('ENABLE_PUSH', defaultValue: true);

  /// Auto seed control (examples injection).
  /// New default: DISABLED in all modes unless explicitly enabled via ENABLE_AUTO_SEED.
  /// This prevents unintended automatic creation of anúncios/listings.
  static final bool disableAutoSeed = _computeDisableAutoSeed();

  /// Mock data fallback control.
  /// New default: DISABLED in all modes unless explicitly enabled via ENABLE_MOCK_DATA.
  /// This evita que dados de exemplo locais reapareçam quando o app não consegue ler o Firestore.
  static final bool disableMockData = _computeDisableMockData();

  /// Manual seed via UI control. When true, "Carregar exemplos" actions are hidden/disabled.
  /// Defaults to true (disabled), override with ENABLE_MANUAL_SEED=true to allow.
  static final bool disableManualSeed = _computeDisableManualSeed();

  static bool _computeDisableAutoSeed() {
    // Highest priority: explicit enable override
    const enableOverride = bool.fromEnvironment('ENABLE_AUTO_SEED', defaultValue: false);
    if (enableOverride) return false; // enable seeding explicitly
    // Next: explicit disable override
    const disableOverride = bool.fromEnvironment('DISABLE_AUTO_SEED', defaultValue: false);
    if (disableOverride) return true; // force disable
    // New default: always disable unless explicitly enabled
    return true;
  }

  static bool _computeDisableMockData() {
    // Highest priority: explicit enable override
    const enableOverride = bool.fromEnvironment('ENABLE_MOCK_DATA', defaultValue: false);
    if (enableOverride) return false; // force enable mock
    // Next: explicit disable override
    const disableOverride = bool.fromEnvironment('DISABLE_MOCK_DATA', defaultValue: false);
    if (disableOverride) return true; // force disable mock
    // New default: always disable unless explicitly enabled
    return true;
  }

  static bool _computeDisableManualSeed() {
    const enableOverride = bool.fromEnvironment('ENABLE_MANUAL_SEED', defaultValue: false);
    if (enableOverride) return false; // explicitly allow manual seeding
    const disableOverride = bool.fromEnvironment('DISABLE_MANUAL_SEED', defaultValue: false);
    if (disableOverride) return true; // explicitly disable
    // Default: disabled (true) to avoid any example generation unless explicitly enabled
    return true;
  }
}

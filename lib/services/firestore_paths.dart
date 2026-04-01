class FirestorePaths {
  static const String parts = 'parts';
  static const String auctions = 'auctions';
  static const String users = 'users';
  /// Default outbox collection used by Firebase Extension "Trigger Email".
  ///
  /// If your extension is configured to watch a different collection, update
  /// this constant to match the extension configuration.
  static const String mailOutbox = 'mail';
  /// Subcollection under users/{uid} to store multiple device FCM tokens.
  static const String userFcmTokens = 'fcm_tokens';
  // Subcollection under users where we mirror auctions the user bid on
  static const String userMyBids = 'my_bids';
  static const String paymentMethods = 'payment_methods';
  static const String orders = 'orders';
  static const String clients = 'clients';
  static const String notifications = 'notifications';
  static const String discountCodes = 'discount_codes';
  // Global app configuration collection (feature flags, highlights, etc.)
  static const String appConfig = 'app_config';
  // Collection to store app-wide counters/sequences
  static const String sequences = 'sequences';
}

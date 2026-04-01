/// Centralized branding configuration
/// Use these constants anywhere the app needs to display platform brand info.
class Branding {
  /// Name to display as the seller/announcer in marketplace and auction details
  static const String marketplaceSellerDisplay = 'TruckFastapp';

  /// Public URL to the Privacy Policy page.
  ///
  /// IMPORTANT (App Store / Google Play): ideally this should be a fully-qualified
  /// public URL (https://...) that is reachable outside the app.
  ///
  /// You can override at build time with:
  /// `--dart-define=PRIVACY_POLICY_URL=https://your-domain.com/privacy`
  ///
  /// Default (recommended): a public URL reachable outside the app.
  static String get privacyPolicyUrl {
    const defined = String.fromEnvironment('PRIVACY_POLICY_URL', defaultValue: '');
    if (defined.trim().isNotEmpty) return defined.trim();
    // App Store / Play Store reviews typically require a public, reachable URL.
    // Defaulting to the public hosted policy URL provided for app review.
    return 'https://h8mvkynxior4koy40qrt.share.dreamflow.app/#/privacy';
  }

  /// Convenience flag: whether the privacy policy URL is public (https://...).
  static bool get hasPublicPrivacyPolicyUrl => privacyPolicyUrl.startsWith('http://') || privacyPolicyUrl.startsWith('https://');

  /// Public contact/support email shown in legal pages
  static const String supportEmail = 'truckfastt@gmail.com';

  /// Developer / company info shown inside the app (App Review requirement).
  /// Keep these aligned with what you provide in App Store Connect.
  static const String developerName = 'TruckFastapp';
  static const String developerLegalName = 'TruckFastapp';
  static const String developerWebsite = 'https://www.truckfast.com.br';
  static const String developerPhone = '+55 11 99417-1089';
  static const String developerAddress = '';

  /// Optional WhatsApp phone (E.164 digits only, without + or separators), e.g. 5599999999999
  /// If empty, the app will open WhatsApp with the composed message and let the user pick a contact.
  static const String supportWhatsAppPhone = '5511994171089';

  /// Public base URL of the hosted **Web** version of this app.
  ///
  /// Used by mobile flows that must fall back to Web-only features (e.g.,
  /// PagBank card encryption currently supported only on Web).
  ///
  /// Override at build time:
  /// `--dart-define=PUBLIC_WEB_APP_URL=https://your-app.web.app`
  static String get publicWebAppBaseUrl {
    const defined = String.fromEnvironment('PUBLIC_WEB_APP_URL', defaultValue: '');
    if (defined.trim().isNotEmpty) return defined.trim().replaceAll(RegExp(r'/$'), '');
    // Default to Dreamflow hosted preview if not set.
    return 'https://h8mvkynxior4koy40qrt.share.dreamflow.app';
  }
}

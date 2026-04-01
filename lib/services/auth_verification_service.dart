import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart' as fb_core;

/// Utilities for sending Firebase Auth email verification in a resilient way.
///
/// Why: On Flutter Web, providing an explicit `ActionCodeSettings` can fail if the
/// continue URL domain is not whitelisted in Firebase Auth (Authorized domains).
/// This helper tries a safe default and falls back to the plain API call.
class AuthVerificationService {
  static Future<void> sendEmailVerification(fb_auth.User user, {String languageCode = 'pt-BR'}) async {
    // Force template language for Firebase Auth emails.
    // Note: The actual email copy still comes from Firebase Console templates.
    Future<bool> trySetLanguage(String code) async {
      try {
        await fb_auth.FirebaseAuth.instance.setLanguageCode(code);
        debugPrint('[auth] FirebaseAuth languageCode set to $code');
        return true;
      } catch (e) {
        debugPrint('[auth] Failed to set FirebaseAuth languageCode=$code: $e');
        return false;
      }
    }

    final didSet = await trySetLanguage(languageCode);
    if (!didSet && languageCode.toLowerCase() == 'pt-br') await trySetLanguage('pt');

    // Prefer an explicit, always-valid Firebase Hosting domain.
    // These are usually pre-authorized in Firebase Auth.
    final projectId = fb_core.Firebase.app().options.projectId;
    final firebaseAppUrl = 'https://$projectId.firebaseapp.com';
    final firebaseWebAppUrl = 'https://$projectId.web.app';

    Future<void> attemptWithUrl(String url) async {
      final acs = fb_auth.ActionCodeSettings(url: url, handleCodeInApp: false);
      debugPrint('[auth] sendEmailVerification: trying ActionCodeSettings url=$url');
      await user.sendEmailVerification(acs);
    }

    try {
      await attemptWithUrl(firebaseWebAppUrl);
      return;
    } on fb_auth.FirebaseAuthException catch (e) {
      debugPrint('[auth] sendEmailVerification failed (web.app): ${e.code} ${e.message}');
      // If continue-uri is not authorized/valid, retry with another default.
      if (e.code == 'unauthorized-continue-uri' || e.code == 'invalid-continue-uri') {
        try {
          await attemptWithUrl(firebaseAppUrl);
          return;
        } on fb_auth.FirebaseAuthException catch (e2) {
          debugPrint('[auth] sendEmailVerification failed (firebaseapp.com): ${e2.code} ${e2.message}');
          // Fall through to the no-ACS attempt below.
        }
      } else {
        rethrow;
      }
    }

    // Last resort: let Firebase choose defaults.
    debugPrint('[auth] sendEmailVerification: falling back to default call (no ActionCodeSettings)');
    await user.sendEmailVerification();
  }
}

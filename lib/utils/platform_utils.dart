import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

// Conditional import: IO implementation on non-web, Web stub on web.
import 'package:truckfastapp/utils/src/platform_impl_io.dart'
    if (dart.library.html) 'package:truckfastapp/utils/src/platform_impl_web.dart' as impl;

/// Returns true when running on Web.
bool get isWeb => kIsWeb;

/// Returns true for Android when not on Web.
bool get isAndroid => impl.ioIsAndroid;

/// Returns true for iOS when not on Web.
bool get isIOS => impl.ioIsIOS;

/// Convenience for mobile platforms (Android or iOS).
bool get isMobile => isAndroid || isIOS;

/// Best-effort desktop detection (non-web only).
bool get isDesktop => !isWeb && (impl.ioIsMacOS || impl.ioIsWindows || impl.ioIsLinux);

/// Fallback access to TargetPlatform when useful for UI decisions.
TargetPlatform get targetPlatform => defaultTargetPlatform;

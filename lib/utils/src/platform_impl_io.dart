import 'dart:io' show Platform;

/// IO-specific platform checks. Only compiled on mobile/desktop targets.
bool get ioIsAndroid => Platform.isAndroid;
bool get ioIsIOS => Platform.isIOS;
bool get ioIsMacOS => Platform.isMacOS;
bool get ioIsWindows => Platform.isWindows;
bool get ioIsLinux => Platform.isLinux;

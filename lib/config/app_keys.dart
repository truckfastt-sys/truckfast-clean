import 'package:flutter/material.dart';

/// Centralized app-wide GlobalKeys
class AppKeys {
  AppKeys._();
  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
}

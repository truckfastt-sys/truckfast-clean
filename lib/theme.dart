import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 16.0;
  static const double lg = 24.0;
  static const double xl = 32.0;
  static const double xxl = 48.0;
}

class AppRadius {
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 24.0;
  static const double full = 999.0;
}

/// Brand palette tokens
class BrandColors {
  /// Primary brand yellow
  static const yellow = Color(0xFFFFC107);
  /// Supportive accent blue
  static const blue = Color(0xFF2962FF);
  /// Neutral graphite (soft black/dark gray)
  static const graphite = Color(0xFF2B2F33);
  /// WhatsApp action green
  static const whatsapp = Color(0xFF25D366);
}

class AppGradients {
  static const LinearGradient hero = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [BrandColors.yellow, BrandColors.graphite],
  );
  static const LinearGradient accent = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [BrandColors.blue, BrandColors.graphite],
  );
}

class LightModeColors {
  // Yellow as primary, with dark foreground for contrast
  static const primary = BrandColors.yellow;
  static const onPrimary = Color(0xFF111111);
  static const primaryContainer = Color(0xFFFFF3CD);
  static const onPrimaryContainer = Color(0xFF3A3000);

  // Blue as secondary
  static const secondary = BrandColors.blue;
  static const onSecondary = Color(0xFFFFFFFF);
  static const secondaryContainer = Color(0xFFE3F2FD);
  static const onSecondaryContainer = Color(0xFF0D47A1);

  // Modern background
  static const background = Color(0xFFF7F8FA);
  static const surface = Color(0xFFFFFFFF);
  
  // Keep standard error semantics distinct from brand accent; minimal use in UI
  static const error = Color(0xFFD32F2F);
  static const onError = Color(0xFFFFFFFF);

  static const textPrimary = Color(0xFF141517);
  static const textSecondary = Color(0xFF535865);
  static const outline = Color(0xFFE0E0E0);

  // Tertiary accent (WhatsApp green)
  static const tertiary = BrandColors.whatsapp;
  static const onTertiary = Color(0xFFFFFFFF);
}

class DarkModeColors {
  // Bright yellow on dark background, keep black as foreground on yellow
  static const primary = BrandColors.yellow;
  static const onPrimary = Color(0xFF111111);
  
  // Softer blue for dark surfaces
  static const secondary = BrandColors.blue;
  static const onSecondary = Color(0xFF001E60);

  static const background = Color(0xFF0F0F10);
  static const surface = Color(0xFF1A1B1D);
  
  static const error = Color(0xFFFF6B6B);
  static const onError = Color(0xFF4A0000);

  static const textPrimary = Color(0xFFE6E6E6);
  static const textSecondary = Color(0xFFB3B6BD);
  static const outline = Color(0xFF33353A);

  // Tertiary accent (WhatsApp green) – keep bright for action
  static const tertiary = BrandColors.whatsapp;
  static const onTertiary = Color(0xFFFFFFFF);
}

ThemeData get lightTheme => ThemeData(
  useMaterial3: true,
  brightness: Brightness.light,
  splashFactory: NoSplash.splashFactory,
  colorScheme: ColorScheme.light(
    primary: LightModeColors.primary,
    onPrimary: LightModeColors.onPrimary,
    primaryContainer: LightModeColors.primaryContainer,
    onPrimaryContainer: LightModeColors.onPrimaryContainer,
    secondary: LightModeColors.secondary,
    onSecondary: LightModeColors.onSecondary,
    tertiary: LightModeColors.tertiary,
    onTertiary: LightModeColors.onTertiary,
    surface: LightModeColors.surface,
    onSurface: LightModeColors.textPrimary,
    error: LightModeColors.error,
    onError: LightModeColors.onError,
    outline: LightModeColors.outline,
  ),
  scaffoldBackgroundColor: LightModeColors.background,
  dividerTheme: DividerThemeData(color: LightModeColors.textSecondary.withValues(alpha: 0.1), thickness: 0.5, space: 24),
  cardTheme: CardThemeData(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      side: BorderSide(color: LightModeColors.outline.withValues(alpha: 0.5)),
    ),
    color: LightModeColors.surface,
    margin: EdgeInsets.zero,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.transparent,
    elevation: 0,
    centerTitle: false,
    scrolledUnderElevation: 0,
    titleTextStyle: TextStyle(
      color: LightModeColors.secondary,
      fontSize: 20,
      fontWeight: FontWeight.bold,
      fontFamily: 'Montserrat',
    ),
    iconTheme: IconThemeData(color: LightModeColors.textPrimary),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    indicatorColor: LightModeColors.primaryContainer,
    backgroundColor: LightModeColors.surface,
  ),
  tabBarTheme: const TabBarThemeData(
    labelColor: LightModeColors.secondary,
    unselectedLabelColor: LightModeColors.textSecondary,
    indicatorColor: LightModeColors.secondary,
    dividerColor: Colors.transparent,
    labelPadding: EdgeInsets.symmetric(horizontal: 16),
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(
      foregroundColor: LightModeColors.textPrimary,
      hoverColor: LightModeColors.secondary.withValues(alpha: 0.08),
      focusColor: LightModeColors.secondary.withValues(alpha: 0.12),
      highlightColor: Colors.transparent,
      padding: const EdgeInsets.all(8),
      shape: const StadiumBorder(),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: LightModeColors.primary,
      foregroundColor: LightModeColors.onPrimary,
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 16),
      overlayColor: LightModeColors.onPrimary.withValues(alpha: 0.08),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: LightModeColors.primary,
      foregroundColor: LightModeColors.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 16),
      overlayColor: LightModeColors.onPrimary.withValues(alpha: 0.08),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: LightModeColors.textPrimary,
      side: BorderSide(color: LightModeColors.outline.withValues(alpha: 0.7)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 16),
      overlayColor: LightModeColors.secondary.withValues(alpha: 0.06),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: LightModeColors.secondary,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 14),
      shape: const StadiumBorder(),
      overlayColor: LightModeColors.secondary.withValues(alpha: 0.08),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: LightModeColors.surface,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: LightModeColors.outline),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: LightModeColors.outline),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: LightModeColors.primary, width: 2),
    ),
    contentPadding: const EdgeInsets.all(AppSpacing.md),
  ),
  chipTheme: ChipThemeData(
    side: BorderSide(color: LightModeColors.outline.withValues(alpha: 0.6)),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    labelPadding: const EdgeInsets.symmetric(horizontal: 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
    selectedColor: LightModeColors.primaryContainer,
    backgroundColor: LightModeColors.surface,
    labelStyle: GoogleFonts.inter(color: LightModeColors.textPrimary, fontWeight: FontWeight.w500),
    secondaryLabelStyle: GoogleFonts.inter(color: LightModeColors.textPrimary, fontWeight: FontWeight.w500),
  ),
  badgeTheme: const BadgeThemeData(
    backgroundColor: LightModeColors.secondary,
    textColor: LightModeColors.onSecondary,
    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  ),
  bottomSheetTheme: BottomSheetThemeData(
    backgroundColor: LightModeColors.surface,
    modalBackgroundColor: LightModeColors.surface,
    showDragHandle: true,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg))),
  ),
  pageTransitionsTheme: const PageTransitionsTheme(builders: {
    TargetPlatform.android: ZoomPageTransitionsBuilder(),
    TargetPlatform.iOS: ZoomPageTransitionsBuilder(),
    TargetPlatform.linux: ZoomPageTransitionsBuilder(),
    TargetPlatform.macOS: ZoomPageTransitionsBuilder(),
    TargetPlatform.windows: ZoomPageTransitionsBuilder(),
    TargetPlatform.fuchsia: ZoomPageTransitionsBuilder(),
  }),
  textTheme: _buildTextTheme(LightModeColors.textPrimary, LightModeColors.textSecondary),
);

ThemeData get darkTheme => ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  splashFactory: NoSplash.splashFactory,
  colorScheme: ColorScheme.dark(
    primary: DarkModeColors.primary,
    onPrimary: DarkModeColors.onPrimary,
    secondary: DarkModeColors.secondary,
    onSecondary: DarkModeColors.onSecondary,
    tertiary: DarkModeColors.tertiary,
    onTertiary: DarkModeColors.onTertiary,
    surface: DarkModeColors.surface,
    onSurface: DarkModeColors.textPrimary,
    error: DarkModeColors.error,
    onError: DarkModeColors.onError,
    outline: DarkModeColors.outline,
  ),
  scaffoldBackgroundColor: DarkModeColors.background,
  dividerTheme: DividerThemeData(color: DarkModeColors.textSecondary.withValues(alpha: 0.12), thickness: 0.5, space: 24),
  cardTheme: CardThemeData(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      side: BorderSide(color: DarkModeColors.outline),
    ),
    color: DarkModeColors.surface,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.transparent,
    elevation: 0,
    centerTitle: false,
    scrolledUnderElevation: 0,
    titleTextStyle: TextStyle(
      color: DarkModeColors.secondary,
      fontSize: 20,
      fontWeight: FontWeight.bold,
      fontFamily: 'Montserrat',
    ),
    iconTheme: IconThemeData(color: DarkModeColors.textPrimary),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    indicatorColor: DarkModeColors.primary,
    backgroundColor: DarkModeColors.surface,
  ),
  tabBarTheme: const TabBarThemeData(
    labelColor: DarkModeColors.secondary,
    unselectedLabelColor: DarkModeColors.textSecondary,
    indicatorColor: DarkModeColors.secondary,
    dividerColor: Colors.transparent,
    labelPadding: EdgeInsets.symmetric(horizontal: 16),
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(
      foregroundColor: DarkModeColors.textPrimary,
      hoverColor: DarkModeColors.secondary.withValues(alpha: 0.12),
      focusColor: DarkModeColors.secondary.withValues(alpha: 0.16),
      highlightColor: Colors.transparent,
      padding: const EdgeInsets.all(8),
      shape: const StadiumBorder(),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: DarkModeColors.primary,
      foregroundColor: DarkModeColors.onPrimary,
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 16),
      overlayColor: DarkModeColors.onPrimary.withValues(alpha: 0.08),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: DarkModeColors.primary,
      foregroundColor: DarkModeColors.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 16),
      overlayColor: DarkModeColors.onPrimary.withValues(alpha: 0.08),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: DarkModeColors.textPrimary,
      side: BorderSide(color: DarkModeColors.outline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 16),
      overlayColor: DarkModeColors.secondary.withValues(alpha: 0.10),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: DarkModeColors.secondary,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      textStyle: GoogleFonts.montserrat(fontWeight: FontWeight.w600, fontSize: 14),
      shape: const StadiumBorder(),
      overlayColor: DarkModeColors.secondary.withValues(alpha: 0.12),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: DarkModeColors.surface,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: DarkModeColors.outline),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: DarkModeColors.outline),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: DarkModeColors.primary, width: 2),
    ),
    contentPadding: const EdgeInsets.all(AppSpacing.md),
  ),
  chipTheme: ChipThemeData(
    side: BorderSide(color: DarkModeColors.outline),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    labelPadding: const EdgeInsets.symmetric(horizontal: 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
    selectedColor: DarkModeColors.primary.withValues(alpha: 0.2),
    backgroundColor: DarkModeColors.surface,
    labelStyle: GoogleFonts.inter(color: DarkModeColors.textPrimary, fontWeight: FontWeight.w500),
    secondaryLabelStyle: GoogleFonts.inter(color: DarkModeColors.textPrimary, fontWeight: FontWeight.w500),
  ),
  badgeTheme: const BadgeThemeData(
    backgroundColor: DarkModeColors.secondary,
    textColor: DarkModeColors.onSecondary,
    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  ),
  bottomSheetTheme: BottomSheetThemeData(
    backgroundColor: DarkModeColors.surface,
    modalBackgroundColor: DarkModeColors.surface,
    showDragHandle: true,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg))),
  ),
  pageTransitionsTheme: const PageTransitionsTheme(builders: {
    TargetPlatform.android: ZoomPageTransitionsBuilder(),
    TargetPlatform.iOS: ZoomPageTransitionsBuilder(),
    TargetPlatform.linux: ZoomPageTransitionsBuilder(),
    TargetPlatform.macOS: ZoomPageTransitionsBuilder(),
    TargetPlatform.windows: ZoomPageTransitionsBuilder(),
    TargetPlatform.fuchsia: ZoomPageTransitionsBuilder(),
  }),
  textTheme: _buildTextTheme(DarkModeColors.textPrimary, DarkModeColors.textSecondary),
);

TextTheme _buildTextTheme(Color primaryColor, Color secondaryColor) {
  // Using Montserrat for headings and Inter for body
  return TextTheme(
    displayLarge: GoogleFonts.montserrat(fontSize: 57, fontWeight: FontWeight.bold, color: primaryColor),
    displayMedium: GoogleFonts.montserrat(fontSize: 45, fontWeight: FontWeight.bold, color: primaryColor),
    displaySmall: GoogleFonts.montserrat(fontSize: 36, fontWeight: FontWeight.w600, color: primaryColor),
    headlineLarge: GoogleFonts.montserrat(fontSize: 32, fontWeight: FontWeight.w600, color: primaryColor),
    headlineMedium: GoogleFonts.montserrat(fontSize: 28, fontWeight: FontWeight.w600, color: primaryColor),
    headlineSmall: GoogleFonts.montserrat(fontSize: 24, fontWeight: FontWeight.w600, color: primaryColor),
    titleLarge: GoogleFonts.montserrat(fontSize: 22, fontWeight: FontWeight.w600, color: primaryColor),
    titleMedium: GoogleFonts.montserrat(fontSize: 16, fontWeight: FontWeight.w600, color: primaryColor),
    titleSmall: GoogleFonts.montserrat(fontSize: 14, fontWeight: FontWeight.w600, color: primaryColor),
    bodyLarge: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w400, color: secondaryColor),
    bodyMedium: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w400, color: secondaryColor),
    bodySmall: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w400, color: secondaryColor),
    labelLarge: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w500, color: primaryColor),
  );
}

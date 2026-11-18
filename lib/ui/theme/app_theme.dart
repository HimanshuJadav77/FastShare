import 'package:flutter/material.dart';

/// Premium Material 3 Theme Extension for Pitch-Black & Flame-Orange UI
class AppThemeExtension extends ThemeExtension<AppThemeExtension> {
  final Color primaryOrange;
  final Color flameAccent;
  final Color surfaceBorder;
  final Color glassBackground;
  final Color cardBackground;
  final Color textMuted;
  final Color success;
  final Color danger;
  final Color warning;
  final Gradient primaryGradient;
  final Gradient heroGradient;
  final Color connectionActive;
  final Color connectionInactive;
  final List<BoxShadow> antiGravityShadow;

  const AppThemeExtension({
    required this.primaryOrange,
    required this.flameAccent,
    required this.surfaceBorder,
    required this.glassBackground,
    required this.cardBackground,
    required this.textMuted,
    required this.success,
    required this.danger,
    required this.warning,
    required this.primaryGradient,
    required this.heroGradient,
    required this.connectionActive,
    required this.connectionInactive,
    required this.antiGravityShadow,
  });

  @override
  AppThemeExtension copyWith({
    Color? primaryOrange,
    Color? flameAccent,
    Color? surfaceBorder,
    Color? glassBackground,
    Color? cardBackground,
    Color? textMuted,
    Color? success,
    Color? danger,
    Color? warning,
    Gradient? primaryGradient,
    Gradient? heroGradient,
    Color? connectionActive,
    Color? connectionInactive,
    List<BoxShadow>? antiGravityShadow,
  }) {
    return AppThemeExtension(
      primaryOrange: primaryOrange ?? this.primaryOrange,
      flameAccent: flameAccent ?? this.flameAccent,
      surfaceBorder: surfaceBorder ?? this.surfaceBorder,
      glassBackground: glassBackground ?? this.glassBackground,
      cardBackground: cardBackground ?? this.cardBackground,
      textMuted: textMuted ?? this.textMuted,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      warning: warning ?? this.warning,
      primaryGradient: primaryGradient ?? this.primaryGradient,
      heroGradient: heroGradient ?? this.heroGradient,
      connectionActive: connectionActive ?? this.connectionActive,
      connectionInactive: connectionInactive ?? this.connectionInactive,
      antiGravityShadow: antiGravityShadow ?? this.antiGravityShadow,
    );
  }

  @override
  AppThemeExtension lerp(ThemeExtension<AppThemeExtension>? other, double t) {
    if (other is! AppThemeExtension) return this;
    return AppThemeExtension(
      primaryOrange: Color.lerp(primaryOrange, other.primaryOrange, t) ?? primaryOrange,
      flameAccent: Color.lerp(flameAccent, other.flameAccent, t) ?? flameAccent,
      surfaceBorder: Color.lerp(surfaceBorder, other.surfaceBorder, t) ?? surfaceBorder,
      glassBackground: Color.lerp(glassBackground, other.glassBackground, t) ?? glassBackground,
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t) ?? cardBackground,
      textMuted: Color.lerp(textMuted, other.textMuted, t) ?? textMuted,
      success: Color.lerp(success, other.success, t) ?? success,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      primaryGradient: Gradient.lerp(primaryGradient, other.primaryGradient, t) ?? primaryGradient,
      heroGradient: Gradient.lerp(heroGradient, other.heroGradient, t) ?? heroGradient,
      connectionActive: Color.lerp(connectionActive, other.connectionActive, t) ?? connectionActive,
      connectionInactive: Color.lerp(connectionInactive, other.connectionInactive, t) ?? connectionInactive,
      antiGravityShadow: antiGravityShadow,
    );
  }
}

class AppTheme {
  // Brand Colors
  static const Color primaryOrange = Color(0xFFFF6B00); // Electric Sunset Orange
  static const Color flameOrange = Color(0xFFFF8C00);   // Flame Amber Accent
  static const Color darkCanvas = Color(0xFF000000);    // Pitch Black OLED
  static const Color darkSurface = Color(0xFF0E0E10);   // Dark Obsidian Surface
  static const Color darkCard = Color(0xFF141417);      // Card Surface
  static const Color borderStroke = Color(0x1FFFFFFF);  // Hairline Stroke (rgba(255,255,255,0.08))

  static ThemeData get dark {
    final base = ThemeData.dark();
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      primaryColor: primaryOrange,
      scaffoldBackgroundColor: darkCanvas,
      canvasColor: darkCanvas,
      cardColor: darkCard,
      colorScheme: const ColorScheme.dark(
        primary: primaryOrange,
        secondary: flameOrange,
        surface: darkSurface,
        onSurface: Colors.white,
        onSurfaceVariant: Color(0xFF9E9EA4),
        outline: borderStroke,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: Colors.white,
        displayColor: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: darkSurface,
        indicatorColor: primaryOrange.withValues(alpha: 0.18),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: primaryOrange);
          }
          return const IconThemeData(color: Color(0xFF8E8E93));
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(color: primaryOrange, fontSize: 12, fontWeight: FontWeight.w600);
          }
          return const TextStyle(color: Color(0xFF8E8E93), fontSize: 12, fontWeight: FontWeight.w500);
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: darkSurface,
        indicatorColor: primaryOrange.withValues(alpha: 0.18),
        selectedIconTheme: const IconThemeData(color: primaryOrange),
        unselectedIconTheme: const IconThemeData(color: Color(0xFF8E8E93)),
        selectedLabelTextStyle: const TextStyle(color: primaryOrange, fontSize: 12, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12, fontWeight: FontWeight.w500),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF141418),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0x33FFFFFF), width: 0.8),
        ),
      ),
      extensions: [
        AppThemeExtension(
          primaryOrange: primaryOrange,
          flameAccent: flameOrange,
          surfaceBorder: borderStroke,
          glassBackground: const Color(0xCC121215),
          cardBackground: darkCard,
          textMuted: const Color(0xFF8E8E93),
          success: const Color(0xFF2ECC71),
          danger: const Color(0xFFFF453A),
          warning: const Color(0xFFFF9F0A),
          primaryGradient: const LinearGradient(
            colors: [Color(0xFFFF5100), Color(0xFFFF8C00)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          heroGradient: const LinearGradient(
            colors: [Color(0xFF000000), Color(0xFF1E1108), Color(0xFFFF6B00)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          connectionActive: const Color(0xFF2ECC71),
          connectionInactive: const Color(0xFF8E8E93),
          antiGravityShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
      ],
    );
  }

  static const AppThemeExtension defaultExtension = AppThemeExtension(
    primaryOrange: primaryOrange,
    flameAccent: flameOrange,
    surfaceBorder: borderStroke,
    glassBackground: Color(0xCC121215),
    cardBackground: darkCard,
    textMuted: Color(0xFF8E8E93),
    success: Color(0xFF2ECC71),
    danger: Color(0xFFFF453A),
    warning: Color(0xFFFF9F0A),
    primaryGradient: LinearGradient(
      colors: [Color(0xFFFF5100), Color(0xFFFF8C00)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    heroGradient: LinearGradient(
      colors: [Color(0xFF000000), Color(0xFF1E1108), Color(0xFFFF6B00)],
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
    ),
    connectionActive: Color(0xFF2ECC71),
    connectionInactive: Color(0xFF8E8E93),
    antiGravityShadow: [
      BoxShadow(
        color: Color(0x80000000),
        blurRadius: 24,
        offset: Offset(0, 10),
      ),
    ],
  );

  static ThemeData get light => dark; // Focus exclusively on Dark Black + Flame Orange theme

  static void showSnackBar(
    BuildContext context, {
    required String message,
    bool isError = false,
    Duration duration = const Duration(seconds: 2),
    SnackBarAction? action,
  }) {
    final scaffoldMessenger = ScaffoldMessenger.maybeOf(context);
    if (scaffoldMessenger == null) return;
    scaffoldMessenger.hideCurrentSnackBar();
    scaffoldMessenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: isError
                    ? const LinearGradient(colors: [Color(0xFFFF453A), Color(0xFFFF6961)])
                    : const LinearGradient(colors: [Color(0xFFFF5100), Color(0xFFFF8C00)]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF141418),
        elevation: 8,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isError
                ? const Color(0x66FF453A)
                : const Color(0x33FFFFFF),
            width: 0.8,
          ),
        ),
        duration: duration,
        action: action,
      ),
    );
  }
}

extension AppThemeX on BuildContext {
  AppThemeExtension get appColors =>
      Theme.of(this).extension<AppThemeExtension>() ?? AppTheme.defaultExtension;
  TextTheme get text => Theme.of(this).textTheme;

  void showAppSnackBar(
    String message, {
    bool isError = false,
    Duration duration = const Duration(seconds: 2),
    SnackBarAction? action,
  }) {
    AppTheme.showSnackBar(
      this,
      message: message,
      isError: isError,
      duration: duration,
      action: action,
    );
  }
}

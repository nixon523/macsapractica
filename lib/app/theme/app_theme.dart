import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_radius.dart';
import 'app_spacing.dart';

/// Sistema de diseño y tema global (Material 3) de Grupo Macsa.
///
/// - Tipografía unificada: `Inter` empaquetada localmente (`400`, `500`, `600`, `700`).
/// - `light` → paleta clara corporativa (`#0055A5`).
/// - `dark`  → paleta oscura industrial (*Slate Navy*) sincronizada con `AppColors.dark`.
class AppTheme {
  AppTheme._();

  static const String fontFamily = 'Inter';

  // Semilla principal — Azul corporativo Grupo Macsa.
  static const Color brandBlue = Color(0xFF0055A5);

  // Constantes de respaldo para el sidebar.
  static const Color sidebarBackground = Color(0xFF263238);
  static const Color sidebarSelected = Color(0xFF37474F);
  static const Color sidebarHover = Color(0xFF2F3E44);
  static const Color sidebarText = Color(0xFFCFD8DC);
  static const Color sidebarTextSelected = Color(0xFFFFFFFF);
  static const Color sidebarIcon = Color(0xFF90A4AE);
  static const Color sidebarIconSelected = Color(0xFFFFFFFF);

  static ThemeData get light => _build(Brightness.light);

  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final tokens = isLight ? AppColors.light : AppColors.dark;

    final baseScheme = ColorScheme.fromSeed(
      seedColor: brandBlue,
      brightness: brightness,
    );

    final colorScheme = baseScheme.copyWith(
      primary: isLight ? brandBlue : const Color(0xFF60A5FA),
      onPrimary: isLight ? Colors.white : const Color(0xFF071936),
      primaryContainer: isLight
          ? const Color(0xFFEFF6FF)
          : const Color(0xFF172554),
      onPrimaryContainer: isLight
          ? brandBlue
          : const Color(0xFFDBEAFE),
      surface: tokens.surfaceCard,
      onSurface: tokens.textPrimary,
      onSurfaceVariant: tokens.textMuted,
      surfaceContainerLowest: isLight
          ? Colors.white
          : const Color(0xFF0F172A),
      surfaceContainerLow: tokens.neutralSurface,
      surfaceContainer: tokens.surfaceElevated,
      surfaceContainerHigh: tokens.surfaceElevated,
      surfaceContainerHighest: isLight
          ? const Color(0xFFE2E8F0)
          : const Color(0xFF273549),
      outline: tokens.borderStrong,
      outlineVariant: tokens.neutralBorder,
    );

    final scaffoldBg = isLight
        ? const Color(0xFFF5F7FA)
        : const Color(0xFF0F172A);

    final textTheme = _buildTextTheme(tokens.textPrimary, tokens.textMuted);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      canvasColor: tokens.surfaceCard,
      dividerColor: tokens.neutralBorder,
      extensions: <ThemeExtension<dynamic>>[tokens],
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.surfaceCard,
        foregroundColor: tokens.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 1,
        shadowColor: Colors.black.withValues(alpha: isLight ? 0.05 : 0.25),
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: tokens.textSecondary),
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: tokens.sidebarBackground,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: tokens.surfaceCard,
        elevation: 0,
        shadowColor: Colors.black.withValues(alpha: isLight ? 0.04 : 0.20),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.allMd,
          side: BorderSide(color: tokens.neutralBorder),
        ),
        margin: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight ? tokens.surfaceCard : tokens.neutralSurface,
        border: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: BorderSide(color: tokens.neutralBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: BorderSide(color: tokens.neutralBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md + 2,
        ),
        labelStyle: TextStyle(color: tokens.textMuted, fontFamily: fontFamily),
        hintStyle: TextStyle(color: tokens.textMuted, fontFamily: fontFamily),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.neutralBorder,
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: tokens.textSecondary,
        textColor: tokens.textPrimary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xs / 2,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: colorScheme.primary,
        unselectedLabelColor: tokens.textMuted,
        indicatorColor: colorScheme.primary,
        dividerColor: tokens.neutralBorder,
        labelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(tokens.neutralSurface),
        headingTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: tokens.textSecondary,
        ),
        dataTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          color: tokens.textPrimary,
        ),
        dividerThickness: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: isLight ? brandBlue : const Color(0xFF0A66C2),
          foregroundColor: Colors.white,
          disabledBackgroundColor: tokens.surfaceElevated,
          disabledForegroundColor: tokens.textMuted,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.primary,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
          side: BorderSide(color: tokens.neutralBorder),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: tokens.surfaceCard,
          foregroundColor: colorScheme.primary,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.allMd,
            side: BorderSide(color: tokens.neutralBorder),
          ),
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.allLg,
          side: isLight
              ? BorderSide.none
              : BorderSide(color: tokens.neutralBorder),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
        backgroundColor: isLight
            ? const Color(0xFF1E293B)
            : const Color(0xFF334155),
        contentTextStyle: const TextStyle(
          fontFamily: fontFamily,
          color: Colors.white,
          fontWeight: FontWeight.w500,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: tokens.neutralSurface,
        selectedColor: colorScheme.primaryContainer,
        secondarySelectedColor: colorScheme.primaryContainer,
        checkmarkColor: colorScheme.primary,
        side: BorderSide(color: tokens.neutralBorder),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.allSm),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          color: tokens.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          color: colorScheme.onPrimaryContainer,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
      ),
      iconTheme: IconThemeData(color: tokens.textMuted),
      popupMenuTheme: PopupMenuThemeData(
        color: tokens.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.allMd,
          side: BorderSide(color: tokens.neutralBorder),
        ),
        elevation: 4,
      ),
    );
  }

  static TextTheme _buildTextTheme(Color primary, Color secondary) {
    return TextTheme(
      displayLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 57,
        fontWeight: FontWeight.w400,
        color: primary,
        letterSpacing: -0.5,
      ),
      displayMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 45,
        fontWeight: FontWeight.w400,
        color: primary,
      ),
      displaySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 36,
        fontWeight: FontWeight.w400,
        color: primary,
      ),
      headlineLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 32,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      headlineMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 28,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      headlineSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 24,
        fontWeight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.3,
      ),
      titleLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.2,
      ),
      titleMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.1,
      ),
      titleSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      bodyLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: primary,
      ),
      bodyMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: primary,
      ),
      bodySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: secondary,
      ),
      labelLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: primary,
      ),
      labelMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: primary,
      ),
      labelSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: secondary,
      ),
    );
  }
}

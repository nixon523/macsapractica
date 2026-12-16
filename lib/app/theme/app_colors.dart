import 'package:flutter/material.dart';

/// Tokens semánticos oficiales del Arquetipo Visual de Grupo Macsa (Claro y Oscuro).
///
/// Se registra como `ThemeExtension`, accesible mediante `context.appColors`.
/// Ninguna vista de interfaz debe usar `Colors.white` ni hexadecimales fijos de
/// superficie/texto/borde; debe consumir estos tokens o `Theme.of(context).colorScheme`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.danger,
    required this.onDanger,
    required this.dangerContainer,
    required this.onDangerContainer,
    required this.info,
    required this.onInfo,
    required this.infoContainer,
    required this.onInfoContainer,
    required this.surfaceCard,
    required this.neutralSurface,
    required this.surfaceElevated,
    required this.neutralBorder,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.sidebarBackground,
    required this.sidebarSelected,
    required this.sidebarHover,
  });

  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color onSuccessContainer;

  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;

  final Color danger;
  final Color onDanger;
  final Color dangerContainer;
  final Color onDangerContainer;

  final Color info;
  final Color onInfo;
  final Color infoContainer;
  final Color onInfoContainer;

  /// Superficie principal de tarjetas, paneles, tablas y diálogos.
  final Color surfaceCard;

  /// Superficie secundaria suave (barras de filtros, recuadros internos, cabeceras).
  final Color neutralSurface;

  /// Superficie ligeramente elevada o para hover / chips neutros / campos solo lectura.
  final Color surfaceElevated;

  /// Borde neutro estándar (1 px) para tarjetas outlined y separadores.
  final Color neutralBorder;

  /// Borde de mayor énfasis para controles o contenedores destacados.
  final Color borderStrong;

  /// Texto principal de máxima jerarquía.
  final Color textPrimary;

  /// Texto secundario para etiquetas, descripciones y celdas auxiliares.
  final Color textSecondary;

  /// Texto atenuado para placeholders, ayudas y marcas de tiempo.
  final Color textMuted;

  /// Colores institucionales del menú lateral (Sidebar / Drawer).
  final Color sidebarBackground;
  final Color sidebarSelected;
  final Color sidebarHover;

  /// Paleta clara corporativa sobria (#0055A5 eje institucional).
  static const AppColors light = AppColors(
    success: Color(0xFF15803D),
    onSuccess: Colors.white,
    successContainer: Color(0xFFF0FDF4),
    onSuccessContainer: Color(0xFF14532D),
    warning: Color(0xFFB45309),
    onWarning: Colors.white,
    warningContainer: Color(0xFFFFFBEB),
    onWarningContainer: Color(0xFF78350F),
    danger: Color(0xFFDC2626),
    onDanger: Colors.white,
    dangerContainer: Color(0xFFFEF2F2),
    onDangerContainer: Color(0xFF7F1D1D),
    info: Color(0xFF0055A5),
    onInfo: Colors.white,
    infoContainer: Color(0xFFEFF6FF),
    onInfoContainer: Color(0xFF0055A5),
    surfaceCard: Color(0xFFFFFFFF),
    neutralSurface: Color(0xFFF8FAFC),
    surfaceElevated: Color(0xFFF1F5F9),
    neutralBorder: Color(0xFFE2E8F0),
    borderStrong: Color(0xFFCBD5E1),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF334155),
    textMuted: Color(0xFF64748B),
    sidebarBackground: Color(0xFF263238),
    sidebarSelected: Color(0xFF37474F),
    sidebarHover: Color(0xFF2F3E44),
  );

  /// Paleta oscura industrial (Slate Navy profundo sin negro puro).
  static const AppColors dark = AppColors(
    success: Color(0xFF4ADE80),
    onSuccess: Color(0xFF052E16),
    successContainer: Color(0xFF052E16),
    onSuccessContainer: Color(0xFF86EFAC),
    warning: Color(0xFFFBBF24),
    onWarning: Color(0xFF451A03),
    warningContainer: Color(0xFF451A03),
    onWarningContainer: Color(0xFFFDE68A),
    danger: Color(0xFFF87171),
    onDanger: Color(0xFF450A0A),
    dangerContainer: Color(0xFF450A0A),
    onDangerContainer: Color(0xFFFCA5A5),
    info: Color(0xFF60A5FA),
    onInfo: Color(0xFF0C1E4A),
    infoContainer: Color(0xFF172554),
    onInfoContainer: Color(0xFFBFDBFE),
    surfaceCard: Color(0xFF1E293B),
    neutralSurface: Color(0xFF162032),
    surfaceElevated: Color(0xFF273549),
    neutralBorder: Color(0xFF334155),
    borderStrong: Color(0xFF475569),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFFCBD5E1),
    textMuted: Color(0xFF94A3B8),
    sidebarBackground: Color(0xFF111827),
    sidebarSelected: Color(0xFF1E293B),
    sidebarHover: Color(0xFF192334),
  );

  @override
  AppColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? danger,
    Color? onDanger,
    Color? dangerContainer,
    Color? onDangerContainer,
    Color? info,
    Color? onInfo,
    Color? infoContainer,
    Color? onInfoContainer,
    Color? surfaceCard,
    Color? neutralSurface,
    Color? surfaceElevated,
    Color? neutralBorder,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? sidebarBackground,
    Color? sidebarSelected,
    Color? sidebarHover,
  }) {
    return AppColors(
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      danger: danger ?? this.danger,
      onDanger: onDanger ?? this.onDanger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      onDangerContainer: onDangerContainer ?? this.onDangerContainer,
      info: info ?? this.info,
      onInfo: onInfo ?? this.onInfo,
      infoContainer: infoContainer ?? this.infoContainer,
      onInfoContainer: onInfoContainer ?? this.onInfoContainer,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      neutralSurface: neutralSurface ?? this.neutralSurface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      neutralBorder: neutralBorder ?? this.neutralBorder,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      sidebarBackground: sidebarBackground ?? this.sidebarBackground,
      sidebarSelected: sidebarSelected ?? this.sidebarSelected,
      sidebarHover: sidebarHover ?? this.sidebarHover,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      danger: Color.lerp(danger, other.danger, t)!,
      onDanger: Color.lerp(onDanger, other.onDanger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      onDangerContainer: Color.lerp(
        onDangerContainer,
        other.onDangerContainer,
        t,
      )!,
      info: Color.lerp(info, other.info, t)!,
      onInfo: Color.lerp(onInfo, other.onInfo, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      onInfoContainer: Color.lerp(onInfoContainer, other.onInfoContainer, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      neutralSurface: Color.lerp(neutralSurface, other.neutralSurface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      neutralBorder: Color.lerp(neutralBorder, other.neutralBorder, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      sidebarBackground: Color.lerp(
        sidebarBackground,
        other.sidebarBackground,
        t,
      )!,
      sidebarSelected: Color.lerp(sidebarSelected, other.sidebarSelected, t)!,
      sidebarHover: Color.lerp(sidebarHover, other.sidebarHover, t)!,
    );
  }
}

/// Extensión de conveniencia para acceder a `AppColors` desde el contexto.
extension AppColorsContext on BuildContext {
  AppColors get appColors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

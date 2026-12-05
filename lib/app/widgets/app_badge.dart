import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';

enum AppBadgeTone { neutral, primary, success, warning, danger }

/// Etiqueta / badge uniforme de Grupo Macsa.
///
/// Regla de diseño:
/// - Metadatos informativos (Área, Centro de Costo, Nivel jerárquico, Módulo,
///   Frecuencia, Contratista, Tipo de mantenimiento) usan SIEMPRE `AppBadgeTone.neutral`.
/// - Los tonos semánticos (`success`, `warning`, `danger`, `primary`) se reservan
///   exclusivamente para estados reales o alertas críticas.
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.label,
    this.tone = AppBadgeTone.neutral,
    this.icon,
    this.compact = false,
  });

  final String label;
  final AppBadgeTone tone;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final (bg, fg, border) = switch (tone) {
      AppBadgeTone.neutral => (
          const Color(0xFFF1F5F9),
          const Color(0xFF475569),
          c.neutralBorder,
        ),
      AppBadgeTone.primary => (
          c.infoContainer,
          c.onInfoContainer,
          c.info.withValues(alpha: 0.22),
        ),
      AppBadgeTone.success => (
          c.successContainer,
          c.success,
          c.success.withValues(alpha: 0.25),
        ),
      AppBadgeTone.warning => (
          c.warningContainer,
          c.warning,
          c.warning.withValues(alpha: 0.25),
        ),
      AppBadgeTone.danger => (
          c.dangerContainer,
          c.danger,
          c.danger.withValues(alpha: 0.25),
        ),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3.5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.allSm,
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 12 : 13, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 11 : 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

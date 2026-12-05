import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/widgets/app_badge.dart';
import '../../../../app/widgets/app_dialog.dart';
import '../../../work_orders/domain/entities/work_order.dart';
import '../../domain/entities/preventive_schedule.dart';

/// Diálogo modal detallado y formal para inspeccionar todo lo referente a un Plan de Mantenimiento Preventivo:
/// - Cabecera con Folio PM, Estado y Semáforo de Vencimiento
/// - Resumen del Equipo Principal y Área
/// - Desglose exhaustivo de componentes hijos con su próxima fecha individualizada, frecuencias e insumos
/// - Materiales y repuestos requeridos
/// - Historial de enmiendas gerenciales y acciones inmediatas (Generar OT, Editar, Pausar)
class PreventivePlanDetailDialog extends StatelessWidget {
  const PreventivePlanDetailDialog({
    super.key,
    required this.schedule,
    this.activeOt,
    this.canGenerateOt = false,
    this.isAdmin = false,
    this.onGenerateOt,
    this.onAmend,
    this.onToggleStatus,
  });

  final PreventiveSchedule schedule;
  final WorkOrder? activeOt;
  final bool canGenerateOt;
  final bool isAdmin;
  final VoidCallback? onGenerateOt;
  final VoidCallback? onAmend;
  final VoidCallback? onToggleStatus;

  static Future<void> show(
    BuildContext context, {
    required PreventiveSchedule schedule,
    WorkOrder? activeOt,
    bool canGenerateOt = false,
    bool isAdmin = false,
    VoidCallback? onGenerateOt,
    VoidCallback? onAmend,
    VoidCallback? onToggleStatus,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => PreventivePlanDetailDialog(
        schedule: schedule,
        activeOt: activeOt,
        canGenerateOt: canGenerateOt,
        isAdmin: isAdmin,
        onGenerateOt: onGenerateOt,
        onAmend: onAmend,
        onToggleStatus: onToggleStatus,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final appColors = context.appColors;
    final isDark = theme.brightness == Brightness.dark;

    final (alertTone, alertLabel) = switch (schedule.alertLevel) {
      PreventiveAlertLevel.overdue => (
          AppBadgeTone.danger,
          'Vencido hace ${schedule.daysRemaining.abs()} día(s)',
        ),
      PreventiveAlertLevel.urgent => (
          AppBadgeTone.warning,
          'Urgente: Vence en ${schedule.daysRemaining} día(s)',
        ),
      PreventiveAlertLevel.upcoming => (
          AppBadgeTone.warning,
          'Próximo: Vence en ${schedule.daysRemaining} día(s)',
        ),
      PreventiveAlertLevel.onSchedule => (
          AppBadgeTone.success,
          'Al día: Vence en ${schedule.daysRemaining} día(s)',
        ),
    };

    final isPaused = schedule.status == ScheduleStatus.paused;
    final nextDateStr = '${schedule.nextDate.day.toString().padLeft(2, "0")}/'
        '${schedule.nextDate.month.toString().padLeft(2, "0")}/'
        '${schedule.nextDate.year}';
    final startDateStr = '${schedule.startDate.day.toString().padLeft(2, "0")}/'
        '${schedule.startDate.month.toString().padLeft(2, "0")}/'
        '${schedule.startDate.year}';

    final cardBg = colorScheme.surface;
    final textPrimary = isDark ? Colors.white : const Color(0xFF1F2937);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor = appColors.neutralBorder;
    final sectionBg = appColors.neutralSurface;

    final media = MediaQuery.of(context);
    final screenWidth = media.size.width;
    final availableHeight = (media.size.height - media.viewInsets.bottom).clamp(280.0, 900.0);
    final isMobile = screenWidth < 600;

    return Dialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.allLg),
      backgroundColor: cardBg,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 20, vertical: isMobile ? 16 : 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: responsiveDialogWidth(context, 780),
          maxHeight: availableHeight * 0.88,
        ),
        child: LayoutBuilder(
          builder: (context, dialogConstraints) {
            final isCompactDialog = dialogConstraints.maxWidth < 640 || isMobile;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cabecera limpia sobre surface con Divider inferior
                _buildHeader(
                  context,
                  isPaused,
                  alertTone,
                  alertLabel,
                  isCompactDialog,
                  textPrimary,
                  textSecondary,
                ),
                Divider(height: 1, thickness: 1, color: borderColor),

                // Contenido deslizable
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(isCompactDialog ? 14 : 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Fila de 4 KPIs rápidos adaptados a móvil
                        _buildKpiRow(context, nextDateStr, isDark, borderColor, cardBg, isCompactDialog),
                        const SizedBox(height: 18),

                        // Ficha del Activo y Equipo
                        _buildSectionHeader(context, '1. Información del Activo y Equipo Principal', Icons.precision_manufacturing_rounded, textPrimary),
                        const SizedBox(height: 10),
                        _buildAssetInfoCard(context, startDateStr, nextDateStr, isDark, borderColor, cardBg, textPrimary, textSecondary),
                        const SizedBox(height: 20),

                        // Desglose de Actividades por Componente
                        _buildSectionHeader(
                          context,
                          '2. Desglose de Actividades por Componente (${schedule.activities.length})',
                          Icons.account_tree_rounded,
                          textPrimary,
                        ),
                        const SizedBox(height: 10),
                        if (schedule.activities.isEmpty)
                          _buildEmptyActivitiesNotice(borderColor, sectionBg, textSecondary)
                        else
                          ...schedule.activities.map((act) => _buildActivityCard(context, act, isDark, borderColor, cardBg, textPrimary, textSecondary)),
                        const SizedBox(height: 20),

                        // Materiales Globales
                        if (schedule.materials.isNotEmpty) ...[
                          _buildSectionHeader(context, '3. Materiales e Insumos Globales del Plan', Icons.inventory_2_outlined, textPrimary),
                          const SizedBox(height: 10),
                          _buildMaterialsWrap(schedule.materials, borderColor, cardBg),
                          const SizedBox(height: 20),
                        ],

                        // Auditoría y Enmiendas Gerenciales (si existen)
                        if (schedule.amendmentDocNumber != null && schedule.amendmentDocNumber!.isNotEmpty) ...[
                          _buildSectionHeader(context, '4. Control de Enmiendas y Auditoría Gerencial', Icons.verified_user_outlined, textPrimary),
                          const SizedBox(height: 10),
                          _buildAmendmentCard(context, textPrimary),
                        ],
                      ],
                    ),
                  ),
                ),

                // Pie de acciones
                _buildFooter(context, isPaused, borderColor, sectionBg, isCompactDialog),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    bool isPaused,
    AppBadgeTone alertTone,
    String alertLabel,
    bool isMobile,
    Color textPrimary,
    Color textSecondary,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final primary = colorScheme.primary;

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.08),
                    borderRadius: AppRadius.allMd,
                  ),
                  child: Icon(Icons.event_repeat_rounded, color: primary, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        schedule.id,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: textPrimary,
                          letterSpacing: 0.5,
                        ),
                      ),
                      AppBadge(
                        label: schedule.frequency.label,
                        tone: AppBadgeTone.neutral,
                        compact: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: Icon(Icons.close, color: textSecondary),
                  tooltip: 'Cerrar',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    schedule.title.isNotEmpty ? schedule.title : schedule.maintenanceType,
                    style: TextStyle(fontSize: 13, color: textSecondary, fontWeight: FontWeight.w500),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  AppBadge(
                    label: isPaused ? 'Plan Pausado' : alertLabel,
                    tone: isPaused ? AppBadgeTone.neutral : alertTone,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.08),
              borderRadius: AppRadius.allMd,
            ),
            child: Icon(Icons.event_repeat_rounded, color: primary, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      schedule.id,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppBadge(
                      label: schedule.frequency.label,
                      tone: AppBadgeTone.neutral,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  schedule.title.isNotEmpty ? schedule.title : schedule.maintenanceType,
                  style: TextStyle(fontSize: 13, color: textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          // Badge Semáforo
          AppBadge(
            label: isPaused ? 'Plan Pausado' : alertLabel,
            tone: isPaused ? AppBadgeTone.neutral : alertTone,
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(Icons.close, color: textSecondary),
            tooltip: 'Cerrar',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiRow(
    BuildContext context,
    String nextDateStr,
    bool isDark,
    Color borderColor,
    Color cardBg,
    bool isMobile,
  ) {
    final appColors = context.appColors;
    const neutralIcon = Color(0xFF64748B);
    final nextDateAccent = switch (schedule.alertLevel) {
      PreventiveAlertLevel.overdue => appColors.danger,
      PreventiveAlertLevel.urgent => appColors.warning,
      _ => neutralIcon,
    };

    final tile1 = _buildKpiTile(
      label: 'Próxima Ejecución',
      value: nextDateStr,
      subtitle: schedule.daysRemaining < 0
          ? 'Vencido hace ${schedule.daysRemaining.abs()} d'
          : 'En ${schedule.daysRemaining} días',
      icon: Icons.calendar_today_rounded,
      accentColor: nextDateAccent,
      isDark: isDark,
      borderColor: borderColor,
      cardBg: cardBg,
    );
    final tile2 = _buildKpiTile(
      label: 'Frecuencia Plan',
      value: schedule.frequency.label,
      subtitle: 'Ciclo programado',
      icon: Icons.update_rounded,
      accentColor: neutralIcon,
      isDark: isDark,
      borderColor: borderColor,
      cardBg: cardBg,
    );
    final tile3 = _buildKpiTile(
      label: 'Componentes',
      value: '${schedule.activities.length} hijos',
      subtitle: 'Tareas desglosadas',
      icon: Icons.account_tree_outlined,
      accentColor: neutralIcon,
      isDark: isDark,
      borderColor: borderColor,
      cardBg: cardBg,
    );
    final tile4 = _buildKpiTile(
      label: 'Horas Estimadas',
      value: schedule.estimatedHours != null ? '${schedule.estimatedHours} h' : '—',
      subtitle: 'Por ejecución',
      icon: Icons.timer_outlined,
      accentColor: neutralIcon,
      isDark: isDark,
      borderColor: borderColor,
      cardBg: cardBg,
    );

    if (isMobile) {
      return Column(
        children: [
          Row(children: [tile1, const SizedBox(width: 10), tile2]),
          const SizedBox(height: 10),
          Row(children: [tile3, const SizedBox(width: 10), tile4]),
        ],
      );
    }

    return Row(
      children: [
        tile1,
        const SizedBox(width: 10),
        tile2,
        const SizedBox(width: 10),
        tile3,
        const SizedBox(width: 10),
        tile4,
      ],
    );
  }

  Widget _buildKpiTile({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required bool isDark,
    required Color borderColor,
    required Color cardBg,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: AppRadius.allMd,
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: accentColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: isDark ? Colors.white : const Color(0xFF1F2937)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(fontSize: 10.5, color: accentColor, fontWeight: FontWeight.w600),
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title, IconData icon, Color textPrimary) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, letterSpacing: 0.2, color: textPrimary),
          ),
        ),
      ],
    );
  }

  Widget _buildAssetInfoCard(
    BuildContext context,
    String startDateStr,
    String nextDateStr,
    bool isDark,
    Color borderColor,
    Color cardBg,
    Color textPrimary,
    Color textSecondary,
  ) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 460;
          final areaBadge = AppBadge(
            label: schedule.areaName.isNotEmpty ? schedule.areaName : schedule.areaId,
            icon: Icons.location_on_outlined,
            tone: AppBadgeTone.neutral,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isCompact) ...[
                Text('Equipo Principal:', style: TextStyle(fontSize: 11, color: textSecondary)),
                const SizedBox(height: 2),
                Text(
                  '${schedule.assetId} · ${schedule.assetName.isNotEmpty ? schedule.assetName : "Equipo principal"}',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary),
                ),
                const SizedBox(height: 8),
                areaBadge,
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Equipo Principal:', style: TextStyle(fontSize: 11, color: textSecondary)),
                          const SizedBox(height: 2),
                          Text(
                            '${schedule.assetId} · ${schedule.assetName.isNotEmpty ? schedule.assetName : "Equipo principal"}',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: areaBadge),
                  ],
                ),
              const SizedBox(height: 10),
              Divider(color: borderColor, height: 1),
              const SizedBox(height: 10),
              if (isCompact)
                Wrap(
                  spacing: 16,
                  runSpacing: 10,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Tipo de Intervención:', style: TextStyle(fontSize: 11, color: textSecondary)),
                        Text(
                          schedule.maintenanceType.isNotEmpty ? schedule.maintenanceType : 'Preventivo General',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Fecha de Inicio Base:', style: TextStyle(fontSize: 11, color: textSecondary)),
                        Text(startDateStr, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary)),
                      ],
                    ),
                    if (schedule.lastWorkOrderId != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Última OT Ejecutada:', style: TextStyle(fontSize: 11, color: textSecondary)),
                          Text(
                            schedule.lastWorkOrderId!,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: primary,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Tipo de Intervención:', style: TextStyle(fontSize: 11, color: textSecondary)),
                          Text(
                            schedule.maintenanceType.isNotEmpty ? schedule.maintenanceType : 'Preventivo General',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Fecha de Inicio Base:', style: TextStyle(fontSize: 11, color: textSecondary)),
                          Text(startDateStr, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary)),
                        ],
                      ),
                    ),
                    if (schedule.lastWorkOrderId != null)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Última OT Ejecutada:', style: TextStyle(fontSize: 11, color: textSecondary)),
                            Text(
                              schedule.lastWorkOrderId!,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: primary,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              if (schedule.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Objetivo / Procedimiento General:', style: TextStyle(fontSize: 11, color: textSecondary)),
                const SizedBox(height: 2),
                Text(schedule.description, style: TextStyle(fontSize: 12.5, color: textPrimary)),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyActivitiesNotice(Color borderColor, Color sectionBg, Color textSecondary) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: sectionBg,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 20, color: Color(0xFF64748B)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Este plan preventivo aplica a nivel global sobre el equipo principal (no tiene actividades hijas desglosadas por componente).',
              style: TextStyle(fontSize: 12.5, color: textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivityCard(
    BuildContext context,
    PreventiveChildActivity act,
    bool isDark,
    Color borderColor,
    Color cardBg,
    Color textPrimary,
    Color textSecondary,
  ) {
    final appColors = context.appColors;
    final (actTone, actStatus) = switch (act.alertLevel) {
      PreventiveAlertLevel.overdue => (
          AppBadgeTone.danger,
          'Vencido (${act.daysRemaining.abs()}d)',
        ),
      PreventiveAlertLevel.urgent => (
          AppBadgeTone.warning,
          'Urgente (${act.daysRemaining}d)',
        ),
      PreventiveAlertLevel.upcoming => (
          AppBadgeTone.warning,
          'Próximo (${act.daysRemaining}d)',
        ),
      PreventiveAlertLevel.onSchedule => (
          AppBadgeTone.success,
          'Al día (${act.daysRemaining}d)',
        ),
    };

    final actNextStr = '${act.nextDate.day.toString().padLeft(2, "0")}/'
        '${act.nextDate.month.toString().padLeft(2, "0")}/'
        '${act.nextDate.year}';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 440;
          final freqChip = AppBadge(
            label: act.frequencyLabel,
            tone: AppBadgeTone.neutral,
            compact: true,
          );
          final statusChip = AppBadge(
            label: actStatus,
            tone: actTone,
            compact: true,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: AppRadius.allSm,
                      border: Border.all(color: borderColor),
                    ),
                    child: const Icon(Icons.build_outlined, size: 15, color: Color(0xFF475569)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${act.childAssetId} · ${act.childAssetName}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary),
                        ),
                        Text(
                          'Nivel: ${act.childAssetLevel}',
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  if (!isCompact) ...[
                    freqChip,
                    const SizedBox(width: 8),
                    statusChip,
                  ],
                ],
              ),
              if (isCompact) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [freqChip, statusChip],
                ),
              ],
              const SizedBox(height: 8),
              Divider(color: borderColor, height: 1),
              const SizedBox(height: 8),

              // Tarea
              if (isCompact) ...[
                Text('Tarea / Procedimiento:', style: TextStyle(fontSize: 11, color: textSecondary)),
                const SizedBox(height: 2),
                Text(act.description, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: textPrimary)),
                const SizedBox(height: 8),
                Text('Próximo Mantenimiento:', style: TextStyle(fontSize: 11, color: textSecondary)),
                const SizedBox(height: 2),
                Text(
                  actNextStr,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: act.isOverdue ? appColors.danger : textPrimary,
                  ),
                ),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Tarea / Procedimiento:', style: TextStyle(fontSize: 11, color: textSecondary)),
                          const SizedBox(height: 2),
                          Text(act.description, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: textPrimary)),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Próximo Mantenimiento:', style: TextStyle(fontSize: 11, color: textSecondary)),
                          const SizedBox(height: 2),
                          Text(
                            actNextStr,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: act.isOverdue ? appColors.danger : textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

              // Materiales de la actividad
              if (act.materials.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Insumos / Refacciones requeridas:', style: TextStyle(fontSize: 11, color: textSecondary)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: act.materials.map((m) {
                    return AppBadge(
                      label: '${m.quantity} ${m.unit} - ${m.name}',
                      tone: AppBadgeTone.neutral,
                      compact: true,
                    );
                  }).toList(),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildMaterialsWrap(
    List<PreventiveMaterial> materials,
    Color borderColor,
    Color cardBg,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: borderColor),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: materials.map((m) {
          return AppBadge(
            label: '${m.quantity} ${m.unit} - ${m.name}',
            icon: Icons.handyman_outlined,
            tone: AppBadgeTone.neutral,
          );
        }).toList(),
      ),
    );
  }

  Widget _buildAmendmentCard(BuildContext context, Color textPrimary) {
    final appColors = context.appColors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: appColors.warningContainer,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: appColors.warning.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_user_outlined, size: 16, color: appColors.warning),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Documento de Autorización: ${schedule.amendmentDocNumber}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: appColors.onWarningContainer),
                ),
              ),
            ],
          ),
          if (schedule.amendedBy != null) ...[
            const SizedBox(height: 4),
            Text(
              'Autorizado por: ${schedule.amendedBy}',
              style: TextStyle(fontSize: 11.5, color: textPrimary),
            ),
          ],
          if (schedule.amendmentReason != null && schedule.amendmentReason!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Motivo de la Enmienda: ${schedule.amendmentReason}',
              style: TextStyle(fontSize: 11.5, color: textPrimary, fontStyle: FontStyle.italic),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context, bool isPaused, Color borderColor, Color sectionBg, bool isMobile) {
    final primary = Theme.of(context).colorScheme.primary;
    if (isMobile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: sectionBg,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(AppRadius.lg)),
          border: Border(top: BorderSide(color: borderColor)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canGenerateOt && !isPaused && onGenerateOt != null)
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  onGenerateOt?.call();
                },
                icon: const Icon(Icons.assignment_add, size: 16),
                label: const Text('Generar OT Preventiva'),
                style: FilledButton.styleFrom(
                  backgroundColor: primary,
                  shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            if (canGenerateOt && !isPaused && onGenerateOt != null)
              const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                  child: const Text('Cerrar'),
                ),
                Flexible(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (isAdmin && onToggleStatus != null)
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            onToggleStatus?.call();
                          },
                          icon: Icon(isPaused ? Icons.play_arrow : Icons.pause, size: 14),
                          label: Text(isPaused ? 'Reanudar' : 'Pausar'),
                          style: OutlinedButton.styleFrom(
                            shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                        ),
                      if (isAdmin && onAmend != null)
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            onAmend?.call();
                          },
                          icon: const Icon(Icons.edit_note, size: 14),
                          label: const Text('Modificar'),
                          style: OutlinedButton.styleFrom(
                            shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      decoration: BoxDecoration(
        color: sectionBg,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(AppRadius.lg)),
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (isAdmin && onToggleStatus != null)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    onToggleStatus?.call();
                  },
                  icon: Icon(isPaused ? Icons.play_arrow : Icons.pause, size: 16),
                  label: Text(isPaused ? 'Reanudar Plan' : 'Pausar Plan'),
                  style: OutlinedButton.styleFrom(
                    shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              if (isAdmin && onAmend != null)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    onAmend?.call();
                  },
                  icon: const Icon(Icons.edit_note, size: 16),
                  label: const Text('Modificar (Gerencial)'),
                  style: OutlinedButton.styleFrom(
                    shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              if (canGenerateOt && !isPaused && onGenerateOt != null)
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    onGenerateOt?.call();
                  },
                  icon: const Icon(Icons.assignment_add, size: 16),
                  label: const Text('Generar OT Preventiva'),
                  style: FilledButton.styleFrom(
                    backgroundColor: primary,
                    shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}


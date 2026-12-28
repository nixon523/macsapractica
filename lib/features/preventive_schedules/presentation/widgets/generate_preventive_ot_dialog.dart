import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/widgets/app_badge.dart';
import '../../../../app/widgets/app_dialog.dart';
import '../../../../app/widgets/app_feedback.dart';
import '../../domain/entities/preventive_schedule.dart';
import '../viewmodels/preventive_schedule_viewmodel.dart';

class GeneratePreventiveOtDialog extends StatefulWidget {
  const GeneratePreventiveOtDialog({
    super.key,
    required this.schedule,
  });

  final PreventiveSchedule schedule;

  @override
  State<GeneratePreventiveOtDialog> createState() =>
      _GeneratePreventiveOtDialogState();
}

class _GeneratePreventiveOtDialogState
    extends State<GeneratePreventiveOtDialog> {
  late int _selectedYear;
  late int _selectedMonth;
  bool _isGenerating = false;

  static const List<String> _monthNames = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    // Si la próxima fecha del plan está en el futuro, sugerir ese mes
    if (widget.schedule.nextDate.isAfter(now)) {
      _selectedYear = widget.schedule.nextDate.year;
      _selectedMonth = widget.schedule.nextDate.month;
    } else {
      _selectedYear = now.year;
      _selectedMonth = now.month;
    }
  }

  Future<void> _handleGenerate() async {
    final vm = context.read<PreventiveScheduleViewModel>();
    final schedule = widget.schedule;
    final activeOt = vm.getActiveWorkOrder(schedule.id);

    if (schedule.activities.isEmpty && activeOt != null) {
      AppFeedback.showWarning(
        context,
        'El plan preventivo ya tiene la orden ${activeOt.id} activa (${activeOt.statusLabel}).',
      );
      return;
    }

    final daysRemaining = schedule.daysRemaining;
    if (schedule.activities.isEmpty && daysRemaining > 7) {
      AppFeedback.showWarning(
        context,
        'Faltan $daysRemaining días. Solo se puede generar dentro de los 7 días previos a la fecha programada.',
      );
      return;
    }

    // Si se genera de forma anticipada (1 a 7 días antes), pedir confirmación explícita
    if (daysRemaining > 0 && daysRemaining <= 7) {
      final confirmEarly = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Generación anticipada'),
          content: Text(
            'Este mantenimiento preventivo está programado para dentro de $daysRemaining día(s). '
            '¿Confirmas generar la Orden de Trabajo de forma anticipada?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Sí, generar OT'),
            ),
          ],
        ),
      );
      if (confirmEarly != true || !mounted) return;
    }

    setState(() => _isGenerating = true);

    try {
      final otId = await vm.generateMonthlyWorkOrder(
        widget.schedule.id,
        year: _selectedYear,
        month: _selectedMonth,
      );

      if (!mounted) return;

      if (otId != null && otId.isNotEmpty) {
        AppFeedback.showSuccess(
          context,
          '¡Orden de Trabajo preventiva $otId generada con éxito!',
        );
        Navigator.pop(context, true);
      } else {
        AppFeedback.showError(
          context,
          vm.errorMessage.isNotEmpty
              ? vm.errorMessage
              : 'No se pudo generar la OT preventiva.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isGenerating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final schedule = widget.schedule;
    final vm = context.watch<PreventiveScheduleViewModel>();
    final activeOt = vm.getActiveWorkOrder(schedule.id);

    final includedActs = schedule.activitiesDueInPeriod(
      year: _selectedYear,
      month: _selectedMonth,
    );

    final excludedActs = schedule.activitiesNotDueInPeriod(
      year: _selectedYear,
      month: _selectedMonth,
    );

    // Materiales de las actividades incluidas
    final includedMaterials = <PreventiveMaterial>[];
    for (final act in includedActs) {
      includedMaterials.addAll(act.materials);
    }
    // Si no hay sub-actividades pero el plan tiene materiales propios y vence en este mes
    if (schedule.activities.isEmpty &&
        schedule.nextDate.year == _selectedYear &&
        schedule.nextDate.month == _selectedMonth) {
      includedMaterials.addAll(schedule.materials);
    }

    final bool isGlobalBlocked =
        schedule.activities.isEmpty && activeOt != null;
    final bool canGenerate = !isGlobalBlocked &&
        (schedule.activities.isNotEmpty
            ? (includedActs.isNotEmpty || schedule.daysRemaining <= 7)
            : (schedule.daysRemaining <= 7 ||
                (schedule.nextDate.year == _selectedYear &&
                    schedule.nextDate.month == _selectedMonth &&
                    schedule.daysRemaining <= 7)));

    final currentYear = DateTime.now().year;
    final years = [currentYear - 1, currentYear, currentYear + 1, currentYear + 2];
    final isMobile = MediaQuery.sizeOf(context).width < 600;

    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final appColors = context.appColors;

    return AppDialog(
      maxWidth: 680,
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: primary.withValues(alpha: 0.08),
          borderRadius: AppRadius.allMd,
        ),
        child: Icon(Icons.assignment_turned_in, color: primary, size: 22),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Generar Orden de Trabajo Preventiva',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          Text(
            'Plan ${schedule.id} · ${schedule.assetName.isNotEmpty ? schedule.assetName : schedule.assetId}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.normal,
              color: Color(0xFF64748B),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
              if (activeOt != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: appColors.warningContainer,
                    borderRadius: AppRadius.allMd,
                    border: Border.all(color: appColors.warning.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.warning_amber_rounded, color: appColors.warning, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Orden activa existente: ${activeOt.id}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: appColors.onWarningContainer,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Este plan preventivo ya tiene la orden ${activeOt.id} en estado "${activeOt.statusLabel}". No se puede generar otra OT mientras la actual continúe abierta.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: appColors.onWarningContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              // Selector de Periodo (Mes y Año)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: appColors.neutralSurface,
                  borderRadius: AppRadius.allMd,
                  border: Border.all(color: appColors.neutralBorder),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 420;
                    final monthField = DropdownButtonFormField<int>(
                      value: _selectedMonth,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Mes',
                        border: OutlineInputBorder(borderRadius: AppRadius.allMd),
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: List.generate(12, (index) {
                        return DropdownMenuItem(
                          value: index + 1,
                          child: Text(_monthNames[index]),
                        );
                      }),
                      onChanged: (m) {
                        if (m != null) setState(() => _selectedMonth = m);
                      },
                    );

                    final yearField = DropdownButtonFormField<int>(
                      value: _selectedYear,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Año',
                        border: OutlineInputBorder(borderRadius: AppRadius.allMd),
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: years.map((y) {
                        return DropdownMenuItem(value: y, child: Text('$y'));
                      }).toList(),
                      onChanged: (y) {
                        if (y != null) setState(() => _selectedYear = y);
                      },
                    );

                    if (isCompact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.event_note, size: 18, color: appColors.textSecondary),
                              const SizedBox(width: 8),
                              Text(
                                'Periodo Objetivo:',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: appColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(flex: 3, child: monthField),
                              const SizedBox(width: 8),
                              Expanded(flex: 2, child: yearField),
                            ],
                          ),
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Icon(Icons.event_note, size: 20, color: appColors.textSecondary),
                        const SizedBox(width: 10),
                        Text(
                          'Periodo Objetivo:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: appColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(flex: 3, child: monthField),
                        const SizedBox(width: 8),
                        Expanded(flex: 2, child: yearField),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Sección 1: Actividades que SÍ corresponden al periodo
              Row(
                children: [
                  Icon(Icons.check_circle_outline, color: primary, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Tareas a Realizar en este Periodo (${includedActs.isNotEmpty ? includedActs.length : (canGenerate ? 1 : 0)}):',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: appColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              if (canGenerate) ...[
                if (includedActs.isNotEmpty) ...[
                  ...includedActs.map((act) {
                    final isOverdue = act.isOverdue;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: AppRadius.allMd,
                        border: Border.all(color: appColors.neutralBorder),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(Icons.task_alt, size: 16, color: primary),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${act.childAssetName} (${act.childAssetId})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: appColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  act.description,
                                  style: TextStyle(fontSize: 11.5, color: appColors.textSecondary),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    AppBadge(
                                      label: 'Prog: ${act.nextDate.day.toString().padLeft(2, '0')}/${act.nextDate.month.toString().padLeft(2, '0')}/${act.nextDate.year}',
                                      tone: isOverdue ? AppBadgeTone.danger : AppBadgeTone.neutral,
                                      compact: true,
                                    ),
                                    AppBadge(
                                      label: 'Frecuencia: ${act.frequencyLabel}',
                                      tone: AppBadgeTone.neutral,
                                      compact: true,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: appColors.neutralSurface,
                      borderRadius: AppRadius.allMd,
                      border: Border.all(color: appColors.neutralBorder),
                    ),
                    child: Text(
                      '• Mantenimiento General de Equipo: ${schedule.description.isNotEmpty ? schedule.description : schedule.maintenanceType}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF1F2937)),
                    ),
                  ),
                ],
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: appColors.warningContainer,
                    borderRadius: AppRadius.allMd,
                    border: Border.all(color: appColors.warning.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 20, color: appColors.warning),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'No hay actividades programadas para este equipo en ${_monthNames[_selectedMonth - 1]} de $_selectedYear. No es necesario generar OT para este mes.',
                          style: TextStyle(fontSize: 11.5, color: appColors.onWarningContainer, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Sección 2: Actividades Excluidas (Frecuencias que no corresponden)
              if (excludedActs.isNotEmpty) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(Icons.do_not_disturb_on_outlined, color: appColors.textMuted, size: 17),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Tareas Excluidas para este Periodo (${excludedActs.length}):',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: appColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Estas tareas tienen frecuencias mayores (trimestral, semestral, anual) y no corresponden a este mes:',
                  style: TextStyle(fontSize: 11, color: appColors.textMuted),
                ),
                const SizedBox(height: 6),
                ...excludedActs.map((act) {
                  final tocaBadge = AppBadge(
                    label: 'Toca: ${act.nextDate.day.toString().padLeft(2, '0')}/${act.nextDate.month.toString().padLeft(2, '0')}/${act.nextDate.year}',
                    tone: AppBadgeTone.neutral,
                    compact: true,
                  );
                  return Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: appColors.neutralSurface,
                      borderRadius: AppRadius.allMd,
                      border: Border.all(color: appColors.neutralBorder),
                    ),
                    child: isMobile
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Icon(Icons.schedule, size: 15, color: appColors.textMuted),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '[${act.childAssetId}] ${act.childAssetName}: ${act.description}',
                                      style: TextStyle(fontSize: 11, color: appColors.textSecondary),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    tocaBadge,
                                  ],
                                ),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Icon(Icons.schedule, size: 15, color: appColors.textMuted),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '[${act.childAssetId}] ${act.childAssetName}: ${act.description}',
                                  style: TextStyle(fontSize: 11, color: appColors.textSecondary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              tocaBadge,
                            ],
                          ),
                  );
                }),
              ],

              // Sección 3: Materiales Consolidados
              if (includedMaterials.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Materiales y Repuestos Consolidados:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: appColors.textPrimary),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: includedMaterials.map((m) {
                    return AppBadge(
                      label: '${m.quantity} ${m.unit} - ${m.name}',
                      icon: Icons.handyman_outlined,
                      tone: AppBadgeTone.neutral,
                    );
                  }).toList(),
                ),
              ],

              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: appColors.neutralSurface,
                  borderRadius: AppRadius.allMd,
                  border: Border.all(color: appColors.neutralBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_clock, size: 18, color: appColors.textSecondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'La Orden de Trabajo se creará en estado "Pendiente" y asignará automáticamente el tipo Preventivo Programado.',
                        style: TextStyle(fontSize: 11, color: appColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
      actions: [
        TextButton(
          onPressed: _isGenerating ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: (canGenerate && !_isGenerating && activeOt == null)
              ? _handleGenerate
              : null,
          icon: _isGenerating
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Icon(
                  activeOt != null ? Icons.lock : Icons.bolt,
                  size: 18,
                ),
          label: Text(
            activeOt != null
                ? 'OT Ya Activa (${activeOt.id})'
                : (_isGenerating
                    ? 'Generando OT...'
                    : 'Generar Orden de Trabajo (OT)'),
          ),
        ),
      ],
    );
  }
}

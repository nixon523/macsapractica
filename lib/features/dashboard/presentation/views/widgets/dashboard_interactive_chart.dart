import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';

import '../../../domain/entities/dashboard_analytics.dart';
import '../../viewmodels/dashboard_viewmodel.dart';

/// Gráfico interactivo y analítico para el Balance Operativo de Mantenimiento.
///
/// Compara en tiempo real:
/// - 🔴 Averías Activas / Reportadas
/// - 🟠 Órdenes de Trabajo Pendientes / en proceso
/// - 🟢 Órdenes de Trabajo Completadas / cerradas
///
/// Permite filtrado interactivo por Semana, Mes, Año o Todo el Histórico,
/// alternar series visibles y hacer clic para ver el diagnóstico detallado.
class DashboardInteractiveChart extends StatelessWidget {
  const DashboardInteractiveChart({
    super.key,
    required this.viewModel,
  });

  final DashboardViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;
    final points = viewModel.chartPoints;
    final selectedIndex = viewModel.selectedChartPointIndex;
    final activePoint = (selectedIndex != null && selectedIndex < points.length)
        ? points[selectedIndex]
        : (points.isNotEmpty ? points.last : null);

    return Container(
      decoration: BoxDecoration(
        color: appColors.surfaceCard,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: appColors.neutralBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Cabecera con Título y Selector de Periodo
          _buildHeader(context),
          Divider(height: 1, thickness: 1, color: appColors.neutralBorder),

          // 2. Barra de Leyenda Interactiva y KPIs de Resumen
          _buildLegendAndSummaryBar(context),

          // 3. Área del Gráfico de Barras Agrupadas
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: _buildChartArea(context, points, selectedIndex),
          ),

          // 4. Detalle / Tooltip Interactivo del Punto Seleccionado
          if (activePoint != null) ...[
            Divider(height: 1, thickness: 1, color: appColors.neutralBorder),
            _buildInteractiveDetailCard(context, activePoint),
          ],
        ],
      ),
    );
  }

  /// Encabezado con título, filtro de tipo OT y selectores de periodo
  Widget _buildHeader(BuildContext context) {
    final appColors = context.appColors;
    final theme = Theme.of(context);
    final subtitle = switch (viewModel.workOrderFilter) {
      DashboardWorkOrderFilter.corrective =>
        'Balance 1:1 · Averías vs OTs Correctivas (cierre real)',
      DashboardWorkOrderFilter.all =>
        'Flujo total (Correctivas + Preventivas · cierre real)',
      DashboardWorkOrderFilter.preventive =>
        'Programa Preventivo · Abiertas vs Completadas',
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: AppRadius.allSm,
                    ),
                    child: Icon(
                      Icons.bar_chart_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Balance Operativo y Flujo de Mantenimiento',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: appColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 11,
                            color: appColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Selector de Periodos (Semana, Mes, Año, Histórico, Rango personalizado)
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: appColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: appColors.neutralBorder),
                ),
                child: Wrap(
                  spacing: 2,
                  runSpacing: 2,
                  children: DashboardChartPeriod.values.map((period) {
                    final isSelected = viewModel.chartPeriod == period;
                    return InkWell(
                      onTap: () async {
                        if (period == DashboardChartPeriod.personalizado) {
                          final picked = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(2022),
                            lastDate: DateTime(2035),
                            initialDateRange: DateTimeRange(
                              start: viewModel.activePeriodStart,
                              end: viewModel.activePeriodEnd,
                            ),
                            helpText: 'Seleccionar rango de análisis',
                            saveText: 'Aplicar',
                          );
                          if (picked != null) {
                            viewModel.setCustomDateRange(
                              picked.start,
                              picked.end,
                            );
                          }
                        } else {
                          viewModel.setChartPeriod(period);
                        }
                      },
                      borderRadius: AppRadius.allSm,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected ? appColors.surfaceCard : Colors.transparent,
                          borderRadius: AppRadius.allSm,
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 2,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (period ==
                                DashboardChartPeriod.personalizado) ...[
                              Icon(
                                Icons.date_range_outlined,
                                size: 12,
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : appColors.textMuted,
                              ),
                              const SizedBox(width: 3),
                            ],
                            Text(
                              period.label,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isSelected
                                    ? appColors.textPrimary
                                    : appColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Filtro de tipo de OTs + indicador exacto del rango activo
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: DashboardWorkOrderFilter.values.map((filter) {
                  final active = viewModel.workOrderFilter == filter;
                  return InkWell(
                    onTap: () => viewModel.setWorkOrderFilter(filter),
                    borderRadius: AppRadius.allMd,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? theme.colorScheme.primary
                            : appColors.surfaceElevated,
                        borderRadius: AppRadius.allMd,
                        border: Border.all(
                          color: active
                              ? theme.colorScheme.primary
                              : appColors.neutralBorder,
                        ),
                      ),
                      child: Text(
                        filter.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              active ? FontWeight.w600 : FontWeight.w500,
                          color: active
                              ? theme.colorScheme.onPrimary
                              : appColors.textSecondary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              Text(
                viewModel.activePeriodDescription,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: appColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Leyenda interactiva que permite ocultar o mostrar series
  Widget _buildLegendAndSummaryBar(BuildContext context) {
    final appColors = context.appColors;
    final rate = viewModel.overallResolutionRate;
    final rateText =
        rate != null ? 'Efectividad: ${rate.toStringAsFixed(0)}%' : 'Efectividad: —';
    final rateColor = rate == null
        ? appColors.textMuted
        : (rate >= 70
            ? appColors.success
            : (rate >= 40 ? appColors.warning : appColors.danger));
    final rateBg = rate == null
        ? appColors.surfaceElevated
        : (rate >= 70
            ? appColors.successContainer
            : (rate >= 40 ? appColors.warningContainer : appColors.dangerContainer));

    return Container(
      color: appColors.neutralSurface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 6,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (viewModel.workOrderFilter !=
                  DashboardWorkOrderFilter.preventive)
                _buildSeriesToggle(
                  appColors: appColors,
                  label: 'Averías',
                  count: viewModel.totalAveriasInPeriod,
                  color: appColors.danger,
                  isActive: viewModel.showAveriasSeries,
                  onTap: viewModel.toggleAveriasSeries,
                ),
              _buildSeriesToggle(
                appColors: appColors,
                label: 'OTs Abiertas',
                count: viewModel.totalPendingInPeriod,
                color: appColors.warning,
                isActive: viewModel.showPendingSeries,
                onTap: viewModel.togglePendingSeries,
              ),
              _buildSeriesToggle(
                appColors: appColors,
                label: 'OTs Completadas',
                count: viewModel.totalCompletedInPeriod,
                color: appColors.success,
                isActive: viewModel.showCompletedSeries,
                onTap: viewModel.toggleCompletedSeries,
              ),
              if (viewModel.workOrderFilter !=
                      DashboardWorkOrderFilter.preventive &&
                  viewModel.totalUnassignedBreakdownsInPeriod > 0)
                Tooltip(
                  message:
                      'Averías reportadas que aún no tienen Orden de Trabajo asignada',
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: appColors.dangerContainer,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: appColors.danger.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      'Sin OT: ${viewModel.totalUnassignedBreakdownsInPeriod}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: appColors.danger,
                      ),
                    ),
                  ),
                ),
              if (viewModel.totalCancelledInPeriod > 0)
                Tooltip(
                  message: 'Órdenes canceladas (excluidas de abiertas/cerradas)',
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: appColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: appColors.borderStrong),
                    ),
                    child: Text(
                      'Canceladas: ${viewModel.totalCancelledInPeriod}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: appColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          // Tasa de Resolución global del periodo
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: rateBg,
              borderRadius: AppRadius.allSm,
              border: Border.all(
                color: rateColor.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  rate == null ? Icons.remove : Icons.trending_up,
                  size: 13,
                  color: rateColor,
                ),
                const SizedBox(width: 4),
                Text(
                  rateText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: rateColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Toggle interactivo para encender/apagar una serie
  Widget _buildSeriesToggle({
    required AppColors appColors,
    required String label,
    required int count,
    required Color color,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: isActive ? color : color.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(2),
                border: Border.all(
                  color: isActive ? color : appColors.textMuted,
                  width: 1,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$label: ',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: isActive
                    ? appColors.textSecondary
                    : appColors.textMuted,
              ),
            ),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: isActive ? color : appColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lienzo del gráfico con barras agrupadas proporcionales y escala Y
  Widget _buildChartArea(
    BuildContext context,
    List<DashboardChartPoint> points,
    int? selectedIndex,
  ) {
    final appColors = context.appColors;
    final theme = Theme.of(context);

    if (points.isEmpty) {
      return SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'No hay datos registrados para este periodo.',
            style: TextStyle(fontSize: 12, color: appColors.textMuted),
          ),
        ),
      );
    }

    final showBreakdownsBar = viewModel.showAveriasSeries &&
        viewModel.workOrderFilter != DashboardWorkOrderFilter.preventive;

    // Calcular el valor máximo para escalar la altura de las barras
    int maxValue = 1;
    for (final p in points) {
      if (showBreakdownsBar && p.averiasCount > maxValue) {
        maxValue = p.averiasCount;
      }
      if (viewModel.showPendingSeries && p.pendingWorkOrdersCount > maxValue) {
        maxValue = p.pendingWorkOrdersCount;
      }
      if (viewModel.showCompletedSeries &&
          p.completedWorkOrdersCount > maxValue) {
        maxValue = p.completedWorkOrdersCount;
      }
    }

    const chartHeight = 160.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        const minColWidth = 38.0;
        final availableWidth = constraints.maxWidth;
        final needsScroll = points.length * minColWidth > availableWidth;
        final totalWidth = needsScroll
            ? points.length * minColWidth
            : availableWidth;
        final colWidth = totalWidth / points.length;

        final chartContent = SizedBox(
          width: totalWidth,
          child: Column(
            children: [
              // Área de barras con líneas guía de fondo
              SizedBox(
                height: chartHeight,
                child: Stack(
                  children: [
                    // 1. Líneas de referencia horizontales (Grid)
                    Positioned.fill(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _buildGridLine(appColors, '$maxValue'),
                          _buildGridLine(appColors, '${(maxValue / 2).ceil()}'),
                          _buildGridLine(appColors, '0'),
                        ],
                      ),
                    ),

                    // 2. Columnas de barras agrupadas interactivas
                    Positioned.fill(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: List.generate(points.length, (index) {
                          final point = points[index];
                          final isSelected = selectedIndex == index;

                          return SizedBox(
                            width: colWidth,
                            child: InkWell(
                              onTap: () => viewModel.selectChartPoint(index),
                              borderRadius: AppRadius.allSm,
                              hoverColor: appColors.surfaceElevated.withValues(alpha: 0.5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? theme.colorScheme.primary.withValues(alpha: 0.10)
                                      : Colors.transparent,
                                  borderRadius: AppRadius.allSm,
                                  border: isSelected
                                      ? Border.all(
                                          color: theme.colorScheme.primary
                                              .withValues(alpha: 0.35),
                                        )
                                      : null,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    // Barra 1: Averías
                                    if (showBreakdownsBar)
                                      _buildSingleBar(
                                        value: point.averiasCount,
                                        maxValue: maxValue,
                                        maxHeight: chartHeight - 16,
                                        color: appColors.danger,
                                        emptyColor: appColors.neutralBorder,
                                      ),

                                    // Barra 2: OTs Pendientes
                                    if (viewModel.showPendingSeries)
                                      _buildSingleBar(
                                        value: point.pendingWorkOrdersCount,
                                        maxValue: maxValue,
                                        maxHeight: chartHeight - 16,
                                        color: appColors.warning,
                                        emptyColor: appColors.neutralBorder,
                                      ),

                                    // Barra 3: OTs Completadas
                                    if (viewModel.showCompletedSeries)
                                      _buildSingleBar(
                                        value: point.completedWorkOrdersCount,
                                        maxValue: maxValue,
                                        maxHeight: chartHeight - 16,
                                        color: appColors.success,
                                        emptyColor: appColors.neutralBorder,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 6),

              // Etiquetas de texto en el eje X
              Row(
                children: List.generate(points.length, (index) {
                  final point = points[index];
                  final isSelected = selectedIndex == index;

                  return SizedBox(
                    width: colWidth,
                    child: Text(
                      point.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected
                            ? theme.colorScheme.primary
                            : appColors.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }),
              ),
            ],
          ),
        );

        if (needsScroll) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: chartContent,
          );
        }
        return chartContent;
      },
    );
  }

  /// Línea horizontal de referencia
  Widget _buildGridLine(AppColors appColors, String label) {
    return Row(
      children: [
        SizedBox(
          width: 22,
          child: Text(
            label,
            style: TextStyle(fontSize: 9, color: appColors.textMuted),
            textAlign: TextAlign.right,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Divider(
            height: 1,
            thickness: 0.8,
            color: appColors.neutralBorder,
          ),
        ),
      ],
    );
  }

  /// Barra individual animada y proporcional
  Widget _buildSingleBar({
    required int value,
    required int maxValue,
    required double maxHeight,
    required Color color,
    required Color emptyColor,
  }) {
    final barHeight = value > 0 ? (value / maxValue) * maxHeight : 2.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: Tooltip(
        message: '$value',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          width: 6.5,
          height: barHeight.clamp(2.0, maxHeight),
          decoration: BoxDecoration(
            color: value > 0 ? color : emptyColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          ),
        ),
      ),
    );
  }

  /// Tarjeta de detalle interactivo al seleccionar o hacer clic en un punto
  Widget _buildInteractiveDetailCard(
    BuildContext context,
    DashboardChartPoint point,
  ) {
    final appColors = context.appColors;
    final theme = Theme.of(context);
    final rate = point.resolutionRate;
    final hasActivity = point.hasWorkload;
    final isGood = rate != null && rate >= 70.0;
    final rateLabel = rate != null
        ? 'Efectividad: ${rate.toStringAsFixed(0)}%'
        : 'Efectividad: —';
    final rateColor = rate == null
        ? appColors.textMuted
        : (isGood ? appColors.success : appColors.warning);

    final openDetails = <String>[
      if (point.waitingWorkOrdersCount > 0)
        '${point.waitingWorkOrdersCount} en espera',
      if (point.inProgressWorkOrdersCount > 0)
        '${point.inProgressWorkOrdersCount} en progreso',
      if (point.pausedWorkOrdersCount > 0)
        '${point.pausedWorkOrdersCount} pausadas',
      if (point.reviewPendingWorkOrdersCount > 0)
        '${point.reviewPendingWorkOrdersCount} por validar',
      if (point.rescheduledWorkOrdersCount > 0)
        '${point.rescheduledWorkOrdersCount} reprog.',
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      color: appColors.neutralSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Detalle del corte: ${point.label} (${point.sublabel})',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: appColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                rateLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: rateColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (viewModel.workOrderFilter !=
                  DashboardWorkOrderFilter.preventive)
                _buildMetricChip(
                  label: 'Averías Reportadas',
                  value: '${point.averiasCount}',
                  color: appColors.danger,
                ),
              if (point.unassignedBreakdownsCount > 0 &&
                  viewModel.workOrderFilter !=
                      DashboardWorkOrderFilter.preventive)
                _buildMetricChip(
                  label: 'Sin OT Asignada',
                  value: '${point.unassignedBreakdownsCount}',
                  color: appColors.danger,
                ),
              _buildMetricChip(
                label: 'OTs Abiertas',
                value: '${point.pendingWorkOrdersCount}',
                color: appColors.warning,
              ),
              _buildMetricChip(
                label: 'OTs Completadas (cierre)',
                value: '${point.completedWorkOrdersCount}',
                color: appColors.success,
              ),
              if (point.cancelledWorkOrdersCount > 0)
                _buildMetricChip(
                  label: 'Canceladas',
                  value: '${point.cancelledWorkOrdersCount}',
                  color: appColors.textMuted,
                ),
            ],
          ),

          if (openDetails.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Desglose abiertas: ${openDetails.join(' · ')}',
              style: TextStyle(
                fontSize: 11,
                color: appColors.warning,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],

          const SizedBox(height: 6),
          Text(
            !hasActivity
                ? 'Sin actividad operativa registrada en este corte.'
                : (isGood
                    ? 'Buen balance: alta tasa de cierre efectivo respecto a las órdenes abiertas y fallas del corte.'
                    : (point.unassignedBreakdownsCount > 0
                        ? 'Atención: hay ${point.unassignedBreakdownsCount} avería(s) sin OT asignada y ${point.pendingWorkOrdersCount} OT(s) aún abiertas.'
                        : 'Carga en proceso: ${point.pendingWorkOrdersCount} orden(es) requieren ejecución o doble aprobación.')),
            style: TextStyle(
              fontSize: 11,
              color: !hasActivity
                  ? appColors.textMuted
                  : (isGood
                      ? appColors.success
                      : appColors.warning),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricChip({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(fontSize: 11, color: color),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}


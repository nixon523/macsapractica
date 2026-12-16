import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';
import 'package:provider/provider.dart';

import '../../../../app/widgets/app_dialog.dart';
import '../../../../core/utils/universal_file_saver.dart';
import '../../../assets/presentation/reports/asset_report_preview_view.dart';
import '../../../auth_permissions/domain/entities/user_role.dart';
import '../../../auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import '../../../breakdown_reports/domain/entities/breakdown_report.dart';
import '../../../breakdown_reports/presentation/reports/breakdown_report_filter_dialog.dart';
import '../../../preventive_schedules/domain/entities/preventive_schedule.dart';
import '../../../work_orders/domain/entities/work_order.dart';
import '../../../work_orders/presentation/reports/work_order_report_filter_dialog.dart';
import '../../../work_orders/presentation/views/work_order_detail_view.dart';
import '../../domain/entities/cost_center_maintenance_stats.dart';
import '../../domain/entities/dashboard_stats.dart';
import '../reports/dashboard_executive_excel_builder.dart';
import '../reports/dashboard_executive_pdf_builder.dart';
import '../viewmodels/dashboard_viewmodel.dart';
import 'widgets/dashboard_executive_insights.dart';
import 'widgets/dashboard_interactive_chart.dart';

/// Tablero General de Control Ejecutivo y Operativo.
///
/// Diseño corporativo alineado a estándares ejecutivos:
/// - Fila de 5 tarjetas clave (Activos, Operatividad, Fuera de Servicio, Servicios Próximos, Cumplimiento).
/// - Panel central con priorización estricta de Órdenes de Trabajo pendientes, Averías abiertas y Agenda Preventiva.
/// - Panel lateral con Distribución por Área e indicadores de atención inmediata.
class DashboardView extends StatefulWidget {
  const DashboardView({super.key, this.onNavigateToSection});

  final ValueChanged<String>? onNavigateToSection;

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  int _selectedPendingTab = 0; // 0: OTs Pendientes, 1: Averías Abiertas, 2: Agenda Preventiva

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DashboardViewModel>().loadDashboard();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DashboardViewModel>();
    final stats = vm.stats;
    final isMobile = MediaQuery.sizeOf(context).width < 600;

    return RefreshIndicator(
      onRefresh: () async => context.read<DashboardViewModel>().loadDashboard(),
      child: Container(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 12 : 24,
            vertical: 20,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Cabecera Ejecutiva
              _buildHeader(context, vm),
              const SizedBox(height: 20),

              if (vm.isLoading && stats == null)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(60),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (vm.errorMessage.isNotEmpty && stats == null)
                _buildErrorCard(context, vm)
              else ...[
                // 2. Barra Global de Filtro Temporal (sincroniza KPIs, Gráficos, Tiempos, CC y Reportes)
                _buildGlobalPeriodFilterBar(context, vm),
                const SizedBox(height: 16),

                // 3. Fila Superior de 6 Métricas Clave
                _buildKpiCardsRow(context, stats, vm),
                const SizedBox(height: 24),

                // 3. Sección Inferior: Panel Principal de Pendientes + Gráfico Interactivo de Balance
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 1050;

                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 6,
                            child: _buildMainPendingPanel(context, vm),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 5,
                            child: _buildSidePanel(context, vm),
                          ),
                        ],
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DashboardInteractiveChart(viewModel: vm),
                        const SizedBox(height: 20),
                        _buildMainPendingPanel(context, vm),
                        const SizedBox(height: 16),
                        _buildSecurityCard(context),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),

                // 4. Confiabilidad, Recurrencias y Tiempos Reales de OTs
                DashboardExecutiveInsights(
                  viewModel: vm,
                  onNavigateToSection: widget.onNavigateToSection,
                ),
                const SizedBox(height: 24),

                // 5. Mantenimientos por Centro de Costo y Tipo
                _buildCostCenterMaintenanceSection(context, vm),
              ],
            ],
          ),
        ),
      ),
    );
  }

  bool _isExportingExcel = false;

  Future<void> _exportDashboardPdf(
    BuildContext context,
    DashboardViewModel vm,
  ) async {
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final periodLabel = vm.activePeriodDescription;
    final filterLabel = vm.workOrderFilter.label;
    final stats = vm.stats;
    final chartPoints = vm.chartPoints;
    final topAssets = vm.topFailingAssets;
    final recurrentFaults = vm.recurrentFaults;
    final timeOverview = vm.workOrderTimeOverview;
    final costCenters = vm.costCenterStats;
    final personnel = vm.personnelProductivity;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AssetReportPreviewView(
          title: 'Reporte Ejecutivo CMMS - Grupo Macsa',
          fileName: 'Dashboard_Ejecutivo_Macsa_$stamp.pdf',
          initialIsPortrait: false,
          pdfBytesBuilder: (format) => DashboardExecutivePdfBuilder.buildPdf(
            stats: stats,
            periodLabel: periodLabel,
            filterLabel: filterLabel,
            chartPoints: chartPoints,
            topAssets: topAssets,
            recurrentFaults: recurrentFaults,
            timeOverview: timeOverview,
            costCenters: costCenters,
            personnelProductivity: personnel,
            pageFormat: format,
          ),
        ),
      ),
    );
  }

  Future<void> _exportDashboardExcel(
    BuildContext context,
    DashboardViewModel vm,
  ) async {
    if (_isExportingExcel) return;
    setState(() => _isExportingExcel = true);
    try {
      final bytes = await DashboardExecutiveExcelBuilder.buildExcel(
        stats: vm.stats,
        periodLabel: vm.activePeriodDescription,
        filterLabel: vm.workOrderFilter.label,
        chartPoints: vm.chartPoints,
        topAssets: vm.topFailingAssets,
        recurrentFaults: vm.recurrentFaults,
        timeOverview: vm.workOrderTimeOverview,
        costCenters: vm.costCenterStats,
        personnelProductivity: vm.personnelProductivity,
      );
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      await UniversalFileSaver.saveFile(
        bytes: bytes,
        fileName: 'Dashboard_Ejecutivo_Macsa_$stamp.xlsx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Excel ejecutivo descargado correctamente.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al exportar Excel: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExportingExcel = false);
    }
  }

  /// Cabecera con título corporativo, exportadores ejecutivos y actualización
  Widget _buildHeader(BuildContext context, DashboardViewModel vm) {
    final appColors = context.appColors;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tablero General de Control',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.4,
                  color: appColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Monitoreo ejecutivo de activos padre, producción, confiabilidad y tiempos reales',
                style: TextStyle(
                  fontSize: 13,
                  color: appColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (vm.isLoading)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            if (context.watch<AuthViewModel>().hasPermission(AppPermissions.dashboardExport)) ...[
              OutlinedButton.icon(
                onPressed: vm.isLoading ? null : () => _exportDashboardPdf(context, vm),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text('Exportar PDF'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: appColors.textSecondary,
                  side: BorderSide(color: appColors.borderStrong),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  backgroundColor: appColors.surfaceCard,
                ),
              ),
              OutlinedButton.icon(
                onPressed: (vm.isLoading || _isExportingExcel)
                    ? null
                    : () => _exportDashboardExcel(context, vm),
                icon: _isExportingExcel
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.table_view_outlined, size: 16),
                label: const Text('Exportar Excel'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: appColors.textSecondary,
                  side: BorderSide(color: appColors.borderStrong),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  backgroundColor: appColors.surfaceCard,
                ),
              ),
            ],
            OutlinedButton.icon(
              onPressed: () => context.read<DashboardViewModel>().loadDashboard(),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Actualizar'),
              style: OutlinedButton.styleFrom(
                foregroundColor: appColors.textSecondary,
                side: BorderSide(color: appColors.borderStrong),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                backgroundColor: appColors.surfaceCard,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Barra unificada de periodo temporal que controla KPIs, gráficos, analítica y exportes
  Widget _buildGlobalPeriodFilterBar(
    BuildContext context,
    DashboardViewModel vm,
  ) {
    final appColors = context.appColors;
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: appColors.surfaceCard,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: appColors.neutralBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Icon(
                Icons.calendar_month_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              Text(
                'Periodo activo:',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: appColors.textPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: appColors.infoContainer,
                  borderRadius: AppRadius.allMd,
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  vm.activePeriodDescription,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              if (vm.isRefreshingStats)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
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
                final isSelected = vm.chartPeriod == period;
                return InkWell(
                  onTap: () async {
                    if (period == DashboardChartPeriod.personalizado) {
                      final picked = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2022),
                        lastDate: DateTime(2035),
                        initialDateRange: DateTimeRange(
                          start: vm.activePeriodStart,
                          end: vm.activePeriodEnd,
                        ),
                        helpText: 'Seleccionar rango de análisis',
                        saveText: 'Aplicar',
                      );
                      if (picked != null) {
                        vm.setCustomDateRange(picked.start, picked.end);
                      }
                    } else {
                      vm.setChartPeriod(period);
                    }
                  },
                  borderRadius: AppRadius.allSm,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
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
                        if (period == DashboardChartPeriod.personalizado) ...[
                          Icon(
                            Icons.date_range_outlined,
                            size: 13,
                            color: isSelected
                                ? theme.colorScheme.primary
                                : appColors.textMuted,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          period.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                isSelected ? FontWeight.bold : FontWeight.w500,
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
    );
  }

  /// Fila de 6 tarjetas métricas ejecutivas (2x3 o 1x6) con diferenciación Padre, Proceso y periodo activo
  Widget _buildKpiCardsRow(
    BuildContext context,
    DashboardStats? stats,
    DashboardViewModel vm,
  ) {
    final totalParentAssets = stats?.totalAssets ?? 0;
    final activeParentAssets = stats?.activeAssets ?? 0;
    final inactiveParentAssets = stats?.parentInactiveAssets ?? 0;
    final processActive = stats?.processParentActiveAssets ?? 0;
    final processTotal = stats?.processParentTotalAssets ?? 0;
    final generalActive = stats?.generalParentActiveAssets ?? 0;
    final generalTotal = stats?.generalParentTotalAssets ?? 0;

    final operativityPct = stats?.parentOperativityPct ?? 100.0;
    final openBreakdowns = stats?.openBreakdowns ?? vm.openBreakdowns.length;
    final totalBreakdownsPeriod = stats?.totalBreakdownsInPeriod ??
        (vm.isFilteredByDate ? vm.totalAveriasInPeriod : openBreakdowns);
    final resolvedBreakdownsPeriod = stats?.resolvedBreakdownsInPeriod ?? 0;
    final globalOpenBreakdowns = stats?.globalOpenBreakdowns ?? openBreakdowns;
    final unassignedBreakdowns = stats?.unassignedBreakdowns ?? 0;
    final openProcessBreakdowns = stats?.openProcessBreakdowns ?? 0;

    final pendingOrders = stats?.pendingWorkOrders ?? vm.pendingWorkOrders.length;
    final globalOpenOrders = stats?.globalOpenWorkOrders ?? pendingOrders;
    final completedOrders = stats?.completedWorkOrders ??
        vm.allWorkOrders
            .where((w) => w.status == WorkOrderStatus.completed)
            .length;
    final globalCompletedOrders =
        stats?.globalCompletedWorkOrders ?? completedOrders;
    final cancelledOrders = stats?.cancelledWorkOrders ?? 0;
    final overdueSchedules = stats?.overdueSchedules ?? 0;
    final complianceRate = stats?.pmComplianceRate ?? 100.0;

    final breakdownsValue = vm.isFilteredByDate
        ? '$totalBreakdownsPeriod'
        : '$openBreakdowns';
    final breakdownsSubtitle = vm.isFilteredByDate
        ? '$openBreakdowns abiertas ($openProcessBreakdowns Proc.) · $resolvedBreakdownsPeriod res. · Activas hoy: $globalOpenBreakdowns'
        : (openBreakdowns == 0
            ? 'Sin fallas abiertas'
            : '$openProcessBreakdowns en Proceso · $unassignedBreakdowns sin OT');

    final openOrdersBaseSub =
        '${stats?.waitingWorkOrders ?? 0} esp. · ${stats?.inProgressWorkOrders ?? 0} prog. · ${stats?.rescheduledWorkOrders ?? 0} rep. · ${stats?.reviewPendingWorkOrders ?? 0} val.';
    final openOrdersSubtitle =
        (vm.isFilteredByDate && globalOpenOrders != pendingOrders)
            ? '$openOrdersBaseSub · Backlog hoy: $globalOpenOrders'
            : openOrdersBaseSub;

    final completedSubtitle = vm.isFilteredByDate
        ? 'Cerradas en periodo ($cancelledOrders canc.) · Hist.: $globalCompletedOrders'
        : 'Cerradas y aprobadas · $cancelledOrders cancelada(s)';

    final pmSubtitle = (vm.isFilteredByDate && (stats?.periodPmTotal ?? 0) > 0)
        ? '${stats?.periodPmCompleted ?? 0}/${stats?.periodPmTotal ?? 0} PM cerrados · $overdueSchedules vencidas'
        : (overdueSchedules > 0
            ? '$overdueSchedules vencidas · ${stats?.activeSchedules ?? 0} planes'
            : 'Programa preventivo al día (${stats?.activeSchedules ?? 0} planes)');

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth;
        const spacing = 14.0;

        int columns = 6;
        if (screenWidth < 640) {
          columns = 1;
        } else if (screenWidth < 920) {
          columns = 2;
        } else if (screenWidth < 1380) {
          columns = 3;
        }

        final appColors = context.appColors;
        final theme = Theme.of(context);
        final itemWidth = (screenWidth - (spacing * (columns - 1))) / columns;

        final cards = [
          _buildKpiCard(
            title: 'ACTIVOS PADRE',
            value: '$activeParentAssets / $totalParentAssets',
            subtitle:
                'Proceso: $processActive/$processTotal · Grals: $generalActive/$generalTotal (actual)',
            valueColor: appColors.textPrimary,
            onTap: () => widget.onNavigateToSection?.call('assets'),
          ),
          _buildKpiCard(
            title: 'OPERATIVIDAD PADRE',
            value: '${operativityPct.toStringAsFixed(1)}%',
            subtitle: inactiveParentAssets > 0
                ? '$inactiveParentAssets padre inactivo(s) · Planta actual'
                : 'Todos los equipos padre operativos',
            valueColor: appColors.textPrimary,
            onTap: () => widget.onNavigateToSection?.call('assets'),
          ),
          _buildKpiCard(
            title: vm.isFilteredByDate ? 'AVERÍAS (PERIODO)' : 'AVERÍAS / PAROS',
            value: breakdownsValue,
            subtitle: breakdownsSubtitle,
            valueColor: (vm.isFilteredByDate
                        ? totalBreakdownsPeriod
                        : openBreakdowns) >
                    0
                ? appColors.danger
                : appColors.textSecondary,
            onTap: () => widget.onNavigateToSection?.call('breakdownReports'),
          ),
          _buildKpiCard(
            title: vm.isFilteredByDate ? 'OTs ABIERTAS (PERIODO)' : 'OTs ABIERTAS',
            value: '$pendingOrders',
            subtitle: openOrdersSubtitle,
            valueColor: appColors.textPrimary,
            onTap: () => widget.onNavigateToSection?.call('workOrders'),
          ),
          _buildKpiCard(
            title: vm.isFilteredByDate
                ? 'OTs COMPLETADAS (PERIODO)'
                : 'OTs COMPLETADAS',
            value: '$completedOrders',
            subtitle: completedSubtitle,
            valueColor: appColors.textPrimary,
            onTap: () => widget.onNavigateToSection?.call('workOrders'),
          ),
          _buildKpiCard(
            title: 'CUMPLIMIENTO PM',
            value: '${complianceRate.toStringAsFixed(0)}%',
            subtitle: pmSubtitle,
            valueColor: overdueSchedules > 0
                ? appColors.warning
                : theme.colorScheme.primary,
            onTap: () => widget.onNavigateToSection?.call('preventive'),
          ),
        ];

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards.map((c) => SizedBox(width: itemWidth, child: c)).toList(),
        );
      },
    );
  }

  /// Tarjeta métrica individual con fondo adaptable y tipografía ejecutiva
  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required Color valueColor,
    VoidCallback? onTap,
  }) {
    final appColors = context.appColors;

    return Material(
      color: appColors.surfaceCard,
      borderRadius: AppRadius.allMd,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.allMd,
        hoverColor: appColors.surfaceElevated,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: AppRadius.allMd,
            border: Border.all(color: appColors.neutralBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                  color: appColors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: appColors.textMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Panel principal para mostrar lo pendiente, priorizando OTs y Averías
  Widget _buildMainPendingPanel(BuildContext context, DashboardViewModel vm) {
    final appColors = context.appColors;
    final theme = Theme.of(context);
    final pendingOrders = vm.pendingWorkOrders;
    final openBreakdowns = vm.openBreakdowns;
    final upcomingSchedules = vm.upcomingSchedules;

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
          // Selector de pestaña de pendientes
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: appColors.neutralBorder),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                // Pestañas tipo Segmented Control
                Wrap(
                  spacing: 8,
                  children: [
                    _buildPendingTabButton(
                      index: 0,
                      label: 'Órdenes de Trabajo',
                      count: pendingOrders.length,
                      badgeColor: appColors.warning,
                    ),
                    _buildPendingTabButton(
                      index: 1,
                      label: 'Averías Abiertas',
                      count: openBreakdowns.length,
                      badgeColor: appColors.danger,
                    ),
                    _buildPendingTabButton(
                      index: 2,
                      label: 'Agenda Preventiva',
                      count: upcomingSchedules.length,
                      badgeColor: theme.colorScheme.primary,
                    ),
                  ],
                ),

                // Acciones de reporte y navegación rápida
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (context.watch<AuthViewModel>().hasPermission(AppPermissions.dashboardExport))
                      OutlinedButton.icon(
                        onPressed: () {
                          if (_selectedPendingTab == 0) {
                            WorkOrderReportFilterDialog.show(context, initialOrders: pendingOrders);
                          } else if (_selectedPendingTab == 1) {
                            BreakdownReportFilterDialog.show(context, initialReports: openBreakdowns);
                          } else {
                            widget.onNavigateToSection?.call('preventive');
                          }
                        },
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 14),
                        label: Text(
                          _selectedPendingTab == 0
                              ? 'Reporte OTs'
                              : (_selectedPendingTab == 1 ? 'Reporte Averías' : 'Exportar'),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.colorScheme.primary,
                          side: BorderSide(color: theme.colorScheme.primary),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          shape: RoundedRectangleBorder(borderRadius: AppRadius.allSm),
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () {
                        switch (_selectedPendingTab) {
                          case 0:
                            widget.onNavigateToSection?.call('workOrders');
                          case 1:
                            widget.onNavigateToSection?.call('breakdownReports');
                          case 2:
                            widget.onNavigateToSection?.call('preventive');
                        }
                      },
                      icon: const Icon(Icons.arrow_forward, size: 14),
                      label: Text(
                        _selectedPendingTab == 0
                            ? 'Gestionar OTs'
                            : (_selectedPendingTab == 1
                                ? 'Bandeja Averías'
                                : 'Ver Planes'),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Contenido según pestaña seleccionada
          Padding(
            padding: const EdgeInsets.all(16),
            child: switch (_selectedPendingTab) {
              0 => _buildWorkOrdersTable(context, pendingOrders),
              1 => _buildBreakdownsTable(context, openBreakdowns),
              _ => _buildPreventiveScheduleTable(context, upcomingSchedules),
            },
          ),
        ],
      ),
    );
  }

  /// Botón de pestaña con badge numérico
  Widget _buildPendingTabButton({
    required int index,
    required String label,
    required int count,
    required Color badgeColor,
  }) {
    final appColors = context.appColors;
    final isSelected = _selectedPendingTab == index;

    return Material(
      color: isSelected ? appColors.surfaceElevated : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => setState(() => _selectedPendingTab = index),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? appColors.borderStrong : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? appColors.textPrimary
                      : appColors.textMuted,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: isSelected ? 0.15 : 0.1),
                  borderRadius: AppRadius.allMd,
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tabla de Órdenes de Trabajo Pendientes (priorizando Alta > Media > Baja)
  Widget _buildWorkOrdersTable(BuildContext context, List<WorkOrder> orders) {
    final appColors = context.appColors;

    if (orders.isEmpty) {
      return _buildEmptyState(
        icon: Icons.check_circle_outline,
        title: 'Al día',
        message: 'No hay órdenes de trabajo pendientes ni en progreso en este momento.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(appColors.neutralSurface),
              headingTextStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: appColors.textMuted,
              ),
              dataTextStyle: TextStyle(
                fontSize: 12.5,
                color: appColors.textPrimary,
              ),
              horizontalMargin: 12,
              columnSpacing: 20,
              dataRowMinHeight: 48,
              dataRowMaxHeight: 56,
              columns: const [
                DataColumn(label: Text('Fecha')),
                DataColumn(label: Text('Código OT')),
                DataColumn(label: Text('Activo')),
                DataColumn(label: Text('Descripción / Plan')),
                DataColumn(label: Text('Estado')),
                DataColumn(label: Text('Prioridad')),
                DataColumn(label: Text('Responsable')),
                DataColumn(label: Text('Acción')),
              ],
              rows: orders.take(12).map((order) {
                final dateStr = order.scheduledDate != null
                    ? order.scheduledDate!.toIso8601String().substring(0, 10)
                    : (order.createdAt != null
                        ? order.createdAt!.toIso8601String().substring(0, 10)
                        : '—');

                return DataRow(
                  cells: [
                    DataCell(Text(dateStr, style: const TextStyle())),
                    DataCell(
                      Text(
                        order.displayCorrelative,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: appColors.textPrimary,
                        ),
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          '${order.assetId} · ${order.assetName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child: Text(
                          order.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(_buildOrderStatusBadge(order)),
                    DataCell(_buildPriorityBadge(order.priority)),
                    DataCell(
                      Text(
                        order.assignedTo != null && order.assignedTo!.trim().isNotEmpty
                            ? order.assignedTo!
                            : 'Sin asignar',
                        style: TextStyle(
                          color: order.assignedTo != null && order.assignedTo!.trim().isNotEmpty
                              ? appColors.textSecondary
                              : appColors.textMuted,
                        ),
                      ),
                    ),
                    DataCell(
                      OutlinedButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => WorkOrderDetailView(order: order),
                            ),
                          ).then((_) {
                            if (context.mounted) {
                              context.read<DashboardViewModel>().loadDashboard();
                            }
                          });
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          visualDensity: VisualDensity.compact,
                          side: BorderSide(color: appColors.borderStrong),
                          shape: RoundedRectangleBorder(borderRadius: AppRadius.allSm),
                        ),
                        child: const Text('Ver OT', style: TextStyle(fontSize: 11)),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  /// Tabla de Averías Abiertas (priorizando severidad Alta)
  Widget _buildBreakdownsTable(
    BuildContext context,
    List<BreakdownReport> breakdowns,
  ) {
    final appColors = context.appColors;

    if (breakdowns.isEmpty) {
      return _buildEmptyState(
        icon: Icons.check_circle_outline,
        title: 'Sin averías activas',
        message: 'No existen reportes de avería abiertos en la planta.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(appColors.neutralSurface),
              headingTextStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: appColors.textMuted,
              ),
              dataTextStyle: TextStyle(
                fontSize: 12.5,
                color: appColors.textPrimary,
              ),
              horizontalMargin: 12,
              columnSpacing: 20,
              dataRowMinHeight: 48,
              dataRowMaxHeight: 56,
              columns: const [
                DataColumn(label: Text('Fecha')),
                DataColumn(label: Text('Folio')),
                DataColumn(label: Text('Activo')),
                DataColumn(label: Text('Falla Reportada')),
                DataColumn(label: Text('Severidad')),
                DataColumn(label: Text('Reportado Por')),
                DataColumn(label: Text('Acción')),
              ],
              rows: breakdowns.take(12).map((b) {
                final dateStr = b.reportedAt != null
                    ? b.reportedAt!.toIso8601String().substring(0, 10)
                    : '—';

                return DataRow(
                  cells: [
                    DataCell(Text(dateStr, style: const TextStyle())),
                    DataCell(
                      Text(
                        b.id,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: appColors.textPrimary,
                        ),
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          '${b.assetId} · ${b.assetName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          b.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(_buildSeverityBadge(b.severity)),
                    DataCell(Text(b.reportedByUserName)),
                    DataCell(
                      OutlinedButton(
                        onPressed: () => widget.onNavigateToSection?.call('breakdownReports'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          visualDensity: VisualDensity.compact,
                          side: BorderSide(color: appColors.borderStrong),
                          shape: RoundedRectangleBorder(borderRadius: AppRadius.allSm),
                        ),
                        child: const Text('Atender', style: TextStyle(fontSize: 11)),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  /// Tabla de Agenda de Mantenimientos Próximos (diseño exacto a la imagen de referencia)
  Widget _buildPreventiveScheduleTable(
    BuildContext context,
    List<PreventiveSchedule> schedules,
  ) {
    final appColors = context.appColors;
    final theme = Theme.of(context);

    if (schedules.isEmpty) {
      return _buildEmptyState(
        icon: Icons.event_available,
        title: 'Sin servicios pendientes',
        message: 'No hay planes preventivos programados para los próximos días.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(appColors.neutralSurface),
              headingTextStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: appColors.textMuted,
              ),
              dataTextStyle: TextStyle(
                fontSize: 12.5,
                color: appColors.textPrimary,
              ),
              horizontalMargin: 12,
              columnSpacing: 20,
              dataRowMinHeight: 48,
              dataRowMaxHeight: 56,
              columns: const [
                DataColumn(label: Text('Fecha')),
                DataColumn(label: Text('Activo')),
                DataColumn(label: Text('Plan')),
                DataColumn(label: Text('Responsable')),
                DataColumn(label: Text('Estado')),
              ],
              rows: schedules.take(12).map((s) {
                final dateStr = s.nextDate.toIso8601String().substring(0, 10);
                final alert = s.alertLevel;

                final (badgeColor, badgeBg) = switch (alert) {
                  PreventiveAlertLevel.overdue => (appColors.danger, appColors.dangerContainer),
                  PreventiveAlertLevel.urgent => (appColors.warning, appColors.warningContainer),
                  PreventiveAlertLevel.upcoming => (theme.colorScheme.primary, appColors.infoContainer),
                  PreventiveAlertLevel.onSchedule => (appColors.success, appColors.successContainer),
                };

                return DataRow(
                  cells: [
                    DataCell(Text(dateStr, style: const TextStyle())),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child: Text(
                          '${s.assetId} · ${s.assetName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: Text(
                          s.title.isNotEmpty ? s.title : s.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        s.createdByUserName != null && s.createdByUserName!.trim().isNotEmpty
                            ? s.createdByUserName!
                            : 'Mantenimiento General',
                        style: TextStyle(color: appColors.textSecondary),
                      ),
                    ),
                    DataCell(
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: badgeColor.withValues(alpha: 0.2)),
                        ),
                        child: Text(
                          alert.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: badgeColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  /// Badge de Prioridad de Orden de Trabajo
  Widget _buildOrderStatusBadge(WorkOrder order) {
    final appColors = context.appColors;
    final theme = Theme.of(context);
    final (bg, fg) = switch (order.status) {
      WorkOrderStatus.completed =>
        (appColors.successContainer, appColors.success),
      WorkOrderStatus.inProgress =>
        (appColors.infoContainer, theme.colorScheme.primary),
      WorkOrderStatus.paused =>
        (appColors.warningContainer, appColors.warning),
      WorkOrderStatus.reviewPending =>
        (appColors.infoContainer, theme.colorScheme.primary),
      WorkOrderStatus.rescheduled =>
        (appColors.warningContainer, appColors.warning),
      WorkOrderStatus.pending =>
        (appColors.surfaceElevated, appColors.textSecondary),
      WorkOrderStatus.cancelled =>
        (appColors.dangerContainer, appColors.danger),
      WorkOrderStatus.unfulfilled =>
        (appColors.dangerContainer, appColors.danger),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.allSm,
      ),
      child: Text(
        order.detailedStatusLabel,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildPriorityBadge(WorkOrderPriority priority) {
    final appColors = context.appColors;
    final theme = Theme.of(context);
    final (label, color, bg) = switch (priority) {
      WorkOrderPriority.high => ('Alta', appColors.danger, appColors.dangerContainer),
      WorkOrderPriority.medium => ('Media', appColors.warning, appColors.warningContainer),
      WorkOrderPriority.low => ('Baja', theme.colorScheme.primary, appColors.infoContainer),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  /// Badge de Severidad de Avería
  Widget _buildSeverityBadge(BreakdownSeverity severity) {
    final appColors = context.appColors;
    final (label, color, bg) = switch (severity) {
      BreakdownSeverity.high => ('Crítica', appColors.danger, appColors.dangerContainer),
      BreakdownSeverity.medium => ('Media', appColors.warning, appColors.warningContainer),
      BreakdownSeverity.low => ('Baja', appColors.success, appColors.successContainer),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  /// Panel lateral con el Gráfico Interactivo de Balance Operativo y Acceso a Bitácora
  Widget _buildSidePanel(BuildContext context, DashboardViewModel vm) {
    return Column(
      children: [
        DashboardInteractiveChart(viewModel: vm),
        const SizedBox(height: 16),
        _buildSecurityCard(context),
      ],
    );
  }

  /// Tarjeta de Enlaces Rápidos y Seguridad Transaccional
  Widget _buildSecurityCard(BuildContext context) {
    final appColors = context.appColors;
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: appColors.surfaceCard,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: appColors.neutralBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bitácora & Seguridad Transaccional',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: appColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Todas las órdenes de trabajo, averías y bajas de activos se auditan de forma inmutable en SQL Server.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: appColors.textMuted,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => widget.onNavigateToSection?.call('kardex'),
            icon: const Icon(Icons.history_outlined, size: 14),
            label: const Text('Ver Kardex General', style: TextStyle(fontSize: 11.5)),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 34),
              foregroundColor: appColors.textSecondary,
              side: BorderSide(color: appColors.borderStrong),
              shape: RoundedRectangleBorder(borderRadius: AppRadius.allSm),
            ),
          ),
        ],
      ),
    );
  }

  /// Estado vacío
  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String message,
  }) {
    final appColors = context.appColors;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: appColors.textMuted),
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: appColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              style: TextStyle(fontSize: 12, color: appColors.textMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// Tarjeta de error con botón de reintento
  Widget _buildErrorCard(BuildContext context, DashboardViewModel vm) {
    final appColors = context.appColors;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: 40, color: appColors.danger),
            const SizedBox(height: 8),
            Text(
              'Error al cargar el tablero: ${vm.errorMessage}',
              style: TextStyle(color: appColors.danger),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => vm.loadDashboard(),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // 4. SECCIÓN: MANTENIMIENTOS POR CENTRO DE COSTO Y TIPO
  // --------------------------------------------------------------------------

  Widget _buildCostCenterMaintenanceSection(BuildContext context, DashboardViewModel vm) {
    final appColors = context.appColors;
    final theme = Theme.of(context);
    final stats = vm.costCenterStats;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: appColors.surfaceCard,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: appColors.neutralBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cabecera de la sección
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 600;
                final titleBlock = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.analytics_outlined, color: theme.colorScheme.primary, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mantenimientos por Centro de Costo',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: appColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Historial consolidado por Centro de Costo (CC) y tipos de intervención (Correctivo, Preventivo, Predictivo, Mejoras, Otros)',
                            style: TextStyle(fontSize: 12, color: appColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                final controls = Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      label: Text(
                        vm.onlyWithMaintenance ? 'Solo con actividad' : 'Todos los CC',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: vm.onlyWithMaintenance ? theme.colorScheme.primary : appColors.textSecondary,
                        ),
                      ),
                      selected: vm.onlyWithMaintenance,
                      onSelected: (_) => vm.toggleOnlyWithMaintenance(),
                      avatar: Icon(
                        vm.onlyWithMaintenance ? Icons.filter_alt : Icons.filter_alt_outlined,
                        size: 14,
                        color: vm.onlyWithMaintenance ? theme.colorScheme.primary : appColors.textMuted,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh, size: 18),
                      tooltip: 'Actualizar centros de costo',
                      onPressed: vm.isLoadingCostCenters
                          ? null
                          : () => vm.chartPeriod ==
                                  DashboardChartPeriod.historico
                              ? vm.loadCostCenterMaintenance()
                              : vm.loadCostCenterMaintenance(
                                  startDate: vm.activePeriodStart,
                                  endDate: vm.activePeriodEnd,
                                ),
                    ),
                  ],
                );

                if (isCompact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleBlock,
                      const SizedBox(height: 10),
                      controls,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleBlock),
                    const SizedBox(width: 12),
                    controls,
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1),

          // Resumen rápido de KPIs
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 700;
                final items = [
                  _buildCostCenterMetricChip(
                    label: 'Total Trabajos',
                    value: '${vm.totalCostCenterMaintenance}',
                    color: appColors.textPrimary,
                    bg: appColors.surfaceElevated,
                    icon: Icons.assignment_outlined,
                  ),
                  _buildCostCenterMetricChip(
                    label: 'Correctivos',
                    value: '${vm.totalCostCenterCorrective}',
                    color: appColors.danger,
                    bg: appColors.dangerContainer,
                    icon: Icons.warning_amber_rounded,
                  ),
                  _buildCostCenterMetricChip(
                    label: 'Preventivos',
                    value: '${vm.totalCostCenterPreventive}',
                    color: theme.colorScheme.primary,
                    bg: appColors.infoContainer,
                    icon: Icons.calendar_today_outlined,
                  ),
                  _buildCostCenterMetricChip(
                    label: 'Predictivos / Mejoras',
                    value: '${vm.totalCostCenterPredictive + vm.totalCostCenterImprovement}',
                    color: theme.colorScheme.primary,
                    bg: appColors.infoContainer,
                    icon: Icons.trending_up_outlined,
                  ),
                  _buildCostCenterMetricChip(
                    label: 'Horas Reales',
                    value: '${vm.totalCostCenterHours.toStringAsFixed(1)} h',
                    color: appColors.success,
                    bg: appColors.successContainer,
                    icon: Icons.access_time_outlined,
                  ),
                ];

                if (isCompact) {
                  return Wrap(spacing: 8, runSpacing: 8, children: items);
                }
                return Row(
                  children: items
                      .map((w) => Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: w,
                            ),
                          ))
                      .toList(),
                );
              },
            ),
          ),
          const Divider(height: 1),

          // Contenido: Lista / Tabla
          if (vm.isLoadingCostCenters && stats.isEmpty)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (stats.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  vm.onlyWithMaintenance
                      ? 'No hay registros de mantenimiento para los centros de costo con filtros actuales.'
                      : 'No se encontraron áreas ni centros de costo registrados.',
                  style: TextStyle(color: appColors.textMuted),
                ),
              ),
            )
          else
            _buildCostCenterTable(context, stats, vm),
        ],
      ),
    );
  }

  Widget _buildCostCenterMetricChip({
    required String label,
    required String value,
    required Color color,
    required Color bg,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: color.withValues(alpha: 0.8),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCostCenterTable(
    BuildContext context,
    List<CostCenterMaintenanceStats> stats,
    DashboardViewModel vm,
  ) {
    final appColors = context.appColors;
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(appColors.neutralSurface),
              headingTextStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: appColors.textMuted,
              ),
              dataTextStyle: TextStyle(
                fontSize: 12.5,
                color: appColors.textPrimary,
              ),
              horizontalMargin: 16,
              columnSpacing: 18,
              dataRowMinHeight: 48,
              dataRowMaxHeight: 56,
              columns: const [
                DataColumn(label: Text('Centro Costo')),
                DataColumn(label: Text('Área / Ubicación')),
                DataColumn(label: Text('Total OTs')),
                DataColumn(label: Text('Tipos de Mantenimiento')),
                DataColumn(label: Text('Estado Trabajos')),
                DataColumn(label: Text('Horas Invertidas')),
                DataColumn(label: Text('Detalle')),
              ],
              rows: stats.map((item) {
                return DataRow(
                  cells: [
                    DataCell(
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: appColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: appColors.borderStrong),
                        ),
                        child: Text(
                          item.costCenter.isNotEmpty ? item.costCenter : 'S/CC',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: appColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${item.areaId} · ${item.areaName}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${item.totalMaintenance}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                    DataCell(
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (item.corrective > 0)
                            _buildMaintenanceTypeBadge(
                              'Correctivo: ${item.corrective}',
                              appColors.danger,
                              appColors.dangerContainer,
                            ),
                          if (item.preventive > 0)
                            _buildMaintenanceTypeBadge(
                              'Preventivo: ${item.preventive}',
                              theme.colorScheme.primary,
                              appColors.infoContainer,
                            ),
                          if (item.predictive > 0)
                            _buildMaintenanceTypeBadge(
                              'Predictivo: ${item.predictive}',
                              theme.colorScheme.primary,
                              appColors.infoContainer,
                            ),
                          if (item.improvement > 0)
                            _buildMaintenanceTypeBadge(
                              'Mejora: ${item.improvement}',
                              theme.colorScheme.primary,
                              appColors.infoContainer,
                            ),
                          if (item.otherTypes > 0)
                            _buildMaintenanceTypeBadge(
                              'Otros: ${item.otherTypes}',
                              appColors.textMuted,
                              appColors.surfaceElevated,
                            ),
                          if (item.totalMaintenance == 0)
                            Text('—', style: TextStyle(color: appColors.textMuted)),
                        ],
                      ),
                    ),
                    DataCell(
                      Text(
                        '${item.completed} completadas · ${item.inProgress} en proceso',
                        style: TextStyle(fontSize: 11.5, color: appColors.textSecondary),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${item.totalRealHours.toStringAsFixed(1)} h',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                    DataCell(
                      IconButton(
                        icon: Icon(Icons.visibility_outlined, size: 18, color: theme.colorScheme.primary),
                        tooltip: 'Ver órdenes de trabajo asociadas',
                        onPressed: item.totalMaintenance > 0
                            ? () => _showCostCenterDetailDialog(context, item, vm)
                            : null,
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMaintenanceTypeBadge(String text, Color color, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Future<void> _showCostCenterDetailDialog(
    BuildContext context,
    CostCenterMaintenanceStats stat,
    DashboardViewModel vm,
  ) async {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return FutureBuilder<List<CostCenterMaintenanceDetail>>(
          future: vm.getCostCenterDetails(
            costCenter: stat.costCenter.isNotEmpty ? stat.costCenter : null,
            areaId: stat.areaId,
            startDate: vm.chartPeriod == DashboardChartPeriod.historico
                ? null
                : vm.activePeriodStart,
            endDate: vm.chartPeriod == DashboardChartPeriod.historico
                ? null
                : vm.activePeriodEnd,
          ),
          builder: (dialogCtx, snapshot) {
            final isCompact = MediaQuery.sizeOf(dialogCtx).width < 600;
            final dialogColors = dialogCtx.appColors;
            final dialogTheme = Theme.of(dialogCtx);

            return AppDialog(
              maxWidth: 720,
              scrollable: false,
              icon: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: dialogTheme.colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.receipt_long_outlined,
                  color: dialogTheme.colorScheme.primary,
                  size: 20,
                ),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Órdenes en ${stat.costCenter.isNotEmpty ? stat.costCenter : "Área"} · ${stat.areaName}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${stat.totalMaintenance} órdenes de trabajo registradas',
                          style: TextStyle(fontSize: 12, color: dialogColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                  ),
                ],
              ),
              content: snapshot.connectionState == ConnectionState.waiting
                  ? const SizedBox(
                      height: 180,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : (snapshot.data == null || snapshot.data!.isEmpty)
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Text(
                              'No se encontraron detalles para este centro de costo.',
                              style: TextStyle(color: dialogColors.textMuted),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: snapshot.data!.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (itemCtx, index) {
                            final d = snapshot.data![index];
                            final dateStr = d.createdAt != null
                                ? d.createdAt!.toIso8601String().substring(0, 10)
                                : '—';

                            final idBadge = Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                              decoration: BoxDecoration(
                                color: dialogColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: dialogColors.borderStrong),
                              ),
                              child: Text(
                                d.workOrderId,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: dialogColors.textPrimary,
                                ),
                              ),
                            );

                            final typeBadge = _buildMaintenanceTypeBadge(
                              d.mainMaintenanceType == 'preventive'
                                  ? 'Preventivo'
                                  : (d.mainMaintenanceType == 'corrective'
                                      ? 'Correctivo'
                                      : 'Otro'),
                              d.mainMaintenanceType == 'preventive'
                                  ? dialogTheme.colorScheme.primary
                                  : (d.mainMaintenanceType == 'corrective'
                                      ? dialogColors.danger
                                      : dialogColors.textMuted),
                              d.mainMaintenanceType == 'preventive'
                                  ? dialogColors.infoContainer
                                  : (d.mainMaintenanceType == 'corrective'
                                      ? dialogColors.dangerContainer
                                      : dialogColors.surfaceElevated),
                            );

                            final metaWrap = Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              children: [
                                Text(
                                  'Fecha: $dateStr',
                                  style: TextStyle(fontSize: 11, color: dialogColors.textMuted),
                                ),
                                if (d.actualHours != null && d.actualHours! > 0)
                                  Text(
                                    '· Horas: ${d.actualHours!.toStringAsFixed(1)} h',
                                    style: TextStyle(fontSize: 11, color: dialogColors.textMuted),
                                  ),
                                if (d.assignedTo != null && d.assignedTo!.isNotEmpty)
                                  Text(
                                    '· Resp: ${d.assignedTo}',
                                    style: TextStyle(fontSize: 11, color: dialogColors.textMuted),
                                  ),
                              ],
                            );

                            if (isCompact) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [idBadge, typeBadge],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${d.assetCode} · ${d.assetName}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      d.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    const SizedBox(height: 4),
                                    metaWrap,
                                  ],
                                ),
                              );
                            }

                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              leading: idBadge,
                              title: Text(
                                '${d.assetCode} · ${d.assetName}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 2),
                                  metaWrap,
                                ],
                              ),
                              trailing: typeBadge,
                            );
                          },
                        ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cerrar'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

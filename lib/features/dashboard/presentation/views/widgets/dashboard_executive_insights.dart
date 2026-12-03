import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../../app/widgets/app_dialog.dart';
import '../../../../work_orders/domain/entities/work_order.dart';
import '../../../../work_orders/presentation/views/work_order_detail_view.dart';
import '../../../domain/entities/dashboard_analytics.dart';
import '../../viewmodels/dashboard_viewmodel.dart';

/// Sección ejecutiva de toma de decisiones del Dashboard:
/// 1) Ranking de equipos con mayor recurrencia de fallas y averías frecuentes.
/// 2) Análisis general e individual de tiempos reales por Orden de Trabajo.
class DashboardExecutiveInsights extends StatefulWidget {
  const DashboardExecutiveInsights({
    super.key,
    required this.viewModel,
    this.onNavigateToSection,
  });

  final DashboardViewModel viewModel;
  final ValueChanged<String>? onNavigateToSection;

  @override
  State<DashboardExecutiveInsights> createState() =>
      _DashboardExecutiveInsightsState();
}

class _DashboardExecutiveInsightsState
    extends State<DashboardExecutiveInsights> {
  String _timeFilterMode = 'all'; // 'all', 'closed', 'open', 'measured'
  bool _onlyProcessInTimes = false;
  bool _onlyExternalInTimes = false;
  int _maxRowsShown = 15;

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final topAssets = vm.topFailingAssets;
    final recurrentFaults = vm.recurrentFaults;
    final timeOverview = vm.workOrderTimeOverview;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Equipos con mayor recurrencia & Averías más frecuentes
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 980;
            final leftCard = _buildTopAssetsCard(context, vm, topAssets);
            final rightCard =
                _buildRecurrentFaultsCard(context, vm, recurrentFaults);

            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: leftCard),
                  const SizedBox(width: 20),
                  Expanded(child: rightCard),
                ],
              );
            }
            return Column(
              children: [
                leftCard,
                const SizedBox(height: 16),
                rightCard,
              ],
            );
          },
        ),
        const SizedBox(height: 24),

        // 2. Productividad de Personal Técnico & Distinción Contratistas (Externos)
        _buildPersonnelProductivitySection(context, vm),
        const SizedBox(height: 24),

        // 3. Tiempos reales de OTs (General e Individual)
        _buildWorkOrderTimesSection(context, vm, timeOverview),
      ],
    );
  }

  Widget _buildPersonnelProductivitySection(
    BuildContext context,
    DashboardViewModel vm,
  ) {
    final staff = vm.personnelProductivity;
    final withWork = staff.where((s) => s.totalOrders > 0).toList();
    final leader = withWork.isNotEmpty ? withWork.first : null;
    final totalRunningMin =
        staff.fold<int>(0, (sum, s) => sum + s.activeRunningMinutes);
    final activeNowCount =
        staff.where((s) => s.activeRunningMinutes > 0).length;

    final stats = vm.stats;
    final extOrders = stats?.externalWorkOrdersInPeriod ??
        vm.workOrderTimeOverview.items
            .where((i) => i.workOrder.esPersonalExterno)
            .length;
    final extCompleted = stats?.externalCompletedInPeriod ??
        vm.workOrderTimeOverview.items
            .where((i) =>
                i.workOrder.esPersonalExterno &&
                i.workOrder.status == WorkOrderStatus.completed)
            .length;
    final extHours = stats?.externalRealHoursInPeriod ??
        vm.workOrderTimeOverview.items
            .where((i) => i.workOrder.esPersonalExterno)
            .fold<double>(0.0, (s, i) => s + (i.realHours ?? 0.0));
    final intOrders = stats?.internalWorkOrdersInPeriod ??
        vm.workOrderTimeOverview.items
            .where((i) => !i.workOrder.esPersonalExterno)
            .length;
    final intHours = staff.fold<double>(0.0, (s, p) => s + p.totalRealHours);

    String fmtMins(int mins) {
      if (mins <= 0) return '0m';
      final h = mins ~/ 60;
      final m = mins % 60;
      return h > 0 ? '${h}h ${m.toString().padLeft(2, '0')}m' : '${m}m';
    }

    return _cardShell(
      icon: Icons.groups_2_outlined,
      iconColor: const Color(0xFF0F766E),
      title: 'Productividad de Personal Técnico y Contratistas',
      subtitle:
          'Desempeño normalizado en periodo: ${vm.activePeriodDescription}',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilterChip(
            label: Text(
              'Solo área de Mantenimiento',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: vm.onlyMaintenancePersonnel
                    ? const Color(0xFF0F766E)
                    : const Color(0xFF475569),
              ),
            ),
            selected: vm.onlyMaintenancePersonnel,
            onSelected: (_) => vm.toggleOnlyMaintenancePersonnel(),
            visualDensity: VisualDensity.compact,
          ),
          _countPill(
            '${staff.length} colaboradores',
            const Color(0xFF0F766E),
            const Color(0xFFCCFBF1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _summaryChip(
                'Mayor Productividad',
                leader != null ? leader.fullName : 'Sin asignaciones',
                leader != null
                    ? '${leader.completedOrders} cerradas · ${leader.totalOrders} OTs · ${leader.totalRealHours.toStringAsFixed(1)} h'
                    : 'Asigna técnicos a OTs para rankear',
                const Color(0xFF0F766E),
              ),
              _summaryChip(
                'Trabajo Personal Interno',
                '$intOrders OTs',
                '${intHours.toStringAsFixed(1)} hrs reales acumuladas',
                const Color(0xFF0055A5),
              ),
              _summaryChip(
                'Personal Externo (Contratistas)',
                '$extOrders OTs',
                '$extCompleted cerradas · ${extHours.toStringAsFixed(1)} hrs registradas',
                const Color(0xFF7C3AED),
              ),
              _summaryChip(
                'Trabajando en Vivo',
                '$activeNowCount técnico(s)',
                totalRunningMin > 0
                    ? 'Tiempo activo en curso: ${fmtMins(totalRunningMin)}'
                    : 'Sin cronómetros activos ahora',
                activeNowCount > 0
                    ? const Color(0xFFD97706)
                    : const Color(0xFF64748B),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (vm.isLoadingPersonnel && staff.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (staff.isEmpty)
            _emptyPlaceholder(
              'No hay colaboradores registrados para este filtro.',
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      headingRowColor:
                          WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                      headingTextStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF64748B),
                      ),
                      dataTextStyle: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF1E293B),
                      ),
                      horizontalMargin: 12,
                      columnSpacing: 16,
                      dataRowMinHeight: 48,
                      dataRowMaxHeight: 58,
                      columns: const [
                        DataColumn(label: Text('#')),
                        DataColumn(label: Text('Colaborador')),
                        DataColumn(label: Text('Área / Puesto')),
                        DataColumn(label: Text('Antigüedad')),
                        DataColumn(label: Text('Completadas'), numeric: true),
                        DataColumn(label: Text('Activas / Pend.'), numeric: true),
                        DataColumn(label: Text('CM / PM'), numeric: true),
                        DataColumn(label: Text('Hrs Reales'), numeric: true),
                        DataColumn(label: Text('Prom. / OT'), numeric: true),
                        DataColumn(label: Text('En Curso (Vivo)')),
                        DataColumn(label: Text('Pausas'), numeric: true),
                        DataColumn(label: Text('Últ. Actividad')),
                      ],
                      rows: staff.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final p = entry.value;
                        final isRunning = p.activeRunningMinutes > 0;
                        return DataRow(
                          cells: [
                            DataCell(_rankBadge(idx + 1)),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    p.fullName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600),
                                  ),
                                  if (p.isMaintenance) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE0F2FE),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'MTTO',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF0369A1),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 200),
                                child: Text(
                                  '${p.areaName} · ${p.position}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 11.5, color: Color(0xFF475569)),
                                ),
                              ),
                            ),
                            DataCell(
                              Tooltip(
                                message: p.hireDate != null
                                    ? 'Registro / Ingreso: ${_fmtDateTime(p.hireDate)}'
                                    : 'Antigüedad acumulada',
                                child: Text(
                                  p.formattedTenure,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            DataCell(
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: p.completedOrders > 0
                                      ? const Color(0xFFDCFCE7)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${p.completedOrders}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: p.completedOrders > 0
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                '${p.inProgressOrPausedOrders} / ${p.pendingOrders}',
                              ),
                            ),
                            DataCell(
                              Text(
                                '${p.correctiveOrders} / ${p.preventiveOrders}',
                              ),
                            ),
                            DataCell(
                              Text(
                                '${p.totalRealHours.toStringAsFixed(2)} h',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            DataCell(
                              Text(
                                '${p.avgHoursPerOrder.toStringAsFixed(2)} h',
                              ),
                            ),
                            DataCell(
                              isRunning
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(0xFFF59E0B),
                                        ),
                                      ),
                                      child: Text(
                                        p.formattedRunningTime,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFB45309),
                                        ),
                                      ),
                                    )
                                  : const Text('—',
                                      style:
                                          TextStyle(color: Color(0xFF94A3B8))),
                            ),
                            DataCell(Text('${p.totalPausedMinutes} m')),
                            DataCell(
                              Text(
                                _fmtDateTime(p.lastActivityAt),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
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
            ),
        ],
      ),
    );
  }

  Widget _buildTopAssetsCard(
    BuildContext context,
    DashboardViewModel vm,
    List<AssetFailureSummary> topAssets,
  ) {
    return _cardShell(
      icon: Icons.precision_manufacturing_outlined,
      iconColor: const Color(0xFFDC2626),
      title: 'Equipos con Mayor Recurrencia de Fallas',
      subtitle: 'Periodo: ${vm.activePeriodDescription}',
      trailing: _countPill(
        '${topAssets.length} equipos',
        const Color(0xFFDC2626),
        const Color(0xFFFEF2F2),
      ),
      child: topAssets.isEmpty
          ? _emptyPlaceholder(
              'Sin incidencias registradas en ${vm.chartPeriod.label.toLowerCase()}.',
            )
          : Column(
              children: topAssets.take(8).toList().asMap().entries.map((entry) {
                final idx = entry.key;
                final asset = entry.value;
                return InkWell(
                  onTap: () => _showAssetFailureDialog(context, asset),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: asset.isProcessEquipment
                            ? const Color(0xFF7C3AED).withValues(alpha: 0.3)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isNarrow = constraints.maxWidth < 440;
                        final metrics = [
                          Text(
                            '${asset.totalIncidentsScore} falla(s)',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                          Text(
                            '${asset.totalRealHours.toStringAsFixed(1)} h · ${asset.openBreakdownsCount} abierta(s)',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ];

                        return Row(
                          children: [
                            _rankBadge(idx + 1),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          '${asset.assetId} · ${asset.assetName}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _processBadge(asset.isProcessEquipment),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${asset.areaName}${asset.topFaultDescription != null ? ' · Falla principal: ${asset.topFaultDescription}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                  if (isNarrow) ...[
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 2,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: metrics,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (!isNarrow) ...[
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: metrics,
                              ),
                            ],
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildRecurrentFaultsCard(
    BuildContext context,
    DashboardViewModel vm,
    List<RecurrentFaultSummary> faults,
  ) {
    final maxOcc = faults.isNotEmpty ? faults.first.occurrences : 1;

    return _cardShell(
      icon: Icons.repeat_on_outlined,
      iconColor: const Color(0xFFD97706),
      title: 'Averías Más Frecuentes',
      subtitle: 'Agrupación por síntoma / descripción de falla reportada',
      trailing: _countPill(
        '${faults.length} tipos',
        const Color(0xFFD97706),
        const Color(0xFFFFFBEB),
      ),
      child: faults.isEmpty
          ? _emptyPlaceholder(
              'Sin averías recurrentes registradas en este periodo.',
            )
          : Column(
              children: faults.take(8).map((f) {
                final ratio = maxOcc > 0 ? (f.occurrences / maxOcc) : 0.0;
                return InkWell(
                  onTap: () => _showRecurrentFaultDialog(context, f),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                f.faultLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${f.occurrences}x',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFB45309),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: ratio.clamp(0.06, 1.0),
                            minHeight: 5,
                            backgroundColor: const Color(0xFFE2E8F0),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              f.processOccurrences > 0
                                  ? const Color(0xFF7C3AED)
                                  : const Color(0xFFD97706),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 10,
                          runSpacing: 2,
                          children: [
                            Text(
                              '${f.affectedAssetsCount} equipo(s)',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF475569),
                              ),
                            ),
                            if (f.processOccurrences > 0)
                              Text(
                                '${f.processOccurrences} en proceso',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF6D28D9),
                                ),
                              ),
                            Text(
                              'Prom: ${f.avgRealHours.toStringAsFixed(1)} h',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF475569),
                              ),
                            ),
                            if (f.openCount > 0)
                              Text(
                                '${f.openCount} abierta(s)',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildWorkOrderTimesSection(
    BuildContext context,
    DashboardViewModel vm,
    WorkOrderTimeOverview overview,
  ) {
    final filteredItems = overview.items.where((item) {
      if (_onlyProcessInTimes && !item.isProcessEquipment) return false;
      if (_onlyExternalInTimes && !item.workOrder.esPersonalExterno) {
        return false;
      }
      switch (_timeFilterMode) {
        case 'closed':
          return item.workOrder.status == WorkOrderStatus.completed;
        case 'open':
          return item.workOrder.status != WorkOrderStatus.completed;
        case 'measured':
          return (item.realHours ?? 0) > 0;
        default:
          return true;
      }
    }).toList();

    final visibleItems = filteredItems.take(_maxRowsShown).toList();
    final variance = overview.overallVariancePct;
    final varianceStr = variance == null
        ? '—'
        : '${variance >= 0 ? '+' : ''}${variance.toStringAsFixed(1)}%';
    final varianceColor = variance == null
        ? const Color(0xFF64748B)
        : (variance > 10
            ? const Color(0xFFDC2626)
            : (variance <= 0
                ? const Color(0xFF16A34A)
                : const Color(0xFFD97706)));

    return _cardShell(
      icon: Icons.timer_outlined,
      iconColor: const Color(0xFF0055A5),
      title: 'Tiempos Reales por Orden de Trabajo (General e Individual)',
      subtitle:
          'Filtro activo: ${vm.workOrderFilter.label} · Cierre mensual atribuido a aprobación final',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilterChip(
            label: Text(
              'Solo equipos de proceso',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _onlyProcessInTimes
                    ? const Color(0xFF6D28D9)
                    : const Color(0xFF475569),
              ),
            ),
            selected: _onlyProcessInTimes,
            onSelected: (v) => setState(() => _onlyProcessInTimes = v),
            visualDensity: VisualDensity.compact,
          ),
          FilterChip(
            label: Text(
              'Solo Contratistas (Externo)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _onlyExternalInTimes
                    ? const Color(0xFF6D28D9)
                    : const Color(0xFF475569),
              ),
            ),
            selected: _onlyExternalInTimes,
            onSelected: (v) => setState(() => _onlyExternalInTimes = v),
            visualDensity: VisualDensity.compact,
          ),
          _countPill(
            '${filteredItems.length} OTs',
            const Color(0xFF0055A5),
            const Color(0xFFEFF6FF),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Resumen general de tiempos
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _summaryChip(
                'OTs en Periodo',
                '${overview.totalOrders}',
                '${overview.closedOrders} cerradas · ${overview.openOrders} abiertas',
                const Color(0xFF0F172A),
              ),
              _summaryChip(
                'Total Horas Reales',
                '${overview.totalRealHours.toStringAsFixed(1)} h',
                '${overview.ordersWithRealHours} OT(s) con tiempo registrado',
                const Color(0xFF0055A5),
              ),
              _summaryChip(
                'Promedio Real / OT',
                '${overview.avgRealHoursPerMeasuredOrder.toStringAsFixed(2)} h',
                'Tiempo medio de intervención',
                const Color(0xFF0D9488),
              ),
              _summaryChip(
                'Desviación vs Est.',
                varianceStr,
                'Estimado total: ${overview.totalEstimatedHours.toStringAsFixed(1)} h',
                varianceColor,
              ),
              _summaryChip(
                'Tiempo en Pausas',
                '${overview.totalPausedMinutes} min',
                'Prom: ${overview.avgPausedMinutes.toStringAsFixed(0)} min/OT',
                const Color(0xFFD97706),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Sub-filtros de tabla
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _filterPill('all', 'Todas (${overview.items.length})'),
              _filterPill('closed', 'Cerradas (${overview.closedOrders})'),
              _filterPill('open', 'Abiertas (${overview.openOrders})'),
              _filterPill(
                'measured',
                'Con Hrs Reales (${overview.ordersWithRealHours})',
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (filteredItems.isEmpty)
            _emptyPlaceholder(
              'No hay órdenes que coincidan con el filtro seleccionado.',
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      headingRowColor:
                          WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                      headingTextStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF64748B),
                      ),
                      dataTextStyle: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF1E293B),
                      ),
                      horizontalMargin: 12,
                      columnSpacing: 16,
                      dataRowMinHeight: 46,
                      dataRowMaxHeight: 54,
                      columns: const [
                        DataColumn(label: Text('Folio OT')),
                        DataColumn(label: Text('Equipo')),
                        DataColumn(label: Text('Creación')),
                        DataColumn(label: Text('Inicio Real')),
                        DataColumn(label: Text('Cierre / Aprob.')),
                        DataColumn(label: Text('Est. (h)'), numeric: true),
                        DataColumn(label: Text('Real (h)'), numeric: true),
                        DataColumn(label: Text('Pausas'), numeric: true),
                        DataColumn(label: Text('Desvío'), numeric: true),
                        DataColumn(label: Text('Estado')),
                        DataColumn(label: Text('Detalle')),
                      ],
                      rows: visibleItems.map((item) {
                        final wo = item.workOrder;
                        final diff = item.varianceHours;
                        final diffStr = diff == null
                            ? '—'
                            : '${diff >= 0 ? '+' : ''}${diff.toStringAsFixed(1)} h';
                        final diffColor = diff == null
                            ? const Color(0xFF94A3B8)
                            : (diff > 0.2
                                ? const Color(0xFFDC2626)
                                : (diff < -0.2
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFF475569)));

                        return DataRow(
                          cells: [
                            DataCell(
                              Text(
                                wo.displayCorrelative,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 210),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '${wo.assetId} · ${wo.assetName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (item.isProcessEquipment) ...[
                                      const SizedBox(width: 4),
                                      _processBadge(true),
                                    ],
                                    if (wo.esPersonalExterno) ...[
                                      const SizedBox(width: 4),
                                      _externalBadge(),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                _fmtDateTime(item.createdAt),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                _fmtDateTime(item.startedAt),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                _fmtDateTime(item.closedAt),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: item.closedAt != null
                                      ? const Color(0xFF15803D)
                                      : const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                item.estimatedHours != null
                                    ? item.estimatedHours!.toStringAsFixed(1)
                                    : '—',
                              ),
                            ),
                            DataCell(
                              Text(
                                item.realHours != null
                                    ? item.realHours!.toStringAsFixed(2)
                                    : '—',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            DataCell(Text('${item.pausedMinutes} m')),
                            DataCell(
                              Text(
                                diffStr,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: diffColor,
                                ),
                              ),
                            ),
                            DataCell(_woStatusBadge(wo)),
                            DataCell(
                              OutlinedButton(
                                onPressed: () {
                                  Navigator.of(context)
                                      .push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              WorkOrderDetailView(order: wo),
                                        ),
                                      )
                                      .then((_) {
                                    if (context.mounted) {
                                      context
                                          .read<DashboardViewModel>()
                                          .loadDashboard();
                                    }
                                  });
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  side: const BorderSide(
                                    color: Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: const Text(
                                  'Ver OT',
                                  style: TextStyle(fontSize: 11),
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
            ),
            if (filteredItems.length > _maxRowsShown)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _maxRowsShown += 20),
                    icon: const Icon(Icons.expand_more, size: 16),
                    label: Text(
                      'Mostrar más (${filteredItems.length - _maxRowsShown} restantes)',
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _cardShell({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Widget trailing,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, size: 18, color: iconColor),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                trailing,
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: child,
          ),
        ],
      ),
    );
  }

  Widget _rankBadge(int rank) {
    final bg = switch (rank) {
      1 => const Color(0xFFFEE2E2),
      2 => const Color(0xFFFFEDD5),
      3 => const Color(0xFFFEF3C7),
      _ => const Color(0xFFF1F5F9),
    };
    final fg = switch (rank) {
      1 => const Color(0xFFB91C1C),
      2 => const Color(0xFFC2410C),
      3 => const Color(0xFFB45309),
      _ => const Color(0xFF475569),
    };
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '#$rank',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }

  Widget _processBadge(bool isProcess) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: isProcess ? const Color(0xFFF3E8FF) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color:
              isProcess ? const Color(0xFFC084FC) : const Color(0xFFCBD5E1),
        ),
      ),
      child: Text(
        isProcess ? 'PROCESO' : 'GENERAL',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: isProcess ? const Color(0xFF6D28D9) : const Color(0xFF64748B),
        ),
      ),
    );
  }

  Widget _externalBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: const Color(0xFFEDE9FE),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFA78BFA)),
      ),
      child: const Text(
        'EXTERNO',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: Color(0xFF5B21B6),
        ),
      ),
    );
  }

  Widget _countPill(String text, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }

  Widget _summaryChip(
    String label,
    String value,
    String helper,
    Color color,
  ) {
    return Container(
      constraints: const BoxConstraints(minWidth: 165),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            helper,
            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  Widget _filterPill(String mode, String label) {
    final active = _timeFilterMode == mode;
    return InkWell(
      onTap: () => setState(() => _timeFilterMode = mode),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF0055A5) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? const Color(0xFF0055A5) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _woStatusBadge(WorkOrder wo) {
    final (bg, fg) = switch (wo.status) {
      WorkOrderStatus.completed =>
        (const Color(0xFFDCFCE7), const Color(0xFF15803D)),
      WorkOrderStatus.inProgress =>
        (const Color(0xFFDBEAFE), const Color(0xFF1D4ED8)),
      WorkOrderStatus.paused =>
        (const Color(0xFFFEF3C7), const Color(0xFFB45309)),
      WorkOrderStatus.reviewPending =>
        (const Color(0xFFF3E8FF), const Color(0xFF6D28D9)),
      WorkOrderStatus.rescheduled =>
        (const Color(0xFFFFEDD5), const Color(0xFFC2410C)),
      WorkOrderStatus.pending =>
        (const Color(0xFFF1F5F9), const Color(0xFF475569)),
      WorkOrderStatus.cancelled =>
        (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      WorkOrderStatus.unfulfilled =>
        (const Color(0xFFFEF2F2), const Color(0xFF991B1B)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        wo.detailedStatusLabel,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _emptyPlaceholder(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: Text(
          message,
          style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
        ),
      ),
    );
  }

  void _showAssetFailureDialog(
    BuildContext context,
    AssetFailureSummary asset,
  ) {
    AppDialog.show<void>(
      context: context,
      maxWidth: 460,
      title: Row(
        children: [
          Expanded(
            child: Text(
              '${asset.assetId} · ${asset.assetName}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _processBadge(asset.isProcessEquipment),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Área: ${asset.areaName}',
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _countPill(
                'Averías: ${asset.breakdownCount}',
                const Color(0xFFDC2626),
                const Color(0xFFFEF2F2),
              ),
              _countPill(
                'Abiertas: ${asset.openBreakdownsCount}',
                const Color(0xFFD97706),
                const Color(0xFFFFFBEB),
              ),
              _countPill(
                'OTs CM: ${asset.correctiveWorkOrdersCount}',
                const Color(0xFF0055A5),
                const Color(0xFFEFF6FF),
              ),
              _countPill(
                'Hrs Reales: ${asset.totalRealHours.toStringAsFixed(1)} h',
                const Color(0xFF0D9488),
                const Color(0xFFCCFBF1),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Fallas más recurrentes en el periodo:',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          if (asset.recentFaults.isEmpty)
            const Text('Sin descripciones registradas.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)))
          else
            ...asset.recentFaults.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    Expanded(
                      child: Text(f, style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
        if (widget.onNavigateToSection != null)
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onNavigateToSection?.call('breakdownReports');
            },
            child: const Text('Ir a Averías'),
          ),
      ],
    );
  }

  void _showRecurrentFaultDialog(
    BuildContext context,
    RecurrentFaultSummary fault,
  ) {
    AppDialog.show<void>(
      context: context,
      maxWidth: 460,
      title: const Text(
        'Detalle de Falla Recurrente',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fault.faultLabel,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Ocurrencias: ${fault.occurrences}  ·  Abiertas: ${fault.openCount}  ·  En Proceso: ${fault.processOccurrences}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
          ),
          Text(
            'Horas reales totales: ${fault.totalRealHours.toStringAsFixed(1)} h  ·  Promedio: ${fault.avgRealHours.toStringAsFixed(1)} h',
            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 12),
          const Text(
            'Equipos afectados:',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          ...List.generate(fault.assetIds.length, (i) {
            final id = fault.assetIds[i];
            final name = i < fault.assetNames.length
                ? fault.assetNames[i]
                : '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text('• $id · $name',
                  style: const TextStyle(fontSize: 12)),
            );
          }),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }

  String _fmtDateTime(DateTime? d) {
    if (d == null) return '—';
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year.toString().substring(2)} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

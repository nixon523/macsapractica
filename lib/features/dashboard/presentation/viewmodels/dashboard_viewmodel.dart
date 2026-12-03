import 'package:flutter/foundation.dart';

import '../../../../core/usecases/usecase.dart';
import '../../../assets/domain/entities/area.dart';
import '../../../assets/domain/usecases/get_areas_usecase.dart';
import '../../../breakdown_reports/domain/entities/breakdown_report.dart';
import '../../../breakdown_reports/domain/usecases/get_all_breakdown_reports.dart';
import '../../../operation_reports/domain/entities/operation_report.dart';
import '../../../operation_reports/domain/usecases/listar_equipos_proceso.dart';
import '../../../preventive_schedules/domain/entities/preventive_schedule.dart';
import '../../../preventive_schedules/domain/repositories/preventive_schedule_repository.dart';
import '../../../work_orders/domain/entities/work_order.dart';
import '../../../work_orders/domain/usecases/get_all_work_orders.dart';
import '../../data/dashboard_repository.dart';
import '../../domain/entities/cost_center_maintenance_stats.dart';
import '../../domain/entities/dashboard_analytics.dart';
import '../../domain/entities/dashboard_stats.dart';

/// Periodo temporal para el gráfico interactivo y analítica del Dashboard.
enum DashboardChartPeriod {
  semana('Semana'),
  mes('Mes'),
  trimestre('Trimestre'),
  ano('Año'),
  historico('Histórico'),
  personalizado('Rango');

  const DashboardChartPeriod(this.label);
  final String label;
}

/// Punto de datos para una columna/intervalo del gráfico interactivo.
class DashboardChartPoint {
  const DashboardChartPoint({
    required this.label,
    required this.sublabel,
    required this.averiasCount,
    required this.pendingWorkOrdersCount,
    required this.completedWorkOrdersCount,
    required this.startDate,
    required this.endDate,
    this.unassignedBreakdownsCount = 0,
    this.waitingWorkOrdersCount = 0,
    this.inProgressWorkOrdersCount = 0,
    this.pausedWorkOrdersCount = 0,
    this.reviewPendingWorkOrdersCount = 0,
    this.rescheduledWorkOrdersCount = 0,
    this.cancelledWorkOrdersCount = 0,
    this.includeUnassignedInRate = true,
  });

  final String label;
  final String sublabel;
  final int averiasCount;
  final int pendingWorkOrdersCount;
  final int completedWorkOrdersCount;
  final DateTime startDate;
  final DateTime endDate;

  final int unassignedBreakdownsCount;
  final int waitingWorkOrdersCount;
  final int inProgressWorkOrdersCount;
  final int pausedWorkOrdersCount;
  final int reviewPendingWorkOrdersCount;
  final int rescheduledWorkOrdersCount;
  final int cancelledWorkOrdersCount;
  final bool includeUnassignedInRate;

  int get totalEvents =>
      averiasCount + pendingWorkOrdersCount + completedWorkOrdersCount;

  bool get hasWorkload =>
      completedWorkOrdersCount > 0 ||
      pendingWorkOrdersCount > 0 ||
      (includeUnassignedInRate && unassignedBreakdownsCount > 0) ||
      averiasCount > 0;

  /// Efectividad real de cierre en el corte (`null` cuando no hay carga registrada).
  double? get resolutionRate {
    final total = completedWorkOrdersCount +
        pendingWorkOrdersCount +
        (includeUnassignedInRate ? unassignedBreakdownsCount : 0);
    if (total == 0) return null;
    return (completedWorkOrdersCount / total) * 100.0;
  }
}

/// ViewModel para el Tablero General de Control y Monitoreo Ejecutivo.
class DashboardViewModel extends ChangeNotifier {
  DashboardViewModel({
    required this.dashboardRepository,
    required this.getAllWorkOrdersUseCase,
    required this.getAllBreakdownReportsUseCase,
    required this.preventiveScheduleRepository,
    this.listarEquiposProcesoUseCase,
    this.getAreasUseCase,
  });

  final DashboardRepository dashboardRepository;
  final GetAllWorkOrdersUseCase getAllWorkOrdersUseCase;
  final GetAllBreakdownReportsUseCase getAllBreakdownReportsUseCase;
  final PreventiveScheduleRepository preventiveScheduleRepository;
  final ListarEquiposProceso? listarEquiposProcesoUseCase;
  final GetAreasUseCase? getAreasUseCase;

  DashboardStats? _stats;
  DashboardStats? get stats => _stats;

  List<WorkOrder> _allWorkOrders = [];
  List<WorkOrder> get allWorkOrders => _allWorkOrders;

  List<WorkOrder> _pendingWorkOrders = [];
  List<WorkOrder> get pendingWorkOrders => _pendingWorkOrders;

  List<BreakdownReport> _allBreakdowns = [];
  List<BreakdownReport> get allBreakdowns => _allBreakdowns;

  List<BreakdownReport> _openBreakdowns = [];
  List<BreakdownReport> get openBreakdowns => _openBreakdowns;

  List<PreventiveSchedule> _upcomingSchedules = [];
  List<PreventiveSchedule> get upcomingSchedules => _upcomingSchedules;

  final Set<String> _processAssetCodes = <String>{};
  final Map<String, String> _areaNamesMap = <String, String>{};
  Map<String, String> get areaNamesMap => Map.unmodifiable(_areaNamesMap);

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String _errorMessage = '';
  String get errorMessage => _errorMessage;

  DateTime? _lastUpdated;
  DateTime? get lastUpdated => _lastUpdated;

  // Estado del gráfico interactivo y periodo global de analítica
  DashboardChartPeriod _chartPeriod = DashboardChartPeriod.mes;
  DashboardChartPeriod get chartPeriod => _chartPeriod;

  DashboardWorkOrderFilter _workOrderFilter =
      DashboardWorkOrderFilter.corrective;
  DashboardWorkOrderFilter get workOrderFilter => _workOrderFilter;

  DateTime? _customStartDate;
  DateTime? _customEndDate;
  DateTime? get customStartDate => _customStartDate;
  DateTime? get customEndDate => _customEndDate;

  // Estado del reporte por Centro de Costo y Tipo de Mantenimiento
  List<CostCenterMaintenanceStats> _costCenterStats = [];
  List<CostCenterMaintenanceStats> get costCenterStats => _costCenterStats;

  bool _isLoadingCostCenters = false;
  bool get isLoadingCostCenters => _isLoadingCostCenters;

  bool _onlyWithMaintenance = true;
  bool get onlyWithMaintenance => _onlyWithMaintenance;

  // Estado de productividad y tiempos por colaborador interno
  List<PersonnelProductivityStats> _personnelProductivity = [];
  List<PersonnelProductivityStats> get personnelProductivity =>
      _personnelProductivity;

  bool _isLoadingPersonnel = false;
  bool get isLoadingPersonnel => _isLoadingPersonnel;

  bool _onlyMaintenancePersonnel = false;
  bool get onlyMaintenancePersonnel => _onlyMaintenancePersonnel;

  List<CostCenterMaintenanceDetail> _selectedCostCenterDetails = [];
  List<CostCenterMaintenanceDetail> get selectedCostCenterDetails =>
      _selectedCostCenterDetails;

  bool _isLoadingDetails = false;
  bool get isLoadingDetails => _isLoadingDetails;

  int get totalCostCenterMaintenance =>
      _costCenterStats.fold(0, (sum, c) => sum + c.totalMaintenance);

  int get totalCostCenterCorrective =>
      _costCenterStats.fold(0, (sum, c) => sum + c.corrective);

  int get totalCostCenterPreventive =>
      _costCenterStats.fold(0, (sum, c) => sum + c.preventive);

  int get totalCostCenterPredictive =>
      _costCenterStats.fold(0, (sum, c) => sum + c.predictive);

  int get totalCostCenterImprovement =>
      _costCenterStats.fold(0, (sum, c) => sum + c.improvement);

  int get totalCostCenterOtherTypes =>
      _costCenterStats.fold(0, (sum, c) => sum + c.otherTypes);

  double get totalCostCenterHours =>
      _costCenterStats.fold(0.0, (sum, c) => sum + c.totalRealHours);

  int? _selectedChartPointIndex;
  int? get selectedChartPointIndex => _selectedChartPointIndex;

  bool _showAveriasSeries = true;
  bool get showAveriasSeries => _showAveriasSeries;

  bool _showPendingSeries = true;
  bool get showPendingSeries => _showPendingSeries;

  bool _showCompletedSeries = true;
  bool get showCompletedSeries => _showCompletedSeries;

  /// Determina si un código de activo pertenece a un equipo crítico de proceso
  /// (directamente o como subcomponente de un padre marcado con EsEquipoProceso).
  bool isProcessAsset(String assetId) {
    if (assetId.isEmpty || _processAssetCodes.isEmpty) return false;
    if (_processAssetCodes.contains(assetId)) return true;
    return _processAssetCodes.any((code) => assetId.startsWith('$code-'));
  }

  bool get isFilteredByDate => _chartPeriod != DashboardChartPeriod.historico;

  (DateTime? start, DateTime? end) get _apiDateBounds {
    if (_chartPeriod == DashboardChartPeriod.historico) return (null, null);
    return (activePeriodStart, activePeriodEnd);
  }

  (DateTime start, DateTime end) get activePeriodBounds {
    final now = DateTime.now();
    switch (_chartPeriod) {
      case DashboardChartPeriod.semana:
        final d = now.subtract(const Duration(days: 6));
        return (
          DateTime(d.year, d.month, d.day, 0, 0, 0),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case DashboardChartPeriod.mes:
        final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
        return (
          DateTime(now.year, now.month, 1, 0, 0, 0),
          DateTime(now.year, now.month, daysInMonth, 23, 59, 59),
        );
      case DashboardChartPeriod.trimestre:
        final qStartMonth = ((now.month - 1) ~/ 3) * 3 + 1;
        return (
          DateTime(now.year, qStartMonth, 1, 0, 0, 0),
          DateTime(now.year, qStartMonth + 3, 0, 23, 59, 59),
        );

      case DashboardChartPeriod.ano:
        return (
          DateTime(now.year, 1, 1, 0, 0, 0),
          DateTime(now.year, 12, 31, 23, 59, 59),
        );
      case DashboardChartPeriod.historico:
        return (
          DateTime(now.year - 3, 1, 1, 0, 0, 0),
          DateTime(now.year, 12, 31, 23, 59, 59),
        );
      case DashboardChartPeriod.personalizado:
        final s = _customStartDate ?? DateTime(now.year, now.month, 1);
        final e = _customEndDate ?? now;
        final start = s.isAfter(e) ? e : s;
        final end = s.isAfter(e) ? s : e;
        return (
          DateTime(start.year, start.month, start.day, 0, 0, 0),
          DateTime(end.year, end.month, end.day, 23, 59, 59),
        );
    }
  }

  DateTime get activePeriodStart => activePeriodBounds.$1;
  DateTime get activePeriodEnd => activePeriodBounds.$2;

  String get activePeriodDescription {
    if (_chartPeriod == DashboardChartPeriod.historico) {
      return 'Histórico completo';
    }
    String fmt(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    if (_chartPeriod == DashboardChartPeriod.trimestre) {
      final quarter = ((DateTime.now().month - 1) ~/ 3) + 1;
      return 'Trimestre T$quarter (${fmt(activePeriodStart)} - ${fmt(activePeriodEnd)})';
    }
    if (_chartPeriod == DashboardChartPeriod.personalizado) {
      return 'Rango (${fmt(activePeriodStart)} - ${fmt(activePeriodEnd)})';
    }
    return '${_chartPeriod.label} (${fmt(activePeriodStart)} - ${fmt(activePeriodEnd)})';
  }

  bool _isRefreshingStats = false;
  bool get isRefreshingStats => _isRefreshingStats;

  void setChartPeriod(DashboardChartPeriod period) {
    if (period == DashboardChartPeriod.personalizado &&
        (_customStartDate == null || _customEndDate == null)) {
      final now = DateTime.now();
      _customStartDate = DateTime(now.year, now.month, 1);
      _customEndDate = now;
    }
    if (_chartPeriod == period && period != DashboardChartPeriod.personalizado) {
      return;
    }
    _chartPeriod = period;
    _selectedChartPointIndex = null;
    notifyListeners();
    _refreshPeriodServerMetrics();
  }

  void setCustomDateRange(DateTime start, DateTime end) {
    final s = start.isAfter(end) ? end : start;
    final e = start.isAfter(end) ? start : end;
    _customStartDate = DateTime(s.year, s.month, s.day, 0, 0, 0);
    _customEndDate = DateTime(e.year, e.month, e.day, 23, 59, 59);
    _chartPeriod = DashboardChartPeriod.personalizado;
    _selectedChartPointIndex = null;
    notifyListeners();
    _refreshPeriodServerMetrics();
  }

  void setWorkOrderFilter(DashboardWorkOrderFilter filter) {
    if (_workOrderFilter == filter) return;
    _workOrderFilter = filter;
    _selectedChartPointIndex = null;
    notifyListeners();
  }

  Future<void> _refreshPeriodServerMetrics() async {
    final (start, end) = _apiDateBounds;
    _isRefreshingStats = true;
    notifyListeners();
    try {
      final updated = await dashboardRepository.getStats(
        startDate: start,
        endDate: end,
      );
      _stats = updated;
    } catch (e) {
      debugPrint('Error refrescando KPIs por periodo: $e');
    } finally {
      _isRefreshingStats = false;
      notifyListeners();
    }
    await Future.wait([
      loadCostCenterMaintenance(startDate: start, endDate: end),
      loadPersonnelProductivity(startDate: start, endDate: end),
    ]);
  }

  Future<void> toggleOnlyMaintenancePersonnel() async {
    _onlyMaintenancePersonnel = !_onlyMaintenancePersonnel;
    final (start, end) = _apiDateBounds;
    await loadPersonnelProductivity(startDate: start, endDate: end);
  }

  Future<void> loadPersonnelProductivity({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    _isLoadingPersonnel = true;
    notifyListeners();
    try {
      _personnelProductivity = await dashboardRepository.getPersonnelProductivity(
        startDate: startDate,
        endDate: endDate,
        onlyActive: true,
        onlyMaintenance: _onlyMaintenancePersonnel,
      );
    } catch (e) {
      debugPrint('Error cargando productividad de personal: $e');
    } finally {
      _isLoadingPersonnel = false;
      notifyListeners();
    }
  }

  void selectChartPoint(int? index) {
    if (_selectedChartPointIndex == index) {
      _selectedChartPointIndex = null;
    } else {
      _selectedChartPointIndex = index;
    }
    notifyListeners();
  }

  void toggleAveriasSeries() {
    _showAveriasSeries = !_showAveriasSeries;
    notifyListeners();
  }

  void togglePendingSeries() {
    _showPendingSeries = !_showPendingSeries;
    notifyListeners();
  }

  void toggleCompletedSeries() {
    _showCompletedSeries = !_showCompletedSeries;
    notifyListeners();
  }

  /// Puntos calculados para el gráfico según el periodo y filtro activo.
  List<DashboardChartPoint> get chartPoints => _computeChartPoints(_chartPeriod);

  int get totalAveriasInPeriod =>
      chartPoints.fold<int>(0, (sum, p) => sum + p.averiasCount);

  int get totalUnassignedBreakdownsInPeriod =>
      chartPoints.fold<int>(0, (sum, p) => sum + p.unassignedBreakdownsCount);

  int get totalPendingInPeriod =>
      chartPoints.fold<int>(0, (sum, p) => sum + p.pendingWorkOrdersCount);

  int get totalCompletedInPeriod =>
      chartPoints.fold<int>(0, (sum, p) => sum + p.completedWorkOrdersCount);

  int get totalCancelledInPeriod =>
      chartPoints.fold<int>(0, (sum, p) => sum + p.cancelledWorkOrdersCount);

  /// Efectividad global del periodo (`null` cuando no hay carga laboral en el rango).
  double? get overallResolutionRate {
    final includeUnassigned =
        _workOrderFilter != DashboardWorkOrderFilter.preventive;
    final total = totalCompletedInPeriod +
        totalPendingInPeriod +
        (includeUnassigned ? totalUnassignedBreakdownsInPeriod : 0);
    if (total == 0) return null;
    return (totalCompletedInPeriod / total) * 100.0;
  }

  bool _matchesWorkOrderFilter(WorkOrder wo) {
    switch (_workOrderFilter) {
      case DashboardWorkOrderFilter.corrective:
        return wo.isCorrective;
      case DashboardWorkOrderFilter.preventive:
        return wo.isPreventive;
      case DashboardWorkOrderFilter.all:
        return true;
    }
  }

  bool _isInRange(DateTime? date, DateTime start, DateTime end) {
    if (date == null) return false;
    final startSec = start.subtract(const Duration(seconds: 1));
    final endSec = end.add(const Duration(seconds: 1));
    return date.isAfter(startSec) && date.isBefore(endSec);
  }

  /// Top de equipos con mayor recurrencia de averías y horas correctivas en el periodo activo.
  List<AssetFailureSummary> get topFailingAssets {
    final (start, end) = activePeriodBounds;

    final validBreakdowns = _allBreakdowns.where((b) {
      if (b.status == BreakdownReportStatus.rejected) return false;
      if (_chartPeriod == DashboardChartPeriod.historico) return true;
      return _isInRange(b.reportedAt, start, end);
    }).toList();

    final periodWos = _allWorkOrders.where((wo) {
      if (wo.status == WorkOrderStatus.cancelled) return false;
      if (!_matchesWorkOrderFilter(wo)) return false;
      if (_chartPeriod == DashboardChartPeriod.historico) return true;
      final refDate = wo.status == WorkOrderStatus.completed
          ? wo.effectiveClosureDate
          : (wo.scheduledDate ?? wo.createdAt);
      return _isInRange(refDate, start, end);
    }).toList();

    final Map<String, _AssetAccumulator> map = {};

    _AssetAccumulator ensure(String assetId, String assetName, String areaId) {
      return map.putIfAbsent(
        assetId,
        () => _AssetAccumulator(
          assetId: assetId,
          assetName: assetName,
          areaId: areaId,
          areaName: _areaNamesMap[areaId] ?? areaId,
          isProcess: isProcessAsset(assetId),
        ),
      );
    }

    for (final b in validBreakdowns) {
      final acc = ensure(b.assetId, b.assetName, b.areaId);
      acc.breakdownCount++;
      if (b.isOpen) acc.openBreakdownsCount++;
      if (b.reportedAt != null &&
          (acc.lastIncidentDate == null ||
              b.reportedAt!.isAfter(acc.lastIncidentDate!))) {
        acc.lastIncidentDate = b.reportedAt;
      }
      final faultLabel = _normalizeFaultDisplay(b.description);
      acc.faultFrequency[faultLabel] =
          (acc.faultFrequency[faultLabel] ?? 0) + 1;
    }

    for (final wo in periodWos) {
      final acc = ensure(wo.assetId, wo.assetName, wo.areaId ?? '');
      acc.totalWorkOrdersCount++;
      if (wo.isCorrective) acc.correctiveWorkOrdersCount++;
      acc.totalRealHours += (wo.actualHours ?? 0.0);
      acc.totalEstimatedHours += (wo.estimatedHours ?? 0.0);
      acc.totalPausedMinutes += wo.minutosPausaAcumulados;
      final woDate = wo.status == WorkOrderStatus.completed
          ? wo.effectiveClosureDate
          : (wo.scheduledDate ?? wo.createdAt);
      if (woDate != null &&
          (acc.lastIncidentDate == null ||
              woDate.isAfter(acc.lastIncidentDate!))) {
        acc.lastIncidentDate = woDate;
      }
      if (wo.isCorrective && acc.faultFrequency.isEmpty) {
        final faultLabel = _normalizeFaultDisplay(wo.description);
        acc.faultFrequency[faultLabel] =
            (acc.faultFrequency[faultLabel] ?? 0) + 1;
      }
    }

    final result = map.values.where((a) {
      if (_workOrderFilter == DashboardWorkOrderFilter.preventive) {
        return a.totalWorkOrdersCount > 0;
      }
      return a.breakdownCount > 0 || a.correctiveWorkOrdersCount > 0;
    }).map((acc) {
      final sortedFaults = acc.faultFrequency.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final topFault =
          sortedFaults.isNotEmpty ? sortedFaults.first.key : null;
      final recentFaults = sortedFaults
          .take(3)
          .map((e) => e.value > 1 ? '${e.key} (${e.value})' : e.key)
          .toList();

      return AssetFailureSummary(
        assetId: acc.assetId,
        assetName: acc.assetName,
        areaId: acc.areaId,
        areaName: acc.areaName,
        isProcessEquipment: acc.isProcess,
        breakdownCount: acc.breakdownCount,
        openBreakdownsCount: acc.openBreakdownsCount,
        correctiveWorkOrdersCount: acc.correctiveWorkOrdersCount,
        totalWorkOrdersCount: acc.totalWorkOrdersCount,
        totalRealHours: acc.totalRealHours,
        totalEstimatedHours: acc.totalEstimatedHours,
        totalPausedMinutes: acc.totalPausedMinutes,
        lastIncidentDate: acc.lastIncidentDate,
        topFaultDescription: topFault,
        recentFaults: recentFaults,
      );
    }).toList()
      ..sort((a, b) {
        final incCompare = b.totalIncidentsScore.compareTo(a.totalIncidentsScore);
        if (incCompare != 0) return incCompare;
        final hoursCompare = b.totalRealHours.compareTo(a.totalRealHours);
        if (hoursCompare != 0) return hoursCompare;
        return b.openBreakdownsCount.compareTo(a.openBreakdownsCount);
      });

    return result;
  }

  /// Averías más frecuentes agrupadas por descripción de falla en el periodo activo.
  List<RecurrentFaultSummary> get recurrentFaults {
    final (start, end) = activePeriodBounds;

    final validBreakdowns = _allBreakdowns.where((b) {
      if (b.status == BreakdownReportStatus.rejected) return false;
      if (_chartPeriod == DashboardChartPeriod.historico) return true;
      return _isInRange(b.reportedAt, start, end);
    }).toList();

    final woById = <String, WorkOrder>{
      for (final wo in _allWorkOrders) wo.id: wo,
    };

    final Map<String, _FaultAccumulator> groups = {};
    for (final b in validBreakdowns) {
      final display = _normalizeFaultDisplay(b.description);
      final key = display.toLowerCase();
      final acc = groups.putIfAbsent(key, () => _FaultAccumulator(display));
      acc.occurrences++;
      acc.assetIds.add(b.assetId);
      acc.assetNames.add(b.assetName);
      if (isProcessAsset(b.assetId)) acc.processOccurrences++;
      if (b.isOpen) acc.openCount++;
      if (b.reportedAt != null &&
          (acc.lastReportedAt == null ||
              b.reportedAt!.isAfter(acc.lastReportedAt!))) {
        acc.lastReportedAt = b.reportedAt;
      }
      if (b.workOrderId != null) {
        final linkedWo = woById[b.workOrderId!];
        if (linkedWo != null && linkedWo.actualHours != null) {
          acc.totalRealHours += linkedWo.actualHours!;
          acc.measuredOrders++;
        }
      }
    }

    final result = groups.values.map((acc) {
      return RecurrentFaultSummary(
        faultLabel: acc.label,
        occurrences: acc.occurrences,
        affectedAssetsCount: acc.assetIds.length,
        assetIds: acc.assetIds.toList(),
        assetNames: acc.assetNames.toList(),
        processOccurrences: acc.processOccurrences,
        totalRealHours: acc.totalRealHours,
        avgRealHours: acc.measuredOrders > 0
            ? acc.totalRealHours / acc.measuredOrders
            : 0.0,
        openCount: acc.openCount,
        lastReportedAt: acc.lastReportedAt,
      );
    }).toList()
      ..sort((a, b) {
        final occCompare = b.occurrences.compareTo(a.occurrences);
        if (occCompare != 0) return occCompare;
        return b.totalRealHours.compareTo(a.totalRealHours);
      });

    return result;
  }

  /// Consolidado general e individual de tiempos reales por Orden de Trabajo.
  WorkOrderTimeOverview get workOrderTimeOverview {
    final (start, end) = activePeriodBounds;

    final filtered = _allWorkOrders.where((wo) {
      if (wo.status == WorkOrderStatus.cancelled) return false;
      if (!_matchesWorkOrderFilter(wo)) return false;
      if (_chartPeriod == DashboardChartPeriod.historico) return true;
      final refDate = wo.status == WorkOrderStatus.completed
          ? wo.effectiveClosureDate
          : (wo.scheduledDate ?? wo.createdAt);
      return _isInRange(refDate, start, end);
    }).toList();

    filtered.sort((a, b) {
      final dateA = (a.status == WorkOrderStatus.completed
              ? a.effectiveClosureDate
              : (a.fechaInicioReal ?? a.createdAt ?? a.scheduledDate)) ??
          DateTime(2000);
      final dateB = (b.status == WorkOrderStatus.completed
              ? b.effectiveClosureDate
              : (b.fechaInicioReal ?? b.createdAt ?? b.scheduledDate)) ??
          DateTime(2000);
      return dateB.compareTo(dateA);
    });

    int closedCount = 0;
    int openCount = 0;
    int measuredCount = 0;
    double totalReal = 0.0;
    double totalEstimatedForMeasured = 0.0;
    double totalEstimated = 0.0;
    int totalPaused = 0;

    final items = <WorkOrderTimeMetric>[];
    for (final wo in filtered) {
      if (wo.status == WorkOrderStatus.completed) {
        closedCount++;
      } else {
        openCount++;
      }
      final real = wo.actualHours;
      final est = wo.estimatedHours;
      if (real != null && real > 0) {
        measuredCount++;
        totalReal += real;
        if (est != null && est > 0) {
          totalEstimatedForMeasured += est;
        }
      }
      if (est != null && est > 0) {
        totalEstimated += est;
      }
      totalPaused += wo.minutosPausaAcumulados;

      items.add(
        WorkOrderTimeMetric(
          workOrder: wo,
          isProcessEquipment: isProcessAsset(wo.assetId),
          realHours: real,
          estimatedHours: est,
          pausedMinutes: wo.minutosPausaAcumulados,
          createdAt: wo.createdAt,
          startedAt: wo.fechaInicioReal,
          closedAt: wo.status == WorkOrderStatus.completed
              ? wo.effectiveClosureDate
              : null,
        ),
      );
    }

    final avgReal = measuredCount > 0 ? totalReal / measuredCount : 0.0;
    final avgPaused =
        filtered.isNotEmpty ? totalPaused / filtered.length : 0.0;
    final variancePct = totalEstimatedForMeasured > 0
        ? ((totalReal - totalEstimatedForMeasured) /
                totalEstimatedForMeasured) *
            100.0
        : null;

    return WorkOrderTimeOverview(
      totalOrders: filtered.length,
      closedOrders: closedCount,
      openOrders: openCount,
      ordersWithRealHours: measuredCount,
      totalRealHours: totalReal,
      totalEstimatedHours: totalEstimated,
      avgRealHoursPerMeasuredOrder: avgReal,
      overallVariancePct: variancePct,
      totalPausedMinutes: totalPaused,
      avgPausedMinutes: avgPaused,
      items: items,
    );
  }

  String _normalizeFaultDisplay(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return 'Falla sin descripción';
    return cleaned.replaceAll(RegExp(r'[.;,]+$'), '');
  }

  /// Carga integral de todos los indicadores y listas pendientes del tablero.
  Future<void> loadDashboard() async {
    _isLoading = true;
    _errorMessage = '';
    notifyListeners();

    try {
      final (apiStart, apiEnd) = _apiDateBounds;
      final results = await Future.wait<dynamic>([
        dashboardRepository
            .getStats(startDate: apiStart, endDate: apiEnd)
            .catchError(
              (_) => const DashboardStats(
                totalAssets: 0,
                pendingWorkOrders: 0,
                inProgressWorkOrders: 0,
                completedWorkOrders: 0,
                activeSchedules: 0,
                totalKardexLogs: 0,
              ),
            ),
        getAllWorkOrdersUseCase(const GetAllWorkOrdersParams()).catchError(
              (_) => <WorkOrder>[],
            ),
        getAllBreakdownReportsUseCase(const GetAllBreakdownReportsParams())
            .catchError(
              (_) => <BreakdownReport>[],
            ),
        preventiveScheduleRepository
            .getAllSchedules(status: ScheduleStatus.active)
            .catchError((_) => <PreventiveSchedule>[]),
        if (listarEquiposProcesoUseCase != null)
          listarEquiposProcesoUseCase!(null)
              .catchError((_) => <EquipoProceso>[])
        else
          Future<List<EquipoProceso>>.value(<EquipoProceso>[]),
        if (getAreasUseCase != null)
          getAreasUseCase!(const NoParams()).catchError((_) => <Area>[])
        else
          Future<List<Area>>.value(<Area>[]),
      ]);

      _stats = results[0] as DashboardStats;

      // 1. Guardar todas las órdenes de trabajo y priorizar TODAS las OTs abiertas
      // (Pendiente, En Progreso, Pausada, Por Validar y Reprogramada).
      _allWorkOrders = results[1] as List<WorkOrder>;
      _pendingWorkOrders = _allWorkOrders
          .where((wo) => wo.isOpenWithRescheduled)
          .toList()
        ..sort((a, b) {
          final priorityCompare = b.priority.index.compareTo(a.priority.index);
          if (priorityCompare != 0) return priorityCompare;
          final dateA = a.scheduledDate ?? a.createdAt ?? DateTime(2000);
          final dateB = b.scheduledDate ?? b.createdAt ?? DateTime(2000);
          return dateA.compareTo(dateB);
        });

      // 2. Guardar todas las averías y priorizar abiertas
      _allBreakdowns = results[2] as List<BreakdownReport>;
      _openBreakdowns = _allBreakdowns.where((b) => b.isOpen).toList()
        ..sort((a, b) {
          final sevCompare = b.severity.index.compareTo(a.severity.index);
          if (sevCompare != 0) return sevCompare;
          final dateA = a.reportedAt ?? DateTime(2000);
          final dateB = b.reportedAt ?? DateTime(2000);
          return dateB.compareTo(dateA);
        });

      // 3. Preventivos: vencidos y próximos primero (menor daysRemaining)
      final allSchedules = List<PreventiveSchedule>.from(
        results[3] as List<PreventiveSchedule>,
      );
      _upcomingSchedules = allSchedules
        ..sort((a, b) => a.daysRemaining.compareTo(b.daysRemaining));

      // 4. Índice de equipos críticos de proceso
      final equiposProceso = results[4] as List<EquipoProceso>;
      _processAssetCodes
        ..clear()
        ..addAll(equiposProceso.map((e) => e.codigoActivo));

      // 5. Catálogo de nombres de áreas
      final areasRaw = results[5] as List;
      _areaNamesMap.clear();
      for (final area in areasRaw) {
        try {
          final dynamic a = area;
          final id = a.id?.toString();
          final name = a.name?.toString();
          if (id != null && name != null) {
            _areaNamesMap[id] = name;
          }
        } catch (_) {}
      }

      _lastUpdated = DateTime.now();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    // Cargar métricas secundarias en segundo plano respetando el periodo activo
    final (apiStart, apiEnd) = _apiDateBounds;
    await Future.wait([
      loadCostCenterMaintenance(startDate: apiStart, endDate: apiEnd),
      loadPersonnelProductivity(startDate: apiStart, endDate: apiEnd),
    ]);
  }

  Future<void> toggleOnlyWithMaintenance() async {
    _onlyWithMaintenance = !_onlyWithMaintenance;
    if (_chartPeriod == DashboardChartPeriod.historico) {
      await loadCostCenterMaintenance();
    } else {
      await loadCostCenterMaintenance(
        startDate: activePeriodStart,
        endDate: activePeriodEnd,
      );
    }
  }

  Future<void> loadCostCenterMaintenance({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    _isLoadingCostCenters = true;
    notifyListeners();
    try {
      _costCenterStats = await dashboardRepository.getMaintenanceByCostCenter(
        startDate: startDate,
        endDate: endDate,
        onlyWithMaintenance: _onlyWithMaintenance,
      );
    } catch (e) {
      debugPrint(
          'Error cargando métricas de mantenimiento por centro de costo: $e');
    } finally {
      _isLoadingCostCenters = false;
      notifyListeners();
    }
  }

  Future<List<CostCenterMaintenanceDetail>> getCostCenterDetails({
    String? costCenter,
    String? areaId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    _isLoadingDetails = true;
    notifyListeners();
    try {
      _selectedCostCenterDetails =
          await dashboardRepository.getMaintenanceByCostCenterDetails(
        costCenter: costCenter,
        areaId: areaId,
        startDate: startDate,
        endDate: endDate,
      );
      return _selectedCostCenterDetails;
    } catch (e) {
      debugPrint('Error cargando detalle de órdenes por centro de costo: $e');
      return [];
    } finally {
      _isLoadingDetails = false;
      notifyListeners();
    }
  }

  /// Método retrocompatible
  Future<void> loadStats() => loadDashboard();

  /// Algoritmo de agregación temporal para el gráfico interactivo
  List<DashboardChartPoint> _computeChartPoints(DashboardChartPeriod period) {
    final now = DateTime.now();
    const monthShortNames = [
      '',
      'Ene',
      'Feb',
      'Mar',
      'Abr',
      'May',
      'Jun',
      'Jul',
      'Ago',
      'Sep',
      'Oct',
      'Nov',
      'Dic',
    ];

    switch (period) {
      case DashboardChartPeriod.semana:
        return List.generate(7, (i) {
          final dayDate = now.subtract(Duration(days: 6 - i));
          final start =
              DateTime(dayDate.year, dayDate.month, dayDate.day, 0, 0, 0);
          final end =
              DateTime(dayDate.year, dayDate.month, dayDate.day, 23, 59, 59);

          const dayNames = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];
          final dayName = dayNames[dayDate.weekday % 7];
          final label = '$dayName ${dayDate.day}';
          final sublabel =
              '${dayDate.day.toString().padLeft(2, '0')}/${dayDate.month.toString().padLeft(2, '0')}/${dayDate.year}';

          return _buildPoint(label, sublabel, start, end);
        });

      case DashboardChartPeriod.mes:
        final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
        final weekRanges = [
          (1, 7, 'Sem 1'),
          (8, 14, 'Sem 2'),
          (15, 21, 'Sem 3'),
          (22, daysInMonth, 'Sem 4'),
        ];
        final monthName = monthShortNames[now.month];

        return weekRanges.map((range) {
          final start = DateTime(now.year, now.month, range.$1, 0, 0, 0);
          final end = DateTime(now.year, now.month, range.$2, 23, 59, 59);
          final label = range.$3;
          final sublabel =
              '${range.$1}-${range.$2} $monthName ${now.year}';
          return _buildPoint(label, sublabel, start, end);
        }).toList();

      case DashboardChartPeriod.trimestre:
        final qStartMonth = ((now.month - 1) ~/ 3) * 3 + 1;
        return List.generate(3, (i) {
          final m = qStartMonth + i;
          final daysInMonth = DateTime(now.year, m + 1, 0).day;
          final start = DateTime(now.year, m, 1, 0, 0, 0);
          final end = DateTime(now.year, m, daysInMonth, 23, 59, 59);
          final label = monthShortNames[m];
          final sublabel = '$label ${now.year}';
          return _buildPoint(label, sublabel, start, end);
        });

      case DashboardChartPeriod.ano:
        return List.generate(12, (i) {
          final m = i + 1;
          final daysInMonth = DateTime(now.year, m + 1, 0).day;
          final start = DateTime(now.year, m, 1, 0, 0, 0);
          final end = DateTime(now.year, m, daysInMonth, 23, 59, 59);
          final label = monthShortNames[m];
          final sublabel = '$label ${now.year}';
          return _buildPoint(label, sublabel, start, end);
        });

      case DashboardChartPeriod.historico:
        final currentYear = now.year;
        final years = [
          currentYear - 3,
          currentYear - 2,
          currentYear - 1,
          currentYear,
        ];
        return years.map((y) {
          final start = DateTime(y, 1, 1, 0, 0, 0);
          final end = DateTime(y, 12, 31, 23, 59, 59);
          final label = '$y';
          final sublabel = 'Año $y';
          return _buildPoint(label, sublabel, start, end);
        }).toList();

      case DashboardChartPeriod.personalizado:
        final (rangeStart, rangeEnd) = activePeriodBounds;
        final totalDays = rangeEnd.difference(rangeStart).inDays + 1;

        if (totalDays <= 14) {
          return List.generate(totalDays, (i) {
            final d = rangeStart.add(Duration(days: i));
            final start = DateTime(d.year, d.month, d.day, 0, 0, 0);
            final end = DateTime(d.year, d.month, d.day, 23, 59, 59);
            final label = '${d.day}/${d.month}';
            final sublabel =
                '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
            return _buildPoint(label, sublabel, start, end);
          });
        }

        if (totalDays <= 90) {
          final points = <DashboardChartPoint>[];
          var cursor = rangeStart;
          int idx = 1;
          while (!cursor.isAfter(rangeEnd)) {
            final rawEnd = cursor.add(const Duration(days: 6));
            final bucketEnd = rawEnd.isAfter(rangeEnd) ? rangeEnd : rawEnd;
            final start = DateTime(cursor.year, cursor.month, cursor.day, 0, 0, 0);
            final end = DateTime(
                bucketEnd.year, bucketEnd.month, bucketEnd.day, 23, 59, 59);
            final label = 'S$idx';
            final sublabel =
                '${cursor.day}/${cursor.month} - ${bucketEnd.day}/${bucketEnd.month}';
            points.add(_buildPoint(label, sublabel, start, end));
            cursor = bucketEnd.add(const Duration(days: 1));
            idx++;
          }
          return points;
        }

        // Cortes mensuales dentro del rango personalizado
        final points = <DashboardChartPoint>[];
        var cursor = DateTime(rangeStart.year, rangeStart.month, 1);
        final endMonth = DateTime(rangeEnd.year, rangeEnd.month, 1);
        while (!cursor.isAfter(endMonth)) {
          final monthStart = DateTime(cursor.year, cursor.month, 1, 0, 0, 0);
          final monthLastDay =
              DateTime(cursor.year, cursor.month + 1, 0, 23, 59, 59);
          final start =
              monthStart.isBefore(rangeStart) ? rangeStart : monthStart;
          final end =
              monthLastDay.isAfter(rangeEnd) ? rangeEnd : monthLastDay;
          final label = monthShortNames[cursor.month];
          final sublabel = '$label ${cursor.year}';
          points.add(_buildPoint(label, sublabel, start, end));
          cursor = DateTime(cursor.year, cursor.month + 1, 1);
        }
        return points;
    }
  }

  DashboardChartPoint _buildPoint(
    String label,
    String sublabel,
    DateTime start,
    DateTime end,
  ) {
    final startSec = start.subtract(const Duration(seconds: 1));
    final endSec = end.add(const Duration(seconds: 1));
    final includeBreakdowns =
        _workOrderFilter != DashboardWorkOrderFilter.preventive;

    // 1. Averías reportadas en el periodo (excl. rechazadas para mantener consistencia operativa)
    final breakdownsInPeriod = includeBreakdowns
        ? _allBreakdowns.where((b) {
            if (b.status == BreakdownReportStatus.rejected) return false;
            if (b.reportedAt == null) return false;
            return b.reportedAt!.isAfter(startSec) &&
                b.reportedAt!.isBefore(endSec);
          }).toList()
        : const <BreakdownReport>[];

    final averiasInPeriod = breakdownsInPeriod.length;
    final unassignedInPeriod = breakdownsInPeriod
        .where((b) => b.status == BreakdownReportStatus.reported)
        .length;

    // 2. OTs abiertas en el periodo (todos los estados activos + reprogramadas)
    int waiting = 0;
    int inProgress = 0;
    int paused = 0;
    int reviewPending = 0;
    int rescheduled = 0;
    int completed = 0;
    int cancelled = 0;

    for (final wo in _allWorkOrders) {
      if (!_matchesWorkOrderFilter(wo)) continue;

      if (wo.isOpenWithRescheduled) {
        final refDate = wo.scheduledDate ?? wo.createdAt;
        if (refDate == null ||
            !refDate.isAfter(startSec) ||
            !refDate.isBefore(endSec)) {
          continue;
        }
        switch (wo.status) {
          case WorkOrderStatus.pending:
            waiting++;
          case WorkOrderStatus.inProgress:
            inProgress++;
          case WorkOrderStatus.paused:
            paused++;
          case WorkOrderStatus.reviewPending:
            reviewPending++;
          case WorkOrderStatus.rescheduled:
            rescheduled++;
          case WorkOrderStatus.completed:
          case WorkOrderStatus.cancelled:
          case WorkOrderStatus.unfulfilled:
            break;
        }
      } else if (wo.status == WorkOrderStatus.completed) {
        // Cierre atribuido a fecha real de aprobación / finalización
        final refDate = wo.effectiveClosureDate;
        if (refDate != null &&
            refDate.isAfter(startSec) &&
            refDate.isBefore(endSec)) {
          completed++;
        }
      } else if (wo.status == WorkOrderStatus.cancelled) {
        final refDate = wo.fechaFinReal ?? wo.createdAt ?? wo.scheduledDate;
        if (refDate != null &&
            refDate.isAfter(startSec) &&
            refDate.isBefore(endSec)) {
          cancelled++;
        }
      }
    }

    final pendingInPeriod =
        waiting + inProgress + paused + reviewPending + rescheduled;

    return DashboardChartPoint(
      label: label,
      sublabel: sublabel,
      averiasCount: averiasInPeriod,
      pendingWorkOrdersCount: pendingInPeriod,
      completedWorkOrdersCount: completed,
      startDate: start,
      endDate: end,
      unassignedBreakdownsCount: unassignedInPeriod,
      waitingWorkOrdersCount: waiting,
      inProgressWorkOrdersCount: inProgress,
      pausedWorkOrdersCount: paused,
      reviewPendingWorkOrdersCount: reviewPending,
      rescheduledWorkOrdersCount: rescheduled,
      cancelledWorkOrdersCount: cancelled,
      includeUnassignedInRate: includeBreakdowns,
    );
  }
}

class _AssetAccumulator {
  _AssetAccumulator({
    required this.assetId,
    required this.assetName,
    required this.areaId,
    required this.areaName,
    required this.isProcess,
  });

  final String assetId;
  final String assetName;
  final String areaId;
  final String areaName;
  final bool isProcess;

  int breakdownCount = 0;
  int openBreakdownsCount = 0;
  int correctiveWorkOrdersCount = 0;
  int totalWorkOrdersCount = 0;
  double totalRealHours = 0.0;
  double totalEstimatedHours = 0.0;
  int totalPausedMinutes = 0;
  DateTime? lastIncidentDate;
  final Map<String, int> faultFrequency = {};
}

class _FaultAccumulator {
  _FaultAccumulator(this.label);

  final String label;
  int occurrences = 0;
  final Set<String> assetIds = {};
  final Set<String> assetNames = {};
  int processOccurrences = 0;
  double totalRealHours = 0.0;
  int measuredOrders = 0;
  int openCount = 0;
  DateTime? lastReportedAt;
}

import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_endpoints.dart';
import '../../domain/entities/cost_center_maintenance_stats.dart';
import '../../domain/entities/dashboard_analytics.dart';
import '../../domain/entities/dashboard_stats.dart';
import '../models/cost_center_maintenance_stats_model.dart';

/// DataSource remoto de Dashboard contra la API REST (SQL Server).
class DashboardRemoteDataSource {
  const DashboardRemoteDataSource(this._apiClient);

  final ApiClient _apiClient;

  String _buildQuery(Map<String, String> params) {
    if (params.isEmpty) return '';
    return '?${params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
  }

  Future<DashboardStats> getStats({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final params = <String, String>{};
    if (startDate != null) params['startDate'] = startDate.toIso8601String();
    if (endDate != null) params['endDate'] = endDate.toIso8601String();

    final response = await _apiClient.get(
      '${ApiEndpoints.dashboardStats}${_buildQuery(params)}',
    );
    if (response is Map<String, dynamic>) {
      int parseNum(dynamic val) {
        if (val is int) return val;
        if (val is num) return val.toInt();
        return int.tryParse(val?.toString() ?? '') ?? 0;
      }

      double parseDouble(dynamic val) {
        if (val is double) return val;
        if (val is num) return val.toDouble();
        return double.tryParse(val?.toString() ?? '') ?? 100.0;
      }

      return DashboardStats(
        totalAssets: parseNum(
            response['ParentTotalAssets'] ??
            response['TotalAssets'] ??
            response['totalAssets']),
        activeAssets: parseNum(
            response['ParentActiveAssets'] ??
            response['ActiveAssets'] ??
            response['activeAssets']),
        parentInactiveAssets: parseNum(
            response['ParentInactiveAssets'] ??
            response['parentInactiveAssets']),
        parentTransferredAssets: parseNum(
            response['ParentTransferredAssets'] ??
            response['parentTransferredAssets']),
        processParentActiveAssets: parseNum(
            response['ProcessParentActiveAssets'] ??
            response['processParentActiveAssets']),
        processParentTotalAssets: parseNum(
            response['ProcessParentTotalAssets'] ??
            response['processParentTotalAssets']),
        generalParentActiveAssets: parseNum(
            response['GeneralParentActiveAssets'] ??
            response['generalParentActiveAssets']),
        generalParentTotalAssets: parseNum(
            response['GeneralParentTotalAssets'] ??
            response['generalParentTotalAssets']),
        pendingWorkOrders: parseNum(
            response['PendingWorkOrders'] ??
            response['pendingWorkOrders'] ??
            response['OpenWorkOrders']),
        waitingWorkOrders: parseNum(
            response['WaitingWorkOrders'] ??
            response['waitingWorkOrders']),
        inProgressWorkOrders: parseNum(
            response['InProgressWorkOrders'] ??
            response['inProgressWorkOrders']),
        pausedWorkOrders: parseNum(
            response['PausedWorkOrders'] ??
            response['pausedWorkOrders']),
        reviewPendingWorkOrders: parseNum(
            response['ReviewPendingWorkOrders'] ??
            response['reviewPendingWorkOrders']),
        rescheduledWorkOrders: parseNum(
            response['RescheduledWorkOrders'] ??
            response['rescheduledWorkOrders']),
        completedWorkOrders: parseNum(
            response['CompletedWorkOrders'] ??
            response['completedWorkOrders']),
        cancelledWorkOrders: parseNum(
            response['CancelledWorkOrders'] ??
            response['cancelledWorkOrders']),
        activeSchedules: parseNum(
            response['ActivePreventiveSchedules'] ??
            response['activeSchedules']),
        totalKardexLogs: parseNum(
            response['TotalKardexLogs'] ??
            response['totalKardexLogs']),
        openBreakdowns: parseNum(
            response['OpenBreakdowns'] ??
            response['openBreakdowns'] ??
            response['PendingBreakdowns']),
        unassignedBreakdowns: parseNum(
            response['UnassignedBreakdowns'] ??
            response['unassignedBreakdowns']),
        openProcessBreakdowns: parseNum(
            response['OpenProcessBreakdowns'] ??
            response['openProcessBreakdowns']),
        openGeneralBreakdowns: parseNum(
            response['OpenGeneralBreakdowns'] ??
            response['openGeneralBreakdowns']),
        urgentSchedules: parseNum(
            response['UrgentPreventiveSchedules'] ??
            response['urgentSchedules']),
        overdueSchedules: parseNum(
            response['OverduePreventiveSchedules'] ??
            response['overdueSchedules']),
        pmComplianceRate: parseDouble(
            response['PmComplianceRate'] ??
            response['pmComplianceRate']),
        totalBreakdownsInPeriod: parseNum(
            response['TotalBreakdownsInPeriod'] ??
            response['totalBreakdownsInPeriod']),
        resolvedBreakdownsInPeriod: parseNum(
            response['ResolvedBreakdownsInPeriod'] ??
            response['resolvedBreakdownsInPeriod']),
        globalOpenBreakdowns: parseNum(
            response['GlobalOpenBreakdowns'] ??
            response['globalOpenBreakdowns']),
        globalOpenWorkOrders: parseNum(
            response['GlobalOpenWorkOrders'] ??
            response['globalOpenWorkOrders']),
        globalCompletedWorkOrders: parseNum(
            response['GlobalCompletedWorkOrders'] ??
            response['globalCompletedWorkOrders']),
        periodPmTotal: parseNum(
            response['PeriodPmTotal'] ??
            response['periodPmTotal']),
        periodPmCompleted: parseNum(
            response['PeriodPmCompleted'] ??
            response['periodPmCompleted']),
        externalWorkOrdersInPeriod: parseNum(
            response['ExternalWorkOrdersInPeriod'] ??
            response['externalWorkOrdersInPeriod']),
        externalCompletedInPeriod: parseNum(
            response['ExternalCompletedInPeriod'] ??
            response['externalCompletedInPeriod']),
        externalRealHoursInPeriod: (response['ExternalRealHoursInPeriod'] ??
                response['externalRealHoursInPeriod'] as num?)
            ?.toDouble() ??
            double.tryParse((response['ExternalRealHoursInPeriod'] ??
                    response['externalRealHoursInPeriod'])
                ?.toString() ??
                '0') ??
            0.0,
        internalWorkOrdersInPeriod: parseNum(
            response['InternalWorkOrdersInPeriod'] ??
            response['internalWorkOrdersInPeriod']),
        internalCompletedInPeriod: parseNum(
            response['InternalCompletedInPeriod'] ??
            response['internalCompletedInPeriod']),
      );
    }

    return const DashboardStats(
      totalAssets: 0,
      pendingWorkOrders: 0,
      inProgressWorkOrders: 0,
      completedWorkOrders: 0,
      activeSchedules: 0,
      totalKardexLogs: 0,
      openBreakdowns: 0,
      urgentSchedules: 0,
      overdueSchedules: 0,
      pmComplianceRate: 100.0,
    );
  }

  Future<List<CostCenterMaintenanceStats>> getMaintenanceByCostCenter({
    DateTime? startDate,
    DateTime? endDate,
    bool onlyWithMaintenance = false,
  }) async {
    final params = <String, String>{};
    if (startDate != null) params['startDate'] = startDate.toIso8601String();
    if (endDate != null) params['endDate'] = endDate.toIso8601String();
    if (onlyWithMaintenance) params['onlyWithMaintenance'] = 'true';

    final query = params.isNotEmpty
        ? '?${params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}'
        : '';

    final response = await _apiClient.get('${ApiEndpoints.maintenanceByCostCenter}$query');
    if (response is List) {
      return response
          .map((item) => CostCenterMaintenanceStatsModel.fromJson(
              Map<String, dynamic>.from(item as Map)))
          .toList();
    }
    return [];
  }

  Future<List<CostCenterMaintenanceDetail>> getMaintenanceByCostCenterDetails({
    String? costCenter,
    String? areaId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final params = <String, String>{};
    if (costCenter != null && costCenter.isNotEmpty) params['costCenter'] = costCenter;
    if (areaId != null && areaId.isNotEmpty) params['areaId'] = areaId;
    if (startDate != null) params['startDate'] = startDate.toIso8601String();
    if (endDate != null) params['endDate'] = endDate.toIso8601String();

    final query = params.isNotEmpty
        ? '?${params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}'
        : '';

    final response = await _apiClient.get('${ApiEndpoints.maintenanceByCostCenterDetails}$query');
    if (response is List) {
      return response
          .map((item) => CostCenterMaintenanceDetailModel.fromJson(
              Map<String, dynamic>.from(item as Map)))
          .toList();
    }
    return [];
  }

  Future<List<PersonnelProductivityStats>> getPersonnelProductivity({
    DateTime? startDate,
    DateTime? endDate,
    bool onlyActive = true,
    bool onlyMaintenance = false,
  }) async {
    final params = <String, String>{
      'onlyActive': onlyActive ? 'true' : 'false',
      if (onlyMaintenance) 'onlyMaintenance': 'true',
      if (startDate != null) 'startDate': startDate.toIso8601String(),
      if (endDate != null) 'endDate': endDate.toIso8601String(),
    };

    final response = await _apiClient.get(
      '${ApiEndpoints.dashboardPersonnelProductivity}${_buildQuery(params)}',
    );
    if (response is List) {
      int asInt(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0);
      double asDouble(dynamic v) => v is double ? v : (v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0);
      bool asBool(dynamic v, {bool fallback = false}) {
        if (v is bool) return v;
        if (v is num) return v != 0;
        if (v is String) return v == '1' || v.toLowerCase() == 'true';
        return fallback;
      }
      DateTime? asDate(dynamic v) => v == null ? null : (v is DateTime ? v : DateTime.tryParse(v.toString()));

      return response.whereType<Map>().map((raw) {
        final m = Map<String, dynamic>.from(raw);
        return PersonnelProductivityStats(
          employeeId: asInt(m['EmpleadoId'] ?? m['empleadoId']),
          fullName: (m['NombreCompleto'] ?? m['nombreCompleto'] ?? '').toString(),
          positionId: (m['PuestoId'] ?? m['puestoId']) != null ? asInt(m['PuestoId'] ?? m['puestoId']) : null,
          position: (m['Puesto'] ?? m['puesto'] ?? '').toString(),
          areaId: (m['AreaId'] ?? m['areaId'])?.toString(),
          areaName: (m['NombreArea'] ?? m['nombreArea'] ?? 'General').toString(),
          isMaintenance: asBool(m['EsMantenimiento'] ?? m['esMantenimiento']),
          isActive: asBool(m['Activo'] ?? m['activo'], fallback: true),
          hireDate: asDate(m['FechaIngreso'] ?? m['fechaIngreso']),
          tenureDays: asInt(m['DiasAntiguedad'] ?? m['diasAntiguedad']),
          totalOrders: asInt(m['TotalOrdenes'] ?? m['totalOrdenes']),
          completedOrders: asInt(m['OrdenesCompletadas'] ?? m['ordenesCompletadas']),
          inProgressOrPausedOrders: asInt(m['OrdenesEnProceso'] ?? m['ordenesEnProceso']),
          pendingOrders: asInt(m['OrdenesPendientes'] ?? m['ordenesPendientes']),
          preventiveOrders: asInt(m['OrdenesPreventivas'] ?? m['ordenesPreventivas']),
          correctiveOrders: asInt(m['OrdenesCorrectivas'] ?? m['ordenesCorrectivas']),
          totalRealHours: asDouble(m['HorasRealesTotales'] ?? m['horasRealesTotales']),
          totalEstimatedHours: asDouble(m['HorasEstimadasTotales'] ?? m['horasEstimadasTotales']),
          avgHoursPerOrder: asDouble(m['PromedioHorasPorOrden'] ?? m['promedioHorasPorOrden']),
          totalPausedMinutes: asInt(m['MinutosPausaTotales'] ?? m['minutosPausaTotales']),
          activeRunningMinutes: asInt(m['MinutosEnCursoActual'] ?? m['minutosEnCursoActual']),
          lastActivityAt: asDate(m['UltimaActividadEn'] ?? m['ultimaActividadEn']),
        );
      }).toList();
    }
    return [];
  }
}

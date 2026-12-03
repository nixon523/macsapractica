import '../../../work_orders/domain/entities/work_order.dart';

/// Filtro de tipo de mantenimiento para el Balance Operativo del Dashboard.
enum DashboardWorkOrderFilter {
  corrective('Solo Correctivas'),
  all('Todas (CM + PM)'),
  preventive('Solo Preventivas');

  const DashboardWorkOrderFilter(this.label);
  final String label;
}

/// Resumen de recurrencia de fallas y horas invertidas por equipo.
class AssetFailureSummary {
  const AssetFailureSummary({
    required this.assetId,
    required this.assetName,
    required this.areaId,
    required this.areaName,
    required this.isProcessEquipment,
    required this.breakdownCount,
    required this.openBreakdownsCount,
    required this.correctiveWorkOrdersCount,
    required this.totalWorkOrdersCount,
    required this.totalRealHours,
    required this.totalEstimatedHours,
    required this.totalPausedMinutes,
    this.lastIncidentDate,
    this.topFaultDescription,
    this.recentFaults = const [],
  });

  final String assetId;
  final String assetName;
  final String areaId;
  final String areaName;
  final bool isProcessEquipment;
  final int breakdownCount;
  final int openBreakdownsCount;
  final int correctiveWorkOrdersCount;
  final int totalWorkOrdersCount;
  final double totalRealHours;
  final double totalEstimatedHours;
  final int totalPausedMinutes;
  final DateTime? lastIncidentDate;
  final String? topFaultDescription;
  final List<String> recentFaults;

  int get totalIncidentsScore =>
      breakdownCount > 0 ? breakdownCount : correctiveWorkOrdersCount;
}

/// Agrupación de fallas/averías más recurrentes en el periodo seleccionado.
class RecurrentFaultSummary {
  const RecurrentFaultSummary({
    required this.faultLabel,
    required this.occurrences,
    required this.affectedAssetsCount,
    required this.assetIds,
    required this.assetNames,
    required this.processOccurrences,
    required this.totalRealHours,
    required this.avgRealHours,
    required this.openCount,
    this.lastReportedAt,
  });

  final String faultLabel;
  final int occurrences;
  final int affectedAssetsCount;
  final List<String> assetIds;
  final List<String> assetNames;
  final int processOccurrences;
  final double totalRealHours;
  final double avgRealHours;
  final int openCount;
  final DateTime? lastReportedAt;
}

/// Fila individual de tiempo real vs estimado para una Orden de Trabajo.
class WorkOrderTimeMetric {
  const WorkOrderTimeMetric({
    required this.workOrder,
    required this.isProcessEquipment,
    required this.pausedMinutes,
    this.realHours,
    this.estimatedHours,
    this.createdAt,
    this.startedAt,
    this.closedAt,
  });

  final WorkOrder workOrder;
  final bool isProcessEquipment;
  final double? realHours;
  final double? estimatedHours;
  final int pausedMinutes;
  final DateTime? createdAt;
  final DateTime? startedAt;
  final DateTime? closedAt;

  double? get varianceHours => (realHours != null && estimatedHours != null)
      ? realHours! - estimatedHours!
      : null;

  double? get variancePct =>
      (realHours != null && estimatedHours != null && estimatedHours! > 0)
          ? ((realHours! - estimatedHours!) / estimatedHours!) * 100.0
          : null;
}

/// Consolidado general de tiempos reales de ejecución de OTs en el periodo.
class WorkOrderTimeOverview {
  const WorkOrderTimeOverview({
    required this.totalOrders,
    required this.closedOrders,
    required this.openOrders,
    required this.ordersWithRealHours,
    required this.totalRealHours,
    required this.totalEstimatedHours,
    required this.avgRealHoursPerMeasuredOrder,
    required this.totalPausedMinutes,
    required this.avgPausedMinutes,
    required this.items,
    this.overallVariancePct,
  });

  final int totalOrders;
  final int closedOrders;
  final int openOrders;
  final int ordersWithRealHours;
  final double totalRealHours;
  final double totalEstimatedHours;
  final double avgRealHoursPerMeasuredOrder;
  final double? overallVariancePct;
  final int totalPausedMinutes;
  final double avgPausedMinutes;
  final List<WorkOrderTimeMetric> items;
}

/// Métricas normalizadas de productividad y tiempos por colaborador interno.
class PersonnelProductivityStats {
  const PersonnelProductivityStats({
    required this.employeeId,
    required this.fullName,
    this.positionId,
    required this.position,
    this.areaId,
    required this.areaName,
    required this.isMaintenance,
    required this.isActive,
    this.hireDate,
    this.tenureDays = 0,
    this.totalOrders = 0,
    this.completedOrders = 0,
    this.inProgressOrPausedOrders = 0,
    this.pendingOrders = 0,
    this.preventiveOrders = 0,
    this.correctiveOrders = 0,
    this.totalRealHours = 0.0,
    this.totalEstimatedHours = 0.0,
    this.avgHoursPerOrder = 0.0,
    this.totalPausedMinutes = 0,
    this.activeRunningMinutes = 0,
    this.lastActivityAt,
  });

  final int employeeId;
  final String fullName;
  final int? positionId;
  final String position;
  final String? areaId;
  final String areaName;
  final bool isMaintenance;
  final bool isActive;
  final DateTime? hireDate;
  final int tenureDays;
  final int totalOrders;
  final int completedOrders;
  final int inProgressOrPausedOrders;
  final int pendingOrders;
  final int preventiveOrders;
  final int correctiveOrders;
  final double totalRealHours;
  final double totalEstimatedHours;
  final double avgHoursPerOrder;
  final int totalPausedMinutes;
  final int activeRunningMinutes;
  final DateTime? lastActivityAt;

  /// Antigüedad legible en la planta/empresa según fecha de ingreso o alta.
  String get formattedTenure {
    if (tenureDays <= 0) return 'Hoy';
    if (tenureDays < 30) return '$tenureDays d';
    if (tenureDays < 365) {
      final months = tenureDays ~/ 30;
      return '$months mes${months == 1 ? '' : 'es'}';
    }
    final years = tenureDays ~/ 365;
    final remMonths = (tenureDays % 365) ~/ 30;
    if (remMonths == 0) return '$years año${years == 1 ? '' : 's'}';
    return '$years a $remMonths m';
  }

  /// Tiempo neto en curso actual formateado (ej. `2h 15m`) cuando tiene una OT activa.
  String get formattedRunningTime {
    if (activeRunningMinutes <= 0) return '—';
    final h = activeRunningMinutes ~/ 60;
    final m = activeRunningMinutes % 60;
    if (h == 0) return '${m}m';
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  double? get variancePct => totalEstimatedHours > 0
      ? ((totalRealHours - totalEstimatedHours) / totalEstimatedHours) * 100.0
      : null;
}

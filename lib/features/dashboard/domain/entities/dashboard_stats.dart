class DashboardStats {
  const DashboardStats({
    required this.totalAssets,
    required this.pendingWorkOrders,
    required this.inProgressWorkOrders,
    required this.completedWorkOrders,
    required this.activeSchedules,
    required this.totalKardexLogs,
    this.openBreakdowns = 0,
    this.urgentSchedules = 0,
    this.overdueSchedules = 0,
    this.pmComplianceRate = 100.0,
    this.activeAssets = 0,
    this.parentInactiveAssets = 0,
    this.parentTransferredAssets = 0,
    this.processParentActiveAssets = 0,
    this.processParentTotalAssets = 0,
    this.generalParentActiveAssets = 0,
    this.generalParentTotalAssets = 0,
    this.unassignedBreakdowns = 0,
    this.openProcessBreakdowns = 0,
    this.openGeneralBreakdowns = 0,
    this.waitingWorkOrders = 0,
    this.pausedWorkOrders = 0,
    this.reviewPendingWorkOrders = 0,
    this.rescheduledWorkOrders = 0,
    this.cancelledWorkOrders = 0,
    this.totalBreakdownsInPeriod = 0,
    this.resolvedBreakdownsInPeriod = 0,
    this.globalOpenBreakdowns = 0,
    this.globalOpenWorkOrders = 0,
    this.globalCompletedWorkOrders = 0,
    this.periodPmTotal = 0,
    this.periodPmCompleted = 0,
    this.externalWorkOrdersInPeriod = 0,
    this.externalCompletedInPeriod = 0,
    this.externalRealHoursInPeriod = 0.0,
    this.internalWorkOrdersInPeriod = 0,
    this.internalCompletedInPeriod = 0,
  });

  /// Total de activos a nivel padre vigentes en planta (activos + inactivos, excl. traspasados/eliminados).
  final int totalAssets;

  /// Activos a nivel padre actualmente activos / operativos.
  final int activeAssets;

  /// Activos padre temporalmente inactivos / fuera de servicio.
  final int parentInactiveAssets;

  /// Activos padre históricos traspasados.
  final int parentTransferredAssets;

  /// Equipos padre que afectan directamente producción (EsEquipoProceso = 1).
  final int processParentActiveAssets;
  final int processParentTotalAssets;

  /// Equipos padre generales / auxiliares (EsEquipoProceso = 0).
  final int generalParentActiveAssets;
  final int generalParentTotalAssets;

  /// Total de OTs abiertas en todos los estados activos (pending, inProgress, paused, reviewPending, rescheduled).
  final int pendingWorkOrders;
  final int waitingWorkOrders;
  final int inProgressWorkOrders;
  final int pausedWorkOrders;
  final int reviewPendingWorkOrders;
  final int rescheduledWorkOrders;
  final int completedWorkOrders;
  final int cancelledWorkOrders;

  final int activeSchedules;
  final int totalKardexLogs;

  /// Averías abiertas (reported + inWorkOrder) e impacto por criticidad productiva.
  final int openBreakdowns;
  final int unassignedBreakdowns;
  final int openProcessBreakdowns;
  final int openGeneralBreakdowns;

  /// Totales específicos del periodo vs backlog global vigente.
  final int totalBreakdownsInPeriod;
  final int resolvedBreakdownsInPeriod;
  final int globalOpenBreakdowns;
  final int globalOpenWorkOrders;
  final int globalCompletedWorkOrders;
  final int periodPmTotal;
  final int periodPmCompleted;

  /// Distinción Interno vs Personal Externo (Contratistas) en el periodo.
  final int externalWorkOrdersInPeriod;
  final int externalCompletedInPeriod;
  final double externalRealHoursInPeriod;
  final int internalWorkOrdersInPeriod;
  final int internalCompletedInPeriod;

  final int urgentSchedules;
  final int overdueSchedules;
  final double pmComplianceRate;

  /// Operatividad real de activos padre (% activos vs total padre).
  double get parentOperativityPct =>
      totalAssets > 0 ? (activeAssets / totalAssets) * 100.0 : 100.0;

  /// Operatividad específica de equipos críticos de proceso (%).
  double get processOperativityPct => processParentTotalAssets > 0
      ? (processParentActiveAssets / processParentTotalAssets) * 100.0
      : 100.0;

  bool get hasAssetBreakdownData =>
      activeAssets > 0 ||
      parentInactiveAssets > 0 ||
      processParentTotalAssets > 0 ||
      generalParentTotalAssets > 0;
}

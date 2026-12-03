enum WorkOrderStatus {
  pending,
  inProgress,
  paused,
  reviewPending,
  completed,
  cancelled,
  unfulfilled,
  rescheduled,
}

enum WorkOrderPriority { low, medium, high }

/// Material, Refacción, Equipo o Herramienta registrada en la Orden de Trabajo.
class WorkOrderMaterial {
  const WorkOrderMaterial({
    required this.description,
    required this.quantity,
    this.unit = 'pz',
  });

  final String description;
  final double quantity;
  final String unit;

  Map<String, dynamic> toMap() => {
        'description': description,
        'quantity': quantity,
        'unit': unit,
      };

  factory WorkOrderMaterial.fromMap(Map<String, dynamic> map) {
    return WorkOrderMaterial(
      description: (map['description'] ??
              map['Description'] ??
              map['name'] ??
              map['Nombre'] ??
              map['Descripcion'] ??
              '')
          .toString(),
      quantity: (map['quantity'] ??
              map['Quantity'] ??
              map['Cantidad'] as num?)
          ?.toDouble() ??
          double.tryParse((map['quantity'] ??
                  map['Quantity'] ??
                  map['Cantidad'])
              ?.toString() ??
              '1') ??
          1.0,
      unit: (map['unit'] ??
              map['Unit'] ??
              map['Unidad'] ??
              'pz')
          .toString(),
    );
  }
}

/// Entidad que representa la Orden de Trabajo de Mantenimiento (Formato REG.GMC-MTN-001).
class WorkOrder {
  const WorkOrder({
    required this.id,
    required this.assetId,
    required this.assetName,
    required this.description,
    required this.status,
    this.correlativeNumber,
    this.areaId,
    this.areaName,
    this.requestedWorkTypes = const [],
    this.priority = WorkOrderPriority.medium,
    this.assignedTo,
    this.assignedStaffCount,
    this.estimatedHours,
    this.actualHours,
    this.materials = const [],
    this.workDoneDescription,
    this.isCompleted,
    this.unfulfillmentReason,
    this.reprogramDate,
    this.accHaccpResponsible,
    this.maintenanceResponsible,
    this.areaHeadResponsible,
    this.maintenanceHeadResponsible,
    this.scheduledDate,
    this.reportId,
    this.preventiveScheduleId,
    this.breakdownImageData,
    this.createdByUserId,
    this.createdByUserName,
    this.createdAt,
    this.fechaInicioReal,
    this.fechaFinReal,
    this.minutosPausaAcumulados = 0,
    this.fechaUltimaPausa,
    this.motivoPausa,
    this.aprobadoPorUsuarioId,
    this.aprobadoPorNombreUsuario,
    this.aprobadoEn,
    this.aprobadoCalidadPorUsuarioId,
    this.aprobadoCalidadPorNombreUsuario,
    this.aprobadoCalidadEn,
    this.esPersonalExterno = false,
    this.assignedEmployeeIds = const [],
  });

  final String id;
  final String? correlativeNumber;
  final String assetId;
  final String assetName;
  final String? areaId;
  final String? areaName;
  final String description;
  final WorkOrderStatus status;
  final WorkOrderPriority priority;

  /// Tipos de trabajo solicitados (ej. 'electric', 'mechanical', 'urgency', 'refrigeration', 'plumbing', 'preventive', 'corrective', 'scheduled')
  final List<String> requestedWorkTypes;

  final String? assignedTo;
  final int? assignedStaffCount;
  final double? estimatedHours;
  final double? actualHours;

  /// Material, Equipo, Herramienta y/o Refacciones a utilizar
  final List<WorkOrderMaterial> materials;

  /// Descripción detallada del trabajo realizado y observaciones
  final String? workDoneDescription;

  /// Cumplimiento y/o reprogramación
  final bool? isCompleted;
  final String? unfulfillmentReason;
  final DateTime? reprogramDate;

  /// Responsables de firma
  final String? accHaccpResponsible;
  final String? maintenanceResponsible;
  final String? areaHeadResponsible;
  final String? maintenanceHeadResponsible;

  final DateTime? scheduledDate;

  /// Reporte de avería que dio origen a esta OT (si existe)
  final String? reportId;

  /// Plan preventivo que dio origen a esta OT (si existe)
  final String? preventiveScheduleId;

  /// Fotografía de la avería capturada por el reportador original (si aplica)
  final String? breakdownImageData;

  final String? createdByUserId;
  final String? createdByUserName;
  final DateTime? createdAt;

  final DateTime? fechaInicioReal;
  final DateTime? fechaFinReal;
  final int minutosPausaAcumulados;
  final DateTime? fechaUltimaPausa;
  final String? motivoPausa;
  final int? aprobadoPorUsuarioId;
  final String? aprobadoPorNombreUsuario;
  final DateTime? aprobadoEn;
  final int? aprobadoCalidadPorUsuarioId;
  final String? aprobadoCalidadPorNombreUsuario;
  final DateTime? aprobadoCalidadEn;

  /// Indica si el mantenimiento fue ejecutado por contratistas / personal externo.
  final bool esPersonalExterno;

  /// IDs normalizados (`dbo.Empleado.EmpleadoId`) del personal interno asignado.
  final List<int> assignedEmployeeIds;

  String get executionModeLabel =>
      esPersonalExterno ? 'Personal Externo (Contratista)' : 'Personal Interno';

  bool get hasMaintenanceApproval =>
      aprobadoEn != null ||
      (aprobadoPorNombreUsuario != null &&
          aprobadoPorNombreUsuario!.trim().isNotEmpty);

  bool get hasQualityApproval =>
      aprobadoCalidadEn != null ||
      (aprobadoCalidadPorNombreUsuario != null &&
          aprobadoCalidadPorNombreUsuario!.trim().isNotEmpty);

  int get approvalCount =>
      (hasMaintenanceApproval ? 1 : 0) + (hasQualityApproval ? 1 : 0);

  bool get hasCompleteDoubleApproval =>
      hasMaintenanceApproval && hasQualityApproval;

  String get detailedStatusLabel {
    if (status != WorkOrderStatus.reviewPending) return statusLabel;
    if (hasMaintenanceApproval && !hasQualityApproval) {
      return 'Por Validar (1/2 · Falta Calidad)';
    }
    if (!hasMaintenanceApproval && hasQualityApproval) {
      return 'Por Validar (1/2 · Falta Mtto)';
    }
    return 'Por Validar (0/2)';
  }

  bool get isOpen =>
      status == WorkOrderStatus.pending ||
      status == WorkOrderStatus.inProgress ||
      status == WorkOrderStatus.paused ||
      status == WorkOrderStatus.reviewPending;

  /// Incluye órdenes activas y reprogramadas (toda OT pendiente de cierre o cancelación).
  bool get isOpenWithRescheduled =>
      isOpen || status == WorkOrderStatus.rescheduled;

  /// Fecha efectiva de cierre/aprobación para atribución mensual.
  /// Prioriza la última firma de aprobación (Mtto/Calidad), luego fin real
  /// y finalmente creación/programación para trazabilidad histórica.
  DateTime? get effectiveClosureDate {
    if (aprobadoEn != null && aprobadoCalidadEn != null) {
      return aprobadoEn!.isAfter(aprobadoCalidadEn!)
          ? aprobadoEn
          : aprobadoCalidadEn;
    }
    return aprobadoCalidadEn ??
        aprobadoEn ??
        fechaFinReal ??
        createdAt ??
        scheduledDate;
  }

  bool get isPreventive =>
      preventiveScheduleId != null ||
      requestedWorkTypes.contains('preventive');

  bool get isCorrective =>
      reportId != null ||
      requestedWorkTypes.contains('corrective');

  String get displayCorrelative => correlativeNumber ?? id;

  String get statusLabel => switch (status) {
        WorkOrderStatus.pending => 'Pendiente',
        WorkOrderStatus.inProgress => 'En Progreso',
        WorkOrderStatus.paused => 'Pausada',
        WorkOrderStatus.reviewPending => 'Por Validar',
        WorkOrderStatus.completed => 'Completada',
        WorkOrderStatus.cancelled => 'Cancelada',
        WorkOrderStatus.unfulfilled => 'No Cumplida',
        WorkOrderStatus.rescheduled => 'Reprogramada',
      };

  String get priorityLabel => switch (priority) {
        WorkOrderPriority.low => 'Baja',
        WorkOrderPriority.medium => 'Media',
        WorkOrderPriority.high => 'Alta',
      };

  WorkOrder copyWith({
    String? id,
    String? correlativeNumber,
    String? assetId,
    String? assetName,
    String? areaId,
    String? areaName,
    String? description,
    WorkOrderStatus? status,
    WorkOrderPriority? priority,
    List<String>? requestedWorkTypes,
    String? assignedTo,
    int? assignedStaffCount,
    double? estimatedHours,
    double? actualHours,
    List<WorkOrderMaterial>? materials,
    String? workDoneDescription,
    bool? isCompleted,
    String? unfulfillmentReason,
    DateTime? reprogramDate,
    String? accHaccpResponsible,
    String? maintenanceResponsible,
    String? areaHeadResponsible,
    String? maintenanceHeadResponsible,
    DateTime? scheduledDate,
    String? reportId,
    String? preventiveScheduleId,
    String? breakdownImageData,
    String? createdByUserId,
    String? createdByUserName,
    DateTime? createdAt,
    DateTime? fechaInicioReal,
    DateTime? fechaFinReal,
    int? minutosPausaAcumulados,
    DateTime? fechaUltimaPausa,
    String? motivoPausa,
    int? aprobadoPorUsuarioId,
    String? aprobadoPorNombreUsuario,
    DateTime? aprobadoEn,
    int? aprobadoCalidadPorUsuarioId,
    String? aprobadoCalidadPorNombreUsuario,
    DateTime? aprobadoCalidadEn,
    bool? esPersonalExterno,
    List<int>? assignedEmployeeIds,
  }) {
    return WorkOrder(
      id: id ?? this.id,
      correlativeNumber: correlativeNumber ?? this.correlativeNumber,
      assetId: assetId ?? this.assetId,
      assetName: assetName ?? this.assetName,
      areaId: areaId ?? this.areaId,
      areaName: areaName ?? this.areaName,
      description: description ?? this.description,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      requestedWorkTypes: requestedWorkTypes ?? this.requestedWorkTypes,
      assignedTo: assignedTo ?? this.assignedTo,
      assignedStaffCount: assignedStaffCount ?? this.assignedStaffCount,
      estimatedHours: estimatedHours ?? this.estimatedHours,
      actualHours: actualHours ?? this.actualHours,
      materials: materials ?? this.materials,
      workDoneDescription: workDoneDescription ?? this.workDoneDescription,
      isCompleted: isCompleted ?? this.isCompleted,
      unfulfillmentReason: unfulfillmentReason ?? this.unfulfillmentReason,
      reprogramDate: reprogramDate ?? this.reprogramDate,
      accHaccpResponsible: accHaccpResponsible ?? this.accHaccpResponsible,
      maintenanceResponsible:
          maintenanceResponsible ?? this.maintenanceResponsible,
      areaHeadResponsible: areaHeadResponsible ?? this.areaHeadResponsible,
      maintenanceHeadResponsible:
          maintenanceHeadResponsible ?? this.maintenanceHeadResponsible,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      reportId: reportId ?? this.reportId,
      preventiveScheduleId: preventiveScheduleId ?? this.preventiveScheduleId,
      breakdownImageData: breakdownImageData ?? this.breakdownImageData,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByUserName: createdByUserName ?? this.createdByUserName,
      createdAt: createdAt ?? this.createdAt,
      fechaInicioReal: fechaInicioReal ?? this.fechaInicioReal,
      fechaFinReal: fechaFinReal ?? this.fechaFinReal,
      minutosPausaAcumulados:
          minutosPausaAcumulados ?? this.minutosPausaAcumulados,
      fechaUltimaPausa: fechaUltimaPausa ?? this.fechaUltimaPausa,
      motivoPausa: motivoPausa ?? this.motivoPausa,
      aprobadoPorUsuarioId: aprobadoPorUsuarioId ?? this.aprobadoPorUsuarioId,
      aprobadoPorNombreUsuario:
          aprobadoPorNombreUsuario ?? this.aprobadoPorNombreUsuario,
      aprobadoEn: aprobadoEn ?? this.aprobadoEn,
      aprobadoCalidadPorUsuarioId:
          aprobadoCalidadPorUsuarioId ?? this.aprobadoCalidadPorUsuarioId,
      aprobadoCalidadPorNombreUsuario:
          aprobadoCalidadPorNombreUsuario ?? this.aprobadoCalidadPorNombreUsuario,
      aprobadoCalidadEn: aprobadoCalidadEn ?? this.aprobadoCalidadEn,
      esPersonalExterno: esPersonalExterno ?? this.esPersonalExterno,
      assignedEmployeeIds: assignedEmployeeIds ?? this.assignedEmployeeIds,
    );
  }
}

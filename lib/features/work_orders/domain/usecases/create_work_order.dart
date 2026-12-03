import '../../../../core/usecases/usecase.dart';
import '../entities/work_order.dart';
import '../repositories/work_order_repository.dart';

class CreateWorkOrderParams {
  const CreateWorkOrderParams({
    required this.assetId,
    required this.assetName,
    this.areaId,
    this.areaName,
    required this.description,
    this.priority = WorkOrderPriority.medium,
    this.requestedWorkTypes = const [],
    this.assignedTo,
    this.assignedStaffCount,
    this.esPersonalExterno = false,
    this.assignedEmployeeIds = const [],
    this.estimatedHours,
    this.materials = const [],
    this.scheduledDate,
    this.reportId,
    this.preventiveScheduleId,
    this.breakdownImageData,
    required this.createdByUserId,
    required this.createdByUserName,
  });

  final String assetId;
  final String assetName;
  final String? areaId;
  final String? areaName;
  final String description;
  final WorkOrderPriority priority;
  final List<String> requestedWorkTypes;
  final String? assignedTo;
  final int? assignedStaffCount;
  final bool esPersonalExterno;
  final List<int> assignedEmployeeIds;
  final double? estimatedHours;
  final List<WorkOrderMaterial> materials;
  final DateTime? scheduledDate;
  final String? reportId;
  final String? preventiveScheduleId;
  final String? breakdownImageData;
  final String createdByUserId;
  final String createdByUserName;
}

class CreateWorkOrderUseCase implements UseCase<WorkOrder, CreateWorkOrderParams> {
  const CreateWorkOrderUseCase(this._repository);

  final WorkOrderRepository _repository;

  @override
  Future<WorkOrder> call(CreateWorkOrderParams params) {
    return _repository.createWorkOrder(
      assetId: params.assetId,
      assetName: params.assetName,
      areaId: params.areaId,
      areaName: params.areaName,
      description: params.description,
      priority: params.priority,
      requestedWorkTypes: params.requestedWorkTypes,
      assignedTo: params.assignedTo,
      assignedStaffCount: params.assignedStaffCount,
      esPersonalExterno: params.esPersonalExterno,
      assignedEmployeeIds: params.assignedEmployeeIds,
      estimatedHours: params.estimatedHours,
      materials: params.materials,
      scheduledDate: params.scheduledDate,
      reportId: params.reportId,
      preventiveScheduleId: params.preventiveScheduleId,
      breakdownImageData: params.breakdownImageData,
      createdByUserId: params.createdByUserId,
      createdByUserName: params.createdByUserName,
    );
  }
}

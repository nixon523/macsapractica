import '../../../../core/usecases/usecase.dart';
import '../entities/breakdown_report.dart';
import '../repositories/breakdown_report_repository.dart';

class UpdateAndResubmitBreakdownParams {
  const UpdateAndResubmitBreakdownParams({
    required this.reportId,
    required this.assetId,
    required this.assetName,
    required this.areaId,
    required this.description,
    required this.severity,
    this.imageData,
    this.clearImage = false,
  });

  final String reportId;
  final String assetId;
  final String assetName;
  final String areaId;
  final String description;
  final BreakdownSeverity severity;
  final String? imageData;
  final bool clearImage;
}

/// Actualiza y reenvía un reporte de avería devuelto por mantenimiento.
class UpdateAndResubmitBreakdownReportUseCase
    implements UseCase<void, UpdateAndResubmitBreakdownParams> {
  const UpdateAndResubmitBreakdownReportUseCase(this._repository);

  final BreakdownReportRepository _repository;

  @override
  Future<void> call(UpdateAndResubmitBreakdownParams params) {
    final trimmedDesc = params.description.trim();
    if (trimmedDesc.isEmpty) {
      throw ArgumentError('La descripción de la avería es obligatoria.');
    }
    return _repository.updateAndResubmitReport(
      reportId: params.reportId,
      assetId: params.assetId,
      assetName: params.assetName,
      areaId: params.areaId,
      description: trimmedDesc,
      severity: params.severity,
      imageData: params.imageData,
      clearImage: params.clearImage,
    );
  }
}

import '../../../../core/usecases/usecase.dart';
import '../repositories/breakdown_report_repository.dart';

class ReturnBreakdownParams {
  const ReturnBreakdownParams({
    required this.reportId,
    required this.reason,
    required this.returnedByUserId,
    required this.returnedByUserName,
  });

  final String reportId;
  final String reason;
  final String returnedByUserId;
  final String returnedByUserName;
}

/// Devuelve un reporte de avería pendiente al reportador para edición.
class ReturnBreakdownReportUseCase
    implements UseCase<void, ReturnBreakdownParams> {
  const ReturnBreakdownReportUseCase(this._repository);

  final BreakdownReportRepository _repository;

  @override
  Future<void> call(ReturnBreakdownParams params) {
    final trimmed = params.reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError(
        'La observación para devolver el reporte es obligatoria.',
      );
    }
    return _repository.returnReport(
      reportId: params.reportId,
      reason: trimmed,
      returnedByUserId: params.returnedByUserId,
      returnedByUserName: params.returnedByUserName,
    );
  }
}

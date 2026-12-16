import '../entities/user_session_overview.dart';
import '../repositories/auth_repository.dart';

class GetSessionControlOverviewUseCase {
  const GetSessionControlOverviewUseCase(this._repository);

  final AuthRepository _repository;

  Future<SessionControlOverview> call({
    DateTime? startDate,
    DateTime? endDate,
    int limit = 250,
  }) {
    return _repository.getSessionControlOverview(
      startDate: startDate,
      endDate: endDate,
      limit: limit,
    );
  }
}

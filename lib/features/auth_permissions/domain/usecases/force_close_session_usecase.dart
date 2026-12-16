import '../repositories/auth_repository.dart';

class ForceCloseSessionUseCase {
  const ForceCloseSessionUseCase(this._repository);

  final AuthRepository _repository;

  Future<bool> call(int sessionId) {
    return _repository.forceCloseSession(sessionId);
  }
}

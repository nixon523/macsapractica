import '../../domain/entities/app_user.dart';
import '../../domain/entities/user_role.dart';
import '../../domain/entities/user_session_overview.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_datasource.dart';

/// Implementación del repositorio de autenticación contra la API REST (SQL Server).
class AuthRepositoryImpl implements AuthRepository {
  const AuthRepositoryImpl(this._remoteDataSource);

  final AuthRemoteDataSource _remoteDataSource;

  @override
  Future<AppUser?> login({
    required String username,
    required String password,
  }) {
    return _remoteDataSource.login(username: username, password: password);
  }

  @override
  Future<AppUser?> getUserById(String userId) {
    return _remoteDataSource.getUserById(userId);
  }

  @override
  Future<List<AppUser>> getAllUsers() {
    return _remoteDataSource.getAllUsers();
  }

  @override
  Future<AppUser> createUser({
    required String username,
    required String displayName,
    required String password,
    required UserRole role,
    Set<String> permissions = const {},
    bool hasCustomPermissions = false,
    bool mustChangePassword = true,
    int? employeeId,
  }) {
    return _remoteDataSource.createUser(
      username: username,
      displayName: displayName,
      password: password,
      role: role,
      permissions: permissions,
      hasCustomPermissions: hasCustomPermissions,
      mustChangePassword: mustChangePassword,
      employeeId: employeeId,
    );
  }

  @override
  Future<void> updateUser({
    required String userId,
    String? username,
    String? displayName,
    UserRole? role,
    String? newPassword,
    Set<String>? permissions,
    bool? hasCustomPermissions,
    int? employeeId,
  }) {
    return _remoteDataSource.updateUser(
      userId: userId,
      username: username,
      displayName: displayName,
      role: role,
      newPassword: newPassword,
      permissions: permissions,
      hasCustomPermissions: hasCustomPermissions,
      employeeId: employeeId,
    );
  }

  @override
  Future<void> toggleUserDisabled({
    required String userId,
    required bool disabled,
  }) {
    return _remoteDataSource.toggleUserDisabled(
      userId: userId,
      disabled: disabled,
    );
  }

  @override
  Future<void> changePassword({
    required String userId,
    required String newPassword,
  }) {
    return _remoteDataSource.changePassword(
      userId: userId,
      newPassword: newPassword,
    );
  }

  @override
  Future<void> resetPasswordTemporary({
    required String userId,
    required String temporaryPassword,
  }) {
    return _remoteDataSource.resetPasswordTemporary(
      userId: userId,
      temporaryPassword: temporaryPassword,
    );
  }

  @override
  Future<void> requestPasswordReset({
    required String username,
    String? details,
  }) {
    return _remoteDataSource.requestPasswordReset(
      username: username,
      details: details,
    );
  }

  @override
  Future<SessionControlOverview> getSessionControlOverview({
    DateTime? startDate,
    DateTime? endDate,
    int limit = 250,
  }) {
    return _remoteDataSource.getSessionControlOverview(
      startDate: startDate,
      endDate: endDate,
      limit: limit,
    );
  }

  @override
  Future<bool> forceCloseSession(int sessionId) {
    return _remoteDataSource.forceCloseSession(sessionId);
  }
}

import 'user_role.dart';

class AppUser {
  const AppUser({
    required this.userId,
    required this.username,
    this.displayName,
    this.role = UserRole.lector,
    this.permissions = const {},
    this.hasCustomPermissions = false,
    this.disabled = false,
    this.mustChangePassword = false,
    this.passwordResetRequested = false,
    this.employeeId,
    this.employeePosition,
    this.employeeAreaName,
  });

  final String userId;
  final String username;
  final String? displayName;
  final UserRole role;
  final Set<String> permissions;
  final bool hasCustomPermissions;
  final bool disabled;
  final bool mustChangePassword;
  final bool passwordResetRequested;
  final int? employeeId;
  final String? employeePosition;
  final String? employeeAreaName;

  bool get isAdmin => role == UserRole.admin;

  /// El Gestor del Sistema (admin) tiene acceso total por el propio rol.
  /// Para otros roles:
  /// - Aplica las restricciones de aprobación por rol (`AppPermissions.isAllowedForRole`).
  /// - Si `hasCustomPermissions` es true, evalúa únicamente `permissions` (permite quitar permisos del rol).
  /// - De lo contrario, combina los permisos del rol con extras explícitos.
  bool hasPermission(String permission) {
    if (role == UserRole.admin) return true;
    if (!AppPermissions.isAllowedForRole(role, permission)) return false;
    if (hasCustomPermissions) {
      return permissions.contains(permission);
    }
    return role.defaultPermissions.contains(permission) ||
        permissions.contains(permission);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppUser &&
          runtimeType == other.runtimeType &&
          userId == other.userId &&
          username == other.username &&
          displayName == other.displayName &&
          role == other.role &&
          hasCustomPermissions == other.hasCustomPermissions &&
          disabled == other.disabled &&
          mustChangePassword == other.mustChangePassword &&
          passwordResetRequested == other.passwordResetRequested &&
          permissions.length == other.permissions.length &&
          permissions.containsAll(other.permissions);

  @override
  int get hashCode => Object.hash(
        userId,
        username,
        displayName,
        role,
        hasCustomPermissions,
        disabled,
        mustChangePassword,
        passwordResetRequested,
        permissions,
      );
}

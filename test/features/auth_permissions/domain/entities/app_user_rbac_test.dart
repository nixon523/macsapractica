import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/features/auth_permissions/data/models/app_user_model.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/app_user.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/user_role.dart';

void main() {
  group('RBAC Granular y Permisos Personalizados', () {
    test('permite quitar permisos por defecto cuando hasCustomPermissions es true', () {
      final jefeSinCrear = AppUser(
        userId: '2',
        username: 'JEFEMTTO',
        role: UserRole.jefe,
        hasCustomPermissions: true,
        permissions: {
          AppPermissions.workOrderView,
          AppPermissions.workOrderApprove,
        },
      );

      expect(jefeSinCrear.hasPermission(AppPermissions.workOrderApprove), isTrue);
      expect(jefeSinCrear.hasPermission(AppPermissions.workOrderView), isTrue);
      expect(jefeSinCrear.hasPermission(AppPermissions.workOrderCreate), isFalse);
      expect(jefeSinCrear.hasPermission(AppPermissions.areaManage), isFalse);
    });

    test('restringe aprobaciones de mantenimiento y bajas solo a jefe, lector (gerente) y admin', () {
      for (final role in [
        UserRole.calidad,
        UserRole.jefeArea,
        UserRole.tecnico,
        UserRole.reportador,
      ]) {
        final user = AppUser(
          userId: '10',
          username: 'TEST_${role.code}',
          role: role,
          hasCustomPermissions: true,
          permissions: {
            AppPermissions.workOrderApprove,
            AppPermissions.assetDeleteApprove,
          },
        );
        expect(user.hasPermission(AppPermissions.workOrderApprove), isFalse);
        expect(user.hasPermission(AppPermissions.assetDeleteApprove), isFalse);
        expect(AppPermissions.isAllowedForRole(role, AppPermissions.workOrderApprove), isFalse);
        expect(AppPermissions.isAllowedForRole(role, AppPermissions.assetDeleteApprove), isFalse);
      }

      // Lector (Gerente) no las trae por defecto, pero puede recibirlas opcionalmente
      const gerenteDefault = AppUser(
        userId: '20',
        username: 'GERENTE1',
        role: UserRole.lector,
      );
      expect(gerenteDefault.hasPermission(AppPermissions.workOrderApprove), isFalse);
      expect(gerenteDefault.hasPermission(AppPermissions.assetDeleteApprove), isFalse);

      final gerenteConAprobacion = AppUser(
        userId: '21',
        username: 'GERENTE2',
        role: UserRole.lector,
        hasCustomPermissions: true,
        permissions: {
          ...UserRole.lector.defaultPermissions,
          AppPermissions.workOrderApprove,
          AppPermissions.assetDeleteApprove,
        },
      );
      expect(gerenteConAprobacion.hasPermission(AppPermissions.workOrderApprove), isTrue);
      expect(gerenteConAprobacion.hasPermission(AppPermissions.assetDeleteApprove), isTrue);
    });

    test('jefe no incluye aprobación de calidad por defecto y admin conserva acceso total', () {
      expect(
        UserRole.jefe.defaultPermissions.contains(AppPermissions.workOrderApproveQuality),
        isFalse,
      );

      const admin = AppUser(
        userId: '1',
        username: 'ADMIN',
        role: UserRole.admin,
        hasCustomPermissions: true,
        permissions: {},
      );
      expect(admin.hasPermission(AppPermissions.workOrderApprove), isTrue);
      expect(admin.hasPermission(AppPermissions.workOrderApproveQuality), isTrue);
      expect(admin.hasPermission(AppPermissions.assetDeleteApprove), isTrue);
      expect(admin.hasPermission(AppPermissions.appUpdateManage), isTrue);
    });

    test('tecnico no incluye pausar ni reprogramar OT por defecto, solo jefe y admin', () {
      const tecnicoDefault = AppUser(
        userId: '2',
        username: 'EAPLICANO',
        role: UserRole.tecnico,
      );
      expect(tecnicoDefault.hasPermission(AppPermissions.workOrderExecute), isTrue);
      expect(tecnicoDefault.hasPermission(AppPermissions.workOrderPause), isFalse);
      expect(tecnicoDefault.hasPermission(AppPermissions.workOrderReschedule), isFalse);

      final tecnicoConPausa = AppUser(
        userId: '2',
        username: 'EAPLICANO',
        role: UserRole.tecnico,
        hasCustomPermissions: true,
        permissions: {
          ...UserRole.tecnico.defaultPermissions,
          AppPermissions.workOrderPause,
        },
      );
      expect(tecnicoConPausa.hasPermission(AppPermissions.workOrderPause), isTrue);
      expect(tecnicoConPausa.hasPermission(AppPermissions.workOrderReschedule), isFalse);

      expect(UserRole.jefe.defaultPermissions.contains(AppPermissions.workOrderPause), isTrue);
      expect(UserRole.jefe.defaultPermissions.contains(AppPermissions.workOrderReschedule), isTrue);
      expect(UserRole.admin.defaultPermissions.contains(AppPermissions.workOrderPause), isTrue);
      expect(UserRole.admin.defaultPermissions.contains(AppPermissions.workOrderReschedule), isTrue);
    });

    test('AppUserModel parsea hasCustomPermissions desde snake/camel/PascalCase', () {
      final user = AppUserModel.fromJson({
        'userId': '7',
        'username': 'OP1',
        'roleCode': 'jefe_area',
        'hasCustomPermissions': true,
        'permissions': ['asset.view'],
      });
      expect(user.hasCustomPermissions, isTrue);
      expect(user.hasPermission(AppPermissions.assetView), isTrue);
      expect(user.hasPermission(AppPermissions.dashboardView), isFalse);
    });
  });
}

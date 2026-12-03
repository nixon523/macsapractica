/// Identificadores de permisos usados por el RBAC de la aplicación.
///
/// Convención: `modulo.accion`. El rol `admin` (Administrador del Sistema) tiene
/// acceso total por el propio rol; los demás roles reciben los permisos por
/// defecto de su rol y pueden ampliarse por usuario.
class AppPermissions {
  AppPermissions._();

  static const dashboardView = 'dashboard.view';
  static const dashboardExport = 'dashboard.export';
  static const operationReportView = 'operation_report.view';
  static const operationReportEdit = 'operation_report.edit';
  static const areaManage = 'area.manage';
  static const assetView = 'asset.view';
  static const assetCreate = 'asset.create';
  static const assetEdit = 'asset.edit';
  static const assetExport = 'asset.export';
  static const assetTransfer = 'asset.transfer';
  static const assetTemplateManage = 'asset.template_manage';
  static const catalogManage = 'catalog.manage';
  static const assetDeleteRequest = 'asset.delete.request';
  static const assetDeleteApprove = 'asset.delete.approve';
  static const workOrderView = 'work_order.view';
  static const workOrderCreate = 'work_order.create';
  static const workOrderExecute = 'work_order.execute';
  static const workOrderPause = 'work_order.pause';
  static const workOrderReschedule = 'work_order.reschedule';
  static const workOrderApprove = 'work_order.approve';
  static const workOrderApproveQuality = 'work_order.approve_quality';
  static const workOrderReopen = 'work_order.reopen';
  static const workOrderCancel = 'work_order.cancel';
  static const workOrderPrint = 'work_order.print';
  static const preventiveView = 'preventive.view';
  static const preventiveManage = 'preventive.manage';
  static const preventiveExport = 'preventive.export';
  static const kardexView = 'kardex.view';
  static const breakdownReport = 'breakdown.report';
  static const breakdownView = 'breakdown.view';
  static const breakdownManage = 'breakdown.manage';
  static const breakdownExport = 'breakdown.export';
  static const employeeView = 'employee.view';
  static const employeeManage = 'employee.manage';
  static const userManage = 'user.manage';
  static const appUpdateManage = 'app_update.manage';

  /// Reglas estrictas de roles autorizados para permisos críticos de aprobación.
  static bool isAllowedForRole(UserRole role, String permission) {
    if (permission == workOrderApprove || permission == assetDeleteApprove) {
      return role == UserRole.admin ||
          role == UserRole.jefe ||
          role == UserRole.lector;
    }
    if (permission == workOrderApproveQuality) {
      return role == UserRole.admin ||
          role == UserRole.calidad ||
          role == UserRole.lector;
    }
    return true;
  }
}

enum UserRole {
  admin('admin', 'Administrador'),
  jefe('jefe', 'Jefe de Mantenimiento'),
  calidad('calidad', 'Calidad / Inocuidad'),
  jefeArea('jefe_area', 'Jefe de Área'),
  tecnico('tecnico', 'Personal de Mantenimiento'),
  reportador('reportador', 'Supervisor (Reportador)'),
  lector('lector', 'Gerente (Solo Lectura / KPIs)');

  const UserRole(this.code, this.label);

  /// Código persistido en base de datos (`dbo.Usuario.CodigoRol`).
  final String code;

  /// Etiqueta legible para la interfaz.
  final String label;

  static UserRole fromCode(String? code) {
    return UserRole.values.firstWhere(
      (e) => e.code == code,
      orElse: () => UserRole.lector,
    );
  }

  /// Descripción resumida del alcance de cada rol para la UI de administración.
  String get description => switch (this) {
        UserRole.admin =>
          'Acceso total absoluto del sistema. Único rol autorizado para gestionar usuarios y aprobar bajas definitivas.',
        UserRole.jefe =>
          'Gestión integral de mantenimiento: activos, órdenes de trabajo, preventivos, averías, reportes de operación y aprobación formal de cierres de OTs.',
        UserRole.calidad =>
          'Control de Calidad e Inocuidad: consulta OTs, activos y Kardex; aprueba (segunda firma) o devuelve órdenes de trabajo ejecutadas antes del cierre definitivo.',
        UserRole.jefeArea =>
          'Acceso operativo limitado: consulta dashboard, equipos, OTs y preventivos; reporta/ve averías y registra reportes de operación.',
        UserRole.tecnico =>
          'Personal técnico ejecutor: inicia, reporta ejecución y finaliza órdenes de trabajo asignadas desde su dispositivo.',
        UserRole.reportador =>
          'Enfocado en piso de planta: reportar averías con fotografía y dar seguimiento al estado de los reportes.',
        UserRole.lector =>
          'Visibilidad total en modo consulta: dashboards, KPIs, analítica OEE, Kardex y generación de reportes PDF/Excel sin modificar datos.',
      };

  /// Sugiere el rol más apropiado a partir del puesto del empleado en el catálogo.
  static UserRole suggestFromPosition(
    String position, {
    bool isMaintenance = false,
  }) {
    final p = position
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');

    if (p.contains('gerente') || p.contains('director') || p.contains('auditor')) {
      return UserRole.lector;
    }
    if (p.contains('jefe') && (p.contains('mantenimiento') || p.contains('mtto'))) {
      return UserRole.jefe;
    }
    if (p.contains('jefe') || p.contains('coordinador') || p.contains('encargado')) {
      return UserRole.jefeArea;
    }
    if (p.contains('calidad') || p.contains('inocuidad') || p.contains('haccp')) {
      return UserRole.calidad;
    }
    if (p.contains('tecnico') || isMaintenance || p.contains('mecanico') || p.contains('electrico') || p.contains('electricista')) {
      return UserRole.tecnico;
    }
    if (p.contains('supervisor') || p.contains('operador')) {
      return UserRole.reportador;
    }
    return UserRole.reportador;
  }

  /// Permisos por defecto del rol.
  Set<String> get defaultPermissions => switch (this) {
        UserRole.admin => {
            AppPermissions.dashboardView,
            AppPermissions.dashboardExport,
            AppPermissions.operationReportView,
            AppPermissions.operationReportEdit,
            AppPermissions.areaManage,
            AppPermissions.assetView,
            AppPermissions.assetCreate,
            AppPermissions.assetEdit,
            AppPermissions.assetExport,
            AppPermissions.assetTransfer,
            AppPermissions.assetTemplateManage,
            AppPermissions.catalogManage,
            AppPermissions.assetDeleteRequest,
            AppPermissions.assetDeleteApprove,
            AppPermissions.workOrderView,
            AppPermissions.workOrderCreate,
            AppPermissions.workOrderExecute,
            AppPermissions.workOrderPause,
            AppPermissions.workOrderReschedule,
            AppPermissions.workOrderApprove,
            AppPermissions.workOrderApproveQuality,
            AppPermissions.workOrderReopen,
            AppPermissions.workOrderCancel,
            AppPermissions.workOrderPrint,
            AppPermissions.preventiveView,
            AppPermissions.preventiveManage,
            AppPermissions.preventiveExport,
            AppPermissions.kardexView,
            AppPermissions.breakdownReport,
            AppPermissions.breakdownView,
            AppPermissions.breakdownManage,
            AppPermissions.breakdownExport,
            AppPermissions.employeeView,
            AppPermissions.employeeManage,
            AppPermissions.userManage,
            AppPermissions.appUpdateManage,
          },
        UserRole.jefe => {
            AppPermissions.dashboardView,
            AppPermissions.dashboardExport,
            AppPermissions.operationReportView,
            AppPermissions.operationReportEdit,
            AppPermissions.areaManage,
            AppPermissions.assetView,
            AppPermissions.assetCreate,
            AppPermissions.assetEdit,
            AppPermissions.assetExport,
            AppPermissions.assetTransfer,
            AppPermissions.assetTemplateManage,
            AppPermissions.catalogManage,
            AppPermissions.assetDeleteRequest,
            AppPermissions.workOrderView,
            AppPermissions.workOrderCreate,
            AppPermissions.workOrderExecute,
            AppPermissions.workOrderPause,
            AppPermissions.workOrderReschedule,
            AppPermissions.workOrderApprove,
            AppPermissions.workOrderReopen,
            AppPermissions.workOrderCancel,
            AppPermissions.workOrderPrint,
            AppPermissions.preventiveView,
            AppPermissions.preventiveManage,
            AppPermissions.preventiveExport,
            AppPermissions.kardexView,
            AppPermissions.breakdownReport,
            AppPermissions.breakdownView,
            AppPermissions.breakdownManage,
            AppPermissions.breakdownExport,
            AppPermissions.employeeView,
            AppPermissions.employeeManage,
          },
        UserRole.calidad => {
            AppPermissions.dashboardView,
            AppPermissions.operationReportView,
            AppPermissions.assetView,
            AppPermissions.workOrderView,
            AppPermissions.workOrderApproveQuality,
            AppPermissions.workOrderReopen,
            AppPermissions.workOrderPrint,
            AppPermissions.preventiveView,
            AppPermissions.kardexView,
            AppPermissions.breakdownReport,
            AppPermissions.breakdownView,
          },
        UserRole.jefeArea => {
            AppPermissions.dashboardView,
            AppPermissions.operationReportView,
            AppPermissions.operationReportEdit,
            AppPermissions.assetView,
            AppPermissions.workOrderView,
            AppPermissions.workOrderPrint,
            AppPermissions.preventiveView,
            AppPermissions.breakdownReport,
            AppPermissions.breakdownView,
          },
        UserRole.tecnico => {
            AppPermissions.assetView,
            AppPermissions.workOrderView,
            AppPermissions.workOrderExecute,
            AppPermissions.workOrderPrint,
            AppPermissions.breakdownReport,
            AppPermissions.breakdownView,
          },
        UserRole.reportador => {
            AppPermissions.breakdownReport,
            AppPermissions.breakdownView,
          },
        UserRole.lector => {
            AppPermissions.dashboardView,
            AppPermissions.dashboardExport,
            AppPermissions.operationReportView,
            AppPermissions.assetView,
            AppPermissions.assetExport,
            AppPermissions.workOrderView,
            AppPermissions.workOrderPrint,
            AppPermissions.preventiveView,
            AppPermissions.preventiveExport,
            AppPermissions.kardexView,
            AppPermissions.breakdownView,
            AppPermissions.breakdownExport,
            AppPermissions.employeeView,
          },
      };
}

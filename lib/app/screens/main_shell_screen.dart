import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/network/session_manager.dart';

import '../../features/auth_permissions/domain/entities/app_user.dart';
import '../../features/auth_permissions/domain/entities/user_role.dart';
import '../../features/auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import '../../features/dashboard/presentation/views/dashboard_view.dart';
import '../../features/assets/presentation/views/area_selection_view.dart';
import '../../features/work_orders/presentation/views/work_order_list_view.dart';
import '../../features/preventive_schedules/presentation/views/preventive_schedule_list_view.dart';
import '../../features/kardex/presentation/views/kardex_list_view.dart';
import '../../features/auth_permissions/presentation/views/user_list_view.dart';
import '../../features/auth_permissions/presentation/views/session_control_view.dart';
import '../../features/asset_deletion/presentation/viewmodels/asset_deletion_alerts_viewmodel.dart';
import '../../features/asset_deletion/presentation/views/deletion_requests_view.dart';
import '../../features/preventive_schedules/presentation/viewmodels/preventive_alerts_viewmodel.dart';
import '../../features/employees/presentation/views/employee_list_view.dart';
import '../../features/breakdown_reports/presentation/views/report_breakdown_view.dart';
import '../../features/breakdown_reports/presentation/views/my_reports_view.dart';
import '../../features/breakdown_reports/presentation/views/breakdown_reports_view.dart';
import '../../features/breakdown_reports/presentation/viewmodels/breakdown_alerts_viewmodel.dart';
import '../../features/breakdown_reports/presentation/viewmodels/breakdown_reports_viewmodel.dart';
import '../../features/breakdown_reports/presentation/viewmodels/my_reports_notifications_viewmodel.dart';
import '../../features/breakdown_reports/presentation/viewmodels/my_reports_viewmodel.dart';
import '../../features/auth_permissions/presentation/viewmodels/password_reset_alerts_viewmodel.dart';
import '../../features/preventive_schedules/presentation/viewmodels/preventive_schedule_viewmodel.dart';
import '../../features/work_orders/presentation/viewmodels/work_order_alerts_viewmodel.dart';
import '../../features/operation_reports/presentation/views/maintenance_analytics_dashboard_view.dart';
import '../../features/operation_reports/presentation/views/operation_report_list_view.dart';
import '../../features/operation_reports/presentation/viewmodels/operation_report_viewmodel.dart';
import '../../features/app_update/presentation/viewmodels/app_update_viewmodel.dart';
import '../../features/app_update/presentation/views/widgets/app_update_dialog.dart';
import '../../core/audio/notification_sound.dart';
import '../../core/notifications/local_notification_service.dart';
import '../../core/notifications/notification_queue.dart';
import '../di/get_it.dart';
import '../router/app_router.dart';
import '../theme/app_breakpoints.dart';
import '../theme/app_colors.dart';
import '../widgets/app_feedback.dart';
import '../widgets/welcome_clock_header.dart';
import '../theme/theme_viewmodel.dart';
import 'sidebar_widget.dart';

enum _ShellSection {
  dashboard,
  assets,
  workOrders,
  preventive,
  operationReports,
  maintenanceAnalytics,
  kardex,
  reportBreakdown,
  myReports,
  breakdownReports,
  deletionRequests,
  employees,
  users,
  sessionControl,
}

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  bool _sidebarExpanded = true;
  final Set<String> _collapsedGroupIds = {};
  bool _groupsInitialized = false;
  final Map<_ShellSection, Widget> _cachedViews = {};

  static const Duration _inactivityTimeout = Duration(minutes: 60);
  static const Duration _inactivityWarningDuration = Duration(minutes: 55);

  DateTime _lastActivityTime = DateTime.now();
  Timer? _inactivityTimer;
  bool _showingInactivityWarning = false;
  bool _isLoggingOut = false;
  StreamSubscription<String>? _sessionExpiredSubscription;

  void _stopSessionWatchers() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    _sessionExpiredSubscription?.cancel();
    _sessionExpiredSubscription = null;
    if (getIt.isRegistered<AppUpdateViewModel>()) {
      getIt<AppUpdateViewModel>().stop();
    }
    if (getIt.isRegistered<BreakdownAlertsViewModel>()) {
      getIt<BreakdownAlertsViewModel>().stop();
    }
    if (getIt.isRegistered<PasswordResetAlertsViewModel>()) {
      getIt<PasswordResetAlertsViewModel>().stop();
    }
    if (getIt.isRegistered<MyReportsNotificationsViewModel>()) {
      getIt<MyReportsNotificationsViewModel>().stop();
    }
    if (getIt.isRegistered<WorkOrderAlertsViewModel>()) {
      getIt<WorkOrderAlertsViewModel>().stop();
    }
    if (getIt.isRegistered<PreventiveAlertsViewModel>()) {
      getIt<PreventiveAlertsViewModel>().stop();
    }
    if (getIt.isRegistered<AssetDeletionAlertsViewModel>()) {
      getIt<AssetDeletionAlertsViewModel>().stop();
    }
    if (getIt.isRegistered<NotificationQueue>()) {
      getIt<NotificationQueue>().clear();
    }
  }

  Widget _getContentForSection(_ShellSection section, List<_ShellSection> sections) {
    return _cachedViews.putIfAbsent(
      section,
      () => _buildContent(section, sections),
    );
  }

  void _recordUserActivity() {
    _lastActivityTime = DateTime.now();
  }

  void _startInactivityChecker() {
    _inactivityTimer?.cancel();
    _inactivityTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _checkInactivity();
    });
  }

  void _checkInactivity() {
    if (!mounted) return;
    final elapsed = DateTime.now().difference(_lastActivityTime);

    if (elapsed >= _inactivityTimeout) {
      _inactivityTimer?.cancel();
      if (_showingInactivityWarning && Navigator.of(context, rootNavigator: true).canPop()) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      _handleForcedLogout('Tu sesión se cerró automáticamente tras 1 hora de inactividad.');
    } else if (elapsed >= _inactivityWarningDuration && !_showingInactivityWarning) {
      _showInactivityWarningDialog();
    }
  }

  void _showInactivityWarningDialog() {
    _showingInactivityWarning = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return AlertDialog(
          icon: Icon(Icons.timer_outlined, color: context.appColors.warning, size: 38),
          title: const Text('Aviso de Inactividad'),
          content: const Text(
            'Tu sesión expirará en 5 minutos por inactividad.\n\n'
            '¿Deseas mantener tu sesión abierta?',
          ),
          actions: [
            FilledButton(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                _recordUserActivity();
              },
              child: const Text('Continuar sesión'),
            ),
          ],
        );
      },
    ).then((_) {
      _showingInactivityWarning = false;
    });
  }

  void _handleForcedLogout(String message) {
    if (_isLoggingOut || !mounted) return;
    _isLoggingOut = true;
    _stopSessionWatchers();
    _cachedViews.clear();
    context.read<AuthViewModel>().logout();
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pushNamedAndRemoveUntil(
      AppRouter.login,
      (route) => false,
    );
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppFeedback.dangerRed,
          duration: const Duration(seconds: 5),
        ),
      );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkInactivity();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recordUserActivity();
    _startInactivityChecker();

    _sessionExpiredSubscription = SessionManager.instance.onSessionExpired.listen((reason) {
      if (!mounted) return;
      _handleForcedLogout(reason);
    });

    final user = context.read<AuthViewModel>().currentUser;
    if (user == null) return;

    // Inicializar servicio de notificaciones locales de Android / sistema
    final localNotifications = getIt<LocalNotificationService>();
    localNotifications.initialize(
      onSelectNotification: (response) {
        _handleNotificationPayload(response.payload);
      },
    );
    localNotifications.requestPermissions();

    if (user.hasPermission(AppPermissions.breakdownManage)) {
      getIt<BreakdownAlertsViewModel>().start();
    }
    if (user.hasPermission(AppPermissions.userManage)) {
      getIt<PasswordResetAlertsViewModel>().start();
    }
    if (user.hasPermission(AppPermissions.breakdownReport)) {
      getIt<MyReportsNotificationsViewModel>().start(user.userId);
    }
    // Alerta de OTs en todo su ciclo para usuarios con acceso a OTs
    if (user.hasPermission(AppPermissions.workOrderView) ||
        user.hasPermission(AppPermissions.workOrderCreate) ||
        user.hasPermission(AppPermissions.workOrderExecute) ||
        user.hasPermission(AppPermissions.workOrderApprove) ||
        user.hasPermission(AppPermissions.workOrderApproveQuality)) {
      getIt<WorkOrderAlertsViewModel>()
        ..configureUserContext(
          displayName: user.displayName,
          username: user.username,
          canReviewWorkOrders: user.hasPermission(AppPermissions.workOrderApprove) ||
              user.hasPermission(AppPermissions.workOrderApproveQuality),
          canManageWorkOrders: user.hasPermission(AppPermissions.workOrderCreate) ||
              user.hasPermission(AppPermissions.workOrderApprove),
        )
        ..start();
    }

    // Alertas preventivas (7 días antes y vencidos) para encargados/jefe
    if (user.hasPermission(AppPermissions.preventiveView) ||
        user.hasPermission(AppPermissions.preventiveManage)) {
      getIt<PreventiveAlertsViewModel>().start();
    }

    // Alertas de solicitudes de baja de activos para Gerencia
    if (user.hasPermission(AppPermissions.assetDeleteApprove)) {
      getIt<AssetDeletionAlertsViewModel>().start();
    }

    // Monitoreo continuo de actualizaciones en Android para todos los roles
    getIt<AppUpdateViewModel>().start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopSessionWatchers();
    super.dispose();
  }

  static const Map<_ShellSection, SidebarItem> _sectionToItem = {
    _ShellSection.dashboard: SidebarItem(
      icon: Icons.dashboard_outlined,
      activeIcon: Icons.dashboard,
      label: 'Dashboard',
    ),
    _ShellSection.assets: SidebarItem(
      icon: Icons.precision_manufacturing_outlined,
      activeIcon: Icons.precision_manufacturing,
      label: 'Activos',
    ),
    _ShellSection.workOrders: SidebarItem(
      icon: Icons.assignment_outlined,
      activeIcon: Icons.assignment,
      label: 'Órdenes de Trabajo',
    ),
    _ShellSection.preventive: SidebarItem(
      icon: Icons.event_repeat_outlined,
      activeIcon: Icons.event_repeat,
      label: 'Mantenimiento Preventivo',
    ),
    _ShellSection.maintenanceAnalytics: SidebarItem(
      icon: Icons.insights_outlined,
      activeIcon: Icons.insights,
      label: 'Analítica y Reportería',
    ),
    _ShellSection.operationReports: SidebarItem(
      icon: Icons.speed_outlined,
      activeIcon: Icons.speed,
      label: 'Disponibilidad Operativa',
    ),
    _ShellSection.kardex: SidebarItem(
      icon: Icons.history_outlined,
      activeIcon: Icons.history,
      label: 'Kardex / Historial',
    ),
    _ShellSection.reportBreakdown: SidebarItem(
      icon: Icons.report_problem_outlined,
      activeIcon: Icons.report_problem,
      label: 'Reportar Avería',
    ),
    _ShellSection.myReports: SidebarItem(
      icon: Icons.fact_check_outlined,
      activeIcon: Icons.fact_check,
      label: 'Mis Reportes',
    ),
    _ShellSection.breakdownReports: SidebarItem(
      icon: Icons.bug_report_outlined,
      activeIcon: Icons.bug_report,
      label: 'Reportes de Averías',
    ),
    _ShellSection.deletionRequests: SidebarItem(
      icon: Icons.pending_actions_outlined,
      activeIcon: Icons.pending_actions,
      label: 'Solicitudes',
    ),
    _ShellSection.employees: SidebarItem(
      icon: Icons.badge_outlined,
      activeIcon: Icons.badge,
      label: 'Personal / Empleados',
    ),
    _ShellSection.users: SidebarItem(
      icon: Icons.people_outlined,
      activeIcon: Icons.people,
      label: 'Usuarios',
    ),
    _ShellSection.sessionControl: SidebarItem(
      icon: Icons.devices_outlined,
      activeIcon: Icons.devices,
      label: 'Control de Sesiones',
    ),
  };

  static List<_ShellSection> _sectionsFor(AppUser user) {
    if (user.isAdmin) {
      return const [
        _ShellSection.dashboard,
        _ShellSection.operationReports,
        _ShellSection.maintenanceAnalytics,
        _ShellSection.kardex,
        _ShellSection.assets,
        _ShellSection.workOrders,
        _ShellSection.preventive,
        _ShellSection.reportBreakdown,
        _ShellSection.myReports,
        _ShellSection.breakdownReports,
        _ShellSection.deletionRequests,
        _ShellSection.employees,
        _ShellSection.users,
        _ShellSection.sessionControl,
      ];
    }

    final sections = <_ShellSection>[];

    // Operaciones y Control
    if (user.hasPermission(AppPermissions.dashboardView)) {
      sections.add(_ShellSection.dashboard);
    }
    if (user.hasPermission(AppPermissions.operationReportView)) {
      sections.add(_ShellSection.operationReports);
      sections.add(_ShellSection.maintenanceAnalytics);
    }
    if (user.hasPermission(AppPermissions.kardexView)) {
      sections.add(_ShellSection.kardex);
    }

    // Gestión de Mantenimiento
    if (user.hasPermission(AppPermissions.assetView) ||
        user.hasPermission(AppPermissions.assetCreate) ||
        user.hasPermission(AppPermissions.assetEdit) ||
        user.hasPermission(AppPermissions.assetTransfer) ||
        user.hasPermission(AppPermissions.areaManage) ||
        user.hasPermission(AppPermissions.assetExport)) {
      sections.add(_ShellSection.assets);
    }
    if (user.hasPermission(AppPermissions.workOrderView) ||
        user.hasPermission(AppPermissions.workOrderCreate) ||
        user.hasPermission(AppPermissions.workOrderExecute) ||
        user.hasPermission(AppPermissions.workOrderApprove) ||
        user.hasPermission(AppPermissions.workOrderApproveQuality) ||
        user.hasPermission(AppPermissions.workOrderPrint)) {
      sections.add(_ShellSection.workOrders);
    }
    if (user.hasPermission(AppPermissions.preventiveView) ||
        user.hasPermission(AppPermissions.preventiveManage)) {
      sections.add(_ShellSection.preventive);
    }

    // Incidencias y Averías
    if (user.hasPermission(AppPermissions.breakdownReport)) {
      sections.add(_ShellSection.reportBreakdown);
      sections.add(_ShellSection.myReports);
    }
    if (user.hasPermission(AppPermissions.breakdownView) ||
        user.hasPermission(AppPermissions.breakdownManage)) {
      sections.add(_ShellSection.breakdownReports);
    }

    // Administración del Sistema
    if (user.hasPermission(AppPermissions.assetDeleteApprove)) {
      sections.add(_ShellSection.deletionRequests);
    }
    if (user.hasPermission(AppPermissions.employeeView) ||
        user.hasPermission(AppPermissions.employeeManage)) {
      sections.add(_ShellSection.employees);
    }
    if (user.hasPermission(AppPermissions.userManage)) {
      sections.add(_ShellSection.users);
      sections.add(_ShellSection.sessionControl);
    }

    // Salvaguarda: si no tiene ninguna sección visible, agregar al menos 'Mis Reportes'
    if (sections.isEmpty) {
      sections.add(_ShellSection.myReports);
    }

    return sections;
  }

  String _getTitle(int index, AppUser user, List<_ShellSection> sections) {
    if (index >= sections.length) return 'Grupo Macsa';
    final section = sections[index];
    if (section == _ShellSection.dashboard) {
      return 'Hola, ${user.displayName ?? user.username}';
    }
    return _sectionToItem[section]?.label ?? 'Grupo Macsa';
  }

  /// Encabezado superior persistente: muestra bienvenida en Dashboard o el título
  /// del módulo activo en los demás apartados, manteniendo siempre visibles la hora,
  /// la fecha y el indicador de sol/luna.
  Widget _buildAppBarTitle(
    int index,
    AppUser user,
    List<_ShellSection> sections,
  ) {
    final isDashboard =
        index < sections.length && sections[index] == _ShellSection.dashboard;
    return WelcomeClockHeader(
      fullName: user.displayName ?? user.username,
      sectionTitle: isDashboard ? null : _getTitle(index, user, sections),
    );
  }

  Widget _buildContent(_ShellSection section, List<_ShellSection> sections) {
    return switch (section) {
      _ShellSection.dashboard => DashboardView(
          onNavigateToSection: (sectionKey) {
            final target = switch (sectionKey) {
              'assets' => _ShellSection.assets,
              'workOrders' => _ShellSection.workOrders,
              'preventive' => _ShellSection.preventive,
              'breakdownReports' => _ShellSection.breakdownReports,
              'kardex' => _ShellSection.kardex,
              'operationReports' => _ShellSection.operationReports,
              _ => null,
            };
            if (target != null) {
              final idx = sections.indexOf(target);
              if (idx >= 0) setState(() => _selectedIndex = idx);
            }
          },
        ),
      _ShellSection.assets => const AreaSelectionView(),
      _ShellSection.workOrders => const WorkOrderListView(),
      _ShellSection.preventive => const PreventiveScheduleListView(),
      _ShellSection.maintenanceAnalytics => const MaintenanceAnalyticsDashboardView(),
      _ShellSection.operationReports => ChangeNotifierProvider.value(
          value: getIt<OperationReportViewModel>(),
          child: const OperationReportListView(),
        ),
      _ShellSection.kardex => const KardexListView(),
      _ShellSection.reportBreakdown => const ReportBreakdownView(),
      _ShellSection.myReports => const MyReportsView(),
      _ShellSection.breakdownReports => const BreakdownReportsView(),
      _ShellSection.deletionRequests => const DeletionRequestsView(),
      _ShellSection.employees => const EmployeeListView(),
      _ShellSection.users => const UserListView(),
      _ShellSection.sessionControl => const SessionControlView(),
    };
  }

  /// Cierra cualquier vista apilada (detalles/formularios) y navega a la sección del shell.
  void _navigateToSection(_ShellSection section, AppUser user) {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);

    final sections = _sectionsFor(user);
    final index = sections.indexOf(section);
    if (index < 0) return;

    final wasCached = _cachedViews.containsKey(section);
    setState(() {
      _selectedIndex = index;
      if (section == _ShellSection.myReports) {
        getIt<MyReportsNotificationsViewModel>().markSectionSeen();
      }
    });

    if (!wasCached) return;

    if (section == _ShellSection.breakdownReports &&
        getIt.isRegistered<BreakdownReportsViewModel>()) {
      final now = DateTime.now();
      final sevenDaysAgo = now.subtract(const Duration(days: 6));
      getIt<BreakdownReportsViewModel>().load(
        startDate: DateTime(sevenDaysAgo.year, sevenDaysAgo.month, sevenDaysAgo.day),
        endDate: DateTime(now.year, now.month, now.day, 23, 59, 59),
      );
    } else if (section == _ShellSection.myReports &&
        getIt.isRegistered<MyReportsViewModel>()) {
      getIt<MyReportsViewModel>().load(user.userId);
    }
  }

  /// Maneja los taps en notificaciones nativas de Android / sistema.
  void _handleNotificationPayload(String? payload) {
    if (payload == null || !mounted) return;
    final user = context.read<AuthViewModel>().currentUser;
    if (user == null) return;

    _ShellSection? targetSection;
    if (payload.startsWith('breakdown:')) {
      targetSection = _ShellSection.breakdownReports;
    } else if (payload.startsWith('work_order:')) {
      targetSection = _ShellSection.workOrders;
    } else if (payload.startsWith('my_report:')) {
      targetSection = _ShellSection.myReports;
    } else if (payload.startsWith('password_reset:')) {
      targetSection = _ShellSection.users;
    }

    if (targetSection != null) {
      _navigateToSection(targetSection, user);
    }
  }

  /// Muestra el aviso cuando llega una avería nueva (una vez por reporte).
  void _showNewReportAlert(BreakdownAlertsViewModel alertsVm, AppUser user) {
    if (alertsVm.latestNewReport == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final report = alertsVm.consumeLatestReport();
      if (report == null) return;

      // 1. Notificación local en la barra del sistema Android
      getIt<LocalNotificationService>().showBreakdownNotification(
        reportId: report.id,
        assetId: report.assetId,
        assetName: report.assetName,
        reportedBy: report.reportedByUserName,
        areaId: report.areaId,
      );

      // 2. Alerta flotante in-app (SnackBar en cola)
      final queue = getIt<NotificationQueue>();
      queue.enqueue(
        context,
        NotificationItem(
          icon: Icons.warning_amber_rounded,
          iconColor: context.appColors.warning,
          message: 'Nueva avería reportada por ${report.reportedByUserName}: '
              '${report.assetId} — ${report.assetName} '
              '(Área ${report.areaId}).',
          actionLabel: 'Ver',
          onAction: () => _navigateToSection(_ShellSection.breakdownReports, user),
          soundCallback: () => getIt<NotificationSound>().play(),
        ),
      );
    });
  }

  /// Muestra el aviso al reportador cuando su reporte fue atendido o rechazado.
  void _showReportOutcomeAlert(
    MyReportsNotificationsViewModel reportsVm,
    AppUser user,
  ) {
    if (reportsVm.latestOutcome == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final outcome = reportsVm.consumeLatestOutcome();
      if (outcome == null) return;

      final report = outcome.report;
      final isAccepted = outcome.kind == ReportOutcomeKind.workOrderGenerated;
      final isReturned = outcome.kind == ReportOutcomeKind.returned;
      final isCompleted = outcome.kind == ReportOutcomeKind.completed;

      // 1. Notificación local en la barra del sistema Android / Web
      getIt<LocalNotificationService>().showReportOutcomeNotification(
        reportId: report.id,
        assetId: report.assetId,
        isAccepted: isAccepted,
        isReturned: isReturned,
        isCompleted: isCompleted,
        workOrderId: report.workOrderId,
        rejectionReason: report.rejectionReason,
        returnReason: report.returnReason,
      );

      final message = switch (outcome.kind) {
        ReportOutcomeKind.workOrderGenerated =>
          'Tu reporte de ${report.assetId} fue atendido: se generó la OT '
          '${report.workOrderId ?? ''}.',
        ReportOutcomeKind.rejected =>
          'Tu reporte de ${report.assetId} fue rechazado. '
          'Motivo: ${report.rejectionReason ?? '—'}',
        ReportOutcomeKind.returned =>
          'Tu reporte de ${report.assetId} fue devuelto para corrección. '
          'Observación: ${report.returnReason ?? '—'}',
        ReportOutcomeKind.completed =>
          'La OT ${report.workOrderId ?? ''} de tu reporte en ${report.assetId} '
          'fue completada.',
      };

      // 2. Alerta flotante in-app (SnackBar en cola)
      final queue = getIt<NotificationQueue>();
      queue.enqueue(
        context,
        NotificationItem(
          icon: (isAccepted || isCompleted)
              ? Icons.check_circle_outline
              : isReturned
                  ? Icons.reply_rounded
                  : Icons.cancel_outlined,
          iconColor: (isAccepted || isCompleted)
              ? context.appColors.success
              : isReturned
                  ? context.appColors.info
                  : context.appColors.danger,
          message: message,
          actionLabel: 'Ver',
          onAction: () => _navigateToSection(_ShellSection.myReports, user),
        ),
      );
    });
  }

  /// Muestra el aviso al administrador cuando un usuario solicita restablecer su clave.
  void _showPasswordResetAlert(
    PasswordResetAlertsViewModel resetVm,
    AppUser user,
  ) {
    if (resetVm.latestRequest == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final requestUser = resetVm.consumeLatestRequest();
      if (requestUser == null) return;

      // 1. Notificación local en la barra del sistema Android
      getIt<LocalNotificationService>().showPasswordResetNotification(
        username: requestUser.username,
        displayName: requestUser.displayName,
      );

      // 2. Alerta flotante in-app (SnackBar en cola)
      final queue = getIt<NotificationQueue>();
      queue.enqueue(
        context,
        NotificationItem(
          icon: Icons.key,
          iconColor: context.appColors.warning,
          message: 'Solicitud de clave: '
              '${requestUser.displayName ?? requestUser.username} '
              '(@${requestUser.username}) solicitó una clave temporal.',
          actionLabel: 'Atender',
          onAction: () => _navigateToSection(_ShellSection.users, user),
          soundCallback: () => getIt<NotificationSound>().play(),
        ),
      );
    });
  }

  /// Muestra alertas del ciclo de vida de OTs (asignación, reprogramación, revisión y alta prioridad).
  void _showWorkOrderAlert(
    WorkOrderAlertsViewModel woAlertsVm,
    AppUser user,
  ) {
    final hasLifecycle = woAlertsVm.latestLifecycleAlert != null;
    if (!hasLifecycle && woAlertsVm.latestAlert == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final lifecycle = woAlertsVm.consumeLatestLifecycleAlert();
      if (lifecycle != null) {
        woAlertsVm.consumeLatestAlert();
        final order = lifecycle.order;
        final (title, body, icon, color) = switch (lifecycle.kind) {
          WorkOrderAlertKind.assignedToMe => (
              '🛠️ OT Asignada: ${order.displayCorrelative}',
              'Se te asignó la OT ${order.displayCorrelative} en ${order.assetName}.',
              Icons.assignment_ind_outlined,
              context.appColors.info,
            ),
          WorkOrderAlertKind.rescheduledForMe => (
              '📅 OT Reprogramada: ${order.displayCorrelative}',
              'La OT ${order.displayCorrelative} (${order.assetName}) fue reprogramada.',
              Icons.event_repeat_outlined,
              context.appColors.warning,
            ),
          WorkOrderAlertKind.reviewPending => (
              '✍️ OT Pendiente de Revisión: ${order.displayCorrelative}',
              '${order.assetName} lista para revisión y firma de Mantenimiento/Calidad.',
              Icons.fact_check_outlined,
              context.appColors.warning,
            ),
          WorkOrderAlertKind.highPriorityNew => (
              '⚠️ OT Alta Prioridad: ${order.displayCorrelative}',
              '${order.assetName} — ${order.description}',
              Icons.priority_high,
              context.appColors.danger,
            ),
          WorkOrderAlertKind.preventiveCreated => (
              '🗓️ Nueva OT Preventiva: ${order.displayCorrelative}',
              'Plan ${order.preventiveScheduleId ?? ''} · ${order.assetName} lista para atención.',
              Icons.event_note_outlined,
              context.appColors.info,
            ),
        };

        getIt<LocalNotificationService>().showWorkOrderLifecycleNotification(
          orderId: order.id,
          title: title,
          body: body,
        );

        getIt<NotificationQueue>().enqueue(
          context,
          NotificationItem(
            icon: icon,
            iconColor: color,
            message: body,
            actionLabel: 'Ver',
            onAction: () => _navigateToSection(_ShellSection.workOrders, user),
            soundCallback: () => getIt<NotificationSound>().play(),
          ),
        );
        return;
      }

      final order = woAlertsVm.consumeLatestAlert();
      if (order == null) return;

      getIt<LocalNotificationService>().showWorkOrderNotification(
        orderId: order.id,
        correlative: order.displayCorrelative,
        assetName: order.assetName,
        description: order.description,
      );

      getIt<NotificationQueue>().enqueue(
        context,
        NotificationItem(
          icon: Icons.priority_high,
          iconColor: context.appColors.danger,
          message: 'OT de alta prioridad: '
              '${order.displayCorrelative} — ${order.assetName} '
              '(${order.description}).',
          actionLabel: 'Ver',
          onAction: () => _navigateToSection(_ShellSection.workOrders, user),
          soundCallback: () => getIt<NotificationSound>().play(),
        ),
      );
    });
  }

  /// Muestra recordatorio preventivo (7 días antes o vencido/hoy).
  void _showPreventiveAlert(
    PreventiveAlertsViewModel pmAlertsVm,
    AppUser user,
  ) {
    if (pmAlertsVm.latestAlert == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final alert = pmAlertsVm.consumeLatestAlert();
      if (alert == null) return;

      final s = alert.schedule;
      final isUpcoming = alert.kind == PreventiveAlertKind.dueIn7Days;
      final title = isUpcoming
          ? '📅 Preventivo en ${alert.daysRemaining} día(s): ${s.id}'
          : alert.daysRemaining == 0
              ? '⏰ Preventivo Vence Hoy: ${s.id}'
              : '🚨 Preventivo Vencido: ${s.id}';
      final body = isUpcoming
          ? '${s.title} (${s.assetName}) programado en ${alert.daysRemaining} día(s).'
          : '${s.title} (${s.assetName}) requiere atención inmediata.';

      getIt<LocalNotificationService>().showPreventiveReminderNotification(
        scheduleId: s.id,
        title: title,
        body: body,
      );

      getIt<NotificationQueue>().enqueue(
        context,
        NotificationItem(
          icon: isUpcoming ? Icons.event_available_outlined : Icons.warning_amber_rounded,
          iconColor: isUpcoming ? context.appColors.info : context.appColors.danger,
          message: body,
          actionLabel: 'Ver',
          onAction: () => _navigateToSection(_ShellSection.preventive, user),
        ),
      );
    });
  }

  /// Muestra alerta a Gerencia cuando ingresa una solicitud de baja de activo.
  void _showAssetDeletionAlert(
    AssetDeletionAlertsViewModel delAlertsVm,
    AppUser user,
  ) {
    if (delAlertsVm.latestRequest == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final req = delAlertsVm.consumeLatestRequest();
      if (req == null) return;

      getIt<LocalNotificationService>().showAssetDeletionRequestNotification(
        requestId: req.id,
        assetCode: req.assetId,
        assetName: req.assetName,
      );

      getIt<NotificationQueue>().enqueue(
        context,
        NotificationItem(
          icon: Icons.delete_sweep_outlined,
          iconColor: context.appColors.warning,
          message: 'Nueva solicitud de baja: ${req.assetId} — ${req.assetName}.',
          actionLabel: 'Revisar',
          onAction: () => _navigateToSection(_ShellSection.deletionRequests, user),
        ),
      );
    });
  }

  bool _isUpdateDialogShowing = false;

  /// Muestra el diálogo de actualización cuando se detecta una nueva versión en Android.
  void _checkAppUpdateAlert(AppUpdateViewModel updateVm) {
    if (!updateVm.shouldShowDialog || _isUpdateDialogShowing) return;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !updateVm.shouldShowDialog || _isUpdateDialogShowing) return;

      _isUpdateDialogShowing = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: !updateVm.isMandatory,
        builder: (_) => AppUpdateDialog(
          versionInfo: updateVm.versionInfo!,
          currentVersion: updateVm.currentVersion,
          viewModel: updateVm,
        ),
      );
      _isUpdateDialogShowing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthViewModel>().currentUser;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final updateVm = context.watch<AppUpdateViewModel>();
    _checkAppUpdateAlert(updateVm);

    final alertsVm = context.watch<BreakdownAlertsViewModel>();
    _showNewReportAlert(alertsVm, user);

    final reportsVm = context.watch<MyReportsNotificationsViewModel>();
    _showReportOutcomeAlert(reportsVm, user);

    final resetAlertsVm = context.watch<PasswordResetAlertsViewModel>();
    if (user.hasPermission(AppPermissions.userManage)) {
      _showPasswordResetAlert(resetAlertsVm, user);
    }

    final preventiveVm = context.watch<PreventiveScheduleViewModel>();

    final woAlertsVm = context.watch<WorkOrderAlertsViewModel>();
    if (user.hasPermission(AppPermissions.workOrderView) ||
        user.hasPermission(AppPermissions.workOrderCreate) ||
        user.hasPermission(AppPermissions.workOrderExecute) ||
        user.hasPermission(AppPermissions.workOrderApprove) ||
        user.hasPermission(AppPermissions.workOrderApproveQuality)) {
      _showWorkOrderAlert(woAlertsVm, user);
    }

    final pmAlertsVm = context.watch<PreventiveAlertsViewModel>();
    if (user.hasPermission(AppPermissions.preventiveView) ||
        user.hasPermission(AppPermissions.preventiveManage)) {
      _showPreventiveAlert(pmAlertsVm, user);
    }

    final delAlertsVm = context.watch<AssetDeletionAlertsViewModel>();
    if (user.hasPermission(AppPermissions.assetDeleteApprove)) {
      _showAssetDeletionAlert(delAlertsVm, user);
    }

    final sections = _sectionsFor(user);
    final safeIndex =
        _selectedIndex >= sections.length ? 0 : _selectedIndex;
    final items = [
      for (final section in sections)
        SidebarItem(
          icon: _sectionToItem[section]!.icon,
          activeIcon: _sectionToItem[section]!.activeIcon,
          label: _sectionToItem[section]!.label,
          badgeCount: section == _ShellSection.breakdownReports
              ? alertsVm.pendingCount
              : section == _ShellSection.myReports
                  ? reportsVm.pendingUnreadCount
                  : section == _ShellSection.users
                      ? resetAlertsVm.pendingCount
                      : section == _ShellSection.preventive
                          ? preventiveVm.urgentAndOverdueCount
                          : section == _ShellSection.workOrders
                              ? woAlertsVm.badgeCount
                              : section == _ShellSection.deletionRequests
                                  ? delAlertsVm.pendingCount
                                  : 0,
        ),
    ];

    final groupDefinitions = [
      (
        id: 'operaciones',
        title: 'OPERACIONES Y CONTROL',
        icon: Icons.analytics_outlined,
        sections: const [
          _ShellSection.dashboard,
          _ShellSection.operationReports,
        _ShellSection.maintenanceAnalytics,
          _ShellSection.kardex,
        ],
      ),
      (
        id: 'mantenimiento',
        title: 'GESTIÓN DE MANTENIMIENTO',
        icon: Icons.build_circle_outlined,
        sections: const [
          _ShellSection.assets,
          _ShellSection.workOrders,
          _ShellSection.preventive,
        ],
      ),
      (
        id: 'incidencias',
        title: 'INCIDENCIAS Y AVERÍAS',
        icon: Icons.warning_amber_rounded,
        sections: const [
          _ShellSection.reportBreakdown,
          _ShellSection.myReports,
          _ShellSection.breakdownReports,
        ],
      ),
      (
        id: 'administracion',
        title: 'ADMINISTRACIÓN DEL SISTEMA',
        icon: Icons.admin_panel_settings_outlined,
        sections: const [
          _ShellSection.deletionRequests,
          _ShellSection.employees,
          _ShellSection.users,
          _ShellSection.sessionControl,
        ],
      ),
    ];

    final groups = <SidebarGroup>[];
    for (final def in groupDefinitions) {
      final entries = <SidebarItemEntry>[];
      for (final section in def.sections) {
        final index = sections.indexOf(section);
        if (index >= 0) {
          entries.add(SidebarItemEntry(item: items[index], index: index));
        }
      }
      if (entries.isNotEmpty) {
        groups.add(
          SidebarGroup(
            id: def.id,
            title: def.title,
            icon: def.icon,
            items: entries,
          ),
        );
      }
    }

    if (!_groupsInitialized && groups.isNotEmpty) {
      for (final g in groups) {
        _collapsedGroupIds.add(g.id);
      }
      _groupsInitialized = true;
    }

    final isMobile = AppBreakpoints.isMobile(context);

    void onSectionTap(int index) {
      setState(() {
        _selectedIndex = index;
        if (sections[index] == _ShellSection.myReports) {
          getIt<MyReportsNotificationsViewModel>().markSectionSeen();
        }
      });
    }

    void onLogout() {
      if (_isLoggingOut) return;
      _isLoggingOut = true;
      _stopSessionWatchers();
      _cachedViews.clear();
      context.read<AuthViewModel>().logout();
      Navigator.pushReplacementNamed(context, AppRouter.login);
    }

    final sidebar = SidebarWidget(
      items: items,
      groups: groups,
      selectedIndex: safeIndex,
      onTap: (index) {
        onSectionTap(index);
        // Cierra el drawer al elegir opción en móvil.
        if (isMobile) Navigator.of(context).maybePop();
      },
      isExpanded: isMobile ? true : _sidebarExpanded,
      onToggle: () => setState(() => _sidebarExpanded = !_sidebarExpanded),
      collapsedGroupIds: _collapsedGroupIds,
      onToggleGroup: (groupId) {
        setState(() {
          if (_collapsedGroupIds.contains(groupId)) {
            _collapsedGroupIds.remove(groupId);
          } else {
            _collapsedGroupIds.add(groupId);
          }
        });
      },
      userName: user.username,
      userDisplayName: user.displayName,
      onLogout: onLogout,
    );

    final themeVm = Provider.of<ThemeViewModel?>(context);
    final isDark =
        themeVm?.isDarkMode ?? (Theme.of(context).brightness == Brightness.dark);

    final themeToggleButton = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: IconButton(
        key: const ValueKey('appbar_theme_toggle'),
        tooltip: isDark ? 'Cambiar a modo claro' : 'Cambiar a modo oscuro',
        onPressed: () {
          if (themeVm != null) {
            themeVm.toggleTheme();
          } else if (getIt.isRegistered<ThemeViewModel>()) {
            getIt<ThemeViewModel>().toggleTheme();
          }
        },
        icon: Icon(
          isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          size: 21,
        ),
      ),
    );

    final mainScaffold = isMobile
        ? Scaffold(
            appBar: AppBar(
              title: _buildAppBarTitle(safeIndex, user, sections),
              actions: [themeToggleButton],
              // En móvil el AppBar muestra el ícono de menú automáticamente.
            ),
            drawer: Drawer(
              width: 285,
              backgroundColor: context.appColors.sidebarBackground,
              shape: const RoundedRectangleBorder(),
              child: sidebar,
            ),
            body: SafeArea(
              top: false,
              child: IndexedStack(
                index: safeIndex,
                children: [
                  for (int i = 0; i < sections.length; i++)
                    (i == safeIndex || _cachedViews.containsKey(sections[i]))
                        ? _getContentForSection(sections[i], sections)
                        : const SizedBox.shrink(),
                ],
              ),
            ),
          )
        : Scaffold(
            appBar: AppBar(
              title: _buildAppBarTitle(safeIndex, user, sections),
              automaticallyImplyLeading: false,
              actions: [themeToggleButton],
            ),
            body: Row(
              children: [
                sidebar,
                Expanded(
                  child: IndexedStack(
                    index: safeIndex,
                    children: [
                      for (int i = 0; i < sections.length; i++)
                        (i == safeIndex || _cachedViews.containsKey(sections[i]))
                            ? _getContentForSection(sections[i], sections)
                            : const SizedBox.shrink(),
                    ],
                  ),
                ),
              ],
            ),
          );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _recordUserActivity(),
      onPointerMove: (_) => _recordUserActivity(),
      child: Focus(
        onKeyEvent: (_, _) {
          _recordUserActivity();
          return KeyEventResult.ignored;
        },
        child: mainScaffold,
      ),
    );
  }
}

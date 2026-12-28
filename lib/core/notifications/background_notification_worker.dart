import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../features/auth_permissions/domain/entities/user_role.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../network/session_manager.dart';
import 'local_notification_service.dart';

const String _bgTaskUniqueName = 'macsa_bg_alerts_task';
const String _bgTaskName = 'macsaBackgroundAlerts';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await SessionManager.instance.init();
      final session = SessionManager.instance;
      if (!session.isAuthenticated) return true;

      final token = session.token;
      final user = session.currentUser;
      if (token == null || token.isEmpty || user == null) return true;

      final notifications = LocalNotificationService();
      await notifications.initialize();

      final prefs = await SharedPreferences.getInstance();
      final baseUrl = ApiClient.defaultBaseUrl;
      final headers = <String, String>{
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      };

      // 1. Averías nuevas para Mantenimiento
      if (user.hasPermission(AppPermissions.breakdownManage)) {
        await _checkBreakdowns(baseUrl, headers, prefs, notifications);
      }

      // 2. OTs (asignadas, reprogramadas o pendientes de revisión)
      if (user.hasPermission(AppPermissions.workOrderView) ||
          user.hasPermission(AppPermissions.workOrderExecute) ||
          user.hasPermission(AppPermissions.workOrderApprove) ||
          user.hasPermission(AppPermissions.workOrderApproveQuality)) {
        await _checkWorkOrders(
          baseUrl,
          headers,
          prefs,
          notifications,
          displayName: user.displayName ?? user.username,
          username: user.username,
          canReview: user.hasPermission(AppPermissions.workOrderApprove) ||
              user.hasPermission(AppPermissions.workOrderApproveQuality),
        );
      }

      // 3. Planes preventivos (7 días antes o vencidos/hoy)
      if (user.hasPermission(AppPermissions.preventiveView) ||
          user.hasPermission(AppPermissions.preventiveManage)) {
        await _checkPreventives(baseUrl, headers, prefs, notifications);
      }

      // 4. Solicitudes de baja para Gerencia
      if (user.hasPermission(AppPermissions.assetDeleteApprove)) {
        await _checkDeletionRequests(baseUrl, headers, prefs, notifications);
      }
    } catch (e) {
      debugPrint('BackgroundNotificationWorker error: $e');
    }
    return true;
  });
}

Future<List<Map<String, dynamic>>> _getList(
  String baseUrl,
  String path,
  Map<String, String> headers,
) async {
  final uri = Uri.parse('$baseUrl$path');
  final res = await http
      .get(uri, headers: headers)
      .timeout(const Duration(seconds: 10));
  if (res.statusCode < 200 || res.statusCode >= 300) return const [];
  final decoded = jsonDecode(res.body);
  if (decoded is List) {
    return decoded.whereType<Map<String, dynamic>>().toList();
  }
  return const [];
}

Future<void> _checkBreakdowns(
  String baseUrl,
  Map<String, String> headers,
  SharedPreferences prefs,
  LocalNotificationService notifications,
) async {
  final rows = await _getList(baseUrl, ApiEndpoints.openBreakdownReports, headers);
  final seen = (prefs.getStringList('bg_seen_breakdowns') ?? []).toSet();
  final current = <String>{};
  for (final r in rows) {
    final status = (r['Status'] ?? r['Estado'] ?? r['status'] ?? '').toString();
    if (status != 'reported') continue;
    final id = (r['ReporteId'] ?? r['ReportId'] ?? r['id'] ?? '').toString();
    if (id.isEmpty) continue;
    current.add(id);
    if (!seen.contains(id)) {
      await notifications.showBreakdownNotification(
        reportId: id,
        assetId: (r['CodigoActivo'] ?? r['AssetCode'] ?? '').toString(),
        assetName: (r['NombreActivo'] ?? r['AssetName'] ?? '').toString(),
        reportedBy: (r['ReportadoPorNombreUsuario'] ?? r['ReportedByUserName'] ?? '').toString(),
        areaId: (r['AreaId'] ?? r['areaId'])?.toString(),
      );
    }
  }
  await prefs.setStringList('bg_seen_breakdowns', current.toList());
}

Future<void> _checkWorkOrders(
  String baseUrl,
  Map<String, String> headers,
  SharedPreferences prefs,
  LocalNotificationService notifications, {
  required String displayName,
  required String username,
  required bool canReview,
}) async {
  final rows = await _getList(baseUrl, ApiEndpoints.openWorkOrders, headers);
  final seen = (prefs.getStringList('bg_seen_wo_events') ?? []).toSet();
  final nextSeen = <String>{};
  final dn = displayName.trim().toLowerCase();
  final un = username.trim().toLowerCase();

  for (final wo in rows) {
    final id = (wo['OrdenTrabajoId'] ?? wo['WorkOrderId'] ?? wo['id'] ?? '').toString();
    if (id.isEmpty) continue;
    final status = (wo['Estado'] ?? wo['Status'] ?? wo['status'] ?? '').toString();
    final assignedTo = (wo['AsignadoA'] ?? wo['AssignedTo'] ?? wo['assignedTo'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final assetName = (wo['NombreActivo'] ?? wo['AssetName'] ?? '').toString();
    final isMine = assignedTo.isNotEmpty &&
        ((dn.isNotEmpty && assignedTo.contains(dn)) ||
            (un.isNotEmpty && assignedTo.contains(un)));

    final eventKey = '$id:$status:$assignedTo';
    nextSeen.add(eventKey);
    if (seen.contains(eventKey)) continue;

    if (canReview && status == 'reviewPending') {
      await notifications.showWorkOrderLifecycleNotification(
        orderId: id,
        title: '✍️ OT Pendiente de Revisión: $id',
        body: '$assetName lista para revisión y firma.',
      );
    } else if (isMine && status == 'rescheduled') {
      await notifications.showWorkOrderLifecycleNotification(
        orderId: id,
        title: '📅 OT Reprogramada: $id',
        body: 'La OT $id ($assetName) fue reprogramada.',
      );
    } else if (isMine && (status == 'pending' || status == 'inProgress')) {
      await notifications.showWorkOrderLifecycleNotification(
        orderId: id,
        title: '🛠️ OT Asignada: $id',
        body: 'Se te asignó la OT $id en $assetName.',
      );
    }
  }
  await prefs.setStringList('bg_seen_wo_events', nextSeen.toList());
}

Future<void> _checkPreventives(
  String baseUrl,
  Map<String, String> headers,
  SharedPreferences prefs,
  LocalNotificationService notifications,
) async {
  final rows = await _getList(baseUrl, ApiEndpoints.preventiveSchedules, headers);
  final openOts = await _getList(baseUrl, ApiEndpoints.openWorkOrders, headers);
  final plansWithOpenOt = <String>{};
  for (final wo in openOts) {
    final planId = (wo['PlanPreventivoId'] ?? wo['preventiveScheduleId'] ?? '').toString();
    final st = (wo['Estado'] ?? wo['Status'] ?? wo['status'] ?? '').toString();
    if (planId.isNotEmpty &&
        (st == 'pending' ||
            st == 'inProgress' ||
            st == 'paused' ||
            st == 'reviewPending' ||
            st == 'rescheduled')) {
      plansWithOpenOt.add(planId);
    }
  }

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final todayKey =
      '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

  for (final s in rows) {
    final status = (s['Estado'] ?? s['Status'] ?? s['status'] ?? '').toString();
    if (status != 'active') continue;
    final id = (s['PlanId'] ?? s['id'] ?? '').toString();
    if (id.isEmpty || plansWithOpenOt.contains(id)) continue;
    final dueRaw = (s['ProximaFecha'] ?? s['NextDueDate'] ?? s['nextDueDate'])?.toString();
    final due = dueRaw != null ? DateTime.tryParse(dueRaw) : null;
    if (due == null) continue;

    final dueDay = DateTime(due.year, due.month, due.day);
    final diffDays = dueDay.difference(today).inDays;
    final dueKey =
        '${dueDay.year}-${dueDay.month.toString().padLeft(2, '0')}-${dueDay.day.toString().padLeft(2, '0')}';
    final title = (s['Titulo'] ?? s['Title'] ?? id).toString();
    final asset = (s['NombreActivo'] ?? s['AssetName'] ?? '').toString();

    if (diffDays > 0 && diffDays <= 7) {
      final prefKey = 'pm_7d_${id}_$dueKey';
      if (!(prefs.getBool(prefKey) ?? false)) {
        await prefs.setBool(prefKey, true);
        await notifications.showPreventiveReminderNotification(
          scheduleId: id,
          title: '📅 Preventivo en $diffDays día(s): $id',
          body: '$title ($asset) programado en $diffDays día(s).',
        );
      }
    } else if (diffDays <= 0) {
      final prefKey = 'pm_due_${id}_$todayKey';
      if (!(prefs.getBool(prefKey) ?? false)) {
        await prefs.setBool(prefKey, true);
        await notifications.showPreventiveReminderNotification(
          scheduleId: id,
          title: diffDays == 0 ? '⏰ Preventivo Vence Hoy: $id' : '🚨 Preventivo Vencido: $id',
          body: '$title ($asset) requiere atención inmediata.',
        );
      }
    }
  }
}

Future<void> _checkDeletionRequests(
  String baseUrl,
  Map<String, String> headers,
  SharedPreferences prefs,
  LocalNotificationService notifications,
) async {
  final rows = await _getList(baseUrl, ApiEndpoints.pendingDeletionRequests, headers);
  final seen = (prefs.getStringList('bg_seen_del_reqs') ?? []).toSet();
  final current = <String>{};
  for (final r in rows) {
    final id = (r['SolicitudId'] ?? r['RequestId'] ?? r['id'] ?? '').toString();
    if (id.isEmpty) continue;
    current.add(id);
    if (!seen.contains(id)) {
      await notifications.showAssetDeletionRequestNotification(
        requestId: id,
        assetCode: (r['CodigoActivo'] ?? r['AssetCode'] ?? '').toString(),
        assetName: (r['NombreActivo'] ?? r['AssetName'] ?? '').toString(),
      );
    }
  }
  await prefs.setStringList('bg_seen_del_reqs', current.toList());
}

class BackgroundNotificationWorker {
  static Future<void> initializeAndRegister() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Workmanager().initialize(callbackDispatcher);
      await Workmanager().registerPeriodicTask(
        _bgTaskUniqueName,
        _bgTaskName,
        frequency: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (e) {
      debugPrint('BackgroundNotificationWorker register error: $e');
    }
  }
}

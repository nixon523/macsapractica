import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../work_orders/domain/entities/work_order.dart';
import '../../../work_orders/domain/repositories/work_order_repository.dart';
import '../../domain/entities/preventive_schedule.dart';
import '../../domain/repositories/preventive_schedule_repository.dart';

enum PreventiveAlertKind { dueIn7Days, overdueOrDueToday }

class PreventiveAlert {
  const PreventiveAlert({
    required this.schedule,
    required this.kind,
    required this.daysRemaining,
  });

  final PreventiveSchedule schedule;
  final PreventiveAlertKind kind;
  final int daysRemaining;
}

/// Alerta diaria de planes preventivos próximos a vencer (7 días antes)
/// y planes vencidos o que vencen hoy (una vez por día para no saturar).
class PreventiveAlertsViewModel extends ChangeNotifier {
  PreventiveAlertsViewModel({
    PreventiveScheduleRepository? repository,
    WorkOrderRepository? workOrderRepository,
    Duration pollInterval = const Duration(minutes: 5),
  })  : _repository = repository,
        _workOrderRepository = workOrderRepository,
        _pollInterval = pollInterval;

  final PreventiveScheduleRepository? _repository;
  final WorkOrderRepository? _workOrderRepository;
  final Duration _pollInterval;

  Timer? _timer;
  final List<PreventiveAlert> _pendingQueue = [];
  bool _isChecking = false;

  PreventiveAlert? get latestAlert =>
      _pendingQueue.isNotEmpty ? _pendingQueue.first : null;

  bool get isListening => _timer != null;

  void start() {
    if (_timer != null) return;
    if (_repository == null) return;
    checkNow();
    _timer = Timer.periodic(_pollInterval, (_) => checkNow());
  }

  Future<void> checkNow() async {
    if (_isChecking || _repository == null) return;
    _isChecking = true;
    try {
      final schedules = await _repository.getAllSchedules();
      final plansWithOpenOt = <String>{};
      if (_workOrderRepository != null) {
        try {
          final openOts = await _workOrderRepository.getOpenWorkOrders();
          for (final wo in openOts) {
            final planId = wo.preventiveScheduleId;
            final isOpen = wo.status == WorkOrderStatus.pending ||
                wo.status == WorkOrderStatus.inProgress ||
                wo.status == WorkOrderStatus.paused ||
                wo.status == WorkOrderStatus.reviewPending ||
                wo.status == WorkOrderStatus.rescheduled;
            if (planId != null && planId.isNotEmpty && isOpen) {
              plansWithOpenOt.add(planId);
            }
          }
        } catch (_) {}
      }
      await _evaluateSchedules(schedules, plansWithOpenOt: plansWithOpenOt);
    } catch (e) {
      debugPrint('PreventiveAlertsViewModel error: $e');
    } finally {
      _isChecking = false;
    }
  }

  Future<void> _evaluateSchedules(
    List<PreventiveSchedule> schedules, {
    Set<String> plansWithOpenOt = const {},
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayKey =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

    bool added = false;
    for (final s in schedules) {
      if (s.status != ScheduleStatus.active) continue;
      // Si ya se generó una OT preventiva en curso, detener el recordatorio
      if (plansWithOpenOt.contains(s.id)) continue;

      final dueDay = DateTime(
        s.nextDate.year,
        s.nextDate.month,
        s.nextDate.day,
      );
      final diffDays = dueDay.difference(today).inDays;
      final dueKey =
          '${dueDay.year}-${dueDay.month.toString().padLeft(2, '0')}-${dueDay.day.toString().padLeft(2, '0')}';

      if (diffDays > 0 && diffDays <= 7) {
        final prefKey = 'pm_7d_${s.id}_$dueKey';
        if (!(prefs.getBool(prefKey) ?? false)) {
          await prefs.setBool(prefKey, true);
          _pendingQueue.add(
            PreventiveAlert(
              schedule: s,
              kind: PreventiveAlertKind.dueIn7Days,
              daysRemaining: diffDays,
            ),
          );
          added = true;
        }
      } else if (diffDays <= 0) {
        final prefKey = 'pm_due_${s.id}_$todayKey';
        if (!(prefs.getBool(prefKey) ?? false)) {
          await prefs.setBool(prefKey, true);
          _pendingQueue.add(
            PreventiveAlert(
              schedule: s,
              kind: PreventiveAlertKind.overdueOrDueToday,
              daysRemaining: diffDays,
            ),
          );
          added = true;
        }
      }
    }

    if (added) {
      _notifySafely();
    }
  }

  PreventiveAlert? consumeLatestAlert() {
    if (_pendingQueue.isEmpty) return null;
    return _pendingQueue.removeAt(0);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _pendingQueue.clear();
  }

  void _notifySafely() {
    try {
      final binding = WidgetsBinding.instance;
      if (binding.schedulerPhase != SchedulerPhase.idle) {
        binding.addPostFrameCallback((_) => notifyListeners());
        return;
      }
    } catch (_) {}
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../domain/entities/work_order.dart';
import '../../domain/repositories/work_order_repository.dart';

enum WorkOrderAlertKind {
  highPriorityNew,
  assignedToMe,
  rescheduledForMe,
  reviewPending,
  preventiveCreated,
}

class WorkOrderLifecycleAlert {
  const WorkOrderLifecycleAlert({
    required this.order,
    required this.kind,
  });

  final WorkOrder order;
  final WorkOrderAlertKind kind;
}

/// Alerta en tiempo real de OTs en todo su ciclo:
/// - OTs de **alta prioridad** nuevas (estado `pending`).
/// - OTs asignadas o reprogramadas para el técnico actual.
/// - OTs enviadas a revisión (`reviewPending`) para Jefe/Calidad.
/// - OTs con `scheduledDate` ya vencida.
class WorkOrderAlertsViewModel extends ChangeNotifier {
  WorkOrderAlertsViewModel({
    WorkOrderRepository? repository,
    Duration pollInterval = const Duration(seconds: 10),
  })  : _repository = repository,
        _pollInterval = pollInterval;

  final WorkOrderRepository? _repository;
  final Duration _pollInterval;

  Timer? _timer;
  final Set<String> _knownOrderIds = {};
  final Map<String, WorkOrderStatus> _knownStatuses = {};
  final Map<String, String?> _knownAssignees = {};
  bool _initialized = false;
  int _pendingHighPriorityCount = 0;
  int _overdueCount = 0;
  int _totalOpenCount = 0;
  WorkOrder? _latestAlert;
  WorkOrderLifecycleAlert? _latestLifecycleAlert;

  String? _currentDisplayName;
  String? _currentUsername;
  bool _canReviewWorkOrders = false;
  bool _canManageWorkOrders = false;

  void configureUserContext({
    String? displayName,
    String? username,
    bool canReviewWorkOrders = false,
    bool canManageWorkOrders = false,
  }) {
    _currentDisplayName = displayName?.trim().toLowerCase();
    _currentUsername = username?.trim().toLowerCase();
    _canReviewWorkOrders = canReviewWorkOrders;
    _canManageWorkOrders = canManageWorkOrders;
  }

  bool _isAssignedToCurrentUser(String? assignedTo) {
    if (assignedTo == null || assignedTo.trim().isEmpty) return false;
    final norm = assignedTo.trim().toLowerCase();
    if (_currentDisplayName != null &&
        _currentDisplayName!.isNotEmpty &&
        (norm == _currentDisplayName || norm.contains(_currentDisplayName!))) {
      return true;
    }
    if (_currentUsername != null &&
        _currentUsername!.isNotEmpty &&
        (norm == _currentUsername || norm.contains(_currentUsername!))) {
      return true;
    }
    return false;
  }

  /// OTs abiertas de alta prioridad.
  int get pendingHighPriorityCount => _pendingHighPriorityCount;

  /// OTs abiertas cuya fecha programada ya pasó.
  int get overdueCount => _overdueCount;

  /// Total de OTs abiertas (pending + inProgress).
  int get totalOpenCount => _totalOpenCount;

  /// Badge para el sidebar: total de OTs abiertas (pendientes y en progreso).
  int get badgeCount => _totalOpenCount;

  /// Alerta nueva sin consumir.
  WorkOrder? get latestAlert => _latestAlert;

  /// Alerta de ciclo de vida de OT sin consumir.
  WorkOrderLifecycleAlert? get latestLifecycleAlert => _latestLifecycleAlert;

  bool get isListening => _timer != null;

  /// Inicia el polling. No hace nada si ya está activo o sin repo.
  void start() {
    if (_timer != null) return;
    final repo = _repository;
    if (repo == null) return;

    _poll();
    _timer = Timer.periodic(_pollInterval, (_) => _poll());
  }

  /// Fuerza una consulta inmediata para refrescar el contador de OTs.
  Future<void> refresh() async {
    await _poll();
  }

  Future<void> _poll() async {
    try {
      final openOrders = await _repository?.getOpenWorkOrders() ?? [];
      final tracked = openOrders
          .where((o) =>
              o.status == WorkOrderStatus.pending ||
              o.status == WorkOrderStatus.inProgress ||
              o.status == WorkOrderStatus.paused ||
              o.status == WorkOrderStatus.reviewPending ||
              o.status == WorkOrderStatus.rescheduled)
          .toList();
      processSnapshot(tracked);
    } catch (error) {
      debugPrint('WorkOrderAlertsViewModel error: $error');
    }
  }

  /// Detiene la escucha y reinicia el estado.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _knownOrderIds.clear();
    _knownStatuses.clear();
    _knownAssignees.clear();
    _initialized = false;
    _pendingHighPriorityCount = 0;
    _overdueCount = 0;
    _totalOpenCount = 0;
    _latestAlert = null;
    _latestLifecycleAlert = null;
    _notifySafely();
  }

  /// Actualiza contadores y detecta OTs nuevas de alta prioridad o vencidas.
  @visibleForTesting
  void processSnapshot(List<WorkOrder> orders) {
    final isFirst = !_initialized;
    _initialized = true;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final ids = {for (final o in orders) o.id};

    if (isFirst) {
      _knownOrderIds
        ..clear()
        ..addAll(ids);
      _knownStatuses.clear();
      _knownAssignees.clear();
      for (final o in orders) {
        _knownStatuses[o.id] = o.status;
        _knownAssignees[o.id] = o.assignedTo;
      }
    } else {
      // Detecta OTs nuevas de alta prioridad (compatibilidad)
      final newHighPriority = orders
          .where(
            (o) =>
                !_knownOrderIds.contains(o.id) &&
                o.priority == WorkOrderPriority.high,
          )
          .toList();

      if (_latestAlert == null && newHighPriority.isNotEmpty) {
        _latestAlert = newHighPriority.first;
      }

      // Detecta eventos del ciclo de vida
      for (final o in orders) {
        final isNew = !_knownOrderIds.contains(o.id);
        final prevStatus = _knownStatuses[o.id];
        final prevAssignee = _knownAssignees[o.id];
        final assignedToMe = _isAssignedToCurrentUser(o.assignedTo);

        if (_latestLifecycleAlert == null) {
          if (assignedToMe &&
              (isNew || prevAssignee != o.assignedTo) &&
              (o.status == WorkOrderStatus.pending ||
                  o.status == WorkOrderStatus.inProgress)) {
            _latestLifecycleAlert = WorkOrderLifecycleAlert(
              order: o,
              kind: WorkOrderAlertKind.assignedToMe,
            );
          } else if (assignedToMe &&
              prevStatus != WorkOrderStatus.rescheduled &&
              o.status == WorkOrderStatus.rescheduled) {
            _latestLifecycleAlert = WorkOrderLifecycleAlert(
              order: o,
              kind: WorkOrderAlertKind.rescheduledForMe,
            );
          } else if ((_canReviewWorkOrders || _canManageWorkOrders) &&
              prevStatus != WorkOrderStatus.reviewPending &&
              o.status == WorkOrderStatus.reviewPending) {
            _latestLifecycleAlert = WorkOrderLifecycleAlert(
              order: o,
              kind: WorkOrderAlertKind.reviewPending,
            );
          } else if (_canManageWorkOrders &&
              isNew &&
              o.preventiveScheduleId != null &&
              o.preventiveScheduleId!.isNotEmpty) {
            _latestLifecycleAlert = WorkOrderLifecycleAlert(
              order: o,
              kind: WorkOrderAlertKind.preventiveCreated,
            );
          } else if (_canManageWorkOrders &&
              isNew &&
              o.priority == WorkOrderPriority.high) {
            _latestLifecycleAlert = WorkOrderLifecycleAlert(
              order: o,
              kind: WorkOrderAlertKind.highPriorityNew,
            );
          }
        }

        _knownStatuses[o.id] = o.status;
        _knownAssignees[o.id] = o.assignedTo;
      }

      _knownOrderIds.addAll(ids);
    }

    // Conteo de alta prioridad abierta
    _pendingHighPriorityCount = orders
        .where((o) =>
            o.priority == WorkOrderPriority.high &&
            (o.status == WorkOrderStatus.pending ||
                o.status == WorkOrderStatus.inProgress))
        .length;

    // Conteo de OTs con fecha vencida (scheduledDate < hoy)
    _overdueCount = orders.where((o) {
      if (o.status != WorkOrderStatus.pending &&
          o.status != WorkOrderStatus.inProgress) {
        return false;
      }
      final scheduled = o.scheduledDate;
      if (scheduled == null) return false;
      final scheduledDay =
          DateTime(scheduled.year, scheduled.month, scheduled.day);
      return scheduledDay.isBefore(today);
    }).length;

    _totalOpenCount = orders
        .where((o) =>
            o.status == WorkOrderStatus.pending ||
            o.status == WorkOrderStatus.inProgress)
        .length;

    _notifySafely();
  }

  void _notifySafely() {
    try {
      final binding = WidgetsBinding.instance;
      if (binding.schedulerPhase != SchedulerPhase.idle) {
        binding.addPostFrameCallback((_) {
          notifyListeners();
        });
        return;
      }
    } catch (_) {
      // Entorno de pruebas sin binding inicializado
    }
    notifyListeners();
  }

  /// Consume la alerta pendiente y devuelve la OT que la originó.
  WorkOrder? consumeLatestAlert() {
    final order = _latestAlert;
    _latestAlert = null;
    return order;
  }

  /// Consume la alerta de ciclo de vida pendiente.
  WorkOrderLifecycleAlert? consumeLatestLifecycleAlert() {
    final alert = _latestLifecycleAlert;
    _latestLifecycleAlert = null;
    return alert;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

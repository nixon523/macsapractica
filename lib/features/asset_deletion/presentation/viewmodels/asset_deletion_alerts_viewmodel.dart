import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../domain/entities/asset_delete_request.dart';
import '../../domain/repositories/asset_delete_repository.dart';

/// Alerta en tiempo real para Gerencia cuando ingresa una solicitud de baja
/// de activo (o depuración de registro transferido).
class AssetDeletionAlertsViewModel extends ChangeNotifier {
  AssetDeletionAlertsViewModel({
    AssetDeleteRepository? repository,
    Duration pollInterval = const Duration(seconds: 15),
  })  : _repository = repository,
        _pollInterval = pollInterval;

  final AssetDeleteRepository? _repository;
  final Duration _pollInterval;

  Timer? _timer;
  final Set<String> _knownIds = {};
  bool _initialized = false;
  int _pendingCount = 0;
  AssetDeleteRequest? _latestRequest;

  int get pendingCount => _pendingCount;
  AssetDeleteRequest? get latestRequest => _latestRequest;
  bool get isListening => _timer != null;

  void start() {
    if (_timer != null) return;
    if (_repository == null) return;
    _poll();
    _timer = Timer.periodic(_pollInterval, (_) => _poll());
  }

  Future<void> refresh() => _poll();

  Future<void> _poll() async {
    try {
      final list = await _repository?.getPendingRequests() ?? [];
      final ids = {for (final r in list) r.id};
      if (!_initialized) {
        _initialized = true;
        _knownIds
          ..clear()
          ..addAll(ids);
      } else {
        final newOnes = list.where((r) => !_knownIds.contains(r.id)).toList();
        _knownIds.addAll(ids);
        if (_latestRequest == null && newOnes.isNotEmpty) {
          _latestRequest = newOnes.first;
        }
      }
      _pendingCount = list.length;
      _notifySafely();
    } catch (e) {
      debugPrint('AssetDeletionAlertsViewModel error: $e');
    }
  }

  AssetDeleteRequest? consumeLatestRequest() {
    final req = _latestRequest;
    _latestRequest = null;
    return req;
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _knownIds.clear();
    _initialized = false;
    _pendingCount = 0;
    _latestRequest = null;
    _notifySafely();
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

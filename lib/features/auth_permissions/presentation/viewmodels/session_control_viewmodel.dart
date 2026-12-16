import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/user_session_overview.dart';
import '../../domain/usecases/force_close_session_usecase.dart';
import '../../domain/usecases/get_session_control_overview_usecase.dart';

enum SessionPeriodPreset {
  today,
  last7Days,
  thisMonth,
  all,
  custom;

  String get label => switch (this) {
    SessionPeriodPreset.today => 'Hoy',
    SessionPeriodPreset.last7Days => '7 días',
    SessionPeriodPreset.thisMonth => 'Este mes',
    SessionPeriodPreset.all => 'Todo',
    SessionPeriodPreset.custom => 'Rango',
  };
}

enum SessionHistoryFilter {
  all,
  active,
  closed;

  String get label => switch (this) {
    SessionHistoryFilter.all => 'Todas',
    SessionHistoryFilter.active => 'Activas',
    SessionHistoryFilter.closed => 'Cerradas',
  };
}

class SessionControlViewModel extends ChangeNotifier {
  SessionControlViewModel({
    required this.getOverviewUseCase,
    required this.forceCloseSessionUseCase,
    this.pollInterval = const Duration(seconds: 15),
  });

  final GetSessionControlOverviewUseCase getOverviewUseCase;
  final ForceCloseSessionUseCase forceCloseSessionUseCase;
  final Duration pollInterval;

  SessionControlOverview _overview = SessionControlOverview.empty;
  SessionControlOverview get overview => _overview;

  SessionPeriodPreset _periodPreset = SessionPeriodPreset.thisMonth;
  SessionPeriodPreset get periodPreset => _periodPreset;

  DateTime? _customStart;
  DateTime? get customStart => _customStart;

  DateTime? _customEnd;
  DateTime? get customEnd => _customEnd;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  SessionHistoryFilter _historyFilter = SessionHistoryFilter.all;
  SessionHistoryFilter get historyFilter => _historyFilter;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  final Set<int> _closingSessionIds = {};
  bool isClosingSession(int sessionId) =>
      _closingSessionIds.contains(sessionId);

  String _errorMessage = '';
  String get errorMessage => _errorMessage;

  DateTime? _lastUpdatedAt;
  DateTime? get lastUpdatedAt => _lastUpdatedAt;

  Timer? _pollTimer;

  (DateTime?, DateTime?) _resolveDateBounds() {
    final now = DateTime.now();
    return switch (_periodPreset) {
      SessionPeriodPreset.today => (
        DateTime(now.year, now.month, now.day),
        DateTime(now.year, now.month, now.day, 23, 59, 59, 999),
      ),
      SessionPeriodPreset.last7Days => (
        DateTime(now.year, now.month, now.day).subtract(
          const Duration(days: 6),
        ),
        DateTime(now.year, now.month, now.day, 23, 59, 59, 999),
      ),
      SessionPeriodPreset.thisMonth => (
        DateTime(now.year, now.month, 1),
        DateTime(now.year, now.month, now.day, 23, 59, 59, 999),
      ),
      SessionPeriodPreset.all => (null, null),
      SessionPeriodPreset.custom => (
        _customStart != null
            ? DateTime(
                _customStart!.year,
                _customStart!.month,
                _customStart!.day,
              )
            : null,
        _customEnd != null
            ? DateTime(
                _customEnd!.year,
                _customEnd!.month,
                _customEnd!.day,
                23,
                59,
                59,
                999,
              )
            : null,
      ),
    };
  }

  List<UserSessionRecord> get filteredActiveSessions {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _overview.activeSessions;
    return _overview.activeSessions.where((s) => _matchesRecord(s, q)).toList();
  }

  List<UserUsageStat> get filteredUsageRanking {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _overview.userUsageRanking;
    return _overview.userUsageRanking.where((u) {
      return u.effectiveName.toLowerCase().contains(q) ||
          u.username.toLowerCase().contains(q) ||
          (u.roleName ?? u.roleCode).toLowerCase().contains(q);
    }).toList();
  }

  List<UserSessionRecord> get filteredSessionHistory {
    final q = _searchQuery.trim().toLowerCase();
    return _overview.sessionHistory.where((s) {
      final matchesStatus = switch (_historyFilter) {
        SessionHistoryFilter.all => true,
        SessionHistoryFilter.active => s.isActive,
        SessionHistoryFilter.closed => !s.isActive,
      };
      if (!matchesStatus) return false;
      if (q.isEmpty) return true;
      return _matchesRecord(s, q);
    }).toList();
  }

  bool _matchesRecord(UserSessionRecord s, String q) {
    return s.effectiveName.toLowerCase().contains(q) ||
        s.username.toLowerCase().contains(q) ||
        (s.roleName ?? s.roleCode).toLowerCase().contains(q) ||
        (s.ipAddress ?? '').toLowerCase().contains(q) ||
        s.deviceSummary.toLowerCase().contains(q) ||
        s.closeReasonLabel.toLowerCase().contains(q);
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void setHistoryFilter(SessionHistoryFilter filter) {
    if (_historyFilter == filter) return;
    _historyFilter = filter;
    notifyListeners();
  }

  Future<void> setPeriodPreset(SessionPeriodPreset preset) async {
    if (_periodPreset == preset && preset != SessionPeriodPreset.custom) return;
    _periodPreset = preset;
    notifyListeners();
    await load();
  }

  Future<void> setCustomRange(DateTime start, DateTime end) async {
    _periodPreset = SessionPeriodPreset.custom;
    _customStart = start;
    _customEnd = end;
    notifyListeners();
    await load();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      _isLoading = true;
      _errorMessage = '';
      notifyListeners();
    }

    try {
      final (start, end) = _resolveDateBounds();
      _overview = await getOverviewUseCase(startDate: start, endDate: end);
      _lastUpdatedAt = DateTime.now();
      _errorMessage = '';
    } catch (e) {
      if (!silent) {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> forceClose(int sessionId) async {
    _closingSessionIds.add(sessionId);
    notifyListeners();
    try {
      final closed = await forceCloseSessionUseCase(sessionId);
      await load(silent: true);
      return closed;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    } finally {
      _closingSessionIds.remove(sessionId);
      notifyListeners();
    }
  }

  void startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(pollInterval, (_) => load(silent: true));
  }

  void stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  @override
  void dispose() {
    stopPolling();
    super.dispose();
  }
}

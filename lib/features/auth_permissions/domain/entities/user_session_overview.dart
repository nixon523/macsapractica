enum SessionPresence {
  online,
  idle,
  closed,
  offline;

  static SessionPresence fromCode(String? raw, {bool isActive = false}) {
    switch (raw?.trim().toLowerCase()) {
      case 'online':
        return SessionPresence.online;
      case 'idle':
        return SessionPresence.idle;
      case 'closed':
        return SessionPresence.closed;
      case 'offline':
        return SessionPresence.offline;
      default:
        return isActive ? SessionPresence.online : SessionPresence.closed;
    }
  }

  String get label => switch (this) {
    SessionPresence.online => 'En línea',
    SessionPresence.idle => 'Ausente',
    SessionPresence.closed => 'Finalizada',
    SessionPresence.offline => 'Desconectado',
  };
}

class UserSessionRecord {
  const UserSessionRecord({
    required this.sessionId,
    required this.userId,
    required this.username,
    required this.displayName,
    required this.roleCode,
    this.roleName,
    this.ipAddress,
    this.userAgent,
    required this.createdAt,
    required this.lastActivityAt,
    this.closedAt,
    required this.isActive,
    this.isCurrentSession = false,
    required this.presence,
    this.closeReason,
    required this.durationMinutes,
    this.idleSeconds = 0,
  });

  final int sessionId;
  final int userId;
  final String username;
  final String displayName;
  final String roleCode;
  final String? roleName;
  final String? ipAddress;
  final String? userAgent;
  final DateTime createdAt;
  final DateTime lastActivityAt;
  final DateTime? closedAt;
  final bool isActive;
  final bool isCurrentSession;
  final SessionPresence presence;
  final String? closeReason;
  final int durationMinutes;
  final int idleSeconds;

  String get effectiveName =>
      displayName.trim().isNotEmpty ? displayName.trim() : username;

  String get deviceSummary {
    final ua = (userAgent ?? '').toLowerCase();
    if (ua.isEmpty) return 'No especificado';
    if (ua.contains('dart') || ua.contains('okhttp')) {
      return 'App Móvil / Escritorio';
    }
    final os = ua.contains('android')
        ? 'Android'
        : ua.contains('iphone') || ua.contains('ipad')
        ? 'iOS'
        : ua.contains('windows')
        ? 'Windows'
        : ua.contains('macintosh') || ua.contains('mac os')
        ? 'macOS'
        : ua.contains('linux')
        ? 'Linux'
        : 'Web';
    final browser = ua.contains('edg/')
        ? 'Edge'
        : ua.contains('chrome/')
        ? 'Chrome'
        : ua.contains('firefox/')
        ? 'Firefox'
        : ua.contains('safari/')
        ? 'Safari'
        : '';
    return browser.isEmpty ? os : '$browser ($os)';
  }

  String get closeReasonLabel {
    if (isActive) return 'Sesión abierta';
    return switch (closeReason?.trim().toLowerCase()) {
      'logout' => 'Cierre voluntario',
      'inactividad' => 'Inactividad (60 min)',
      'desplazada_fifo' => 'Desplazada (máx. 2 sesiones)',
      'forzada_admin' => 'Cerrada por administrador',
      _ => 'Sesión finalizada',
    };
  }
}

class UserUsageStat {
  const UserUsageStat({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.roleCode,
    this.roleName,
    this.disabled = false,
    required this.totalSessions,
    required this.totalUsageMinutes,
    this.lastConnectedAt,
    this.lastActivityAt,
    this.activeSessions = 0,
    required this.presence,
  });

  final int userId;
  final String username;
  final String displayName;
  final String roleCode;
  final String? roleName;
  final bool disabled;
  final int totalSessions;
  final int totalUsageMinutes;
  final DateTime? lastConnectedAt;
  final DateTime? lastActivityAt;
  final int activeSessions;
  final SessionPresence presence;

  String get effectiveName =>
      displayName.trim().isNotEmpty ? displayName.trim() : username;
}

class SessionControlOverview {
  const SessionControlOverview({
    required this.activeSessions,
    required this.userUsageRanking,
    required this.sessionHistory,
  });

  static const empty = SessionControlOverview(
    activeSessions: [],
    userUsageRanking: [],
    sessionHistory: [],
  );

  final List<UserSessionRecord> activeSessions;
  final List<UserUsageStat> userUsageRanking;
  final List<UserSessionRecord> sessionHistory;

  int get onlineCount => activeSessions
      .where((s) => s.presence == SessionPresence.online)
      .length;

  int get idleCount => activeSessions
      .where((s) => s.presence == SessionPresence.idle)
      .length;

  UserUsageStat? get topUser {
    for (final u in userUsageRanking) {
      if (u.totalSessions > 0) return u;
    }
    return null;
  }
}

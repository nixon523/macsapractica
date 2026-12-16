import '../../domain/entities/user_session_overview.dart';

DateTime? _parseUtcDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toLocal();
  final str = raw.toString().trim();
  if (str.isEmpty) return null;
  // SQL Server DATETIME2 sin sufijo Z viene en UTC (SYSUTCDATETIME)
  final hasOffset =
      str.endsWith('Z') ||
      str.endsWith('z') ||
      RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(str);
  final normalized = hasOffset ? str : '${str.replaceFirst(' ', 'T')}Z';
  return DateTime.tryParse(normalized)?.toLocal();
}

int _parseInt(dynamic raw) {
  if (raw == null) return 0;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw.toString()) ?? 0;
}

bool _parseBool(dynamic raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  final s = raw?.toString().toLowerCase();
  return s == 'true' || s == '1';
}

class UserSessionRecordModel extends UserSessionRecord {
  const UserSessionRecordModel({
    required super.sessionId,
    required super.userId,
    required super.username,
    required super.displayName,
    required super.roleCode,
    super.roleName,
    super.ipAddress,
    super.userAgent,
    required super.createdAt,
    required super.lastActivityAt,
    super.closedAt,
    required super.isActive,
    super.isCurrentSession,
    required super.presence,
    super.closeReason,
    required super.durationMinutes,
    super.idleSeconds,
  });

  factory UserSessionRecordModel.fromJson(Map<String, dynamic> json) {
    final isActive = _parseBool(json['Activa'] ?? json['isActive'] ?? true);
    final now = DateTime.now();
    final created =
        _parseUtcDate(json['CreadoEn'] ?? json['createdAt']) ?? now;
    final lastAct =
        _parseUtcDate(json['UltimaActividad'] ?? json['lastActivityAt']) ??
        created;

    return UserSessionRecordModel(
      sessionId: _parseInt(json['SesionId'] ?? json['sessionId']),
      userId: _parseInt(json['UsuarioId'] ?? json['userId']),
      username:
          (json['NombreUsuario'] ?? json['Username'] ?? json['username'] ?? '')
              .toString(),
      displayName:
          (json['NombreCompleto'] ??
                  json['DisplayName'] ??
                  json['displayName'] ??
                  '')
              .toString(),
      roleCode: (json['CodigoRol'] ?? json['roleCode'] ?? '').toString(),
      roleName: (json['NombreRol'] ?? json['roleName'])?.toString(),
      ipAddress: (json['IpOrigen'] ?? json['ipAddress'])?.toString(),
      userAgent: (json['UserAgent'] ?? json['userAgent'])?.toString(),
      createdAt: created,
      lastActivityAt: lastAct,
      closedAt: _parseUtcDate(json['CerradoEn'] ?? json['closedAt']),
      isActive: isActive,
      isCurrentSession: _parseBool(
        json['EsSesionActual'] ?? json['isCurrentSession'],
      ),
      presence: SessionPresence.fromCode(
        (json['EstadoPresencia'] ?? json['presence'])?.toString(),
        isActive: isActive,
      ),
      closeReason: (json['MotivoCierre'] ?? json['closeReason'])?.toString(),
      durationMinutes: _parseInt(
        json['DuracionMinutos'] ??
            json['MinutosConectado'] ??
            json['durationMinutes'],
      ),
      idleSeconds: _parseInt(
        json['SegundosSinActividad'] ?? json['idleSeconds'],
      ),
    );
  }
}

class UserUsageStatModel extends UserUsageStat {
  const UserUsageStatModel({
    required super.userId,
    required super.username,
    required super.displayName,
    required super.roleCode,
    super.roleName,
    super.disabled,
    required super.totalSessions,
    required super.totalUsageMinutes,
    super.lastConnectedAt,
    super.lastActivityAt,
    super.activeSessions,
    required super.presence,
  });

  factory UserUsageStatModel.fromJson(Map<String, dynamic> json) {
    final activeCount = _parseInt(
      json['SesionesActivas'] ?? json['activeSessions'],
    );
    return UserUsageStatModel(
      userId: _parseInt(json['UsuarioId'] ?? json['userId']),
      username:
          (json['NombreUsuario'] ?? json['Username'] ?? json['username'] ?? '')
              .toString(),
      displayName:
          (json['NombreCompleto'] ??
                  json['DisplayName'] ??
                  json['displayName'] ??
                  '')
              .toString(),
      roleCode: (json['CodigoRol'] ?? json['roleCode'] ?? '').toString(),
      roleName: (json['NombreRol'] ?? json['roleName'])?.toString(),
      disabled: _parseBool(json['Deshabilitado'] ?? json['disabled']),
      totalSessions: _parseInt(
        json['TotalSesiones'] ?? json['totalSessions'],
      ),
      totalUsageMinutes: _parseInt(
        json['MinutosUsoTotal'] ?? json['totalUsageMinutes'],
      ),
      lastConnectedAt: _parseUtcDate(
        json['UltimaConexion'] ?? json['lastConnectedAt'],
      ),
      lastActivityAt: _parseUtcDate(
        json['UltimaActividad'] ?? json['lastActivityAt'],
      ),
      activeSessions: activeCount,
      presence: SessionPresence.fromCode(
        (json['EstadoPresencia'] ?? json['presence'] ?? 'offline').toString(),
        isActive: activeCount > 0,
      ),
    );
  }
}

class SessionControlOverviewModel extends SessionControlOverview {
  const SessionControlOverviewModel({
    required super.activeSessions,
    required super.userUsageRanking,
    required super.sessionHistory,
  });

  factory SessionControlOverviewModel.fromJson(Map<String, dynamic> json) {
    final rawActive = json['activeSessions'];
    final rawRanking = json['userUsageRanking'];
    final rawHistory = json['sessionHistory'];

    return SessionControlOverviewModel(
      activeSessions: rawActive is List
          ? rawActive
                .whereType<Map<String, dynamic>>()
                .map(UserSessionRecordModel.fromJson)
                .toList()
          : const [],
      userUsageRanking: rawRanking is List
          ? rawRanking
                .whereType<Map<String, dynamic>>()
                .map(UserUsageStatModel.fromJson)
                .toList()
          : const [],
      sessionHistory: rawHistory is List
          ? rawHistory
                .whereType<Map<String, dynamic>>()
                .map(UserSessionRecordModel.fromJson)
                .toList()
          : const [],
    );
  }
}

import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../error/failures.dart';
import 'network_probe.dart';
import 'session_manager.dart';

/// Cliente HTTP para la API REST de Macsa CMMS.
class ApiClient {
  ApiClient({
    String? baseUrl,
    http.Client? httpClient,
    SessionManager? sessionManager,
  }) : _baseUrl = baseUrl ?? defaultBaseUrl,
       _httpClient = httpClient ?? http.Client(),
       _sessionManager = sessionManager ?? SessionManager.instance;

  final String _baseUrl;
  final http.Client _httpClient;
  final SessionManager _sessionManager;

  static const Duration defaultTimeout = Duration(seconds: 15);
  static const int serverPort = 3000;

  /// =========================================================================
  /// CONFIGURACIÓN DE CONEXIÓN CON EL SERVIDOR DE PRODUCCIÓN
  /// IP interna de tu servidor para compilaciones de producción (Web y APK).
  /// =========================================================================
  static const String serverHost = '192.168.1.15';

  /// Resuelve de forma síncrona la URL base de respaldo según plataforma y modo.
  static String get defaultBaseUrl => resolveSyncBaseUrl(
        isDebug: kDebugMode,
        isWeb: kIsWeb,
        platform: defaultTargetPlatform,
        envApiUrl: const String.fromEnvironment('API_URL'),
        webScheme: kIsWeb ? Uri.base.scheme : 'http',
        webHost: kIsWeb ? Uri.base.host : '',
      );

  @visibleForTesting
  static String resolveSyncBaseUrl({
    required bool isDebug,
    required bool isWeb,
    required TargetPlatform platform,
    String envApiUrl = '',
    String webScheme = 'http',
    String webHost = '',
  }) {
    // 1. Override explícito (--dart-define=API_URL=http://...)
    final trimmedEnv = envApiUrl.trim();
    if (trimmedEnv.isNotEmpty) return trimmedEnv;

    // 2. Modo desarrollo / local (flutter run):
    if (isDebug) {
      if (isWeb) {
        if (webHost.isNotEmpty &&
            webHost != 'localhost' &&
            webHost != '127.0.0.1') {
          final scheme = webScheme.isNotEmpty ? webScheme : 'http';
          return '$scheme://$webHost:$serverPort/api';
        }
        return 'http://localhost:$serverPort/api';
      }
      if (platform == TargetPlatform.android) {
        // 127.0.0.1 funciona por cable USB con `adb reverse tcp:3000 tcp:3000`
        // (resolveDefaultBaseUrl también detecta 10.0.2.2 si se usa emulador).
        return 'http://127.0.0.1:$serverPort/api';
      }
      return 'http://localhost:$serverPort/api';
    }

    // 3. Modo producción (flutter build web --release / flutter build apk --release):
    final cleanHost = serverHost.trim();
    if (cleanHost.isNotEmpty && cleanHost != 'TU_IP_INTERNA_AQUI') {
      return 'http://$cleanHost:$serverPort/api';
    }

    if (isWeb) {
      if (webHost.isNotEmpty &&
          webHost != 'localhost' &&
          webHost != '127.0.0.1') {
        final scheme = webScheme.isNotEmpty ? webScheme : 'http';
        return '$scheme://$webHost:$serverPort/api';
      }
      return 'http://localhost:$serverPort/api';
    }

    if (platform == TargetPlatform.android) {
      return 'http://10.0.2.2:$serverPort/api';
    }

    return 'http://localhost:$serverPort/api';
  }

  /// En desarrollo Android detecta automáticamente si la app corre en:
  /// - Teléfono físico conectado por USB (`adb reverse tcp:3000 tcp:3000` -> 127.0.0.1)
  /// - Emulador Android (`10.0.2.2`)
  /// En producción (!kDebugMode) o si existe `--dart-define=API_URL`, retorna directo.
  static Future<String> resolveDefaultBaseUrl({
    Duration probeTimeout = const Duration(milliseconds: 600),
    @visibleForTesting bool? isDebugOverride,
    @visibleForTesting bool? isWebOverride,
    @visibleForTesting TargetPlatform? platformOverride,
    @visibleForTesting String? envApiUrlOverride,
    @visibleForTesting String? webSchemeOverride,
    @visibleForTesting String? webHostOverride,
    @visibleForTesting Future<bool> Function(String host, int port)? tcpProbe,
  }) async {
    final isDebug = isDebugOverride ?? kDebugMode;
    final isWeb = isWebOverride ?? kIsWeb;
    final platform = platformOverride ?? defaultTargetPlatform;
    final envUrl = envApiUrlOverride ?? const String.fromEnvironment('API_URL');
    final webScheme = webSchemeOverride ?? (kIsWeb ? Uri.base.scheme : 'http');
    final webHost = webHostOverride ?? (kIsWeb ? Uri.base.host : '');

    final fallback = resolveSyncBaseUrl(
      isDebug: isDebug,
      isWeb: isWeb,
      platform: platform,
      envApiUrl: envUrl,
      webScheme: webScheme,
      webHost: webHost,
    );

    if (envUrl.trim().isNotEmpty || !isDebug || isWeb) {
      return fallback;
    }

    if (platform == TargetPlatform.android) {
      final probe =
          tcpProbe ??
          (String host, int port) =>
              canConnectTcpHost(host, port, timeout: probeTimeout);
      final results = await Future.wait<bool>([
        probe('127.0.0.1', serverPort),
        probe('10.0.2.2', serverPort),
      ]);
      if (results[0]) {
        return 'http://127.0.0.1:$serverPort/api';
      }
      if (results[1]) {
        return 'http://10.0.2.2:$serverPort/api';
      }
      return 'http://127.0.0.1:$serverPort/api';
    }

    return fallback;
  }

  String get baseUrl => _baseUrl;

  Map<String, String> _buildHeaders({Map<String, String>? extraHeaders}) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    final token = _sessionManager.token;
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    if (extraHeaders != null) {
      headers.addAll(extraHeaders);
    }
    return headers;
  }

  Uri _buildUri(String path, [Map<String, dynamic>? queryParameters]) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final urlString = '$_baseUrl$cleanPath';
    final uri = Uri.parse(urlString);

    if (queryParameters == null || queryParameters.isEmpty) {
      return uri;
    }

    final queryMap = <String, String>{};
    for (final entry in queryParameters.entries) {
      if (entry.value != null) {
        if (entry.value is DateTime) {
          queryMap[entry.key] = (entry.value as DateTime).toIso8601String();
        } else {
          queryMap[entry.key] = entry.value.toString();
        }
      }
    }

    return uri.replace(queryParameters: queryMap);
  }

  String _buildSocketErrorMessage() {
    if (kDebugMode &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        _baseUrl.contains('127.0.0.1')) {
      return 'No se pudo conectar a la API local ($_baseUrl). '
          'Si usas depuración USB, ejecuta "adb reverse tcp:$serverPort tcp:$serverPort" '
          '(o scripts/run_android_usb.ps1) y verifica que macsa-api esté corriendo.';
    }
    return 'No se pudo establecer conexión con el servidor de la API.';
  }

  Future<dynamic> _executeRequest(
    Future<http.Response> Function() requestFn, {
    bool isUpload = false,
  }) async {
    try {
      final response = await requestFn().timeout(defaultTimeout);
      return _handleResponse(response);
    } on TimeoutException catch (_) {
      throw ServerFailure(
        message: isUpload
            ? 'Tiempo de espera agotado al subir el archivo (15 s). Verifica tu conexión.'
            : 'Tiempo de espera agotado al conectar con el servidor (15 s). Verifica la red o la API.',
      );
    } on SocketException catch (_) {
      throw ServerFailure(message: _buildSocketErrorMessage());
    } on Failure {
      rethrow;
    } catch (e) {
      throw ServerFailure(message: 'Error de red: ${e.toString()}');
    }
  }

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    final uri = _buildUri(path, queryParameters);
    return _executeRequest(
      () => _httpClient.get(uri, headers: _buildHeaders(extraHeaders: headers)),
    );
  }

  Future<dynamic> post(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    final uri = _buildUri(path, queryParameters);
    return _executeRequest(
      () => _httpClient.post(
        uri,
        headers: _buildHeaders(extraHeaders: headers),
        body: body != null ? jsonEncode(body) : null,
      ),
    );
  }

  Future<dynamic> put(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    final uri = _buildUri(path, queryParameters);
    return _executeRequest(
      () => _httpClient.put(
        uri,
        headers: _buildHeaders(extraHeaders: headers),
        body: body != null ? jsonEncode(body) : null,
      ),
    );
  }

  Future<dynamic> patch(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    final uri = _buildUri(path, queryParameters);
    return _executeRequest(
      () => _httpClient.patch(
        uri,
        headers: _buildHeaders(extraHeaders: headers),
        body: body != null ? jsonEncode(body) : null,
      ),
    );
  }

  Future<dynamic> delete(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    final uri = _buildUri(path, queryParameters);
    return _executeRequest(
      () => _httpClient.delete(
        uri,
        headers: _buildHeaders(extraHeaders: headers),
        body: body != null ? jsonEncode(body) : null,
      ),
    );
  }

  /// Sube un archivo mediante multipart/form-data.
  Future<dynamic> postMultipart(
    String path, {
    required List<int> fileBytes,
    required String filename,
    String fieldName = 'image',
    Map<String, String>? fields,
  }) {
    final uri = _buildUri(path);
    return _executeRequest(
      isUpload: true,
      () async {
        final request = http.MultipartRequest('POST', uri);
        final token = _sessionManager.token;
        if (token != null && token.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $token';
        }
        final ext = filename.contains('.')
            ? filename.toLowerCase().split('.').last
            : 'jpg';
        final mediaType = switch (ext) {
          'png' => MediaType('image', 'png'),
          'webp' => MediaType('image', 'webp'),
          'gif' => MediaType('image', 'gif'),
          _ => MediaType('image', 'jpeg'),
        };

        request.files.add(
          http.MultipartFile.fromBytes(
            fieldName,
            fileBytes,
            filename: filename,
            contentType: mediaType,
          ),
        );
        if (fields != null) {
          request.fields.addAll(fields);
        }
        final streamedResponse = await _httpClient.send(request);
        return http.Response.fromStream(streamedResponse);
      },
    );
  }

  /// Notifica al backend la terminación de la sesión para liberar la sesión activa en BD.
  Future<void> logout() async {
    final token = _sessionManager.token;
    if (token == null || token.isEmpty) return;
    try {
      await post('/autenticacion/logout');
    } catch (_) {
      // Ignorar errores de red en logout local
    }
  }

  /// Resuelve la URL absoluta de una imagen a partir de una ruta relativa (/image/...)
  String resolveImageUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http://') ||
        path.startsWith('https://') ||
        path.startsWith('data:')) {
      return path;
    }
    final base = _baseUrl.endsWith('/api')
        ? _baseUrl.substring(0, _baseUrl.length - 4)
        : _baseUrl;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return '$base$cleanPath';
  }

  dynamic _handleResponse(http.Response response) {
    dynamic decodedBody;
    if (response.body.isNotEmpty) {
      try {
        decodedBody = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        decodedBody = response.body;
      }
    }

    final statusCode = response.statusCode;
    if (statusCode >= 200 && statusCode < 300) {
      return decodedBody;
    }

    String errorMessage = 'Error en el servidor ($statusCode)';
    if (decodedBody is Map<String, dynamic>) {
      errorMessage =
          decodedBody['message']?.toString() ??
          decodedBody['error']?.toString() ??
          errorMessage;

      if (decodedBody['errors'] is List) {
        final errList = (decodedBody['errors'] as List)
            .map((e) => e is Map ? (e['msg'] ?? e['message']) : e.toString())
            .whereType<String>()
            .toList();
        if (errList.isNotEmpty) {
          errorMessage = errList.join('. ');
        }
      }
    }

    if (statusCode == 401) {
      if (_sessionManager.isAuthenticated) {
        _sessionManager.notifySessionExpired(errorMessage);
      }
      throw UnauthorizedFailure(message: errorMessage);
    } else if (statusCode == 403 || statusCode == 423) {
      throw ValidationFailure(message: errorMessage);
    } else if (statusCode == 404) {
      throw ValidationFailure(message: errorMessage);
    } else if (statusCode == 409) {
      throw ValidationFailure(message: errorMessage);
    } else if (statusCode == 400 || statusCode == 422) {
      throw ValidationFailure(message: errorMessage);
    } else {
      throw ServerFailure(message: errorMessage);
    }
  }
}

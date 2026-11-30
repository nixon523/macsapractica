import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../error/failures.dart';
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

  /// =========================================================================
  /// CONFIGURACIÓN DE CONEXIÓN CON EL SERVIDOR DE PRODUCCIÓN
  /// IP interna de tu servidor para compilaciones de producción (Web y APK).
  /// =========================================================================
  static const String serverHost = '192.168.1.15';

  static String get defaultBaseUrl {
    // 1. Variable de entorno explícita (ej: flutter run --dart-define=API_URL=http://...)
    const fromEnv = String.fromEnvironment('API_URL');
    if (fromEnv.isNotEmpty) return fromEnv;

    // 2. MODO DESARROLLO / LOCAL (flutter run):
    // Se conecta automáticamente a tu API local en localhost:3000 sin tocar código.
    if (kDebugMode) {
      if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows) {
        return 'http://localhost:3000/api';
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        // En emulador Android, 10.0.2.2 es el alias hacia el localhost del PC
        return 'http://10.0.2.2:3000/api';
      }
      return 'http://localhost:3000/api';
    }

    // 3. MODO PRODUCCIÓN (flutter build web --release / flutter build apk --release):
    // Utiliza automáticamente la IP interna del servidor configurada en serverHost.
    if (serverHost.trim().isNotEmpty && serverHost != 'TU_IP_INTERNA_AQUI') {
      final cleanHost = serverHost.trim();
      return 'http://$cleanHost:3000/api';
    }

    if (kIsWeb) {
      final host = Uri.base.host;
      if (host.isNotEmpty && host != 'localhost' && host != '127.0.0.1') {
        return '${Uri.base.scheme}://$host:3000/api';
      }
      return 'http://localhost:3000/api';
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:3000/api';
    }

    return 'http://localhost:3000/api';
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

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    final uri = _buildUri(path, queryParameters);
    try {
      final response = await _httpClient
          .get(uri, headers: _buildHeaders(extraHeaders: headers))
          .timeout(defaultTimeout);
      return _handleResponse(response);
    } on TimeoutException catch (_) {
      throw const ServerFailure(
        message:
            'Tiempo de espera agotado al conectar con el servidor (15 s). Verifica la red o la API.',
      );
    } on SocketException catch (_) {
      throw const ServerFailure(
        message: 'No se pudo establecer conexión con el servidor de la API.',
      );
    } on Failure {
      rethrow;
    } catch (e) {
      throw ServerFailure(message: 'Error de red: ${e.toString()}');
    }
  }

  Future<dynamic> post(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    final uri = _buildUri(path, queryParameters);
    try {
      final response = await _httpClient
          .post(
            uri,
            headers: _buildHeaders(extraHeaders: headers),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(defaultTimeout);
      return _handleResponse(response);
    } on TimeoutException catch (_) {
      throw const ServerFailure(
        message:
            'Tiempo de espera agotado al conectar con el servidor (15 s). Verifica la red o la API.',
      );
    } on SocketException catch (_) {
      throw const ServerFailure(
        message: 'No se pudo establecer conexión con el servidor de la API.',
      );
    } on Failure {
      rethrow;
    } catch (e) {
      throw ServerFailure(message: 'Error de red: ${e.toString()}');
    }
  }

  Future<dynamic> put(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    final uri = _buildUri(path, queryParameters);
    try {
      final response = await _httpClient
          .put(
            uri,
            headers: _buildHeaders(extraHeaders: headers),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(defaultTimeout);
      return _handleResponse(response);
    } on TimeoutException catch (_) {
      throw const ServerFailure(
        message:
            'Tiempo de espera agotado al conectar con el servidor (15 s). Verifica la red o la API.',
      );
    } on SocketException catch (_) {
      throw const ServerFailure(
        message: 'No se pudo establecer conexión con el servidor de la API.',
      );
    } on Failure {
      rethrow;
    } catch (e) {
      throw ServerFailure(message: 'Error de red: ${e.toString()}');
    }
  }

  Future<dynamic> patch(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    final uri = _buildUri(path, queryParameters);
    try {
      final response = await _httpClient
          .patch(
            uri,
            headers: _buildHeaders(extraHeaders: headers),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(defaultTimeout);
      return _handleResponse(response);
    } on TimeoutException catch (_) {
      throw const ServerFailure(
        message:
            'Tiempo de espera agotado al conectar con el servidor (15 s). Verifica la red o la API.',
      );
    } on SocketException catch (_) {
      throw const ServerFailure(
        message: 'No se pudo establecer conexión con el servidor de la API.',
      );
    } on Failure {
      rethrow;
    } catch (e) {
      throw ServerFailure(message: 'Error de red: ${e.toString()}');
    }
  }

  Future<dynamic> delete(
    String path, {
    dynamic body,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    final uri = _buildUri(path, queryParameters);
    try {
      final response = await _httpClient
          .delete(
            uri,
            headers: _buildHeaders(extraHeaders: headers),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(defaultTimeout);
      return _handleResponse(response);
    } on TimeoutException catch (_) {
      throw const ServerFailure(
        message:
            'Tiempo de espera agotado al conectar con el servidor (15 s). Verifica la red o la API.',
      );
    } on SocketException catch (_) {
      throw const ServerFailure(
        message: 'No se pudo establecer conexión con el servidor de la API.',
      );
    } on Failure {
      rethrow;
    } catch (e) {
      throw ServerFailure(message: 'Error de red: ${e.toString()}');
    }
  }

  /// Sube un archivo mediante multipart/form-data.
  Future<dynamic> postMultipart(
    String path, {
    required List<int> fileBytes,
    required String filename,
    String fieldName = 'image',
    Map<String, String>? fields,
  }) async {
    final uri = _buildUri(path);
    try {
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
      final streamedResponse = await _httpClient
          .send(request)
          .timeout(defaultTimeout);
      final response = await http.Response.fromStream(streamedResponse);
      return _handleResponse(response);
    } on TimeoutException catch (_) {
      throw const ServerFailure(
        message:
            'Tiempo de espera agotado al subir el archivo (15 s). Verifica tu conexión.',
      );
    } on SocketException catch (_) {
      throw const ServerFailure(
        message: 'No se pudo establecer conexión con el servidor de la API.',
      );
    } on Failure {
      rethrow;
    } catch (e) {
      throw ServerFailure(message: 'Error de red: ${e.toString()}');
    }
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
      SessionManager.instance.notifySessionExpired(errorMessage);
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

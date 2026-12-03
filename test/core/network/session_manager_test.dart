import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macsapractica/core/error/failures.dart';
import 'package:macsapractica/core/network/api_client.dart';
import 'package:macsapractica/core/network/session_manager.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/app_user.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/user_role.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SessionManager.instance.clear();
  });

  group('SessionManager & Concurrency', () {
    test('saveSession guarda sesión y notifySessionExpired emite en stream y limpia', () async {
      final user = const AppUser(
        userId: '1',
        username: 'admin',
        displayName: 'Administrador',
        role: UserRole.admin,
      );

      SessionManager.instance.saveSession(token: 'jwt-token-123', user: user);
      expect(SessionManager.instance.isAuthenticated, isTrue);
      expect(SessionManager.instance.token, equals('jwt-token-123'));
      expect(SessionManager.instance.currentUser?.username, equals('admin'));

      String? expiredReason;
      final sub = SessionManager.instance.onSessionExpired.listen((reason) {
        expiredReason = reason;
      });

      SessionManager.instance.notifySessionExpired('Sesión desplazada por otro dispositivo.');

      // Esperar emisión en microtask
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(expiredReason, equals('Sesión desplazada por otro dispositivo.'));
      expect(SessionManager.instance.isAuthenticated, isFalse);
      expect(SessionManager.instance.token, isNull);
      expect(SessionManager.instance.currentUser, isNull);

      await sub.cancel();
    });

    test('clear limpia variables en memoria', () {
      final user = const AppUser(
        userId: '2',
        username: 'supervisor',
        displayName: 'Supervisor Planta',
        role: UserRole.jefe,
      );

      SessionManager.instance.saveSession(token: 'token-abc', user: user);
      expect(SessionManager.instance.isAuthenticated, isTrue);

      SessionManager.instance.clear();
      expect(SessionManager.instance.isAuthenticated, isFalse);
      expect(SessionManager.instance.token, isNull);
      expect(SessionManager.instance.currentUser, isNull);
    });

    test('notifySessionExpired ignora emisiones cuando ya no existe sesión activa', () async {
      final emitted = <String>[];
      final sub = SessionManager.instance.onSessionExpired.listen(emitted.add);

      SessionManager.instance.notifySessionExpired('Token no proporcionado.');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(emitted, isEmpty);
      await sub.cancel();
    });

    test('ApiClient no emite onSessionExpired ante 401 si la sesión ya fue cerrada', () async {
      final emitted = <String>[];
      final sub = SessionManager.instance.onSessionExpired.listen(emitted.add);

      final client = ApiClient(
        baseUrl: 'http://localhost:3000/api',
        sessionManager: SessionManager.instance,
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({'message': 'Token no proporcionado.'}),
            401,
          ),
        ),
      );

      await expectLater(
        () => client.get('/averias'),
        throwsA(isA<UnauthorizedFailure>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(emitted, isEmpty);
      await sub.cancel();
    });
  });
}

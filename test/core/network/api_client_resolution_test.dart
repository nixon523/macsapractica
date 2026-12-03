import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/core/network/api_client.dart';

void main() {
  group('Resolución automática de URL de API (PC, USB, Emulador y Producción)', () {
    test('producción (!isDebug) siempre usa serverHost sin depender de probes', () async {
      final url = await ApiClient.resolveDefaultBaseUrl(
        isDebugOverride: false,
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        tcpProbe: (_, _) async => true,
      );
      expect(url, 'http://${ApiClient.serverHost}:3000/api');
    });

    test('API_URL explícita tiene prioridad absoluta en cualquier entorno', () async {
      final url = await ApiClient.resolveDefaultBaseUrl(
        isDebugOverride: true,
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        envApiUrlOverride: 'http://192.168.1.99:3000/api',
      );
      expect(url, 'http://192.168.1.99:3000/api');
    });

    test('web en desarrollo usa localhost o respeta host de red si no es local', () {
      expect(
        ApiClient.resolveSyncBaseUrl(
          isDebug: true,
          isWeb: true,
          platform: TargetPlatform.windows,
          webHost: 'localhost',
        ),
        'http://localhost:3000/api',
      );
      expect(
        ApiClient.resolveSyncBaseUrl(
          isDebug: true,
          isWeb: true,
          platform: TargetPlatform.windows,
          webScheme: 'http',
          webHost: '192.168.1.46',
        ),
        'http://192.168.1.46:3000/api',
      );
    });

    test('Android debug elige 127.0.0.1 si hay túnel USB (adb reverse)', () async {
      final url = await ApiClient.resolveDefaultBaseUrl(
        isDebugOverride: true,
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        tcpProbe: (host, _) async => host == '127.0.0.1',
      );
      expect(url, 'http://127.0.0.1:3000/api');
    });

    test('Android debug elige 10.0.2.2 si corre en emulador AVD', () async {
      final url = await ApiClient.resolveDefaultBaseUrl(
        isDebugOverride: true,
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        tcpProbe: (host, _) async => host == '10.0.2.2',
      );
      expect(url, 'http://10.0.2.2:3000/api');
    });

    test('Android debug no cae en timeout largo de 10.0.2.2 si ninguno responde', () async {
      final url = await ApiClient.resolveDefaultBaseUrl(
        isDebugOverride: true,
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        tcpProbe: (_, _) async => false,
      );
      expect(url, 'http://127.0.0.1:3000/api');
    });
  });
}

import 'dart:io';

/// Comprueba de forma rápida si un host y puerto TCP aceptan conexiones.
Future<bool> canConnectTcpHost(
  String host,
  int port, {
  Duration timeout = const Duration(milliseconds: 600),
}) async {
  Socket? socket;
  try {
    socket = await Socket.connect(host, port, timeout: timeout);
    return true;
  } catch (_) {
    return false;
  } finally {
    socket?.destroy();
  }
}

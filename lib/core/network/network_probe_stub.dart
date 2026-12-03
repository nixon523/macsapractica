/// Implementación stub para entornos sin sockets TCP directos (Flutter Web).
Future<bool> canConnectTcpHost(
  String host,
  int port, {
  Duration timeout = const Duration(milliseconds: 600),
}) async =>
    false;

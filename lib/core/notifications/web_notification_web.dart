import 'dart:js_interop';
import 'package:web/web.dart' as web;

class WebNotificationHelper {
  static Future<bool?> requestPermission() async {
    try {
      final current = web.Notification.permission;
      if (current == 'granted') return true;
      if (current == 'denied') return false;
      final result = await web.Notification.requestPermission().toDart;
      return result.toDart == 'granted';
    } catch (_) {
      return null;
    }
  }

  static void show({
    required String title,
    required String body,
    String? tag,
  }) {
    try {
      if (web.Notification.permission != 'granted') return;
      web.Notification(
        title,
        web.NotificationOptions(
          body: body,
          tag: tag ?? '',
        ),
      );
    } catch (_) {
      // Silenciar si el navegador bloquea notificaciones fuera de foco/gesto
    }
  }
}

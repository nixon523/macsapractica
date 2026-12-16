import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Controla el modo de tema (Claro / Oscuro) de la aplicación y persiste la
/// preferencia del usuario localmente en `SharedPreferences`.
///
/// Nota: La pantalla de Login (`AuthView`) se mantiene siempre en `AppTheme.light`
/// por identidad corporativa.
class ThemeViewModel extends ChangeNotifier {
  ThemeViewModel({SharedPreferences? prefs}) {
    _prefs = prefs;
    _loadInitialMode();
  }

  static const String storageKey = 'macsa_theme_mode';

  SharedPreferences? _prefs;
  ThemeMode _themeMode = ThemeMode.light;

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  Future<void> _loadInitialMode() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    final saved = prefs.getString(storageKey);
    final resolved = saved == 'dark' ? ThemeMode.dark : ThemeMode.light;
    if (_themeMode != resolved) {
      _themeMode = resolved;
      notifyListeners();
    }
  }

  Future<void> toggleTheme() async {
    await setThemeMode(isDarkMode ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setString(
      storageKey,
      mode == ThemeMode.dark ? 'dark' : 'light',
    );
  }
}

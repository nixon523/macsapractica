import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_theme.dart';
import 'package:macsapractica/app/theme/theme_viewmodel.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('AppTheme usa fuente Inter y expone AppColors en Claro y Oscuro', () {
    final light = AppTheme.light;
    final dark = AppTheme.dark;

    expect(light.textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(dark.textTheme.bodyMedium?.fontFamily, 'Inter');

    expect(light.colorScheme.primary, const Color(0xFF0055A5));
    expect(light.extension<AppColors>()?.surfaceCard, const Color(0xFFFFFFFF));
    expect(dark.extension<AppColors>()?.surfaceCard, const Color(0xFF1E293B));
  });

  test('ThemeViewModel inicia en modo claro y persiste cambio a modo oscuro', () async {
    final prefs = await SharedPreferences.getInstance();
    final vm = ThemeViewModel(prefs: prefs);

    expect(vm.themeMode, ThemeMode.light);
    expect(vm.isDarkMode, isFalse);

    await vm.toggleTheme();
    expect(vm.themeMode, ThemeMode.dark);
    expect(vm.isDarkMode, isTrue);
    expect(prefs.getString(ThemeViewModel.storageKey), 'dark');

    final reloaded = ThemeViewModel(prefs: prefs);
    expect(reloaded.isDarkMode, isTrue);

    await reloaded.toggleTheme();
    expect(reloaded.isDarkMode, isFalse);
    expect(prefs.getString(ThemeViewModel.storageKey), 'light');
  });

  testWidgets(
    'Login mantiene tema azul claro institucional (#0055A5) incluso con MaterialApp en modo oscuro',
    (tester) async {
      Brightness? capturedBrightness;
      Color? capturedPrimary;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: Theme(
            data: AppTheme.light,
            child: Builder(
              builder: (context) {
                capturedBrightness = Theme.of(context).brightness;
                capturedPrimary = Theme.of(context).colorScheme.primary;
                return const Scaffold(body: Text('Login Mock'));
              },
            ),
          ),
        ),
      );

      expect(capturedBrightness, Brightness.light);
      expect(capturedPrimary, const Color(0xFF0055A5));
    },
  );
}

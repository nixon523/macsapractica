import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/app/theme/app_theme.dart';
import 'package:macsapractica/app/widgets/welcome_clock_header.dart';

Widget _host(
  DateTime now, {
  String name = 'Nixon Manuel Mendez Galo',
  String? sectionTitle,
}) {
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      appBar: AppBar(
        title: WelcomeClockHeader(
          fullName: name,
          sectionTitle: sectionTitle,
          nowProvider: () => now,
        ),
      ),
    ),
  );
}

void main() {
  test('shortName: primer nombre + primer apellido', () {
    expect(
      WelcomeClockHeader.shortName('Nixon Manuel Mendez Galo'),
      'Nixon Mendez',
    );
    expect(WelcomeClockHeader.shortName('Victor Canales'), 'Victor Canales');
    expect(WelcomeClockHeader.shortName('Ana Lopez Ruiz'), 'Ana Lopez');
    expect(WelcomeClockHeader.shortName('ADMIN'), 'ADMIN');
  });

  test('formato 12 h y saludo', () {
    expect(
      WelcomeClockHeader.formatTime(DateTime(2026, 12, 14, 0, 5, 9)),
      '12:05:09 a. m.',
    );
    expect(
      WelcomeClockHeader.formatTime(DateTime(2026, 12, 14, 15, 30, 0)),
      '3:30:00 p. m.',
    );
    expect(WelcomeClockHeader.greeting(DateTime(2026, 1, 1, 8)), 'Buenos días');
    expect(
      WelcomeClockHeader.greeting(DateTime(2026, 1, 1, 14)),
      'Buenas tardes',
    );
    expect(
      WelcomeClockHeader.greeting(DateTime(2026, 1, 1, 22)),
      'Buenas noches',
    );
    expect(
      WelcomeClockHeader.formatDate(DateTime(2026, 12, 14)),
      'lunes, 14 de diciembre de 2026',
    );
  });

  testWidgets('de día muestra sol y de noche luna (escritorio)', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_host(DateTime(2026, 12, 14, 10, 42, 15)));
    expect(find.byKey(const ValueKey('welcome_sun')), findsOneWidget);
    expect(find.text('Buenos días, Nixon Mendez'), findsOneWidget);
    expect(find.text('10:42:15 a. m.'), findsOneWidget);

    await t.pumpWidget(_host(DateTime(2026, 12, 14, 21, 3, 5)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('welcome_moon')), findsOneWidget);
    expect(find.text('Buenas noches, Nixon Mendez'), findsOneWidget);
  });

  testWidgets('móvil 360px sin desbordes', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(
      _host(
        DateTime(2026, 12, 14, 16, 0, 0),
        name: 'Maria de los Angeles Hernandez Villalobos',
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('welcome_time')), findsOneWidget);
  });

  testWidgets(
    'mantiene hora, fecha e ícono visibles al navegar a otro apartado',
    (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(
        _host(
          DateTime(2026, 12, 14, 12, 5, 30),
          sectionTitle: 'Órdenes de Trabajo',
        ),
      );

      expect(find.text('Órdenes de Trabajo'), findsOneWidget);
      expect(find.text('12:05:30 p. m.'), findsOneWidget);
      expect(find.text('lunes, 14 de diciembre de 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('welcome_sun')), findsOneWidget);
    },
  );
}

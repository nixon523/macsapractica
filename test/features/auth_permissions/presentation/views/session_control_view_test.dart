import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/app/theme/app_theme.dart';
import 'package:macsapractica/features/auth_permissions/data/models/user_session_overview_model.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/user_session_overview.dart';
import 'package:macsapractica/features/auth_permissions/domain/repositories/auth_repository.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/force_close_session_usecase.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/get_session_control_overview_usecase.dart';
import 'package:macsapractica/features/auth_permissions/presentation/viewmodels/session_control_viewmodel.dart';
import 'package:macsapractica/features/auth_permissions/presentation/views/session_control_view.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late _MockAuthRepository repo;
  late SessionControlViewModel vm;

  final samplePayload = SessionControlOverviewModel.fromJson({
    'activeSessions': [
      {
        'SesionId': 101,
        'UsuarioId': 1,
        'NombreUsuario': 'NMENDEZ',
        'NombreCompleto': 'Nixon Manuel Mendez Galo',
        'CodigoRol': 'admin',
        'NombreRol': 'Administrador del Sistema',
        'IpOrigen': '192.168.1.10',
        'UserAgent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/131.0',
        'CreadoEn': '2026-12-14T18:00:00.000Z',
        'UltimaActividad': '2026-12-14T20:35:00.000Z',
        'Activa': true,
        'EsSesionActual': true,
        'SegundosSinActividad': 15,
        'MinutosConectado': 155,
        'EstadoPresencia': 'online',
      },
      {
        'SesionId': 102,
        'UsuarioId': 2,
        'NombreUsuario': 'VCANALES',
        'NombreCompleto': 'Victor Canales',
        'CodigoRol': 'jefe',
        'NombreRol': 'Jefatura de Mantenimiento',
        'IpOrigen': '192.168.1.24',
        'UserAgent': 'Mozilla/5.0 (Linux; Android 14) Chrome/131.0',
        'CreadoEn': '2026-12-14T19:00:00.000Z',
        'UltimaActividad': '2026-12-14T20:20:00.000Z',
        'Activa': true,
        'EsSesionActual': false,
        'SegundosSinActividad': 900,
        'MinutosConectado': 95,
        'EstadoPresencia': 'idle',
      },
    ],
    'userUsageRanking': [
      {
        'UsuarioId': 1,
        'NombreUsuario': 'NMENDEZ',
        'NombreCompleto': 'Nixon Manuel Mendez Galo',
        'CodigoRol': 'admin',
        'NombreRol': 'Administrador del Sistema',
        'Deshabilitado': false,
        'TotalSesiones': 18,
        'MinutosUsoTotal': 740,
        'UltimaConexion': '2026-12-14T18:00:00.000Z',
        'UltimaActividad': '2026-12-14T20:35:00.000Z',
        'SesionesActivas': 1,
        'EstadoPresencia': 'online',
      },
      {
        'UsuarioId': 2,
        'NombreUsuario': 'VCANALES',
        'NombreCompleto': 'Victor Canales',
        'CodigoRol': 'jefe',
        'NombreRol': 'Jefatura de Mantenimiento',
        'Deshabilitado': false,
        'TotalSesiones': 9,
        'MinutosUsoTotal': 310,
        'UltimaConexion': '2026-12-14T19:00:00.000Z',
        'UltimaActividad': '2026-12-14T20:20:00.000Z',
        'SesionesActivas': 1,
        'EstadoPresencia': 'idle',
      },
    ],
    'sessionHistory': [
      {
        'SesionId': 99,
        'UsuarioId': 2,
        'NombreUsuario': 'VCANALES',
        'NombreCompleto': 'Victor Canales',
        'CodigoRol': 'jefe',
        'IpOrigen': '192.168.1.24',
        'UserAgent': 'Dart/3.5 (dart:io)',
        'CreadoEn': '2026-12-13T14:00:00.000Z',
        'UltimaActividad': '2026-12-13T16:15:00.000Z',
        'CerradoEn': '2026-12-13T16:15:00.000Z',
        'Activa': false,
        'MotivoCierre': 'logout',
        'EstadoPresencia': 'closed',
        'DuracionMinutos': 135,
      },
    ],
  });

  setUp(() {
    repo = _MockAuthRepository();
    when(
      () => repo.getSessionControlOverview(
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async => samplePayload);

    when(() => repo.forceCloseSession(any())).thenAnswer((_) async => true);

    vm = SessionControlViewModel(
      getOverviewUseCase: GetSessionControlOverviewUseCase(repo),
      forceCloseSessionUseCase: ForceCloseSessionUseCase(repo),
      pollInterval: const Duration(hours: 1),
    );
  });

  tearDown(() {
    vm.dispose();
  });

  Widget buildSubject() {
    return ChangeNotifierProvider<SessionControlViewModel>.value(
      value: vm,
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: SessionControlView()),
      ),
    );
  }

  test('SessionControlOverviewModel mapea columnas PascalCase de SQL Server', () {
    expect(samplePayload.onlineCount, 1);
    expect(samplePayload.idleCount, 1);
    expect(samplePayload.topUser?.username, 'NMENDEZ');
    expect(samplePayload.activeSessions.first.deviceSummary, 'Chrome (Windows)');
    expect(samplePayload.activeSessions.last.presence, SessionPresence.idle);
    expect(
      samplePayload.sessionHistory.first.closeReasonLabel,
      'Cierre voluntario',
    );
  });

  testWidgets(
    'muestra sesiones en línea/ausentes, filtra por buscador y permite cerrar sesión remota',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      expect(find.text('Tu sesión actual'), findsOneWidget);
      expect(find.text('Victor Canales'), findsOneWidget);

      // Filtrar con el buscador
      await tester.enterText(
        find.byKey(const ValueKey('session_search_input')),
        'victor',
      );
      await tester.pumpAndSettle();

      expect(find.text('Tu sesión actual'), findsNothing);
      expect(find.text('Victor Canales'), findsOneWidget);

      // Cerrar sesión remota de Victor Canales (SesionId 102)
      await tester.tap(find.byKey(const ValueKey('force_close_session_102')));
      await tester.pumpAndSettle();

      expect(find.text('Cerrar sesión remotamente'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      await tester.pumpAndSettle();

      verify(() => repo.forceCloseSession(102)).called(1);
    },
  );

  testWidgets('es responsivo en pantalla móvil 360px y navega entre pestañas', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final rankingTab = find.textContaining('Ranking de Uso');
    await tester.ensureVisible(rankingTab);
    await tester.tap(rankingTab);
    await tester.pumpAndSettle();
    expect(find.text('#1'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final historyTab = find.textContaining('Historial');
    await tester.ensureVisible(historyTab);
    await tester.tap(historyTab);
    await tester.pumpAndSettle();
    expect(find.text('Cierre voluntario'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

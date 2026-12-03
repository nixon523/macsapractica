import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:macsapractica/app/di/get_it.dart';
import 'package:macsapractica/features/assets/domain/entities/asset.dart';
import 'package:macsapractica/features/assets/domain/usecases/get_all_assets_by_area.dart';
import 'package:macsapractica/features/assets/domain/usecases/get_assets_by_area.dart';
import 'package:macsapractica/features/assets/domain/usecases/search_assets.dart';
import 'package:macsapractica/features/assets/presentation/viewmodels/asset_list_viewmodel.dart';
import 'package:macsapractica/features/assets/presentation/views/asset_list_view.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/app_user.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/user_role.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/change_password_usecase.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/login.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/request_password_reset_usecase.dart';
import 'package:macsapractica/features/auth_permissions/presentation/viewmodels/auth_viewmodel.dart';

class MockGetAssetsByAreaUseCase extends Mock implements GetAssetsByAreaUseCase {}

class MockGetAllAssetsByAreaUseCase extends Mock
    implements GetAllAssetsByAreaUseCase {}

class MockSearchAssetsUseCase extends Mock implements SearchAssetsUseCase {}

class MockLoginUseCase extends Mock implements LoginUseCase {}

class MockChangePasswordUseCase extends Mock
    implements ChangePasswordUseCase {}

class MockRequestPasswordResetUseCase extends Mock
    implements RequestPasswordResetUseCase {}

void main() {
  late MockGetAssetsByAreaUseCase getAssetsByArea;
  late MockGetAllAssetsByAreaUseCase getAllAssetsByArea;
  late MockSearchAssetsUseCase searchAssets;
  late AuthViewModel authViewModel;

  final assets = List<Asset>.generate(25, (i) {
    final code = 'A005-${(i + 1).toString().padLeft(3, '0')}';
    return Asset(
      id: code,
      name: 'Máquina Clasificadora ${i + 1}',
      areaId: 'A005',
      stationId: '',
      level: AssetLevel.equipment,
      ancestors: const [],
      status: AssetStatus.active,
      dynamicAttributes: const {},
      createdAt: DateTime(2026, 12, 1, 8, 0).add(Duration(minutes: i)),
    );
  });

  setUpAll(() {
    registerFallbackValue(const GetAssetsByAreaParams(areaId: 'A005'));
    registerFallbackValue(const GetAllAssetsByAreaParams(areaId: 'A005'));
    registerFallbackValue(const SearchAssetsParams(areaId: 'A005'));
    registerFallbackValue(
      const LoginParams(username: 'admin', password: '1234'),
    );
  });

  setUp(() async {
    await getIt.reset();
    getAssetsByArea = MockGetAssetsByAreaUseCase();
    getAllAssetsByArea = MockGetAllAssetsByAreaUseCase();
    searchAssets = MockSearchAssetsUseCase();

    when(() => getAssetsByArea(any())).thenAnswer((_) async => assets);
    when(() => getAllAssetsByArea(any())).thenAnswer((_) async => assets);
    when(() => searchAssets(any())).thenAnswer((_) async => assets);

    getIt.registerFactory<AssetListViewModel>(
      () => AssetListViewModel(
        getAssetsByAreaUseCase: getAssetsByArea,
        getAllAssetsByAreaUseCase: getAllAssetsByArea,
        searchAssetsUseCase: searchAssets,
      ),
    );

    final loginUseCase = MockLoginUseCase();
    when(() => loginUseCase(any())).thenAnswer(
      (_) async => const AppUser(
        userId: '1',
        username: 'ADMIN',
        role: UserRole.admin,
        permissions: {'asset.create', 'asset.edit'},
      ),
    );
    authViewModel = AuthViewModel(
      loginUseCase: loginUseCase,
      changePasswordUseCase: MockChangePasswordUseCase(),
      requestPasswordResetUseCase: MockRequestPasswordResetUseCase(),
    );
    await authViewModel.login(username: 'ADMIN', password: '1234');
  });

  tearDown(() async {
    await getIt.reset();
  });

  Widget buildSubject() {
    return ChangeNotifierProvider<AuthViewModel>.value(
      value: authViewModel,
      child: const MaterialApp(
        home: AssetListView(areaId: 'A005'),
      ),
    );
  }

  testWidgets(
    'AssetListView muestra botones de creación sin FAB superpuesto y permite paginar',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      // No hay FloatingActionButton tapando el botón Siguiente ni las tarjetas
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Desde Plantilla'), findsOneWidget);
      expect(find.text('Nuevo Equipo'), findsOneWidget);

      // Página 1 de 3
      expect(find.text('Página 1 de 3'), findsOneWidget);
      expect(find.textContaining('A005-001'), findsOneWidget);
      expect(find.textContaining('A005-025'), findsNothing);

      // El botón Siguiente es completamente visible y clickeable
      final nextFinder = find.text('Siguiente');
      expect(nextFinder.hitTestable(), findsOneWidget);

      await tester.tap(nextFinder);
      await tester.pumpAndSettle();

      expect(find.text('Página 2 de 3'), findsOneWidget);
      expect(find.textContaining('A005-011'), findsOneWidget);

      // Botón Última página salta a los activos recién creados (A005-025)
      await tester.tap(find.byTooltip('Última página'));
      await tester.pumpAndSettle();

      expect(find.text('Página 3 de 3'), findsOneWidget);
      expect(find.textContaining('A005-025'), findsOneWidget);

      // Cambiar orden a "Más recientes" muestra A005-025 primero en Página 1
      await tester.tap(find.text('Orden: Código'));
      await tester.pumpAndSettle();

      expect(find.text('Más recientes'), findsOneWidget);
      expect(find.text('Página 1 de 3'), findsOneWidget);
      expect(find.textContaining('A005-025'), findsOneWidget);
    },
  );

  testWidgets(
    'AssetListView permite cambiar la cantidad por página a Todos',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      expect(find.text('Página 1 de 3'), findsOneWidget);

      await tester.tap(find.text('10 / pág'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todos').last);
      await tester.pumpAndSettle();

      expect(find.text('Página 1 de 3'), findsNothing);
    },
  );
}

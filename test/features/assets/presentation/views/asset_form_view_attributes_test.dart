import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/app/theme/app_theme.dart';
import 'package:macsapractica/features/assets/domain/entities/asset.dart';
import 'package:macsapractica/features/assets/domain/entities/asset_attribute_definition.dart';
import 'package:macsapractica/features/assets/domain/entities/brand.dart';
import 'package:macsapractica/features/assets/domain/entities/unit_of_measure.dart';
import 'package:macsapractica/features/assets/domain/repositories/asset_repository.dart';
import 'package:macsapractica/features/assets/domain/repositories/attribute_catalog_repository.dart';
import 'package:macsapractica/features/assets/domain/usecases/attribute_catalog_usecases.dart';
import 'package:macsapractica/features/assets/domain/usecases/create_asset_usecase.dart';
import 'package:macsapractica/features/assets/domain/usecases/find_asset_by_serial.dart';
import 'package:macsapractica/features/assets/domain/usecases/get_next_asset_id_usecase.dart';
import 'package:macsapractica/features/assets/domain/usecases/update_asset_usecase.dart';
import 'package:macsapractica/features/assets/presentation/viewmodels/asset_create_edit_viewmodel.dart';
import 'package:macsapractica/features/assets/presentation/viewmodels/attribute_catalog_viewmodel.dart';
import 'package:macsapractica/features/assets/presentation/views/asset_form_view.dart';
import 'package:macsapractica/features/assets/presentation/views/widgets/manage_attributes_dialog.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/app_user.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/user_role.dart';
import 'package:macsapractica/features/auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

class _MockAttributeCatalogRepository extends Mock
    implements AttributeCatalogRepository {}

class _MockAssetRepository extends Mock implements AssetRepository {}

class _FakeAuthViewModel extends ChangeNotifier implements AuthViewModel {
  _FakeAuthViewModel({
    required this.user,
    this.allowedPermissions = const {},
  });

  final AppUser user;
  final Set<String> allowedPermissions;

  @override
  AppUser? get currentUser => user;

  @override
  bool hasPermission(String permission) =>
      user.role == UserRole.admin || allowedPermissions.contains(permission);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAsset extends Fake implements Asset {}

void main() {
  late _MockAttributeCatalogRepository catalogRepo;
  late _MockAssetRepository assetRepo;
  late AttributeCatalogViewModel catalogVm;
  late AssetCreateEditViewModel createEditVm;

  const sampleUnits = [
    UnitOfMeasure(id: 1, code: 'kW', name: 'Kilowatt'),
    UnitOfMeasure(id: 2, code: 'V', name: 'Voltios'),
    UnitOfMeasure(id: 3, code: 'PSI', name: 'Libras por pulgada cuadrada'),
  ];

  const sampleAttributes = [
    AssetAttributeDefinition(
      id: 10,
      name: 'Potencia',
      defaultUnitId: 1,
      defaultUnitCode: 'kW',
      defaultUnitName: 'Kilowatt',
    ),
    AssetAttributeDefinition(
      id: 20,
      name: 'Voltaje de Operación',
      defaultUnitId: 2,
      defaultUnitCode: 'V',
      defaultUnitName: 'Voltios',
    ),
  ];

  const sampleBrands = [
    Brand(id: 1, name: 'Siemens'),
    Brand(id: 2, name: 'WEG'),
  ];

  setUpAll(() {
    registerFallbackValue(_FakeAsset());
  });

  setUp(() {
    catalogRepo = _MockAttributeCatalogRepository();
    assetRepo = _MockAssetRepository();

    when(
      () => catalogRepo.getAttributeDefinitions(
        includeInactive: any(named: 'includeInactive'),
      ),
    ).thenAnswer((_) async => sampleAttributes);
    when(
      () => catalogRepo.getUnitsOfMeasure(
        includeInactive: any(named: 'includeInactive'),
      ),
    ).thenAnswer((_) async => sampleUnits);
    when(
      () => catalogRepo.getBrands(
        includeInactive: any(named: 'includeInactive'),
      ),
    ).thenAnswer((_) async => sampleBrands);

    when(
      () => assetRepo.getNextAssetId(
        areaId: any(named: 'areaId'),
        parentAssetId: any(named: 'parentAssetId'),
      ),
    ).thenAnswer((_) async => 'A001-001');

    catalogVm = AttributeCatalogViewModel(
      getAttributeCatalogUseCase: GetAttributeCatalogUseCase(catalogRepo),
      saveAttributeDefinitionUseCase:
          SaveAttributeDefinitionUseCase(catalogRepo),
      deleteAttributeDefinitionUseCase:
          DeleteAttributeDefinitionUseCase(catalogRepo),
      getUnitsOfMeasureUseCase: GetUnitsOfMeasureUseCase(catalogRepo),
      saveUnitOfMeasureUseCase: SaveUnitOfMeasureUseCase(catalogRepo),
      deleteUnitOfMeasureUseCase: DeleteUnitOfMeasureUseCase(catalogRepo),
      getBrandsUseCase: GetBrandsUseCase(catalogRepo),
      saveBrandUseCase: SaveBrandUseCase(catalogRepo),
      deleteBrandUseCase: DeleteBrandUseCase(catalogRepo),
    );

    createEditVm = AssetCreateEditViewModel(
      createAssetUseCase: CreateAssetUseCase(assetRepo),
      updateAssetUseCase: UpdateAssetUseCase(assetRepo),
      getNextAssetIdUseCase: GetNextAssetIdUseCase(assetRepo),
      findAssetBySerialUseCase: FindAssetBySerialUseCase(assetRepo),
    );
  });

  Widget buildSubject({
    required AuthViewModel authVm,
    Asset? asset,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AttributeCatalogViewModel>.value(
          value: catalogVm,
        ),
        ChangeNotifierProvider<AssetCreateEditViewModel>.value(
          value: createEditVm,
        ),
        ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: AssetFormView(areaId: 'A001', asset: asset),
      ),
    );
  }

  testWidgets(
    'muestra atributos del catálogo, preselecciona unidad por defecto y guarda valor compuesto',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Asset? capturedAsset;
      when(
        () => assetRepo.createAsset(
          any(),
          userId: any(named: 'userId'),
          userName: any(named: 'userName'),
        ),
      ).thenAnswer((invocation) async {
        capturedAsset = invocation.positionalArguments.first as Asset;
        return capturedAsset!;
      });

      final authVm = _FakeAuthViewModel(
        user: const AppUser(
          userId: 'U1',
          username: 'ADMIN',
          role: UserRole.admin,
        ),
      );

      await tester.pumpWidget(buildSubject(authVm: authVm));
      await tester.pumpAndSettle();

      // Verifica encabezado y botón de gestionar catálogo para admin
      expect(
        find.text('Atributos técnicos y especificaciones'),
        findsOneWidget,
      );
      expect(find.text('Gestionar catálogo'), findsOneWidget);

      // Seleccionar "Potencia" buscando en el diálogo de atributos
      final attrField = find.byKey(
        const ValueKey('asset_attr_catalog_dropdown'),
      );
      expect(attrField, findsOneWidget);
      await tester.ensureVisible(attrField);
      await tester.tap(attrField);
      await tester.pumpAndSettle();

      // Filtrar en tiempo real en el buscador de atributos
      final attrSearchInput = find.byKey(
        const ValueKey('attr_catalog_search_input'),
      );
      expect(attrSearchInput, findsOneWidget);
      await tester.enterText(attrSearchInput, 'pot');
      await tester.pumpAndSettle();

      expect(find.text('Voltaje de Operación'), findsNothing);
      expect(find.text('Potencia'), findsOneWidget);

      await tester.tap(find.text('Potencia'));
      await tester.pumpAndSettle();

      // La unidad por defecto "kW (Kilowatt)" debe haberse preseleccionado automáticamente
      final unitFieldWidget = tester.widget<TextField>(
        find.byKey(const ValueKey('asset_attr_unit_dropdown')),
      );
      expect(unitFieldWidget.controller?.text, 'kW (Kilowatt)');

      // Ingresar valor "150" y pulsar "Agregar"
      await tester.enterText(
        find.byKey(const ValueKey('asset_attr_value_input')),
        '150',
      );
      await tester.tap(find.byKey(const ValueKey('asset_attr_add_button')));
      await tester.pumpAndSettle();

      expect(find.text('Potencia'), findsOneWidget);
      expect(find.text('150 kW'), findsOneWidget);

      // Verificar también el buscador de unidades con un segundo atributo
      await tester.tap(attrField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Otro atributo personalizado...'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre del atributo'),
        'Presión Máxima',
      );
      final unitFieldFinder = find.byKey(
        const ValueKey('asset_attr_unit_dropdown'),
      );
      await tester.ensureVisible(unitFieldFinder);
      await tester.tap(unitFieldFinder);
      await tester.pumpAndSettle();

      final unitSearchInput = find.byKey(
        const ValueKey('unit_catalog_search_input'),
      );
      expect(unitSearchInput, findsOneWidget);
      await tester.enterText(unitSearchInput, 'psi');
      await tester.pumpAndSettle();

      expect(find.text('Kilowatt'), findsNothing);
      await tester.tap(find.text('Libras por pulgada cuadrada'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('asset_attr_value_input')),
        '120',
      );
      await tester.tap(find.byKey(const ValueKey('asset_attr_add_button')));
      await tester.pumpAndSettle();

      expect(find.text('120 PSI'), findsOneWidget);

      // Ingresar nombre obligatorio del activo y guardar
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre *'),
        'Motor Clasificadora',
      );
      final submitBtn = find.widgetWithText(FilledButton, 'Crear Activo');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(capturedAsset, isNotNull);
      expect(capturedAsset!.dynamicAttributes, {
        'Potencia': '150 kW',
        'Presión Máxima': '120 PSI',
      });
    },
  );

  testWidgets(
    'es responsivo en pantalla móvil estrecha (360px) y abre ManageAttributesDialog',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authVm = _FakeAuthViewModel(
        user: const AppUser(
          userId: 'U2',
          username: 'JEFE',
          role: UserRole.jefe,
        ),
        allowedPermissions: const {'catalog.manage'},
      );

      await tester.pumpWidget(buildSubject(authVm: authVm));
      await tester.pumpAndSettle();

      // Sin errores de RenderFlex overflow en 360px
      expect(tester.takeException(), isNull);

      final manageBtn = find.text('Gestionar catálogo');
      expect(manageBtn, findsOneWidget);
      await tester.ensureVisible(manageBtn);
      await tester.tap(manageBtn);
      await tester.pumpAndSettle();

      expect(find.byType(ManageAttributesDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

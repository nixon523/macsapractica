import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:macsapractica/features/auth_permissions/domain/entities/app_user.dart';
import 'package:macsapractica/features/auth_permissions/domain/entities/user_role.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/change_password_usecase.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/login.dart';
import 'package:macsapractica/features/auth_permissions/domain/usecases/request_password_reset_usecase.dart';
import 'package:macsapractica/features/auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import 'package:macsapractica/features/work_orders/domain/entities/work_order.dart';
import 'package:macsapractica/features/work_orders/domain/usecases/get_all_work_orders.dart';
import 'package:macsapractica/features/work_orders/domain/usecases/get_work_orders.dart';
import 'package:macsapractica/features/work_orders/presentation/viewmodels/work_order_list_viewmodel.dart';
import 'package:macsapractica/features/work_orders/presentation/views/work_order_list_view.dart';

class MockGetAllWorkOrdersUseCase extends Mock
    implements GetAllWorkOrdersUseCase {}

class MockGetWorkOrdersUseCase extends Mock implements GetWorkOrdersUseCase {}

class MockLoginUseCase extends Mock implements LoginUseCase {}

class MockChangePasswordUseCase extends Mock
    implements ChangePasswordUseCase {}

class MockRequestPasswordResetUseCase extends Mock
    implements RequestPasswordResetUseCase {}

void main() {
  late MockGetAllWorkOrdersUseCase getAllWorkOrders;
  late MockGetWorkOrdersUseCase getWorkOrders;
  late WorkOrderListViewModel listViewModel;
  late AuthViewModel authViewModel;

  final sampleOrder = WorkOrder(
    id: 'OT-2026-0024',
    assetId: 'A005-047',
    assetName: 'Maquina Clasificadora 1',
    areaId: 'A005',
    areaName: 'CLASIFICADO',
    description: 'Revisión preventiva de sensores',
    priority: WorkOrderPriority.high,
    status: WorkOrderStatus.pending,
    createdByUserId: '1',
    createdByUserName: 'ADMIN',
    createdAt: DateTime(2026, 12, 2, 10, 0),
  );

  setUpAll(() {
    registerFallbackValue(const GetAllWorkOrdersParams());
    registerFallbackValue(const GetWorkOrdersParams('A005-047'));
    registerFallbackValue(
      const LoginParams(username: 'ADMIN', password: '1234'),
    );
  });

  setUp(() async {
    getAllWorkOrders = MockGetAllWorkOrdersUseCase();
    getWorkOrders = MockGetWorkOrdersUseCase();
    when(() => getAllWorkOrders(any())).thenAnswer((_) async => [sampleOrder]);
    when(() => getWorkOrders(any())).thenAnswer((_) async => [sampleOrder]);

    listViewModel = WorkOrderListViewModel(
      getAllWorkOrdersUseCase: getAllWorkOrders,
      getWorkOrdersUseCase: getWorkOrders,
    );

    final loginUseCase = MockLoginUseCase();
    when(() => loginUseCase(any())).thenAnswer(
      (_) async => const AppUser(
        userId: '1',
        username: 'ADMIN',
        role: UserRole.admin,
        permissions: {'work_order.view', 'work_order.create'},
      ),
    );
    authViewModel = AuthViewModel(
      loginUseCase: loginUseCase,
      changePasswordUseCase: MockChangePasswordUseCase(),
      requestPasswordResetUseCase: MockRequestPasswordResetUseCase(),
    );
    await authViewModel.login(username: 'ADMIN', password: '1234');
  });

  Widget buildSubject() {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthViewModel>.value(value: authViewModel),
        ChangeNotifierProvider<WorkOrderListViewModel>.value(
          value: listViewModel,
        ),
      ],
      child: const MaterialApp(
        home: WorkOrderListView(),
      ),
    );
  }

  testWidgets(
    'WorkOrderListView muestra botón Actualizar y recarga en desktop',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      verify(() => getAllWorkOrders(any())).called(1);

      final refreshBtn = find.byTooltip('Actualizar órdenes');
      expect(refreshBtn.hitTestable(), findsOneWidget);

      await tester.tap(refreshBtn);
      await tester.pumpAndSettle();

      verify(() => getAllWorkOrders(any())).called(1);
    },
  );

  testWidgets(
    'WorkOrderListView muestra botón Actualizar y recarga en móvil',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      verify(() => getAllWorkOrders(any())).called(1);

      final refreshBtn = find.byTooltip('Actualizar órdenes');
      expect(refreshBtn.hitTestable(), findsOneWidget);

      await tester.tap(refreshBtn);
      await tester.pumpAndSettle();

      verify(() => getAllWorkOrders(any())).called(1);
    },
  );
}

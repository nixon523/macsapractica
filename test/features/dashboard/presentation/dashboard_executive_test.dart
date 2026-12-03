import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:macsapractica/core/network/api_client.dart';
import 'package:macsapractica/core/network/api_endpoints.dart';
import 'package:macsapractica/core/usecases/usecase.dart';
import 'package:macsapractica/features/assets/domain/entities/area.dart';
import 'package:macsapractica/features/assets/domain/usecases/get_areas_usecase.dart';
import 'package:macsapractica/features/breakdown_reports/domain/entities/breakdown_report.dart';
import 'package:macsapractica/features/breakdown_reports/domain/usecases/get_all_breakdown_reports.dart';
import 'package:macsapractica/features/dashboard/data/dashboard_repository.dart';
import 'package:macsapractica/features/dashboard/data/datasources/dashboard_remote_datasource.dart';
import 'package:macsapractica/features/dashboard/domain/entities/cost_center_maintenance_stats.dart';
import 'package:macsapractica/features/dashboard/domain/entities/dashboard_analytics.dart';
import 'package:macsapractica/features/dashboard/domain/entities/dashboard_stats.dart';
import 'package:macsapractica/features/dashboard/presentation/reports/dashboard_executive_excel_builder.dart';
import 'package:macsapractica/features/dashboard/presentation/reports/dashboard_executive_pdf_builder.dart';
import 'package:macsapractica/features/dashboard/presentation/viewmodels/dashboard_viewmodel.dart';
import 'package:macsapractica/features/operation_reports/domain/entities/operation_report.dart';
import 'package:macsapractica/features/operation_reports/domain/usecases/listar_equipos_proceso.dart';
import 'package:macsapractica/features/preventive_schedules/domain/entities/preventive_schedule.dart';
import 'package:macsapractica/features/preventive_schedules/domain/repositories/preventive_schedule_repository.dart';
import 'package:macsapractica/features/work_orders/data/models/work_order_model.dart';
import 'package:macsapractica/features/work_orders/domain/entities/work_order.dart';
import 'package:macsapractica/features/work_orders/domain/usecases/get_all_work_orders.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _MockDashboardRepo extends Mock implements DashboardRepository {}

class _MockGetAllWos extends Mock implements GetAllWorkOrdersUseCase {}

class _MockGetAllBreakdowns extends Mock
    implements GetAllBreakdownReportsUseCase {}

class _MockPmRepo extends Mock implements PreventiveScheduleRepository {}

class _MockListarEquiposProceso extends Mock implements ListarEquiposProceso {}

class _MockGetAreas extends Mock implements GetAreasUseCase {}

void main() {
  setUpAll(() {
    registerFallbackValue(const GetAllWorkOrdersParams());
    registerFallbackValue(const GetAllBreakdownReportsParams());
    registerFallbackValue(ScheduleStatus.active);
    registerFallbackValue(const NoParams());
  });

  group('DashboardRemoteDataSource', () {
    test('deserializa métricas a nivel padre, proceso y todos los estados OT',
        () async {
      final api = _MockApiClient();
      when(() => api.get(ApiEndpoints.dashboardStats)).thenAnswer(
        (_) async => {
          'ParentActiveAssets': 67,
          'ParentTotalAssets': 87,
          'ParentInactiveAssets': 20,
          'ParentTransferredAssets': 1,
          'ProcessParentActiveAssets': 12,
          'ProcessParentTotalAssets': 14,
          'GeneralParentActiveAssets': 55,
          'GeneralParentTotalAssets': 73,
          'OpenBreakdowns': 19,
          'UnassignedBreakdowns': 1,
          'OpenProcessBreakdowns': 4,
          'OpenGeneralBreakdowns': 15,
          'PendingWorkOrders': 18,
          'WaitingWorkOrders': 15,
          'InProgressWorkOrders': 0,
          'PausedWorkOrders': 0,
          'ReviewPendingWorkOrders': 1,
          'RescheduledWorkOrders': 2,
          'CompletedWorkOrders': 3,
          'CancelledWorkOrders': 1,
          'ActivePreventiveSchedules': 10,
          'OverduePreventiveSchedules': 2,
          'UrgentPreventiveSchedules': 3,
          'PmComplianceRate': 80.0,
          'TotalKardexLogs': 268,
          'TotalBreakdownsInPeriod': 22,
          'ResolvedBreakdownsInPeriod': 3,
          'GlobalOpenBreakdowns': 19,
          'GlobalOpenWorkOrders': 18,
          'GlobalCompletedWorkOrders': 3,
          'PeriodPmTotal': 5,
          'PeriodPmCompleted': 4,
        },
      );

      final ds = DashboardRemoteDataSource(api);
      final stats = await ds.getStats();

      expect(stats.activeAssets, 67);
      expect(stats.totalAssets, 87);
      expect(stats.parentInactiveAssets, 20);
      expect(stats.processParentActiveAssets, 12);
      expect(stats.processParentTotalAssets, 14);
      expect(stats.openBreakdowns, 19);
      expect(stats.unassignedBreakdowns, 1);
      expect(stats.openProcessBreakdowns, 4);
      expect(stats.pendingWorkOrders, 18);
      expect(stats.waitingWorkOrders, 15);
      expect(stats.reviewPendingWorkOrders, 1);
      expect(stats.rescheduledWorkOrders, 2);
      expect(stats.pmComplianceRate, 80.0);
      expect(stats.parentOperativityPct, closeTo(77.01, 0.1));
      expect(stats.totalBreakdownsInPeriod, 22);
      expect(stats.resolvedBreakdownsInPeriod, 3);
      expect(stats.globalOpenBreakdowns, 19);
      expect(stats.globalOpenWorkOrders, 18);
      expect(stats.globalCompletedWorkOrders, 3);
      expect(stats.periodPmTotal, 5);
      expect(stats.periodPmCompleted, 4);

      final start = DateTime(2026, 11, 1);
      final end = DateTime(2026, 11, 30, 23, 59, 59);
      when(() => api.get(any())).thenAnswer(
        (_) async => {
          'ParentTotalAssets': 87,
          'ParentActiveAssets': 67,
          'CompletedWorkOrders': 2,
          'PendingWorkOrders': 18,
        },
      );
      final rangedStats = await ds.getStats(startDate: start, endDate: end);
      expect(rangedStats.completedWorkOrders, 2);
      verify(
        () => api.get(
          '${ApiEndpoints.dashboardStats}?startDate=${Uri.encodeComponent(start.toIso8601String())}&endDate=${Uri.encodeComponent(end.toIso8601String())}',
        ),
      ).called(1);
    });

    test('deserializa productividad de personal y OTs de contratistas externos',
        () async {
      final api = _MockApiClient();
      when(() => api.get(any())).thenAnswer(
        (_) async => [
          {
            'EmpleadoId': 2,
            'NombreCompleto': 'Edras Aplicano',
            'PuestoId': 7,
            'Puesto': 'Técnico Electromecánico',
            'AreaId': 'A017',
            'NombreArea': 'MANTENIMIENTO',
            'EsMantenimiento': 1,
            'Activo': 1,
            'FechaIngreso': '2025-10-01T00:00:00.000Z',
            'DiasAntiguedad': 427,
            'TotalOrdenes': 8,
            'OrdenesCompletadas': 6,
            'OrdenesEnProceso': 1,
            'OrdenesPendientes': 1,
            'OrdenesPreventivas': 3,
            'OrdenesCorrectivas': 5,
            'HorasRealesTotales': 14.5,
            'HorasEstimadasTotales': 12.0,
            'PromedioHorasPorOrden': 2.42,
            'MinutosPausaTotales': 45,
            'MinutosEnCursoActual': 135,
            'UltimaActividadEn': '2026-12-02T16:00:00.000Z',
          },
        ],
      );

      final ds = DashboardRemoteDataSource(api);
      final list = await ds.getPersonnelProductivity(onlyMaintenance: true);

      expect(list.length, 1);
      expect(list.first.employeeId, 2);
      expect(list.first.fullName, 'Edras Aplicano');
      expect(list.first.completedOrders, 6);
      expect(list.first.totalRealHours, 14.5);
      expect(list.first.activeRunningMinutes, 135);
      expect(list.first.formattedRunningTime, '2h 15m');
      expect(list.first.tenureDays, 427);

      final externalWo = WorkOrderModel.fromJson({
        'WorkOrderId': 'OT-2026-0099',
        'AssetCode': 'A005-001',
        'AssetName': 'Compresor Externo',
        'Description': 'Mantenimiento especializado contratista',
        'Status': 'pending',
        'EsPersonalExterno': 1,
        'AssignedEmployeeIdsCsv': '2, 5',
      });
      expect(externalWo.esPersonalExterno, isTrue);
      expect(externalWo.executionModeLabel, 'Personal Externo (Contratista)');
      expect(externalWo.assignedEmployeeIds, [2, 5]);
    });
  });

  group('DashboardViewModel - Reconciliación, Cierres y Analítica', () {
    late _MockDashboardRepo repo;
    late _MockGetAllWos getAllWos;
    late _MockGetAllBreakdowns getAllBreakdowns;
    late _MockPmRepo pmRepo;
    late _MockListarEquiposProceso listarProceso;
    late _MockGetAreas getAreas;
    late DashboardViewModel vm;

    final nowYear = DateTime.now().year;

    setUp(() {
      repo = _MockDashboardRepo();
      getAllWos = _MockGetAllWos();
      getAllBreakdowns = _MockGetAllBreakdowns();
      pmRepo = _MockPmRepo();
      listarProceso = _MockListarEquiposProceso();
      getAreas = _MockGetAreas();

      when(
        () => repo.getStats(
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
        ),
      ).thenAnswer(
        (_) async => const DashboardStats(
          totalAssets: 87,
          activeAssets: 67,
          pendingWorkOrders: 5,
          inProgressWorkOrders: 1,
          completedWorkOrders: 1,
          activeSchedules: 2,
          totalKardexLogs: 50,
          openBreakdowns: 5,
          unassignedBreakdowns: 1,
          rescheduledWorkOrders: 1,
          pausedWorkOrders: 1,
          reviewPendingWorkOrders: 1,
        ),
      );
      when(
        () => repo.getMaintenanceByCostCenter(
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
          onlyWithMaintenance: any(named: 'onlyWithMaintenance'),
        ),
      ).thenAnswer((_) async => const [
            CostCenterMaintenanceStats(
              costCenter: 'CC-10',
              areaId: 'A001',
              areaName: 'Producción',
              totalMaintenance: 4,
              completed: 1,
              inProgress: 3,
              cancelled: 0,
              corrective: 3,
              preventive: 1,
              predictive: 0,
              improvement: 0,
              otherTypes: 0,
              totalRealHours: 8.5,
              totalEstimatedHours: 7.0,
            ),
          ]);
      when(
        () => repo.getPersonnelProductivity(
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
          onlyActive: any(named: 'onlyActive'),
          onlyMaintenance: any(named: 'onlyMaintenance'),
        ),
      ).thenAnswer((_) async => const [
            PersonnelProductivityStats(
              employeeId: 2,
              fullName: 'Edras Aplicano',
              position: 'Técnico Electromecánico',
              areaName: 'MANTENIMIENTO',
              isMaintenance: true,
              isActive: true,
              tenureDays: 400,
              totalOrders: 6,
              completedOrders: 5,
              inProgressOrPausedOrders: 1,
              totalRealHours: 12.5,
              avgHoursPerOrder: 2.5,
              activeRunningMinutes: 75,
            ),
          ]);
      when(() => pmRepo.getAllSchedules(status: any(named: 'status')))
          .thenAnswer((_) async => const []);
      when(() => listarProceso(null)).thenAnswer(
        (_) async => const [
          EquipoProceso(
            codigoActivo: 'A001-001',
            nombre: 'Caldera Principal',
            areaId: 'A001',
            nombreArea: 'Producción',
          ),
        ],
      );
      when(() => getAreas(any())).thenAnswer(
        (_) async => const [
          Area(
            id: 'A001',
            name: 'Producción',
            costCenter: 'CC-10',
            assetCounter: 5,
          ),
          Area(
            id: 'A002',
            name: 'Servicios Generales',
            costCenter: 'CC-20',
            assetCounter: 3,
          ),
        ],
      );
    });

    test(
        'incluye rescheduled/paused/reviewPending, atribuye cierres al mes real de aprobación y no infla 100% sin actividad',
        () async {
      // Escenario:
      // - 1 avería sin OT en Noviembre ('reported')
      // - 4 OTs correctivas abiertas en Noviembre: pending, paused, reviewPending, rescheduled
      // - 1 OT correctiva creada en Noviembre pero aprobada en Diciembre (cerrada en Dic)
      // - 1 OT preventiva en Noviembre (debe excluirse en modo Solo Correctivas y aparecer en Todas/Preventivas)
      final nov10 = DateTime(nowYear, 11, 10, 9, 0);
      final dec02 = DateTime(nowYear, 12, 2, 16, 30);

      when(() => getAllBreakdowns(any())).thenAnswer(
        (_) async => [
          BreakdownReport(
            id: 'AV-1',
            assetId: 'A001-001-01', // subcomponente de equipo de proceso A001-001
            assetName: 'Válvula Caldera',
            areaId: 'A001',
            description: 'Fuga de vapor en sello',
            severity: BreakdownSeverity.high,
            reportedByUserId: '1',
            reportedByUserName: 'Operador',
            reportedAt: nov10,
            status: BreakdownReportStatus.reported,
          ),
          BreakdownReport(
            id: 'AV-2',
            assetId: 'A001-001',
            assetName: 'Caldera Principal',
            areaId: 'A001',
            description: 'Fuga de vapor en sello ',
            severity: BreakdownSeverity.high,
            reportedByUserId: '1',
            reportedByUserName: 'Operador',
            reportedAt: nov10,
            status: BreakdownReportStatus.inWorkOrder,
            workOrderId: 'OT-1',
          ),
          BreakdownReport(
            id: 'AV-3',
            assetId: 'A002-001',
            assetName: 'Compresor Auxiliar',
            areaId: 'A002',
            description: 'Vibración excesiva',
            severity: BreakdownSeverity.medium,
            reportedByUserId: '1',
            reportedByUserName: 'Operador',
            reportedAt: nov10,
            status: BreakdownReportStatus.resolved,
            workOrderId: 'OT-5',
          ),
        ],
      );

      when(() => getAllWos(any())).thenAnswer(
        (_) async => [
          WorkOrder(
            id: 'OT-1',
            assetId: 'A001-001',
            assetName: 'Caldera Principal',
            areaId: 'A001',
            description: 'Fuga de vapor en sello',
            status: WorkOrderStatus.pending,
            priority: WorkOrderPriority.high,
            reportId: 'AV-2',
            estimatedHours: 2.0,
            actualHours: 1.5,
            createdAt: nov10,
          ),
          WorkOrder(
            id: 'OT-2',
            assetId: 'A002-001',
            assetName: 'Compresor Auxiliar',
            areaId: 'A002',
            description: 'Revisión de rodamientos',
            status: WorkOrderStatus.paused,
            priority: WorkOrderPriority.medium,
            requestedWorkTypes: const ['corrective'],
            minutosPausaAcumulados: 45,
            createdAt: nov10,
          ),
          WorkOrder(
            id: 'OT-3',
            assetId: 'A002-001',
            assetName: 'Compresor Auxiliar',
            areaId: 'A002',
            description: 'Ajuste eléctrico',
            status: WorkOrderStatus.reviewPending,
            priority: WorkOrderPriority.medium,
            requestedWorkTypes: const ['corrective'],
            createdAt: nov10,
          ),
          WorkOrder(
            id: 'OT-4',
            assetId: 'A002-001',
            assetName: 'Compresor Auxiliar',
            areaId: 'A002',
            description: 'Cambio de banda',
            status: WorkOrderStatus.rescheduled,
            priority: WorkOrderPriority.low,
            requestedWorkTypes: const ['corrective'],
            createdAt: nov10,
          ),
          WorkOrder(
            id: 'OT-5',
            assetId: 'A002-001',
            assetName: 'Compresor Auxiliar',
            areaId: 'A002',
            description: 'Vibración excesiva',
            status: WorkOrderStatus.completed,
            priority: WorkOrderPriority.high,
            reportId: 'AV-3',
            estimatedHours: 3.0,
            actualHours: 4.5,
            minutosPausaAcumulados: 30,
            createdAt: nov10,
            fechaInicioReal: nov10.add(const Duration(hours: 1)),
            aprobadoEn: nov10.add(const Duration(days: 5)),
            aprobadoCalidadEn: dec02, // Doble aprobación completada en Diciembre
          ),
          WorkOrder(
            id: 'OT-PM-1',
            assetId: 'A001-001',
            assetName: 'Caldera Principal',
            areaId: 'A001',
            description: 'Mantenimiento preventivo mensual',
            status: WorkOrderStatus.completed,
            priority: WorkOrderPriority.low,
            preventiveScheduleId: 'PM-1',
            requestedWorkTypes: const ['preventive'],
            actualHours: 2.0,
            createdAt: nov10,
            aprobadoCalidadEn: nov10.add(const Duration(days: 1)),
          ),
        ],
      );

      vm = DashboardViewModel(
        dashboardRepository: repo,
        getAllWorkOrdersUseCase: getAllWos,
        getAllBreakdownReportsUseCase: getAllBreakdowns,
        preventiveScheduleRepository: pmRepo,
        listarEquiposProcesoUseCase: listarProceso,
        getAreasUseCase: getAreas,
      );

      await vm.loadDashboard();
      vm.setChartPeriod(DashboardChartPeriod.ano);

      // 4 OTs abiertas en lista operativa (pending, paused, reviewPending y rescheduled)
      expect(vm.pendingWorkOrders.length, 4);
      expect(vm.isProcessAsset('A001-001'), isTrue);
      expect(vm.isProcessAsset('A001-001-01'), isTrue);
      expect(vm.isProcessAsset('A002-001'), isFalse);

      // Por defecto está en Solo Correctivas
      expect(vm.workOrderFilter, DashboardWorkOrderFilter.corrective);
      final points = vm.chartPoints;
      expect(points.length, 12);

      final jan = points[0];
      expect(jan.resolutionRate, isNull); // Sin carga -> null ('—', no 100%)

      final nov = points[10]; // Noviembre (index 10)
      final dec = points[11]; // Diciembre (index 11)

      expect(nov.averiasCount, 3);
      expect(nov.unassignedBreakdownsCount, 1);
      expect(nov.pendingWorkOrdersCount, 4); // OT-1, OT-2, OT-3, OT-4
      expect(nov.rescheduledWorkOrdersCount, 1);
      expect(nov.pausedWorkOrdersCount, 1);
      expect(nov.reviewPendingWorkOrdersCount, 1);
      expect(nov.completedWorkOrdersCount, 0); // OT-5 cerró en Dic y PM excluida

      expect(dec.completedWorkOrdersCount, 1); // OT-5 atribuida a Diciembre

      // Cambiar a Todas incluye OT-PM-1 en Noviembre
      vm.setWorkOrderFilter(DashboardWorkOrderFilter.all);
      expect(vm.chartPoints[10].completedWorkOrdersCount, 1);

      // Volver a Solo Correctivas y verificar analítica de recurrencia y tiempos reales
      vm.setWorkOrderFilter(DashboardWorkOrderFilter.corrective);
      final topAssets = vm.topFailingAssets;
      expect(topAssets, isNotEmpty);
      expect(topAssets.first.assetId, 'A002-001'); // Desempata por mayor tiempo real (4.5h)
      expect(topAssets.first.areaName, 'Servicios Generales');
      expect(
        topAssets.firstWhere((a) => a.assetId == 'A001-001').areaName,
        'Producción',
      );

      final faults = vm.recurrentFaults;
      expect(faults.first.faultLabel, 'Fuga de vapor en sello');
      expect(faults.first.occurrences, 2);
      expect(faults.first.processOccurrences, 2);

      final timeStats = vm.workOrderTimeOverview;
      expect(timeStats.totalOrders, 5); // 5 OTs correctivas
      expect(timeStats.closedOrders, 1);
      expect(timeStats.openOrders, 4);
      expect(timeStats.ordersWithRealHours, 2); // OT-1 (1.5h) + OT-5 (4.5h)
      expect(timeStats.totalRealHours, closeTo(6.0, 0.01));
      expect(timeStats.avgRealHoursPerMeasuredOrder, closeTo(3.0, 0.01));
      expect(timeStats.totalPausedMinutes, 75); // 45 + 30

      // Verificar periodo Trimestre (3 cortes mensuales) + Histórico (startDate/endDate null)
      vm.setChartPeriod(DashboardChartPeriod.trimestre);
      expect(vm.chartPoints.length, 3);
      expect(vm.isFilteredByDate, isTrue);

      vm.setChartPeriod(DashboardChartPeriod.historico);
      expect(vm.isFilteredByDate, isFalse);
      verify(() => repo.getStats(startDate: null, endDate: null)).called(1);

      expect(vm.personnelProductivity.length, 1);
      expect(vm.personnelProductivity.first.fullName, 'Edras Aplicano');
      await vm.toggleOnlyMaintenancePersonnel();
      expect(vm.onlyMaintenancePersonnel, isTrue);
    });

    test('genera bytes válidos de PDF y Excel ejecutivos', () async {
      when(() => getAllBreakdowns(any())).thenAnswer((_) async => const []);
      when(() => getAllWos(any())).thenAnswer((_) async => const []);

      vm = DashboardViewModel(
        dashboardRepository: repo,
        getAllWorkOrdersUseCase: getAllWos,
        getAllBreakdownReportsUseCase: getAllBreakdowns,
        preventiveScheduleRepository: pmRepo,
      );
      await vm.loadDashboard();

      final pdfBytes = await DashboardExecutivePdfBuilder.buildPdf(
        stats: vm.stats,
        periodLabel: vm.activePeriodDescription,
        filterLabel: vm.workOrderFilter.label,
        chartPoints: vm.chartPoints,
        topAssets: vm.topFailingAssets,
        recurrentFaults: vm.recurrentFaults,
        timeOverview: vm.workOrderTimeOverview,
        costCenters: vm.costCenterStats,
        personnelProductivity: vm.personnelProductivity,
      );
      expect(pdfBytes.length, greaterThan(500));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');

      final excelBytes = await DashboardExecutiveExcelBuilder.buildExcel(
        stats: vm.stats,
        periodLabel: vm.activePeriodDescription,
        filterLabel: vm.workOrderFilter.label,
        chartPoints: vm.chartPoints,
        topAssets: vm.topFailingAssets,
        recurrentFaults: vm.recurrentFaults,
        timeOverview: vm.workOrderTimeOverview,
        costCenters: vm.costCenterStats,
        personnelProductivity: vm.personnelProductivity,
      );
      expect(excelBytes.length, greaterThan(500));
      // XLSX es archivo ZIP -> firma 'PK'
      expect(excelBytes[0], 0x50);
      expect(excelBytes[1], 0x4B);
    });
  });
}

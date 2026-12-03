import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/app/widgets/app_dialog.dart';
import 'package:macsapractica/core/utils/text_sanitizer.dart';
import 'package:macsapractica/features/assets/domain/entities/asset.dart';
import 'package:macsapractica/features/assets/presentation/reports/asset_area_inventory_pdf_builder.dart';
import 'package:macsapractica/features/assets/presentation/reports/asset_excel_builder.dart';
import 'package:macsapractica/features/assets/presentation/reports/asset_single_pdf_builder.dart';
import 'package:macsapractica/features/breakdown_reports/domain/entities/breakdown_report.dart';
import 'package:macsapractica/features/breakdown_reports/presentation/reports/breakdown_report_excel_builder.dart';
import 'package:macsapractica/features/breakdown_reports/presentation/reports/breakdown_report_pdf_builder.dart';
import 'package:macsapractica/features/dashboard/domain/entities/cost_center_maintenance_stats.dart';
import 'package:macsapractica/features/dashboard/domain/entities/dashboard_analytics.dart';
import 'package:macsapractica/features/dashboard/domain/entities/dashboard_stats.dart';
import 'package:macsapractica/features/dashboard/presentation/reports/dashboard_executive_excel_builder.dart';
import 'package:macsapractica/features/dashboard/presentation/reports/dashboard_executive_pdf_builder.dart';
import 'package:macsapractica/features/dashboard/presentation/viewmodels/dashboard_viewmodel.dart';
import 'package:macsapractica/features/work_orders/domain/entities/work_order.dart';
import 'package:macsapractica/features/work_orders/presentation/reports/work_order_excel_builder.dart';

void main() {
  final sampleAssets = List.generate(45, (i) {
    final idx = (i + 1).toString().padLeft(3, '0');
    return Asset(
      id: 'A001-$idx',
      name: 'Bomba Centrífuga de Proceso #$idx con Nombre Largo',
      brand: 'Grundfos',
      model: 'CR-$idx',
      areaId: 'A001',
      stationId: 'E1',
      level: AssetLevel.equipment,
      ancestors: const [],
      status: i % 5 == 0 ? AssetStatus.inactive : AssetStatus.active,
      dynamicAttributes: const {'Potencia': '5 HP', 'Voltaje': '440V'},
      serial: 'SN-MACSA-2026-$idx',
      observations: 'Equipo crítico de bombeo',
      esEquipoProceso: i % 2 == 0,
      createdAt: DateTime(2026, 1, 15),
      statusHistory: [
        AssetStatusPeriod(
          status: AssetStatus.active,
          startedAt: DateTime(2026, 1, 15),
          endedAt: i % 5 == 0 ? DateTime(2026, 11, 1) : null,
          areaId: 'A001',
        ),
        if (i % 5 == 0)
          AssetStatusPeriod(
            status: AssetStatus.inactive,
            startedAt: DateTime(2026, 11, 1),
            areaId: 'A001',
            reason: 'Falla mecánica en sello',
          ),
      ],
    );
  });

  final sampleOrders = [
    WorkOrder(
      id: 'OT-2026-0001',
      correlativeNumber: 'OT-2026-0001',
      assetId: 'A001-001',
      assetName: 'Bomba Centrífuga de Proceso #001',
      areaId: 'A001',
      areaName: 'Clasificado',
      description: 'Mantenimiento preventivo y ajuste de sello mecánico',
      status: WorkOrderStatus.completed,
      priority: WorkOrderPriority.high,
      requestedWorkTypes: const ['preventive', 'mechanical'],
      assignedTo: 'Edras Aplicano',
      estimatedHours: 3.0,
      actualHours: 2.5,
      scheduledDate: DateTime(2026, 11, 20),
      createdAt: DateTime(2026, 11, 18),
      materials: const [
        WorkOrderMaterial(description: 'Sello mecánico 2 pulgadas', quantity: 2, unit: 'pz'),
      ],
    ),
    WorkOrder(
      id: 'OT-2026-0002',
      correlativeNumber: 'OT-2026-0002',
      assetId: 'A001-002',
      assetName: 'Bomba Centrífuga de Proceso #002',
      areaId: 'A001',
      areaName: 'Clasificado',
      description: 'Inspección eléctrica pendiente',
      status: WorkOrderStatus.pending,
      priority: WorkOrderPriority.medium,
      requestedWorkTypes: const ['corrective'],
      assignedTo: 'Tecnico 1',
      estimatedHours: 1.5,
      actualHours: 0.0,
      scheduledDate: DateTime(2026, 11, 22),
      createdAt: DateTime(2026, 11, 19),
    ),
  ];

  final sampleBreakdowns = [
    BreakdownReport(
      id: '101',
      assetId: 'A001-001',
      assetName: 'Bomba Centrífuga de Proceso #001',
      areaId: 'A001',
      description: 'Vibración excesiva en rodamiento principal ≥ umbral nominal',
      severity: BreakdownSeverity.high,
      reportedByUserId: '5',
      reportedByUserName: 'Supervisor Planta',
      reportedAt: DateTime(2026, 12, 1, 8, 30),
      status: BreakdownReportStatus.resolved,
      resolvedAt: DateTime(2026, 12, 1, 14, 0),
      resolvedByUserName: 'Jefe Mantenimiento',
    ),
    BreakdownReport(
      id: '102',
      assetId: 'A001-002',
      assetName: 'Bomba Centrífuga de Proceso #002',
      areaId: 'A001',
      description: 'Fuga menor en empaque reportada',
      severity: BreakdownSeverity.medium,
      reportedByUserId: '5',
      reportedByUserName: 'Supervisor Planta',
      reportedAt: DateTime(2026, 12, 2, 9, 0),
      status: BreakdownReportStatus.reported,
    ),
  ];

  group('Calidad Excel: tipos numéricos reales, anchos ajustados y banners', () {
    test('WorkOrderExcelBuilder guarda KPIs numéricos reales y ajusta columnas', () async {
      final bytes = await WorkOrderExcelBuilder.buildWorkOrdersExcel(
        workOrders: sampleOrders,
        areaNamesMap: const {'A001': 'Clasificado'},
      );
      final book = Excel.decodeBytes(bytes);
      expect(book.sheets.keys, containsAll(['Órdenes de Trabajo', 'Materiales y Repuestos']));

      final sheet = book['Órdenes de Trabajo'];
      expect(sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 4)).value, isA<IntCellValue>());
      expect(sheet.cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: 4)).value, isA<DoubleCellValue>());
      expect(sheet.getColumnWidth(2), greaterThan(12.0));
      expect(sheet.spannedItems, isNotEmpty);
    });

    test('BreakdownReportExcelBuilder guarda KPIs numéricos reales y crea Resumen por Área', () async {
      final bytes = await BreakdownReportExcelBuilder.buildBreakdownExcel(
        reports: sampleBreakdowns,
        areaNamesMap: const {'A001': 'Clasificado'},
      );
      final book = Excel.decodeBytes(bytes);
      expect(book.sheets.keys, containsAll(['Averías e Incidencias', 'Resumen por Área']));

      final s1 = book['Averías e Incidencias'];
      expect(s1.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 4)).value, isA<IntCellValue>());
      expect(s1.cell(CellIndex.indexByColumnRow(columnIndex: 7, rowIndex: 4)).value, isA<DoubleCellValue>());
      expect(s1.getColumnWidth(2), greaterThan(12.0));
      expect(s1.spannedItems, isNotEmpty);
    });

    test('AssetExcelBuilder incluye KPIs, observaciones, formatos reales y anchos ajustados', () async {
      final bytes = await AssetExcelBuilder.buildInventoryExcel(
        assets: sampleAssets.take(6).toList(),
        areaNamesMap: const {'A001': 'Clasificado'},
      );
      final book = Excel.decodeBytes(bytes);
      final s1 = book['Inventario de Activos'];
      expect(book.sheets.keys, containsAll(['Inventario de Activos', 'Historial de Estados y Paradas']));
      expect(s1.spannedItems, isNotEmpty);
      expect(s1.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 4)).value, isA<IntCellValue>());
      expect(s1.getColumnWidth(13), greaterThan(20.0));
    });

    test('DashboardExecutiveExcelBuilder ajusta columnas en 5 hojas y usa números reales en KPIs', () async {
      const stats = DashboardStats(
        totalAssets: 45,
        activeAssets: 36,
        parentInactiveAssets: 9,
        processParentTotalAssets: 23,
        processParentActiveAssets: 18,
        generalParentTotalAssets: 22,
        generalParentActiveAssets: 18,
        pendingWorkOrders: 5,
        inProgressWorkOrders: 2,
        completedWorkOrders: 10,
        activeSchedules: 4,
        totalKardexLogs: 30,
        openBreakdowns: 3,
        unassignedBreakdowns: 1,
        openProcessBreakdowns: 2,
        openGeneralBreakdowns: 1,
        pmComplianceRate: 92.5,
      );
      final bytes = await DashboardExecutiveExcelBuilder.buildExcel(
        stats: stats,
        periodLabel: 'Mes actual',
        filterLabel: 'Todas',
        chartPoints: [
          DashboardChartPoint(
            label: 'Sem 1',
            sublabel: '01-07',
            averiasCount: 2,
            pendingWorkOrdersCount: 3,
            completedWorkOrdersCount: 2,
            startDate: DateTime(2026, 12, 1),
            endDate: DateTime(2026, 12, 7),
          ),
        ],
        topAssets: const [],
        recurrentFaults: const [],
        timeOverview: const WorkOrderTimeOverview(
          totalOrders: 1,
          closedOrders: 1,
          openOrders: 0,
          ordersWithRealHours: 1,
          totalRealHours: 2.5,
          totalEstimatedHours: 3.0,
          avgRealHoursPerMeasuredOrder: 2.5,
          totalPausedMinutes: 15,
          avgPausedMinutes: 15.0,
          items: [],
        ),
        costCenters: const [
          CostCenterMaintenanceStats(
            areaId: 'A001',
            areaName: 'Clasificado',
            costCenter: 'CC-100',
            totalMaintenance: 1,
            completed: 1,
            inProgress: 0,
            cancelled: 0,
            corrective: 0,
            preventive: 1,
            predictive: 0,
            improvement: 0,
            otherTypes: 0,
            totalRealHours: 2.5,
            totalEstimatedHours: 3.0,
          ),
        ],
      );
      final book = Excel.decodeBytes(bytes);
      expect(book.sheets.length, 5);
      final s1 = book['Resumen y Balance'];
      expect(s1.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 4)).value, isA<IntCellValue>());
      expect(s1.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 5)).value, isA<IntCellValue>());
      expect(s1.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 6)).value, isA<DoubleCellValue>());
      expect(s1.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 9)).value, isA<DoubleCellValue>());
      expect(s1.getColumnWidth(0), greaterThan(12.0));
    });
  });

  group('Calidad PDF: paginación multipágina, sanitización y formato OT', () {
    test('AssetAreaInventoryPdfBuilder pagina 45 activos en 1 área sin lanzar excepción', () async {
      final bytes = await AssetAreaInventoryPdfBuilder.buildPdf(
        assets: sampleAssets,
        areaNamesMap: const {'A001': 'Clasificado'},
        dateFilterLabel: 'Mes actual',
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(2000));
    });

    test('AssetSinglePdfBuilder genera ficha técnica con observaciones sin desbordes', () async {
      final bytes = await AssetSinglePdfBuilder.buildPdf(
        asset: sampleAssets.first,
        areaName: 'Clasificado',
        subComponents: [sampleAssets[1]],
        startDate: DateTime(2026, 11, 1),
        endDate: DateTime(2026, 12, 1),
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(1500));
    });

    test('BreakdownReportPdfBuilder y DashboardExecutivePdfBuilder generan PDF válidos', () async {
      final bBytes = await BreakdownReportPdfBuilder.buildPdf(
        reports: sampleBreakdowns,
        areaNamesMap: const {'A001': 'Clasificado'},
      );
      final dBytes = await DashboardExecutivePdfBuilder.buildPdf(
        stats: const DashboardStats(
          totalAssets: 10,
          activeAssets: 9,
          pendingWorkOrders: 2,
          inProgressWorkOrders: 1,
          completedWorkOrders: 5,
          activeSchedules: 3,
          totalKardexLogs: 12,
        ),
        periodLabel: 'Todo el histórico',
        filterLabel: 'Todas',
        chartPoints: const [],
        topAssets: const [],
        recurrentFaults: const [],
        timeOverview: const WorkOrderTimeOverview(
          totalOrders: 0,
          closedOrders: 0,
          openOrders: 0,
          ordersWithRealHours: 0,
          totalRealHours: 0,
          totalEstimatedHours: 0,
          avgRealHoursPerMeasuredOrder: 0,
          totalPausedMinutes: 0,
          avgPausedMinutes: 0,
          items: [],
        ),
        costCenters: const [],
      );
      expect(String.fromCharCodes(bBytes.take(5)), '%PDF-');
      expect(String.fromCharCodes(dBytes.take(5)), '%PDF-');
    });

    test('TextSanitizer normaliza símbolos fuera de Helvetica WinAnsi', () {
      expect(TextSanitizer.cleanDescription('Vibración ≥ 5 → revisar ✔'), 'Vibración >= 5 -> revisar OK');
    });
  });

  group('Responsividad móvil 320px en AppDialog', () {
    testWidgets('AppDialog con acciones largas y teclado no desborda en 320x640', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppDialog(
              icon: const Icon(Icons.warning_amber_rounded),
              title: const Text('Título sumamente largo de confirmación en dispositivo móvil'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  8,
                  (i) => Text('Línea informativa de prueba número $i con detalle largo para móvil.'),
                ),
              ),
              actions: [
                TextButton(onPressed: () {}, child: const Text('Cancelar Operación')),
                FilledButton(onPressed: () {}, child: const Text('Confirmar Acción Definitiva')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}

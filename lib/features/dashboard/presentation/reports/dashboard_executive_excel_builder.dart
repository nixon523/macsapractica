import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../../../core/reports/excel_report_helper.dart';
import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/cost_center_maintenance_stats.dart';
import '../../domain/entities/dashboard_analytics.dart';
import '../../domain/entities/dashboard_stats.dart';
import '../viewmodels/dashboard_viewmodel.dart';

class _ExcelCellSpec {
  const _ExcelCellSpec(
    this.value, {
    this.align = HorizontalAlign.Left,
    this.numberFormat = NumFormat.standard_0,
    this.bold = false,
    this.wrapText = false,
  });

  final CellValue value;
  final HorizontalAlign align;
  final NumFormat numberFormat;
  final bool bold;
  final bool wrapText;
}

/// Generador de libro Excel (.xlsx) ejecutivo de 5 hojas para toma de decisiones CMMS.
class DashboardExecutiveExcelBuilder {
  static Future<Uint8List> buildExcel({
    required DashboardStats? stats,
    required String periodLabel,
    required String filterLabel,
    required List<DashboardChartPoint> chartPoints,
    required List<AssetFailureSummary> topAssets,
    required List<RecurrentFaultSummary> recurrentFaults,
    required WorkOrderTimeOverview timeOverview,
    required List<CostCenterMaintenanceStats> costCenters,
    List<PersonnelProductivityStats> personnelProductivity = const [],
  }) async {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    const sheet1Name = 'Resumen y Balance';
    excel.rename(defaultSheet, sheet1Name);

    final headerStyle = ExcelReportHelper.tableHeaderStyle(bgHex: '#1E3A8A');
    final cleanPeriod = TextSanitizer.cleanDescription(periodLabel);
    final cleanFilter = TextSanitizer.cleanDescription(filterLabel);
    final generatedAt = ExcelReportHelper.formatDateTime(DateTime.now());

    // ------------------------------------------------------------------
    // HOJA 1: Resumen Ejecutivo y Balance Operativo
    // ------------------------------------------------------------------
    final s1 = excel[sheet1Name];
    ExcelReportHelper.writeMergedBanner(
      s1,
      title: 'TABLERO EJECUTIVO DE CONTROL · GRUPO MACSA CMMS',
      subtitle:
          'Periodo: $cleanPeriod  |  Filtro: $cleanFilter  |  Generado: $generatedAt',
      columnCount: 8,
    );

    _writeHeaderRow(s1, 3, const [
      'Indicador Clave',
      'Valor',
      'Detalle / Desglose',
    ], headerStyle);

    final kpiRows = <List<_ExcelCellSpec>>[
      [
        _textSpec('Activos Padre Operativos', bold: true),
        _intSpec(stats?.activeAssets ?? 0, bold: true),
        _textSpec(
          'Total vigentes: ${stats?.totalAssets ?? 0} | Proceso: ${stats?.processParentActiveAssets ?? 0}/${stats?.processParentTotalAssets ?? 0} | Generales: ${stats?.generalParentActiveAssets ?? 0}/${stats?.generalParentTotalAssets ?? 0}',
          wrapText: true,
        ),
      ],
      [
        _textSpec('Total Activos Padre Vigentes', bold: true),
        _intSpec(stats?.totalAssets ?? 0, bold: true),
        _textSpec(
          'Proceso: ${stats?.processParentTotalAssets ?? 0} | Generales: ${stats?.generalParentTotalAssets ?? 0}',
          wrapText: true,
        ),
      ],
      [
        _textSpec('Operatividad Activos Padre (%)', bold: true),
        _pctSpec(stats?.parentOperativityPct ?? 100.0, bold: true),
        _textSpec(
          'Inactivos padre: ${stats?.parentInactiveAssets ?? 0} | Traspasados hist.: ${stats?.parentTransferredAssets ?? 0}',
          wrapText: true,
        ),
      ],
      [
        _textSpec('Averías Abiertas', bold: true),
        _intSpec(stats?.openBreakdowns ?? 0, bold: true),
        _textSpec(
          'Equipos de proceso: ${stats?.openProcessBreakdowns ?? 0} | Generales: ${stats?.openGeneralBreakdowns ?? 0} | Sin OT: ${stats?.unassignedBreakdowns ?? 0}',
          wrapText: true,
        ),
      ],
      [
        _textSpec('Órdenes de Trabajo Abiertas', bold: true),
        _intSpec(stats?.pendingWorkOrders ?? 0, bold: true),
        _textSpec(
          'Espera: ${stats?.waitingWorkOrders ?? 0} | Progreso: ${stats?.inProgressWorkOrders ?? 0} | Pausadas: ${stats?.pausedWorkOrders ?? 0} | Por validar: ${stats?.reviewPendingWorkOrders ?? 0} | Reprog.: ${stats?.rescheduledWorkOrders ?? 0}',
          wrapText: true,
        ),
      ],
      [
        _textSpec('Cumplimiento Preventivo (PM)', bold: true),
        _pctSpec(stats?.pmComplianceRate ?? 100.0, bold: true),
        _textSpec(
          'Planes activos: ${stats?.activeSchedules ?? 0} | Vencidos: ${stats?.overdueSchedules ?? 0} | Próximos 7d: ${stats?.urgentSchedules ?? 0}',
          wrapText: true,
        ),
      ],
    ];
    for (var i = 0; i < kpiRows.length; i++) {
      _writeStyledRow(s1, 4 + i, kpiRows[i], zebra: i.isOdd);
    }

    const chartStartRow = 11;
    _writeHeaderRow(s1, chartStartRow, const [
      'Corte',
      'Rango',
      'Averías Reportadas',
      'Sin OT Asignada',
      'OTs Abiertas',
      'OTs Cerradas (fecha aprobación)',
      'OTs Canceladas',
      'Efectividad %',
    ], headerStyle);

    for (var i = 0; i < chartPoints.length; i++) {
      final p = chartPoints[i];
      final rate = p.resolutionRate;
      _writeStyledRow(
        s1,
        chartStartRow + 1 + i,
        [
          _textSpec(p.label, bold: true),
          _textSpec(p.sublabel),
          _intSpec(p.averiasCount),
          _intSpec(p.unassignedBreakdownsCount),
          _intSpec(p.pendingWorkOrdersCount),
          _intSpec(p.completedWorkOrdersCount),
          _intSpec(p.cancelledWorkOrdersCount),
          rate != null
              ? _pctSpec(rate)
              : _textSpec('—', align: HorizontalAlign.Center),
        ],
        zebra: i.isOdd,
      );
    }

    final s1TotalIdx = chartStartRow + 1 + chartPoints.length;
    _writeTotalRow(s1, s1TotalIdx, [
      _textSpec('TOTAL PERIODO', bold: true),
      _textSpec('', align: HorizontalAlign.Center),
      _intSpec(chartPoints.fold<int>(0, (s, p) => s + p.averiasCount)),
      _intSpec(
        chartPoints.fold<int>(0, (s, p) => s + p.unassignedBreakdownsCount),
      ),
      _intSpec(
        chartPoints.fold<int>(0, (s, p) => s + p.pendingWorkOrdersCount),
      ),
      _intSpec(
        chartPoints.fold<int>(0, (s, p) => s + p.completedWorkOrdersCount),
      ),
      _intSpec(
        chartPoints.fold<int>(0, (s, p) => s + p.cancelledWorkOrdersCount),
      ),
      _textSpec('—', align: HorizontalAlign.Center),
    ]);

    ExcelReportHelper.autoFitColumnsAndRows(
      s1,
      skipWidthRows: const {0, 1},
      wrappedCols: const {0, 2},
      minWidths: const {0: 24.0, 1: 16.0},
      fixedRowHeights: {
        0: 30.0,
        1: 22.0,
        3: 24.0,
        chartStartRow: 28.0,
      },
    );

    // ------------------------------------------------------------------
    // HOJA 2: Equipos Críticos y Fallas Recurrentes
    // ------------------------------------------------------------------
    final s2 = excel['Equipos y Fallas Recurrentes'];
    ExcelReportHelper.writeMergedBanner(
      s2,
      title: 'TOP EQUIPOS CON RECURRENCIA DE FALLAS Y AVERÍAS FRECUENTES',
      subtitle: 'Periodo: $cleanPeriod  |  Filtro: $cleanFilter',
      columnCount: 9,
    );

    _writeHeaderRow(s2, 3, const [
      'Ranking',
      'Código Activo',
      'Equipo',
      'Área',
      'Criticidad',
      'Total Averías',
      'Averías Abiertas',
      'OTs Correctivas',
      'Horas Reales (h)',
    ], headerStyle);

    for (var i = 0; i < topAssets.length; i++) {
      final a = topAssets[i];
      _writeStyledRow(
        s2,
        4 + i,
        [
          _intSpec(i + 1, align: HorizontalAlign.Center, bold: true),
          _textSpec(a.assetId, align: HorizontalAlign.Center, bold: true),
          _textSpec(a.assetName, wrapText: true),
          _textSpec(a.areaName, wrapText: true),
          _textSpec(
            a.isProcessEquipment ? 'Equipo Proceso (Producción)' : 'General',
            align: HorizontalAlign.Center,
          ),
          _intSpec(a.breakdownCount),
          _intSpec(a.openBreakdownsCount),
          _intSpec(a.correctiveWorkOrdersCount),
          _decimalSpec(a.totalRealHours),
        ],
        zebra: i.isOdd,
      );
    }

    final faultHeaderRow = 6 + topAssets.length;
    _writeHeaderRow(s2, faultHeaderRow, const [
      '#',
      'Descripción de Falla Recurrente',
      'Ocurrencias',
      'Equipos Afectados',
      'Impacto en Proceso',
      'Abiertas Actualmente',
      'Horas Reales Totales (h)',
      'Promedio Horas / Falla (h)',
      'Último Reporte',
    ], headerStyle);

    for (var i = 0; i < recurrentFaults.length; i++) {
      final f = recurrentFaults[i];
      _writeStyledRow(
        s2,
        faultHeaderRow + 1 + i,
        [
          _intSpec(i + 1, align: HorizontalAlign.Center, bold: true),
          _textSpec(f.faultLabel, wrapText: true),
          _intSpec(f.occurrences),
          _intSpec(f.affectedAssetsCount),
          _intSpec(f.processOccurrences),
          _intSpec(f.openCount),
          _decimalSpec(f.totalRealHours),
          _decimalSpec(f.avgRealHours),
          _textSpec(
            _fmtDateTime(f.lastReportedAt),
            align: HorizontalAlign.Center,
          ),
        ],
        zebra: i.isOdd,
      );
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      s2,
      skipWidthRows: const {0, 1},
      wrappedCols: const {1, 2, 3},
      fixedRowHeights: {
        0: 30.0,
        1: 22.0,
        3: 26.0,
        faultHeaderRow: 26.0,
      },
    );

    // ------------------------------------------------------------------
    // HOJA 3: Tiempos Reales por Orden de Trabajo (Individual y General)
    // ------------------------------------------------------------------
    final s3 = excel['Tiempos Reales OTs'];
    ExcelReportHelper.writeMergedBanner(
      s3,
      title: 'TIEMPOS REALES POR ORDEN DE TRABAJO (GENERAL E INDIVIDUAL)',
      subtitle:
          'OTs: ${timeOverview.totalOrders}  |  Total Horas Reales: ${timeOverview.totalRealHours.toStringAsFixed(2)} h  |  MTTR Promedio: ${timeOverview.avgRealHoursPerMeasuredOrder.toStringAsFixed(2)} h  |  Pausas: ${timeOverview.totalPausedMinutes} min',
      columnCount: 15,
    );

    _writeHeaderRow(s3, 3, const [
      'Folio OT',
      'Código Activo',
      'Nombre Equipo',
      'Criticidad',
      'Tipo Ejecución',
      'Personal / Contratista',
      'Descripción',
      'Fecha Creación',
      'Inicio Real',
      'Fecha Cierre / Aprobación',
      'Hrs Estimadas',
      'Hrs Reales',
      'Desviación (h)',
      'Pausas (min)',
      'Estado',
    ], headerStyle);

    for (var i = 0; i < timeOverview.items.length; i++) {
      final item = timeOverview.items[i];
      final wo = item.workOrder;
      _writeStyledRow(
        s3,
        4 + i,
        [
          _textSpec(
            wo.displayCorrelative,
            align: HorizontalAlign.Center,
            bold: true,
          ),
          _textSpec(wo.assetId, align: HorizontalAlign.Center),
          _textSpec(wo.assetName, wrapText: true),
          _textSpec(
            item.isProcessEquipment ? 'Proceso (Producción)' : 'General',
            align: HorizontalAlign.Center,
          ),
          _textSpec(
            wo.esPersonalExterno
                ? 'Personal Externo (Contratista)'
                : 'Personal Interno',
            align: HorizontalAlign.Center,
          ),
          _textSpec(
            wo.esPersonalExterno
                ? 'Personal Externo (Contratista)'
                : (wo.assignedTo ?? 'Sin asignar'),
            wrapText: true,
          ),
          _textSpec(wo.description, wrapText: true),
          _textSpec(_fmtDateTime(item.createdAt), align: HorizontalAlign.Center),
          _textSpec(_fmtDateTime(item.startedAt), align: HorizontalAlign.Center),
          _textSpec(_fmtDateTime(item.closedAt), align: HorizontalAlign.Center),
          item.estimatedHours != null
              ? _decimalSpec(item.estimatedHours!)
              : _textSpec('-', align: HorizontalAlign.Center),
          item.realHours != null
              ? _decimalSpec(item.realHours!)
              : _textSpec('-', align: HorizontalAlign.Center),
          item.varianceHours != null
              ? _decimalSpec(item.varianceHours!)
              : _textSpec('-', align: HorizontalAlign.Center),
          _intSpec(item.pausedMinutes),
          _textSpec(
            wo.statusLabel,
            align: HorizontalAlign.Center,
            bold: true,
          ),
        ],
        zebra: i.isOdd,
      );
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      s3,
      skipWidthRows: const {0, 1},
      wrappedCols: const {2, 5, 6},
      fixedRowHeights: const {0: 30.0, 1: 22.0, 3: 28.0},
    );

    // ------------------------------------------------------------------
    // HOJA 4: Centros de Costo
    // ------------------------------------------------------------------
    final s4 = excel['Centros de Costo'];
    ExcelReportHelper.writeMergedBanner(
      s4,
      title: 'MANTENIMIENTOS Y HORAS POR CENTRO DE COSTO',
      subtitle: 'Periodo: $cleanPeriod  |  Filtro: $cleanFilter',
      columnCount: 11,
    );

    _writeHeaderRow(s4, 3, const [
      'Centro Costo',
      'Área',
      'Total Mttos',
      'Completados',
      'En Proceso',
      'Canceladas',
      'Correctivos',
      'Preventivos',
      'Predictivos',
      'Mejoras',
      'Horas Reales (h)',
    ], headerStyle);

    for (var i = 0; i < costCenters.length; i++) {
      final c = costCenters[i];
      _writeStyledRow(
        s4,
        4 + i,
        [
          _textSpec(c.costCenter, align: HorizontalAlign.Center, bold: true),
          _textSpec(c.areaName, wrapText: true),
          _intSpec(c.totalMaintenance),
          _intSpec(c.completed),
          _intSpec(c.inProgress),
          _intSpec(c.cancelled),
          _intSpec(c.corrective),
          _intSpec(c.preventive),
          _intSpec(c.predictive),
          _intSpec(c.improvement),
          _decimalSpec(c.totalRealHours),
        ],
        zebra: i.isOdd,
      );
    }

    if (costCenters.isNotEmpty) {
      final totalRowIdx = 4 + costCenters.length;
      _writeTotalRow(s4, totalRowIdx, [
        _textSpec('TOTAL', align: HorizontalAlign.Center, bold: true),
        _textSpec('${costCenters.length} centros', bold: true),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.totalMaintenance)),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.completed)),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.inProgress)),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.cancelled)),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.corrective)),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.preventive)),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.predictive)),
        _intSpec(costCenters.fold<int>(0, (s, c) => s + c.improvement)),
        _decimalSpec(
          costCenters.fold<double>(0.0, (s, c) => s + c.totalRealHours),
        ),
      ]);
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      s4,
      skipWidthRows: const {0, 1},
      wrappedCols: const {1},
      fixedRowHeights: const {0: 30.0, 1: 22.0, 3: 26.0},
    );

    // ------------------------------------------------------------------
    // HOJA 5: Productividad Personal y Contratistas
    // ------------------------------------------------------------------
    final s5 = excel['Productividad Personal'];
    ExcelReportHelper.writeMergedBanner(
      s5,
      title: 'PRODUCTIVIDAD DE PERSONAL TÉCNICO Y MANTENIMIENTO EXTERNO',
      subtitle:
          'Periodo: $cleanPeriod  |  OTs Internas: ${stats?.internalWorkOrdersInPeriod ?? 0}  |  OTs Externas (Contratistas): ${stats?.externalWorkOrdersInPeriod ?? 0} (${(stats?.externalRealHoursInPeriod ?? 0.0).toStringAsFixed(1)} h)',
      columnCount: 13,
    );

    _writeHeaderRow(s5, 3, const [
      'Ranking',
      'Colaborador',
      'Área',
      'Puesto',
      'Antigüedad',
      'OTs Totales',
      'OTs Completadas',
      'En Proceso / Pausadas',
      'Pendientes',
      'Correctivas / Preventivas',
      'Horas Reales Trabajadas',
      'Promedio Horas / OT',
      'En Curso Ahora (min)',
    ], headerStyle);

    for (var i = 0; i < personnelProductivity.length; i++) {
      final p = personnelProductivity[i];
      _writeStyledRow(
        s5,
        4 + i,
        [
          _intSpec(i + 1, align: HorizontalAlign.Center, bold: true),
          _textSpec(p.fullName, bold: true, wrapText: true),
          _textSpec(p.areaName, wrapText: true),
          _textSpec(p.position, wrapText: true),
          _textSpec(p.formattedTenure, align: HorizontalAlign.Center),
          _intSpec(p.totalOrders),
          _intSpec(p.completedOrders),
          _intSpec(p.inProgressOrPausedOrders),
          _intSpec(p.pendingOrders),
          _textSpec(
            '${p.correctiveOrders} / ${p.preventiveOrders}',
            align: HorizontalAlign.Center,
          ),
          _decimalSpec(p.totalRealHours),
          _decimalSpec(p.avgHoursPerOrder),
          _intSpec(p.activeRunningMinutes),
        ],
        zebra: i.isOdd,
      );
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      s5,
      skipWidthRows: const {0, 1},
      wrappedCols: const {1, 2, 3},
      fixedRowHeights: const {0: 30.0, 1: 22.0, 3: 28.0},
    );

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const []);
  }

  static _ExcelCellSpec _textSpec(
    String? raw, {
    HorizontalAlign align = HorizontalAlign.Left,
    bool bold = false,
    bool wrapText = false,
  }) =>
      _ExcelCellSpec(
        TextCellValue(TextSanitizer.cleanDescription(raw ?? '')),
        align: align,
        bold: bold,
        wrapText: wrapText,
      );

  static _ExcelCellSpec _intSpec(
    int val, {
    HorizontalAlign align = HorizontalAlign.Right,
    bool bold = false,
  }) =>
      _ExcelCellSpec(
        IntCellValue(val),
        align: align,
        numberFormat: ExcelReportHelper.intFmt,
        bold: bold,
      );

  static _ExcelCellSpec _decimalSpec(
    double val, {
    HorizontalAlign align = HorizontalAlign.Right,
    bool bold = false,
  }) =>
      _ExcelCellSpec(
        DoubleCellValue(double.parse(val.toStringAsFixed(2))),
        align: align,
        numberFormat: ExcelReportHelper.decimalFmt,
        bold: bold,
      );

  static _ExcelCellSpec _pctSpec(
    double pct0to100, {
    HorizontalAlign align = HorizontalAlign.Right,
    bool bold = false,
  }) =>
      _ExcelCellSpec(
        DoubleCellValue(double.parse((pct0to100 / 100.0).toStringAsFixed(4))),
        align: align,
        numberFormat: ExcelReportHelper.pctFmt,
        bold: bold,
      );

  static void _writeHeaderRow(
    Sheet sheet,
    int rowIndex,
    List<String> headers,
    CellStyle headerStyle,
  ) {
    for (var col = 0; col < headers.length; col++) {
      ExcelReportHelper.setCell(
        sheet,
        col,
        rowIndex,
        TextCellValue(headers[col]),
        headerStyle,
      );
    }
  }

  static void _writeStyledRow(
    Sheet sheet,
    int rowIndex,
    List<_ExcelCellSpec> specs, {
    bool zebra = false,
  }) {
    for (var col = 0; col < specs.length; col++) {
      final spec = specs[col];
      ExcelReportHelper.setCell(
        sheet,
        col,
        rowIndex,
        spec.value,
        ExcelReportHelper.dataStyle(
          align: spec.align,
          bold: spec.bold,
          wrapText: spec.wrapText,
          zebra: zebra,
          numberFormat: spec.numberFormat,
        ),
      );
    }
  }

  static void _writeTotalRow(
    Sheet sheet,
    int rowIndex,
    List<_ExcelCellSpec> specs,
  ) {
    for (var col = 0; col < specs.length; col++) {
      final spec = specs[col];
      ExcelReportHelper.setCell(
        sheet,
        col,
        rowIndex,
        spec.value,
        ExcelReportHelper.totalRowStyle(
          align: spec.align,
          numberFormat: spec.numberFormat,
        ),
      );
    }
  }

  static String _fmtDateTime(DateTime? d) {
    if (d == null) return '—';
    return ExcelReportHelper.formatDateTime(d.toLocal());
  }
}

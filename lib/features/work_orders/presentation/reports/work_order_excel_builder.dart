import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../../../core/reports/excel_report_helper.dart';
import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/work_order.dart';

/// Generador de libros nativos Microsoft Excel (.xlsx) para Órdenes de Trabajo de Grupo Macsa.
/// Incluye resumen ejecutivo en cabecera, desglose detallado con formato formal, fila de totales
/// y hoja de materiales / refacciones vinculadas.
class WorkOrderExcelBuilder {
  static Future<Uint8List> buildWorkOrdersExcel({
    required List<WorkOrder> workOrders,
    Map<String, String> areaNamesMap = const {},
    String reportTitle = 'Reporte Consolidado de Órdenes de Trabajo - Grupo Macsa',
    String? dateFilterLabel,
  }) async {
    final excel = Excel.createExcel();

    // ─────────────────────────────────────────────────────────────
    // Hoja 1: Órdenes de Trabajo
    // ─────────────────────────────────────────────────────────────
    final defaultSheet = excel.getDefaultSheet();
    const sheetName = 'Órdenes de Trabajo';
    excel.rename(defaultSheet ?? 'Sheet1', sheetName);
    final Sheet sheet = excel[sheetName];

    final kpiLabelStyle = ExcelReportHelper.kpiLabelStyle();
    final headerStyle = ExcelReportHelper.tableHeaderStyle();

    // Métricas para bloque KPI superior
    final totalCount = workOrders.length;
    final pendingCount = workOrders.where((o) => o.status == WorkOrderStatus.pending).length;
    final inProgressCount = workOrders.where((o) => o.status == WorkOrderStatus.inProgress).length;
    final completedCount = workOrders.where((o) => o.status == WorkOrderStatus.completed).length;
    final cancelledCount = workOrders.where((o) => o.status == WorkOrderStatus.cancelled).length;
    final compliancePct = totalCount > 0 ? (completedCount / totalCount) * 100.0 : 0.0;

    double totalEstHours = 0.0;
    double totalActHours = 0.0;
    for (final o in workOrders) {
      totalEstHours += (o.estimatedHours ?? 0.0);
      totalActHours += (o.actualHours ?? 0.0);
    }
    final totalDesvHours = totalActHours - totalEstHours;

    // Cabeceras de la tabla principal (16 columnas)
    const headers = [
      'Folio OT',
      'Código Activo',
      'Nombre del Activo',
      'Área',
      'Clasificación',
      'Tipos de Trabajo',
      'Prioridad',
      'Estado',
      'Técnico Asignado',
      'Horas Estimadas',
      'Horas Reales',
      'Desviación Horas',
      'Fecha Programada',
      'Fecha Creación',
      'Descripción del Trabajo',
      'Trabajo Realizado / Cierre',
    ];

    // Filas 0 y 1: Banner combinado a lo ancho de las 16 columnas
    final now = DateTime.now();
    final emissionStr =
        'Emitido: ${ExcelReportHelper.formatDateTime(now)} | Alcance: ${dateFilterLabel ?? "Todo el histórico"} | Total registros: $totalCount';
    ExcelReportHelper.writeMergedBanner(
      sheet,
      title: reportTitle,
      subtitle: emissionStr,
      columnCount: headers.length,
    );

    // Filas 3 y 4: Bloque KPI Resumen con valores numéricos y porcentajes reales
    final kpis = <(String, CellValue, CellStyle)>[
      (
        'Total OTs',
        IntCellValue(totalCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#1E3A8A',
        ),
      ),
      (
        'Pendientes',
        IntCellValue(pendingCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#D97706',
        ),
      ),
      (
        'En Progreso',
        IntCellValue(inProgressCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#0055A5',
        ),
      ),
      (
        'Completadas',
        IntCellValue(completedCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#16A34A',
        ),
      ),
      (
        'Canceladas',
        IntCellValue(cancelledCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#64748B',
        ),
      ),
      (
        '% Cumplimiento',
        DoubleCellValue(compliancePct / 100.0),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.pctFmt,
          fontColorHex: '#16A34A',
        ),
      ),
      (
        'Horas Estimadas',
        DoubleCellValue(totalEstHours),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.hoursFmt,
          fontColorHex: '#1E3A8A',
        ),
      ),
      (
        'Horas Reales',
        DoubleCellValue(totalActHours),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.hoursFmt,
          fontColorHex: '#0F172A',
        ),
      ),
    ];

    for (var k = 0; k < kpis.length; k++) {
      final (label, val, style) = kpis[k];
      ExcelReportHelper.setCell(sheet, k, 3, TextCellValue(label), kpiLabelStyle);
      ExcelReportHelper.setCell(sheet, k, 4, val, style);
    }

    // Fila 6: Cabeceras de la tabla principal
    const startDataRow = 6;
    for (var col = 0; col < headers.length; col++) {
      ExcelReportHelper.setCell(
        sheet,
        col,
        startDataRow,
        TextCellValue(headers[col]),
        headerStyle,
      );
    }

    // Filas de datos
    for (var i = 0; i < workOrders.length; i++) {
      final o = workOrders[i];
      final rowIndex = startDataRow + 1 + i;
      final isZebra = i.isOdd;

      final areaDisplay = o.areaName ?? areaNamesMap[o.areaId] ?? o.areaId ?? 'No asignada';
      final classification = o.isPreventive ? 'Preventivo' : (o.isCorrective ? 'Correctivo' : 'General');
      final workTypes = o.requestedWorkTypes.isNotEmpty ? o.requestedWorkTypes.join(', ') : '-';
      final technician = o.esPersonalExterno
          ? 'Personal Externo (Contratista)'
          : (o.assignedTo ?? 'Sin asignar');
      final estH = o.estimatedHours ?? 0.0;
      final actH = o.actualHours ?? 0.0;
      final desvH = double.parse((actH - estH).toStringAsFixed(2));
      final cleanDesc = TextSanitizer.cleanDescription(o.description);
      final rawWorkDone = o.workDoneDescription;
      final cleanWorkDone = (rawWorkDone != null && rawWorkDone.trim().isNotEmpty)
          ? TextSanitizer.cleanDescription(rawWorkDone)
          : '-';

      final (priorityBg, priorityFg) = _priorityChipColors(o.priority);
      final (statusBg, statusFg) = _statusChipColors(o.status);

      final rowData = <(CellValue, CellStyle)>[
        (
          TextCellValue(o.displayCorrelative),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, bold: true, zebra: isZebra),
        ),
        (
          TextCellValue(o.assetId),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(o.assetName),
          ExcelReportHelper.dataStyle(bold: true, wrapText: true, zebra: isZebra),
        ),
        (
          TextCellValue(areaDisplay),
          ExcelReportHelper.dataStyle(zebra: isZebra),
        ),
        (
          TextCellValue(classification),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(workTypes),
          ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
        ),
        (
          TextCellValue(o.priorityLabel),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            bold: true,
            bgHex: priorityBg,
            fontColorHex: priorityFg,
          ),
        ),
        (
          TextCellValue(o.statusLabel),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            bold: true,
            bgHex: statusBg,
            fontColorHex: statusFg,
          ),
        ),
        (
          TextCellValue(technician),
          ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
        ),
        (
          DoubleCellValue(estH),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.decimalFmt,
          ),
        ),
        (
          DoubleCellValue(actH),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.decimalFmt,
          ),
        ),
        (
          DoubleCellValue(desvH),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.decimalFmt,
          ),
        ),
        (
          TextCellValue(o.scheduledDate != null ? ExcelReportHelper.formatDate(o.scheduledDate!) : '-'),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(o.createdAt != null ? ExcelReportHelper.formatDate(o.createdAt!) : '-'),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(cleanDesc.isEmpty ? '-' : cleanDesc),
          ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
        ),
        (
          TextCellValue(cleanWorkDone.isEmpty ? '-' : cleanWorkDone),
          ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
        ),
      ];

      for (var c = 0; c < rowData.length; c++) {
        final (val, style) = rowData[c];
        ExcelReportHelper.setCell(sheet, c, rowIndex, val, style);
      }
    }

    // Fila de totales de horas en Hoja 1
    if (workOrders.isNotEmpty) {
      final totalRow = startDataRow + 1 + workOrders.length;
      final totalTextStyle = ExcelReportHelper.totalRowStyle(align: HorizontalAlign.Left);
      final totalCenterStyle = ExcelReportHelper.totalRowStyle(align: HorizontalAlign.Center);
      final totalHoursStyle = ExcelReportHelper.totalRowStyle(
        align: HorizontalAlign.Right,
        numberFormat: ExcelReportHelper.decimalFmt,
      );

      for (var c = 0; c < headers.length; c++) {
        if (c == 0) {
          ExcelReportHelper.setCell(sheet, c, totalRow, TextCellValue('TOTAL'), totalTextStyle);
        } else if (c == 2) {
          ExcelReportHelper.setCell(
            sheet,
            c,
            totalRow,
            TextCellValue('${workOrders.length} orden(es) de trabajo'),
            totalTextStyle,
          );
        } else if (c == 9) {
          ExcelReportHelper.setCell(
            sheet,
            c,
            totalRow,
            DoubleCellValue(double.parse(totalEstHours.toStringAsFixed(2))),
            totalHoursStyle,
          );
        } else if (c == 10) {
          ExcelReportHelper.setCell(
            sheet,
            c,
            totalRow,
            DoubleCellValue(double.parse(totalActHours.toStringAsFixed(2))),
            totalHoursStyle,
          );
        } else if (c == 11) {
          ExcelReportHelper.setCell(
            sheet,
            c,
            totalRow,
            DoubleCellValue(double.parse(totalDesvHours.toStringAsFixed(2))),
            totalHoursStyle,
          );
        } else {
          ExcelReportHelper.setCell(sheet, c, totalRow, TextCellValue(''), totalCenterStyle);
        }
      }
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      sheet,
      wrappedCols: const {2, 5, 8, 14, 15},
      minWidths: const {
        0: 14.0,
        1: 14.0,
        6: 12.0,
        7: 14.0,
        9: 15.0,
        10: 14.0,
        11: 15.0,
        12: 16.0,
        13: 15.0,
      },
      maxWidths: const {
        2: 36.0,
        3: 28.0,
        5: 28.0,
        8: 28.0,
        14: 48.0,
        15: 48.0,
      },
      fixedRowHeights: const {3: 24.0, 4: 24.0, 6: 26.0},
    );

    // ─────────────────────────────────────────────────────────────
    // Hoja 2: Materiales y Repuestos Utilizados
    // ─────────────────────────────────────────────────────────────
    const matSheetName = 'Materiales y Repuestos';
    final Sheet matSheet = excel[matSheetName];

    const matHeaders = [
      'Folio OT',
      'Código Activo',
      'Nombre del Activo',
      'Descripción del Material / Repuesto',
      'Cantidad',
      'Unidad',
    ];

    ExcelReportHelper.writeMergedBanner(
      matSheet,
      title: 'Materiales y Repuestos Utilizados - Órdenes de Trabajo',
      subtitle:
          'Emitido: ${ExcelReportHelper.formatDateTime(now)} | Alcance: ${dateFilterLabel ?? "Todo el histórico"} | Órdenes incluidas: $totalCount',
      columnCount: matHeaders.length,
    );

    const matHeaderRow = 3;
    for (var col = 0; col < matHeaders.length; col++) {
      ExcelReportHelper.setCell(
        matSheet,
        col,
        matHeaderRow,
        TextCellValue(matHeaders[col]),
        headerStyle,
      );
    }

    var matRow = matHeaderRow + 1;
    var matIndex = 0;
    var totalMatQuantity = 0.0;

    for (final o in workOrders) {
      for (final m in o.materials) {
        final isZebra = matIndex.isOdd;
        final cleanMatDesc = TextSanitizer.cleanDescription(m.description);
        totalMatQuantity += m.quantity;

        final rowVals = <(CellValue, CellStyle)>[
          (
            TextCellValue(o.displayCorrelative),
            ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, bold: true, zebra: isZebra),
          ),
          (
            TextCellValue(o.assetId),
            ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
          ),
          (
            TextCellValue(o.assetName),
            ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
          ),
          (
            TextCellValue(cleanMatDesc.isEmpty ? '-' : cleanMatDesc),
            ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
          ),
          (
            DoubleCellValue(m.quantity),
            ExcelReportHelper.dataStyle(
              align: HorizontalAlign.Right,
              zebra: isZebra,
              numberFormat: ExcelReportHelper.decimalFmt,
            ),
          ),
          (
            TextCellValue(m.unit),
            ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
          ),
        ];

        for (var c = 0; c < rowVals.length; c++) {
          final (val, style) = rowVals[c];
          ExcelReportHelper.setCell(matSheet, c, matRow, val, style);
        }
        matRow++;
        matIndex++;
      }
    }

    // Fila de totales de cantidad en Hoja 2
    if (matIndex > 0) {
      final totalTextStyle = ExcelReportHelper.totalRowStyle(align: HorizontalAlign.Left);
      final totalCenterStyle = ExcelReportHelper.totalRowStyle(align: HorizontalAlign.Center);
      final totalQtyStyle = ExcelReportHelper.totalRowStyle(
        align: HorizontalAlign.Right,
        numberFormat: ExcelReportHelper.decimalFmt,
      );

      for (var c = 0; c < matHeaders.length; c++) {
        if (c == 0) {
          ExcelReportHelper.setCell(matSheet, c, matRow, TextCellValue('TOTAL'), totalTextStyle);
        } else if (c == 3) {
          ExcelReportHelper.setCell(
            matSheet,
            c,
            matRow,
            TextCellValue('$matIndex material(es) / repuesto(s)'),
            totalTextStyle,
          );
        } else if (c == 4) {
          ExcelReportHelper.setCell(
            matSheet,
            c,
            matRow,
            DoubleCellValue(double.parse(totalMatQuantity.toStringAsFixed(2))),
            totalQtyStyle,
          );
        } else {
          ExcelReportHelper.setCell(matSheet, c, matRow, TextCellValue(''), totalCenterStyle);
        }
      }
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      matSheet,
      wrappedCols: const {2, 3},
      minWidths: const {0: 14.0, 1: 14.0, 4: 13.0, 5: 11.0},
      maxWidths: const {2: 36.0, 3: 48.0},
      fixedRowHeights: const {matHeaderRow: 26.0},
    );

    final fileBytes = excel.encode();
    return Uint8List.fromList(fileBytes ?? []);
  }

  static (String bg, String fg) _priorityChipColors(WorkOrderPriority priority) {
    return switch (priority) {
      WorkOrderPriority.high => ('#FEE2E2', '#991B1B'),
      WorkOrderPriority.medium => ('#FEF3C7', '#92400E'),
      WorkOrderPriority.low => ('#DCFCE7', '#166534'),
    };
  }

  static (String bg, String fg) _statusChipColors(WorkOrderStatus status) {
    return switch (status) {
      WorkOrderStatus.pending => ('#FEF3C7', '#92400E'),
      WorkOrderStatus.inProgress => ('#DBEAFE', '#1E40AF'),
      WorkOrderStatus.paused => ('#FFEDD5', '#9A3412'),
      WorkOrderStatus.reviewPending => ('#EDE9FE', '#5B21B6'),
      WorkOrderStatus.completed => ('#DCFCE7', '#166534'),
      WorkOrderStatus.cancelled => ('#F1F5F9', '#475569'),
      WorkOrderStatus.unfulfilled => ('#FEE2E2', '#991B1B'),
      WorkOrderStatus.rescheduled => ('#E0F2FE', '#075985'),
    };
  }
}


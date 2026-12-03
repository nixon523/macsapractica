import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../../../core/reports/excel_report_helper.dart';
import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/breakdown_report.dart';

/// Generador de libros nativos Microsoft Excel (.xlsx) para Reportes de Averías / Incidencias
/// de Grupo Macsa con métricas clave, formato ejecutivo, chips de estado/severidad
/// y desglose resumen por área.
class BreakdownReportExcelBuilder {
  static Future<Uint8List> buildBreakdownExcel({
    required List<BreakdownReport> reports,
    Map<String, String> areaNamesMap = const {},
    String reportTitle = 'Reporte Ejecutivo de Averías e Incidencias - Grupo Macsa',
    String? dateFilterLabel,
  }) async {
    final excel = Excel.createExcel();

    // ─────────────────────────────────────────────────────────────
    // Hoja 1: Averías e Incidencias (13 columnas: A..M)
    // ─────────────────────────────────────────────────────────────
    final defaultSheet = excel.getDefaultSheet();
    const sheetName = 'Averías e Incidencias';
    excel.rename(defaultSheet ?? 'Sheet1', sheetName);
    final Sheet sheet = excel[sheetName];

    final kpiLabelStyle = ExcelReportHelper.kpiLabelStyle();
    final headerStyle = ExcelReportHelper.tableHeaderStyle();

    // Métricas para bloque KPI
    final totalCount = reports.length;
    final reportedCount = reports.where((r) => r.status == BreakdownReportStatus.reported).length;
    final inWorkOrderCount = reports.where((r) => r.status == BreakdownReportStatus.inWorkOrder).length;
    final resolvedCount = reports.where((r) => r.status == BreakdownReportStatus.resolved).length;
    final rejectedCount = reports.where((r) => r.status == BreakdownReportStatus.rejected).length;
    final openCount = reportedCount + inWorkOrderCount;
    final highSeverityCount = reports.where((r) => r.severity == BreakdownSeverity.high).length;
    final resolutionRate = totalCount > 0 ? (resolvedCount / totalCount) * 100.0 : 0.0;

    // Cabeceras (13 columnas: A..M)
    const headers = [
      'Folio Avería',
      'Código Activo',
      'Nombre del Activo',
      'Área',
      'Severidad',
      'Estado',
      'Reportado Por',
      'Fecha Reporte',
      'OT Vinculada',
      'Resuelto Por',
      'Fecha Solución',
      'Motivo Rechazo',
      'Descripción del Fallo / Problema',
    ];

    // Filas 0 y 1: Banner combinado hasta columna M (13 columnas)
    final now = DateTime.now();
    final emissionStr =
        'Emitido: ${ExcelReportHelper.formatDateTime(now)} | Alcance: ${dateFilterLabel ?? "Todo el histórico"} | Total registros: $totalCount';
    ExcelReportHelper.writeMergedBanner(
      sheet,
      title: reportTitle,
      subtitle: emissionStr,
      columnCount: headers.length,
    );

    // Filas 3 y 4: Bloque KPI Resumen (7 enteros + 1 porcentaje)
    final kpis = <(String, CellValue, CellStyle)>[
      (
        'Total Incidencias',
        IntCellValue(totalCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#1E3A8A',
        ),
      ),
      (
        'Abiertas / En Curso',
        IntCellValue(openCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#D97706',
        ),
      ),
      (
        'Reportadas',
        IntCellValue(reportedCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#B45309',
        ),
      ),
      (
        'En OT',
        IntCellValue(inWorkOrderCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#0055A5',
        ),
      ),
      (
        'Resueltas',
        IntCellValue(resolvedCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#16A34A',
        ),
      ),
      (
        'Rechazadas',
        IntCellValue(rejectedCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#64748B',
        ),
      ),
      (
        'Severidad Alta',
        IntCellValue(highSeverityCount),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.intFmt,
          fontColorHex: '#C01A1A',
        ),
      ),
      (
        '% Tasa Resolución',
        DoubleCellValue(resolutionRate / 100.0),
        ExcelReportHelper.kpiValueStyle(
          numberFormat: ExcelReportHelper.pctFmt,
          fontColorHex: '#16A34A',
        ),
      ),
    ];

    for (var k = 0; k < kpis.length; k++) {
      final (label, val, style) = kpis[k];
      ExcelReportHelper.setCell(sheet, k, 3, TextCellValue(label), kpiLabelStyle);
      ExcelReportHelper.setCell(sheet, k, 4, val, style);
    }

    // Fila 6: Cabeceras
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
    for (var i = 0; i < reports.length; i++) {
      final r = reports[i];
      final rowIndex = startDataRow + 1 + i;
      final isZebra = i.isOdd;
      final areaDisplay = areaNamesMap[r.areaId] ?? r.areaId;

      final cleanDesc = TextSanitizer.cleanDescription(r.description);
      final rawReason = r.rejectionReason;
      final cleanReason = (rawReason != null && rawReason.trim().isNotEmpty)
          ? TextSanitizer.cleanDescription(rawReason)
          : '-';

      final (sevBg, sevFg) = _severityChipColors(r.severity);
      final (statusBg, statusFg) = _statusChipColors(r.status);

      final rowData = <(CellValue, CellStyle)>[
        (
          TextCellValue(r.id),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, bold: true, zebra: isZebra),
        ),
        (
          TextCellValue(r.assetId),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(r.assetName),
          ExcelReportHelper.dataStyle(bold: true, wrapText: true, zebra: isZebra),
        ),
        (
          TextCellValue(areaDisplay),
          ExcelReportHelper.dataStyle(zebra: isZebra),
        ),
        (
          TextCellValue(r.severityLabel),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            bold: true,
            bgHex: sevBg,
            fontColorHex: sevFg,
          ),
        ),
        (
          TextCellValue(r.statusLabel),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            bold: true,
            bgHex: statusBg,
            fontColorHex: statusFg,
          ),
        ),
        (
          TextCellValue(r.reportedByUserName),
          ExcelReportHelper.dataStyle(zebra: isZebra),
        ),
        (
          TextCellValue(r.reportedAt != null ? ExcelReportHelper.formatDate(r.reportedAt!) : '-'),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(r.workOrderId ?? '-'),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(r.resolvedByUserName ?? '-'),
          ExcelReportHelper.dataStyle(zebra: isZebra),
        ),
        (
          TextCellValue(r.resolvedAt != null ? ExcelReportHelper.formatDate(r.resolvedAt!) : '-'),
          ExcelReportHelper.dataStyle(align: HorizontalAlign.Center, zebra: isZebra),
        ),
        (
          TextCellValue(cleanReason.isEmpty ? '-' : cleanReason),
          ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
        ),
        (
          TextCellValue(cleanDesc.isEmpty ? '-' : cleanDesc),
          ExcelReportHelper.dataStyle(wrapText: true, zebra: isZebra),
        ),
      ];

      for (var c = 0; c < rowData.length; c++) {
        final (val, style) = rowData[c];
        ExcelReportHelper.setCell(sheet, c, rowIndex, val, style);
      }
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      sheet,
      wrappedCols: const {2, 11, 12},
      minWidths: const {
        0: 15.0,
        1: 14.0,
        4: 12.0,
        5: 13.0,
        7: 14.0,
        8: 15.0,
        10: 14.0,
      },
      maxWidths: const {
        2: 36.0,
        3: 28.0,
        6: 26.0,
        9: 26.0,
        11: 38.0,
        12: 50.0,
      },
      fixedRowHeights: const {3: 24.0, 4: 24.0, 6: 26.0},
    );

    // ─────────────────────────────────────────────────────────────
    // Hoja 2: Resumen por Área
    // ─────────────────────────────────────────────────────────────
    const areaSheetName = 'Resumen por Área';
    final Sheet areaSheet = excel[areaSheetName];

    const areaHeaders = [
      'Área',
      'Total Averías',
      'Abiertas',
      'En OT',
      'Resueltas',
      'Rechazadas',
      'Severidad Alta',
      '% Resolución',
    ];

    ExcelReportHelper.writeMergedBanner(
      areaSheet,
      title: 'Resumen de Averías e Incidencias por Área - Grupo Macsa',
      subtitle:
          'Emitido: ${ExcelReportHelper.formatDateTime(now)} | Alcance: ${dateFilterLabel ?? "Todo el histórico"} | Total incidencias: $totalCount',
      columnCount: areaHeaders.length,
    );

    const areaHeaderRow = 3;
    for (var col = 0; col < areaHeaders.length; col++) {
      ExcelReportHelper.setCell(
        areaSheet,
        col,
        areaHeaderRow,
        TextCellValue(areaHeaders[col]),
        headerStyle,
      );
    }

    // Agrupar reportes por área
    final grouped = <String, List<BreakdownReport>>{};
    for (final r in reports) {
      final key = areaNamesMap[r.areaId] ?? (r.areaId.isNotEmpty ? r.areaId : 'Sin área');
      grouped.putIfAbsent(key, () => []).add(r);
    }

    final sortedEntries = grouped.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.length.compareTo(a.value.length);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });

    var areaRow = areaHeaderRow + 1;
    for (var i = 0; i < sortedEntries.length; i++) {
      final entry = sortedEntries[i];
      final areaList = entry.value;
      final isZebra = i.isOdd;

      final aTotal = areaList.length;
      final aOpen = areaList.where((r) => r.status == BreakdownReportStatus.reported).length;
      final aInOt = areaList.where((r) => r.status == BreakdownReportStatus.inWorkOrder).length;
      final aResolved = areaList.where((r) => r.status == BreakdownReportStatus.resolved).length;
      final aRejected = areaList.where((r) => r.status == BreakdownReportStatus.rejected).length;
      final aHigh = areaList.where((r) => r.severity == BreakdownSeverity.high).length;
      final aRate = aTotal > 0 ? (aResolved / aTotal) : 0.0;

      final rowVals = <(CellValue, CellStyle)>[
        (
          TextCellValue(entry.key),
          ExcelReportHelper.dataStyle(bold: true, zebra: isZebra),
        ),
        (
          IntCellValue(aTotal),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            bold: true,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.intFmt,
          ),
        ),
        (
          IntCellValue(aOpen),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.intFmt,
          ),
        ),
        (
          IntCellValue(aInOt),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.intFmt,
          ),
        ),
        (
          IntCellValue(aResolved),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.intFmt,
          ),
        ),
        (
          IntCellValue(aRejected),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.intFmt,
          ),
        ),
        (
          IntCellValue(aHigh),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: isZebra,
            fontColorHex: aHigh > 0 ? '#991B1B' : '#0F172A',
            bold: aHigh > 0,
            numberFormat: ExcelReportHelper.intFmt,
          ),
        ),
        (
          DoubleCellValue(aRate),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            bold: true,
            zebra: isZebra,
            numberFormat: ExcelReportHelper.pctFmt,
          ),
        ),
      ];

      for (var c = 0; c < rowVals.length; c++) {
        final (val, style) = rowVals[c];
        ExcelReportHelper.setCell(areaSheet, c, areaRow, val, style);
      }
      areaRow++;
    }

    // Fila Total en Hoja 2
    if (sortedEntries.isNotEmpty) {
      final totalTextStyle = ExcelReportHelper.totalRowStyle(align: HorizontalAlign.Left);
      final totalIntStyle = ExcelReportHelper.totalRowStyle(
        align: HorizontalAlign.Right,
        numberFormat: ExcelReportHelper.intFmt,
      );
      final totalPctStyle = ExcelReportHelper.totalRowStyle(
        align: HorizontalAlign.Right,
        numberFormat: ExcelReportHelper.pctFmt,
      );

      final overallRate = totalCount > 0 ? (resolvedCount / totalCount) : 0.0;
      final totalVals = <(CellValue, CellStyle)>[
        (TextCellValue('TOTAL GENERAL (${sortedEntries.length} áreas)'), totalTextStyle),
        (IntCellValue(totalCount), totalIntStyle),
        (IntCellValue(reportedCount), totalIntStyle),
        (IntCellValue(inWorkOrderCount), totalIntStyle),
        (IntCellValue(resolvedCount), totalIntStyle),
        (IntCellValue(rejectedCount), totalIntStyle),
        (IntCellValue(highSeverityCount), totalIntStyle),
        (DoubleCellValue(overallRate), totalPctStyle),
      ];

      for (var c = 0; c < totalVals.length; c++) {
        final (val, style) = totalVals[c];
        ExcelReportHelper.setCell(areaSheet, c, areaRow, val, style);
      }
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      areaSheet,
      minWidths: const {
        0: 24.0,
        1: 14.0,
        2: 12.0,
        3: 12.0,
        4: 12.0,
        5: 13.0,
        6: 15.0,
        7: 15.0,
      },
      maxWidths: const {0: 38.0},
      fixedRowHeights: const {areaHeaderRow: 26.0},
    );

    final fileBytes = excel.encode();
    return Uint8List.fromList(fileBytes ?? []);
  }

  static (String bg, String fg) _severityChipColors(BreakdownSeverity severity) {
    return switch (severity) {
      BreakdownSeverity.high => ('#FEE2E2', '#991B1B'),
      BreakdownSeverity.medium => ('#FEF3C7', '#92400E'),
      BreakdownSeverity.low => ('#DCFCE7', '#166534'),
    };
  }

  static (String bg, String fg) _statusChipColors(BreakdownReportStatus status) {
    return switch (status) {
      BreakdownReportStatus.reported => ('#FEF3C7', '#92400E'),
      BreakdownReportStatus.inWorkOrder => ('#DBEAFE', '#1E40AF'),
      BreakdownReportStatus.resolved => ('#DCFCE7', '#166534'),
      BreakdownReportStatus.rejected => ('#F1F5F9', '#475569'),
    };
  }
}


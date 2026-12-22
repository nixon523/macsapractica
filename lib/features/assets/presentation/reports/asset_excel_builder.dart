import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../../../core/reports/excel_report_helper.dart';
import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/asset.dart';

/// Elemento con información jerárquica para exportación en árbol a Excel
class _ExcelHierarchicalItem {
  final Asset asset;
  final int depth;

  const _ExcelHierarchicalItem({
    required this.asset,
    required this.depth,
  });
}

/// Generador de libros nativos de Microsoft Excel (.xlsx) para activos
/// Diseñado con ordenamiento jerárquico (Padre -> Sub-equipos -> Partes),
/// anchos de columna automáticos, estilos formales y formato numérico real.
class AssetExcelBuilder {
  static Future<Uint8List> buildInventoryExcel({
    required List<Asset> assets,
    Map<String, String> areaNamesMap = const {},
    String reportTitle = 'Inventario de Activos Grupo Macsa',
  }) async {
    final excel = Excel.createExcel();

    // Renombrar la hoja por defecto
    final defaultSheet = excel.getDefaultSheet();
    const sheetName = 'Inventario de Activos';
    excel.rename(defaultSheet ?? 'Sheet1', sheetName);
    final Sheet sheet = excel[sheetName];

    final now = DateTime.now();
    final issuedAt = ExcelReportHelper.formatDateTime(now);

    // Métricas KPI globales a nivel de Activo Padre (excluye hijos/subcomponentes)
    final parentAssets = assets
        .where((a) => a.parentAssetId == null || a.level == AssetLevel.equipment)
        .toList();
    final totalAssets = parentAssets.length;
    final activeCount =
        parentAssets.where((a) => a.status == AssetStatus.active).length;
    final inactiveCount =
        parentAssets.where((a) => a.status == AssetStatus.inactive).length;
    final processCount = parentAssets.where((a) => a.esEquipoProceso).length;
    final avgAvail = totalAssets > 0
        ? parentAssets
                .map((a) => a.availabilityPercentage)
                .reduce((a, b) => a + b) /
            totalAssets
        : 100.0;
    final areaIds = parentAssets.map((a) => a.areaId).toSet();

    const headers = [
      'Código Activo',
      'Nombre del Activo',
      'Área ID',
      'Nombre de Área',
      'Nivel Jerárquico',
      'Marca',
      'Modelo',
      'Número de Serie',
      'Estado Operativo',
      'Equipo de Proceso',
      'Código Padre',
      'Fecha Alta',
      'Horas Operativas (Uptime)',
      'Horas Fuera de Servicio (Downtime)',
      'Disponibilidad (%)',
      'Total Paradas (Eventos)',
      'Observaciones',
    ];

    // Banner corporativo superior
    ExcelReportHelper.writeMergedBanner(
      sheet,
      title: TextSanitizer.cleanDescription(reportTitle),
      subtitle:
          'Emitido: $issuedAt  |  Total activos: $totalAssets  |  Áreas: ${areaIds.length}',
      columnCount: headers.length,
    );

    // Bloque KPI resumen (filas 3 y 4)
    final kpis = [
      (
        'Total Activos',
        IntCellValue(totalAssets),
        ExcelReportHelper.intFmt,
        '#0F172A',
      ),
      (
        'Operativos',
        IntCellValue(activeCount),
        ExcelReportHelper.intFmt,
        '#15803D',
      ),
      (
        'En Falla / Inactivos',
        IntCellValue(inactiveCount),
        ExcelReportHelper.intFmt,
        '#B91C1C',
      ),
      (
        'Equipos de Proceso',
        IntCellValue(processCount),
        ExcelReportHelper.intFmt,
        '#1D4ED8',
      ),
      (
        'Disponibilidad Promedio',
        DoubleCellValue(double.parse((avgAvail / 100.0).toStringAsFixed(4))),
        ExcelReportHelper.pctTwoDecFmt,
        '#0F766E',
      ),
    ];

    final kpiLblStyle = ExcelReportHelper.kpiLabelStyle();
    for (var k = 0; k < kpis.length; k++) {
      final (label, val, fmt, colorHex) = kpis[k];
      ExcelReportHelper.setCell(sheet, k, 3, TextCellValue(label), kpiLblStyle);
      ExcelReportHelper.setCell(
        sheet,
        k,
        4,
        val,
        ExcelReportHelper.kpiValueStyle(
          numberFormat: fmt,
          fontColorHex: colorHex,
        ),
      );
    }

    // Cabecera de tabla principal (fila 6)
    const tableHeaderRow = 6;
    final headerStyle = ExcelReportHelper.tableHeaderStyle(bgHex: '#1E3A8A');
    for (var col = 0; col < headers.length; col++) {
      ExcelReportHelper.setCell(
        sheet,
        col,
        tableHeaderRow,
        TextCellValue(headers[col]),
        headerStyle,
      );
    }

    // Ordenar jerárquicamente todos los activos
    final hierarchicalItems = _buildHierarchicalTree(assets);

    // Llenar filas de datos
    for (var r = 0; r < hierarchicalItems.length; r++) {
      final item = hierarchicalItems[r];
      final a = item.asset;
      final isRoot = item.depth == 0;
      final rowIndex = tableHeaderRow + 1 + r;
      final areaName =
          TextSanitizer.cleanDescription(areaNamesMap[a.areaId] ?? a.areaId);
      final zebra = r.isOdd;
      final rootBg = isRoot ? '#EFF6FF' : null;

      final uptimeHours = a.totalUptime.inMinutes / 60.0;
      final downtimeHours = a.totalDowntime.inMinutes / 60.0;
      final dispPct = a.availabilityPercentage;

      // Indentación visual de nombre
      final cleanName = TextSanitizer.cleanDescription(a.name);
      String nameDisplay = cleanName;
      if (item.depth == 1) {
        nameDisplay = '  • $cleanName';
      } else if (item.depth == 2) {
        nameDisplay = '    - $cleanName';
      } else if (item.depth >= 3) {
        nameDisplay = '      - $cleanName';
      }

      final obsClean = TextSanitizer.cleanDescription(a.observations);

      CellStyle cellStyle({
        HorizontalAlign align = HorizontalAlign.Left,
        bool bold = false,
        bool wrapText = false,
        NumFormat numberFormat = NumFormat.standard_0,
      }) =>
          ExcelReportHelper.dataStyle(
            align: align,
            bold: bold || isRoot,
            wrapText: wrapText,
            zebra: zebra,
            bgHex: rootBg,
            numberFormat: numberFormat,
          );

      ExcelReportHelper.setCell(
        sheet,
        0,
        rowIndex,
        TextCellValue(TextSanitizer.cleanDescription(a.id)),
        cellStyle(align: HorizontalAlign.Center, bold: isRoot),
      );
      ExcelReportHelper.setCell(
        sheet,
        1,
        rowIndex,
        TextCellValue(nameDisplay),
        cellStyle(wrapText: true),
      );
      ExcelReportHelper.setCell(
        sheet,
        2,
        rowIndex,
        TextCellValue(a.areaId),
        cellStyle(align: HorizontalAlign.Center),
      );
      ExcelReportHelper.setCell(
        sheet,
        3,
        rowIndex,
        TextCellValue(areaName),
        cellStyle(wrapText: true),
      );
      ExcelReportHelper.setCell(
        sheet,
        4,
        rowIndex,
        TextCellValue(_formatLevel(a.level)),
        cellStyle(align: HorizontalAlign.Center),
      );
      ExcelReportHelper.setCell(
        sheet,
        5,
        rowIndex,
        TextCellValue(_cleanOrDash(a.brand)),
        cellStyle(wrapText: true),
      );
      ExcelReportHelper.setCell(
        sheet,
        6,
        rowIndex,
        TextCellValue(_cleanOrDash(a.model)),
        cellStyle(wrapText: true),
      );
      ExcelReportHelper.setCell(
        sheet,
        7,
        rowIndex,
        TextCellValue(_cleanOrDash(a.serial)),
        cellStyle(align: HorizontalAlign.Center),
      );
      ExcelReportHelper.setCell(
        sheet,
        8,
        rowIndex,
        TextCellValue(_formatStatus(a.status)),
        cellStyle(align: HorizontalAlign.Center),
      );
      ExcelReportHelper.setCell(
        sheet,
        9,
        rowIndex,
        TextCellValue(a.esEquipoProceso ? 'SÍ' : 'NO'),
        cellStyle(align: HorizontalAlign.Center),
      );
      ExcelReportHelper.setCell(
        sheet,
        10,
        rowIndex,
        TextCellValue(_cleanOrDash(a.parentAssetId)),
        cellStyle(align: HorizontalAlign.Center),
      );
      ExcelReportHelper.setCell(
        sheet,
        11,
        rowIndex,
        TextCellValue(a.createdAt != null ? _formatDate(a.createdAt!) : '-'),
        cellStyle(align: HorizontalAlign.Center),
      );
      ExcelReportHelper.setCell(
        sheet,
        12,
        rowIndex,
        DoubleCellValue(double.parse(uptimeHours.toStringAsFixed(2))),
        cellStyle(
          align: HorizontalAlign.Right,
          numberFormat: ExcelReportHelper.decimalFmt,
        ),
      );
      ExcelReportHelper.setCell(
        sheet,
        13,
        rowIndex,
        DoubleCellValue(double.parse(downtimeHours.toStringAsFixed(2))),
        cellStyle(
          align: HorizontalAlign.Right,
          numberFormat: ExcelReportHelper.decimalFmt,
        ),
      );
      ExcelReportHelper.setCell(
        sheet,
        14,
        rowIndex,
        DoubleCellValue(double.parse((dispPct / 100.0).toStringAsFixed(4))),
        cellStyle(
          align: HorizontalAlign.Right,
          numberFormat: ExcelReportHelper.pctTwoDecFmt,
        ),
      );
      ExcelReportHelper.setCell(
        sheet,
        15,
        rowIndex,
        IntCellValue(a.inactiveCount),
        cellStyle(
          align: HorizontalAlign.Right,
          numberFormat: ExcelReportHelper.intFmt,
        ),
      );
      ExcelReportHelper.setCell(
        sheet,
        16,
        rowIndex,
        TextCellValue(obsClean.isNotEmpty ? obsClean : '-'),
        cellStyle(wrapText: true),
      );
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      sheet,
      skipWidthRows: const {0, 1},
      wrappedCols: const {1, 3, 5, 6, 16},
      minWidths: const {
        12: 26.0,
        13: 36.0,
        14: 20.0,
        15: 22.0,
      },
      fixedRowHeights: const {
        0: 30.0,
        1: 22.0,
        3: 24.0,
        4: 24.0,
        tableHeaderRow: 30.0,
      },
    );

    // ------------------------------------------------------------------
    // Hoja 2: Bitácora de Estados y Paradas
    // ------------------------------------------------------------------
    const historySheetName = 'Historial de Estados y Paradas';
    final Sheet histSheet = excel[historySheetName];

    const histHeaders = [
      'Código Activo',
      'Nombre del Activo',
      'Área',
      'Fecha Inicio',
      'Fecha Fin',
      'Duración (Horas)',
      'Estado Resultante',
      'Motivo / Observación',
    ];

    final totalHistoryEvents = hierarchicalItems.fold<int>(
      0,
      (sum, item) => sum + item.asset.statusHistory.length,
    );

    ExcelReportHelper.writeMergedBanner(
      histSheet,
      title: 'HISTORIAL DE ESTADOS Y PARADAS DE ACTIVOS',
      subtitle:
          'Emitido: $issuedAt  |  Eventos registrados: $totalHistoryEvents',
      columnCount: histHeaders.length,
    );

    const histHeaderRow = 3;
    for (var col = 0; col < histHeaders.length; col++) {
      ExcelReportHelper.setCell(
        histSheet,
        col,
        histHeaderRow,
        TextCellValue(histHeaders[col]),
        headerStyle,
      );
    }

    var histRow = histHeaderRow + 1;
    var histIdx = 0;
    for (final item in hierarchicalItems) {
      final a = item.asset;
      final areaName =
          TextSanitizer.cleanDescription(areaNamesMap[a.areaId] ?? a.areaId);
      for (final p in a.statusHistory) {
        final durHours = p.duration.inMinutes / 60.0;
        final zebra = histIdx.isOdd;

        ExcelReportHelper.setCell(
          histSheet,
          0,
          histRow,
          TextCellValue(TextSanitizer.cleanDescription(a.id)),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            zebra: zebra,
          ),
        );
        ExcelReportHelper.setCell(
          histSheet,
          1,
          histRow,
          TextCellValue(TextSanitizer.cleanDescription(a.name)),
          ExcelReportHelper.dataStyle(
            wrapText: true,
            zebra: zebra,
          ),
        );
        ExcelReportHelper.setCell(
          histSheet,
          2,
          histRow,
          TextCellValue(areaName),
          ExcelReportHelper.dataStyle(
            wrapText: true,
            zebra: zebra,
          ),
        );
        ExcelReportHelper.setCell(
          histSheet,
          3,
          histRow,
          TextCellValue(_formatDateTime(p.startedAt)),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            zebra: zebra,
          ),
        );
        ExcelReportHelper.setCell(
          histSheet,
          4,
          histRow,
          TextCellValue(
            p.endedAt != null ? _formatDateTime(p.endedAt!) : 'Actual',
          ),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            zebra: zebra,
          ),
        );
        ExcelReportHelper.setCell(
          histSheet,
          5,
          histRow,
          DoubleCellValue(double.parse(durHours.toStringAsFixed(2))),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Right,
            zebra: zebra,
            numberFormat: ExcelReportHelper.decimalFmt,
          ),
        );
        ExcelReportHelper.setCell(
          histSheet,
          6,
          histRow,
          TextCellValue(_formatStatus(p.status)),
          ExcelReportHelper.dataStyle(
            align: HorizontalAlign.Center,
            zebra: zebra,
          ),
        );
        ExcelReportHelper.setCell(
          histSheet,
          7,
          histRow,
          TextCellValue(_cleanOrDash(p.reason)),
          ExcelReportHelper.dataStyle(
            wrapText: true,
            zebra: zebra,
          ),
        );
        histRow++;
        histIdx++;
      }
    }

    ExcelReportHelper.autoFitColumnsAndRows(
      histSheet,
      skipWidthRows: const {0, 1},
      wrappedCols: const {1, 2, 7},
      fixedRowHeights: const {
        0: 30.0,
        1: 22.0,
        histHeaderRow: 26.0,
      },
    );

    // Codificar los bytes puros sin disparar descargas automáticas
    final fileBytes = excel.encode();
    return Uint8List.fromList(fileBytes ?? []);
  }

  static String _cleanOrDash(String? raw) {
    final cleaned = TextSanitizer.cleanDescription(raw);
    return cleaned.isEmpty ? '-' : cleaned;
  }

  /// Construye el árbol jerárquico determinístico (Padre -> Hijos -> Nietos)
  static List<_ExcelHierarchicalItem> _buildHierarchicalTree(
      List<Asset> assets) {
    final assetMap = {for (final a in assets) a.id: a};
    final Map<String, List<Asset>> childrenMap = {};
    final List<Asset> rootAssets = [];

    for (final a in assets) {
      final parentId = a.parentAssetId;
      if (parentId != null &&
          parentId.isNotEmpty &&
          assetMap.containsKey(parentId)) {
        childrenMap.putIfAbsent(parentId, () => []).add(a);
      } else {
        rootAssets.add(a);
      }
    }

    // Ordenar raíces por área y luego código natural
    rootAssets.sort((a, b) {
      final areaCmp = a.areaId.compareTo(b.areaId);
      if (areaCmp != 0) return areaCmp;
      return a.id.compareTo(b.id);
    });

    // Ordenar hijos de cada padre
    for (final list in childrenMap.values) {
      list.sort((a, b) => a.id.compareTo(b.id));
    }

    final List<_ExcelHierarchicalItem> result = [];

    void traverse(Asset node, int depth) {
      result.add(_ExcelHierarchicalItem(asset: node, depth: depth));
      final children = childrenMap[node.id] ?? [];
      for (final child in children) {
        traverse(child, depth + 1);
      }
    }

    for (final root in rootAssets) {
      traverse(root, 0);
    }

    return result;
  }

  static String _formatLevel(AssetLevel level) {
    switch (level) {
      case AssetLevel.equipment:
        return 'Equipo';
      case AssetLevel.subEquipment:
        return 'Sub-equipo';
      case AssetLevel.part:
        return 'Parte';
      case AssetLevel.subPart:
        return 'Sub-parte';
    }
  }

  static String _formatStatus(AssetStatus status) {
    switch (status) {
      case AssetStatus.active:
        return 'Activo';
      case AssetStatus.inactive:
        return 'Inactivo';
      case AssetStatus.transferredDeactivated:
        return 'Transferido';
      case AssetStatus.deleted:
        return 'Eliminado';
    }
  }

  static String _formatDate(DateTime dt) =>
      ExcelReportHelper.formatDate(dt.toLocal());

  static String _formatDateTime(DateTime dt) =>
      ExcelReportHelper.formatDateTime(dt.toLocal());
}

import 'dart:math' as math;

import 'package:excel/excel.dart';

/// Utilidad compartida para generar libros Excel (.xlsx) institucionales de Grupo Macsa:
/// - Paleta y bordes consistentes en todas las hojas.
/// - Valores numéricos y porcentajes reales (`IntCellValue` / `DoubleCellValue`) con `NumFormat`
///   sin que sean sobrescritos al asignar `CellStyle`.
/// - Ajuste dinámico de anchos de columna y altos de fila según el contenido real.
class ExcelReportHelper {
  ExcelReportHelper._();

  static final Border thinBorder = Border(
    borderStyle: BorderStyle.Thin,
    borderColorHex: ExcelColor.fromHexString('#CBD5E1'),
  );

  static final Border headerBorder = Border(
    borderStyle: BorderStyle.Thin,
    borderColorHex: ExcelColor.fromHexString('#1E3A8A'),
  );

  static CellStyle titleBannerStyle({String bgHex = '#0055A5'}) => CellStyle(
        backgroundColorHex: ExcelColor.fromHexString(bgHex),
        fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
        bold: true,
        fontFamily: getFontFamily(FontFamily.Calibri),
        fontSize: 13,
        horizontalAlign: HorizontalAlign.Left,
        verticalAlign: VerticalAlign.Center,
      );

  static CellStyle subtitleBannerStyle() => CellStyle(
        backgroundColorHex: ExcelColor.fromHexString('#F0F4F8'),
        fontColorHex: ExcelColor.fromHexString('#334155'),
        fontFamily: getFontFamily(FontFamily.Calibri),
        fontSize: 10,
        italic: true,
        horizontalAlign: HorizontalAlign.Left,
        verticalAlign: VerticalAlign.Center,
        bottomBorder: thinBorder,
      );

  static CellStyle sectionHeaderStyle({String bgHex = '#1E3A8A'}) => CellStyle(
        backgroundColorHex: ExcelColor.fromHexString(bgHex),
        fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
        bold: true,
        fontFamily: getFontFamily(FontFamily.Calibri),
        fontSize: 10,
        textWrapping: TextWrapping.WrapText,
        horizontalAlign: HorizontalAlign.Left,
        verticalAlign: VerticalAlign.Center,
      );

  static CellStyle tableHeaderStyle({String bgHex = '#0055A5'}) => CellStyle(
        backgroundColorHex: ExcelColor.fromHexString(bgHex),
        fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
        bold: true,
        fontFamily: getFontFamily(FontFamily.Calibri),
        fontSize: 10,
        textWrapping: TextWrapping.WrapText,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
        leftBorder: headerBorder,
        rightBorder: headerBorder,
        topBorder: headerBorder,
        bottomBorder: headerBorder,
      );

  static CellStyle kpiLabelStyle() => CellStyle(
        backgroundColorHex: ExcelColor.fromHexString('#1E3A8A'),
        fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
        bold: true,
        fontFamily: getFontFamily(FontFamily.Calibri),
        fontSize: 10,
        textWrapping: TextWrapping.WrapText,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
        leftBorder: headerBorder,
        rightBorder: headerBorder,
        topBorder: headerBorder,
        bottomBorder: headerBorder,
      );

  static CellStyle kpiValueStyle({
    NumFormat numberFormat = NumFormat.standard_0,
    String fontColorHex = '#0F172A',
    String bgHex = '#F8FAFC',
  }) =>
      CellStyle(
        backgroundColorHex: ExcelColor.fromHexString(bgHex),
        fontColorHex: ExcelColor.fromHexString(fontColorHex),
        bold: true,
        fontFamily: getFontFamily(FontFamily.Calibri),
        fontSize: 11,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
        numberFormat: numberFormat,
        leftBorder: thinBorder,
        rightBorder: thinBorder,
        topBorder: thinBorder,
        bottomBorder: thinBorder,
      );

  static CellStyle dataStyle({
    HorizontalAlign align = HorizontalAlign.Left,
    bool bold = false,
    bool wrapText = false,
    bool zebra = false,
    String? bgHex,
    String fontColorHex = '#0F172A',
    NumFormat numberFormat = NumFormat.standard_0,
  }) {
    final resolvedBg = bgHex ?? (zebra ? '#F8FAFC' : '#FFFFFF');
    return CellStyle(
      backgroundColorHex: ExcelColor.fromHexString(resolvedBg),
      fontColorHex: ExcelColor.fromHexString(fontColorHex),
      bold: bold,
      fontFamily: getFontFamily(FontFamily.Calibri),
      fontSize: 10,
      textWrapping: wrapText ? TextWrapping.WrapText : null,
      horizontalAlign: align,
      verticalAlign: VerticalAlign.Center,
      numberFormat: numberFormat,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
    );
  }

  static CellStyle totalRowStyle({
    HorizontalAlign align = HorizontalAlign.Right,
    NumFormat numberFormat = NumFormat.standard_0,
  }) =>
      CellStyle(
        backgroundColorHex: ExcelColor.fromHexString('#E2E8F0'),
        fontColorHex: ExcelColor.fromHexString('#0F172A'),
        bold: true,
        fontFamily: getFontFamily(FontFamily.Calibri),
        fontSize: 10,
        horizontalAlign: align,
        verticalAlign: VerticalAlign.Center,
        numberFormat: numberFormat,
        leftBorder: thinBorder,
        rightBorder: thinBorder,
        topBorder: Border(
          borderStyle: BorderStyle.Medium,
          borderColorHex: ExcelColor.fromHexString('#1E3A8A'),
        ),
        bottomBorder: Border(
          borderStyle: BorderStyle.Medium,
          borderColorHex: ExcelColor.fromHexString('#1E3A8A'),
        ),
      );

  /// Formatos estándar más comunes.
  static final NumFormat intFmt = NumFormat.standard_3; // #,##0
  static final NumFormat decimalFmt = NumFormat.standard_2; // 0.00
  static final NumFormat pctFmt = NumFormat.custom(formatCode: '0.0%');
  static final NumFormat pctTwoDecFmt = NumFormat.standard_10; // 0.00%
  static final NumFormat hoursFmt = NumFormat.custom(formatCode: '0.0 "h"');

  /// Escribe valor + estilo preservando `numberFormat` (en excel 4.0.6, asignar
  /// `cell.cellStyle = ...` después de `cell.value = ...` sobrescribe el formato).
  static void setCell(
    Sheet sheet,
    int col,
    int row,
    CellValue value,
    CellStyle style,
  ) {
    sheet.updateCell(
      CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row),
      value,
      cellStyle: style,
    );
  }

  /// Escribe un banner corporativo de 2 filas (título + subtítulo) combinado
  /// a todo el ancho de la tabla (`columnCount`).
  static void writeMergedBanner(
    Sheet sheet, {
    required String title,
    required String subtitle,
    required int columnCount,
    String titleBgHex = '#0055A5',
  }) {
    final lastCol = math.max(0, columnCount - 1);
    final tStyle = titleBannerStyle(bgHex: titleBgHex);
    final sStyle = subtitleBannerStyle();

    setCell(sheet, 0, 0, TextCellValue(title.toUpperCase()), tStyle);
    if (lastCol > 0) {
      for (var c = 1; c <= lastCol; c++) {
        setCell(sheet, c, 0, TextCellValue(''), tStyle);
      }
      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        CellIndex.indexByColumnRow(columnIndex: lastCol, rowIndex: 0),
        customValue: TextCellValue(title.toUpperCase()),
      );
      sheet.setMergedCellStyle(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        tStyle,
      );
    }
    sheet.setRowHeight(0, 30);

    setCell(sheet, 0, 1, TextCellValue(subtitle), sStyle);
    if (lastCol > 0) {
      for (var c = 1; c <= lastCol; c++) {
        setCell(sheet, c, 1, TextCellValue(''), sStyle);
      }
      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
        CellIndex.indexByColumnRow(columnIndex: lastCol, rowIndex: 1),
        customValue: TextCellValue(subtitle),
      );
      sheet.setMergedCellStyle(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
        sStyle,
      );
    }
    sheet.setRowHeight(1, 22);
  }

  /// Calcula anchos óptimos de columna según contenido real (evita `###` y recortes)
  /// y ajusta altos de fila para celdas con texto largo o multilínea.
  static void autoFitColumnsAndRows(
    Sheet sheet, {
    Set<int> skipWidthRows = const {0, 1},
    Set<int> wrappedCols = const {},
    Map<int, double> minWidths = const {},
    Map<int, double> maxWidths = const {},
    double defaultMinWidth = 11.0,
    double defaultMaxWidth = 46.0,
    Map<int, double> fixedRowHeights = const {},
  }) {
    final maxCols = sheet.maxColumns;
    final maxRows = sheet.maxRows;
    if (maxCols <= 0 || maxRows <= 0) return;

    final colWidths = List<double>.filled(maxCols, defaultMinWidth);

    // 1. Medir anchos reales ignorando banners combinados
    for (var r = 0; r < maxRows; r++) {
      if (skipWidthRows.contains(r)) continue;
      final row = sheet.row(r);
      for (var c = 0; c < math.min(row.length, maxCols); c++) {
        final data = row[c];
        if (data == null || data.value == null) continue;
        final text = _formattedCellLengthHint(data.value!, data.cellStyle);
        if (text > colWidths[c]) {
          colWidths[c] = text;
        }
      }
    }

    for (var c = 0; c < maxCols; c++) {
      final minW = minWidths[c] ?? defaultMinWidth;
      final maxW = maxWidths[c] ?? defaultMaxWidth;
      final w = (colWidths[c] + 4.0).clamp(minW, maxW);
      colWidths[c] = w;
      sheet.setColumnWidth(c, w);
    }

    // 2. Ajustar altos de fila según saltos de línea y envoltura
    for (var r = 0; r < maxRows; r++) {
      if (fixedRowHeights.containsKey(r)) {
        sheet.setRowHeight(r, fixedRowHeights[r]!);
        continue;
      }
      if (skipWidthRows.contains(r)) continue;

      final row = sheet.row(r);
      var maxLines = 1;
      for (var c = 0; c < math.min(row.length, maxCols); c++) {
        final data = row[c];
        if (data == null || data.value == null) continue;
        final raw = data.value.toString();
        if (raw.isEmpty) continue;
        final isWrapped =
            wrappedCols.contains(c) ||
            data.cellStyle?.wrap == TextWrapping.WrapText;
        final effWidth = math.max(8.0, colWidths[c] - 2.0);
        var cellLines = 0;
        for (final segment in raw.split('\n')) {
          cellLines += isWrapped
              ? math.max(1, (segment.length / effWidth).ceil())
              : 1;
        }
        if (cellLines > maxLines) {
          maxLines = cellLines;
        }
      }
      final height = math.max(20.0, (maxLines * 14.5) + 7.0);
      sheet.setRowHeight(r, height.clamp(20.0, 140.0));
    }
  }

  static double _formattedCellLengthHint(CellValue value, CellStyle? style) {
    if (value is IntCellValue) {
      return value.value.toString().length + 2.0;
    }
    if (value is DoubleCellValue) {
      // Reservar espacio para separadores/decimales y símbolo %/h
      return value.value.toStringAsFixed(2).length + 4.0;
    }
    final raw = value.toString();
    var longestLine = 0;
    for (final line in raw.split('\n')) {
      if (line.length > longestLine) {
        longestLine = line.length;
      }
    }
    final extra = (style?.isBold ?? false) ? longestLine * 0.1 : 0.0;
    return longestLine + extra;
  }

  static String formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String formatDateTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '${formatDate(dt)} $h:$min';
  }
}

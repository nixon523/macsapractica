import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/reports/pdf_report_style.dart';
import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/asset.dart';

/// Elemento con información jerárquica para renderizado en árbol
class _HierarchicalAssetItem {
  final Asset asset;
  final int depth;

  const _HierarchicalAssetItem({
    required this.asset,
    required this.depth,
  });
}

/// Generador de Catálogo e Inventario de Activos por Área o Multi-Área en PDF
/// Organizado por jerarquía de árbol (Padre -> Sub-equipos -> Partes -> Sub-partes),
/// con sangría ASCII 100% compatible, anchos calibrados para códigos largos de 4to nivel
/// y banners de área de ancho completo.
class AssetAreaInventoryPdfBuilder {
  static Future<Uint8List> buildPdf({
    required List<Asset> assets,
    PdfPageFormat pageFormat = PdfPageFormat.letter,
    String title = 'INVENTARIO Y CATÁLOGO DE ACTIVOS',
    String? subtitle,
    Map<String, String> areaNamesMap = const {},
    String issuedByName = 'Administrador de Sistema',
    Uint8List? logoBytes,
    String? dateFilterLabel,
    String? statusFilterLabel,
    String? onlyProcessLabel,
  }) async {
    logoBytes = await PdfReportStyle.loadLogoBytes(overrideBytes: logoBytes);

    final pdf = pw.Document();
    final nowStr = PdfReportStyle.formatDateTime(DateTime.now());
    final isPortrait = pageFormat.width < pageFormat.height;

    // Métricas globales a nivel de Activo Padre (excluye hijos/subcomponentes)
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

    // Agrupar por área
    final Map<String, List<Asset>> grouped = {};
    for (final asset in assets) {
      grouped.putIfAbsent(asset.areaId, () => []).add(asset);
    }

    final filters = <({String label, String value})>[
      if (dateFilterLabel != null && dateFilterLabel.trim().isNotEmpty)
        (label: 'Periodo', value: dateFilterLabel),
      if (statusFilterLabel != null && statusFilterLabel.trim().isNotEmpty)
        (label: 'Estado', value: statusFilterLabel),
      if (onlyProcessLabel != null && onlyProcessLabel.trim().isNotEmpty)
        (label: 'Equipo', value: onlyProcessLabel),
    ];

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: PdfReportStyle.pageMargin(isPortrait),
        header: (context) => PdfReportStyle.buildHeader(
          context: context,
          logoBytes: logoBytes,
          issuedAtLabel: nowStr,
        ),
        footer: (context) => PdfReportStyle.buildFooter(
          issuedByName: issuedByName,
          registryCode: 'REG.GMC-MTN-INV-01',
        ),
        build: (pw.Context context) {
          return [
            PdfReportStyle.buildTitleBanner(
              title: title,
              subtitle: subtitle ??
                  'Catálogo jerárquico de activos, sub-equipos y disponibilidad operativa',
              filters: filters,
            ),
            pw.SizedBox(height: 10),

            // Resumen Ejecutivo de Métricas en tarjetas blancas uniformes
            pw.SizedBox(
              height: isPortrait ? 52 : 48,
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  PdfReportStyle.buildKpiCard(
                    'Áreas Incluidas',
                    '${grouped.keys.length}',
                    PdfReportStyle.darkBlue,
                  ),
                  pw.SizedBox(width: 6),
                  PdfReportStyle.buildKpiCard(
                    'Total Activos',
                    '$totalAssets',
                    PdfReportStyle.primaryBlue,
                  ),
                  pw.SizedBox(width: 6),
                  PdfReportStyle.buildKpiCard(
                    'Operativos',
                    '$activeCount',
                    PdfReportStyle.emerald,
                  ),
                  pw.SizedBox(width: 6),
                  PdfReportStyle.buildKpiCard(
                    'Fuera de Servicio',
                    '$inactiveCount',
                    PdfReportStyle.accentRed,
                  ),
                  pw.SizedBox(width: 6),
                  PdfReportStyle.buildKpiCard(
                    'Equipos Proceso',
                    '$processCount',
                    PdfReportStyle.purple,
                  ),
                  pw.SizedBox(width: 6),
                  PdfReportStyle.buildKpiCard(
                    'Disp. Media',
                    '${avgAvail.toStringAsFixed(1)}%',
                    PdfReportStyle.emerald,
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 8),

            // Widgets secuenciales por área (sin pw.Padding(child: pw.Column) para permitir paginado)
            ...grouped.entries.expand((entry) {
              final areaId = entry.key;
              final areaName = PdfReportStyle.clean(
                areaNamesMap[areaId] ?? areaId,
              );
              final areaAssets = entry.value;
              final treeItems = _buildHierarchicalTree(areaAssets);

              return <pw.Widget>[
                pw.SizedBox(height: 10),
                PdfReportStyle.buildSectionBar(
                  'ÁREA: $areaName ($areaId)',
                  rightNote: '${areaAssets.length} Activos',
                ),
                pw.SizedBox(height: 4),
                _buildAssetsTable(treeItems, isPortrait: isPortrait),
              ];
            }),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _buildAssetsTable(
    List<_HierarchicalAssetItem> items, {
    required bool isPortrait,
  }) {
    final headerFontSize = isPortrait ? 6.6 : 7.3;
    final cellFontSize = isPortrait ? 6.3 : 6.9;

    return pw.Table(
      border: pw.TableBorder.all(
        color: PdfReportStyle.borderColor,
        width: 0.45,
      ),
      columnWidths: isPortrait
          ? const {
              0: pw.FlexColumnWidth(2.0), // Código
              1: pw.FlexColumnWidth(3.0), // Nombre del Activo
              2: pw.FlexColumnWidth(1.0), // Nivel
              3: pw.FlexColumnWidth(1.5), // Marca/Modelo
              4: pw.FlexColumnWidth(1.2), // Serie
              5: pw.FixedColumnWidth(52), // Estado
              6: pw.FixedColumnWidth(38), // Proceso
              7: pw.FixedColumnWidth(40), // Disp %
            }
          : const {
              0: pw.FlexColumnWidth(2.1),
              1: pw.FlexColumnWidth(3.4),
              2: pw.FlexColumnWidth(1.1),
              3: pw.FlexColumnWidth(1.8),
              4: pw.FlexColumnWidth(1.4),
              5: pw.FixedColumnWidth(58),
              6: pw.FixedColumnWidth(44),
              7: pw.FixedColumnWidth(46),
            },
      children: [
        // Cabecera sólida azul repetible en cada página
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
          repeat: true,
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            _headerCell('Código', fontSize: headerFontSize),
            _headerCell('Nombre del Activo', fontSize: headerFontSize),
            _headerCell('Nivel', fontSize: headerFontSize),
            _headerCell('Marca / Modelo', fontSize: headerFontSize),
            _headerCell('N° Serie', fontSize: headerFontSize),
            _headerCell('Estado',
                fontSize: headerFontSize, align: pw.TextAlign.center),
            _headerCell('Proceso',
                fontSize: headerFontSize, align: pw.TextAlign.center),
            _headerCell('Disp. %',
                fontSize: headerFontSize, align: pw.TextAlign.center),
          ],
        ),

        // Filas de datos ordenadas en árbol jerárquico
        ...List.generate(items.length, (idx) {
          final item = items[idx];
          final a = item.asset;
          final isRoot = item.depth == 0;
          final brandModel = TextSanitizer.fixEncoding(
            '${a.brand ?? ''} ${a.model ?? ''}'.trim(),
          );
          final rowBg = isRoot
              ? PdfReportStyle.lightBlueBg
              : (idx.isOdd ? PdfReportStyle.zebraBg : null);

          return pw.TableRow(
            decoration: rowBg != null ? pw.BoxDecoration(color: rowBg) : null,
            verticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: [
              _cell(
                PdfReportStyle.clean(a.id),
                bold: isRoot,
                fontSize: cellFontSize - 0.1,
                color: isRoot ? PdfReportStyle.darkBlue : null,
              ),
              _nameCell(
                PdfReportStyle.clean(a.name),
                item.depth,
                isRoot,
                fontSize: cellFontSize,
              ),
              _cell(
                _formatLevel(a.level),
                bold: isRoot,
                fontSize: cellFontSize,
              ),
              _cell(
                PdfReportStyle.clean(brandModel),
                fontSize: cellFontSize,
              ),
              _cell(
                PdfReportStyle.clean(a.serial),
                fontSize: cellFontSize,
              ),
              pw.Padding(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 2.5),
                child: pw.Center(
                  child: PdfReportStyle.buildStatusChip(
                    _formatStatus(a.status),
                    _statusColor(a.status),
                    fontSize: isPortrait ? 5.6 : 6.1,
                  ),
                ),
              ),
              _cell(
                a.esEquipoProceso ? 'Sí' : 'No',
                bold: a.esEquipoProceso,
                fontSize: cellFontSize,
                color: a.esEquipoProceso
                    ? PdfReportStyle.darkBlue
                    : PdfReportStyle.slate,
                align: pw.TextAlign.center,
              ),
              _cell(
                '${a.availabilityPercentage.toStringAsFixed(1)}%',
                bold: isRoot,
                fontSize: cellFontSize,
                align: pw.TextAlign.center,
              ),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _headerCell(
    String text, {
    required double fontSize,
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3.5, vertical: 4.0),
      child: pw.Text(
        PdfReportStyle.clean(text),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget _nameCell(
    String name,
    int depth,
    bool isRoot, {
    required double fontSize,
  }) {
    final double leftIndent =
        depth == 0 ? 0.0 : (depth == 1 ? 6.0 : (depth == 2 ? 12.0 : 18.0));

    return pw.Padding(
      padding: pw.EdgeInsets.only(
        left: 3.5 + leftIndent,
        right: 3.5,
        top: 2.5,
        bottom: 2.5,
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (depth > 0)
            pw.Text(
              '- ',
              style: pw.TextStyle(
                fontSize: fontSize,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey700,
              ),
            ),
          pw.Expanded(
            child: pw.Text(
              name,
              style: pw.TextStyle(
                fontSize: fontSize,
                fontWeight: isRoot ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: isRoot ? PdfReportStyle.darkBlue : PdfColors.black,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _cell(
    String text, {
    bool bold = false,
    required double fontSize,
    PdfColor? color,
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3.0, vertical: 2.5),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? PdfColors.black,
        ),
      ),
    );
  }

  static PdfColor _statusColor(AssetStatus status) {
    switch (status) {
      case AssetStatus.active:
        return PdfReportStyle.emerald;
      case AssetStatus.inactive:
        return PdfReportStyle.accentRed;
      case AssetStatus.transferredDeactivated:
        return PdfReportStyle.amber;
      case AssetStatus.deleted:
        return PdfReportStyle.slate;
    }
  }

  /// Construye el árbol jerárquico determinístico (Padre -> Hijos -> Nietos)
  static List<_HierarchicalAssetItem> _buildHierarchicalTree(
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

    // Ordenar raíces por código natural (A1-001, A1-002, ...)
    rootAssets.sort((a, b) => a.id.compareTo(b.id));

    // Ordenar hijos de cada padre
    for (final list in childrenMap.values) {
      list.sort((a, b) => a.id.compareTo(b.id));
    }

    final List<_HierarchicalAssetItem> result = [];

    void traverse(Asset node, int depth) {
      result.add(_HierarchicalAssetItem(asset: node, depth: depth));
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
}

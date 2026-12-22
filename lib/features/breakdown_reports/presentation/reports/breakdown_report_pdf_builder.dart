import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/reports/pdf_report_style.dart';
import '../../domain/entities/breakdown_report.dart';

/// Generador de Reporte Ejecutivo de Averías e Incidencias en PDF
/// para Grupo Macsa con estética institucional unificada (`PdfReportStyle`),
/// métricas clave, tabla paginada repetible y bloque de validación y firmas.
class BreakdownReportPdfBuilder {
  static Future<Uint8List> buildPdf({
    required List<BreakdownReport> reports,
    PdfPageFormat pageFormat = PdfPageFormat.letter,
    String title = 'REPORTE EJECUTIVO DE AVERÍAS E INCIDENCIAS',
    String? subtitle,
    String? dateFilterLabel,
    String? areaFilterLabel,
    String issuedByName = 'Administración de Mantenimiento',
    Uint8List? logoBytes,
    Map<String, String> areaNamesMap = const {},
  }) async {
    final resolvedLogo = await PdfReportStyle.loadLogoBytes(
      overrideBytes: logoBytes,
    );

    final pdf = pw.Document();

    final totalCount = reports.length;
    final reportedCount = reports.where((r) => r.status == BreakdownReportStatus.reported).length;
    final inWorkOrderCount = reports.where((r) => r.status == BreakdownReportStatus.inWorkOrder).length;
    final resolvedCount = reports.where((r) => r.status == BreakdownReportStatus.resolved).length;
    final rejectedCount = reports.where((r) => r.status == BreakdownReportStatus.rejected).length;
    final openCount = reportedCount + inWorkOrderCount;
    final highSeverityCount = reports.where((r) => r.severity == BreakdownSeverity.high).length;
    final resolutionRate = totalCount > 0 ? (resolvedCount / totalCount) * 100.0 : 0.0;

    final nowStr = PdfReportStyle.formatDateTime(DateTime.now());
    final isPortrait = pageFormat.width < pageFormat.height;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: PdfReportStyle.pageMargin(isPortrait),
        header: (pw.Context context) => PdfReportStyle.buildHeader(
          context: context,
          logoBytes: resolvedLogo,
          issuedAtLabel: nowStr,
          systemSubtitle: 'Gestión de Averías, Confiabilidad y Paradas No Programadas',
        ),
        footer: (pw.Context context) => PdfReportStyle.buildFooter(
          issuedByName: issuedByName,
          registryCode: 'REG.GMC-MTN-AVR-01',
        ),
        build: (pw.Context context) {
          return [
            // Banner de Título y Filtros (con pw.Wrap seguro)
            PdfReportStyle.buildTitleBanner(
              title: title,
              subtitle: subtitle,
              filters: [
                (label: 'Periodo', value: dateFilterLabel ?? 'Histórico'),
                (label: 'Área', value: areaFilterLabel ?? 'Todas'),
              ],
            ),
            pw.SizedBox(height: 10),

            // Tarjetas KPI de Resumen
            pw.Row(
              children: [
                PdfReportStyle.buildKpiCard('Total Averías', '$totalCount', PdfReportStyle.darkBlue),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Abiertas / En Curso', '$openCount', PdfReportStyle.amber),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('En OT Activa', '$inWorkOrderCount', PdfReportStyle.primaryBlue),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Resueltas', '$resolvedCount', PdfReportStyle.emerald),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Rechazadas', '$rejectedCount', PdfReportStyle.slate),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Severidad Alta', '$highSeverityCount', PdfReportStyle.accentRed),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Tasa Resolución', '${resolutionRate.toStringAsFixed(1)}%', PdfReportStyle.emerald),
              ],
            ),
            pw.SizedBox(height: 12),

            // Tabla de Averías
            if (reports.isEmpty)
              pw.Container(
                alignment: pw.Alignment.center,
                padding: const pw.EdgeInsets.all(30),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfReportStyle.borderColor),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  'No se encontraron registros de averías para los filtros seleccionados.',
                  style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600),
                ),
              )
            else
              _buildReportsTable(
                reports,
                isPortrait: isPortrait,
                areaNamesMap: areaNamesMap,
              ),

            pw.SizedBox(height: 20),

            // Bloque de Firmas
            PdfReportStyle.buildSignatureBlock(
              signatures: [
                ('Responsable de Emisión', PdfReportStyle.clean(issuedByName)),
                ('Jefatura de Mantenimiento', 'Revisión Técnica'),
                ('Gerencia de Operaciones', 'Aprobación Ejecutiva'),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _buildReportsTable(
    List<BreakdownReport> reports, {
    bool isPortrait = false,
    Map<String, String> areaNamesMap = const {},
  }) {
    const tableHeaders = [
      'Folio Incidencia',
      'Activo / Equipo',
      'Área',
      'Severidad',
      'Estado',
      'Reportado Por',
      'Fecha Reporte',
      'OT Vinculada',
      'Resuelto Por',
      'Descripción del Fallo',
    ];

    final columnWidths = isPortrait
        ? const <int, pw.TableColumnWidth>{
            0: pw.FixedColumnWidth(54),
            1: pw.FlexColumnWidth(2.0),
            2: pw.FlexColumnWidth(1.1),
            3: pw.FixedColumnWidth(46),
            4: pw.FixedColumnWidth(56),
            5: pw.FlexColumnWidth(1.3),
            6: pw.FixedColumnWidth(50),
            7: pw.FixedColumnWidth(52),
            8: pw.FlexColumnWidth(1.3),
            9: pw.FlexColumnWidth(2.3),
          }
        : const <int, pw.TableColumnWidth>{
            0: pw.FixedColumnWidth(66),
            1: pw.FlexColumnWidth(2.0),
            2: pw.FlexColumnWidth(1.2),
            3: pw.FixedColumnWidth(52),
            4: pw.FixedColumnWidth(62),
            5: pw.FlexColumnWidth(1.4),
            6: pw.FixedColumnWidth(58),
            7: pw.FixedColumnWidth(58),
            8: pw.FlexColumnWidth(1.4),
            9: pw.FlexColumnWidth(2.6),
          };

    final headerFontSize = isPortrait ? 6.5 : 7.5;
    final cellFontSize = isPortrait ? 6.5 : 7.0;

    return pw.Table(
      border: pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.5),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      columnWidths: columnWidths,
      children: [
        // Fila Encabezado con Azul Corporativo sólido y texto blanco (repetible en páginas 2+)
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
          children: tableHeaders.map((h) {
            return pw.Padding(
              padding: pw.EdgeInsets.symmetric(
                horizontal: isPortrait ? 2 : 4,
                vertical: isPortrait ? 4 : 5,
              ),
              child: pw.Text(
                h,
                style: pw.TextStyle(
                  fontSize: headerFontSize,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white,
                ),
                textAlign: pw.TextAlign.center,
              ),
            );
          }).toList(),
        ),

        // Filas de Datos
        ...reports.asMap().entries.map((entry) {
          final index = entry.key;
          final r = entry.value;
          final isZebra = index.isOdd;
          final bgColor = isZebra ? PdfReportStyle.zebraBg : PdfColors.white;

          final repDate = r.reportedAt != null
              ? '${r.reportedAt!.day}/${r.reportedAt!.month}/${r.reportedAt!.year}'
              : '-';

          final areaDisplay = PdfReportStyle.clean(areaNamesMap[r.areaId] ?? r.areaId);
          final cleanDesc = PdfReportStyle.clean(r.description);
          final hasRejection = r.status == BreakdownReportStatus.rejected &&
              r.rejectionReason != null &&
              r.rejectionReason!.trim().isNotEmpty;
          final cleanRejection = hasRejection ? PdfReportStyle.clean(r.rejectionReason) : null;

          return pw.TableRow(
            decoration: pw.BoxDecoration(color: bgColor),
            children: [
              // Folio
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  PdfReportStyle.clean(r.id),
                  style: pw.TextStyle(
                    fontSize: cellFontSize + 0.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfReportStyle.darkBlue,
                  ),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              // Activo
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      PdfReportStyle.clean(r.assetName),
                      style: pw.TextStyle(
                        fontSize: cellFontSize + 0.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      PdfReportStyle.clean(r.assetId),
                      style: pw.TextStyle(
                        fontSize: cellFontSize - 0.3,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                ),
              ),
              // Área
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  areaDisplay,
                  style: pw.TextStyle(fontSize: cellFontSize),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              // Severidad
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: _buildSeverityChip(r.severity, isPortrait: isPortrait),
              ),
              // Estado
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: _buildStatusChip(r.status, isPortrait: isPortrait),
              ),
              // Reportado Por (sin maxLines: 1 restrictivo)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  PdfReportStyle.clean(r.reportedByUserName),
                  style: pw.TextStyle(fontSize: cellFontSize),
                ),
              ),
              // Fecha Reporte
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  repDate,
                  style: pw.TextStyle(fontSize: cellFontSize),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              // OT Vinculada
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  PdfReportStyle.clean(r.workOrderId),
                  style: pw.TextStyle(
                    fontSize: cellFontSize,
                    fontWeight: pw.FontWeight.bold,
                  ),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              // Resuelto Por (sin maxLines: 1 restrictivo)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  PdfReportStyle.clean(r.resolvedByUserName),
                  style: pw.TextStyle(fontSize: cellFontSize),
                ),
              ),
              // Descripción completa (+ motivo de rechazo si está rechazada)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      cleanDesc,
                      style: pw.TextStyle(
                        fontSize: cellFontSize,
                        color: PdfColors.grey800,
                      ),
                    ),
                    if (cleanRejection != null) ...[
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Motivo rechazo: $cleanRejection',
                        style: pw.TextStyle(
                          fontSize: cellFontSize - 0.2,
                          color: PdfReportStyle.accentRed,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _buildSeverityChip(
    BreakdownSeverity severity, {
    bool isPortrait = false,
  }) {
    final (label, color) = switch (severity) {
      BreakdownSeverity.high => ('Alta', PdfReportStyle.accentRed),
      BreakdownSeverity.medium => ('Media', PdfReportStyle.amber),
      BreakdownSeverity.low => ('Baja', PdfReportStyle.slate),
    };

    return PdfReportStyle.buildStatusChip(
      label,
      color,
      fontSize: isPortrait ? 6.0 : 6.5,
    );
  }

  static pw.Widget _buildStatusChip(
    BreakdownReportStatus status, {
    bool isPortrait = false,
  }) {
    final (label, color) = switch (status) {
      BreakdownReportStatus.reported => ('Reportada', PdfReportStyle.amber),
      BreakdownReportStatus.returned => ('Devuelta', PdfReportStyle.primaryBlue),
      BreakdownReportStatus.inWorkOrder => ('En OT', PdfReportStyle.primaryBlue),
      BreakdownReportStatus.resolved => ('Resuelta', PdfReportStyle.emerald),
      BreakdownReportStatus.rejected => ('Rechazada', PdfReportStyle.slate),
    };

    return PdfReportStyle.buildStatusChip(
      label,
      color,
      fontSize: isPortrait ? 6.0 : 6.5,
    );
  }
}


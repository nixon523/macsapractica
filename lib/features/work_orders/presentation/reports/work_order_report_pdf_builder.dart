import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/reports/pdf_report_style.dart';
import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/work_order.dart';

/// Generador de Reporte Consolidado de Órdenes de Trabajo en PDF
/// Diseñado con estética ejecutiva institucional de Grupo Macsa,
/// métricas en tarjetas, tabla paginada y bloque formal de validación y firmas.
class WorkOrderReportPdfBuilder {
  static Future<Uint8List> buildPdf({
    required List<WorkOrder> workOrders,
    PdfPageFormat pageFormat = PdfPageFormat.letter,
    String title = 'REPORTE CONSOLIDADO DE ÓRDENES DE TRABAJO',
    String? subtitle,
    String? dateFilterLabel,
    String? areaFilterLabel,
    String issuedByName = 'Administración de Mantenimiento',
    Uint8List? logoBytes,
  }) async {
    final resolvedLogo = await PdfReportStyle.loadLogoBytes(
      overrideBytes: logoBytes,
    );

    final pdf = pw.Document();

    final totalCount = workOrders.length;
    final pendingCount = workOrders.where((o) => o.status == WorkOrderStatus.pending).length;
    final inProgressCount = workOrders.where((o) => o.status == WorkOrderStatus.inProgress).length;
    final completedCount = workOrders.where((o) => o.status == WorkOrderStatus.completed).length;
    final cancelledCount = workOrders.where((o) => o.status == WorkOrderStatus.cancelled).length;
    final compliancePct = totalCount > 0 ? (completedCount / totalCount) * 100.0 : 0.0;

    double totalActHours = 0.0;
    for (final o in workOrders) {
      totalActHours += (o.actualHours ?? 0.0);
    }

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
        ),
        footer: (pw.Context context) => PdfReportStyle.buildFooter(
          issuedByName: issuedByName,
          registryCode: 'REG.GMC-MTN-REP-01',
        ),
        build: (pw.Context context) {
          return [
            // Banner de Título y Filtros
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
                PdfReportStyle.buildKpiCard('Total OTs', '$totalCount', PdfReportStyle.darkBlue),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Pendientes', '$pendingCount', PdfReportStyle.amber),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('En Progreso', '$inProgressCount', PdfReportStyle.primaryBlue),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Completadas', '$completedCount', PdfReportStyle.emerald),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Canceladas', '$cancelledCount', PdfReportStyle.slate),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('% Cumplimiento', '${compliancePct.toStringAsFixed(1)}%', PdfReportStyle.emerald),
                pw.SizedBox(width: isPortrait ? 5 : 8),
                PdfReportStyle.buildKpiCard('Horas Invertidas', '${totalActHours.toStringAsFixed(1)} h', PdfReportStyle.darkBlue),
              ],
            ),
            pw.SizedBox(height: 12),

            // Tabla de Órdenes de Trabajo
            if (workOrders.isEmpty)
              pw.Container(
                alignment: pw.Alignment.center,
                padding: const pw.EdgeInsets.all(30),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfReportStyle.borderColor),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  'No se encontraron órdenes de trabajo para los criterios seleccionados.',
                  style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600),
                ),
              )
            else
              _buildOrdersTable(workOrders, isPortrait: isPortrait),

            pw.SizedBox(height: 20),

            // Bloque de Firmas de Validación
            PdfReportStyle.buildSignatureBlock(
              signatures: const [
                ('Ejecutor', 'Personal de Mantenimiento'),
                ('Calidad / Inocuidad', 'Validación de Calidad'),
                ('Jefatura de Mantenimiento', 'Validación de Mantenimiento'),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _buildOrdersTable(List<WorkOrder> orders, {bool isPortrait = false}) {
    const tableHeaders = [
      'Folio OT',
      'Activo / Equipo',
      'Área',
      'Tipo / Clasif.',
      'Prioridad',
      'Estado',
      'Responsable',
      'Horas (Est/Real)',
      'Fecha Prog.',
      'Descripción / Fallo',
    ];

    final columnWidths = isPortrait
        ? const <int, pw.TableColumnWidth>{
            0: pw.FixedColumnWidth(58),
            1: pw.FlexColumnWidth(2.0),
            2: pw.FlexColumnWidth(1.1),
            3: pw.FlexColumnWidth(1.1),
            4: pw.FixedColumnWidth(44),
            5: pw.FixedColumnWidth(60),
            6: pw.FlexColumnWidth(1.3),
            7: pw.FixedColumnWidth(45),
            8: pw.FixedColumnWidth(45),
            9: pw.FlexColumnWidth(2.1),
          }
        : const <int, pw.TableColumnWidth>{
            0: pw.FixedColumnWidth(68),
            1: pw.FlexColumnWidth(2.2),
            2: pw.FlexColumnWidth(1.4),
            3: pw.FlexColumnWidth(1.3),
            4: pw.FixedColumnWidth(50),
            5: pw.FixedColumnWidth(68),
            6: pw.FlexColumnWidth(1.4),
            7: pw.FixedColumnWidth(55),
            8: pw.FixedColumnWidth(55),
            9: pw.FlexColumnWidth(2.5),
          };

    final headerFontSize = isPortrait ? 6.5 : 7.5;
    final cellFontSize = isPortrait ? 6.5 : 7.0;

    return pw.Table(
      border: pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.5),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      columnWidths: columnWidths,
      children: [
        // Fila Encabezado con Azul Corporativo y texto blanco (repetible en páginas 2+)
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
        ...orders.asMap().entries.map((entry) {
          final index = entry.key;
          final o = entry.value;
          final isZebra = index.isOdd;
          final bgColor = isZebra ? PdfReportStyle.zebraBg : PdfColors.white;

          final estH = (o.estimatedHours ?? 0).toStringAsFixed(1);
          final actH = (o.actualHours ?? 0).toStringAsFixed(1);
          final hoursText = '$estH / $actH h';
          final progDate = o.scheduledDate != null
              ? '${o.scheduledDate!.day}/${o.scheduledDate!.month}/${o.scheduledDate!.year}'
              : '-';

          final sanitizedDesc = TextSanitizer.cleanDescription(o.description);
          final cleanDesc = sanitizedDesc.isEmpty ? '-' : sanitizedDesc;
          final typeText = o.isPreventive
              ? 'Preventivo'
              : (o.isCorrective
                    ? 'Correctivo'
                    : PdfReportStyle.clean(o.requestedWorkTypes.firstOrNull, fallback: 'General'));
          final responsibleText = o.esPersonalExterno
              ? 'Personal Externo (Contratista)'
              : PdfReportStyle.clean(o.assignedTo, fallback: 'Sin asignar');

          return pw.TableRow(
            decoration: pw.BoxDecoration(color: bgColor),
            children: [
              // Folio
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: pw.Text(
                  PdfReportStyle.clean(o.displayCorrelative),
                  maxLines: 1,
                  style: pw.TextStyle(
                    fontSize: cellFontSize,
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
                      PdfReportStyle.clean(o.assetName),
                      style: pw.TextStyle(fontSize: cellFontSize + 0.5, fontWeight: pw.FontWeight.bold),
                      maxLines: 2,
                    ),
                    pw.Text(
                      PdfReportStyle.clean(o.assetId),
                      style: const pw.TextStyle(fontSize: 6.5, color: PdfColors.grey700),
                    ),
                  ],
                ),
              ),
              // Área
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  PdfReportStyle.clean(o.areaName ?? o.areaId),
                  style: pw.TextStyle(fontSize: cellFontSize),
                  maxLines: 2,
                ),
              ),
              // Tipo / Clasif.
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  typeText,
                  style: pw.TextStyle(fontSize: cellFontSize),
                ),
              ),
              // Prioridad
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: _buildPriorityChip(o.priority),
              ),
              // Estado
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: _buildStatusChip(o.status),
              ),
              // Responsable
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  responsibleText,
                  style: pw.TextStyle(fontSize: cellFontSize),
                  maxLines: 2,
                ),
              ),
              // Horas
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  hoursText,
                  style: pw.TextStyle(fontSize: cellFontSize),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              // Fecha Prog.
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  progDate,
                  style: pw.TextStyle(fontSize: cellFontSize),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              // Descripción
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: pw.Text(
                  cleanDesc,
                  style: pw.TextStyle(fontSize: cellFontSize, color: PdfColors.grey800),
                  maxLines: 2,
                ),
              ),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _buildStatusChip(WorkOrderStatus status) {
    final (label, color) = switch (status) {
      WorkOrderStatus.pending => ('Pendiente', PdfReportStyle.amber),
      WorkOrderStatus.inProgress => ('En Curso', PdfReportStyle.primaryBlue),
      WorkOrderStatus.paused => ('Pausada', PdfReportStyle.amber),
      WorkOrderStatus.reviewPending => ('Por Validar', PdfReportStyle.primaryBlue),
      WorkOrderStatus.completed => ('Completada', PdfReportStyle.emerald),
      WorkOrderStatus.cancelled => ('Cancelada', PdfReportStyle.slate),
      WorkOrderStatus.unfulfilled => ('Incumplida', PdfReportStyle.accentRed),
      WorkOrderStatus.rescheduled => ('Reprogramada', PdfReportStyle.slate),
    };

    return PdfReportStyle.buildStatusChip(label, color);
  }

  static pw.Widget _buildPriorityChip(WorkOrderPriority priority) {
    final (label, color) = switch (priority) {
      WorkOrderPriority.high => ('Alta', PdfReportStyle.accentRed),
      WorkOrderPriority.medium => ('Media', PdfReportStyle.amber),
      WorkOrderPriority.low => ('Baja', PdfReportStyle.slate),
    };

    return PdfReportStyle.buildStatusChip(label, color);
  }
}


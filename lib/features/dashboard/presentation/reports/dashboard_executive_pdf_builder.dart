import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/reports/pdf_report_style.dart';
import '../../../work_orders/domain/entities/work_order.dart';
import '../../domain/entities/cost_center_maintenance_stats.dart';
import '../../domain/entities/dashboard_analytics.dart';
import '../../domain/entities/dashboard_stats.dart';
import '../viewmodels/dashboard_viewmodel.dart';

/// Generador ejecutivo de Reporte Integral del Dashboard CMMS Grupo Macsa en PDF.
class DashboardExecutivePdfBuilder {
  static const _compactPadding =
      pw.EdgeInsets.symmetric(horizontal: 3.5, vertical: 3.0);
  static const _tightPadding =
      pw.EdgeInsets.symmetric(horizontal: 2.8, vertical: 2.6);

  static Future<Uint8List> buildPdf({
    required DashboardStats? stats,
    required String periodLabel,
    required String filterLabel,
    required List<DashboardChartPoint> chartPoints,
    required List<AssetFailureSummary> topAssets,
    required List<RecurrentFaultSummary> recurrentFaults,
    required WorkOrderTimeOverview timeOverview,
    required List<CostCenterMaintenanceStats> costCenters,
    List<PersonnelProductivityStats> personnelProductivity = const [],
    PdfPageFormat pageFormat = PdfPageFormat.letter,
    String issuedByName = 'Gerencia / Jefatura de Mantenimiento',
    Uint8List? logoBytes,
  }) async {
    logoBytes = await PdfReportStyle.loadLogoBytes(overrideBytes: logoBytes);

    final pdf = pw.Document();
    final nowStr = PdfReportStyle.formatDateTime(DateTime.now());
    final isPortrait = pageFormat.width < pageFormat.height;

    final totalAssets = stats?.totalAssets ?? 0;
    final activeAssets = stats?.activeAssets ?? 0;
    final processActive = stats?.processParentActiveAssets ?? 0;
    final processTotal = stats?.processParentTotalAssets ?? 0;
    final generalActive = stats?.generalParentActiveAssets ?? 0;
    final generalTotal = stats?.generalParentTotalAssets ?? 0;
    final openBreakdowns = stats?.openBreakdowns ?? 0;
    final unassignedBreakdowns = stats?.unassignedBreakdowns ?? 0;
    final openProcessBreakdowns = stats?.openProcessBreakdowns ?? 0;
    final pendingOrders = stats?.pendingWorkOrders ?? 0;
    final pmRate = stats?.pmComplianceRate ?? 100.0;

    final totalAverias =
        chartPoints.fold<int>(0, (s, p) => s + p.averiasCount);
    final totalOpenPeriod =
        chartPoints.fold<int>(0, (s, p) => s + p.pendingWorkOrdersCount);
    final totalClosedPeriod =
        chartPoints.fold<int>(0, (s, p) => s + p.completedWorkOrdersCount);
    final totalUnassignedPeriod =
        chartPoints.fold<int>(0, (s, p) => s + p.unassignedBreakdownsCount);
    final totalCancelledPeriod =
        chartPoints.fold<int>(0, (s, p) => s + p.cancelledWorkOrdersCount);

    final topAssetsShown = topAssets.take(15).toList();
    final faultsShown = recurrentFaults.take(12).toList();
    final timeItemsShown = timeOverview.items.take(35).toList();
    final personnelShown = personnelProductivity.take(20).toList();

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
          registryCode: 'REG.GMC-DSH-REP-01',
        ),
        build: (context) => [
          PdfReportStyle.buildTitleBanner(
            title: 'REPORTE EJECUTIVO DE MANTENIMIENTO Y CONFIABILIDAD',
            subtitle:
                'Consolidado gerencial de operatividad, averías, OTs, costos y productividad',
            filters: [
              (label: 'Periodo', value: periodLabel),
              (label: 'Alcance', value: filterLabel),
            ],
          ),
          pw.SizedBox(height: 10),

          // 1. Indicadores Clave de Planta
          PdfReportStyle.buildSectionBar(
            '1. Resumen Ejecutivo de Infraestructura y Operación',
          ),
          pw.SizedBox(height: 6),
          pw.SizedBox(
            height: isPortrait ? 64 : 58,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                PdfReportStyle.buildKpiCard(
                  'Activos Padre Operativos',
                  '$activeAssets / $totalAssets',
                  PdfReportStyle.primaryBlue,
                  detail:
                      'Proceso: $processActive/$processTotal | Grals: $generalActive/$generalTotal',
                ),
                pw.SizedBox(width: 6),
                PdfReportStyle.buildKpiCard(
                  'Operatividad Padre',
                  '${(stats?.parentOperativityPct ?? 100.0).toStringAsFixed(1)}%',
                  PdfReportStyle.emerald,
                  detail: 'Inactivos: ${stats?.parentInactiveAssets ?? 0}',
                ),
                pw.SizedBox(width: 6),
                PdfReportStyle.buildKpiCard(
                  'Averías Abiertas',
                  '$openBreakdowns',
                  PdfReportStyle.accentRed,
                  detail:
                      'En Proceso: $openProcessBreakdowns | Sin OT: $unassignedBreakdowns',
                ),
                pw.SizedBox(width: 6),
                PdfReportStyle.buildKpiCard(
                  'OTs Abiertas',
                  '$pendingOrders',
                  PdfReportStyle.amber,
                  detail: 'Cumplimiento PM: ${pmRate.toStringAsFixed(1)}%',
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),

          // 2. Balance Operativo por Corte
          PdfReportStyle.buildSectionBar(
            '2. Balance Operativo y Flujo por Corte',
            rightNote: '$periodLabel · $filterLabel',
          ),
          pw.SizedBox(height: 5),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Corte',
              'Rango',
              'Averías',
              'Sin OT',
              'OTs Abiertas',
              'OTs Cerradas',
              'Canceladas',
              'Efectividad',
            ],
            data: [
              ...chartPoints.map((p) {
                final rate = p.resolutionRate;
                return [
                  PdfReportStyle.clean(p.label),
                  PdfReportStyle.clean(p.sublabel),
                  '${p.averiasCount}',
                  '${p.unassignedBreakdownsCount}',
                  '${p.pendingWorkOrdersCount}',
                  '${p.completedWorkOrdersCount}',
                  '${p.cancelledWorkOrdersCount}',
                  rate != null ? '${rate.toStringAsFixed(0)}%' : '-',
                ];
              }),
              [
                'TOTAL PERIODO',
                '-',
                '$totalAverias',
                '$totalUnassignedPeriod',
                '$totalOpenPeriod',
                '$totalClosedPeriod',
                '$totalCancelledPeriod',
                '-',
              ],
            ],
            columnWidths: isPortrait
                ? const {
                    0: pw.FlexColumnWidth(1.6),
                    1: pw.FlexColumnWidth(1.5),
                    2: pw.FixedColumnWidth(40),
                    3: pw.FixedColumnWidth(36),
                    4: pw.FixedColumnWidth(46),
                    5: pw.FixedColumnWidth(48),
                    6: pw.FixedColumnWidth(48),
                    7: pw.FixedColumnWidth(48),
                  }
                : const {
                    0: pw.FlexColumnWidth(1.8),
                    1: pw.FlexColumnWidth(1.8),
                    2: pw.FixedColumnWidth(52),
                    3: pw.FixedColumnWidth(48),
                    4: pw.FixedColumnWidth(62),
                    5: pw.FixedColumnWidth(62),
                    6: pw.FixedColumnWidth(58),
                    7: pw.FixedColumnWidth(58),
                  },
            cellPadding: _compactPadding,
            headerPadding: _compactPadding,
            headerStyle: _tableHeaderStyle(isPortrait),
            headerDecoration:
                const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
            cellStyle: pw.TextStyle(fontSize: isPortrait ? 6.8 : 7.4),
            oddRowDecoration:
                const pw.BoxDecoration(color: PdfReportStyle.zebraBg),
            border:
                pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.4),
            cellAlignment: pw.Alignment.center,
            cellAlignments: const {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
            },
          ),
          pw.SizedBox(height: 14),

          // 3. Top Equipos con Mayor Recurrencia de Fallas
          PdfReportStyle.buildSectionBar(
            '3. Equipos con Mayor Recurrencia de Fallas',
            rightNote: topAssets.length > topAssetsShown.length
                ? 'Top ${topAssetsShown.length} de ${topAssets.length}'
                : null,
          ),
          pw.SizedBox(height: 5),
          if (topAssets.isEmpty)
            _emptyNote('No se registraron fallas ni correctivos en este periodo.')
          else ...[
            pw.TableHelper.fromTextArray(
              headers: const [
                '#',
                'Equipo',
                'Área',
                'Tipo',
                'Averías',
                'Abiertas',
                'OTs CM',
                'Horas Reales',
                'Falla más frecuente',
              ],
              data: List.generate(topAssetsShown.length, (i) {
                final a = topAssetsShown[i];
                return [
                  '${i + 1}',
                  PdfReportStyle.clean('${a.assetId} · ${a.assetName}'),
                  PdfReportStyle.clean(a.areaName),
                  a.isProcessEquipment ? 'Proceso' : 'General',
                  '${a.breakdownCount}',
                  '${a.openBreakdownsCount}',
                  '${a.correctiveWorkOrdersCount}',
                  '${a.totalRealHours.toStringAsFixed(1)} h',
                  PdfReportStyle.clean(a.topFaultDescription),
                ];
              }),
              columnWidths: isPortrait
                  ? const {
                      0: pw.FixedColumnWidth(20),
                      1: pw.FlexColumnWidth(2.2),
                      2: pw.FlexColumnWidth(1.3),
                      3: pw.FixedColumnWidth(38),
                      4: pw.FixedColumnWidth(34),
                      5: pw.FixedColumnWidth(36),
                      6: pw.FixedColumnWidth(36),
                      7: pw.FixedColumnWidth(44),
                      8: pw.FlexColumnWidth(2.0),
                    }
                  : const {
                      0: pw.FixedColumnWidth(22),
                      1: pw.FlexColumnWidth(2.4),
                      2: pw.FlexColumnWidth(1.5),
                      3: pw.FixedColumnWidth(46),
                      4: pw.FixedColumnWidth(42),
                      5: pw.FixedColumnWidth(44),
                      6: pw.FixedColumnWidth(44),
                      7: pw.FixedColumnWidth(52),
                      8: pw.FlexColumnWidth(2.3),
                    },
              cellPadding: _compactPadding,
              headerPadding: _compactPadding,
              headerStyle: _tableHeaderStyle(isPortrait),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
              cellStyle: pw.TextStyle(fontSize: isPortrait ? 6.6 : 7.2),
              oddRowDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.zebraBg),
              border: pw.TableBorder.all(
                  color: PdfReportStyle.borderColor, width: 0.4),
              cellAlignment: pw.Alignment.center,
              cellAlignments: const {
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerLeft,
                8: pw.Alignment.centerLeft,
              },
            ),
            if (topAssets.length > topAssetsShown.length)
              _truncatedNote(topAssetsShown.length, topAssets.length),
          ],
          pw.SizedBox(height: 14),

          // 4. Averías Más Frecuentes
          PdfReportStyle.buildSectionBar(
            '4. Catálogo de Averías Más Recurrentes',
            rightNote: recurrentFaults.length > faultsShown.length
                ? 'Top ${faultsShown.length} de ${recurrentFaults.length}'
                : null,
          ),
          pw.SizedBox(height: 5),
          if (recurrentFaults.isEmpty)
            _emptyNote('Sin recurrencias registradas en el rango.')
          else ...[
            pw.TableHelper.fromTextArray(
              headers: const [
                '#',
                'Descripción de la Falla',
                'Ocurrencias',
                'Equipos',
                'En Proceso',
                'Abiertas',
                'Prom. Real',
              ],
              data: List.generate(faultsShown.length, (i) {
                final f = faultsShown[i];
                return [
                  '${i + 1}',
                  PdfReportStyle.clean(f.faultLabel),
                  '${f.occurrences}',
                  '${f.affectedAssetsCount}',
                  '${f.processOccurrences}',
                  '${f.openCount}',
                  '${f.avgRealHours.toStringAsFixed(1)} h',
                ];
              }),
              columnWidths: isPortrait
                  ? const {
                      0: pw.FixedColumnWidth(22),
                      1: pw.FlexColumnWidth(3.6),
                      2: pw.FixedColumnWidth(50),
                      3: pw.FixedColumnWidth(42),
                      4: pw.FixedColumnWidth(48),
                      5: pw.FixedColumnWidth(42),
                      6: pw.FixedColumnWidth(50),
                    }
                  : const {
                      0: pw.FixedColumnWidth(24),
                      1: pw.FlexColumnWidth(4.5),
                      2: pw.FixedColumnWidth(60),
                      3: pw.FixedColumnWidth(52),
                      4: pw.FixedColumnWidth(58),
                      5: pw.FixedColumnWidth(52),
                      6: pw.FixedColumnWidth(60),
                    },
              cellPadding: _compactPadding,
              headerPadding: _compactPadding,
              headerStyle: _tableHeaderStyle(isPortrait),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
              cellStyle: pw.TextStyle(fontSize: isPortrait ? 6.8 : 7.2),
              oddRowDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.zebraBg),
              border: pw.TableBorder.all(
                  color: PdfReportStyle.borderColor, width: 0.4),
              cellAlignment: pw.Alignment.center,
              cellAlignments: const {1: pw.Alignment.centerLeft},
            ),
            if (recurrentFaults.length > faultsShown.length)
              _truncatedNote(faultsShown.length, recurrentFaults.length),
          ],
          pw.SizedBox(height: 14),

          // 5. Tiempos Reales de OTs (General e Individual)
          PdfReportStyle.buildSectionBar(
            '5. Tiempos Reales por Orden de Trabajo (General e Individual)',
            rightNote: timeOverview.items.length > timeItemsShown.length
                ? 'Mostrando ${timeItemsShown.length} de ${timeOverview.items.length}'
                : null,
          ),
          pw.SizedBox(height: 5),
          pw.Container(
            padding: const pw.EdgeInsets.all(7),
            decoration: pw.BoxDecoration(
              color: PdfReportStyle.lightBlueBg,
              border:
                  pw.Border.all(color: PdfReportStyle.borderColor, width: 0.5),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _inlineStat('OTs Analizadas', '${timeOverview.totalOrders}'),
                _inlineStat(
                  'Cerradas / Abiertas',
                  '${timeOverview.closedOrders} / ${timeOverview.openOrders}',
                ),
                _inlineStat(
                  'Total Horas Reales',
                  '${timeOverview.totalRealHours.toStringAsFixed(1)} h',
                ),
                _inlineStat(
                  'Promedio Real / OT',
                  '${timeOverview.avgRealHoursPerMeasuredOrder.toStringAsFixed(2)} h',
                ),
                _inlineStat(
                  'Total Pausas',
                  '${timeOverview.totalPausedMinutes} min',
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 6),
          if (timeOverview.items.isEmpty)
            _emptyNote('No hay órdenes de trabajo en el periodo seleccionado.')
          else ...[
            _buildWorkOrderTimesTable(
              timeItemsShown,
              isPortrait: isPortrait,
            ),
            if (timeOverview.items.length > timeItemsShown.length)
              _truncatedNote(timeItemsShown.length, timeOverview.items.length),
          ],
          pw.SizedBox(height: 14),

          // 6. Resumen por Centro de Costo
          PdfReportStyle.buildSectionBar(
            '6. Mantenimientos y Horas por Centro de Costo',
          ),
          pw.SizedBox(height: 5),
          if (costCenters.isEmpty)
            _emptyNote('Sin actividad por centro de costo en el rango.')
          else
            pw.TableHelper.fromTextArray(
              headers: const [
                'Centro Costo',
                'Área',
                'Total',
                'Comp.',
                'Proc.',
                'Canc.',
                'CM',
                'PM',
                'Horas Reales',
              ],
              data: costCenters
                  .map(
                    (c) => [
                      PdfReportStyle.clean(c.costCenter),
                      PdfReportStyle.clean(c.areaName),
                      '${c.totalMaintenance}',
                      '${c.completed}',
                      '${c.inProgress}',
                      '${c.cancelled}',
                      '${c.corrective}',
                      '${c.preventive}',
                      '${c.totalRealHours.toStringAsFixed(1)} h',
                    ],
                  )
                  .toList(),
              columnWidths: isPortrait
                  ? const {
                      0: pw.FlexColumnWidth(1.4),
                      1: pw.FlexColumnWidth(2.2),
                      2: pw.FixedColumnWidth(32),
                      3: pw.FixedColumnWidth(32),
                      4: pw.FixedColumnWidth(32),
                      5: pw.FixedColumnWidth(32),
                      6: pw.FixedColumnWidth(28),
                      7: pw.FixedColumnWidth(28),
                      8: pw.FixedColumnWidth(48),
                    }
                  : const {
                      0: pw.FlexColumnWidth(1.5),
                      1: pw.FlexColumnWidth(2.6),
                      2: pw.FixedColumnWidth(42),
                      3: pw.FixedColumnWidth(42),
                      4: pw.FixedColumnWidth(42),
                      5: pw.FixedColumnWidth(42),
                      6: pw.FixedColumnWidth(36),
                      7: pw.FixedColumnWidth(36),
                      8: pw.FixedColumnWidth(58),
                    },
              cellPadding: _compactPadding,
              headerPadding: _compactPadding,
              headerStyle: _tableHeaderStyle(isPortrait),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
              cellStyle: pw.TextStyle(fontSize: isPortrait ? 6.8 : 7.2),
              oddRowDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.zebraBg),
              border: pw.TableBorder.all(
                  color: PdfReportStyle.borderColor, width: 0.4),
              cellAlignment: pw.Alignment.center,
              cellAlignments: const {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerLeft,
              },
            ),
          pw.SizedBox(height: 14),

          // 7. Productividad del Personal Técnico y Personal Externo
          PdfReportStyle.buildSectionBar(
            '7. Productividad del Personal Técnico y Mantenimiento Externo',
            rightNote: personnelProductivity.length > personnelShown.length
                ? 'Top ${personnelShown.length} de ${personnelProductivity.length}'
                : null,
          ),
          pw.SizedBox(height: 5),
          pw.Container(
            padding: const pw.EdgeInsets.all(7),
            decoration: pw.BoxDecoration(
              color: PdfReportStyle.lightBlueBg,
              border:
                  pw.Border.all(color: PdfReportStyle.borderColor, width: 0.5),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _inlineStat(
                  'OTs Personal Interno',
                  '${stats?.internalWorkOrdersInPeriod ?? 0} (${stats?.internalCompletedInPeriod ?? 0} cerradas)',
                ),
                _inlineStat(
                  'OTs Personal Externo',
                  '${stats?.externalWorkOrdersInPeriod ?? 0} (${stats?.externalCompletedInPeriod ?? 0} cerradas)',
                ),
                _inlineStat(
                  'Hrs Personal Externo',
                  '${(stats?.externalRealHoursInPeriod ?? 0.0).toStringAsFixed(1)} h',
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 6),
          if (personnelProductivity.isEmpty)
            _emptyNote(
                'Sin asignaciones de personal interno registradas en el rango.')
          else ...[
            pw.TableHelper.fromTextArray(
              headers: const [
                '#',
                'Colaborador',
                'Área / Puesto',
                'Antigüedad',
                'Comp.',
                'Act./Pend.',
                'CM/PM',
                'Hrs Reales',
                'Prom/OT',
                'En Curso',
              ],
              data: List.generate(personnelShown.length, (i) {
                final p = personnelShown[i];
                return [
                  '${i + 1}',
                  PdfReportStyle.clean(p.fullName),
                  PdfReportStyle.clean('${p.areaName} - ${p.position}'),
                  PdfReportStyle.clean(p.formattedTenure),
                  '${p.completedOrders}',
                  '${p.inProgressOrPausedOrders}/${p.pendingOrders}',
                  '${p.correctiveOrders}/${p.preventiveOrders}',
                  '${p.totalRealHours.toStringAsFixed(2)} h',
                  '${p.avgHoursPerOrder.toStringAsFixed(2)} h',
                  p.activeRunningMinutes > 0
                      ? PdfReportStyle.clean(p.formattedRunningTime)
                      : '-',
                ];
              }),
              columnWidths: isPortrait
                  ? const {
                      0: pw.FixedColumnWidth(18),
                      1: pw.FlexColumnWidth(1.8),
                      2: pw.FlexColumnWidth(2.0),
                      3: pw.FixedColumnWidth(42),
                      4: pw.FixedColumnWidth(30),
                      5: pw.FixedColumnWidth(38),
                      6: pw.FixedColumnWidth(34),
                      7: pw.FixedColumnWidth(42),
                      8: pw.FixedColumnWidth(38),
                      9: pw.FixedColumnWidth(38),
                    }
                  : const {
                      0: pw.FixedColumnWidth(22),
                      1: pw.FlexColumnWidth(2.0),
                      2: pw.FlexColumnWidth(2.4),
                      3: pw.FixedColumnWidth(52),
                      4: pw.FixedColumnWidth(38),
                      5: pw.FixedColumnWidth(48),
                      6: pw.FixedColumnWidth(42),
                      7: pw.FixedColumnWidth(50),
                      8: pw.FixedColumnWidth(46),
                      9: pw.FixedColumnWidth(46),
                    },
              cellPadding: _compactPadding,
              headerPadding: _compactPadding,
              headerStyle: _tableHeaderStyle(isPortrait),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
              cellStyle: pw.TextStyle(fontSize: isPortrait ? 6.5 : 7.0),
              oddRowDecoration:
                  const pw.BoxDecoration(color: PdfReportStyle.zebraBg),
              border: pw.TableBorder.all(
                  color: PdfReportStyle.borderColor, width: 0.4),
              cellAlignment: pw.Alignment.center,
              cellAlignments: const {
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerLeft,
              },
            ),
            if (personnelProductivity.length > personnelShown.length)
              _truncatedNote(
                  personnelShown.length, personnelProductivity.length),
          ],

          pw.SizedBox(height: 16),
          PdfReportStyle.buildSignatureBlock(),
        ],
      ),
    );

    return pdf.save();
  }

  static pw.Widget _buildWorkOrderTimesTable(
    List<WorkOrderTimeMetric> items, {
    required bool isPortrait,
  }) {
    final fontSize = isPortrait ? 6.1 : 6.7;
    final headerStyle = _tableHeaderStyle(isPortrait);

    const headers = [
      'Folio OT',
      'Equipo',
      'Criticidad',
      'Ejecución',
      'Creación',
      'Inicio Real',
      'Cierre / Aprob.',
      'Est. (h)',
      'Real (h)',
      'Pausas',
      'Estado',
    ];

    return pw.Table(
      border:
          pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.4),
      columnWidths: isPortrait
          ? const {
              0: pw.FixedColumnWidth(48),
              1: pw.FlexColumnWidth(2.0),
              2: pw.FixedColumnWidth(40),
              3: pw.FlexColumnWidth(1.3),
              4: pw.FixedColumnWidth(46),
              5: pw.FixedColumnWidth(46),
              6: pw.FixedColumnWidth(46),
              7: pw.FixedColumnWidth(28),
              8: pw.FixedColumnWidth(28),
              9: pw.FixedColumnWidth(30),
              10: pw.FixedColumnWidth(48),
            }
          : const {
              0: pw.FixedColumnWidth(58),
              1: pw.FlexColumnWidth(2.3),
              2: pw.FixedColumnWidth(46),
              3: pw.FlexColumnWidth(1.5),
              4: pw.FixedColumnWidth(54),
              5: pw.FixedColumnWidth(54),
              6: pw.FixedColumnWidth(54),
              7: pw.FixedColumnWidth(34),
              8: pw.FixedColumnWidth(34),
              9: pw.FixedColumnWidth(36),
              10: pw.FixedColumnWidth(56),
            },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
          children: headers
              .map(
                (h) => pw.Padding(
                  padding: _tightPadding,
                  child: pw.Text(
                    h,
                    textAlign: pw.TextAlign.center,
                    style: headerStyle,
                  ),
                ),
              )
              .toList(),
        ),
        ...List.generate(items.length, (idx) {
          final item = items[idx];
          final wo = item.workOrder;
          final isOdd = idx.isOdd;

          return pw.TableRow(
            decoration: isOdd
                ? const pw.BoxDecoration(color: PdfReportStyle.zebraBg)
                : null,
            verticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: [
              _textCell(
                PdfReportStyle.clean(wo.displayCorrelative),
                fontSize: fontSize,
                bold: true,
                align: pw.TextAlign.center,
              ),
              _textCell(
                PdfReportStyle.clean('${wo.assetId} · ${wo.assetName}'),
                fontSize: fontSize,
                align: pw.TextAlign.left,
              ),
              pw.Padding(
                padding: _tightPadding,
                child: pw.Center(
                  child: PdfReportStyle.buildStatusChip(
                    item.isProcessEquipment ? 'Proceso' : 'General',
                    item.isProcessEquipment
                        ? PdfReportStyle.accentRed
                        : PdfReportStyle.slate,
                    fontSize: isPortrait ? 5.6 : 6.0,
                  ),
                ),
              ),
              _textCell(
                wo.esPersonalExterno
                    ? 'Externo (Contratista)'
                    : PdfReportStyle.clean(wo.assignedTo, fallback: 'Interno'),
                fontSize: fontSize,
                align: pw.TextAlign.center,
              ),
              _textCell(
                _fmtShortDate(item.createdAt),
                fontSize: fontSize,
                align: pw.TextAlign.center,
              ),
              _textCell(
                _fmtShortDate(item.startedAt),
                fontSize: fontSize,
                align: pw.TextAlign.center,
              ),
              _textCell(
                _fmtShortDate(item.closedAt),
                fontSize: fontSize,
                align: pw.TextAlign.center,
              ),
              _textCell(
                item.estimatedHours != null
                    ? item.estimatedHours!.toStringAsFixed(1)
                    : '-',
                fontSize: fontSize,
                align: pw.TextAlign.center,
              ),
              _textCell(
                item.realHours != null
                    ? item.realHours!.toStringAsFixed(2)
                    : '-',
                fontSize: fontSize,
                align: pw.TextAlign.center,
              ),
              _textCell(
                '${item.pausedMinutes} m',
                fontSize: fontSize,
                align: pw.TextAlign.center,
              ),
              pw.Padding(
                padding: _tightPadding,
                child: pw.Center(
                  child: PdfReportStyle.buildStatusChip(
                    wo.statusLabel,
                    _workOrderStatusColor(wo.status),
                    fontSize: isPortrait ? 5.5 : 6.0,
                  ),
                ),
              ),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _textCell(
    String text, {
    required double fontSize,
    bool bold = false,
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: _tightPadding,
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static PdfColor _workOrderStatusColor(WorkOrderStatus status) {
    switch (status) {
      case WorkOrderStatus.completed:
        return PdfReportStyle.emerald;
      case WorkOrderStatus.inProgress:
        return PdfReportStyle.primaryBlue;
      case WorkOrderStatus.paused:
      case WorkOrderStatus.rescheduled:
      case WorkOrderStatus.reviewPending:
        return PdfReportStyle.amber;
      case WorkOrderStatus.pending:
        return PdfReportStyle.slate;
      case WorkOrderStatus.cancelled:
      case WorkOrderStatus.unfulfilled:
        return PdfReportStyle.accentRed;
    }
  }

  static pw.TextStyle _tableHeaderStyle(bool isPortrait) => pw.TextStyle(
        fontSize: isPortrait ? 6.8 : 7.3,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      );

  static pw.Widget _inlineStat(String label, String value) {
    return pw.Column(
      children: [
        pw.Text(
          PdfReportStyle.clean(label),
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          PdfReportStyle.clean(value),
          style: pw.TextStyle(
            fontSize: 8.8,
            fontWeight: pw.FontWeight.bold,
            color: PdfReportStyle.darkBlue,
          ),
        ),
      ],
    );
  }

  static pw.Widget _emptyNote(String msg) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Text(
        PdfReportStyle.clean(msg),
        style: pw.TextStyle(
          fontSize: 8,
          fontStyle: pw.FontStyle.italic,
          color: PdfColors.grey600,
        ),
      ),
    );
  }

  static pw.Widget _truncatedNote(int shown, int total) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 3),
      child: pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Mostrando $shown de $total registros',
          style: pw.TextStyle(
            fontSize: 7,
            fontStyle: pw.FontStyle.italic,
            color: PdfColors.grey600,
          ),
        ),
      ),
    );
  }

  static String _fmtShortDate(DateTime? d) {
    if (d == null) return '-';
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year.toString().substring(2)} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

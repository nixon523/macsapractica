import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../app/di/get_it.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/session_manager.dart';
import '../../../../core/reports/pdf_report_style.dart';
import '../../domain/entities/asset.dart';

class _PeriodKpiMetrics {
  const _PeriodKpiMetrics({
    required this.uptime,
    required this.downtime,
    required this.availabilityPct,
    required this.inactiveCount,
  });

  final Duration uptime;
  final Duration downtime;
  final double availabilityPct;
  final int inactiveCount;
}

/// Generador de Ficha Técnica y Hoja de Vida Individual en PDF
class AssetSinglePdfBuilder {
  static Future<Uint8List> buildPdf({
    required Asset asset,
    PdfPageFormat pageFormat = PdfPageFormat.letter,
    String? areaName,
    List<Asset> subComponents = const [],
    DateTime? startDate,
    DateTime? endDate,
    String issuedByName = 'Administrador de Sistema',
    Uint8List? logoBytes,
  }) async {
    logoBytes = await PdfReportStyle.loadLogoBytes(overrideBytes: logoBytes);

    final pdf = pw.Document();
    final nowStr = PdfReportStyle.formatDateTime(DateTime.now());
    final isPortrait = pageFormat.width < pageFormat.height;

    // Imagen técnica si existe (con token JWT y timeout de 8s)
    pw.MemoryImage? assetImage;
    if (asset.imageData != null && asset.imageData!.trim().isNotEmpty) {
      final imgStr = asset.imageData!.trim();
      if (imgStr.startsWith('http://') ||
          imgStr.startsWith('https://') ||
          imgStr.startsWith('/image') ||
          imgStr.startsWith('image/')) {
        try {
          final apiClient = getIt<ApiClient>();
          final fullUrl = apiClient.resolveImageUrl(imgStr);
          final token = SessionManager.instance.token;
          final headers = (token != null && token.isNotEmpty)
              ? <String, String>{'Authorization': 'Bearer $token'}
              : const <String, String>{};
          final res = await http
              .get(Uri.parse(fullUrl), headers: headers)
              .timeout(const Duration(seconds: 8));
          if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
            assetImage = pw.MemoryImage(res.bodyBytes);
          }
        } catch (_) {
          assetImage = null;
        }
      } else {
        try {
          var base64Str = imgStr;
          if (base64Str.contains(',')) {
            base64Str = base64Str.split(',').last;
          }
          final bytes = base64Decode(base64Str);
          assetImage = pw.MemoryImage(bytes);
        } catch (_) {
          assetImage = null;
        }
      }
    }

    // Filtrar historial según rango de fechas si se especifica
    final filteredHistory = asset.statusHistory.where((p) {
      if (startDate != null) {
        final periodEnd = p.endedAt ?? DateTime.now();
        if (periodEnd.isBefore(startDate)) return false;
      }
      if (endDate != null && p.startedAt.isAfter(endDate)) return false;
      return true;
    }).toList();

    final periodLabel = _buildPeriodLabel(startDate, endDate);
    final kpis = _computeKpis(asset, startDate, endDate);

    final bannerFilters = <({String label, String value})>[
      (label: 'Área', value: areaName ?? asset.areaId),
      (label: 'Estado', value: _formatStatus(asset.status)),
      (
        label: 'Tipo',
        value: asset.esEquipoProceso ? 'Equipo de Proceso' : 'Estándar'
      ),
      if (periodLabel != null) (label: 'Periodo', value: periodLabel),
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
          registryCode: 'REG.GMC-MTN-ACT-01',
        ),
        build: (pw.Context context) {
          return [
            PdfReportStyle.buildTitleBanner(
              title: 'FICHA TÉCNICA DE ACTIVO: ${asset.id}',
              subtitle: asset.name,
              filters: bannerFilters,
            ),
            pw.SizedBox(height: 10),

            // 1. Resumen y Datos Generales
            PdfReportStyle.buildSectionBar('1. DATOS GENERALES DEL ACTIVO'),
            pw.SizedBox(height: 6),
            _buildGeneralInfo(asset, areaName, assetImage),
            pw.SizedBox(height: 12),

            // 2. Especificaciones y Atributos Dinámicos
            if (asset.dynamicAttributes.isNotEmpty) ...[
              PdfReportStyle.buildSectionBar('2. ESPECIFICACIONES TÉCNICAS'),
              pw.SizedBox(height: 6),
              _buildDynamicAttributesTable(asset.dynamicAttributes),
              pw.SizedBox(height: 12),
            ],

            // 3. Indicadores de Desempeño y Disponibilidad
            PdfReportStyle.buildSectionBar(
              '3. INDICADORES DE DISPONIBILIDAD Y OPERABILIDAD',
              rightNote: periodLabel,
            ),
            pw.SizedBox(height: 6),
            if (periodLabel != null) ...[
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: PdfReportStyle.buildFilterBadge(
                  'Periodo evaluado',
                  periodLabel,
                ),
              ),
              pw.SizedBox(height: 6),
            ],
            _buildKpisSection(kpis),
            pw.SizedBox(height: 12),

            // 4. Componentes y Sub-equipos
            if (subComponents.isNotEmpty) ...[
              PdfReportStyle.buildSectionBar(
                '4. SUB-EQUIPOS Y PARTES DEPENDIENTES',
                rightNote: '${subComponents.length} elementos',
              ),
              pw.SizedBox(height: 6),
              _buildSubComponentsTable(subComponents),
              pw.SizedBox(height: 12),
            ],

            // 5. Historial de Estados y Paradas
            PdfReportStyle.buildSectionBar(
              '5. BITÁCORA DE ESTADOS',
              rightNote: filteredHistory.isEmpty
                  ? null
                  : '${filteredHistory.length} registros',
            ),
            pw.SizedBox(height: 6),
            _buildStatusHistoryTable(filteredHistory),
            pw.SizedBox(height: 18),

            // 6. Firmas de Validación (height: 34 libre sobre cada línea)
            PdfReportStyle.buildSignatureBlock(
              signatures: const [
                ('Jefe de Área / Solicitante', 'Firma y Sello'),
                ('Responsable de Mantenimiento', 'Firma y Sello'),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static String? _buildPeriodLabel(DateTime? startDate, DateTime? endDate) {
    if (startDate == null && endDate == null) return null;
    if (startDate != null && endDate != null) {
      return '${_formatShortDay(startDate)} - ${_formatShortDay(endDate)}';
    }
    if (startDate != null) return 'Desde ${_formatShortDay(startDate)}';
    return 'Hasta ${_formatShortDay(endDate!)}';
  }

  static _PeriodKpiMetrics _computeKpis(
    Asset asset,
    DateTime? startDate,
    DateTime? endDate,
  ) {
    if (startDate != null && endDate != null) {
      var up = Duration.zero;
      var down = Duration.zero;
      var inactiveCount = 0;
      final now = DateTime.now();

      for (final p in asset.statusHistory) {
        final pEnd = p.endedAt ?? now;
        if (pEnd.isBefore(startDate) || p.startedAt.isAfter(endDate)) continue;
        final effStart =
            p.startedAt.isBefore(startDate) ? startDate : p.startedAt;
        final effEnd = pEnd.isAfter(endDate) ? endDate : pEnd;
        if (!effEnd.isAfter(effStart)) continue;
        final dur = effEnd.difference(effStart);
        if (p.status == AssetStatus.active) {
          up += dur;
        } else if (p.status == AssetStatus.inactive) {
          down += dur;
          inactiveCount++;
        }
      }

      if (up == Duration.zero &&
          down == Duration.zero &&
          asset.status == AssetStatus.active) {
        final created = asset.createdAt;
        final effStart =
            (created != null && created.isAfter(startDate)) ? created : startDate;
        final effEnd = endDate.isAfter(now) ? now : endDate;
        if (effEnd.isAfter(effStart)) {
          up = effEnd.difference(effStart);
        }
      }

      final totalSec = up.inSeconds + down.inSeconds;
      final avail = totalSec > 0
          ? ((up.inSeconds / totalSec) * 100.0).clamp(0.0, 100.0)
          : (asset.status == AssetStatus.active ? 100.0 : 0.0);

      return _PeriodKpiMetrics(
        uptime: up,
        downtime: down,
        availabilityPct: avail,
        inactiveCount: inactiveCount,
      );
    }

    return _PeriodKpiMetrics(
      uptime: asset.totalUptime,
      downtime: asset.totalDowntime,
      availabilityPct: asset.availabilityPercentage,
      inactiveCount: asset.inactiveCount,
    );
  }

  static pw.Widget _buildGeneralInfo(
    Asset asset,
    String? areaName,
    pw.MemoryImage? image,
  ) {
    final rows = <(String, String)>[
      ('Código de Activo', PdfReportStyle.clean(asset.id)),
      ('Nombre del Activo', PdfReportStyle.clean(asset.name)),
      ('Nivel Jerárquico', _formatLevel(asset.level)),
      ('Estado Operativo', _formatStatus(asset.status)),
      ('Área', PdfReportStyle.clean(areaName ?? asset.areaId)),
      (
        'Código Padre',
        PdfReportStyle.clean(
          asset.parentAssetId,
          fallback: 'Activo Raíz (Nivel 1)',
        )
      ),
      ('Marca', PdfReportStyle.clean(asset.brand, fallback: 'N/A')),
      ('Modelo', PdfReportStyle.clean(asset.model, fallback: 'N/A')),
      ('Número de Serie', PdfReportStyle.clean(asset.serial, fallback: 'N/A')),
      (
        'Tipo de Activo',
        asset.esEquipoProceso ? 'Equipo de Proceso (Crítico)' : 'Equipo Estándar'
      ),
      (
        'Fecha de Alta',
        asset.createdAt != null ? _formatShortDay(asset.createdAt!) : 'N/A'
      ),
      (
        'Disponibilidad Histórica',
        '${asset.availabilityPercentage.toStringAsFixed(1)} %'
      ),
      if (asset.observations != null && asset.observations!.trim().isNotEmpty)
        ('Observaciones', PdfReportStyle.clean(asset.observations)),
    ];

    final infoTable = pw.Table(
      border: pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.5),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.25),
        1: pw.FlexColumnWidth(2.35),
      },
      children: List.generate(rows.length, (i) {
        final (label, val) = rows[i];
        return pw.TableRow(
          decoration: i.isOdd
              ? const pw.BoxDecoration(color: PdfReportStyle.zebraBg)
              : null,
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.Container(
              color: PdfReportStyle.lightBlueBg,
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
              child: pw.Text(
                label,
                style: pw.TextStyle(
                  fontSize: 8.0,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfReportStyle.darkBlue,
                ),
              ),
            ),
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
              child: pw.Text(
                val,
                style: const pw.TextStyle(fontSize: 8.0),
              ),
            ),
          ],
        );
      }),
    );

    if (image == null) {
      return infoTable;
    }

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(flex: 3, child: infoTable),
        pw.SizedBox(width: 10),
        pw.Container(
          width: 135,
          height: 135,
          padding: const pw.EdgeInsets.all(4),
          decoration: pw.BoxDecoration(
            color: PdfColors.white,
            border:
                pw.Border.all(color: PdfReportStyle.borderColor, width: 0.6),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Image(image, fit: pw.BoxFit.contain),
        ),
      ],
    );
  }

  static pw.Widget _buildDynamicAttributesTable(Map<String, dynamic> attrs) {
    final entries = attrs.entries.toList();
    return pw.Table(
      border: pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.5),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.6),
        1: pw.FlexColumnWidth(2.8),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
          children: [
            _headerCell('Parámetro / Atributo'),
            _headerCell('Valor / Especificación'),
          ],
        ),
        ...List.generate(entries.length, (i) {
          final e = entries[i];
          return pw.TableRow(
            decoration: i.isOdd
                ? const pw.BoxDecoration(color: PdfReportStyle.zebraBg)
                : null,
            children: [
              _cell(_formatKey(e.key), bold: true),
              _cell(PdfReportStyle.clean(e.value?.toString(), fallback: 'N/A')),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _buildKpisSection(_PeriodKpiMetrics kpis) {
    final upDays = (kpis.uptime.inHours / 24).toStringAsFixed(1);
    final downHours = (kpis.downtime.inMinutes / 60).toStringAsFixed(1);
    final dispPct = kpis.availabilityPct.toStringAsFixed(1);

    return pw.SizedBox(
      height: 48,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          PdfReportStyle.buildKpiCard(
            'Tiempo Operativo',
            '$upDays días',
            PdfReportStyle.primaryBlue,
          ),
          pw.SizedBox(width: 6),
          PdfReportStyle.buildKpiCard(
            'Fuera de Servicio',
            '$downHours hrs',
            PdfReportStyle.accentRed,
          ),
          pw.SizedBox(width: 6),
          PdfReportStyle.buildKpiCard(
            'Disponibilidad',
            '$dispPct %',
            PdfReportStyle.emerald,
          ),
          pw.SizedBox(width: 6),
          PdfReportStyle.buildKpiCard(
            'Paradas Totales',
            '${kpis.inactiveCount} eventos',
            PdfReportStyle.amber,
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildSubComponentsTable(List<Asset> subComponents) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.5),
      columnWidths: const {
        0: pw.FlexColumnWidth(2.0),
        1: pw.FlexColumnWidth(3.0),
        2: pw.FlexColumnWidth(1.3),
        3: pw.FlexColumnWidth(1.6),
        4: pw.FixedColumnWidth(58),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
          children: [
            _headerCell('Código'),
            _headerCell('Componente / Sub-equipo'),
            _headerCell('Nivel'),
            _headerCell('Marca / Modelo'),
            _headerCell('Estado', align: pw.TextAlign.center),
          ],
        ),
        ...List.generate(subComponents.length, (i) {
          final c = subComponents[i];
          final brandModel = '${c.brand ?? ''} ${c.model ?? ''}'.trim();
          return pw.TableRow(
            decoration: i.isOdd
                ? const pw.BoxDecoration(color: PdfReportStyle.zebraBg)
                : null,
            verticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: [
              _cell(PdfReportStyle.clean(c.id), bold: true),
              _cell(PdfReportStyle.clean(c.name)),
              _cell(_formatLevel(c.level)),
              _cell(PdfReportStyle.clean(brandModel)),
              pw.Padding(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                child: pw.Center(
                  child: PdfReportStyle.buildStatusChip(
                    _formatStatus(c.status),
                    _statusColor(c.status),
                    fontSize: 6.2,
                  ),
                ),
              ),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _buildStatusHistoryTable(List<AssetStatusPeriod> history) {
    if (history.isEmpty) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: PdfReportStyle.lightBlueBg,
          border: pw.Border.all(color: PdfReportStyle.borderColor, width: 0.5),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Center(
          child: pw.Text(
            'No se registran cambios de estado en el periodo seleccionado (Activo continuo).',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ),
      );
    }

    return pw.Table(
      border: pw.TableBorder.all(color: PdfReportStyle.borderColor, width: 0.5),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.8),
        1: pw.FlexColumnWidth(1.8),
        2: pw.FlexColumnWidth(1.2),
        3: pw.FixedColumnWidth(58),
        4: pw.FlexColumnWidth(2.8),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: PdfReportStyle.primaryBlue),
          children: [
            _headerCell('Fecha Inicio'),
            _headerCell('Fecha Fin'),
            _headerCell('Duración'),
            _headerCell('Estado', align: pw.TextAlign.center),
            _headerCell('Motivo / Observación'),
          ],
        ),
        ...List.generate(history.length, (i) {
          final p = history[i];
          final startStr = _formatDate(p.startedAt);
          final endStr = p.endedAt != null ? _formatDate(p.endedAt!) : 'Actual';
          final durStr = _formatDuration(p.duration);
          return pw.TableRow(
            decoration: i.isOdd
                ? const pw.BoxDecoration(color: PdfReportStyle.zebraBg)
                : null,
            verticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: [
              _cell(startStr),
              _cell(endStr),
              _cell(durStr),
              pw.Padding(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                child: pw.Center(
                  child: PdfReportStyle.buildStatusChip(
                    _formatStatus(p.status),
                    _statusColor(p.status),
                    fontSize: 6.2,
                  ),
                ),
              ),
              _cell(PdfReportStyle.clean(p.reason, fallback: 'Sin observación')),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _headerCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      child: pw.Text(
        PdfReportStyle.clean(text),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 7.5,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget _cell(String text, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 7.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: PdfColors.black,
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

  static String _formatShortDay(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

  static String _formatDate(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  static String _formatDuration(Duration d) {
    if (d.inDays > 0) return '${d.inDays}d ${d.inHours % 24}h';
    if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
    return '${d.inMinutes} min';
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

  static String _formatKey(String key) =>
      PdfReportStyle.clean(key.replaceAll('_', ' ').toUpperCase());
}

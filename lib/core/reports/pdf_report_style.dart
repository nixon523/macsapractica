import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../utils/text_sanitizer.dart';

/// Sistema visual institucional compartido para los reportes PDF de Grupo Macsa,
/// alineado con el formato oficial de Órdenes de Trabajo (`WorkOrderReportPdfBuilder`).
class PdfReportStyle {
  PdfReportStyle._();

  static const PdfColor primaryBlue = PdfColor(0.012, 0.255, 0.651); // #0341A6
  static const PdfColor darkBlue = PdfColor(0.0, 0.15, 0.45); // #002673
  static const PdfColor accentRed = PdfColor(0.600, 0.106, 0.106); // #991B1B
  static const PdfColor lightBlueBg = PdfColor(0.95, 0.97, 1.0); // #F2F6FC
  static const PdfColor zebraBg = PdfColor(0.97, 0.985, 1.0); // #F7FBFF
  static const PdfColor borderColor = PdfColor(0.80, 0.84, 0.90); // #CCD6E6
  static const PdfColor emerald = PdfColor(0.086, 0.396, 0.204); // #166534
  static const PdfColor amber = PdfColor(0.573, 0.251, 0.055); // #92400E
  static const PdfColor purple = PdfColor(0.118, 0.227, 0.541); // #1E3A8A
  static const PdfColor slate = PdfColor(0.278, 0.333, 0.412); // #475569

  /// Carga el logotipo oficial de Grupo Macsa si no fue inyectado.
  static Future<Uint8List?> loadLogoBytes({Uint8List? overrideBytes}) async {
    if (overrideBytes != null && overrideBytes.isNotEmpty) {
      return overrideBytes;
    }
    try {
      final byteData = await rootBundle.load('assets/images/macsa_logo.png');
      return byteData.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Formatea fecha y hora en estilo legible `YYYY-MM-DD HH:mm`.
  static String formatDateTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }

  /// Limpia texto dinámico para evitar caracteres rotos en Helvetica.
  static String clean(String? raw, {String fallback = '-'}) {
    final s = TextSanitizer.cleanDescription(raw);
    return s.isEmpty ? fallback : s;
  }

  /// Márgenes consistentes según orientación (idénticos al reporte de OTs).
  static pw.EdgeInsets pageMargin(bool isPortrait) {
    return isPortrait
        ? const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 16)
        : const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20);
  }

  /// Cabecera institucional repetible con logo/fallback 'M', paginación y emisión.
  static pw.Widget buildHeader({
    required pw.Context context,
    required Uint8List? logoBytes,
    required String issuedAtLabel,
    String systemSubtitle =
        'Sistema de Gestión de Mantenimiento Preventivo y Correctivo',
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Expanded(
              child: pw.Row(
                children: [
                  if (logoBytes != null && logoBytes.isNotEmpty)
                    pw.Container(
                      width: 42,
                      height: 42,
                      child: pw.Image(
                        pw.MemoryImage(logoBytes),
                        fit: pw.BoxFit.contain,
                      ),
                    )
                  else
                    pw.Container(
                      width: 38,
                      height: 38,
                      decoration: pw.BoxDecoration(
                        color: primaryBlue,
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      alignment: pw.Alignment.center,
                      child: pw.Text(
                        'M',
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  pw.SizedBox(width: 10),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'GRUPO MACSA',
                          style: pw.TextStyle(
                            fontSize: 14,
                            fontWeight: pw.FontWeight.bold,
                            color: darkBlue,
                            letterSpacing: 0.5,
                          ),
                        ),
                        pw.Text(
                          clean(systemSubtitle),
                          style: const pw.TextStyle(
                            fontSize: 8.5,
                            color: PdfColors.grey700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'Página ${context.pageNumber} de ${context.pagesCount}',
                  style: const pw.TextStyle(
                    fontSize: 8.5,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.Text(
                  'Emisión: $issuedAtLabel',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Divider(color: primaryBlue, thickness: 1.5),
        pw.SizedBox(height: 6),
      ],
    );
  }

  /// Pie institucional con emisor y código oficial de registro.
  static pw.Widget buildFooter({
    required String issuedByName,
    required String registryCode,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Divider(color: borderColor, thickness: 0.8),
        pw.SizedBox(height: 4),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Expanded(
              child: pw.Text(
                'Documento emitido por: ${clean(issuedByName)} | Grupo Macsa División Industrial',
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: PdfColors.grey600,
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Text(
              registryCode,
              style: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: primaryBlue,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Banner azul claro con título del reporte y píldoras de filtros en `pw.Wrap`.
  static pw.Widget buildTitleBanner({
    required String title,
    String? subtitle,
    List<({String label, String value})> filters = const [],
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: pw.BoxDecoration(
        color: lightBlueBg,
        borderRadius: pw.BorderRadius.circular(4),
        border: pw.Border.all(color: borderColor, width: 0.6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            clean(title).toUpperCase(),
            style: pw.TextStyle(
              fontSize: 12.5,
              fontWeight: pw.FontWeight.bold,
              color: darkBlue,
            ),
          ),
          if (subtitle != null && subtitle.trim().isNotEmpty) ...[
            pw.SizedBox(height: 2),
            pw.Text(
              clean(subtitle),
              style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
            ),
          ],
          if (filters.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Wrap(
              spacing: 6,
              runSpacing: 4,
              children: filters
                  .where((f) => f.value.trim().isNotEmpty)
                  .map((f) => buildFilterBadge(f.label, f.value))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  /// Píldora blanca de filtro activo.
  static pw.Widget buildFilterBadge(String label, String value) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(3),
        border: pw.Border.all(color: borderColor, width: 0.6),
      ),
      child: pw.RichText(
        text: pw.TextSpan(
          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey800),
          children: [
            pw.TextSpan(
              text: '${clean(label)}: ',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: darkBlue),
            ),
            pw.TextSpan(text: clean(value)),
          ],
        ),
      ),
    );
  }

  /// Tarjeta KPI blanca con borde fino y valor resaltado.
  static pw.Widget buildKpiCard(
    String label,
    String value,
    PdfColor accentColor, {
    String? detail,
    double? valueFontSize,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: pw.BorderRadius.circular(4),
          border: pw.Border.all(color: borderColor, width: 0.8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              clean(label),
              style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
              maxLines: 2,
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              clean(value),
              style: pw.TextStyle(
                fontSize: valueFontSize ?? 12,
                fontWeight: pw.FontWeight.bold,
                color: accentColor,
              ),
            ),
            if (detail != null && detail.trim().isNotEmpty) ...[
              pw.SizedBox(height: 2),
              pw.Text(
                clean(detail),
                style: const pw.TextStyle(
                  fontSize: 6.8,
                  color: PdfColors.grey600,
                ),
                maxLines: 2,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Barra de sección estilo OT (`#0341A6` sólido o acento lateral).
  static pw.Widget buildSectionBar(String title, {String? rightNote}) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pw.BoxDecoration(
        color: primaryBlue,
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Text(
              clean(title).toUpperCase(),
              style: pw.TextStyle(
                color: PdfColors.white,
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 0.4,
              ),
            ),
          ),
          if (rightNote != null && rightNote.trim().isNotEmpty)
            pw.Text(
              clean(rightNote),
              style: const pw.TextStyle(color: PdfColors.white, fontSize: 7.5),
            ),
        ],
      ),
    );
  }

  /// Indicador sobrio de estado/criticidad sin bloques de fondo saturados:
  /// punto discreto + tipografía semántica oscura limpia.
  static pw.Widget buildStatusChip(
    String text,
    PdfColor color, {
    double fontSize = 6.5,
  }) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.center,
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Container(
          width: 3.8,
          height: 3.8,
          decoration: pw.BoxDecoration(
            color: color,
            shape: pw.BoxShape.circle,
          ),
        ),
        pw.SizedBox(width: 3),
        pw.Flexible(
          child: pw.Text(
            clean(text),
            maxLines: 1,
            style: pw.TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  /// Bloque estándar de 3 firmas institucionales al pie del reporte.
  static pw.Widget buildSignatureBlock({
    List<(String, String)> signatures = const [
      ('Elaborado por', 'Mantenimiento / Supervisión'),
      ('Revisado por', 'Jefatura de Mantenimiento'),
      ('Validado por', 'Gerencia / Dirección'),
    ],
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 10),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
        children: signatures
            .map(
              (sig) => pw.Column(
                children: [
                  pw.Container(
                    width: 145,
                    height: 34,
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                        bottom: pw.BorderSide(color: PdfColors.grey700, width: 0.8),
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    clean(sig.$1),
                    style: pw.TextStyle(
                      fontSize: 8,
                      fontWeight: pw.FontWeight.bold,
                      color: darkBlue,
                    ),
                  ),
                  pw.Text(
                    clean(sig.$2),
                    style: const pw.TextStyle(
                      fontSize: 7,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
              ),
            )
            .toList(),
      ),
    );
  }
}

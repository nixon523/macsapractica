import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/widgets/app_feedback.dart';
import '../../domain/entities/operation_report.dart';
import '../viewmodels/operation_report_viewmodel.dart';

/// Formulario para registrar/actualizar el reporte de operación de un día.
class OperationReportFormView extends StatefulWidget {
  const OperationReportFormView({
    super.key,
    required this.codigoActivo,
    required this.nombreActivo,
    required this.areaId,
    required this.fecha,
    this.existing,
  });

  final String codigoActivo;
  final String nombreActivo;
  final String areaId;
  final DateTime fecha;
  final OperationReport? existing;

  @override
  State<OperationReportFormView> createState() => _OperationReportFormViewState();
}

class _OperationReportFormViewState extends State<OperationReportFormView> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _jornada;
  late final TextEditingController _operacion;
  late final TextEditingController _paroFalla;
  late final TextEditingController _paroMP;
  late final TextEditingController _paroMC;
  late final TextEditingController _paroPlan;
  late final TextEditingController _paroExt;
  late final TextEditingController _obs;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _jornada   = TextEditingController(text: _fmt(e?.horasTotalesJornada ?? 24.0));
    _operacion = TextEditingController(text: _fmt(e?.horasOperacion       ?? 0.0));
    _paroFalla = TextEditingController(text: _fmt(e?.horasParoFalla       ?? 0.0));
    _paroMP    = TextEditingController(text: _fmt(e?.horasParoMantPrev    ?? 0.0));
    _paroMC    = TextEditingController(text: _fmt(e?.horasParoMantCorr    ?? 0.0));
    _paroPlan  = TextEditingController(text: _fmt(e?.horasParoPlanificado ?? 0.0));
    _paroExt   = TextEditingController(text: _fmt(e?.horasParoExterno     ?? 0.0));
    _obs       = TextEditingController(text: e?.observaciones ?? '');
  }

  String _fmt(double v) => v == v.toInt() ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  void dispose() {
    for (final c in [_jornada, _operacion, _paroFalla, _paroMP, _paroMC, _paroPlan, _paroExt, _obs]) {
      c.dispose();
    }
    super.dispose();
  }

  double _parse(String v) => double.tryParse(v) ?? 0.0;

  double get _totalParos =>
      _parse(_paroFalla.text) + _parse(_paroMP.text) + _parse(_paroMC.text) +
      _parse(_paroPlan.text) + _parse(_paroExt.text);

  double get _totalUsado => _parse(_operacion.text) + _totalParos;
  double get _jornada_   => _parse(_jornada.text);

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    final vm = context.read<OperationReportViewModel>();

    final ok = await vm.guardarDia(
      codigoActivo:        widget.codigoActivo,
      fecha:               widget.fecha,
      horasTotalesJornada: _jornada_,
      horasOperacion:      _parse(_operacion.text),
      horasParoFalla:      _parse(_paroFalla.text),
      horasParoMantPrev:   _parse(_paroMP.text),
      horasParoMantCorr:   _parse(_paroMC.text),
      horasParoPlanificado:_parse(_paroPlan.text),
      horasParoExterno:    _parse(_paroExt.text),
      observaciones:       _obs.text.trim().isEmpty ? null : _obs.text.trim(),
    );

    if (!mounted) return;
    if (ok) {
      AppFeedback.showSuccess(context, 'Reporte guardado correctamente.');
      Navigator.of(context).pop();
    } else {
      AppFeedback.showError(
        context,
        vm.saveError ?? 'Error al guardar el reporte.',
      );
    }
  }

  void _llenarJornadaCompleta() {
    setState(() {
      _jornada.text   = '24';
      _operacion.text = '24';
      _paroFalla.text = '0';
      _paroMP.text    = '0';
      _paroMC.text    = '0';
      _paroPlan.text  = '0';
      _paroExt.text   = '0';
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm        = context.watch<OperationReportViewModel>();
    final theme     = Theme.of(context);
    final colors    = theme.colorScheme;
    final appColors = context.appColors;

    final isEdit  = widget.existing?.tieneReporte == true;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final dispPct = _jornada_ > 0
        ? (_parse(_operacion.text) / _jornada_ * 100).clamp(0.0, 100.0)
        : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Editar Reporte' : 'Nuevo Reporte'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 12 : 16,
              vertical: isMobile ? 14 : 20,
            ),
            child: Card(
              color: colors.surface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.allMd,
                side: BorderSide(color: appColors.neutralBorder),
              ),
              child: Padding(
                padding: EdgeInsets.all(isMobile ? 16 : 24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Encabezado: nombre del activo + fecha
                      Text(
                        widget.nombreActivo,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatFecha(widget.fecha),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Botón para rellenar día normal
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          side: BorderSide(color: appColors.neutralBorder),
                          shape: const RoundedRectangleBorder(
                            borderRadius: AppRadius.allMd,
                          ),
                        ),
                        onPressed: _llenarJornadaCompleta,
                        child: const Text(
                          'Rellenar día normal (24 h operativas)',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Indicador de disponibilidad en tiempo real
                      _DispIndicator(pct: dispPct, colors: colors, theme: theme),
                      const SizedBox(height: 20),

                      // Jornada y Operación — 2 columnas (apiladas en < 360px)
                      _buildFieldPair(
                        _HoraField(
                          label: 'Horas jornada',
                          controller: _jornada,
                          onChanged: (_) => setState(() {}),
                          validator: (v) {
                            final h = double.tryParse(v ?? '');
                            if (h == null || h <= 0 || h > 24) return '0.1 a 24 h';
                            return null;
                          },
                        ),
                        _HoraField(
                          label: 'Horas de operación',
                          controller: _operacion,
                          onChanged: (_) => setState(() {}),
                          validator: (v) {
                            final h = double.tryParse(v ?? '');
                            if (h == null || h < 0) return 'No válido';
                            if (_totalUsado > _jornada_) return 'Excede jornada';
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Sección Paros
                      Text(
                        'Desglose de Paros (horas)',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.onSurface.withValues(alpha: 0.6),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Fila 1
                      _buildFieldPair(
                        _HoraField(
                          label: 'Por falla / avería',
                          controller: _paroFalla,
                          onChanged: (_) => setState(() {}),
                        ),
                        _HoraField(
                          label: 'Mant. preventivo',
                          controller: _paroMP,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Fila 2
                      _buildFieldPair(
                        _HoraField(
                          label: 'Mant. correctivo',
                          controller: _paroMC,
                          onChanged: (_) => setState(() {}),
                        ),
                        _HoraField(
                          label: 'Paro planificado',
                          controller: _paroPlan,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Fila 3 — causa externa (ancho completo)
                      _HoraField(
                        label: 'Causa externa',
                        controller: _paroExt,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 16),

                      // Resumen de horas
                      _HoursSummary(
                        jornada: _jornada_,
                        operacion: _parse(_operacion.text),
                        totalParos: _totalParos,
                        colors: colors,
                        theme: theme,
                      ),
                      const SizedBox(height: 16),

                      // Observaciones
                      TextFormField(
                        controller: _obs,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Observaciones (opcional)',
                          border: OutlineInputBorder(borderRadius: AppRadius.allMd),
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Botón guardar
                      SizedBox(
                        height: 46,
                        child: FilledButton.icon(
                          onPressed: vm.saving ? null : _guardar,
                          icon: vm.saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.save_rounded),
                          label: Text(isEdit ? 'Actualizar reporte' : 'Guardar reporte'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFieldPair(Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360) {
          return Column(
            children: [
              first,
              const SizedBox(height: 10),
              second,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  static String _formatFecha(DateTime d) {
    const dias  = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
    const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    return '${dias[d.weekday - 1]}, ${d.day} ${meses[d.month - 1]} ${d.year}';
  }
}

// ---------------------------------------------------------------------------
// Widgets auxiliares
// ---------------------------------------------------------------------------

class _DispIndicator extends StatelessWidget {
  const _DispIndicator({
    required this.pct,
    required this.colors,
    required this.theme,
  });
  final double pct;
  final ColorScheme colors;
  final ThemeData theme;

  Color _resolveColor(AppColors appColors) {
    if (pct >= 85) return colors.primary;
    if (pct >= 60) return appColors.warning;
    return appColors.danger;
  }

  @override
  Widget build(BuildContext context) {
    final indicatorColor = _resolveColor(context.appColors);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Disponibilidad del día',
                style: theme.textTheme.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${pct.toStringAsFixed(1)}%',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: indicatorColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: pct / 100,
          backgroundColor: indicatorColor.withValues(alpha: 0.12),
          valueColor: AlwaysStoppedAnimation<Color>(indicatorColor),
          minHeight: 8,
          borderRadius: AppRadius.allSm,
        ),
      ],
    );
  }
}

class _HoraField extends StatelessWidget {
  const _HoraField({
    required this.label,
    required this.controller,
    this.onChanged,
    this.validator,
  });
  final String label;
  final TextEditingController controller;
  final void Function(String)? onChanged;
  final String? Function(String?)? validator;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
      onChanged: onChanged,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        suffixText: 'h',
        border: const OutlineInputBorder(borderRadius: AppRadius.allMd),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }
}

class _HoursSummary extends StatelessWidget {
  const _HoursSummary({
    required this.jornada,
    required this.operacion,
    required this.totalParos,
    required this.colors,
    required this.theme,
  });
  final double jornada;
  final double operacion;
  final double totalParos;
  final ColorScheme colors;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;
    final usado     = operacion + totalParos;
    final restante  = (jornada - usado).clamp(0.0, 24.0);
    final excede    = usado > jornada;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: appColors.neutralSurface,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: appColors.neutralBorder),
      ),
      child: Column(
        children: [
          _SummaryRow(
            label: 'Jornada total',
            value: '${jornada.toStringAsFixed(1)} h',
            theme: theme,
            colors: colors,
          ),
          _SummaryRow(
            label: 'Horas registradas',
            value: '${usado.toStringAsFixed(1)} h',
            theme: theme,
            colors: colors,
            valueColor: excede ? appColors.danger : null,
          ),
          _SummaryRow(
            label: 'Sin contabilizar',
            value: '${restante.toStringAsFixed(1)} h',
            theme: theme,
            colors: colors,
            valueColor: restante > 0 ? appColors.warning : colors.primary,
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    required this.theme,
    required this.colors,
    this.valueColor,
  });
  final String label;
  final String value;
  final ThemeData theme;
  final ColorScheme colors;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

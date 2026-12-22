import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Encabezado de la barra superior:
/// - En Dashboard (`sectionTitle == null`): saludo por franja horaria + primer nombre
///   y primer apellido, ícono de sol/luna y reloj con fecha en tiempo real.
/// - En cualquier otro apartado (`sectionTitle != null`): título del apartado a la
///   izquierda conservando siempre visibles la hora, fecha y sol/luna.
class WelcomeClockHeader extends StatefulWidget {
  const WelcomeClockHeader({
    super.key,
    required this.fullName,
    this.sectionTitle,
    this.nowProvider = DateTime.now,
  });

  /// Nombre completo (o usuario) del cual se extrae «primer nombre + primer apellido».
  final String fullName;

  /// Título del módulo activo cuando el usuario navega fuera del Dashboard.
  final String? sectionTitle;

  /// Fuente de hora inyectable (para pruebas).
  final DateTime Function() nowProvider;

  /// «Nixon Manuel Mendez Galo» → «Nixon Mendez».
  /// 4+ palabras: nombre + 1.er apellido (3.ª palabra); 2–3 palabras: 1.ª y 2.ª.
  static String shortName(String raw) {
    final words = raw.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final list = words.toList();
    if (list.length <= 1) return list.isEmpty ? '' : list.first;
    if (list.length >= 4) return '${list[0]} ${list[2]}';
    return '${list[0]} ${list[1]}';
  }

  static bool isDaytime(DateTime t) => t.hour >= 6 && t.hour < 18;

  static String greeting(DateTime t) {
    if (t.hour >= 5 && t.hour < 12) return 'Buenos días';
    if (t.hour >= 12 && t.hour < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  static String formatTime(DateTime t) {
    final h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final mm = t.minute.toString().padLeft(2, '0');
    final ss = t.second.toString().padLeft(2, '0');
    final suffix = t.hour < 12 ? 'a. m.' : 'p. m.';
    return '$h12:$mm:$ss $suffix';
  }

  static const _weekdays = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];
  static const _months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  static const _shortMonths = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];

  static String formatDate(DateTime t) =>
      '${_weekdays[t.weekday - 1]}, ${t.day} de ${_months[t.month - 1]} de ${t.year}';

  static String formatShortDate(DateTime t) =>
      '${t.day} ${_shortMonths[t.month - 1]} ${t.year}';

  @override
  State<WelcomeClockHeader> createState() => _WelcomeClockHeaderState();
}

class _WelcomeClockHeaderState extends State<WelcomeClockHeader> {
  Timer? _timer;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = widget.nowProvider();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = widget.nowProvider());
    });
  }

  @override
  void didUpdateWidget(covariant WelcomeClockHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    _now = widget.nowProvider();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final day = WelcomeClockHeader.isDaytime(_now);
    final isDashboard =
        widget.sectionTitle == null || widget.sectionTitle!.trim().isEmpty;
    final name = WelcomeClockHeader.shortName(widget.fullName);
    final greeting = name.isEmpty
        ? WelcomeClockHeader.greeting(_now)
        : '${WelcomeClockHeader.greeting(_now)}, $name';
    final primaryTitle = isDashboard ? greeting : widget.sectionTitle!.trim();
    final time = WelcomeClockHeader.formatTime(_now);
    final date = WelcomeClockHeader.formatDate(_now);
    final shortDate = WelcomeClockHeader.formatShortDate(_now);

    final isDark = theme.brightness == Brightness.dark;
    final sunColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    final iconColor = day ? sunColor : theme.colorScheme.primary;

    final icon = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: day ? 0.14 : 0.08),
        shape: BoxShape.circle,
        border: Border.all(
          color: day
              ? sunColor.withValues(alpha: 0.35)
              : appColors.neutralBorder,
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: Icon(
          day ? Icons.wb_sunny_rounded : Icons.nightlight_round,
          key: ValueKey(day ? 'welcome_sun' : 'welcome_moon'),
          size: 20,
          color: iconColor,
        ),
      ),
    );

    final titleWidget = Text(
      primaryTitle,
      key: ValueKey(isDashboard ? 'welcome_greeting' : 'welcome_section_title'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 560;
        final subStyle = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        );

        if (wide) {
          final clockColumn = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                time,
                key: const ValueKey('welcome_time'),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                date,
                key: const ValueKey('welcome_date'),
                style: subStyle,
                maxLines: 1,
              ),
            ],
          );

          return Row(
            children: [
              if (isDashboard) ...[
                icon,
                const SizedBox(width: 12),
              ],
              Expanded(child: titleWidget),
              const SizedBox(width: 12),
              if (!isDashboard) ...[
                icon,
                const SizedBox(width: 10),
              ],
              clockColumn,
            ],
          );
        }

        return Row(
          children: [
            icon,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: const TextStyle(fontSize: 15),
                    child: titleWidget,
                  ),
                  Text(
                    '$time · $shortDate',
                    key: const ValueKey('welcome_time'),
                    style: subStyle?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:provider/provider.dart';

import '../../../assets/presentation/views/widgets/asset_image_widget.dart';
import '../../../auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import '../../domain/entities/breakdown_report.dart';
import '../viewmodels/my_reports_viewmodel.dart';
import 'report_breakdown_view.dart';

enum _MyReportTab { all, open, returned, inWorkOrder, resolved, rejected }

/// Vista ejecutiva, ultra-limpia y responsive de "Mis Reportes de Avería".
/// Diseñada bajo principios de diseño minimalista industrial (SaaS moderno)
/// para que los supervisores u operadores consulten con claridad el estado
/// de sus incidencias en Web y Android.
class MyReportsView extends StatefulWidget {
  const MyReportsView({super.key});

  @override
  State<MyReportsView> createState() => _MyReportsViewState();
}

class _MyReportsViewState extends State<MyReportsView> {
  _MyReportTab _tab = _MyReportTab.all;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  DateTime? _startDate;
  DateTime? _endDate;
  String _selectedPreset = 'mes';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _startDate = DateTime(now.year, now.month, 1, 0, 0, 0);
    _endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);

    _searchCtrl.addListener(() {
      setState(() {
        _searchQuery = _searchCtrl.text.trim().toLowerCase();
      });
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadData();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _loadData() {
    final user = context.read<AuthViewModel>().currentUser;
    if (user != null) {
      context.read<MyReportsViewModel>().load(user.userId);
    }
  }

  void _applyPreset(String preset) {
    final now = DateTime.now();
    setState(() {
      _selectedPreset = preset;
      switch (preset) {
        case 'hoy':
          _startDate = DateTime(now.year, now.month, now.day, 0, 0, 0);
          _endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
          break;
        case 'ayer':
          final yesterday = now.subtract(const Duration(days: 1));
          _startDate = DateTime(yesterday.year, yesterday.month, yesterday.day, 0, 0, 0);
          _endDate = DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 59, 59);
          break;
        case '7dias':
          final sevenDaysAgo = now.subtract(const Duration(days: 6));
          _startDate = DateTime(sevenDaysAgo.year, sevenDaysAgo.month, sevenDaysAgo.day, 0, 0, 0);
          _endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
          break;
        case 'mes':
          _startDate = DateTime(now.year, now.month, 1, 0, 0, 0);
          _endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
          break;
        case 'todo':
          _startDate = null;
          _endDate = null;
          break;
      }
    });
  }

  Future<void> _selectDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(
              start: DateTime(now.year, now.month, 1),
              end: DateTime(now.year, now.month, now.day),
            ),
      helpText: 'Filtrar por Rango de Fechas',
      cancelText: 'Cancelar',
      confirmText: 'Aplicar',
    );
    if (picked != null) {
      setState(() {
        _selectedPreset = 'personalizado';
        _startDate = DateTime(picked.start.year, picked.start.month, picked.start.day, 0, 0, 0);
        _endDate = DateTime(picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
      });
    }
  }

  List<BreakdownReport> _filterReports(List<BreakdownReport> list) {
    var filtered = list;

    // 1. Filtro de Fechas
    if (_startDate != null || _endDate != null) {
      filtered = filtered.where((r) {
        final d = r.reportedAt;
        if (d == null) return false;
        if (_startDate != null && d.isBefore(_startDate!)) return false;
        if (_endDate != null && d.isAfter(_endDate!)) return false;
        return true;
      }).toList();
    }

    // 2. Filtro de Pestaña / Estado
    filtered = switch (_tab) {
      _MyReportTab.all => filtered,
      _MyReportTab.open => filtered.where((r) => r.status == BreakdownReportStatus.reported).toList(),
      _MyReportTab.returned => filtered.where((r) => r.status == BreakdownReportStatus.returned).toList(),
      _MyReportTab.inWorkOrder => filtered.where((r) => r.status == BreakdownReportStatus.inWorkOrder).toList(),
      _MyReportTab.resolved => filtered.where((r) => r.status == BreakdownReportStatus.resolved).toList(),
      _MyReportTab.rejected => filtered.where((r) => r.status == BreakdownReportStatus.rejected).toList(),
    };

    // 3. Filtro de Búsqueda
    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where((r) {
        final assetId = r.assetId.toLowerCase();
        final assetName = r.assetName.toLowerCase();
        final areaId = r.areaId.toLowerCase();
        final desc = r.description.toLowerCase();
        final ot = (r.workOrderId ?? '').toLowerCase();
        final reason = (r.rejectionReason ?? '').toLowerCase();

        return assetId.contains(_searchQuery) ||
            assetName.contains(_searchQuery) ||
            areaId.contains(_searchQuery) ||
            desc.contains(_searchQuery) ||
            ot.contains(_searchQuery) ||
            reason.contains(_searchQuery);
      }).toList();
    }

    return filtered;
  }

  String _getPresetLabel() {
    switch (_selectedPreset) {
      case 'hoy':
        return 'Hoy';
      case 'ayer':
        return 'Ayer';
      case '7dias':
        return 'Últimos 7 días';
      case 'mes':
        return 'Este mes';
      case 'todo':
        return 'Histórico completo';
      case 'personalizado':
        if (_startDate != null && _endDate != null) {
          return '${_startDate!.day}/${_startDate!.month} — ${_endDate!.day}/${_endDate!.month}/${_endDate!.year}';
        }
        return 'Personalizado';
      default:
        return 'Filtrar fecha';
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MyReportsViewModel>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final allReports = vm.reports;
    final filteredReports = _filterReports(allReports);

    // Contadores basados en el rango de fecha seleccionado
    final dateFilteredReports = (_startDate != null || _endDate != null)
        ? allReports.where((r) {
            final d = r.reportedAt;
            if (d == null) return false;
            if (_startDate != null && d.isBefore(_startDate!)) return false;
            if (_endDate != null && d.isAfter(_endDate!)) return false;
            return true;
          }).toList()
        : allReports;

    final openCount = dateFilteredReports.where((r) => r.status == BreakdownReportStatus.reported).length;
    final returnedCount = dateFilteredReports.where((r) => r.status == BreakdownReportStatus.returned).length;
    final inOtCount = dateFilteredReports.where((r) => r.status == BreakdownReportStatus.inWorkOrder).length;
    final resolvedCount = dateFilteredReports.where((r) => r.status == BreakdownReportStatus.resolved).length;
    final rejectedCount = dateFilteredReports.where((r) => r.status == BreakdownReportStatus.rejected).length;

    final bgMain = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Scaffold(
      backgroundColor: bgMain,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 680;

          return Column(
            children: [
              // Encabezado Limpio con Buscador y Selector de Fecha
              _buildCleanHeader(
                isMobile: isMobile,
                isDark: isDark,
                borderColor: borderColor,
                totalCount: dateFilteredReports.length,
                openCount: openCount,
                returnedCount: returnedCount,
                inOtCount: inOtCount,
                resolvedCount: resolvedCount,
                rejectedCount: rejectedCount,
              ),

              // Lista de Mis Reportes con diseño despejado
              Expanded(
                child: switch (vm.viewState) {
                  MyReportsViewState.initial ||
                  MyReportsViewState.loading =>
                    Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  MyReportsViewState.error => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline, size: 40, color: Color(0xFFDC2626)),
                            const SizedBox(height: 12),
                            Text(
                              'Error al cargar tus reportes: ${vm.errorMessage}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton.icon(
                              onPressed: _loadData,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  MyReportsViewState.success => filteredReports.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0055A5).withValues(alpha: 0.06),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.assignment_turned_in_outlined,
                                    size: 28,
                                    color: Color(0xFF0055A5),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  _searchQuery.isNotEmpty
                                      ? 'Sin resultados para "$_searchQuery"'
                                      : allReports.isEmpty
                                          ? 'Aún no has reportado averías en el sistema.'
                                          : 'No hay reportes que coincidan con los filtros.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _searchQuery.isNotEmpty
                                      ? 'Intenta con otro término o limpia la barra de búsqueda.'
                                      : 'Prueba cambiando el rango de fechas o el filtro de estado.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                  ),
                                ),
                                if (_selectedPreset != 'todo' || _tab != _MyReportTab.all || _searchQuery.isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF0055A5),
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _searchCtrl.clear();
                                        _tab = _MyReportTab.all;
                                        _applyPreset('todo');
                                      });
                                    },
                                    icon: const Icon(Icons.clear_all_rounded, size: 16),
                                    label: const Text('Limpiar todos los filtros', style: TextStyle(fontSize: 12.5)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: () async => _loadData(),
                          child: ListView.builder(
                            padding: EdgeInsets.symmetric(
                              horizontal: isMobile ? 14 : 24,
                              vertical: 14,
                            ),
                            itemCount: filteredReports.length,
                            itemBuilder: (context, index) {
                              final report = filteredReports[index];
                              return _CleanMyReportCard(
                                report: report,
                                isDark: isDark,
                                borderColor: borderColor,
                                isMobile: isMobile,
                                onEditReturned: report.status == BreakdownReportStatus.returned
                                    ? () async {
                                        final updated = await Navigator.of(context).push<bool>(
                                          MaterialPageRoute(
                                            builder: (_) => ReportBreakdownView(
                                              editingReport: report,
                                            ),
                                          ),
                                        );
                                        if (updated == true && mounted) {
                                          _loadData();
                                        }
                                      }
                                    : null,
                              );
                            },
                          ),
                        ),
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// Encabezado Ultra-Limpio con Buscador y Pestañas
  Widget _buildCleanHeader({
    required bool isMobile,
    required bool isDark,
    required Color borderColor,
    required int totalCount,
    required int openCount,
    required int returnedCount,
    required int inOtCount,
    required int resolvedCount,
    required int rejectedCount,
  }) {
    final headerBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: headerBg,
        border: Border(bottom: BorderSide(color: borderColor, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Fila 1: Buscador integrado + Botón de Fechas Compacto
          Padding(
            padding: EdgeInsets.fromLTRB(
              isMobile ? 14 : 24,
              14,
              isMobile ? 14 : 24,
              10,
            ),
            child: isMobile
                ? Column(
                    children: [
                      _buildSearchField(isDark, borderColor),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _buildDateMenuButton(isDark, borderColor)),
                          const SizedBox(width: 8),
                          IconButton.outlined(
                            icon: const Icon(Icons.refresh, size: 20),
                            tooltip: 'Actualizar mis reportes',
                            onPressed: _loadData,
                          ),
                        ],
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: _buildSearchField(isDark, borderColor)),
                      const SizedBox(width: 12),
                      _buildDateMenuButton(isDark, borderColor),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        icon: const Icon(Icons.refresh, size: 20),
                        tooltip: 'Actualizar mis reportes',
                        onPressed: _loadData,
                      ),
                    ],
                  ),
          ),

          // Fila 2: Pestañas de Estado Estilo Clean Underline
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 20),
            child: Row(
              children: [
                _buildCleanTab(
                  tab: _MyReportTab.all,
                  label: 'Todos',
                  count: totalCount,
                  isDark: isDark,
                ),
                _buildCleanTab(
                  tab: _MyReportTab.open,
                  label: 'En Revisión',
                  count: openCount,
                  isDark: isDark,
                ),
                _buildCleanTab(
                  tab: _MyReportTab.returned,
                  label: 'Devueltos',
                  count: returnedCount,
                  isDark: isDark,
                ),
                _buildCleanTab(
                  tab: _MyReportTab.inWorkOrder,
                  label: 'En OT',
                  count: inOtCount,
                  isDark: isDark,
                ),
                _buildCleanTab(
                  tab: _MyReportTab.resolved,
                  label: 'Resueltos',
                  count: resolvedCount,
                  isDark: isDark,
                ),
                _buildCleanTab(
                  tab: _MyReportTab.rejected,
                  label: 'Rechazados',
                  count: rejectedCount,
                  isDark: isDark,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(bool isDark, Color borderColor) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: 0.9),
      ),
      child: TextField(
        controller: _searchCtrl,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          hintText: 'Buscar por equipo, código (ej. A003), motivo...',
          hintStyle: TextStyle(
            fontSize: 12.5,
            color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
          ),
          prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF94A3B8)),
          suffixIcon: _searchCtrl.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 16),
                  onPressed: () => _searchCtrl.clear(),
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      ),
    );
  }

  Widget _buildDateMenuButton(bool isDark, Color borderColor) {
    return PopupMenuButton<String>(
      onSelected: (val) {
        if (val == 'personalizado') {
          _selectDateRange();
        } else {
          _applyPreset(val);
        }
      },
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      itemBuilder: (ctx) => [
        _buildPopupItem('hoy', 'Hoy', Icons.today_outlined),
        _buildPopupItem('ayer', 'Ayer', Icons.history_toggle_off_outlined),
        _buildPopupItem('7dias', 'Últimos 7 días', Icons.calendar_view_week_outlined),
        _buildPopupItem('mes', 'Este mes', Icons.calendar_month_outlined),
        _buildPopupItem('todo', 'Histórico completo', Icons.all_inclusive_rounded),
        const PopupMenuDivider(),
        _buildPopupItem('personalizado', 'Seleccionar rango personalizado...', Icons.date_range_outlined),
      ],
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor, width: 0.9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.calendar_today_outlined, size: 15, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _getPresetLabel(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: context.appColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: context.appColors.textMuted),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _buildPopupItem(String value, String text, IconData icon) {
    final isSelected = _selectedPreset == value;
    final primary = Theme.of(context).colorScheme.primary;
    final muted = context.appColors.textMuted;

    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 16, color: isSelected ? primary : muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? primary : null,
              ),
            ),
          ),
          if (isSelected)
            Icon(Icons.check_rounded, size: 16, color: primary),
        ],
      ),
    );
  }

  Widget _buildCleanTab({
    required _MyReportTab tab,
    required String label,
    required int count,
    required bool isDark,
  }) {
    final isSelected = _tab == tab;

    return InkWell(
      onTap: () => setState(() => _tab = tab),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isSelected ? const Color(0xFF0055A5) : Colors.transparent,
              width: 2.2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected
                    ? (isDark ? Colors.white : const Color(0xFF0F172A))
                    : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF0055A5).withValues(alpha: 0.1)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isSelected
                      ? const Color(0xFF0055A5)
                      : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta Limpia y Formal para "Mis Reportes de Avería"
class _CleanMyReportCard extends StatelessWidget {
  const _CleanMyReportCard({
    required this.report,
    required this.isDark,
    required this.borderColor,
    required this.isMobile,
    this.onEditReturned,
  });

  final BreakdownReport report;
  final bool isDark;
  final Color borderColor;
  final bool isMobile;
  final VoidCallback? onEditReturned;

  String _formatTimestamp(DateTime? dt) {
    if (dt == null) return '—';
    final now = DateTime.now();
    final dayStr = '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
    final timeStr = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    final diff = now.difference(dt);
    if (diff.inMinutes < 1) {
      return 'Hace un momento';
    } else if (diff.inMinutes < 60) {
      return 'Hace ${diff.inMinutes} min';
    } else if (diff.inHours < 24 && dt.day == now.day) {
      return 'Hoy a las $timeStr';
    } else if (diff.inDays == 1 || (diff.inHours < 48 && dt.day == now.subtract(const Duration(days: 1)).day)) {
      return 'Ayer a las $timeStr';
    }
    return '$dayStr $timeStr';
  }

  void _showImageDialog(BuildContext context, String imageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              clipBehavior: Clip.none,
              minScale: 0.5,
              maxScale: 4.0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  color: Colors.black87,
                  constraints: const BoxConstraints(maxWidth: 800, maxHeight: 600),
                  child: AssetImageWidget(
                    imageData: imageUrl,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;
    final (sevColor, sevText) = switch (report.severity) {
      BreakdownSeverity.low => (appColors.textSecondary, 'Baja'),
      BreakdownSeverity.medium => (appColors.warning, 'Media'),
      BreakdownSeverity.high => (appColors.danger, 'Alta / Urgente'),
    };

    final (statusText, statusColor, statusBg) = switch (report.status) {
      BreakdownReportStatus.reported => (
          'En Revisión',
          appColors.warning,
          appColors.warningContainer,
        ),
      BreakdownReportStatus.returned => (
          'Por Corregir',
          appColors.info,
          appColors.infoContainer,
        ),
      BreakdownReportStatus.inWorkOrder => (
          report.workOrderId != null ? 'OT Asignada: ${report.workOrderId}' : 'En Orden de Trabajo',
          primary,
          appColors.infoContainer,
        ),
      BreakdownReportStatus.resolved => (
          'Resuelta',
          appColors.success,
          appColors.successContainer,
        ),
      BreakdownReportStatus.rejected => (
          'Rechazada',
          appColors.textMuted,
          appColors.neutralSurface,
        ),
    };

    final cardBg = appColors.surfaceCard;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
                    // Fila 1: Código, Nombre de Equipo, Criticidad y Estado
                    if (isMobile) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0055A5).withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              report.assetId,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w600,
                                fontSize: 11.5,
                                color: Color(0xFF0055A5),
                              ),
                            ),
                          ),
                          Text(
                            report.assetName,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            '· Área: ${report.areaId}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6.5,
                                height: 6.5,
                                decoration: BoxDecoration(
                                  color: sevColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4.5),
                              Text(
                                sevText,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: sevColor,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: isDark ? statusColor.withValues(alpha: 0.15) : statusBg,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              statusText,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0055A5).withValues(alpha: 0.07),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    report.assetId,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11.5,
                                      color: Color(0xFF0055A5),
                                    ),
                                  ),
                                ),
                                Text(
                                  report.assetName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                                  ),
                                ),
                                Text(
                                  '· Área: ${report.areaId}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),

                          Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6.5,
                                    height: 6.5,
                                    decoration: BoxDecoration(
                                      color: sevColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4.5),
                                  Text(
                                    sevText,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: sevColor,
                                    ),
                                  ),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: isDark ? statusColor.withValues(alpha: 0.15) : statusBg,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  statusText,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: statusColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    const SizedBox(height: 8),

                    // Fila 2: Descripción limpia y directa
                    Text(
                      report.description,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
                      ),
                    ),

                    // Motivo de devolución + botón de edición (solo cuando mantenimiento lo devolvió)
                    if (report.status == BreakdownReportStatus.returned) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: appColors.infoContainer,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: appColors.info.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (report.returnReason != null &&
                                report.returnReason!.isNotEmpty)
                              Text(
                                'Observación de mantenimiento: ${report.returnReason}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: appColors.textPrimary,
                                ),
                              ),
                            if (onEditReturned != null) ...[
                              const SizedBox(height: 8),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: onEditReturned,
                                icon: const Icon(Icons.edit_outlined, size: 15),
                                label: const Text(
                                  'Editar y reenviar',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    // Motivo de rechazo si aplica
                    if (report.status == BreakdownReportStatus.rejected &&
                        report.rejectionReason != null &&
                        report.rejectionReason!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Motivo de rechazo: ${report.rejectionReason}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ],

                    // Fotografía de evidencia si fue adjuntada
                    if (report.imageData != null && report.imageData!.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: () => _showImageDialog(context, report.imageData!),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: borderColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: SizedBox(
                                  width: 42,
                                  height: 42,
                                  child: AssetImageWidget(
                                    imageData: report.imageData,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.photo_camera_outlined, size: 14, color: primary),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            'Fotografía de Avería',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Toca para inspeccionar en pantalla completa',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 10.5, color: appColors.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(Icons.zoom_in, size: 16, color: primary),
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),

                    // Fila 3: Metadatos (Fecha de captura y enlace a OT)
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.access_time,
                                size: 13,
                                color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  _formatTimestamp(report.reportedAt),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (report.workOrderId != null && report.workOrderId!.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: appColors.infoContainer,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.assignment_outlined, size: 12, color: primary),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'OT: ${report.workOrderId}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
  }
}

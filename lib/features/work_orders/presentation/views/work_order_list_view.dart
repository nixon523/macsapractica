import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/widgets/app_badge.dart';
import '../../../auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import '../../domain/entities/work_order.dart';
import '../reports/work_order_report_filter_dialog.dart';
import '../viewmodels/work_order_list_viewmodel.dart';
import 'work_order_create_view.dart';
import 'work_order_detail_view.dart';

enum _WorkOrderFilter { all, pending, inProgress, reviewPending, completed, cancelled }

enum _WorkOrderTypeFilter { all, preventive, corrective }

/// Vista ejecutiva y formal de Órdenes de Trabajo del Grupo Macsa.
/// Integra filtros cronológicos con menú desplegable, pestañas con subrayado limpio,
/// búsqueda en tiempo real y tarjetas de diseño despejado y responsive.
class WorkOrderListView extends StatefulWidget {
  const WorkOrderListView({super.key, this.assetId});

  final String? assetId;

  @override
  State<WorkOrderListView> createState() => _WorkOrderListViewState();
}

class _WorkOrderListViewState extends State<WorkOrderListView> {
  _WorkOrderFilter _filter = _WorkOrderFilter.all;
  _WorkOrderTypeFilter _typeFilter = _WorkOrderTypeFilter.all;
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

  Future<void> _loadData() async {
    final vm = context.read<WorkOrderListViewModel>();
    final status = switch (_filter) {
      _WorkOrderFilter.all => null,
      _WorkOrderFilter.pending => WorkOrderStatus.pending,
      _WorkOrderFilter.inProgress => WorkOrderStatus.inProgress,
      _WorkOrderFilter.reviewPending => WorkOrderStatus.reviewPending,
      _WorkOrderFilter.completed => WorkOrderStatus.completed,
      _WorkOrderFilter.cancelled => WorkOrderStatus.cancelled,
    };

    if (widget.assetId != null && widget.assetId!.isNotEmpty) {
      await vm.loadForAsset(widget.assetId!);
    } else {
      await vm.loadAll(
        status: status,
        startDate: _startDate,
        endDate: _endDate,
      );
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
    _loadData();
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

  Future<void> _selectDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(
              start: DateTime(now.year, now.month, now.day),
              end: DateTime(now.year, now.month, now.day),
            ),
      helpText: 'Seleccionar Rango de Fechas (Desde - Hasta)',
      cancelText: 'Cancelar',
      confirmText: 'Aplicar Filtro',
    );

    if (picked != null) {
      setState(() {
        _selectedPreset = 'personalizado';
        _startDate = DateTime(picked.start.year, picked.start.month, picked.start.day, 0, 0, 0);
        _endDate = DateTime(picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
      });
      _loadData();
    }
  }

  void _onFilterSelected(_WorkOrderFilter filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    _loadData();
  }

  Future<void> _openDetail(WorkOrder order) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WorkOrderDetailView(order: order),
      ),
    );
    if (mounted) {
      _loadData();
    }
  }

  Future<void> _createOrder() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const WorkOrderCreateView()),
    );
    if (created == true && mounted) {
      _loadData();
    }
  }

  List<WorkOrder> _filterOrders(List<WorkOrder> orders) {
    var result = orders;

    if (_typeFilter == _WorkOrderTypeFilter.preventive) {
      result = result.where((order) => order.isPreventive).toList();
    } else if (_typeFilter == _WorkOrderTypeFilter.corrective) {
      result = result.where((order) => order.isCorrective).toList();
    }

    if (_searchQuery.isEmpty) return result;

    return result.where((order) {
      final id = order.id.toLowerCase();
      final assetName = order.assetName.toLowerCase();
      final assetId = order.assetId.toLowerCase();
      final desc = order.description.toLowerCase();
      final assigned = (order.assignedTo ?? '').toLowerCase();

      return id.contains(_searchQuery) ||
          assetName.contains(_searchQuery) ||
          assetId.contains(_searchQuery) ||
          desc.contains(_searchQuery) ||
          assigned.contains(_searchQuery);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel>();
    final canCreate = authVm.hasPermission('work_order.create');
    final canPrint = authVm.hasPermission('work_order.print');
    final vm = context.watch<WorkOrderListViewModel>();
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final filteredOrders = _filterOrders(vm.workOrders);
    final isAssetDetail = widget.assetId != null && widget.assetId!.isNotEmpty;

    final bgMain = theme.scaffoldBackgroundColor;
    final borderColor = appColors.neutralBorder;

    final bodyContent = LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;

        return Column(
          children: [
            if (!isAssetDetail)
              _buildCleanHeader(
                isMobile: isMobile,
                borderColor: borderColor,
                canCreate: canCreate,
                canPrint: canPrint,
                isLoading: vm.isLoading,
                currentCount: filteredOrders.length,
              ),
            Expanded(
              child: _buildBody(
                vm,
                filteredOrders,
                borderColor,
                isMobile,
                canCreate: canCreate,
                isAssetDetail: isAssetDetail,
              ),
            ),
          ],
        );
      },
    );

    if (isAssetDetail) {
      return Scaffold(
        backgroundColor: bgMain,
        appBar: AppBar(
          title: Text(
            'Órdenes de Trabajo: ${widget.assetId}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (canPrint)
              IconButton(
                icon: const Icon(Icons.picture_as_pdf_outlined),
                tooltip: 'Exportar Reporte Personalizado',
                onPressed: () => WorkOrderReportFilterDialog.show(
                  context,
                  initialOrders: vm.workOrders,
                ),
              ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Actualizar',
              onPressed: _loadData,
            ),
          ],
        ),
        body: bodyContent,
      );
    }

    return Scaffold(
      backgroundColor: bgMain,
      body: bodyContent,
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: _createOrder,
              backgroundColor: const Color(0xFF0055A5),
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'Nueva OT',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            )
          : null,
    );
  }

  /// Encabezado moderno, despejado y consistente
  Widget _buildCleanHeader({
    required bool isMobile,
    required Color borderColor,
    required bool canCreate,
    required bool canPrint,
    required bool isLoading,
    required int currentCount,
  }) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final primary = theme.colorScheme.primary;
    final headerBg = appColors.surfaceCard;

    return Container(
      decoration: BoxDecoration(
        color: headerBg,
        border: Border(bottom: BorderSide(color: borderColor, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Fila 1: Buscador integrado + Menú de Fechas + Botón Nueva OT (Desktop)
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
                      Row(
                        children: [
                          Expanded(child: _buildSearchField(borderColor)),
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                            tooltip: 'Actualizar órdenes',
                            onPressed: isLoading ? null : _loadData,
                          ),
                          if (canPrint) ...[
                            const SizedBox(width: 4),
                            IconButton.filledTonal(
                              icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                              tooltip: 'Exportar Reporte',
                              onPressed: () => WorkOrderReportFilterDialog.show(
                                context,
                                initialOrders: context.read<WorkOrderListViewModel>().workOrders,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _buildDateMenuButton(borderColor)),
                          const SizedBox(width: 8),
                          Expanded(child: _buildTypeMenuButton(borderColor)),
                        ],
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: _buildSearchField(borderColor)),
                      const SizedBox(width: 10),
                      _buildDateMenuButton(borderColor),
                      const SizedBox(width: 8),
                      _buildTypeMenuButton(borderColor),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        style: IconButton.styleFrom(
                          foregroundColor: primary,
                          side: BorderSide(color: borderColor),
                          minimumSize: const Size(40, 40),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        tooltip: 'Actualizar órdenes',
                        onPressed: isLoading ? null : _loadData,
                        icon: const Icon(Icons.refresh_rounded, size: 19),
                      ),
                      if (canPrint) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primary,
                            side: BorderSide(color: primary),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => WorkOrderReportFilterDialog.show(
                            context,
                            initialOrders: context.read<WorkOrderListViewModel>().workOrders,
                          ),
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                          label: const Text(
                            'Exportar Reporte',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      if (canCreate) ...[
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0055A5),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: _createOrder,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text(
                            'Nueva OT',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),

          // Fila 2: Pestañas de Estado con subrayado limpio (Clean Underline)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 20),
            child: Row(
              children: [
                _buildCleanTab(
                  filter: _WorkOrderFilter.all,
                  label: 'Todas',
                ),
                _buildCleanTab(
                  filter: _WorkOrderFilter.pending,
                  label: 'Pendientes',
                ),
                _buildCleanTab(
                  filter: _WorkOrderFilter.inProgress,
                  label: 'En Progreso',
                ),
                _buildCleanTab(
                  filter: _WorkOrderFilter.reviewPending,
                  label: 'Por Validar',
                ),
                _buildCleanTab(
                  filter: _WorkOrderFilter.completed,
                  label: 'Completadas',
                ),
                _buildCleanTab(
                  filter: _WorkOrderFilter.cancelled,
                  label: 'Canceladas',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Campo de búsqueda despejado
  Widget _buildSearchField(Color borderColor) {
    final appColors = context.appColors;

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: appColors.neutralSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: 0.9),
      ),
      child: TextField(
        controller: _searchCtrl,
        style: TextStyle(fontSize: 13, color: appColors.textPrimary),
        decoration: InputDecoration(
          hintText: 'Buscar por OT, equipo, técnico o descripción…',
          hintStyle: TextStyle(
            fontSize: 12.5,
            color: appColors.textMuted,
          ),
          prefixIcon: Icon(Icons.search_rounded, size: 18, color: appColors.textMuted),
          suffixIcon: _searchCtrl.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 16),
                  onPressed: () => _searchCtrl.clear(),
                )
              : null,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      ),
    );
  }

  /// Menú desplegable compacto para seleccionar el periodo de tiempo
  Widget _buildDateMenuButton(Color borderColor) {
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;

    return PopupMenuButton<String>(
      onSelected: (val) {
        if (val == 'personalizado') {
          _selectDateRange();
        } else {
          _applyPreset(val);
        }
      },
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      color: appColors.surfaceCard,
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
          color: appColors.neutralSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor, width: 0.9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.calendar_today_outlined, size: 15, color: primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _getPresetLabel(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: appColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: appColors.textMuted),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _buildPopupItem(String value, String text, IconData icon) {
    final isSelected = _selectedPreset == value;
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;

    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 16, color: isSelected ? primary : appColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? primary : appColors.textPrimary,
              ),
            ),
          ),
          if (isSelected)
            Icon(Icons.check_rounded, size: 16, color: primary),
        ],
      ),
    );
  }

  /// Menú desplegable para filtrar por Tipo de Orden de Trabajo (Preventiva vs Correctiva)
  Widget _buildTypeMenuButton(Color borderColor) {
    final isFiltered = _typeFilter != _WorkOrderTypeFilter.all;
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;

    return PopupMenuButton<_WorkOrderTypeFilter>(
      initialValue: _typeFilter,
      onSelected: (val) {
        if (_typeFilter == val) return;
        setState(() => _typeFilter = val);
      },
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      color: appColors.surfaceCard,
      itemBuilder: (ctx) => [
        _buildTypePopupItem(
          _WorkOrderTypeFilter.all,
          'Todos los tipos',
          Icons.layers_outlined,
          primary,
        ),
        _buildTypePopupItem(
          _WorkOrderTypeFilter.preventive,
          'Preventivas (PM)',
          Icons.event_note_outlined,
          primary,
        ),
        _buildTypePopupItem(
          _WorkOrderTypeFilter.corrective,
          'Correctivas (Averías)',
          Icons.report_problem_outlined,
          appColors.warning,
        ),
      ],
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isFiltered ? appColors.infoContainer : appColors.neutralSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isFiltered ? primary : borderColor,
            width: isFiltered ? 1.2 : 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              switch (_typeFilter) {
                _WorkOrderTypeFilter.all => Icons.filter_alt_outlined,
                _WorkOrderTypeFilter.preventive => Icons.event_note_outlined,
                _WorkOrderTypeFilter.corrective => Icons.report_problem_outlined,
              },
              size: 15,
              color: switch (_typeFilter) {
                _WorkOrderTypeFilter.all => primary,
                _WorkOrderTypeFilter.preventive => primary,
                _WorkOrderTypeFilter.corrective => appColors.warning,
              },
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                switch (_typeFilter) {
                  _WorkOrderTypeFilter.all => 'Tipo de OT',
                  _WorkOrderTypeFilter.preventive => 'Preventivas',
                  _WorkOrderTypeFilter.corrective => 'Correctivas',
                },
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: isFiltered ? primary : appColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: appColors.textMuted),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<_WorkOrderTypeFilter> _buildTypePopupItem(
    _WorkOrderTypeFilter value,
    String text,
    IconData icon,
    Color activeColor,
  ) {
    final isSelected = _typeFilter == value;
    final appColors = context.appColors;

    return PopupMenuItem<_WorkOrderTypeFilter>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 16, color: isSelected ? activeColor : appColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? activeColor : appColors.textPrimary,
              ),
            ),
          ),
          if (isSelected)
            Icon(Icons.check_rounded, size: 16, color: activeColor),
        ],
      ),
    );
  }

  /// Pestaña con barra inferior activa (Modern Underline Tab)
  Widget _buildCleanTab({
    required _WorkOrderFilter filter,
    required String label,
  }) {
    final isSelected = _filter == filter;
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;

    return InkWell(
      onTap: () => _onFilterSelected(filter),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isSelected ? primary : Colors.transparent,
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
                color: isSelected ? appColors.textPrimary : appColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    WorkOrderListViewModel vm,
    List<WorkOrder> orders,
    Color borderColor,
    bool isMobile, {
    required bool canCreate,
    required bool isAssetDetail,
  }) {
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;

    if (vm.isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2.5, color: primary),
            const SizedBox(height: 14),
            Text(
              'Cargando órdenes de trabajo…',
              style: TextStyle(fontSize: 13, color: appColors.textMuted),
            ),
          ],
        ),
      );
    }

    if (vm.errorMessage.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 44, color: appColors.danger),
              const SizedBox(height: 12),
              Text(
                'Error al consultar órdenes',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  color: appColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                vm.errorMessage,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: appColors.textMuted),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadData,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: appColors.infoContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.assignment_outlined,
                  size: 28,
                  color: primary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _searchQuery.isNotEmpty
                    ? 'Sin resultados para "$_searchQuery"'
                    : (_typeFilter != _WorkOrderTypeFilter.all
                        ? 'No hay órdenes ${_typeFilter == _WorkOrderTypeFilter.preventive ? "preventivas" : "correctivas"} en este periodo.'
                        : 'No hay órdenes de trabajo en este periodo.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: appColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _searchQuery.isNotEmpty
                    ? 'Intenta con otro término o limpia la barra de búsqueda.'
                    : (_typeFilter != _WorkOrderTypeFilter.all
                        ? 'Prueba cambiando el tipo de OT o el rango de fechas.'
                        : 'Prueba cambiando el rango de fechas en el selector superior.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: appColors.textMuted,
                ),
              ),
              if (_typeFilter != _WorkOrderTypeFilter.all) ...[
                const SizedBox(height: 14),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: primary),
                  onPressed: () => setState(() => _typeFilter = _WorkOrderTypeFilter.all),
                  icon: const Icon(Icons.layers_clear_outlined, size: 16),
                  label: const Text('Ver todos los tipos', style: TextStyle(fontSize: 12.5)),
                ),
              ] else if (_selectedPreset != 'todo') ...[
                const SizedBox(height: 14),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: primary,
                  ),
                  onPressed: () => _applyPreset('todo'),
                  icon: const Icon(Icons.history_rounded, size: 16),
                  label: const Text('Ver todas las órdenes', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadData,
      child: Column(
        children: [
          _buildSummaryBar(orders.length, borderColor),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                isMobile ? 14 : 24,
                12,
                isMobile ? 14 : 24,
                (canCreate && !isAssetDetail) ? 88 : 16,
              ),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final order = orders[index];
                return _CleanWorkOrderCard(
                  order: order,
                  onTap: () => _openDetail(order),
                  borderColor: borderColor,
                  isMobile: isMobile,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryBar(int count, Color borderColor) {
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        color: appColors.neutralSurface,
        border: Border(bottom: BorderSide(color: borderColor, width: 0.8)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.assignment_turned_in_outlined, size: 15, color: primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '$count orden(es) de trabajo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: appColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (_typeFilter != _WorkOrderTypeFilter.all)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: _typeFilter == _WorkOrderTypeFilter.preventive
                        ? appColors.infoContainer
                        : appColors.warningContainer,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: _typeFilter == _WorkOrderTypeFilter.preventive
                          ? primary.withValues(alpha: 0.25)
                          : appColors.warning.withValues(alpha: 0.25),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _typeFilter == _WorkOrderTypeFilter.preventive
                              ? 'Preventivas'
                              : 'Correctivas',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: _typeFilter == _WorkOrderTypeFilter.preventive
                                ? primary
                                : appColors.warning,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => setState(() => _typeFilter = _WorkOrderTypeFilter.all),
                        child: Icon(
                          Icons.close_rounded,
                          size: 12,
                          color: _typeFilter == _WorkOrderTypeFilter.preventive
                              ? primary
                              : appColors.warning,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          Text(
            'Orden cronológico',
            style: TextStyle(
              fontSize: 11,
              color: appColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta ejecutiva, despejada y formal para cada Orden de Trabajo
class _CleanWorkOrderCard extends StatelessWidget {
  const _CleanWorkOrderCard({
    required this.order,
    required this.onTap,
    required this.borderColor,
    required this.isMobile,
  });

  final WorkOrder order;
  final VoidCallback onTap;
  final Color borderColor;
  final bool isMobile;

  static Color _getStatusColor(
    WorkOrderStatus status,
    AppColors appColors,
    Color primary,
  ) {
    return switch (status) {
      WorkOrderStatus.pending => appColors.warning,
      WorkOrderStatus.inProgress => primary,
      WorkOrderStatus.paused => appColors.textSecondary,
      WorkOrderStatus.reviewPending => primary,
      WorkOrderStatus.completed => appColors.success,
      WorkOrderStatus.cancelled => appColors.textMuted,
      WorkOrderStatus.unfulfilled => appColors.danger,
      WorkOrderStatus.rescheduled => appColors.textSecondary,
    };
  }

  static String _getStatusLabel(WorkOrderStatus status) {
    return switch (status) {
      WorkOrderStatus.pending => 'Pendiente',
      WorkOrderStatus.inProgress => 'En Progreso',
      WorkOrderStatus.paused => 'Pausada',
      WorkOrderStatus.reviewPending => 'Por Validar',
      WorkOrderStatus.completed => 'Completada',
      WorkOrderStatus.cancelled => 'Cancelada',
      WorkOrderStatus.unfulfilled => 'No Cumplida',
      WorkOrderStatus.rescheduled => 'Reprogramada',
    };
  }

  String _formatTimestamp(DateTime? dt) {
    if (dt == null) return '—';
    final local = dt.toLocal();
    final now = DateTime.now();
    final dayStr = '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
    final h12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final mm = local.minute.toString().padLeft(2, '0');
    final suffix = local.hour < 12 ? 'a. m.' : 'p. m.';
    final timeStr = '$h12:$mm $suffix';

    final diff = now.difference(local);
    if (diff.inMinutes < 1) {
      return 'Hace un momento';
    } else if (diff.inMinutes < 60) {
      return 'Hace ${diff.inMinutes} min';
    } else if (diff.inHours < 24 && local.day == now.day) {
      return 'Hoy a las $timeStr';
    } else if (diff.inDays == 1 || (diff.inHours < 48 && local.day == now.subtract(const Duration(days: 1)).day)) {
      return 'Ayer a las $timeStr';
    }
    return '$dayStr $timeStr';
  }

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;
    final primary = Theme.of(context).colorScheme.primary;
    final statusColor = _getStatusColor(order.status, appColors, primary);
    final statusLabel = order.status == WorkOrderStatus.reviewPending
        ? order.detailedStatusLabel
        : _getStatusLabel(order.status);
    final timeFormatted = _formatTimestamp(order.createdAt);
    final fullDate = order.createdAt != null
        ? '${order.createdAt!.day.toString().padLeft(2, '0')}/${order.createdAt!.month.toString().padLeft(2, '0')}/${order.createdAt!.year} ${order.createdAt!.hour.toString().padLeft(2, '0')}:${order.createdAt!.minute.toString().padLeft(2, '0')}'
        : '—';

    final (priorityColor, priorityBg, priorityLabel) = switch (order.priority) {
      WorkOrderPriority.low => (appColors.textSecondary, appColors.surfaceElevated, 'Baja'),
      WorkOrderPriority.medium => (appColors.warning, appColors.warningContainer, 'Media'),
      WorkOrderPriority.high => (appColors.danger, appColors.dangerContainer, 'Alta'),
    };

    final cardBg = appColors.surfaceCard;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                        // Fila 1: ID OT + Badges de Tipo y Prioridad + Estado
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final otChip = Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: appColors.infoContainer,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                order.id,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: primary,
                                ),
                              ),
                            );

                            final typeChip = order.isPreventive
                                ? AppBadge(
                                    label: order.preventiveScheduleId != null && order.preventiveScheduleId!.isNotEmpty
                                        ? 'PM: ${order.preventiveScheduleId}'
                                        : 'Preventivo',
                                    icon: Icons.event_note_outlined,
                                    tone: AppBadgeTone.neutral,
                                    compact: true,
                                  )
                                : Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: appColors.warningContainer,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.report_problem_outlined, size: 12, color: appColors.warning),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            order.reportId != null && order.reportId!.isNotEmpty
                                                ? 'Avería #${order.reportId}'
                                                : 'Correctivo',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: appColors.warning,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );

                            final priorityChip = Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: priorityBg,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                'Prioridad $priorityLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: priorityColor,
                                ),
                              ),
                            );

                            final statusBadge = Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: statusColor.withValues(alpha: 0.25)),
                              ),
                              child: Text(
                                statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: statusColor,
                                ),
                              ),
                            );

                            if (isMobile || constraints.maxWidth < 380) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: double.infinity,
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        otChip,
                                        statusBadge,
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      typeChip,
                                      priorityChip,
                                    ],
                                  ),
                                ],
                              );
                            }

                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      otChip,
                                      typeChip,
                                      priorityChip,
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  flex: 0,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
                                    child: statusBadge,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 8),

                        // Fila 2: Nombre y Código de Activo
                        Text(
                          '${order.assetId} — ${order.assetName}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: appColors.textPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 5),

                        // Fila 3: Descripción limpia
                        Text(
                          order.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: appColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Fila 4: Footer con Técnico Asignado, Fecha y Botón de Ver
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 14,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (order.esPersonalExterno)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: appColors.infoContainer,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: primary.withValues(alpha: 0.3)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.business_center_outlined, size: 12, color: primary),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Externo',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                              color: primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (order.assignedTo != null && order.assignedTo!.isNotEmpty)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.person_outline_rounded,
                                          size: 14,
                                          color: appColors.textMuted,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            order.assignedTo!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: appColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  Tooltip(
                                    message: fullDate,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.access_time_rounded,
                                          size: 13,
                                          color: appColors.textMuted,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            timeFormatted,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: appColors.textMuted,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Ver detalle',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: primary,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: primary,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
  }
}

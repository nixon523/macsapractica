import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/di/get_it.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/widgets/app_badge.dart';
import '../../../../app/widgets/app_dialog.dart';
import '../../../../app/widgets/app_feedback.dart';
import '../../../../app/widgets/outlined_card.dart';
import '../../../../core/usecases/usecase.dart';
import '../../../assets/domain/entities/area.dart';
import '../../../assets/domain/usecases/get_areas_usecase.dart';
import '../../../auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import '../../domain/entities/employee.dart';
import '../../domain/entities/employee_position.dart';
import '../viewmodels/employee_list_viewmodel.dart';

class EmployeeListView extends StatefulWidget {
  const EmployeeListView({super.key});

  @override
  State<EmployeeListView> createState() => _EmployeeListViewState();
}

class _EmployeeListViewState extends State<EmployeeListView> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Area> _areas = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<EmployeeListViewModel>().loadEmployees();
      _loadAreas();
    });
  }

  Future<void> _loadAreas() async {
    try {
      final areas = await getIt<GetAreasUseCase>().call(const NoParams());
      if (mounted) setState(() => _areas = areas);
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openEmployeeDialog([Employee? employee]) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _EmployeeFormDialog(
        employee: employee,
        areas: _areas,
      ),
    );
  }

  void _openManagePositionsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => const _ManagePositionsDialog(),
    );
  }

  Future<void> _confirmToggleStatus(Employee employee) async {
    final willDeactivate = employee.isActive;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(willDeactivate ? 'Dar de baja a empleado' : 'Reactivar empleado'),
        content: Text(
          willDeactivate
              ? '¿Estás seguro de que deseas dar de baja a "${employee.fullName}"?\n\n'
                'Ya no aparecerá disponible para ser asignado a nuevas Órdenes de Trabajo, pero se preservará su historial en el sistema.'
              : '¿Deseas reactivar a "${employee.fullName}" para permitir asignarlo nuevamente en órdenes de trabajo?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: willDeactivate
                  ? ctx.appColors.danger
                  : Theme.of(ctx).colorScheme.primary,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(willDeactivate ? 'Dar de baja' : 'Reactivar'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final vm = context.read<EmployeeListViewModel>();
      final ok = await vm.toggleEmployeeStatus(employee.id, active: !employee.isActive);
      if (!mounted) return;
      if (ok) {
        AppFeedback.showSuccess(
          context,
          willDeactivate
              ? 'Empleado dado de baja exitosamente.'
              : 'Empleado reactivado en el sistema.',
        );
      } else {
        AppFeedback.showError(context, 'Error: ${vm.errorMessage}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final vm = context.watch<EmployeeListViewModel>();
    final authVm = context.watch<AuthViewModel>();
    final canManage = authVm.hasPermission('employee.manage');

    final employees = vm.filteredEmployees;

    return Scaffold(
      body: Column(
        children: [
          // Barra de Búsqueda, Acciones y Filtros
          Container(
            color: theme.colorScheme.surface,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 740;
                final isVeryNarrow = constraints.maxWidth < 430;
                final searchField = TextField(
                  controller: _searchCtrl,
                  onChanged: vm.setSearchQuery,
                  decoration: InputDecoration(
                    hintText: 'Buscar por nombre, puesto o área...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              vm.setSearchQuery('');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                );

                final activeChip = FilterChip(
                  selected: vm.showOnlyActive,
                  label: const Text('Solo Activos'),
                  onSelected: (_) => vm.toggleShowOnlyActive(),
                );

                final positionsBtn = canManage
                    ? OutlinedButton.icon(
                        onPressed: _openManagePositionsDialog,
                        icon: const Icon(Icons.work_history_outlined, size: 18),
                        label: const Text('Puestos'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.colorScheme.onSurface,
                          side: BorderSide(color: appColors.neutralBorder),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      )
                    : null;

                final refreshBtn = IconButton.outlined(
                  tooltip: 'Refrescar',
                  icon: const Icon(Icons.refresh, size: 20),
                  style: IconButton.styleFrom(
                    side: BorderSide(color: appColors.neutralBorder),
                  ),
                  onPressed: () => vm.loadEmployees(),
                );

                final newEmployeeBtn = canManage
                    ? FilledButton.icon(
                        onPressed: () => _openEmployeeDialog(),
                        icon: const Icon(Icons.person_add_alt_1, size: 18),
                        label: const Text('Nuevo Empleado'),
                        style: FilledButton.styleFrom(
                          visualDensity: isCompact ? VisualDensity.compact : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      )
                    : null;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isCompact) ...[
                      searchField,
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          activeChip,
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ?positionsBtn,
                              refreshBtn,
                              if (!isVeryNarrow && newEmployeeBtn != null)
                                newEmployeeBtn,
                            ],
                          ),
                        ],
                      ),
                      if (isVeryNarrow && newEmployeeBtn != null) ...[
                        const SizedBox(height: 8),
                        newEmployeeBtn,
                      ],
                    ] else
                      Row(
                        children: [
                          Expanded(child: searchField),
                          const SizedBox(width: 10),
                          activeChip,
                          if (positionsBtn != null) ...[
                            const SizedBox(width: 8),
                            positionsBtn,
                          ],
                          const SizedBox(width: 6),
                          refreshBtn,
                          if (newEmployeeBtn != null) ...[
                            const SizedBox(width: 8),
                            newEmployeeBtn,
                          ],
                        ],
                      ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: Text('Todos (${vm.employees.length})'),
                            selected: vm.selectedCategory == EmployeeFilterCategory.all,
                            onSelected: (_) => vm.setCategory(EmployeeFilterCategory.all),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text('Mantenimiento (${vm.employees.where((e) => e.isMaintenance).length})'),
                            selected: vm.selectedCategory == EmployeeFilterCategory.maintenance,
                            onSelected: (_) => vm.setCategory(EmployeeFilterCategory.maintenance),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text('Planta / Otros (${vm.employees.where((e) => !e.isMaintenance).length})'),
                            selected: vm.selectedCategory == EmployeeFilterCategory.other,
                            onSelected: (_) => vm.setCategory(EmployeeFilterCategory.other),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1),

          // Listado
          Expanded(
            child: vm.isLoading
                ? const Center(child: CircularProgressIndicator())
                : employees.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.badge_outlined,
                                size: 56,
                                color: theme.textTheme.bodySmall?.color,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No se encontraron empleados coincidentes.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.textTheme.bodySmall?.color,
                                ),
                              ),
                              if (canManage) ...[
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: () => _openEmployeeDialog(),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Registrar Primer Empleado'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: employees.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final emp = employees[index];
                          return _EmployeeCard(
                            employee: emp,
                            canManage: canManage,
                            onEdit: () => _openEmployeeDialog(emp),
                            onToggleStatus: () => _confirmToggleStatus(emp),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _EmployeeCard extends StatelessWidget {
  const _EmployeeCard({
    required this.employee,
    required this.canManage,
    required this.onEdit,
    required this.onToggleStatus,
  });

  final Employee employee;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final isDark = theme.brightness == Brightness.dark;

    final initials = employee.fullName
        .split(' ')
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();

    return OutlinedCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: employee.isMaintenance
                ? appColors.infoContainer
                : (isDark ? appColors.neutralSurface : const Color(0xFFF1F5F9)),
            child: Text(
              initials,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: employee.isMaintenance
                    ? theme.colorScheme.primary
                    : (isDark
                        ? theme.colorScheme.onSurface
                        : const Color(0xFF475569)),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  employee.fullName,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    decoration: !employee.isActive
                        ? TextDecoration.lineThrough
                        : null,
                    color: !employee.isActive
                        ? theme.textTheme.bodySmall?.color
                        : null,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  employee.position,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (!employee.isActive)
                      const AppBadge(
                        label: 'INACTIVO / BAJA',
                        tone: AppBadgeTone.danger,
                        compact: true,
                      ),
                    if (employee.isMaintenance)
                      const AppBadge(
                        label: 'Técnico Mantenimiento',
                        icon: Icons.engineering,
                        tone: AppBadgeTone.neutral,
                        compact: true,
                      ),
                    if (employee.areaName != null &&
                        employee.areaName!.isNotEmpty)
                      AppBadge(
                        label: employee.areaName!,
                        icon: Icons.location_on_outlined,
                        tone: AppBadgeTone.neutral,
                        compact: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (canManage) ...[
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (val) {
                if (val == 'edit') onEdit();
                if (val == 'toggle') onToggleStatus();
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined, size: 18),
                      SizedBox(width: 8),
                      Text('Editar Datos'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle',
                  child: Row(
                    children: [
                      Icon(
                        employee.isActive
                            ? Icons.person_off_outlined
                            : Icons.person_outline,
                        size: 18,
                        color: employee.isActive
                            ? appColors.danger
                            : theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        employee.isActive ? 'Dar de baja' : 'Reactivar',
                        style: TextStyle(
                          color: employee.isActive
                              ? appColors.danger
                              : theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EmployeeFormDialog extends StatefulWidget {
  const _EmployeeFormDialog({
    this.employee,
    required this.areas,
  });

  final Employee? employee;
  final List<Area> areas;

  @override
  State<_EmployeeFormDialog> createState() => _EmployeeFormDialogState();
}

class _EmployeeFormDialogState extends State<_EmployeeFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _positionCtrl;
  String? _selectedAreaId;
  late bool _isMaintenance;
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    final emp = widget.employee;
    _nameCtrl = TextEditingController(text: emp?.fullName ?? '');
    _positionCtrl = TextEditingController(text: emp?.position ?? '');
    _selectedAreaId = emp?.areaId;
    _isMaintenance = emp?.isMaintenance ?? true;
    _isActive = emp?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _positionCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final vm = context.read<EmployeeListViewModel>();
    final isEditing = widget.employee != null;

    bool ok = false;
    if (isEditing) {
      ok = await vm.updateEmployee(
        id: widget.employee!.id,
        fullName: _nameCtrl.text.trim(),
        areaId: _selectedAreaId,
        position: _positionCtrl.text.trim(),
        isMaintenance: _isMaintenance,
        isActive: _isActive,
      );
    } else {
      ok = await vm.createEmployee(
        fullName: _nameCtrl.text.trim(),
        areaId: _selectedAreaId,
        position: _positionCtrl.text.trim(),
        isMaintenance: _isMaintenance,
      );
    }

    if (!mounted) return;

    if (ok) {
      Navigator.pop(context);
      AppFeedback.showSuccess(
        context,
        isEditing
            ? 'Empleado actualizado con éxito.'
            : 'Empleado registrado exitosamente.',
      );
    } else {
      AppFeedback.showError(
        context,
        vm.errorMessage.isNotEmpty
            ? vm.errorMessage
            : 'Ocurrió un error al guardar el empleado.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = widget.employee != null;
    final vm = context.watch<EmployeeListViewModel>();

    return AppDialog(
      maxWidth: 480,
      icon: Icon(Icons.badge, color: theme.colorScheme.primary),
      title: Text(isEditing ? 'Editar Empleado' : 'Registrar Nuevo Empleado'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre Completo *',
                hintText: 'Ej: Carlos Hernández',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'El nombre es obligatorio.' : null,
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = MediaQuery.sizeOf(context).width < 420 || constraints.maxWidth < 340;
                final positionsMenu = PopupMenuButton<EmployeePosition>(
                  icon: const Icon(Icons.arrow_drop_down),
                  tooltip: 'Seleccionar puesto del catálogo',
                  onSelected: (pos) {
                    setState(() {
                      _positionCtrl.text = pos.name;
                      _isMaintenance = pos.isMaintenance;
                    });
                  },
                  itemBuilder: (ctx) {
                    final list = vm.positions.isNotEmpty
                        ? vm.positions
                        : EmployeeListViewModel.defaultPositionsFallback;
                    return [
                      ...list.map(
                        (p) => PopupMenuItem<EmployeePosition>(
                          value: p,
                          child: Row(
                            children: [
                              Icon(
                                p.isMaintenance
                                    ? Icons.engineering_outlined
                                    : Icons.badge_outlined,
                                size: 16,
                                color: p.isMaintenance
                                    ? theme.colorScheme.primary
                                    : theme.textTheme.bodySmall?.color,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  p.name,
                                  style: const TextStyle(fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem<EmployeePosition>(
                        enabled: false,
                        child: InkWell(
                          onTap: () {
                            Navigator.pop(ctx);
                            showDialog(
                              context: context,
                              builder: (dCtx) => const _ManagePositionsDialog(),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.settings_outlined,
                                  size: 16,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Administrar Puestos...',
                                    style: TextStyle(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ];
                  },
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _positionCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Puesto o Cargo *',
                        hintText: 'Ej: Técnico Mecánico Industrial',
                        prefixIcon: const Icon(Icons.work_outline),
                        suffixIcon: isNarrow
                            ? positionsMenu
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: Icon(
                                      Icons.tune_rounded,
                                      size: 20,
                                      color: theme.colorScheme.primary,
                                    ),
                                    tooltip: 'Agregar, editar o eliminar puestos',
                                    onPressed: () {
                                      showDialog(
                                        context: context,
                                        builder: (ctx) => const _ManagePositionsDialog(),
                                      );
                                    },
                                  ),
                                  positionsMenu,
                                ],
                              ),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'El puesto es obligatorio.' : null,
                    ),
                    if (isNarrow) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          ),
                          onPressed: () {
                            showDialog(
                              context: context,
                              builder: (ctx) => const _ManagePositionsDialog(),
                            );
                          },
                          icon: const Icon(Icons.tune_rounded, size: 15),
                          label: const Text('Administrar puestos', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 2),
                  child: Text(
                    'Área de Asignación',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                ),
                _buildAreaSelectorCard(context),
              ],
            ),
            const SizedBox(height: 14),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Personal de Mantenimiento',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              subtitle: Text(
                'Habilita al empleado para ser seleccionado como técnico responsable en Órdenes de Trabajo.',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
              ),
              value: _isMaintenance,
              activeThumbColor: theme.colorScheme.primary,
              onChanged: (v) => setState(() => _isMaintenance = v),
            ),
            if (isEditing) ...[
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Estado Activo en el Sistema',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                subtitle: Text(
                  'Si se desactiva, el empleado pasa a baja lógica.',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                ),
                value: _isActive,
                activeThumbColor: theme.colorScheme.primary,
                onChanged: (v) => setState(() => _isActive = v),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: vm.isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: vm.isSaving ? null : _save,
          child: vm.isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : Text(isEditing ? 'Guardar Cambios' : 'Registrar Empleado'),
        ),
      ],
    );
  }

  Widget _buildAreaSelectorCard(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final selectedArea = _selectedAreaId == null
        ? null
        : widget.areas.where((a) => a.id == _selectedAreaId).firstOrNull;
    final hasArea = selectedArea != null;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: AppRadius.allMd,
        border: Border.all(
          color: hasArea
              ? theme.colorScheme.primary.withValues(alpha: 0.5)
              : appColors.neutralBorder,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openAreaSearchDialog(context),
          borderRadius: AppRadius.allMd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = MediaQuery.sizeOf(context).width < 420 || constraints.maxWidth < 340;
                final actionButton = OutlinedButton(
                  onPressed: () => _openAreaSearchDialog(context),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: theme.colorScheme.onSurface,
                    side: BorderSide(color: appColors.neutralBorder),
                    shape: const RoundedRectangleBorder(
                      borderRadius: AppRadius.allSm,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  child: Text(
                    hasArea ? 'Cambiar' : 'Buscar Área',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                );

                final contentRow = Row(
                  children: [
                    if (!hasArea) ...[
                      const AppBadge(
                        label: 'TALLER',
                        tone: AppBadgeTone.neutral,
                        compact: true,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Taller Central / Sin área fija',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: isNarrow ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              'Personal de base o asignación itinerante',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      AppBadge(
                        label: selectedArea.id,
                        tone: AppBadgeTone.neutral,
                        compact: true,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              selectedArea.name,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: isNarrow ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (selectedArea.costCenter.isNotEmpty)
                              Text(
                                'Centro de Costos: ${selectedArea.costCenter}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (!isNarrow) ...[
                      const SizedBox(width: 8),
                      actionButton,
                    ],
                  ],
                );

                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      contentRow,
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: actionButton,
                      ),
                    ],
                  );
                }
                return contentRow;
              },
            ),
          ),
        ),
      ),
    );
  }

  void _openAreaSearchDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => _EmployeeAreaSearchDialog(
        areas: widget.areas,
        selectedAreaId: _selectedAreaId,
        onAreaSelected: (areaId) {
          setState(() => _selectedAreaId = areaId);
        },
      ),
    );
  }
}

/// Diálogo buscador de Áreas con el mismo diseño estándar de Macsa CMMS.
class _EmployeeAreaSearchDialog extends StatefulWidget {
  const _EmployeeAreaSearchDialog({
    required this.areas,
    required this.selectedAreaId,
    required this.onAreaSelected,
  });

  final List<Area> areas;
  final String? selectedAreaId;
  final ValueChanged<String?> onAreaSelected;

  @override
  State<_EmployeeAreaSearchDialog> createState() =>
      _EmployeeAreaSearchDialogState();
}

class _EmployeeAreaSearchDialogState extends State<_EmployeeAreaSearchDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _clean(String input) {
    return input
        .toLowerCase()
        .trim()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final cleanQuery = _clean(_query);

    final showWorkshop = cleanQuery.isEmpty ||
        'taller central sin area fija'.contains(cleanQuery);

    final filtered = widget.areas.where((a) {
      if (cleanQuery.isEmpty) return true;
      final idClean = _clean(a.id);
      final nameClean = _clean(a.name);
      final ccClean = _clean(a.costCenter);
      return idClean.contains(cleanQuery) ||
          nameClean.contains(cleanQuery) ||
          ccClean.contains(cleanQuery);
    }).toList();

    final isMobile = MediaQuery.sizeOf(context).width < 600;

    return Dialog(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.allLg,
        side: BorderSide(color: appColors.neutralBorder),
      ),
      backgroundColor: theme.colorScheme.surface,
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 580),
        child: Column(
          children: [
            // Cabecera
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: appColors.infoContainer,
                      borderRadius: AppRadius.allMd,
                    ),
                    child: Icon(
                      Icons.business_outlined,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Seleccionar Área de Asignación',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text(
                          'Filtra por código (ej. A003) o por nombre de área',
                          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Buscador
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: (val) => setState(() => _query = val),
                decoration: InputDecoration(
                  hintText: 'Escribe el código o nombre del área...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  fillColor: appColors.neutralSurface,
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Áreas disponibles: ${filtered.length + (showWorkshop ? 1 : 0)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            // Lista filtrada
            Expanded(
              child: (filtered.isEmpty && !showWorkshop)
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 38,
                              color: theme.textTheme.bodySmall?.color,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'No se encontraron áreas para "$_query"',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                      children: [
                        if (showWorkshop) ...[
                          _buildAreaTile(
                            context: context,
                            code: 'TALLER',
                            title: 'Taller Central / Sin área fija',
                            subtitle: 'Personal de base o asignación itinerante',
                            isSelected: widget.selectedAreaId == null,
                            onTap: () {
                              widget.onAreaSelected(null);
                              Navigator.of(context).pop();
                            },
                          ),
                          const Divider(height: 12),
                        ],
                        ...filtered.map((area) {
                          return _buildAreaTile(
                            context: context,
                            code: area.id,
                            title: area.name,
                            subtitle: area.costCenter.isNotEmpty
                                ? 'Centro de Costos: ${area.costCenter}'
                                : 'Área Operativa',
                            isSelected: widget.selectedAreaId == area.id,
                            onTap: () {
                              widget.onAreaSelected(area.id);
                              Navigator.of(context).pop();
                            },
                          );
                        }),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAreaTile({
    required BuildContext context,
    required String code,
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final appColors = context.appColors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: isSelected ? appColors.infoContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.allMd,
          side: BorderSide(
            color: isSelected
                ? theme.colorScheme.primary.withValues(alpha: 0.35)
                : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: true,
          onTap: onTap,
          leading: AppBadge(
            label: code,
            tone: isSelected ? AppBadgeTone.primary : AppBadgeTone.neutral,
            compact: true,
          ),
          title: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? theme.colorScheme.primary : null,
            ),
          ),
          subtitle: Text(
            subtitle,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
          ),
          trailing: isSelected
              ? Icon(Icons.check_circle, color: theme.colorScheme.primary, size: 20)
              : Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: theme.textTheme.bodySmall?.color,
                ),
        ),
      ),
    );
  }
}

/// Diálogo completo para Agregar, Editar y Eliminar Puestos / Cargos.
class _ManagePositionsDialog extends StatefulWidget {
  const _ManagePositionsDialog();

  @override
  State<_ManagePositionsDialog> createState() => _ManagePositionsDialogState();
}

class _ManagePositionsDialogState extends State<_ManagePositionsDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<EmployeeListViewModel>().loadPositions();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openEditPositionDialog([EmployeePosition? position]) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _PositionEditDialog(position: position),
    );
  }

  Future<void> _confirmDelete(EmployeePosition position) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar Puesto'),
        content: Text(
          '¿Estás seguro de que deseas eliminar el puesto "${position.name}" del catálogo?\n\n'
          'Los empleados que ya tienen este cargo lo conservarán en su ficha, pero dejará de aparecer como opción al registrar nuevos empleados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.appColors.danger,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final vm = context.read<EmployeeListViewModel>();
      final ok = await vm.deletePosition(position.id);
      if (!mounted) return;
      if (ok) {
        AppFeedback.showSuccess(context, 'Puesto eliminado del catálogo.');
      } else {
        AppFeedback.showError(
          context,
          vm.errorMessage.isNotEmpty
              ? vm.errorMessage
              : 'No se pudo eliminar el puesto.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final vm = context.watch<EmployeeListViewModel>();

    final positions = vm.positions.where((p) {
      if (_query.isEmpty) return true;
      return p.name.toLowerCase().contains(_query.toLowerCase());
    }).toList();

    final isMobile = MediaQuery.sizeOf(context).width < 600;

    return Dialog(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.allLg,
        side: BorderSide(color: appColors.neutralBorder),
      ),
      backgroundColor: theme.colorScheme.surface,
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 620),
        child: Column(
          children: [
            // Cabecera
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: appColors.infoContainer,
                      borderRadius: AppRadius.allMd,
                    ),
                    child: Icon(
                      Icons.work_history_outlined,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Catálogo de Puestos y Cargos',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text(
                          'Agrega, edita o elimina los puestos disponibles para el personal',
                          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Barra de búsqueda y botón Agregar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = isMobile || constraints.maxWidth < 400;
                  final searchField = TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v.trim()),
                    decoration: InputDecoration(
                      hintText: 'Buscar puesto o cargo...',
                      prefixIcon: const Icon(Icons.search, size: 19),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            )
                          : null,
                      fillColor: appColors.neutralSurface,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  );

                  final newPositionBtn = FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () => _openEditPositionDialog(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Nuevo Puesto'),
                  );

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchField,
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: newPositionBtn,
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: searchField),
                      const SizedBox(width: 10),
                      newPositionBtn,
                    ],
                  );
                },
              ),
            ),

            // Lista de Puestos
            Expanded(
              child: vm.isLoadingPositions && positions.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : positions.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.work_off_outlined,
                                size: 40,
                                color: theme.textTheme.bodySmall?.color,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No se encontraron puestos registrados.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          itemCount: positions.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (ctx, idx) {
                            final pos = positions[idx];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              leading: CircleAvatar(
                                radius: 18,
                                backgroundColor: pos.isMaintenance
                                    ? appColors.infoContainer
                                    : appColors.neutralSurface,
                                child: Icon(
                                  pos.isMaintenance
                                      ? Icons.engineering_outlined
                                      : Icons.badge_outlined,
                                  size: 18,
                                  color: pos.isMaintenance
                                      ? theme.colorScheme.primary
                                      : theme.textTheme.bodySmall?.color,
                                ),
                              ),
                              title: Text(
                                pos.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  children: [
                                    AppBadge(
                                      label: pos.isMaintenance
                                          ? 'Personal de Mantenimiento'
                                          : 'General / Planta',
                                      tone: AppBadgeTone.neutral,
                                      compact: true,
                                    ),
                                  ],
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 19),
                                    tooltip: 'Editar puesto',
                                    onPressed: () => _openEditPositionDialog(pos),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, size: 19),
                                    tooltip: 'Eliminar puesto',
                                    color: appColors.danger,
                                    onPressed: () => _confirmDelete(pos),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Diálogo para crear o editar un Puesto específico.
class _PositionEditDialog extends StatefulWidget {
  const _PositionEditDialog({this.position});

  final EmployeePosition? position;

  @override
  State<_PositionEditDialog> createState() => _PositionEditDialogState();
}

class _PositionEditDialogState extends State<_PositionEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late bool _isMaintenance;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.position?.name ?? '');
    _isMaintenance = widget.position?.isMaintenance ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final vm = context.read<EmployeeListViewModel>();
    final isEditing = widget.position != null;

    bool ok;
    if (isEditing) {
      ok = await vm.updatePosition(
        id: widget.position!.id,
        name: _nameCtrl.text.trim(),
        isMaintenance: _isMaintenance,
      );
    } else {
      ok = await vm.createPosition(
        name: _nameCtrl.text.trim(),
        isMaintenance: _isMaintenance,
      );
    }

    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      AppFeedback.showSuccess(
        context,
        isEditing
            ? 'Puesto actualizado exitosamente.'
            : 'Puesto agregado al catálogo.',
      );
    } else {
      AppFeedback.showError(
        context,
        vm.errorMessage.isNotEmpty
            ? vm.errorMessage
            : 'No se pudo guardar el puesto.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = widget.position != null;
    final vm = context.watch<EmployeeListViewModel>();

    return AppDialog(
      maxWidth: 420,
      icon: Icon(Icons.work_outline, color: theme.colorScheme.primary),
      title: Text(isEditing ? 'Editar Puesto / Cargo' : 'Nuevo Puesto / Cargo'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre del Puesto *',
                hintText: 'Ej: Técnico Electrónico Senior',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'El nombre es obligatorio.' : null,
            ),
            const SizedBox(height: 14),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Personal de Mantenimiento',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              subtitle: Text(
                'Marca si este cargo pertenece al equipo técnico asignable en Órdenes de Trabajo.',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
              ),
              value: _isMaintenance,
              activeThumbColor: theme.colorScheme.primary,
              onChanged: (v) => setState(() => _isMaintenance = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: vm.isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: vm.isSaving ? null : _save,
          child: vm.isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : Text(isEditing ? 'Guardar Cambios' : 'Agregar Puesto'),
        ),
      ],
    );
  }
}


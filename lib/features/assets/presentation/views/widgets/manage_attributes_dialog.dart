import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';
import 'package:macsapractica/app/widgets/app_feedback.dart';
import 'package:provider/provider.dart';
import 'package:macsapractica/app/widgets/app_dialog.dart';
import 'package:macsapractica/features/assets/domain/entities/asset_attribute_definition.dart';
import 'package:macsapractica/features/assets/domain/entities/brand.dart';
import 'package:macsapractica/features/assets/domain/entities/unit_of_measure.dart';
import 'package:macsapractica/features/assets/presentation/viewmodels/attribute_catalog_viewmodel.dart';

class ManageAttributesDialog extends StatefulWidget {
  const ManageAttributesDialog({super.key, this.initialTabIndex = 0});

  final int initialTabIndex;

  static Future<void> show(BuildContext context, {int initialTabIndex = 0}) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManageAttributesDialog(initialTabIndex: initialTabIndex),
    );
  }

  @override
  State<ManageAttributesDialog> createState() => _ManageAttributesDialogState();
}

class _ManageAttributesDialogState extends State<ManageAttributesDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchAttrCtrl = TextEditingController();
  final TextEditingController _searchUnitCtrl = TextEditingController();
  final TextEditingController _searchBrandCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AttributeCatalogViewModel>().loadAll(forceRefresh: true);
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchAttrCtrl.dispose();
    _searchUnitCtrl.dispose();
    _searchBrandCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AttributeCatalogViewModel>();
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final media = MediaQuery.of(context);
    final width = responsiveDialogWidth(context, 620);
    final isMobile = media.size.width < 500;
    final maxHeight = math.max(
      280.0,
      (media.size.height - media.viewInsets.bottom) * 0.85,
    );

    return Dialog(
      backgroundColor: appColors.surfaceCard,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.allLg,
        side: BorderSide(color: appColors.neutralBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width,
          maxHeight: math.min(620.0, maxHeight),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            isMobile ? 14 : 20,
            16,
            isMobile ? 14 : 20,
            12,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: appColors.infoContainer,
                      borderRadius: AppRadius.allMd,
                    ),
                    child: Icon(
                      Icons.tune,
                      color: theme.colorScheme.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Catálogo de Atributos, Unidades y Marcas',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: appColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TabBar(
                controller: _tabController,
                isScrollable: isMobile,
                tabAlignment: isMobile ? TabAlignment.start : TabAlignment.fill,
                tabs: const [
                  Tab(
                    icon: Icon(Icons.label_outline, size: 18),
                    text: 'Atributos',
                  ),
                  Tab(icon: Icon(Icons.straighten, size: 18), text: 'Unidades'),
                  Tab(
                    icon: Icon(Icons.verified_outlined, size: 18),
                    text: 'Marcas',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildAttributesTab(vm),
                    _buildUnitsTab(vm),
                    _buildBrandsTab(vm),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchAndAddBar({
    required TextEditingController controller,
    required String hintText,
    required String addLabel,
    required VoidCallback onAdd,
  }) {
    final isNarrow = MediaQuery.sizeOf(context).width < 400;
    final searchField = TextField(
      controller: controller,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: controller.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 18),
                onPressed: () {
                  controller.clear();
                  setState(() {});
                },
              )
            : null,
        isDense: true,
        border: OutlineInputBorder(borderRadius: AppRadius.allMd),
      ),
    );

    final addButton = isNarrow
        ? Tooltip(
            message: addLabel,
            child: FilledButton(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                minimumSize: const Size(42, 40),
              ),
              onPressed: onAdd,
              child: const Icon(Icons.add, size: 20),
            ),
          )
        : FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 18),
            label: Text(addLabel),
          );

    return Row(
      children: [
        Expanded(child: searchField),
        const SizedBox(width: 8),
        addButton,
      ],
    );
  }

  // --------------------------------------------------------------------------
  // Tab 1: Atributos Técnicos
  // --------------------------------------------------------------------------
  Widget _buildAttributesTab(AttributeCatalogViewModel vm) {
    final isMobile = MediaQuery.sizeOf(context).width < 500;
    final query = _searchAttrCtrl.text.trim().toLowerCase();
    final filtered = vm.attributes.where((a) {
      if (query.isEmpty) return true;
      return a.name.toLowerCase().contains(query) ||
          (a.description != null &&
              a.description!.toLowerCase().contains(query)) ||
          (a.defaultUnitCode != null &&
              a.defaultUnitCode!.toLowerCase().contains(query));
    }).toList();

    return Column(
      children: [
        const SizedBox(height: 8),
        _buildSearchAndAddBar(
          controller: _searchAttrCtrl,
          hintText: 'Buscar atributo...',
          addLabel: 'Nuevo',
          onAdd: () => _openAttributeForm(null),
        ),
        const SizedBox(height: 10),
        if (vm.isLoading && vm.attributes.isEmpty)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (filtered.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                query.isEmpty
                    ? 'No hay atributos técnicos registrados.'
                    : 'No se encontraron atributos para "$query".',
                style: TextStyle(color: context.appColors.textMuted),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, index) {
                final attr = filtered[index];
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 4 : 8,
                    vertical: 2,
                  ),
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primaryContainer,
                    child: Icon(
                      Icons.settings_input_component,
                      size: 16,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                  title: Text(
                    attr.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (attr.defaultUnitCode != null &&
                          attr.defaultUnitCode!.isNotEmpty)
                        'Unidad sugerida: ${attr.defaultUnitCode}',
                      if (attr.description != null &&
                          attr.description!.isNotEmpty)
                        attr.description!,
                    ].join(' • '),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: context.appColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        tooltip: 'Editar atributo',
                        visualDensity: isMobile
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        padding: isMobile ? EdgeInsets.zero : null,
                        constraints: isMobile
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        onPressed: () => _openAttributeForm(attr),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: context.appColors.danger,
                        ),
                        tooltip: 'Eliminar del catálogo',
                        visualDensity: isMobile
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        padding: isMobile ? EdgeInsets.zero : null,
                        constraints: isMobile
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        onPressed: () => _confirmDeleteAttribute(attr),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  // --------------------------------------------------------------------------
  // Tab 2: Unidades de Medida
  // --------------------------------------------------------------------------
  Widget _buildUnitsTab(AttributeCatalogViewModel vm) {
    final isMobile = MediaQuery.sizeOf(context).width < 500;
    final query = _searchUnitCtrl.text.trim().toLowerCase();
    final filtered = vm.units.where((u) {
      if (query.isEmpty) return true;
      return u.code.toLowerCase().contains(query) ||
          u.name.toLowerCase().contains(query);
    }).toList();

    return Column(
      children: [
        const SizedBox(height: 8),
        _buildSearchAndAddBar(
          controller: _searchUnitCtrl,
          hintText: 'Buscar unidad (ej: kW, PSI, °C)...',
          addLabel: 'Nueva',
          onAdd: () => _openUnitForm(null),
        ),
        const SizedBox(height: 10),
        if (vm.isLoading && vm.units.isEmpty)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (filtered.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                query.isEmpty
                    ? 'No hay unidades de medida registradas.'
                    : 'No se encontraron unidades para "$query".',
                style: TextStyle(color: context.appColors.textMuted),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, index) {
                final unit = filtered[index];
                final appColors = context.appColors;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 4 : 8,
                    vertical: 2,
                  ),
                  leading: Container(
                    width: isMobile ? 42 : 48,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: appColors.surfaceElevated,
                      borderRadius: AppRadius.allSm,
                      border: Border.all(color: appColors.neutralBorder),
                    ),
                    child: Text(
                      unit.code,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  title: Text(
                    unit.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        tooltip: 'Editar unidad',
                        visualDensity: isMobile
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        padding: isMobile ? EdgeInsets.zero : null,
                        constraints: isMobile
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        onPressed: () => _openUnitForm(unit),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: appColors.danger,
                        ),
                        tooltip: 'Eliminar unidad',
                        visualDensity: isMobile
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        padding: isMobile ? EdgeInsets.zero : null,
                        constraints: isMobile
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        onPressed: () => _confirmDeleteUnit(unit),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  // --------------------------------------------------------------------------
  // Diálogos de Gestión
  // --------------------------------------------------------------------------
  Future<void> _openAttributeForm(AssetAttributeDefinition? attr) async {
    final vm = context.read<AttributeCatalogViewModel>();
    final nameCtrl = TextEditingController(text: attr?.name ?? '');
    final descCtrl = TextEditingController(text: attr?.description ?? '');
    int? selectedUnitId = attr?.defaultUnitId;
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          title: Text(
            attr == null ? 'Nuevo Atributo Técnico' : 'Editar Atributo Técnico',
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nombre del Atributo *',
                      hintText: 'Ej: Potencia, Voltaje, Presión...',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'El nombre es obligatorio.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)',
                      hintText: 'Detalles o especificaciones...',
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    initialValue: selectedUnitId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Unidad de Medida por Defecto',
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('(Sin unidad por defecto)'),
                      ),
                      for (final u in vm.units)
                        DropdownMenuItem<int?>(
                          value: u.id,
                          child: Text(
                            '${u.code} - ${u.name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (val) {
                      setDialogState(() {
                        selectedUnitId = val;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(ctx).pop(true);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final ok = await vm.saveAttribute(
        id: attr?.id,
        name: nameCtrl.text.trim(),
        description: descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
        defaultUnitId: selectedUnitId,
      );
      if (!ok && mounted && vm.errorMessage != null) {
        AppFeedback.showError(context, vm.errorMessage!);
      }
    }
  }

  Future<void> _confirmDeleteAttribute(AssetAttributeDefinition attr) async {
    final vm = context.read<AttributeCatalogViewModel>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Text('Eliminar Atributo del Catálogo'),
        content: SingleChildScrollView(
          child: Text(
            '¿Deseas retirar "${attr.name}" del catálogo?\n\n'
            'Los activos que ya tengan este atributo registrado conservarán sus datos sin alterarse, '
            'pero ya no se ofrecerá para nuevos registros.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.appColors.danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await vm.deleteAttribute(attr.id);
      if (!ok && mounted && vm.errorMessage != null) {
        AppFeedback.showError(context, vm.errorMessage!);
      }
    }
  }

  Future<void> _openUnitForm(UnitOfMeasure? unit) async {
    final vm = context.read<AttributeCatalogViewModel>();
    final codeCtrl = TextEditingController(text: unit?.code ?? '');
    final nameCtrl = TextEditingController(text: unit?.name ?? '');
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: Text(
          unit == null ? 'Nueva Unidad de Medida' : 'Editar Unidad de Medida',
        ),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Símbolo / Código *',
                    hintText: 'Ej: kW, PSI, °C, RPM...',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'El símbolo es obligatorio.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre Completo *',
                    hintText: 'Ej: Kilovatios, Libras por pulgada...',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'El nombre es obligatorio.'
                      : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final ok = await vm.saveUnit(
        id: unit?.id,
        code: codeCtrl.text.trim(),
        name: nameCtrl.text.trim(),
      );
      if (!ok && mounted && vm.errorMessage != null) {
        AppFeedback.showError(context, vm.errorMessage!);
      }
    }
  }

  Future<void> _confirmDeleteUnit(UnitOfMeasure unit) async {
    final vm = context.read<AttributeCatalogViewModel>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Text('Eliminar Unidad de Medida'),
        content: SingleChildScrollView(
          child: Text(
            '¿Deseas retirar "${unit.code} (${unit.name})" del catálogo?\n\n'
            'Por integridad referencial, si está vinculada a atributos del catálogo, '
            'se desactivará de forma segura.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.appColors.danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await vm.deleteUnit(unit.id);
      if (!ok && mounted && vm.errorMessage != null) {
        AppFeedback.showError(context, vm.errorMessage!);
      }
    }
  }

  // --------------------------------------------------------------------------
  // Tab 3: Marcas de Activos
  // --------------------------------------------------------------------------
  Widget _buildBrandsTab(AttributeCatalogViewModel vm) {
    final isMobile = MediaQuery.sizeOf(context).width < 500;
    final query = _searchBrandCtrl.text.trim().toLowerCase();
    final filtered = vm.brands.where((b) {
      if (query.isEmpty) return true;
      return b.name.toLowerCase().contains(query) ||
          (b.description != null &&
              b.description!.toLowerCase().contains(query));
    }).toList();

    return Column(
      children: [
        const SizedBox(height: 8),
        _buildSearchAndAddBar(
          controller: _searchBrandCtrl,
          hintText: 'Buscar marca...',
          addLabel: 'Nueva',
          onAdd: () => _openBrandForm(null),
        ),
        const SizedBox(height: 10),
        if (vm.isLoading && vm.brands.isEmpty)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (filtered.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                query.isEmpty
                    ? 'No hay marcas registradas en el catálogo.'
                    : 'No se encontraron marcas para "$query".',
                style: TextStyle(color: context.appColors.textMuted),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, index) {
                final brand = filtered[index];
                final subtitleParts = <String>[];
                if (brand.description != null &&
                    brand.description!.isNotEmpty) {
                  subtitleParts.add(brand.description!);
                }
                if (brand.totalAssetsAssociated > 0) {
                  subtitleParts.add('${brand.totalAssetsAssociated} activos');
                }

                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 4 : 8,
                    vertical: 2,
                  ),
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: context.appColors.infoContainer,
                    child: Icon(
                      Icons.verified,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  title: Text(
                    brand.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: subtitleParts.isNotEmpty
                      ? Text(
                          subtitleParts.join(' • '),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: context.appColors.textMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        tooltip: 'Editar marca',
                        visualDensity: isMobile
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        padding: isMobile ? EdgeInsets.zero : null,
                        constraints: isMobile
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        onPressed: () => _openBrandForm(brand),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: context.appColors.danger,
                        ),
                        tooltip: 'Eliminar del catálogo',
                        visualDensity: isMobile
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        padding: isMobile ? EdgeInsets.zero : null,
                        constraints: isMobile
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        onPressed: () => _confirmDeleteBrand(brand),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _openBrandForm(Brand? brand) async {
    final vm = context.read<AttributeCatalogViewModel>();
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: brand?.name ?? '');
    final descCtrl = TextEditingController(text: brand?.description ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: Text(brand == null ? 'Nueva Marca' : 'Editar Marca'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre de la Marca *',
                    hintText: 'Ej: Siemens, ABB, Danfoss, Caterpillar...',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'El nombre es obligatorio.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Descripción / Fabricante (opcional)',
                    hintText:
                        'Ej: Motores eléctricos y variadores de frecuencia',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final ok = await vm.saveBrand(
        id: brand?.id,
        name: nameCtrl.text.trim(),
        description: descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
      );
      if (!ok && mounted && vm.errorMessage != null) {
        AppFeedback.showError(context, vm.errorMessage!);
      }
    }
  }

  Future<void> _confirmDeleteBrand(Brand brand) async {
    final vm = context.read<AttributeCatalogViewModel>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Text('Eliminar Marca'),
        content: SingleChildScrollView(
          child: Text(
            '¿Deseas retirar "${brand.name}" del catálogo?\n\n'
            '${brand.totalAssetsAssociated > 0 ? "Esta marca está vinculada a ${brand.totalAssetsAssociated} activo(s). Por integridad referencial, se desactivará del catálogo para que no aparezca en nuevas selecciones, pero se conservará en los activos existentes." : "La marca no tiene activos asociados y se eliminará permanentemente."}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.appColors.danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await vm.deleteBrand(brand.id);
      if (!ok && mounted && vm.errorMessage != null) {
        AppFeedback.showError(context, vm.errorMessage!);
      }
    }
  }
}

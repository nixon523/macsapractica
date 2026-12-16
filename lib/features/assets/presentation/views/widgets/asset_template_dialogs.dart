import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';
import 'package:macsapractica/app/widgets/app_badge.dart';
import 'package:macsapractica/app/widgets/app_feedback.dart';
import 'package:provider/provider.dart';

import 'package:macsapractica/app/widgets/app_dialog.dart';
import 'package:macsapractica/features/assets/domain/entities/area.dart';
import 'package:macsapractica/features/assets/domain/entities/asset.dart';
import 'package:macsapractica/features/assets/domain/entities/asset_template.dart';
import 'package:macsapractica/features/assets/domain/usecases/asset_template_usecases.dart';
import 'package:macsapractica/features/assets/presentation/viewmodels/area_list_viewmodel.dart';
import 'package:macsapractica/features/assets/presentation/viewmodels/asset_template_viewmodel.dart';
import 'package:macsapractica/features/auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import 'area_search_dialog.dart';

/// Diálogo para guardar un árbol de activo como plantilla reutilizable.
class SaveAssetTemplateDialog extends StatefulWidget {
  const SaveAssetTemplateDialog({super.key, required this.sourceAsset});

  final Asset sourceAsset;

  static Future<bool?> show(
    BuildContext context, {
    required Asset sourceAsset,
  }) {
    return showDialog<bool?>(
      context: context,
      builder: (_) => SaveAssetTemplateDialog(sourceAsset: sourceAsset),
    );
  }

  @override
  State<SaveAssetTemplateDialog> createState() =>
      _SaveAssetTemplateDialogState();
}

class _SaveAssetTemplateDialogState extends State<SaveAssetTemplateDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: 'Plantilla - ${widget.sourceAsset.name}',
    );
    _descCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final vm = context.read<AssetTemplateViewModel>();
    final ok = await vm.saveFromAsset(
      sourceAssetCode: widget.sourceAsset.id,
      name: _nameCtrl.text.trim(),
      description: _descCtrl.text.trim(),
    );

    if (mounted) {
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        AppFeedback.showError(
          context,
          vm.errorMessage.isNotEmpty
              ? vm.errorMessage
              : 'Error al guardar la plantilla.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AssetTemplateViewModel>();
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final primary = theme.colorScheme.primary;

    return AppDialog(
      maxWidth: 480,
      scrollable: true,
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: appColors.infoContainer,
          borderRadius: AppRadius.allMd,
        ),
        child: Icon(Icons.bookmark_add, color: primary, size: 24),
      ),
      title: const Text(
        'Guardar como Plantilla',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: appColors.neutralSurface,
                borderRadius: AppRadius.allMd,
                border: Border.all(color: appColors.neutralBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Activo origen: ${widget.sourceAsset.id} (${widget.sourceAsset.name})',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: appColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Se registrará la estructura jerárquica de este equipo y sus componentes para usarla como molde al crear nuevos equipos idénticos.',
                    style: TextStyle(
                      fontSize: 12,
                      color: appColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Nombre de la plantilla *',
                hintText: 'Ej: Plantilla Máquina Clasificadora',
                prefixIcon: Icon(Icons.bookmark_outline),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'El nombre es obligatorio.'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Descripción / Aplicación (opcional)',
                hintText:
                    'Detalles sobre para qué equipos o líneas se aplica esta plantilla...',
                prefixIcon: Icon(Icons.description_outlined),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: vm.isLoading
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: vm.isLoading ? null : _submit,
          icon: vm.isLoading
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.save, size: 18),
          label: Text(vm.isLoading ? 'Guardando...' : 'Guardar Plantilla'),
        ),
      ],
    );
  }
}

/// Diálogo modal con la Biblioteca / Catálogo de Plantillas de Activos.
class AssetTemplateCatalogDialog extends StatefulWidget {
  const AssetTemplateCatalogDialog({super.key, this.targetAreaId});

  final String? targetAreaId;

  static Future<InstantiateAssetTemplateResult?> show(
    BuildContext context, {
    String? targetAreaId,
  }) {
    return showDialog<InstantiateAssetTemplateResult?>(
      context: context,
      builder: (_) => AssetTemplateCatalogDialog(targetAreaId: targetAreaId),
    );
  }

  @override
  State<AssetTemplateCatalogDialog> createState() =>
      _AssetTemplateCatalogDialogState();
}

class _AssetTemplateCatalogDialogState
    extends State<AssetTemplateCatalogDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      setState(() => _filter = _searchCtrl.text.trim().toLowerCase());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AssetTemplateViewModel>().loadTemplates();
      final areaVm = context.read<AreaListViewModel>();
      if (areaVm.state.areas.isEmpty) {
        areaVm.fetchAreas();
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _instantiate(AssetTemplate template) async {
    final result = await showDialog<InstantiateAssetTemplateResult?>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InstantiateTemplateFormDialog(
        template: template,
        initialAreaId: widget.targetAreaId,
      ),
    );

    if (result != null && mounted) {
      Navigator.of(context).pop(result);
    }
  }

  Future<void> _confirmDelete(AssetTemplate template) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Text('Eliminar Plantilla'),
        content: SingleChildScrollView(
          child: Text(
            '¿Seguro que deseas eliminar la plantilla "${template.name}"? Esta acción no se puede deshacer.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.appColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await context.read<AssetTemplateViewModel>().deleteTemplate(
        template.id,
      );
      if (mounted && ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Plantilla eliminada correctamente.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AssetTemplateViewModel>();
    final authVm = context.watch<AuthViewModel>();
    final canManageTemplates = authVm.hasPermission('asset.template_manage');
    final canInstantiate = authVm.hasPermission('asset.create');
    final templates = vm.templates.where((t) {
      if (_filter.isEmpty) return true;
      return t.name.toLowerCase().contains(_filter) ||
          (t.description?.toLowerCase().contains(_filter) ?? false) ||
          t.sourceAssetCode.toLowerCase().contains(_filter);
    }).toList();

    final theme = Theme.of(context);
    final appColors = context.appColors;
    final primary = theme.colorScheme.primary;
    final media = MediaQuery.of(context);
    final isCompact = media.size.width < 520;
    final dialogWidth = math.min(media.size.width * 0.92, 620.0);
    final maxHeight = math.max(
      260.0,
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
          maxWidth: dialogWidth,
          maxHeight: math.min(600.0, maxHeight),
        ),
        child: Padding(
          padding: EdgeInsets.all(isCompact ? 16 : 20),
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
                      Icons.auto_awesome_motion,
                      color: primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Catálogo de Plantillas de Activos',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: appColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Buscar plantilla por nombre o activo...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _filter.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => _searchCtrl.clear(),
                        )
                      : null,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: vm.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : templates.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.inventory_2_outlined,
                                size: 48,
                                color: appColors.textMuted,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _filter.isNotEmpty
                                    ? 'No se encontraron plantillas con ese filtro.'
                                    : 'Aún no hay plantillas registradas.\nGuarda una estructura desde el detalle de cualquier activo.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: appColors.textMuted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: templates.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (ctx, idx) {
                          final item = templates[idx];
                          final infoColumn = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              if (item.description != null &&
                                  item.description!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  item.description!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  AppBadge(
                                    label: '${item.totalNodes} componentes',
                                    tone: AppBadgeTone.neutral,
                                    compact: true,
                                  ),
                                  Text(
                                    'Molde: ${item.sourceAssetCode}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: appColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );

                          final actions = Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (canManageTemplates)
                                IconButton(
                                  icon: Icon(
                                    Icons.delete_outline,
                                    color: context.appColors.danger,
                                    size: 20,
                                  ),
                                  tooltip: 'Eliminar plantilla',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _confirmDelete(item),
                                ),
                              if (canInstantiate)
                                FilledButton.tonalIcon(
                                  icon: const Icon(Icons.add, size: 16),
                                  label: const Text('Crear Activo'),
                                  onPressed: () => _instantiate(item),
                                ),
                            ],
                          );

                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 10,
                            ),
                            child: isCompact
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          CircleAvatar(
                                            backgroundColor:
                                                context.appColors.infoContainer,
                                            child: Icon(
                                              Icons.account_tree_outlined,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(child: infoColumn),
                                        ],
                                      ),
                                      if (canManageTemplates ||
                                          canInstantiate) ...[
                                        const SizedBox(height: 8),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: actions,
                                        ),
                                      ],
                                    ],
                                  )
                                : Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: context.appColors.infoContainer,
                                        child: Icon(
                                          Icons.account_tree_outlined,
                                          color: Theme.of(context).colorScheme.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(child: infoColumn),
                                      if (canManageTemplates ||
                                          canInstantiate) ...[
                                        const SizedBox(width: 8),
                                        actions,
                                      ],
                                    ],
                                  ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InstantiateTemplateFormDialog extends StatefulWidget {
  const _InstantiateTemplateFormDialog({
    required this.template,
    this.initialAreaId,
  });

  final AssetTemplate template;
  final String? initialAreaId;

  @override
  State<_InstantiateTemplateFormDialog> createState() =>
      _InstantiateTemplateFormDialogState();
}

class _InstantiateTemplateFormDialogState
    extends State<_InstantiateTemplateFormDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _serialCtrl;
  late final TextEditingController _observationsCtrl;

  String? _selectedAreaId;
  String? _selectedAreaName;
  bool _copyAttributes = true;
  bool _isProcessing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.template.name.replaceFirst('Plantilla - ', ''),
    );
    _serialCtrl = TextEditingController();
    _observationsCtrl = TextEditingController();
    _selectedAreaId = widget.initialAreaId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final areaVm = context.read<AreaListViewModel>();
      if (areaVm.state.areas.isNotEmpty) {
        final areas = areaVm.state.areas;
        if (_selectedAreaId != null) {
          final found = areas.where((a) => a.id == _selectedAreaId).firstOrNull;
          if (found != null) {
            setState(() => _selectedAreaName = found.name);
          }
        } else {
          setState(() {
            _selectedAreaId = areas.first.id;
            _selectedAreaName = areas.first.name;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _serialCtrl.dispose();
    _observationsCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickArea(List<Area> areas) async {
    final picked = await AreaSearchDialog.show(
      context,
      areas: areas,
      currentAreaId: _selectedAreaId,
    );
    if (picked != null) {
      Area? found;
      for (final a in areas) {
        if (a.id == picked) {
          found = a;
          break;
        }
      }
      final resolved = found;
      if (resolved != null) {
        setState(() {
          _selectedAreaId = resolved.id;
          _selectedAreaName = resolved.name;
        });
      }
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedAreaId == null || _selectedAreaId!.isEmpty) {
      setState(() => _errorMessage = 'Debe seleccionar un área de destino.');
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    final vm = context.read<AssetTemplateViewModel>();
    final result = await vm.instantiate(
      templateId: widget.template.id,
      targetAreaId: _selectedAreaId!,
      newRootName: _nameCtrl.text.trim(),
      newSerial: _serialCtrl.text.trim(),
      observations: _observationsCtrl.text.trim(),
      copyAttributes: _copyAttributes,
    );

    if (mounted) {
      if (result != null) {
        Navigator.of(context).pop(result);
      } else {
        setState(() {
          _isProcessing = false;
          _errorMessage = vm.errorMessage.isNotEmpty
              ? vm.errorMessage
              : 'Error al instanciar la plantilla.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final primary = theme.colorScheme.primary;
    final areaVm = context.watch<AreaListViewModel>();
    final areas = areaVm.state.areas;

    return AppDialog(
      maxWidth: 500,
      scrollable: true,
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: appColors.infoContainer,
          borderRadius: AppRadius.allMd,
        ),
        child: Icon(
          Icons.add_business,
          color: primary,
          size: 24,
        ),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Crear Equipo desde Plantilla',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Text(
            widget.template.name,
            style: TextStyle(fontSize: 12, color: appColors.textMuted),
          ),
        ],
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Info banner
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: appColors.neutralSurface,
                borderRadius: AppRadius.allSm,
                border: Border.all(color: appColors.neutralBorder),
              ),
              child: Text(
                'Se generarán ${widget.template.totalNodes} componentes jerárquicos automáticamente en el área seleccionada.',
                style: TextStyle(fontSize: 12, color: appColors.textSecondary),
              ),
            ),
            const SizedBox(height: 16),

            // Selector de Área
            Text(
              'Área Destino *',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: _isProcessing ? null : () => _pickArea(areas),
              borderRadius: AppRadius.allMd,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: appColors.borderStrong),
                  borderRadius: AppRadius.allMd,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 20,
                      color: primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _selectedAreaId != null
                            ? '$_selectedAreaId - ${_selectedAreaName ?? ""}'
                            : 'Seleccione área destino...',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: _selectedAreaId != null
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: _selectedAreaId != null
                              ? appColors.textPrimary
                              : appColors.textMuted,
                        ),
                      ),
                    ),
                    Icon(Icons.arrow_drop_down, color: appColors.textMuted),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Nombre equipo raíz
            TextFormField(
              controller: _nameCtrl,
              enabled: !_isProcessing,
              decoration: const InputDecoration(
                labelText: 'Nombre del equipo raíz *',
                hintText: 'Ej: Clasificadora 3',
                prefixIcon: Icon(Icons.label_outline),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'El nombre del activo raíz es obligatorio.'
                  : null,
            ),
            const SizedBox(height: 16),

            // Serie
            TextFormField(
              controller: _serialCtrl,
              enabled: !_isProcessing,
              decoration: const InputDecoration(
                labelText: 'N° de Serie nuevo equipo (opcional)',
                hintText: 'Dejar vacío si aún no se tiene la serie',
                prefixIcon: Icon(Icons.qr_code),
              ),
            ),
            const SizedBox(height: 16),

            // Observaciones
            TextFormField(
              controller: _observationsCtrl,
              enabled: !_isProcessing,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Observaciones (opcional)',
                hintText: 'Notas de instalación o condiciones...',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
            ),
            const SizedBox(height: 16),

            // Switch Atributos técnicos
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _copyAttributes,
              onChanged: _isProcessing
                  ? null
                  : (val) => setState(() => _copyAttributes = val),
              title: const Text(
                '¿Copiar atributos técnicos predefinidos?',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Traspasa los valores y unidades de medida registradas en la plantilla a todos los componentes.',
                style: TextStyle(fontSize: 11.5),
              ),
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.appColors.dangerContainer,
                  borderRadius: AppRadius.allSm,
                  border: Border.all(
                    color: context.appColors.danger.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 18,
                      color: context.appColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.appColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isProcessing ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isProcessing ? null : _submit,
          icon: _isProcessing
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.check, size: 18),
          label: Text(_isProcessing ? 'Creando...' : 'Crear Estructura'),
        ),
      ],
    );
  }
}

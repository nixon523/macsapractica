import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';
import 'package:macsapractica/app/widgets/app_badge.dart';
import 'package:macsapractica/app/widgets/app_feedback.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../../app/di/get_it.dart';
import '../../../../app/widgets/app_form_shell.dart';
import '../../data/datasources/asset_remote_datasource.dart';
import '../../domain/entities/asset.dart';
import '../../domain/entities/asset_attribute_definition.dart';
import '../../domain/entities/unit_of_measure.dart';
import '../../../auth_permissions/presentation/viewmodels/auth_viewmodel.dart';
import '../viewmodels/asset_create_edit_viewmodel.dart';
import '../viewmodels/attribute_catalog_viewmodel.dart';
import 'widgets/asset_image_widget.dart';
import 'widgets/manage_attributes_dialog.dart';

const _levelLabels = {
  AssetLevel.equipment: 'Equipo',
  AssetLevel.subEquipment: 'Sub-equipo',
  AssetLevel.part: 'Parte',
  AssetLevel.subPart: 'Sub-parte',
};

const _statusLabels = {
  AssetStatus.active: 'Activo',
  AssetStatus.inactive: 'Inactivo',
  AssetStatus.transferredDeactivated: 'Transferido / Desactivado',
};

const _maxImageDimension = 1200;
const _jpegQuality = 80;

AssetLevel _nextLevel(AssetLevel level) {
  return switch (level) {
    AssetLevel.equipment => AssetLevel.subEquipment,
    AssetLevel.subEquipment => AssetLevel.part,
    AssetLevel.part => AssetLevel.subPart,
    AssetLevel.subPart => AssetLevel.subPart,
  };
}

class AssetFormView extends StatefulWidget {
  const AssetFormView({
    super.key,
    this.asset,
    required this.areaId,
    this.parentAsset,
  });

  final Asset? asset;
  final String areaId;
  final Asset? parentAsset;

  @override
  State<AssetFormView> createState() => _AssetFormViewState();
}

class _AssetFormViewState extends State<AssetFormView> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _modelCtrl;

  late final TextEditingController _serialCtrl;
  late final TextEditingController _newAttrKeyCtrl;
  late final TextEditingController _newAttrValueCtrl;
  late final TextEditingController _attrDisplayCtrl;
  late final TextEditingController _unitDisplayCtrl;
  int? _selectedAttributeId;
  String _selectedUnitCode = '';

  late String _areaId;
  late AssetLevel _level;
  late AssetStatus _status;
  String? _parentAssetId;
  late Map<String, dynamic> _dynamicAttributes;
  String? _imageData;
  Uint8List? _pendingImageBytes;
  String? _pendingImageFilename;
  bool _imageProcessing = false;

  bool get _isEditing => widget.asset != null;

  String get _levelLabel => _levelLabels[_level] ?? _level.name;

  @override
  void initState() {
    super.initState();
    final asset = widget.asset;
    final parent = widget.parentAsset;
    _nameCtrl = TextEditingController(text: asset?.name ?? '');
    _brandCtrl = TextEditingController(text: asset?.brand ?? '');
    _modelCtrl = TextEditingController(text: asset?.model ?? '');

    _serialCtrl = TextEditingController(text: asset?.serial ?? '');
    _newAttrKeyCtrl = TextEditingController();
    _newAttrValueCtrl = TextEditingController();
    _attrDisplayCtrl = TextEditingController();
    _unitDisplayCtrl = TextEditingController(text: 'Sin unidad');
    _areaId = asset?.areaId ?? widget.areaId;
    _parentAssetId = asset?.parentAssetId ?? parent?.id;
    _level = _isEditing
        ? asset!.level
        : parent != null
        ? _nextLevel(parent.level)
        : AssetLevel.equipment;
    _status = _isEditing ? asset!.status : AssetStatus.active;
    _dynamicAttributes = Map<String, dynamic>.from(
      asset?.dynamicAttributes ?? {},
    );
    _imageData = asset?.imageData;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AttributeCatalogViewModel>().loadAll(forceRefresh: true);
      final vm = context.read<AssetCreateEditViewModel>();
      if (_isEditing) {
        vm.initEdit(asset!);
      } else {
        vm.initCreate(areaId: widget.areaId);
        vm.loadPreviewId(areaId: widget.areaId, parentAssetId: _parentAssetId);
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _modelCtrl.dispose();

    _serialCtrl.dispose();
    _newAttrKeyCtrl.dispose();
    _newAttrValueCtrl.dispose();
    _attrDisplayCtrl.dispose();
    _unitDisplayCtrl.dispose();
    super.dispose();
  }

  Future<void> _onSave() async {
    if (!_formKey.currentState!.validate()) return;

    final vm = context.read<AssetCreateEditViewModel>();
    final asset = widget.asset;
    final user = context.read<AuthViewModel>().currentUser;
    if (user == null) return;

    // Si el usuario dejó un atributo y valor escritos sin pulsar "Agregar", incorporarlo antes de guardar
    _commitPendingAttributeIfValid();

    // Si se seleccionó una imagen nueva, subirla a la API antes de guardar
    if (_pendingImageBytes != null) {
      setState(() => _imageProcessing = true);
      try {
        final datasource = getIt<AssetRemoteDataSource>();
        final uploadedUrl = await datasource.uploadAssetImage(
          _pendingImageBytes!,
          filename: _pendingImageFilename ?? 'asset.jpg',
        );
        _imageData = uploadedUrl;
        _pendingImageBytes = null;
      } catch (e) {
        if (mounted) {
          setState(() => _imageProcessing = false);
          AppFeedback.showInfo(
            context,
            'Error al subir la imagen al servidor: $e',
          );
        }
        return;
      } finally {
        if (mounted) setState(() => _imageProcessing = false);
      }
    }

    final ok = await vm.save(
      id: asset?.id ?? '',
      name: _nameCtrl.text,
      brand: _brandCtrl.text,
      model: _modelCtrl.text,
      areaId: _areaId,
      stationId: '',
      parentAssetId: _parentAssetId,
      level: _level,
      ancestors: asset?.ancestors ?? const [],
      status: _status,
      dynamicAttributes: _dynamicAttributes,
      imageData: _imageData,
      serial: _level == AssetLevel.equipment ? _serialCtrl.text : null,
      userId: user.userId,
      userName: user.username,
    );

    if (ok && mounted) {
      Navigator.of(context).pop(vm.lastSaved);
    }
  }

  static const int _customAttributeOptionId = -1;

  String? _resolveSelectedAttributeName(List<AssetAttributeDefinition> catalog) {
    if (_selectedAttributeId == null) {
      return catalog.isEmpty ? _newAttrKeyCtrl.text.trim() : null;
    }
    if (_selectedAttributeId == _customAttributeOptionId) {
      return _newAttrKeyCtrl.text.trim();
    }
    for (final attr in catalog) {
      if (attr.id == _selectedAttributeId) return attr.name;
    }
    return null;
  }

  String _composeAttributeValue(String rawValue, String unitCode) {
    final val = rawValue.trim();
    final unit = unitCode.trim();
    if (val.isEmpty || unit.isEmpty) return val;
    final lowerVal = val.toLowerCase();
    final lowerUnit = unit.toLowerCase();
    if (lowerVal.endsWith(' $lowerUnit') || lowerVal == lowerUnit) {
      return val;
    }
    return '$val $unit';
  }

  (String, String) _splitValueAndUnit(
    String rawStored,
    List<UnitOfMeasure> units,
  ) {
    final trimmed = rawStored.trim();
    final sortedUnits = [...units]
      ..sort((a, b) => b.code.length.compareTo(a.code.length));
    for (final u in sortedUnits) {
      final code = u.code.trim();
      if (code.isEmpty) continue;
      if (trimmed.length > code.length &&
          trimmed.toLowerCase().endsWith(' ${code.toLowerCase()}')) {
        final baseVal = trimmed
            .substring(0, trimmed.length - code.length - 1)
            .trim();
        return (baseVal, code);
      }
    }
    return (trimmed, '');
  }

  void _commitPendingAttributeIfValid() {
    final catalog = context.read<AttributeCatalogViewModel>().attributes;
    final key = _resolveSelectedAttributeName(catalog)?.trim() ?? '';
    final rawVal = _newAttrValueCtrl.text.trim();
    if (key.isEmpty || rawVal.isEmpty) return;
    _dynamicAttributes[key] = _composeAttributeValue(rawVal, _selectedUnitCode);
    _newAttrKeyCtrl.clear();
    _newAttrValueCtrl.clear();
  }

  void _onSelectCatalogAttribute(
    int? attrId,
    List<AssetAttributeDefinition> attributes,
    List<UnitOfMeasure> units,
  ) {
    setState(() {
      _selectedAttributeId = attrId;
      if (attrId == null || attrId == _customAttributeOptionId) {
        if (attrId == _customAttributeOptionId) {
          _selectedUnitCode = '';
        }
        return;
      }
      AssetAttributeDefinition? selected;
      for (final a in attributes) {
        if (a.id == attrId) {
          selected = a;
          break;
        }
      }
      if (selected == null) return;

      String nextUnit = '';
      if (selected.defaultUnitCode != null &&
          selected.defaultUnitCode!.trim().isNotEmpty &&
          units.any((u) => u.code == selected!.defaultUnitCode)) {
        nextUnit = selected.defaultUnitCode!;
      } else if (selected.defaultUnitId != null) {
        for (final u in units) {
          if (u.id == selected.defaultUnitId) {
            nextUnit = u.code;
            break;
          }
        }
      }

      // Si el activo ya tiene este atributo cargado, precargar valor y unidad para facilitar edición
      final existingVal = _dynamicAttributes[selected.name]?.toString();
      if (existingVal != null && existingVal.trim().isNotEmpty) {
        final (parsedVal, parsedUnit) = _splitValueAndUnit(existingVal, units);
        _newAttrValueCtrl.text = parsedVal;
        _selectedUnitCode = parsedUnit.isNotEmpty ? parsedUnit : nextUnit;
      } else {
        _selectedUnitCode = nextUnit;
      }
    });
  }

  void _addAttribute() {
    final catalogVm = context.read<AttributeCatalogViewModel>();
    final key = _resolveSelectedAttributeName(catalogVm.attributes)?.trim() ?? '';
    final rawValue = _newAttrValueCtrl.text.trim();

    if (key.isEmpty) {
      AppFeedback.showWarning(
        context,
        'Selecciona un atributo del catálogo o escribe su nombre.',
      );
      return;
    }
    if (rawValue.isEmpty) {
      AppFeedback.showWarning(
        context,
        'Ingresa el valor o especificación para "$key".',
      );
      return;
    }

    final formattedValue = _composeAttributeValue(rawValue, _selectedUnitCode);
    setState(() {
      _dynamicAttributes[key] = formattedValue;
      _newAttrKeyCtrl.clear();
      _newAttrValueCtrl.clear();
      _selectedAttributeId = null;
      _selectedUnitCode = '';
    });
  }

  void _editAttribute(
    String key,
    dynamic currentValue,
    List<AssetAttributeDefinition> attributes,
    List<UnitOfMeasure> units,
  ) {
    final (parsedVal, parsedUnit) = _splitValueAndUnit(
      currentValue?.toString() ?? '',
      units,
    );
    AssetAttributeDefinition? matched;
    for (final a in attributes) {
      if (a.name.toLowerCase() == key.toLowerCase()) {
        matched = a;
        break;
      }
    }

    setState(() {
      if (matched != null) {
        _selectedAttributeId = matched.id;
        _newAttrKeyCtrl.clear();
      } else {
        _selectedAttributeId = attributes.isEmpty
            ? null
            : _customAttributeOptionId;
        _newAttrKeyCtrl.text = key;
      }
      _newAttrValueCtrl.text = parsedVal;
      _selectedUnitCode = units.any((u) => u.code == parsedUnit)
          ? parsedUnit
          : '';
    });
  }

  void _removeAttribute(String key) {
    setState(() {
      _dynamicAttributes.remove(key);
    });
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: _maxImageDimension.toDouble(),
      maxHeight: _maxImageDimension.toDouble(),
      imageQuality: _jpegQuality,
    );
    if (file == null) return;

    setState(() => _imageProcessing = true);
    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _pendingImageBytes = bytes;
        _pendingImageFilename = file.name;
      });
    } catch (e) {
      if (!mounted) return;
      AppFeedback.showInfo(context, 'Error al leer la imagen seleccionada: $e');
    } finally {
      if (mounted) setState(() => _imageProcessing = false);
    }
  }

  void _removeImage() {
    setState(() {
      _imageData = null;
      _pendingImageBytes = null;
      _pendingImageFilename = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AssetCreateEditViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Editar Activo' : 'Crear Activo'),
      ),
      body: SingleChildScrollView(
        child: AppFormShell(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  initialValue: _isEditing
                      ? widget.asset!.id
                      : (vm.previewId ?? 'Generando...'),
                  readOnly: true,
                  decoration: InputDecoration(
                    labelText: 'ID del activo',
                    helperText: _isEditing
                        ? 'El ID no se puede modificar.'
                        : 'Se asigna automáticamente según el área y el padre.',
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre *',
                    hintText: 'Ej: MotorPrincipal-A1',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Obligatorio' : null,
                ),
                const SizedBox(height: 16),
                _BrandSelectorField(controller: _brandCtrl),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _modelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Modelo',
                    hintText: 'Ej: SIMATIC S7-1200',
                  ),
                ),
                // --- Campo Serial (solo equipos raíz) ---
                if (_level == AssetLevel.equipment) ...[
                  const SizedBox(height: 16),
                  _SerialField(
                    controller: _serialCtrl,
                    isEditing: _isEditing,
                    checkState: vm.serialCheckState,
                    conflictAsset: vm.serialConflictAsset,
                    onChanged: (value) => vm.checkSerial(
                      value,
                      excludeAssetId: _isEditing ? widget.asset?.id : null,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: _levelLabel,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: 'Nivel',
                    helperText: 'Se deriva de la jerarquía del activo padre.',
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<AssetStatus>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Estado'),
                  items: [
                    // Solo los estados mantenibles manualmente: `active`/`inactive`.
                    // `deleted` solo lo asigna el gerente al aprobar una baja y
                    // `transferredDeactivated` es un estado de sistema (el detalle
                    // oculta la edición para esos activos).
                    for (final status in AssetStatus.values)
                      if (status == AssetStatus.active ||
                          status == AssetStatus.inactive)
                        DropdownMenuItem(
                          value: status,
                          child: Text(_statusLabels[status] ?? status.name),
                        ),
                  ],
                  onChanged: (status) {
                    if (status != null) {
                      setState(() => _status = status);
                    }
                  },
                ),
                if (_parentAssetId != null) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    initialValue: _parentAssetId,
                    readOnly: true,
                    decoration: const InputDecoration(
                      labelText: 'Activo padre',
                      helperText: 'Este activo pertenece a la jerarquía de:',
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                _ImageSection(
                  imageData: _imageData,
                  pendingBytes: _pendingImageBytes,
                  processing: _imageProcessing,
                  onPick: _pickImage,
                  onRemove: _removeImage,
                ),
                const SizedBox(height: 16),
                _buildTechnicalAttributesSection(context),
                const SizedBox(height: 24),
                if (vm.errorMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      vm.errorMessage,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed:
                      (vm.isLoading ||
                          vm.serialCheckState == SerialCheckState.conflict)
                      ? null
                      : _onSave,
                  child: vm.isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_isEditing ? 'Guardar Cambios' : 'Crear Activo'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Sección de atributos técnicos y unidades conectada al catálogo.
  Widget _buildTechnicalAttributesSection(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final catalogVm = context.watch<AttributeCatalogViewModel>();
    final canManageCatalog = context.watch<AuthViewModel>().hasPermission(
      'catalog.manage',
    );

    final attributes = catalogVm.attributes;
    final units = catalogVm.units;

    final validAttrId =
        _selectedAttributeId == _customAttributeOptionId ||
            (_selectedAttributeId != null &&
                attributes.any((a) => a.id == _selectedAttributeId))
        ? _selectedAttributeId
        : null;
    final validUnitCode = units.any((u) => u.code == _selectedUnitCode)
        ? _selectedUnitCode
        : '';
    final showCustomKeyInput =
        validAttrId == _customAttributeOptionId ||
        (!catalogVm.isLoading && attributes.isEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Atributos técnicos y especificaciones',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_dynamicAttributes.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  AppBadge(
                    label: '${_dynamicAttributes.length}',
                    tone: AppBadgeTone.primary,
                    compact: true,
                  ),
                ],
              ],
            ),
            if (canManageCatalog)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
                onPressed: () =>
                    ManageAttributesDialog.show(context, initialTabIndex: 0),
                icon: const Icon(Icons.tune, size: 16),
                label: const Text('Gestionar catálogo'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Selecciona parámetros del catálogo técnico (potencia, voltaje, presión, etc.) e indica su valor y unidad.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        if (_dynamicAttributes.isNotEmpty) ...[
          Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: AppRadius.allMd,
              border: Border.all(color: appColors.neutralBorder),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _dynamicAttributes.entries.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: appColors.neutralBorder),
                  Builder(
                    builder: (context) {
                      final entry = _dynamicAttributes.entries.elementAt(i);
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.label_outline,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    entry.key,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  AppBadge(
                                    label: '${entry.value}',
                                    tone: AppBadgeTone.neutral,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Editar atributo',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _editAttribute(
                                entry.key,
                                entry.value,
                                attributes,
                                units,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Quitar atributo',
                              icon: Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: appColors.danger,
                              ),
                              onPressed: () => _removeAttribute(entry.key),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: appColors.neutralSurface,
            borderRadius: AppRadius.allMd,
            border: Border.all(color: appColors.neutralBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (catalogVm.isLoading && attributes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Cargando catálogo de atributos y unidades...',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                )
              else if (catalogVm.errorMessage != null &&
                  catalogVm.errorMessage!.isNotEmpty &&
                  attributes.isEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: appColors.warning,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'No se pudo cargar el catálogo técnico. Puedes reintentar o ingresar el atributo manualmente.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            catalogVm.loadAll(forceRefresh: true),
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ] else if (attributes.isNotEmpty) ...[
                Builder(
                  builder: (context) {
                    String attrDisplay = '';
                    if (validAttrId == _customAttributeOptionId) {
                      attrDisplay = 'Otro atributo personalizado...';
                    } else if (validAttrId != null) {
                      for (final attr in attributes) {
                        if (attr.id == validAttrId) {
                          attrDisplay = attr.displayName;
                          break;
                        }
                      }
                    }
                    if (_attrDisplayCtrl.text != attrDisplay) {
                      _attrDisplayCtrl.value = TextEditingValue(
                        text: attrDisplay,
                      );
                    }

                    return TextField(
                      key: const ValueKey('asset_attr_catalog_dropdown'),
                      controller: _attrDisplayCtrl,
                      readOnly: true,
                      mouseCursor: SystemMouseCursors.click,
                      onTap: () async {
                        final picked = await _AttributeSearchDialog.show(
                          context,
                          attributes: attributes,
                          selectedId: validAttrId,
                          assignedKeys: _dynamicAttributes.keys.toSet(),
                          customOptionId: _customAttributeOptionId,
                        );
                        if (picked != null) {
                          _onSelectCatalogAttribute(picked, attributes, units);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Atributo del catálogo',
                        hintText:
                            'Buscar y seleccionar atributo (Ej: Potencia, Voltaje...)',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixIcon: const Icon(
                          Icons.list_alt_outlined,
                          size: 20,
                        ),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (validAttrId != null)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Limpiar selección',
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  setState(() {
                                    _selectedAttributeId = null;
                                    _selectedUnitCode = '';
                                    _newAttrKeyCtrl.clear();
                                  });
                                },
                              ),
                            const Padding(
                              padding: EdgeInsets.only(right: 10),
                              child: Icon(Icons.search, size: 19),
                            ),
                          ],
                        ),
                        isDense: true,
                      ),
                    );
                  },
                ),
              ],
              if (showCustomKeyInput) ...[
                if (attributes.isNotEmpty) const SizedBox(height: 10),
                TextField(
                  controller: _newAttrKeyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del atributo',
                    hintText: 'Ej: Factor de servicio',
                    prefixIcon: Icon(Icons.edit_note_outlined, size: 20),
                    isDense: true,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 500;

                  final valueField = TextField(
                    key: const ValueKey('asset_attr_value_input'),
                    controller: _newAttrValueCtrl,
                    onSubmitted: (_) => _addAttribute(),
                    decoration: InputDecoration(
                      labelText: 'Valor / Especificación',
                      hintText: validUnitCode.isNotEmpty
                          ? 'Ej: 150'
                          : 'Ej: Trifásico (3F)',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      isDense: true,
                    ),
                  );

                  String unitDisplay = 'Sin unidad';
                  if (validUnitCode.isNotEmpty) {
                    for (final u in units) {
                      if (u.code == validUnitCode) {
                        unitDisplay = '${u.code} (${u.name})';
                        break;
                      }
                    }
                  }
                  if (_unitDisplayCtrl.text != unitDisplay) {
                    _unitDisplayCtrl.value = TextEditingValue(
                      text: unitDisplay,
                    );
                  }

                  final unitField = TextField(
                    key: const ValueKey('asset_attr_unit_dropdown'),
                    controller: _unitDisplayCtrl,
                    readOnly: true,
                    mouseCursor: SystemMouseCursors.click,
                    onTap: () async {
                      final pickedUnit = await _UnitSearchDialog.show(
                        context,
                        units: units,
                        selectedCode: validUnitCode,
                      );
                      if (pickedUnit != null) {
                        setState(() => _selectedUnitCode = pickedUnit);
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Unidad',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      suffixIcon: Icon(Icons.search, size: 18),
                      isDense: true,
                    ),
                  );

                  final addButton = FilledButton.icon(
                    key: const ValueKey('asset_attr_add_button'),
                    onPressed: _addAttribute,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Agregar'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(110, 44),
                    ),
                  );

                  if (isNarrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        valueField,
                        if (units.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          unitField,
                        ],
                        const SizedBox(height: 10),
                        addButton,
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(flex: 4, child: valueField),
                      if (units.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(flex: 4, child: unitField),
                      ],
                      const SizedBox(width: 8),
                      addButton,
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ImageSection extends StatelessWidget {
  const _ImageSection({
    required this.imageData,
    required this.pendingBytes,
    required this.processing,
    required this.onPick,
    required this.onRemove,
  });

  final String? imageData;
  final Uint8List? pendingBytes;
  final bool processing;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Imagen del activo', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (processing)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (pendingBytes != null) ...[
          ClipRRect(
            borderRadius: AppRadius.allMd,
            child: Image.memory(
              pendingBytes!,
              height: 180,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onPick,
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: const Text('Cambiar imagen'),
              ),
              TextButton.icon(
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Quitar'),
              ),
            ],
          ),
        ] else if (imageData != null && imageData!.trim().isNotEmpty) ...[
          ClipRRect(
            borderRadius: AppRadius.allMd,
            child: AssetImageWidget(
              imageData: imageData,
              height: 180,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onPick,
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: const Text('Cambiar imagen'),
              ),
              TextButton.icon(
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Quitar'),
              ),
            ],
          ),
        ] else
          OutlinedButton.icon(
            onPressed: onPick,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Seleccionar imagen'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          'La imagen se almacena en el servidor y se asocia al activo de forma optimizada.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Campo de número de serie con verificación en tiempo real.
///
/// Muestra debajo del campo el estado de la consulta:
/// - Spinner   → consultando Firestore
/// - ✅ Verde  → serial disponible
/// - Rojo   → BLOQUEADO: muestra ID, nombre y área del activo conflictivo
/// En modo edición el campo es de solo lectura (el serial es inmutable).
class _SerialField extends StatelessWidget {
  const _SerialField({
    required this.controller,
    required this.isEditing,
    required this.checkState,
    required this.conflictAsset,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool isEditing;
  final SerialCheckState checkState;
  final Asset? conflictAsset;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final suffixIcon = switch (checkState) {
      SerialCheckState.checking => const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      SerialCheckState.available => Icon(
        Icons.check_circle_outline,
        color: colors.primary,
        size: 22,
      ),
      SerialCheckState.conflict => Icon(
        Icons.block,
        color: colors.error,
        size: 22,
      ),
      SerialCheckState.idle => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: controller,
          onChanged: onChanged,
          decoration: InputDecoration(
            labelText: 'N° de Serie (opcional)',
            hintText: 'Ej: SN-2023-00142',
            helperText: 'Tal como aparece en la placa física del equipo.',
            suffixIcon: suffixIcon,
          ),
        ),
        if (checkState == SerialCheckState.available) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              const SizedBox(width: 4),
              Icon(Icons.check_circle, color: colors.primary, size: 16),
              const SizedBox(width: 6),
              Text(
                'Serial disponible',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ],
        if (checkState == SerialCheckState.conflict &&
            conflictAsset != null) ...[
          const SizedBox(height: 6),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.errorContainer.withValues(alpha: 0.5),
              borderRadius: AppRadius.allMd,
              border: Border.all(color: colors.error),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.block, color: colors.error, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Número de serie no disponible',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.error,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Este serial ya pertenece al equipo:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${conflictAsset!.id} — ${conflictAsset!.name}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.onErrorContainer,
                  ),
                ),
                Text(
                  'Área actual: ${conflictAsset!.areaId}'
                  '${conflictAsset!.status != AssetStatus.active ? " (${conflictAsset!.status.name})" : ""}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Para mantener la integridad del inventario de Grupo MACSA, no se permite registrar equipos con números de serie duplicados.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BrandSelectorField extends StatefulWidget {
  const _BrandSelectorField({required this.controller});

  final TextEditingController controller;

  @override
  State<_BrandSelectorField> createState() => _BrandSelectorFieldState();
}

class _BrandSelectorFieldState extends State<_BrandSelectorField> {
  @override
  Widget build(BuildContext context) {
    final catalogVm = context.watch<AttributeCatalogViewModel>();
    final brandNames = catalogVm.brands.map((b) => b.name).toList();

    return Autocomplete<String>(
      initialValue: TextEditingValue(text: widget.controller.text),
      optionsBuilder: (TextEditingValue textEditingValue) {
        if (textEditingValue.text.isEmpty) {
          return brandNames;
        }
        final q = textEditingValue.text.toLowerCase();
        return brandNames.where((name) => name.toLowerCase().contains(q));
      },
      onSelected: (String selection) {
        widget.controller.text = selection;
      },
      fieldViewBuilder:
          (
            BuildContext context,
            TextEditingController textEditingController,
            FocusNode focusNode,
            VoidCallback onFieldSubmitted,
          ) {
            return TextFormField(
              controller: textEditingController,
              focusNode: focusNode,
              onChanged: (val) {
                widget.controller.text = val;
              },
              decoration: InputDecoration(
                labelText: 'Marca',
                hintText: 'Seleccionar o escribir marca (Ej: Siemens)',
                prefixIcon: const Icon(Icons.verified_outlined, size: 20),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (textEditingController.text.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        tooltip: 'Limpiar marca',
                        onPressed: () {
                          textEditingController.clear();
                          widget.controller.clear();
                          setState(() {});
                        },
                      ),
                    if (context.watch<AuthViewModel>().hasPermission(
                      'catalog.manage',
                    ))
                      IconButton(
                        icon: const Icon(Icons.tune, size: 18),
                        tooltip: 'Catálogo de Marcas',
                        onPressed: () => ManageAttributesDialog.show(
                          context,
                          initialTabIndex: 2,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
    );
  }
}

/// Diálogo modal con buscador en tiempo real para seleccionar un Atributo Técnico.
class _AttributeSearchDialog extends StatefulWidget {
  const _AttributeSearchDialog({
    required this.attributes,
    required this.selectedId,
    required this.assignedKeys,
    required this.customOptionId,
  });

  final List<AssetAttributeDefinition> attributes;
  final int? selectedId;
  final Set<String> assignedKeys;
  final int customOptionId;

  static Future<int?> show(
    BuildContext context, {
    required List<AssetAttributeDefinition> attributes,
    required int? selectedId,
    required Set<String> assignedKeys,
    required int customOptionId,
  }) {
    return showDialog<int>(
      context: context,
      builder: (_) => _AttributeSearchDialog(
        attributes: attributes,
        selectedId: selectedId,
        assignedKeys: assignedKeys,
        customOptionId: customOptionId,
      ),
    );
  }

  @override
  State<_AttributeSearchDialog> createState() => _AttributeSearchDialogState();
}

class _AttributeSearchDialogState extends State<_AttributeSearchDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      setState(() => _query = _searchCtrl.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final media = MediaQuery.of(context);
    final availableHeight = math.max(
      260.0,
      (media.size.height - media.viewInsets.bottom) * 0.85,
    );

    final filtered = widget.attributes.where((a) {
      if (_query.isEmpty) return true;
      final name = a.name.toLowerCase();
      final unit = (a.defaultUnitCode ?? '').toLowerCase();
      final desc = (a.description ?? '').toLowerCase();
      return name.contains(_query) ||
          unit.contains(_query) ||
          desc.contains(_query);
    }).toList();

    final isCustomSelected = widget.selectedId == widget.customOptionId;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.allLg),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: math.min(540.0, availableHeight),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Icon(
                    Icons.list_alt_outlined,
                    size: 22,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Seleccionar Atributo Técnico',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: appColors.neutralBorder),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: TextField(
                key: const ValueKey('attr_catalog_search_input'),
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre o unidad (ej: Potencia, kW)...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => _searchCtrl.clear(),
                        )
                      : null,
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off,
                              size: 34,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No se encontraron atributos para "$_query".',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: appColors.neutralBorder),
                      itemBuilder: (context, index) {
                        final attr = filtered[index];
                        final isSelected = widget.selectedId == attr.id;
                        final isAssigned = widget.assignedKeys.contains(
                          attr.name,
                        );
                        return InkWell(
                          onTap: () => Navigator.of(context).pop(attr.id),
                          child: Container(
                            color: isSelected
                                ? theme.colorScheme.primary.withValues(
                                    alpha: 0.08,
                                  )
                                : Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        attr.name,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              fontWeight: isSelected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: isSelected
                                                  ? theme.colorScheme.primary
                                                  : null,
                                            ),
                                      ),
                                      if (attr.description != null &&
                                          attr.description!
                                              .trim()
                                              .isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          attr.description!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (attr.defaultUnitCode != null &&
                                    attr.defaultUnitCode!.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  AppBadge(
                                    label: attr.defaultUnitCode!,
                                    tone: AppBadgeTone.neutral,
                                    compact: true,
                                  ),
                                ],
                                if (isAssigned) ...[
                                  const SizedBox(width: 6),
                                  const AppBadge(
                                    label: 'Asignado',
                                    tone: AppBadgeTone.primary,
                                    compact: true,
                                  ),
                                ],
                                if (isSelected) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.check_circle,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Divider(height: 1, color: appColors.neutralBorder),
            InkWell(
              onTap: () => Navigator.of(context).pop(widget.customOptionId),
              child: Container(
                color: isCustomSelected
                    ? theme.colorScheme.primary.withValues(alpha: 0.08)
                    : appColors.neutralSurface,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.edit_note_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Otro atributo personalizado...',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    if (isCustomSelected)
                      Icon(
                        Icons.check_circle,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Diálogo modal con buscador en tiempo real para seleccionar Unidad de Medida.
class _UnitSearchDialog extends StatefulWidget {
  const _UnitSearchDialog({
    required this.units,
    required this.selectedCode,
  });

  final List<UnitOfMeasure> units;
  final String selectedCode;

  static Future<String?> show(
    BuildContext context, {
    required List<UnitOfMeasure> units,
    required String selectedCode,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => _UnitSearchDialog(
        units: units,
        selectedCode: selectedCode,
      ),
    );
  }

  @override
  State<_UnitSearchDialog> createState() => _UnitSearchDialogState();
}

class _UnitSearchDialogState extends State<_UnitSearchDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      setState(() => _query = _searchCtrl.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final media = MediaQuery.of(context);
    final availableHeight = math.max(
      260.0,
      (media.size.height - media.viewInsets.bottom) * 0.85,
    );

    final filtered = widget.units.where((u) {
      if (_query.isEmpty) return true;
      return u.code.toLowerCase().contains(_query) ||
          u.name.toLowerCase().contains(_query);
    }).toList();

    final isNoneSelected = widget.selectedCode.isEmpty;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.allLg),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: math.min(520.0, availableHeight),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Icon(
                    Icons.straighten_outlined,
                    size: 22,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Seleccionar Unidad de Medida',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: appColors.neutralBorder),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: TextField(
                key: const ValueKey('unit_catalog_search_input'),
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Buscar símbolo o nombre (ej: kW, PSI, °C)...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => _searchCtrl.clear(),
                        )
                      : null,
                  isDense: true,
                ),
              ),
            ),
            if (_query.isEmpty) ...[
              InkWell(
                onTap: () => Navigator.of(context).pop(''),
                child: Container(
                  color: isNoneSelected
                      ? theme.colorScheme.primary.withValues(alpha: 0.08)
                      : Colors.transparent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Sin unidad',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: isNoneSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isNoneSelected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (isNoneSelected)
                        Icon(
                          Icons.check_circle,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: appColors.neutralBorder),
            ],
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No se encontraron unidades para "$_query".',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: appColors.neutralBorder),
                      itemBuilder: (context, index) {
                        final unit = filtered[index];
                        final isSelected = widget.selectedCode == unit.code;
                        return InkWell(
                          onTap: () => Navigator.of(context).pop(unit.code),
                          child: Container(
                            color: isSelected
                                ? theme.colorScheme.primary.withValues(
                                    alpha: 0.08,
                                  )
                                : Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                AppBadge(
                                  label: unit.code,
                                  tone: isSelected
                                      ? AppBadgeTone.primary
                                      : AppBadgeTone.neutral,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    unit.name,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  Icon(
                                    Icons.check_circle,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                              ],
                            ),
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

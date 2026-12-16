import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';
import 'package:macsapractica/app/widgets/app_feedback.dart';
import 'package:provider/provider.dart';

import '../../../../core/utils/upper_case_formatter.dart';
import 'package:macsapractica/app/di/get_it.dart';
import '../viewmodels/area_create_edit_viewmodel.dart';

class AreaCreateView extends StatelessWidget {
  const AreaCreateView({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AreaCreateEditViewModel>(
      create: (_) => getIt<AreaCreateEditViewModel>(),
      child: const _AreaForm(),
    );
  }
}

class _AreaForm extends StatefulWidget {
  const _AreaForm();

  @override
  State<_AreaForm> createState() => _AreaFormState();
}

class _AreaFormState extends State<_AreaForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _costCenterCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _costCenterCtrl = TextEditingController();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AreaCreateEditViewModel>().loadPreviewId();
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _costCenterCtrl.dispose();
    super.dispose();
  }

  Future<void> _onSave() async {
    if (!_formKey.currentState!.validate()) return;

    final vm = context.read<AreaCreateEditViewModel>();
    final formattedName = _nameCtrl.text.trim().toUpperCase();
    final formattedCC = _costCenterCtrl.text.trim().toUpperCase();

    final ok = await vm.save(name: formattedName, costCenter: formattedCC);

    if (ok && mounted) {
      AppFeedback.showSuccess(
        context,
        'Área "$formattedName" creada exitosamente.',
      );
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final appColors = context.appColors;
    final vm = context.watch<AreaCreateEditViewModel>();
    final currentPreview = vm.previewId ?? 'A...';

    final isMobile = MediaQuery.sizeOf(context).width < 500;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Nueva Área / Centro de Costo'),
        centerTitle: false,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 12 : 20,
              vertical: 20,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: AppRadius.allLg,
                  side: BorderSide(color: appColors.neutralBorder),
                ),
                color: appColors.surfaceCard,
                child: Padding(
                  padding: EdgeInsets.all(isMobile ? 16 : 28),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Encabezado con Icono Ejecutivo
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.12),
                                borderRadius: AppRadius.allLg,
                              ),
                              child: Icon(
                                Icons.domain_add_rounded,
                                size: 28,
                                color: colors.primary,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Registro de Área Operativa',
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: colors.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Define una nueva ubicación o planta para organizar activos, mantenimientos y órdenes de trabajo.',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: colors.onSurfaceVariant,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // Tarjeta de Código Asignado Automáticamente
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            borderRadius: AppRadius.allMd,
                            border: Border.all(
                              color: colors.outlineVariant.withValues(
                                alpha: 0.5,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.tag,
                                size: 20,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Código de Área (ID Secuencial)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      currentPreview,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: colors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: appColors.successContainer,
                                  borderRadius: AppRadius.allSm,
                                ),
                                child: Text(
                                  'Automático',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: appColors.success,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Campo 1: Nombre de Área
                        TextFormField(
                          controller: _nameCtrl,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [UpperCaseTextFormatter()],
                          decoration: InputDecoration(
                            labelText: 'Nombre del Área o Planta *',
                            hintText:
                                'Ej: PLANTA DE ENVASADO, CALDERAS, RECEPCIÓN',
                            prefixIcon: const Icon(
                              Icons.business_outlined,
                              size: 20,
                            ),
                            filled: true,
                            fillColor: appColors.neutralSurface,
                            border: OutlineInputBorder(
                              borderRadius: AppRadius.allMd,
                            ),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'El nombre del área es obligatorio.';
                            }
                            if (v.trim().length < 3) {
                              return 'El nombre debe tener al menos 3 caracteres.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 18),

                        // Campo 2: Centro de Costo
                        TextFormField(
                          controller: _costCenterCtrl,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [UpperCaseTextFormatter()],
                          decoration: InputDecoration(
                            labelText: 'Centro de Costo (CC) *',
                            hintText: 'Ej: CC-50 o 50',
                            prefixIcon: const Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 20,
                            ),
                            helperText:
                                'Se formateará automáticamente como CC-XX.',
                            filled: true,
                            fillColor: appColors.neutralSurface,
                            border: OutlineInputBorder(
                              borderRadius: AppRadius.allMd,
                            ),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'El centro de costo es obligatorio.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 24),

                        if (vm.errorMessage.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: appColors.dangerContainer,
                              borderRadius: AppRadius.allMd,
                              border: Border.all(
                                color: appColors.danger.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline,
                                  size: 20,
                                  color: appColors.danger,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    vm.errorMessage,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: appColors.onDangerContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // Botones de Acción
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final cancelBtn = ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 46),
                              child: OutlinedButton(
                                onPressed: vm.isLoading
                                    ? null
                                    : () => Navigator.of(context).pop(),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: AppRadius.allMd,
                                  ),
                                ),
                                child: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('Cancelar'),
                                ),
                              ),
                            );
                            final saveBtn = ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 46),
                              child: FilledButton.icon(
                                onPressed: vm.isLoading ? null : _onSave,
                                icon: vm.isLoading
                                    ? SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: colors.onPrimary,
                                        ),
                                      )
                                    : const Icon(Icons.check, size: 18),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    vm.isLoading
                                        ? 'Guardando...'
                                        : 'Crear Área',
                                  ),
                                ),
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: AppRadius.allMd,
                                  ),
                                ),
                              ),
                            );

                            if (constraints.maxWidth < 260) {
                              return Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                alignment: WrapAlignment.end,
                                children: [
                                  SizedBox(
                                    width: constraints.maxWidth,
                                    child: saveBtn,
                                  ),
                                  SizedBox(
                                    width: constraints.maxWidth,
                                    child: cancelBtn,
                                  ),
                                ],
                              );
                            }

                            return Row(
                              children: [
                                Expanded(child: cancelBtn),
                                const SizedBox(width: 12),
                                Expanded(flex: 2, child: saveBtn),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

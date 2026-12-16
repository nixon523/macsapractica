import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';
import '../../../domain/entities/asset.dart';
import 'asset_image_widget.dart';

class AssetCardWidget extends StatelessWidget {
  const AssetCardWidget({
    super.key,
    required this.asset,
    this.onTap,
    this.onEdit,
    this.isHierarchicalView = true,
  });

  final Asset asset;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final bool isHierarchicalView;

  int get _depth => switch (asset.level) {
    AssetLevel.equipment => 0,
    AssetLevel.subEquipment => 1,
    AssetLevel.part => 2,
    AssetLevel.subPart => 3,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final appColors = context.appColors;
    final imageData = asset.imageData;
    final depth = _depth;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    // Indentación proporcional y compacta para no saturar en móviles
    final indentWidth = depth == 0
        ? 0.0
        : (isMobile ? depth * 16.0 + 2.0 : depth * 20.0);

    // Paleta sobria de nivel jerárquico (Equipo destacado en primario, subniveles neutrales)
    final (levelColor, levelBg, levelLabel) = switch (asset.level) {
      AssetLevel.equipment => (
        colors.primary,
        appColors.infoContainer,
        'Equipo',
      ),
      AssetLevel.subEquipment => (
        appColors.textSecondary,
        appColors.surfaceElevated,
        'Sub-equipo',
      ),
      AssetLevel.part => (
        appColors.textSecondary,
        appColors.surfaceElevated,
        'Parte',
      ),
      AssetLevel.subPart => (
        appColors.textSecondary,
        appColors.surfaceElevated,
        'Sub-parte',
      ),
    };

    // Subtítulo inteligente: sólo muestra datos reales si existen
    final brandModel = [
      if (asset.brand != null &&
          asset.brand!.trim().isNotEmpty &&
          asset.brand != '—')
        asset.brand!.trim(),
      if (asset.model != null &&
          asset.model!.trim().isNotEmpty &&
          asset.model != '—')
        asset.model!.trim(),
    ].join(' · ');

    final hasSerial = asset.serial != null && asset.serial!.trim().isNotEmpty;
    final hasSubtitle = hasSerial || brandModel.isNotEmpty;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 6 : 12,
        vertical: depth == 0 ? 3 : 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Conector sutil de árbol jerárquico
          if (depth > 0) ...[
            Container(
              width: indentWidth,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 2),
              child: Icon(
                Icons.subdirectory_arrow_right_rounded,
                size: isMobile ? 14 : 16,
                color: appColors.textMuted,
              ),
            ),
          ],

          // Tarjeta del Activo
          Expanded(
            child: Material(
              color: appColors.surfaceCard,
              elevation: depth == 0 ? 0.5 : 0,
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.allMd,
                side: BorderSide(
                  color: depth == 0
                      ? appColors.borderStrong
                      : appColors.neutralBorder,
                  width: depth == 0 ? 1.0 : 0.8,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                borderRadius: AppRadius.allMd,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 8 : 12,
                    vertical: isMobile ? 8 : 10,
                  ),
                  child: Row(
                    children: [
                      // Miniatura (solo si hay imagen cargada)
                      if (imageData != null && imageData.trim().isNotEmpty) ...[
                        AssetImageWidget(
                          imageData: imageData,
                          width: depth == 0 ? 36 : (isMobile ? 28 : 30),
                          height: depth == 0 ? 36 : (isMobile ? 28 : 30),
                        ),
                        const SizedBox(width: 10),
                      ],

                      // Título y datos esenciales
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${asset.id} ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontFamily: 'monospace',
                                      fontSize: depth == 0
                                          ? 13.5
                                          : (isMobile ? 12 : 12.5),
                                      color: appColors.textPrimary,
                                    ),
                                  ),
                                  TextSpan(
                                    text: '— ${asset.name}',
                                    style: TextStyle(
                                      fontWeight: depth == 0
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      fontSize: depth == 0
                                          ? 13.5
                                          : (isMobile ? 12 : 12.5),
                                      color: appColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),

                            if (hasSubtitle) ...[
                              const SizedBox(height: 3),
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 2,
                                children: [
                                  if (hasSerial)
                                    Text(
                                      asset.serial!,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: colors.secondary,
                                      ),
                                    ),
                                  if (brandModel.isNotEmpty)
                                    Text(
                                      brandModel,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: appColors.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            if (isMobile) ...[
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: levelBg,
                                      borderRadius: AppRadius.allSm,
                                      border: Border.all(
                                        color: levelColor.withValues(
                                          alpha: 0.25,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      levelLabel,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: levelColor,
                                      ),
                                    ),
                                  ),
                                  if (!asset.isActive)
                                    _StatusChip(status: asset.status),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(width: 8),

                      // Badges y Acciones en el lateral derecho
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isMobile) ...[
                            // Badge de Nivel con color de activo en la derecha
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: levelBg,
                                borderRadius: AppRadius.allSm,
                                border: Border.all(
                                  color: levelColor.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Text(
                                levelLabel,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ).copyWith(color: levelColor),
                              ),
                            ),

                            if (!asset.isActive) ...[
                              const SizedBox(width: 4),
                              _StatusChip(status: asset.status),
                            ],
                          ],

                          if (onEdit != null) ...[
                            if (!isMobile) const SizedBox(width: 2),
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              tooltip: 'Editar activo',
                              onPressed: onEdit,
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              color: appColors.textMuted,
                            ),
                          ],

                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: appColors.textMuted,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final AssetStatus status;

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;
    final (color, label) = switch (status) {
      AssetStatus.active => (appColors.success, 'Activo'),
      AssetStatus.transferredDeactivated => (
        appColors.warning,
        'Traspasado',
      ),
      AssetStatus.inactive => (appColors.danger, 'Inactivo'),
      AssetStatus.deleted => (appColors.textMuted, 'Eliminado'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: AppRadius.allSm,
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          color: color,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

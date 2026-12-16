import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:macsapractica/app/theme/app_colors.dart';
import 'package:macsapractica/app/theme/app_radius.dart';

import '../../../domain/entities/area.dart';

/// Diálogo modal con buscador en tiempo real para selección de Área.
class AreaSearchDialog extends StatefulWidget {
  const AreaSearchDialog({super.key, required this.areas, this.currentAreaId});

  final List<Area> areas;
  final String? currentAreaId;

  /// Abre el diálogo modal y retorna el ID del área seleccionada (o null para 'Todas las Áreas').
  static Future<String?> show(
    BuildContext context, {
    required List<Area> areas,
    String? currentAreaId,
  }) {
    return showDialog<String?>(
      context: context,
      builder: (_) =>
          AreaSearchDialog(areas: areas, currentAreaId: currentAreaId),
    );
  }

  @override
  State<AreaSearchDialog> createState() => _AreaSearchDialogState();
}

class _AreaSearchDialogState extends State<AreaSearchDialog> {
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
    final filtered = widget.areas.where((a) {
      if (_query.isEmpty) return true;
      final name = a.name.toLowerCase();
      final id = a.id.toLowerCase();
      final costCenter = a.costCenter.toLowerCase();
      return name.contains(_query) ||
          id.contains(_query) ||
          costCenter.contains(_query);
    }).toList();

    final theme = Theme.of(context);
    final appColors = context.appColors;
    final primary = theme.colorScheme.primary;
    final media = MediaQuery.of(context);
    final availableHeight = math.max(
      240.0,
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
          maxWidth: 480,
          maxHeight: math.min(560.0, availableHeight),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cabecera
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.apartment_outlined,
                          size: 22,
                          color: primary,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'Seleccionar Área',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: appColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Cerrar',
                    onPressed: () =>
                        Navigator.of(context).pop(widget.currentAreaId),
                  ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: appColors.neutralBorder),

            // Campo de búsqueda en vivo
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre, código o centro de costo...',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: appColors.textMuted,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    size: 20,
                    color: appColors.textMuted,
                  ),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => _searchCtrl.clear(),
                        )
                      : null,
                  filled: true,
                  fillColor: appColors.neutralSurface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.allMd,
                    borderSide: BorderSide(color: appColors.borderStrong),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: AppRadius.allMd,
                    borderSide: BorderSide(color: appColors.neutralBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: AppRadius.allMd,
                    borderSide: BorderSide(
                      color: primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),

            // Opción: Todas las Áreas
            if (_query.isEmpty) ...[
              InkWell(
                onTap: () => Navigator.of(context).pop(''),
                child: Container(
                  color:
                      widget.currentAreaId == null ||
                          widget.currentAreaId!.isEmpty
                      ? appColors.infoContainer
                      : Colors.transparent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: appColors.infoContainer,
                          borderRadius: AppRadius.allSm,
                        ),
                        child: Icon(
                          Icons.domain_outlined,
                          size: 18,
                          color: primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Todas las Áreas',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: appColors.textPrimary,
                              ),
                            ),
                            Text(
                              'Consolidado de toda la planta',
                              style: TextStyle(
                                fontSize: 11,
                                color: appColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.currentAreaId == null ||
                          widget.currentAreaId!.isEmpty)
                        Icon(
                          Icons.check_circle,
                          size: 18,
                          color: primary,
                        ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, thickness: 1, color: appColors.neutralBorder),
            ],

            // Lista filtrada de áreas
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off,
                              size: 36,
                              color: appColors.textMuted,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No se encontró ningún área con "$_query"',
                              style: TextStyle(
                                fontSize: 13,
                                color: appColors.textMuted,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (context, index) => Divider(
                        height: 1,
                        thickness: 1,
                        color: appColors.neutralBorder,
                      ),
                      itemBuilder: (context, index) {
                        final area = filtered[index];
                        final isSelected = widget.currentAreaId == area.id;

                        return InkWell(
                          onTap: () => Navigator.of(context).pop(area.id),
                          child: Container(
                            color: isSelected
                                ? appColors.infoContainer
                                : Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: appColors.surfaceElevated,
                                    borderRadius: AppRadius.allSm,
                                    border: Border.all(
                                      color: appColors.neutralBorder,
                                    ),
                                  ),
                                  child: Text(
                                    area.id,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: appColors.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    area.name,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? primary
                                          : appColors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: appColors.surfaceElevated,
                                    borderRadius: AppRadius.allSm,
                                  ),
                                  child: Text(
                                    '${area.assetCounter} eq.',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: appColors.textMuted,
                                    ),
                                  ),
                                ),
                                if (isSelected) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.check_circle,
                                    size: 18,
                                    color: primary,
                                  ),
                                ],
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

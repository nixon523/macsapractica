import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../../app/di/get_it.dart';
import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_radius.dart';
import '../../../../../app/widgets/app_feedback.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/network/api_endpoints.dart';
import '../../../../../core/network/session_manager.dart';
import '../../../domain/entities/app_version_info.dart';
import '../../viewmodels/app_update_viewmodel.dart';

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.versionInfo,
    required this.currentVersion,
    required this.viewModel,
  });

  final AppVersionInfo versionInfo;
  final String currentVersion;
  final AppUpdateViewModel viewModel;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _isDownloading = false;
  double _progress = 0.0;
  int _receivedBytes = 0;
  int _totalBytes = -1;
  bool _isCompleted = false;
  String? _errorMessage;
  String? _downloadedFilePath;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  Future<void> _startDownload() async {
    setState(() {
      _isDownloading = true;
      _progress = 0.0;
      _receivedBytes = 0;
      _totalBytes = -1;
      _errorMessage = null;
      _isCompleted = false;
    });

    try {
      final apiClient = getIt<ApiClient>();
      final fullUrl = apiClient.resolveImageUrl(ApiEndpoints.downloadApk);
      final uri = Uri.parse(fullUrl);

      final request = http.Request('GET', uri);
      final token = SessionManager.instance.token;
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }

      final client = http.Client();
      final streamedResponse = await client.send(request);

      if (streamedResponse.statusCode != 200) {
        throw Exception('El servidor respondió con código ${streamedResponse.statusCode}');
      }

      final total = streamedResponse.contentLength ?? 0;
      if (mounted) {
        setState(() {
          _totalBytes = total;
        });
      }

      final tempDir = await getTemporaryDirectory();
      final filePath = '${tempDir.path}/app-release.apk';
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }

      final sink = file.openWrite();
      int received = 0;

      await for (final chunk in streamedResponse.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted) {
          setState(() {
            _receivedBytes = received;
            if (total > 0) {
              _progress = (received / total).clamp(0.0, 1.0);
            }
          });
        }
      }

      await sink.flush();
      await sink.close();
      client.close();

      if (mounted) {
        setState(() {
          _isDownloading = false;
          _isCompleted = true;
          _downloadedFilePath = filePath;
        });
        await _installApk(filePath);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _errorMessage = 'Error en la descarga: $e';
        });
      }
    }
  }

  Future<void> _installApk(String filePath) async {
    try {
      final result = await OpenFilex.open(
        filePath,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done && mounted) {
        AppFeedback.showInfo(
          context,
          result.message.isNotEmpty
              ? result.message
              : 'Abriendo instalador del sistema...',
        );
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(context, 'Error al abrir instalador: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMandatory = widget.versionInfo.mandatory;
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final media = MediaQuery.of(context);
    final isCompact = media.size.width < 360;
    final availableHeight =
        (media.size.height - media.viewInsets.bottom).clamp(240.0, double.infinity);

    return PopScope(
      canPop: !isMandatory && !_isDownloading,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        backgroundColor: theme.colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.allLg,
          side: BorderSide(color: appColors.neutralBorder),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: availableHeight * 0.85,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.all(isCompact ? 18 : 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: _isCompleted
                            ? appColors.successContainer
                            : isMandatory
                                ? appColors.warningContainer
                                : appColors.infoContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isCompleted
                            ? Icons.check_circle_outline
                            : isMandatory
                                ? Icons.system_security_update_warning
                                : Icons.system_update,
                        size: 32,
                        color: _isCompleted
                            ? appColors.success
                            : isMandatory
                                ? appColors.warning
                                : theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _isCompleted
                        ? 'Descarga Completada'
                        : isMandatory
                            ? 'Actualización Obligatoria'
                            : 'Nueva Versión Disponible',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _isCompleted
                        ? 'El instalador de la versión ${widget.versionInfo.version} está listo en tu dispositivo.'
                        : _isDownloading
                            ? 'Descargando actualización directamente desde el servidor...'
                            : isMandatory
                                ? 'Para continuar utilizando la aplicación en Android, es necesario instalar la última versión requerida.'
                                : 'Hay una nueva versión de la aplicación disponible para tu dispositivo Android.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 14,
                    ),
                    decoration: BoxDecoration(
                      color: appColors.neutralSurface,
                      borderRadius: AppRadius.allMd,
                      border: Border.all(color: appColors.neutralBorder),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Versión Actual',
                                style: theme.textTheme.labelSmall,
                              ),
                              Text(
                                widget.currentVersion,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.arrow_forward,
                            size: 18,
                            color: theme.textTheme.bodySmall?.color,
                          ),
                        ),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Nueva Versión',
                                style: theme.textTheme.labelSmall,
                              ),
                              Text(
                                widget.versionInfo.version,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: _isCompleted
                                      ? appColors.success
                                      : theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_isDownloading) ...[
                    const SizedBox(height: 20),
                    ClipRRect(
                      borderRadius: AppRadius.allMd,
                      child: LinearProgressIndicator(
                        value: _totalBytes > 0 ? _progress : null,
                        minHeight: 8,
                        backgroundColor: appColors.neutralBorder,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _totalBytes > 0
                              ? '${(_progress * 100).toInt()}%'
                              : 'Descargando...',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            _totalBytes > 0
                                ? '${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}'
                                : _formatBytes(_receivedBytes),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: appColors.dangerContainer,
                        borderRadius: AppRadius.allMd,
                        border: Border.all(
                          color: appColors.danger.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 18,
                            color: appColors.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                fontSize: 12,
                                color: appColors.onDangerContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (_isCompleted) ...[
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: appColors.success,
                          foregroundColor: appColors.onSuccess,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onPressed: _downloadedFilePath != null
                            ? () => _installApk(_downloadedFilePath!)
                            : null,
                        icon: const Icon(Icons.install_mobile, size: 20),
                        label: const Text('Instalar Actualización'),
                      ),
                    ),
                  ] else if (_isDownloading) ...[
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onPressed: null,
                        icon: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.colorScheme.onSurface
                                .withValues(alpha: 0.38),
                          ),
                        ),
                        label: const Text('Descargando...'),
                      ),
                    ),
                  ] else ...[
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onPressed: _startDownload,
                        icon: const Icon(Icons.download, size: 20),
                        label: Text(
                          _errorMessage != null
                              ? 'Reintentar Descarga'
                              : 'Descargar e Instalar',
                        ),
                      ),
                    ),
                  ],
                  if (!isMandatory && !_isDownloading) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () {
                        widget.viewModel.dismissOptional();
                        Navigator.of(context).pop();
                      },
                      child: const Text('Más Tarde'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


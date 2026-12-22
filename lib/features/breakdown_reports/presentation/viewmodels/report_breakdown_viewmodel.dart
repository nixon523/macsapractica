import 'package:flutter/foundation.dart';

import '../../../../app/di/get_it.dart';
import '../../../assets/domain/entities/area.dart';
import '../../../assets/domain/entities/asset.dart';
import '../../../assets/domain/usecases/get_areas_usecase.dart';
import '../../../assets/domain/usecases/get_assets_by_area.dart';
import '../../../../core/usecases/usecase.dart';
import '../../domain/entities/breakdown_report.dart';
import '../../domain/usecases/create_breakdown_report.dart';
import '../../domain/usecases/get_open_breakdown_reports.dart';
import '../../domain/usecases/update_and_resubmit_breakdown_report.dart';
import 'breakdown_alerts_viewmodel.dart';
import 'my_reports_notifications_viewmodel.dart';

/// ViewModel del formulario "Reportar Avería": carga áreas y los activos de la
/// área seleccionada, y envía el reporte al repositorio.
class ReportBreakdownViewModel extends ChangeNotifier {
  ReportBreakdownViewModel({
    required GetAreasUseCase getAreasUseCase,
    required GetAssetsByAreaUseCase getAssetsByAreaUseCase,
    required CreateBreakdownReportUseCase createBreakdownReportUseCase,
    GetOpenBreakdownReportsUseCase? getOpenBreakdownReportsUseCase,
    UpdateAndResubmitBreakdownReportUseCase? updateAndResubmitUseCase,
  })  : _getAreasUseCase = getAreasUseCase,
        _getAssetsByAreaUseCase = getAssetsByAreaUseCase,
        _createBreakdownReportUseCase = createBreakdownReportUseCase,
        _getOpenBreakdownReportsUseCase = getOpenBreakdownReportsUseCase ??
            (getIt.isRegistered<GetOpenBreakdownReportsUseCase>()
                ? getIt<GetOpenBreakdownReportsUseCase>()
                : null),
        _updateAndResubmitUseCase = updateAndResubmitUseCase ??
            (getIt.isRegistered<UpdateAndResubmitBreakdownReportUseCase>()
                ? getIt<UpdateAndResubmitBreakdownReportUseCase>()
                : null);

  final GetAreasUseCase _getAreasUseCase;
  final GetAssetsByAreaUseCase _getAssetsByAreaUseCase;
  final CreateBreakdownReportUseCase _createBreakdownReportUseCase;
  final GetOpenBreakdownReportsUseCase? _getOpenBreakdownReportsUseCase;
  final UpdateAndResubmitBreakdownReportUseCase? _updateAndResubmitUseCase;

  BreakdownReport? _editingReport;
  BreakdownReport? get editingReport => _editingReport;
  bool get isEditing => _editingReport != null;

  List<BreakdownReport> _openReports = const [];
  List<BreakdownReport> get openReports => _openReports;

  BreakdownReport? getOpenReportForAsset(String assetId) {
    return _openReports
        .where(
          (r) =>
              r.assetId == assetId &&
              r.isOpen &&
              r.id != _editingReport?.id,
        )
        .firstOrNull;
  }

  bool isAssetPending(String assetId) => getOpenReportForAsset(assetId) != null;

  List<Area> _areas = const [];
  List<Area> get areas => _areas;

  List<Asset> _assets = const [];
  List<Asset> get assets => _assets;

  String? _selectedAreaId;
  String? get selectedAreaId => _selectedAreaId;

  String? _selectedAssetId;
  String? get selectedAssetId => _selectedAssetId;

  String _description = '';
  String get description => _description;

  BreakdownSeverity _severity = BreakdownSeverity.medium;
  BreakdownSeverity get severity => _severity;

  bool _isLoadingAreas = false;
  bool get isLoadingAreas => _isLoadingAreas;

  bool _isLoadingAssets = false;
  bool get isLoadingAssets => _isLoadingAssets;

  bool _isSubmitting = false;
  bool get isSubmitting => _isSubmitting;

  String _errorMessage = '';
  String get errorMessage => _errorMessage;

  Future<void> loadAreas() async {
    _isLoadingAreas = true;
    _errorMessage = '';
    notifyListeners();

    try {
      _areas = await _getAreasUseCase(const NoParams());
      if (_getOpenBreakdownReportsUseCase != null) {
        _openReports = await _getOpenBreakdownReportsUseCase(const NoParams());
      }
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoadingAreas = false;
      notifyListeners();
    }
  }

  /// Precarga el formulario con los datos de un reporte devuelto para edición.
  Future<void> initForEdit(BreakdownReport report) async {
    _editingReport = report;
    _description = report.description;
    _severity = report.severity;
    _selectedAreaId = report.areaId;
    _selectedAssetId = report.assetId;
    await loadAreas();
    await selectArea(report.areaId);
    _selectedAssetId = report.assetId;
    notifyListeners();
  }

  Future<void> selectArea(String areaId) async {
    _selectedAreaId = areaId;
    _selectedAssetId = null;
    _assets = const [];
    _errorMessage = '';
    notifyListeners();

    _isLoadingAssets = true;
    notifyListeners();
    try {
      final loaded = await _getAssetsByAreaUseCase(
        GetAssetsByAreaParams(areaId: areaId, forceRefresh: true),
      );
      _assets = loaded
          .where(
            (a) =>
                a.status != AssetStatus.transferredDeactivated &&
                a.status != AssetStatus.deleted,
          )
          .toList();

      if (_getOpenBreakdownReportsUseCase != null) {
        _openReports = await _getOpenBreakdownReportsUseCase(const NoParams());
      }
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoadingAssets = false;
      notifyListeners();
    }
  }

  void selectAsset(String? assetId) {
    _selectedAssetId = assetId;
    if (assetId != null && isAssetPending(assetId)) {
      final existing = getOpenReportForAsset(assetId);
      _errorMessage =
          'El activo seleccionado ya cuenta con un reporte de avería pendiente de atención (Folio #${existing?.id ?? ""}).';
    } else {
      _errorMessage = '';
    }
    notifyListeners();
  }

  void setDescription(String value) {
    _description = value;
    notifyListeners();
  }

  void setSeverity(BreakdownSeverity severity) {
    _severity = severity;
    notifyListeners();
  }

  Future<bool> submit({
    required String userId,
    required String userName,
    String? imageData,
  }) async {
    _errorMessage = '';

    final asset = _selectedAssetId == null
        ? null
        : _assets.where((a) => a.id == _selectedAssetId).firstOrNull;
    if (asset == null) {
      _errorMessage = 'Selecciona el activo con la avería.';
      notifyListeners();
      return false;
    }
    if (isAssetPending(asset.id)) {
      final existing = getOpenReportForAsset(asset.id);
      _errorMessage =
          'El activo "${asset.name}" ya cuenta con un reporte de avería pendiente de atención (Folio #${existing?.id ?? ""}). No se puede generar un reporte duplicado.';
      notifyListeners();
      return false;
    }
    if (_description.trim().isEmpty) {
      _errorMessage = 'Describe la avería.';
      notifyListeners();
      return false;
    }

    _isSubmitting = true;
    notifyListeners();
    try {
      if (_editingReport != null) {
        final updateUseCase = _updateAndResubmitUseCase;
        if (updateUseCase == null) {
          throw StateError(
            'UpdateAndResubmitBreakdownReportUseCase no configurado.',
          );
        }
        await updateUseCase(
          UpdateAndResubmitBreakdownParams(
            reportId: _editingReport!.id,
            assetId: asset.id,
            assetName: asset.name,
            areaId: asset.areaId,
            description: _description.trim(),
            severity: _severity,
            imageData: imageData,
            clearImage: imageData == null &&
                (_editingReport!.imageData?.isNotEmpty ?? false),
          ),
        );
      } else {
        await _createBreakdownReportUseCase(
          CreateBreakdownReportParams(
            assetId: asset.id,
            assetName: asset.name,
            areaId: asset.areaId,
            description: _description.trim(),
            severity: _severity,
            reportedByUserId: userId,
            reportedByUserName: userName,
            imageData: imageData,
          ),
        );
        _reset();
      }

      // Refrescar inmediatamente las alertas
      try {
        if (getIt.isRegistered<BreakdownAlertsViewModel>()) {
          getIt<BreakdownAlertsViewModel>().refresh();
        }
        if (getIt.isRegistered<MyReportsNotificationsViewModel>()) {
          getIt<MyReportsNotificationsViewModel>().refresh();
        }
      } catch (_) {}

      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  void _reset() {
    _editingReport = null;
    _selectedAreaId = null;
    _selectedAssetId = null;
    _assets = const [];
    _description = '';
    _severity = BreakdownSeverity.medium;
  }
}

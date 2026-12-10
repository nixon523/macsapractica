import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/core/error/failures.dart';
import 'package:macsapractica/core/network/api_client.dart';
import 'package:macsapractica/features/asset_deletion/data/datasources/asset_delete_remote_datasource.dart';
import 'package:macsapractica/features/asset_deletion/data/models/asset_delete_request_model.dart';
import 'package:macsapractica/features/asset_deletion/domain/entities/asset_delete_request.dart';
import 'package:mocktail/mocktail.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  group('AssetDeleteRequestModel', () {
    test('parsea columnas PascalCase en español provenientes de SQL Server', () {
      final model = AssetDeleteRequestModel.fromJson({
        'SolicitudId': 14,
        'CodigoActivo': 'A005-001',
        'NombreActivo': 'Bomba Centrífuga',
        'AreaId': 'A005',
        'Estado': 'pending',
        'Motivo': 'Equipo obsoleto por corrosión',
        'SolicitadoPorUsuarioId': 7,
        'SolicitadoPorNombreUsuario': 'Nixon Méndez',
        'SolicitadoEn': '2026-12-09T14:00:00.000Z',
        'CantidadSubarbol': 4,
        'DecididoPorUsuarioId': null,
        'DecididoPorNombreUsuario': null,
        'DecididoEn': null,
        'MotivoDecision': null,
      });

      expect(model.id, '14');
      expect(model.assetId, 'A005-001');
      expect(model.assetName, 'Bomba Centrífuga');
      expect(model.areaId, 'A005');
      expect(model.status, DeletionRequestStatus.pending);
      expect(model.reason, 'Equipo obsoleto por corrosión');
      expect(model.requestedByUserId, '7');
      expect(model.requestedByUserName, 'Nixon Méndez');
      expect(model.requestedAt, DateTime.utc(2026, 12, 9, 14));
      expect(model.subtreeCount, 4);
    });

    test('asigna subtreeCount = 1 por defecto si CantidadSubarbol no viene en respuesta', () {
      final model = AssetDeleteRequestModel.fromJson({
        'SolicitudId': 3,
        'CodigoActivo': 'A001-002',
        'NombreActivo': 'Motor 1',
        'AreaId': 'A001',
        'Estado': 'approved',
        'Motivo': 'Baja definitiva',
        'SolicitadoPorUsuarioId': 1,
        'SolicitadoPorNombreUsuario': 'Admin',
        'SolicitadoEn': '2026-12-08T10:00:00.000Z',
        'DecididoPorUsuarioId': 2,
        'DecididoPorNombreUsuario': 'Jefe Mtto',
        'DecididoEn': '2026-12-09T10:00:00.000Z',
        'MotivoDecision': 'Aprobado por gerencia',
      });

      expect(model.id, '3');
      expect(model.status, DeletionRequestStatus.approved);
      expect(model.subtreeCount, 1);
      expect(model.decidedByUserId, '2');
      expect(model.decidedByUserName, 'Jefe Mtto');
      expect(model.decisionReason, 'Aprobado por gerencia');
    });
  });

  group('AssetDeleteRemoteDataSource', () {
    late MockApiClient apiClient;
    late AssetDeleteRemoteDataSource dataSource;

    setUp(() {
      apiClient = MockApiClient();
      dataSource = AssetDeleteRemoteDataSource(apiClient);
    });

    test('lanza ValidationFailure si id está vacío al aprobar y evita POST //aprobar', () async {
      final req = AssetDeleteRequest(
        id: '   ',
        assetId: 'A005-001',
        assetName: 'Bomba',
        areaId: 'A005',
        status: DeletionRequestStatus.pending,
        reason: 'Prueba',
        requestedByUserId: '1',
        requestedByUserName: 'Admin',
        requestedAt: DateTime(2026, 12, 9),
        subtreeCount: 1,
      );

      await expectLater(
        () => dataSource.approveRequest(
          request: req,
          approvedByUserId: '1',
          approvedByUserName: 'Admin',
        ),
        throwsA(isA<ValidationFailure>()),
      );

      verifyNever(() => apiClient.post(any(), body: any(named: 'body')));
    });

    test('lanza ValidationFailure si id está vacío al rechazar y evita POST //rechazar', () async {
      final req = AssetDeleteRequest(
        id: '',
        assetId: 'A005-001',
        assetName: 'Bomba',
        areaId: 'A005',
        status: DeletionRequestStatus.pending,
        reason: 'Prueba',
        requestedByUserId: '1',
        requestedByUserName: 'Admin',
        requestedAt: DateTime(2026, 12, 9),
        subtreeCount: 1,
      );

      await expectLater(
        () => dataSource.rejectRequest(
          request: req,
          rejectedByUserId: '1',
          rejectedByUserName: 'Admin',
          rejectReason: 'No procede',
        ),
        throwsA(isA<ValidationFailure>()),
      );

      verifyNever(() => apiClient.post(any(), body: any(named: 'body')));
    });
  });
}

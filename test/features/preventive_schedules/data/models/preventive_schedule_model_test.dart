import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/core/network/api_client.dart';
import 'package:macsapractica/features/preventive_schedules/data/datasources/preventive_schedule_remote_datasource.dart';
import 'package:macsapractica/features/preventive_schedules/data/models/preventive_schedule_model.dart';
import 'package:macsapractica/features/preventive_schedules/domain/entities/preventive_schedule.dart';
import 'package:mocktail/mocktail.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  group('PreventiveScheduleModel actividades jerárquicas', () {
    test('parsea ActividadesJson string de SQL Server con materiales anidados', () {
      final model = PreventiveScheduleModel.fromJson({
        'ScheduleId': 'PM-2026-0002',
        'Title': 'PM Maquina Clasificadora 1',
        'AssetCode': 'A005-001',
        'AssetName': 'Clasificadora 1',
        'AreaId': 'A005',
        'AreaName': 'CLASIFICADO',
        'MaintenanceType': 'Mecánica y Eléctrica',
        'Frequency': 'Anual',
        'IntervaloFrecuencia': 1,
        'UnidadFrecuencia': 'anios',
        'StartDate': '2026-12-09T00:00:00.000Z',
        'NextDate': '2027-12-09T00:00:00.000Z',
        'Status': 'active',
        'ActividadesJson':
            '[{"actividadId":10,"codigoActivoHijo":"A005-001-01","nombreActivoHijo":"Motor Principal","nivelActivoHijo":"subEquipment","descripcionActividad":"Engrase de rodamientos","intervaloFrecuencia":3,"unidadFrecuencia":"meses","horasEstimadas":1.5,"fechaInicio":"2026-12-09T00:00:00.000Z","proximaFecha":"2027-03-09T00:00:00.000Z","estado":"active","materiales":[{"materialId":1,"nombre":"Grasa EP2","cantidad":2,"unidad":"kg"}]}]',
      });

      expect(model.id, 'PM-2026-0002');
      expect(model.frequencyInterval, 1);
      expect(model.frequencyUnit, 'anios');
      expect(model.activities, hasLength(1));
      final act = model.activities.first;
      expect(act.id, 10);
      expect(act.childAssetId, 'A005-001-01');
      expect(act.childAssetName, 'Motor Principal');
      expect(act.description, 'Engrase de rodamientos');
      expect(act.frequencyInterval, 3);
      expect(act.frequencyUnit, 'meses');
      expect(act.estimatedHours, 1.5);
      expect(act.materials, hasLength(1));
      expect(act.materials.first.name, 'Grasa EP2');
      expect(act.materials.first.quantity, 2);
      expect(act.materials.first.unit, 'kg');
    });
  });

  group('PreventiveScheduleRemoteDataSource', () {
    late MockApiClient apiClient;
    late PreventiveScheduleRemoteDataSource dataSource;

    setUp(() {
      apiClient = MockApiClient();
      dataSource = PreventiveScheduleRemoteDataSource(apiClient);
    });

    test('createSchedule conserva activities, frecuencia y PlanId devuelto por SQL', () async {
      when(
        () => apiClient.post(any(), body: any(named: 'body')),
      ).thenAnswer((_) async => {'PlanId': 'PM-2026-0009'});

      final input = PreventiveSchedule(
        id: '',
        title: 'PM Clasificadora 1',
        assetId: 'A005-001',
        assetName: 'Clasificadora 1',
        areaId: 'A005',
        areaName: 'CLASIFICADO',
        maintenanceType: 'Mecánica y Eléctrica',
        frequency: ScheduleFrequency.annual,
        frequencyInterval: 1,
        frequencyUnit: 'anios',
        startDate: DateTime(2026, 12, 9),
        nextDate: DateTime(2027, 12, 9),
        status: ScheduleStatus.active,
        activities: [
          PreventiveChildActivity(
            childAssetId: 'A005-001-01',
            childAssetName: 'Motor Principal',
            description: 'Revisión térmica y vibración',
            frequencyInterval: 2,
            frequencyUnit: 'meses',
            startDate: DateTime(2026, 12, 9),
            nextDate: DateTime(2027, 2, 9),
          ),
        ],
      );

      final created = await dataSource.createSchedule(
        schedule: input,
        userId: '1',
        userName: 'NMENDEZ',
      );

      expect(created.id, 'PM-2026-0009');
      expect(created.activities, hasLength(1));
      expect(created.activities.first.childAssetId, 'A005-001-01');
      expect(created.frequencyInterval, 1);
      expect(created.frequencyUnit, 'anios');
    });
  });
}

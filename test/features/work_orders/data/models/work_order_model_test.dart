import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/features/work_orders/data/models/work_order_model.dart';

void main() {
  test(
    'WorkOrderModel.fromJson convierte timestamps UTC de SQL Server a hora local',
    () {
      const utcIso = '2026-12-15T21:49:00.000Z';
      final expectedLocal = DateTime.parse(utcIso).toLocal();

      final model = WorkOrderModel.fromJson({
        'WorkOrderId': 'OT-2026-0035',
        'AssetCode': 'A005-001',
        'AssetName': 'Clasificadora 1',
        'Description': 'Prueba de hora local',
        'Status': 'inProgress',
        'FechaInicioReal': utcIso,
        'CreatedAt': '2026-12-15 21:40:00.000',
      });

      expect(model.fechaInicioReal, isNotNull);
      expect(model.fechaInicioReal!.isUtc, isFalse);
      expect(model.fechaInicioReal, expectedLocal);
      expect(model.createdAt, isNotNull);
      expect(model.createdAt!.isUtc, isFalse);
    },
  );
}

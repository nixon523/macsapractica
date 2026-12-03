import 'package:flutter_test/flutter_test.dart';
import 'package:macsapractica/core/utils/text_sanitizer.dart';
import 'package:macsapractica/features/kardex/data/models/kardex_log_model.dart';

void main() {
  group('TextSanitizer', () {
    test('cleans standard mojibake bullets and dashes', () {
      const raw = 'â€¢ A1-001-01 - Bomba: Reparación\nâ€¢ A1-002-02 - Motor â€” cambio';
      final cleaned = TextSanitizer.cleanDescription(raw);
      expect(cleaned, contains('- A1-001-01 - Bomba: Reparación'));
      expect(cleaned, contains('- A1-002-02 - Motor - cambio'));
      expect(cleaned.contains('â'), isFalse);
    });

    test('cleans Latin-1 decoded byte sequence mojibake', () {
      final raw = '\u00E2\u0080\u00A2 A1-001 - Rótula: Ajuste';
      final cleaned = TextSanitizer.cleanDescription(raw);
      expect(cleaned, equals('- A1-001 - Rótula: Ajuste'));
      expect(cleaned.contains('\u0080'), isFalse);
    });

    test('normalizes bracketed IDs and names', () {
      const raw = ' - [A1-001-01 - Rodamiento]: Mantenimiento preventivo';
      final cleaned = TextSanitizer.cleanDescription(raw);
      expect(cleaned, equals('- Rodamiento (A1-001-01): Mantenimiento preventivo'));
    });

    test('handles null and empty gracefully', () {
      expect(TextSanitizer.cleanDescription(null), equals(''));
      expect(TextSanitizer.cleanDescription(''), equals(''));
    });

    test('repairs UTF-8 mojibake in KardexLogModel and units', () {
      expect(
        TextSanitizer.fixEncoding('m\u00C2\u00B3/h y \u00C2\u00B0C'),
        equals('m³/h y °C'),
      );

      final log = KardexLogModel.fromJson({
        'logId': '300',
        'userId': '1',
        'userName': 'PÃ©rez',
        'action': 'ASSET_TRANSFER',
        'module': 'ASSETS',
        'entityId': 'A005-047',
        'details':
            'Sub\u00C3\u00A1rbol de A005-047 transferido desde A005 a A002 con nuevo c\u00C3\u00B3digo ra\u00C3\u00ADz A002-002.',
      });

      expect(log.userName, equals('Pérez'));
      expect(
        log.details,
        equals(
          'Subárbol de A005-047 transferido desde A005 a A002 con nuevo código raíz A002-002.',
        ),
      );
    });
  });
}

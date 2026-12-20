import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/services/legal_template_validation.dart';

void main() {
  test('identifies unresolved partner agreement fields', () {
    expect(
      LegalTemplateValidation.unresolvedMarkers(
        'Retention [TO CONFIRM]. Exit [NOTICE PERIOD]. Contact [CONFIRM].',
      ),
      ['[TO CONFIRM]', '[NOTICE PERIOD]', '[CONFIRM]'],
    );
  });

  test('identifies blank fields and preserves ordinary citations', () {
    expect(
      LegalTemplateValidation.unresolvedMarkers(
        'Signature [________]. See [Section 4] and [Schedule A].',
      ),
      ['[________]'],
    );
  });

  test('approved text without placeholders can be published', () {
    expect(
      LegalTemplateValidation.unresolvedMarkers('Approved terms.'),
      isEmpty,
    );
  });
}

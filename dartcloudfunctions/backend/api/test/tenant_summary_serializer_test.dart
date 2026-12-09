import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/shared/tenant_summary_serializer.dart';
import 'package:test/test.dart';

void main() {
  test('serializeTenantSummary converts DateTime fields to ISO strings', () {
    final result = serializeTenantSummary({
      'id': 'tenant_123',
      'name': 'Acme',
      'owner_id': 'uid_123',
      'description': null,
      'website': null,
      'logo_url': null,
      'settings': const <String, dynamic>{},
      'created_at': DateTime.utc(2026, 3, 18, 12),
      'updated_at': DateTime.utc(2026, 3, 18, 12, 5),
    });

    expect(result['created_at'], '2026-03-18T12:00:00.000Z');
    expect(result['updated_at'], '2026-03-18T12:05:00.000Z');
    expect(() => jsonEncode({'tenant': result}), returnsNormally);
  });
}

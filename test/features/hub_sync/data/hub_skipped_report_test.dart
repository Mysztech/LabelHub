import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_skipped_report.dart';

void main() {
  test('omits unparseable variant details and non-item credentials', () {
    final report = const HubSkippedReport().encode({
      'Invalid product': [
        {
          'id': 'item-1',
          'name': 'Tea',
          'variant_option_json': 'not-json password=secret',
          'access_token': 'private-token',
        },
      ],
    });
    final decoded = jsonDecode(report) as Map<String, dynamic>;
    final groups = decoded['groups'] as List;
    final item = (groups.single['items'] as List).single as Map;
    expect(item['id'], 'item-1');
    expect(
      item['variant_option_json'],
      '[Unparseable variant details omitted]',
    );
    expect(item['sku'], isNull);
    expect(item['validation_reason'], 'Invalid product');
    expect(report, isNot(contains('secret')));
    expect(report, isNot(contains('private-token')));
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_price_diagnostic.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_prices_client.dart';

class DiagnosticTransport implements HubTransport {
  DiagnosticTransport({
    this.failPage,
    this.changeTotal = false,
    this.repeatId = false,
  });
  final int? failPage;
  final bool changeTotal;
  final bool repeatId;
  final pages = <int>[];

  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    final page = int.parse(uri.queryParameters['page']!);
    pages.add(page);
    if (page == failPage) return const HubResponse(503, '');
    final row = page == 1
        ? {
            'id': 'a',
            'item_id': 'pattya',
            'outlet_id': 'cafe',
            'selling_price': '15.0000',
            'variant_key': '',
            'deleted_at': null,
            'private_field': 'not printed',
          }
        : {
            'id': repeatId ? 'a' : 'b',
            'item_id': 'pattya',
            'outlet_id': 'mart',
            'selling_price': '50.0000',
            'variant_key': '',
            'deleted_at': null,
          };
    return HubResponse(
      200,
      jsonEncode({
        'is_success': true,
        'data': [row],
        'paginator': {
          'total': changeTotal && page == 2 ? 3 : 2,
          'count': 1,
          'lastPage': 2,
          'perPage': 1,
        },
      }),
    );
  }
}

void main() {
  Future<HubPriceDiagnosticResult> scan(
    DiagnosticTransport transport, {
    int maxPages = 10,
  }) => HubOutletPriceDiagnostic(HubOutletPricesClient(transport: transport))
      .scan(
        token: 'secret',
        itemId: 'pattya',
        outletIds: {'cafe', 'mart'},
        maxPages: maxPages,
      );

  test(
    'reads pages in order and reports only selected fields and outlets',
    () async {
      final transport = DiagnosticTransport();
      final result = await scan(transport);
      expect(transport.pages, [1, 2]);
      expect(result.complete, isTrue);
      expect(result.matches.map((r) => r['selling_price']), [
        '15.0000',
        '50.0000',
      ]);
      expect(result.matches.first.containsKey('private_field'), isFalse);
    },
  );
  test(
    'a failed page, changed pagination, repeated ID or limit makes scan incomplete',
    () async {
      for (final transport in [
        DiagnosticTransport(failPage: 2),
        DiagnosticTransport(changeTotal: true),
        DiagnosticTransport(repeatId: true),
      ]) {
        final result = await scan(transport);
        expect(result.complete, isFalse);
        expect(result.reason, contains('page 2'));
      }
      final limited = await scan(DiagnosticTransport(), maxPages: 1);
      expect(limited.complete, isFalse);
      expect(limited.reason, contains('limit'));
    },
  );
  test('excludes records from unrelated outlets and items', () async {
    final result = await HubOutletPriceDiagnostic(
      HubOutletPricesClient(transport: DiagnosticTransport()),
    ).scan(token: 'secret', itemId: 'pattya', outletIds: {'mart'});
    expect(result.matches, hasLength(1));
    expect(result.matches.single['outlet_id'], 'mart');
    final other = await HubOutletPriceDiagnostic(
      HubOutletPricesClient(transport: DiagnosticTransport()),
    ).scan(token: 'secret', itemId: 'other', outletIds: {'cafe', 'mart'});
    expect(other.matches, isEmpty);
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_prices_client.dart';

class PriceTransport implements HubTransport {
  PriceTransport({this.failPage, this.malformed = false});
  final int? failPage;
  final bool malformed;
  final pages = <int>[];

  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    expect(method, 'GET');
    expect(uri.path, '/api/v2/item-outlet-prices/list');
    expect(token, 'token');
    final page = int.parse(uri.queryParameters['page']!);
    pages.add(page);
    if (page == failPage) return const HubResponse(503, '');
    if (malformed) return const HubResponse(200, '{}');
    return HubResponse(
      200,
      jsonEncode({
        'is_success': true,
        'data': [
          {
            'id': 'row-$page',
            'item_id': 'item',
            'outlet_id': 'outlet-$page',
            'variant_key': '',
            'selling_price': '15.0000',
            'deleted_at': null,
          },
        ],
        'paginator': {'total': 2, 'count': 1, 'lastPage': 2, 'perPage': 1},
      }),
    );
  }
}

void main() {
  test(
    'reads requested pages separately without treating a page as complete',
    () async {
      final transport = PriceTransport();
      final client = HubOutletPricesClient(transport: transport);
      final first = await client.fetchPage('token', page: 1);
      final second = await client.fetchPage('token', page: 2);
      expect(transport.pages, [1, 2]);
      expect(first.prices.single['id'], 'row-1');
      expect(second.prices.single['id'], 'row-2');
      expect(first.total, 2);
      expect(first.lastPage, 2);
    },
  );

  test('failed or malformed pages do not return prices', () async {
    final client = HubOutletPricesClient(
      transport: PriceTransport(failPage: 2),
    );
    await client.fetchPage('token', page: 1);
    await expectLater(
      client.fetchPage('token', page: 2),
      throwsA(isA<HubException>()),
    );
    await expectLater(
      HubOutletPricesClient(
        transport: PriceTransport(malformed: true),
      ).fetchPage('token', page: 1),
      throwsA(isA<HubException>()),
    );
  });
}

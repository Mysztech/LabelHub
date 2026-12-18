import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_items_client.dart';

class PagesTransport implements HubTransport {
  PagesTransport({this.failPage, this.inconsistent = false});
  final int? failPage;
  final bool inconsistent;
  final pages = <int>[];
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    expect(uri.host, 'mts-pos-staging.laravel.cloud');
    expect(uri.path, '/api/v2/items/list');
    expect(method, 'GET');
    expect(headers['outlet-id'], 'outlet-42');
    expect(token, 'token');
    final page = int.parse(uri.queryParameters['page']!);
    pages.add(page);
    if (page == failPage) return const HubResponse(401, '');
    final count = page == 4 ? 9 : 10;
    return HubResponse(
      200,
      jsonEncode({
        'is_success': true,
        'data': List.generate(
          count,
          (index) => {'id': '${(page - 1) * 10 + index}'},
        ),
        'paginator': {
          'total': inconsistent && page == 2 ? '38' : '39',
          'lastPage': '4',
        },
      }),
    );
  }
}

void main() {
  test('fetches all four pages and reports progress', () async {
    final transport = PagesTransport();
    final progress = <int>[];
    final items = await HubItemsClient(transport: transport).fetchAll(
      'token',
      outletId: 'outlet-42',
      onProgress: (page, last) => progress.add(page),
    );
    expect(items.length, 39);
    expect(transport.pages, [1, 2, 3, 4]);
    expect(progress, [1, 2, 3, 4]);
  });
  test('fails if the session expires or paginator changes', () async {
    await expectLater(
      HubItemsClient(
        transport: PagesTransport(failPage: 3),
      ).fetchAll('token', outletId: 'outlet-42'),
      throwsA(isA<HubException>()),
    );
    await expectLater(
      HubItemsClient(
        transport: PagesTransport(inconsistent: true),
      ).fetchAll('token', outletId: 'outlet-42'),
      throwsA(isA<HubException>()),
    );
  });
  test('requires an outlet before making any request', () async {
    final transport = PagesTransport();
    await expectLater(
      HubItemsClient(transport: transport).fetchAll('token', outletId: ' '),
      throwsA(isA<HubException>()),
    );
    expect(transport.pages, isEmpty);
  });
}

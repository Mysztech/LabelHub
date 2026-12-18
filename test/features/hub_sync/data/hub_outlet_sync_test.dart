import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';

class OutletTransport implements HubTransport {
  final pages = <int>[];
  bool inconsistent = false;
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    expect(method, 'GET');
    expect(uri.path, '/api/v2/outlets/list');
    expect(token, 'bearer');
    final page = int.parse(uri.queryParameters['page']!);
    pages.add(page);
    return HubResponse(
      200,
      jsonEncode({
        'is_success': true,
        'data': [
          {'id': '$page', 'name': 'Outlet $page', 'company_id': 'company'},
        ],
        'paginator': {
          'total': inconsistent && page == 2 ? 3 : 2,
          'count': 1,
          'lastPage': 2,
          'perPage': 1,
        },
      }),
    );
  }
}

void main() {
  test(
    'retrieves every outlet page with bearer token and rejects inconsistent pagination',
    () async {
      final transport = OutletTransport();
      final client = HubAuthClient(transport: transport);
      final outlets = await client.fetchOutlets('bearer');
      expect(outlets.map((outlet) => outlet.name), ['Outlet 1', 'Outlet 2']);
      expect(outlets.map((outlet) => outlet.companyId), ['company', 'company']);
      expect(transport.pages, [1, 2]);
      transport.inconsistent = true;
      await expectLater(
        client.fetchOutlets('bearer'),
        throwsA(isA<HubException>()),
      );
    },
  );

  test(
    'upserts by company and outlet and rolls back a duplicate batch',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      const original = DatabaseHubItem(id: 'item', values: {'name': 'Old'});
      const updated = DatabaseHubItem(id: 'item', values: {'name': 'New'});
      await db.upsertHubOutletItems(
        companyId: 'company',
        outletId: 'north',
        items: [original],
      );
      await db.upsertHubOutletItems(
        companyId: 'company',
        outletId: 'south',
        items: [original],
      );
      await db.upsertHubOutletItems(
        companyId: 'company',
        outletId: 'north',
        items: [updated],
      );
      expect(
        (await db.hubOutletItems(
          companyId: 'company',
          outletId: 'north',
        )).single.values['name'],
        'New',
      );
      expect(
        (await db.hubOutletItems(
          companyId: 'company',
          outletId: 'south',
        )).single.values['name'],
        'Old',
      );
      await expectLater(
        db.upsertHubOutletItems(
          companyId: 'company',
          outletId: 'north',
          items: [original, original],
        ),
        throwsArgumentError,
      );
      expect(
        (await db.hubOutletItems(
          companyId: 'company',
          outletId: 'north',
        )).single.values['name'],
        'New',
      );
      expect(
        await db.hubOutletItems(companyId: 'other', outletId: 'north'),
        isEmpty,
      );
    },
  );
}

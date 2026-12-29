import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_catalogue_repository.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_price_resolver.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_prices_client.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';

class PricePages implements HubTransport {
  PricePages({
    this.failPage,
    this.duplicate = false,
    this.deleted = false,
    this.inconsistent = false,
  });
  final int? failPage;
  final bool duplicate;
  final bool deleted;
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
    final page = int.parse(uri.queryParameters['page']!);
    pages.add(page);
    if (page == failPage) return const HubResponse(503, '');
    final rows = <Map<String, dynamic>>[
      {
        'id': 'row-$page',
        'item_id': 'pattya',
        'outlet_id': page == 1 ? 'cafe' : 'mart',
        'variant_key': '',
        'selling_price': page == 1 ? '15.0000' : '50.0000',
        'deleted_at': deleted && page == 1 ? '2026-01-01' : null,
      },
      if (duplicate && page == 1)
        {
          'id': 'duplicate',
          'item_id': 'pattya',
          'outlet_id': 'cafe',
          'variant_key': '',
          'selling_price': '15.0000',
          'deleted_at': null,
        },
    ];
    return HubResponse(
      200,
      jsonEncode({
        'is_success': true,
        'data': rows,
        'paginator': {
          'total': (duplicate ? 3 : 2) + (inconsistent && page == 2 ? 1 : 0),
          'count': rows.length,
          'lastPage': 2,
          'perPage': 2,
        },
      }),
    );
  }
}

void main() {
  final item = <String, dynamic>{
    'id': 'pattya',
    'name': 'NG Pattya',
    'sku': 'pattya',
    'barcode': '00123',
    'price': '99.00',
    'variants_enabled': false,
    'outlet_pricing_enabled': true,
  };
  test(
    'both outlets and repeat sync keep separate records and actual prices',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final transport = PricePages();
      final prices = await HubOutletPricesClient(
        transport: transport,
      ).fetchAll('token');
      expect(transport.pages, [1, 2]);
      final repo = HubCatalogueRepository(db);
      for (final outlet in ['cafe', 'mart', 'cafe']) {
        final resolved = const HubOutletPriceResolver().resolve(
          item,
          outlet,
          prices,
        );
        expect(
          await repo.syncItems(
            companyId: 'company',
            outletId: outlet,
            template: productTemplate,
            items: [resolved],
          ),
          [null],
        );
      }
      final cafe = await db.recordsForHubScope(
        environment: 'https://mysztech.com/api/',
        companyId: 'company',
        outletId: 'cafe',
      );
      final mart = await db.recordsForHubScope(
        environment: 'https://mysztech.com/api/',
        companyId: 'company',
        outletId: 'mart',
      );
      expect(cafe.single.values['price'], '15.0000');
      expect(mart.single.values['price'], '50.0000');
      expect(await db.records(), hasLength(2));
    },
  );
  test(
    'failed or inconsistent pagination cannot return partial prices',
    () async {
      for (final transport in [
        PricePages(failPage: 2),
        PricePages(inconsistent: true),
      ]) {
        await expectLater(
          HubOutletPricesClient(transport: transport).fetchAll('token'),
          throwsA(isA<HubException>()),
        );
      }
    },
  );
  test(
    'missing, deleted, duplicate and variant prices remain unresolved',
    () async {
      const resolver = HubOutletPriceResolver();
      final normal = await HubOutletPricesClient(
        transport: PricePages(),
      ).fetchAll('token');
      expect(
        () => resolver.resolve(item, 'other', normal),
        throwsFormatException,
      );
      expect(
        () => resolver.resolve(
          {...item, 'variants_enabled': true},
          'cafe',
          normal,
        ),
        throwsFormatException,
      );
      final deleted = await HubOutletPricesClient(
        transport: PricePages(deleted: true),
      ).fetchAll('token');
      expect(
        () => resolver.resolve(item, 'cafe', deleted),
        throwsFormatException,
      );
      final duplicate = await HubOutletPricesClient(
        transport: PricePages(duplicate: true),
      ).fetchAll('token');
      expect(
        () => resolver.resolve(item, 'cafe', duplicate),
        throwsFormatException,
      );
    },
  );
}

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/features/hub_sync/data/hub_catalogue_repository.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_relationships.dart';
import 'package:labelhub/features/hub_sync/data/hub_variant.dart';
import 'package:labelhub/features/records/data/record_repository.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';

void main() {
  test(
    'imports distinct variants, preserves missing prices and isolates identities',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final hub = HubCatalogueRepository(db);
      final parent = <String, dynamic>{
        'id': 'ice',
        'name': 'ICE CREAM',
        'variants_enabled': true,
        'category': 'Dessert',
        'category_id': 'dessert',
      };
      const small = HubVariant(id: 'small', name: 'Kecik', rawPrice: 15);
      const large = HubVariant(
        id: 'large',
        name: 'Besar',
        rawPrice: 20,
        barcode: '00123',
      );
      const missing = HubVariant(id: 'missing', name: 'Unknown');
      Future<List<String?>> sync(String company, String outlet) =>
          hub.syncItems(
            companyId: company,
            outletId: outlet,
            template: productTemplate,
            items: [parent, parent, parent],
            variants: [small, large, missing],
          );
      expect(await sync('a', 'north'), [null, null, null]);
      final north = RecordRepository(
        db,
        environment: 'https://mysztech.com/api/',
        companyId: 'a',
        outletId: 'north',
      );
      var records = await north.list();
      expect(records.length, 3);
      final ids = {
        for (final record in records)
          record.values['hub_variant_id']: record.id,
      };
      expect(
        records
            .singleWhere((r) => r.values['hub_variant_id'] == 'small')
            .values['price'],
        '15',
      );
      final withoutPrice = records.singleWhere(
        (r) => r.values['hub_variant_id'] == 'missing',
      );
      expect(withoutPrice.values['price'], '');
      expect(withoutPrice.values['hub_variant_price_missing'], 'true');
      expect(withoutPrice.barcodeValue, '');
      expect(
        records.every(
          (r) =>
              r.values['hub_parent_item_id'] == 'ice' &&
              r.category == 'Dessert',
        ),
        isTrue,
      );
      expect(await sync('a', 'north'), [null, null, null]);
      records = await north.list();
      expect({
        for (final record in records)
          record.values['hub_variant_id']: record.id,
      }, ids);
      expect(await sync('a', 'south'), [null, null, null]);
      expect(await sync('b', 'north'), [null, null, null]);
      expect((await north.list()).length, 3);
      expect((await db.records()).length, 9);
      final blocked = await hub.syncItems(
        companyId: 'a',
        outletId: 'north',
        template: productTemplate,
        items: [
          {...parent, 'outlet_pricing_enabled': true},
        ],
        variants: [small],
      );
      expect(blocked.single, contains('outlet-specific selling price'));
    },
  );
  test('does not accept missing or mismatched outlet evidence', () {
    expect(
      () => HubCatalogueRepository.verifyScope(
        {'id': 'item'},
        'company',
        'outlet',
        outletScopeConfirmed: false,
      ),
      throwsFormatException,
    );
    expect(
      () => HubCatalogueRepository.verifyScope(
        {'company_id': 'company', 'outlet_id': 'other'},
        'company',
        'outlet',
      ),
      throwsFormatException,
    );
    expect(
      () => HubCatalogueRepository.verifyScope(
        {'company_id': 'company', 'outlet_id': 'outlet'},
        'company',
        'outlet',
      ),
      returnsNormally,
    );
  });
  test(
    'confirmed outlet scope permits omitted IDs but rejects explicit mismatches',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final hub = HubCatalogueRepository(db);
      final item = <String, dynamic>{
        'id': 'v2-item',
        'name': 'Tea',
        'sku': 'TEA',
        'barcode': '00123',
        'price': '8.00',
      };
      Future<List<String?>> sync(
        Map<String, dynamic> value, {
        bool confirmed = false,
      }) => hub.syncItems(
        companyId: 'company',
        outletId: 'outlet',
        template: productTemplate,
        items: [value],
        outletScopeConfirmed: confirmed,
      );
      expect((await sync(item)).single, isNotNull);
      expect(
        (await sync({...item, 'company_id': 'other'}, confirmed: true)).single,
        isNotNull,
      );
      expect(
        (await sync({...item, 'outlet_id': 'other'}, confirmed: true)).single,
        isNotNull,
      );
      expect(
        (await sync({...item, 'outlet_id': null}, confirmed: true)).single,
        isNotNull,
      );
      expect((await sync(item, confirmed: true)).single, isNull);
      final records = await RecordRepository(
        db,
        environment: 'https://mysztech.com/api/',
        companyId: 'company',
        outletId: 'outlet',
      ).list();
      expect(records.single.name, 'Tea');
      expect(records.single.barcodeValue, '00123');
    },
  );
  test(
    'maps only an exact non-deleted outlet price without assuming a fallback',
    () {
      const relationships = HubOutletRelationships();
      final prices = <Map<String, dynamic>>[
        {
          'item_id': 'a',
          'outlet_id': 'north',
          'variant_key': 'v',
          'selling_price': '9.90',
          'deleted_at': null,
        },
        {
          'item_id': 'a',
          'outlet_id': 'south',
          'variant_key': 'v',
          'selling_price': '8.00',
          'deleted_at': null,
        },
        {
          'item_id': 'a',
          'outlet_id': 'north',
          'variant_key': 'old',
          'selling_price': '1.00',
          'deleted_at': '2026-01-01',
        },
      ];
      String? find(String outlet, String variant) =>
          relationships.explicitOutletPrice(
            itemId: 'a',
            outletId: outlet,
            variantKey: variant,
            prices: prices,
          );
      expect(find('north', 'v'), '9.90');
      expect(find('north', 'old'), isNull);
      expect(find('north', 'missing'), isNull);
      prices.add(Map.of(prices.first));
      expect(() => find('north', 'v'), throwsFormatException);
    },
  );
  test('matches the requested outlet for the same item without fallback', () {
    const relationships = HubOutletRelationships();
    final prices = <Map<String, dynamic>>[
      {
        'item_id': 'pattya',
        'outlet_id': 'cafe',
        'variant_key': '',
        'selling_price': '15.0000',
        'deleted_at': null,
      },
      {
        'item_id': 'pattya',
        'outlet_id': 'mart',
        'variant_key': '',
        'selling_price': '50.0000',
        'deleted_at': null,
      },
    ];
    String? find(String outlet) => relationships.explicitOutletPrice(
      itemId: 'pattya',
      outletId: outlet,
      variantKey: '',
      prices: prices,
    );
    expect(find('cafe'), '15.0000');
    expect(find('mart'), '50.0000');
    expect(find('another-outlet'), isNull);
    prices.add({...prices.first, 'selling_price': '16.0000'});
    expect(() => find('cafe'), throwsFormatException);
    expect(find('mart'), '50.0000');
  });

  test(
    'repeat sync skips unverified outlet prices without changing existing records',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final hub = HubCatalogueRepository(db);
      final original = <String, dynamic>{
        'id': 'pattya',
        'name': 'NG Pattya',
        'sku': 'pattya',
        'barcode': '123456',
        'price': '9.00',
      };
      Future<List<String?>> sync(String outlet, Map<String, dynamic> item) =>
          hub.syncItems(
            companyId: 'company',
            outletId: outlet,
            template: productTemplate,
            items: [item],
          );
      expect(await sync('cafe', original), [null]);
      for (final outlet in ['cafe', 'mart']) {
        for (var attempt = 0; attempt < 2; attempt++) {
          final result = await sync(outlet, {
            ...original,
            'price': '15.00',
            'outlet_pricing_enabled': true,
          });
          expect(result.single, contains('outlet-specific selling price'));
        }
      }
      final records = await db.records();
      expect(records, hasLength(1));
      expect(records.single.values['price'], '9.00');
    },
  );

  test(
    'outlet price matching fails closed for missing, invalid and ambiguous rows',
    () {
      const relationships = HubOutletRelationships();
      final rows = <Map<String, dynamic>>[
        {
          'item_id': 'item',
          'outlet_id': 'other',
          'variant_key': '',
          'selling_price': '3.00',
          'deleted_at': null,
        },
        {
          'item_id': 'other-item',
          'outlet_id': 'outlet',
          'variant_key': '',
          'selling_price': '4.00',
          'deleted_at': null,
        },
        {
          'item_id': 'item',
          'outlet_id': 'outlet',
          'variant_key': '',
          'selling_price': '5.00',
          'deleted_at': '2026-01-01',
        },
      ];
      String? price() => relationships.explicitOutletPrice(
        itemId: 'item',
        outletId: 'outlet',
        variantKey: '',
        prices: rows,
      );
      expect(price(), isNull);
      rows.add({
        'item_id': 'item',
        'outlet_id': 'outlet',
        'variant_key': '',
        'selling_price': null,
        'deleted_at': null,
      });
      expect(price, throwsFormatException);
      rows.last['selling_price'] = '5.0000';
      expect(price(), '5.0000');
      rows.add(Map.of(rows.last));
      expect(price, throwsFormatException);
    },
  );
  Map<String, dynamic> item(String id, String barcode, {String? inventoryId}) =>
      {
        'id': id,
        'name': 'Item $id',
        'sku': id,
        'barcode': barcode,
        'price': '12.50',
        'variants_enabled': false,
        'outlet_pricing_enabled': false,
        'inventory_id': inventoryId,
      };

  test(
    'keeps direct and inventory relationship evidence separate and enforces company',
    () {
      const relationships = HubOutletRelationships();
      List<HubOutletCandidate> match(String company) => relationships.match(
        companyId: company,
        outletId: 'outlet-a',
        outlet: {'id': 'outlet-a', 'company_id': 'company-a'},
        items: [
          item('direct', '100'),
          item('stock', '200', inventoryId: 'inventory'),
          item('other', '300'),
        ],
        itemOutlets: [
          {'item_id': 'direct', 'outlet_id': 'outlet-a'},
          {'item_id': 'other', 'outlet_id': 'outlet-b'},
        ],
        inventories: [
          {'id': 'inventory', 'company_id': company, 'is_enabled': true},
        ],
        inventoryOutlets: [
          {
            'inventory_id': 'inventory',
            'outlet_id': 'outlet-a',
            'is_enabled': false,
          },
        ],
      );
      final result = match('company-a');
      expect(result.map((e) => e.item['id']), ['direct', 'stock']);
      expect(result.first.directItemOutlet, isTrue);
      expect(result.first.inventoryOutlet, isFalse);
      expect(result.last.directItemOutlet, isFalse);
      expect(result.last.inventoryOutlet, isTrue);
      expect(() => match('company-b'), throwsFormatException);
      expect(
        () => relationships.match(
          companyId: 'company-a',
          outletId: 'outlet-a',
          outlet: {'id': 'outlet-a', 'company_id': 'company-a'},
          items: [],
          itemOutlets: [],
          inventories: [
            {'id': 'x', 'company_id': 'company-b'},
          ],
          inventoryOutlets: [],
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'validated mock items enter the existing catalogue and update without duplicates',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final hub = HubCatalogueRepository(db);
      final records = RecordRepository(
        db,
        environment: 'https://mysztech.com/api/',
        companyId: 'company',
        outletId: 'outlet',
      );
      Future<void> sync(List<Map<String, dynamic>> items) =>
          hub.upsertVerifiedItems(
            companyId: 'company',
            outletId: 'outlet',
            template: productTemplate,
            items: items,
          );
      await sync([item('one', '00123')]);
      final first = (await records.list()).single;
      expect(first.barcodeValue, '00123');
      expect(first.values['price'], '12.50');
      await sync([item('one', '00123')..['name'] = 'Updated']);
      final updated = (await records.list()).single;
      expect(updated.id, first.id);
      expect(updated.name, 'Updated');
      expect((await records.getById(first.id))!.values['price'], '12.50');
      await expectLater(
        sync([
          item('one', '00123')..['name'] = 'Should roll back',
          item('two', '00123'),
        ]),
        throwsFormatException,
      );
      expect((await records.list()).single.name, 'Updated');
      await expectLater(
        sync([item('one', '00123')..['outlet_pricing_enabled'] = true]),
        throwsFormatException,
      );
    },
  );

  test('successive syncs add records and update matching Hub items', () async {
    final db = await AppDatabase.openForTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final hub = HubCatalogueRepository(db);
    Future<List<String?>> sync(List<Map<String, dynamic>> items) =>
        hub.syncItems(
          companyId: 'a',
          outletId: 'north',
          template: productTemplate,
          items: items,
        );
    expect(await sync([item('1', '001'), item('2', '002')]), [null, null]);
    expect(
      await sync([item('1', '001')..['name'] = 'Updated', item('3', '003')]),
      [null, null],
    );
    final records = await db.records();
    expect(records, hasLength(3));
    expect(
      records.where((r) => r.values['item_name'] == 'Updated'),
      hasLength(1),
    );
    expect(
      records.map((r) => r.barcodeValue),
      containsAll(['001', '002', '003']),
    );
  });

  test(
    'scopes records and skips invalid or conflicting items without deleting records',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final hub = HubCatalogueRepository(db);
      Future<List<String?>> sync(
        String company,
        String outlet,
        List<Map<String, dynamic>> items,
      ) => hub.syncItems(
        companyId: company,
        outletId: outlet,
        template: productTemplate,
        items: items
            .map(
              (item) => <String, dynamic>{
                'company_id': company,
                'outlet_id': outlet,
                ...item,
              },
            )
            .toList(),
      );
      expect(await sync('a', 'north', [item('1', '001'), item('2', '001')]), [
        null,
        isNotNull,
      ]);
      expect(await sync('a', 'south', [item('1', '001')]), [null]);
      expect(await sync('b', 'north', [item('1', '001')]), [null]);
      expect(
        await sync('a', 'north', [item('1', '001')..['name'] = 'Changed']),
        [null],
      );
      expect(
        await sync('a', 'north', [item('3', '003')..['outlet_id'] = 'south']),
        [isNotNull],
      );
      expect(await sync('a', 'north', []), isEmpty);
      final records = await db.records();
      expect(records.length, 3);
      expect(
        records.where((r) => r.values['item_name'] == 'Changed').length,
        1,
      );
    },
  );
}

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/features/hub_sync/data/hub_catalogue_repository.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_relationships.dart';
import 'package:labelhub/features/records/data/record_repository.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';

void main() {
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
      final records = await RecordRepository(db).list();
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
      final records = RecordRepository(db);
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
      final records = await RecordRepository(db).list();
      expect(records.length, 3);
      expect(records.where((r) => r.name == 'Changed').length, 1);
    },
  );
}

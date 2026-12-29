import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_catalogue_repository.dart';
import 'package:labelhub/features/hub_sync/data/hub_items_client.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';

class FailedItemsTransport implements HubTransport {
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async => const HubResponse(503, '');
}

void main() {
  test(
    'outlet sync adds and updates without replacing local or other outlet records',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.upsertTemplate(
        id: productTemplate.id,
        name: productTemplate.name,
        description: productTemplate.description,
        barcodeType: productTemplate.barcodeFormat.name,
        barcodeFieldKey: productTemplate.barcodeFieldKey,
        isSystemTemplate: true,
      );
      Future<void> local(String id, String barcode, String source) =>
          db.saveImportBatch(
            batchId: 'batch-$id',
            templateId: productTemplate.id,
            fileName: source,
            totalRows: 1,
            validRows: 1,
            invalidRows: 0,
            records: [
              DatabaseRecordInsert(
                id: id,
                reference: id,
                barcodeValue: barcode,
                values: {'item_name': id, 'price': '3.00'},
              ),
            ],
          );
      await local('manual', '1001', 'Manual entry');
      await local('imported', '1002', 'file.csv');
      final repo = HubCatalogueRepository(db);
      Map<String, dynamic> item(String id, String barcode, String price) => {
        'id': id,
        'name': 'Hub $id',
        'sku': id,
        'barcode': barcode,
        'price': price,
        'variants_enabled': false,
      };
      Future<List<String?>> sync(
        String outlet,
        List<Map<String, dynamic>> items,
      ) => repo.syncItems(
        companyId: 'company',
        outletId: outlet,
        template: productTemplate,
        items: items,
      );
      expect(await sync('north', [item('shared', '2001', '15.00')]), [null]);
      final before = await db.recordsForHubScope(
        environment: 'https://mysztech.com/api/',
        companyId: 'company',
        outletId: 'north',
      );
      final northId = before
          .singleWhere((row) => row.values['price'] == '15.00')
          .id;
      expect(
        await sync('south', [
          item('shared', '2001', '50.00'),
          item('new', '2002', '8.00'),
        ]),
        [null, null],
      );
      expect(await sync('north', [item('shared', '2001', '16.00')]), [null]);
      expect(await sync('north', [item('shared', '2001', '16.00')]), [null]);
      expect(await sync('north', [item('conflict', '1001', '12.00')]), [
        contains('Barcode already exists'),
      ]);
      expect(await sync('north', []), isEmpty);
      await expectLater(
        HubItemsClient(
          transport: FailedItemsTransport(),
        ).fetchAll('token', outletId: 'north'),
        throwsA(isA<HubException>()),
      );
      final north = await db.recordsForHubScope(
        environment: 'https://mysztech.com/api/',
        companyId: 'company',
        outletId: 'north',
      );
      final south = await db.recordsForHubScope(
        environment: 'https://mysztech.com/api/',
        companyId: 'company',
        outletId: 'south',
      );
      expect(
        north.map((r) => r.id),
        containsAll(['manual', 'imported', northId]),
      );
      expect(north, hasLength(3));
      expect(
        north.singleWhere((r) => r.id == northId).values['price'],
        '16.00',
      );
      expect(south, hasLength(4));
      expect(
        south.map((r) => r.values['price']),
        containsAll(['3.00', '50.00', '8.00']),
      );
      expect(south.map((r) => r.id), isNot(contains(northId)));
      expect((await db.records()), hasLength(5));
      expect((await db.recordById('manual'))!.values['price'], '3.00');
      expect((await db.recordById('imported'))!.values['price'], '3.00');
    },
  );
}

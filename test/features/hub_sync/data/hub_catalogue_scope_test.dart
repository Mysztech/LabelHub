import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/features/hub_sync/data/hub_local_session_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local session expires and is restricted to its environment', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = HubLocalSessionStore();
    final verified = DateTime.utc(2026, 1, 1);
    await store.save(
      HubLocalSession(
        environment: 'production',
        companyId: 'company',
        outletId: 'outlet',
        verifiedAt: verified,
        expiresAt: verified.add(const Duration(hours: 24)),
      ),
    );
    expect(
      (await store.read(
        environment: 'production',
        now: verified.add(const Duration(hours: 1)),
      ))?.outletId,
      'outlet',
    );
    expect(
      await store.read(
        environment: 'staging',
        now: verified.add(const Duration(hours: 1)),
      ),
      isNull,
    );
    expect(
      await store.read(
        environment: 'production',
        now: verified.add(const Duration(hours: 24)),
      ),
      isNull,
    );
    expect(
      await store.read(
        environment: 'production',
        now: verified.add(const Duration(hours: 1)),
      ),
      isNull,
    );
    await store.clear();
    expect(await store.read(environment: 'production', now: verified), isNull);
  });

  test(
    'isolates environment, company and outlet while preserving local records',
    () async {
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.upsertTemplate(
        id: 't',
        name: 'T',
        description: '',
        barcodeType: 'code128',
        barcodeFieldKey: 'barcode',
        isSystemTemplate: true,
      );
      await db.saveImportBatch(
        batchId: 'b',
        templateId: 't',
        fileName: 'local.csv',
        totalRows: 1,
        validRows: 1,
        invalidRows: 0,
        records: const [
          DatabaseRecordInsert(
            id: 'local',
            reference: '',
            barcodeValue: '',
            values: {'item_name': 'Local'},
          ),
        ],
      );
      Future<void> add(
        String env,
        String company,
        String outlet,
        String recordId,
      ) => db.upsertHubCatalogue(
        environment: env,
        companyId: company,
        outletId: outlet,
        templateId: 't',
        items: [
          DatabaseHubCatalogueInsert(
            externalId: 'same-item',
            record: DatabaseRecordInsert(
              id: recordId,
              reference: '',
              barcodeValue: 'BC-$recordId',
              values: {'item_name': recordId},
            ),
          ),
        ],
      );
      await add('production', 'a', 'north', 'a-north');
      await add('production', 'a', 'south', 'a-south');
      await add('production', 'b', 'north', 'b-north');
      await add('staging', 'a', 'north', 'staging');
      Future<Set<String>> visible({
        String? env,
        String? company,
        String? outlet,
      }) async => (await db.recordsForHubScope(
        environment: env,
        companyId: company,
        outletId: outlet,
      )).map((record) => record.id).toSet();
      expect(await visible(env: 'production', company: 'a', outlet: 'north'), {
        'local',
        'a-north',
      });
      expect(await visible(env: 'production', company: 'a', outlet: 'south'), {
        'local',
        'a-south',
      });
      expect(await visible(env: 'production', company: 'b', outlet: 'north'), {
        'local',
        'b-north',
      });
      expect(await visible(env: 'staging', company: 'a', outlet: 'north'), {
        'local',
        'staging',
      });
      expect(await visible(), {'local'});
      expect((await db.records()).length, 5);
      final barcodes = await db.barcodeValuesForTemplate(
        't',
        environment: 'production',
        companyId: 'a',
        outletId: 'north',
      );
      expect(barcodes, contains('BC-a-north'));
      expect(barcodes, isNot(contains('BC-a-south')));
      expect(barcodes, isNot(contains('BC-b-north')));
      await db.upsertHubCategories(
        environment: 'production',
        companyId: 'a',
        categories: [
          {'id': 'cat', 'company_id': 'a', 'name': 'Production'},
        ],
      );
      await db.upsertHubCategories(
        environment: 'staging',
        companyId: 'a',
        categories: [
          {'id': 'cat', 'company_id': 'a', 'name': 'Staging'},
        ],
      );
      expect(
        (await db.hubCategories('a', environment: 'production')).single['name'],
        'Production',
      );
      expect(
        (await db.hubCategories('a', environment: 'staging')).single['name'],
        'Staging',
      );
      await db.upsertHubOutletItems(
        environment: 'production',
        companyId: 'a',
        outletId: 'north',
        items: const [
          DatabaseHubItem(id: 'item', values: {'variants_json': 'production'}),
        ],
      );
      await db.upsertHubOutletItems(
        environment: 'staging',
        companyId: 'a',
        outletId: 'north',
        items: const [
          DatabaseHubItem(id: 'item', values: {'variants_json': 'staging'}),
        ],
      );
      expect(
        (await db.hubOutletItems(
          environment: 'production',
          companyId: 'a',
          outletId: 'north',
        )).single.values['variants_json'],
        'production',
      );
      expect(
        (await db.hubOutletItems(
          environment: 'staging',
          companyId: 'a',
          outletId: 'north',
        )).single.values['variants_json'],
        'staging',
      );
    },
  );
}

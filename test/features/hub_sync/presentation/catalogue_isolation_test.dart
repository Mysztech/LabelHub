import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/core/database/database_provider.dart';
import 'package:labelhub/core/printing/label_printer.dart';
import 'package:labelhub/core/printing/printer_catalog.dart';
import 'package:labelhub/features/dashboard/presentation/dashboard_page.dart';
import 'package:labelhub/features/hub_sync/data/hub_api.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_catalogue_repository.dart';
import 'package:labelhub/features/hub_sync/data/hub_local_session_store.dart';
import 'package:labelhub/features/hub_sync/data/hub_variant.dart';
import 'package:labelhub/features/hub_sync/presentation/hub_sign_in_controller.dart';
import 'package:labelhub/features/printing/presentation/printing_page.dart';
import 'package:labelhub/features/printing/data/printer_profile_repository.dart';
import 'package:labelhub/features/records/presentation/catalogue_repository_provider.dart';
import 'package:labelhub/features/records/presentation/record_details_page.dart';
import 'package:labelhub/features/records/presentation/records_page.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';

class _Transport implements HubTransport {
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    if (uri.path.endsWith('validate-license-key')) {
      return const HubResponse(
        200,
        '{"is_success":true,"data":{"id":"company-a","name":"Company A"}}',
      );
    }
    if (uri.path.endsWith('/login')) {
      return const HubResponse(
        200,
        '{"is_success":true,"data":{"access_token":"token"}}',
      );
    }
    if (uri.path.endsWith('/outlets/list')) {
      return const HubResponse(
        200,
        '{"is_success":true,"data":[{"id":"north","name":"North","company_id":"company-a"},{"id":"south","name":"South","company_id":"company-a"}],"paginator":{"total":2,"lastPage":1}}',
      );
    }
    return const HubResponse(200, '{"id":"user","name":"User"}');
  }
}

class _Printer implements LabelPrinter {
  PrintRequest? request;
  @override
  Future<void> connect(PrinterDevice device) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<List<PrinterDevice>> discover() async => [];
  @override
  Future<PrintResult> printLabels(PrintRequest request) async {
    this.request = request;
    return const PrintResult(succeeded: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    db = await AppDatabase.openForTesting(NativeDatabase.memory());
    await db.upsertTemplate(
      id: 't',
      name: 'Product',
      description: '',
      barcodeType: 'code128',
      barcodeFieldKey: 'barcode',
      isSystemTemplate: true,
    );
    await db.saveImportBatch(
      batchId: 'batch',
      templateId: 't',
      fileName: 'local.csv',
      totalRows: 1,
      validRows: 1,
      invalidRows: 0,
      records: const [
        DatabaseRecordInsert(
          id: 'local',
          reference: 'L',
          barcodeValue: '',
          values: {'item_name': 'Local product', 'category': 'Local'},
        ),
      ],
    );
    Future<void> add(
      String environment,
      String company,
      String outlet,
      String id,
      String name,
    ) => db.upsertHubCatalogue(
      environment: environment,
      companyId: company,
      outletId: outlet,
      templateId: 't',
      items: [
        DatabaseHubCatalogueInsert(
          externalId: id,
          record: DatabaseRecordInsert(
            id: id,
            reference: id,
            barcodeValue: 'BAR-$id',
            values: {
              'item_name': name,
              'category': name,
              'category_id': id,
              'hub_company_id': company,
              'hub_environment': environment,
            },
          ),
        ),
      ],
    );
    await add(
      HubApi.base.toString(),
      'company-a',
      'north',
      'north-id',
      'North product',
    );
    await add(
      HubApi.base.toString(),
      'company-a',
      'south',
      'south-id',
      'South product',
    );
    await add(
      HubApi.base.toString(),
      'company-b',
      'north',
      'other-id',
      'Other company',
    );
    await add(
      'https://staging.example/api/',
      'company-a',
      'north',
      'stage-id',
      'Staging product',
    );
  });
  tearDown(() => db.close());

  ProviderContainer container() => ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWith((ref) async => db),
      hubAuthClientProvider.overrideWithValue(
        HubAuthClient(transport: _Transport()),
      ),
    ],
  );

  testWidgets(
    'switching outlet refreshes products and clears print selections; sign out hides Hub',
    (tester) async {
      final scope = container();
      addTearDown(scope.dispose);
      await scope.read(hubSignInProvider.future);
      final auth = scope.read(hubSignInProvider.notifier);
      await auth.signIn('user', 'password', 'license');
      auth.selectOutlet('north');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: const MaterialApp(
            home: Scaffold(body: PrintingPage(initialRecordIds: ['north-id'])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('North product'), findsOneWidget);
      expect(find.text('South product'), findsNothing);
      expect(find.text('Other company'), findsNothing);
      expect(find.text('Staging product'), findsNothing);
      expect(find.text('1 of 2'), findsOneWidget);
      final previousRepository = await scope.read(
        catalogueRepositoryProvider.future,
      );
      auth.selectOutlet('south');
      await tester.pumpAndSettle();
      expect(await previousRepository.getById('north-id'), isNull);
      expect(find.text('North product'), findsNothing);
      expect(find.text('South product'), findsOneWidget);
      expect(find.text('0 of 2'), findsOneWidget);
      await auth.signOut();
      await tester.pumpAndSettle();
      expect(find.text('South product'), findsNothing);
      expect(find.text('Local product'), findsOneWidget);
      expect((await db.records()).length, 5);
    },
  );

  testWidgets(
    'restart restores last synced authorized outlet on Home and Products',
    (tester) async {
      final first = container();
      await first.read(hubSignInProvider.future);
      final auth = first.read(hubSignInProvider.notifier);
      await auth.signIn('user', 'password', 'license');
      auth.selectOutlet('north');
      await auth.markSynchronized('company-a', 'north');
      first.dispose();
      final restored = container();
      addTearDown(restored.dispose);
      final session = await restored.read(hubSignInProvider.future);
      expect(session?.offline, isFalse);
      expect(session?.selectedOutletId, 'north');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: restored,
          child: const MaterialApp(home: Scaffold(body: RecordsPage())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('North product'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('South product'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('South product'), findsOneWidget);
      expect(find.text('Other company'), findsNothing);
      final records = await (await restored.read(
        catalogueRepositoryProvider.future,
      )).list();
      expect(records.map((r) => r.id).toSet(), {'local', 'north-id'});
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: restored,
          child: const MaterialApp(home: Scaffold(body: DashboardPage())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining('2 products'), 250);
      expect(find.textContaining('2 products'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('North product'), 250);
      expect(find.text('South product'), findsNothing);
      expect(find.text('Other company'), findsNothing);
      await restored.read(hubSignInProvider.notifier).signOut();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining('1 products'), 250);
      expect(find.textContaining('1 products'), findsOneWidget);
      final afterSignOut = container();
      addTearDown(afterSignOut.dispose);
      expect(await afterSignOut.read(hubSignInProvider.future), isNull);
    },
  );

  testWidgets('changing outlet refreshes record categories and search scope', (
    tester,
  ) async {
    final scope = container();
    addTearDown(scope.dispose);
    await scope.read(hubSignInProvider.future);
    final auth = scope.read(hubSignInProvider.notifier);
    await auth.signIn('user', 'password', 'license');
    auth.selectOutlet('north');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          home: Scaffold(
            body: RecordsPage(scanBarcode: (_) async => 'BAR-north-id'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('North product'), findsOneWidget);
    await tester.tap(find.byKey(const Key('record-category-filter')));
    await tester.pumpAndSettle();
    expect(find.text('South product'), findsWidgets);
    expect(find.text('Other company'), findsNothing);
    await tester.tap(find.text('North product').last);
    await tester.pumpAndSettle();
    auth.selectOutlet('south');
    await tester.pumpAndSettle();
    expect(find.text('North product'), findsOneWidget);
    final products = await (await scope.read(
      productsRepositoryProvider.future,
    )).list();
    expect(products.map((r) => r.id), containsAll(['north-id', 'south-id']));
    expect(find.text('All categories'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Scan barcode'));
    await tester.tap(find.byTooltip('Scan barcode'));
    await tester.pumpAndSettle();
    expect(find.text('North product'), findsOneWidget);
    expect(find.text('South product'), findsNothing);
    await auth.signOut();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Products shows prices and outlet names for both authorized outlets',
    (tester) async {
      for (final entry in [('north-id', '15.00'), ('south-id', '50.00')]) {
        final existing = (await db.recordById(entry.$1))!;
        await db.updateRecord(
          id: existing.id,
          reference: existing.reference,
          barcodeValue: existing.barcodeValue,
          values: {
            ...existing.values,
            'item_name': 'NG Pattya',
            'price': entry.$2,
          },
        );
      }
      await db.upsertHubCatalogue(
        environment: HubApi.base.toString(),
        companyId: 'company-a',
        outletId: 'unauthorized',
        templateId: 't',
        items: const [
          DatabaseHubCatalogueInsert(
            externalId: 'hidden',
            record: DatabaseRecordInsert(
              id: 'hidden',
              reference: 'hidden',
              barcodeValue: 'hidden-barcode',
              values: {'item_name': 'Hidden outlet'},
            ),
          ),
        ],
      );
      final scope = container();
      addTearDown(scope.dispose);
      await scope.read(hubSignInProvider.future);
      final auth = scope.read(hubSignInProvider.notifier);
      await auth.signIn('user', 'password', 'license');
      auth.selectOutlet('south');
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: const MaterialApp(home: Scaffold(body: RecordsPage())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Price: 15.00'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Outlet: North'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Price: 50.00'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Outlet: South'), findsOneWidget);
      expect(find.text('Other company'), findsNothing);
      expect(find.text('Staging product'), findsNothing);
      final repo = await scope.read(productsRepositoryProvider.future);
      expect((await repo.getById('north-id'))?.values['price'], '15.00');
      expect((await repo.getById('south-id'))?.values['price'], '50.00');
      expect(await repo.getById('hidden'), isNull);
      await auth.signOut();
      await tester.pumpAndSettle();
      expect(find.text('NG Pattya'), findsNothing);
    },
  );

  testWidgets('expired session and direct record detail fail closed', (
    tester,
  ) async {
    final now = DateTime.now().toUtc();
    await HubLocalSessionStore().save(
      HubLocalSession(
        environment: HubApi.base.toString(),
        companyId: 'company-a',
        outletId: 'north',
        verifiedAt: now.subtract(const Duration(hours: 25)),
        expiresAt: now.subtract(const Duration(hours: 1)),
      ),
    );
    final scope = container();
    addTearDown(scope.dispose);
    expect(await scope.read(hubSignInProvider.future), isNull);
    expect(
      await (await scope.read(
        catalogueRepositoryProvider.future,
      )).getById('north-id'),
      isNull,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(
          home: Scaffold(body: RecordDetailsPage(recordId: 'north-id')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('North product'), findsNothing);
  });

  testWidgets('expiry while open hides cached Hub records', (tester) async {
    final now = DateTime.now().toUtc();
    await HubLocalSessionStore().save(
      HubLocalSession(
        environment: HubApi.base.toString(),
        companyId: 'company-a',
        companyName: 'Company A',
        outletId: 'north',
        outletName: 'North',
        verifiedAt: now.subtract(const Duration(seconds: 1)),
        expiresAt: now.add(const Duration(seconds: 5)),
      ),
    );
    final scope = container();
    addTearDown(scope.dispose);
    await scope.read(hubSignInProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(home: Scaffold(body: RecordsPage())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('North product'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('North product'), findsNothing);
    expect(find.text('Local product'), findsOneWidget);
  });

  testWidgets('prints an authorized cached product without a Hub token', (
    tester,
  ) async {
    final now = DateTime.now().toUtc();
    await HubLocalSessionStore().save(
      HubLocalSession(
        environment: HubApi.base.toString(),
        companyId: 'company-a',
        outletId: 'north',
        verifiedAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
      ),
    );
    final profiles = PrinterProfileRepository(db);
    await profiles.saveProfile(
      id: 'printer',
      name: 'Test',
      address: 'AA:BB:CC:DD:EE:FF',
    );
    await profiles.setDefault('printer');
    final scope = container();
    addTearDown(scope.dispose);
    expect((await scope.read(hubSignInProvider.future))?.offline, isTrue);
    expect(scope.read(hubSignInProvider.notifier).token, isNull);
    final printer = _Printer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          home: Scaffold(
            body: PrintingPage(
              initialRecordIds: const ['north-id'],
              printerCatalog: PrinterCatalog(bluetoothPrinter: printer),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final next = find.textContaining('Next: Choose label');
    await tester.scrollUntilVisible(
      next,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(next);
    await tester.pumpAndSettle();
    final review = find.text('Next: Review and print');
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    final printButton = find.widgetWithText(FilledButton, 'Print 1 label');
    await tester.ensureVisible(printButton);
    await tester.tap(printButton);
    await tester.pumpAndSettle();
    expect(printer.request?.recordIds, ['north-id']);
    await scope.read(hubSignInProvider.notifier).signOut();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'selects and prints only one cached variant using its actual price',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final parent = <String, dynamic>{
        'id': 'ice',
        'name': 'ICE CREAM',
        'variants_enabled': true,
      };
      final results = await HubCatalogueRepository(db).syncItems(
        companyId: 'company-a',
        outletId: 'north',
        template: productTemplate,
        items: [parent, parent],
        variants: [
          const HubVariant(id: 'small', name: 'Kecik', rawPrice: 15),
          const HubVariant(id: 'large', name: 'Besar', rawPrice: 20),
        ],
      );
      expect(results, [null, null]);
      final now = DateTime.now().toUtc();
      await HubLocalSessionStore().save(
        HubLocalSession(
          environment: HubApi.base.toString(),
          companyId: 'company-a',
          outletId: 'north',
          verifiedAt: now,
          expiresAt: now.add(const Duration(hours: 1)),
        ),
      );
      final profiles = PrinterProfileRepository(db);
      await profiles.saveProfile(
        id: 'printer',
        name: 'Test',
        address: 'AA:BB:CC:DD:EE:FF',
      );
      await profiles.setDefault('printer');
      final scope = container();
      addTearDown(scope.dispose);
      await scope.read(hubSignInProvider.future);
      final printer = _Printer();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(
            home: Scaffold(
              body: PrintingPage(
                printerCatalog: PrinterCatalog(bluetoothPrinter: printer),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final small = find.widgetWithText(ListTile, 'ICE CREAM - Kecik');
      final add = find.descendant(
        of: small,
        matching: find.byIcon(Icons.add_circle_outline),
      );
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      final next = find.textContaining('Next: Choose label');
      await tester.scrollUntilVisible(
        next,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      final review = find.text('Next: Review and print');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      final printButton = find.widgetWithText(FilledButton, 'Print 1 label');
      await tester.ensureVisible(printButton);
      await tester.tap(printButton);
      await tester.pumpAndSettle();
      expect(printer.request!.labels.single.primaryText, 'ICE CREAM - Kecik');
      expect(printer.request!.labels.single.secondaryText, '15.00');
      expect(printer.request!.labels.single.barcodeValue, '');
      await scope.read(hubSignInProvider.notifier).signOut();
      await tester.pumpAndSettle();
    },
  );
}

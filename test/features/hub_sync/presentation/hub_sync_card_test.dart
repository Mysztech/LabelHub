import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/core/database/database_provider.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_categories_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_items_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_prices_client.dart';
import 'package:labelhub/features/hub_sync/presentation/hub_sign_in_controller.dart';
import 'package:labelhub/features/hub_sync/presentation/hub_sync_card.dart';
import 'package:labelhub/features/records/data/record_repository.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';
import 'package:labelhub/features/templates/presentation/active_product_template_provider.dart';

class FakeTransport implements HubTransport {
  FakeTransport({
    this.otherCompany = false,
    this.items,
    this.prices = const [],
  });
  final bool otherCompany;
  final List<Map<String, dynamic>>? items;
  final List<Map<String, dynamic>> prices;
  final licenseKeys = <String>[];
  final outletHeaders = <String?>[];
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    if (uri.path.endsWith('validate-license-key')) {
      licenseKeys.add(jsonDecode(body!)['license_key'] as String);
      return const HubResponse(
        200,
        '{"is_success":true,"status_code":200,"message":null,"data":{"id":"COMPANY_ID","name":"MYSZTECH DEVELOPER","locale":"en","realtime_sync_enabled":true,"outlet_limit":null,"pos_device_limit":null},"errors":null}',
      );
    }
    if (uri.path.endsWith('login')) {
      licenseKeys.add(jsonDecode(body!)['license_key'] as String);
      return const HubResponse(
        200,
        '{"is_success":true,"data":{"access_token":"test"}}',
      );
    }
    if (uri.path.endsWith('outlets/list')) {
      return HubResponse(
        200,
        '{"is_success":true,"status_code":200,"message":null,"data":[{"id":"1","name":"North","company_id":"COMPANY_ID"},{"id":"2","name":"South","company_id":"${otherCompany ? 'OTHER' : 'COMPANY_ID'}"}],"errors":null,"paginator":{"total":2,"count":2,"lastPage":1,"perPage":10}}',
      );
    }
    if (uri.path.endsWith('categories/list')) {
      return const HubResponse(
        200,
        '{"is_success":true,"data":[{"id":"cat-1","name":" Drinks ","company_id":"COMPANY_ID"},{"id":"cat-2","name":"Food","company_id":"COMPANY_ID"}],"paginator":{"total":2,"lastPage":1}}',
      );
    }
    if (uri.path.endsWith('item-outlet-prices/list')) {
      return HubResponse(
        200,
        jsonEncode({
          'is_success': true,
          'data': prices,
          'paginator': {
            'total': prices.length,
            'count': prices.length,
            'lastPage': 1,
            'perPage': 10,
          },
        }),
      );
    }
    if (uri.path.endsWith('items/list')) {
      outletHeaders.add(headers['outlet-id']);
      final data =
          items ??
          [
            {'id': 'item-1', 'name': 'Tea', 'barcode': '00123'},
          ];
      return HubResponse(
        200,
        jsonEncode({
          'is_success': true,
          'data': data
              .map((item) => {'category_id': 'cat-1', ...item})
              .toList(),
          'paginator': {'total': data.length, 'lastPage': 1},
        }),
      );
    }
    return const HubResponse(200, '{"id":1,"name":"Tester"}');
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'only permits outlets whose company matches the validated license',
    () async {
      final container = ProviderContainer(
        overrides: [
          hubAuthClientProvider.overrideWithValue(
            HubAuthClient(transport: FakeTransport(otherCompany: true)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(hubSignInProvider.future);
      final controller = container.read(hubSignInProvider.notifier);
      await controller.signIn('test@example.com', 'password', 'license');
      final session = container.read(hubSignInProvider).requireValue!;
      expect(session.company.id, 'COMPANY_ID');
      expect(session.outlets.map((outlet) => outlet.id), ['1']);
      controller.selectOutlet('2');
      expect(
        container.read(hubSignInProvider).requireValue!.selectedOutletId,
        isNull,
      );
      controller.selectOutlet('1');
      expect(
        container.read(hubSignInProvider).requireValue!.selectedOutletId,
        '1',
      );
    },
  );

  test('restores a signed-in session and its outlets after restart', () async {
    final first = ProviderContainer(
      overrides: [
        hubAuthClientProvider.overrideWithValue(
          HubAuthClient(transport: FakeTransport()),
        ),
      ],
    );
    await first.read(hubSignInProvider.future);
    await first
        .read(hubSignInProvider.notifier)
        .signIn('test@example.com', 'password', 'license');
    first.dispose();

    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    final session = (await restored.read(hubSignInProvider.future))!;
    expect(session.offline, isFalse);
    expect(restored.read(hubSignInProvider.notifier).token, 'test');
    expect(session.outlets.map((outlet) => outlet.id), ['1', '2']);
    restored.read(hubSignInProvider.notifier).selectOutlet('2');
    expect(
      restored.read(hubSignInProvider).requireValue!.selectedOutletId,
      '2',
    );
    await restored.read(hubSignInProvider.notifier).signOut();
    final signedOut = ProviderContainer();
    addTearDown(signedOut.dispose);
    expect(await signedOut.read(hubSignInProvider.future), isNull);
  });

  testWidgets('requires an outlet before fetching', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HubSyncCard())),
        ),
      ),
    );
    expect(find.textContaining('Select an outlet to fetch'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    expect(button.onPressed, isNull);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.widgetWithText(TextFormField, 'License key'),
              matching: find.byType(TextField),
            ),
          )
          .obscureText,
      isFalse,
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.widgetWithText(TextFormField, 'Password'),
              matching: find.byType(TextField),
            ),
          )
          .obscureText,
      isTrue,
    );
  });

  testWidgets('fetches a preview for the selected outlet', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? copiedReport;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedReport = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final database = await AppDatabase.openForTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final transport = FakeTransport(
      items: [
        {
          'id': 'item-1',
          'name': 'Tea',
          'barcode': '00123',
          'category_id': 'cat-1',
        },
        {'id': 'item-2', 'name': 'NG Cina', 'price': '8.00'},
        {'id': 'item-3', 'name': 'Wrong outlet', 'outlet_id': '1'},
        {'id': 'item-4', 'name': 'Bad barcode', 'barcode': 'bad\nbarcode'},
        {
          'id': 'item-5',
          'name': 'Variant A',
          'variants_enabled': true,
          'access_token': 'hidden-token',
          'variant_option_json':
              '[{"id":"large-id","name":"Large","price":15},{"id":"small-id","name":"Small","price":null},{"id":"bad-id","name":"Bad price","price":"free"}]',
        },
        {
          'id': 'item-6',
          'name': 'Variant B',
          'variants_enabled': true,
          'variant_option_json':
              '[{"name":"Missing ID","password":"hidden-password"}]',
        },
        {
          'id': 'item-7',
          'name': 'Outlet price',
          'outlet_pricing_enabled': true,
        },
        {
          'id': 'item-8',
          'name': 'Both',
          'variants_enabled': true,
          'outlet_pricing_enabled': true,
        },
        {'id': 'item-9', 'name': 'Unselected food', 'category_id': 'cat-2'},
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hubAuthClientProvider.overrideWithValue(
            HubAuthClient(transport: transport),
          ),
          hubItemsClientProvider.overrideWithValue(
            HubItemsClient(transport: transport),
          ),
          hubOutletPricesClientProvider.overrideWithValue(
            HubOutletPricesClient(transport: transport),
          ),
          hubCategoriesClientProvider.overrideWithValue(
            HubCategoriesClient(transport: transport),
          ),
          appDatabaseProvider.overrideWith((ref) async => database),
          activeProductTemplateProvider.overrideWith(
            (ref) async => productTemplate,
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HubSyncCard())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'test@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'password',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'License key'),
      'Ab123cD456eF789gH012',
    );
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(transport.licenseKeys, [
      'Ab123-cD456-eF789-gH012',
      'Ab123-cD456-eF789-gH012',
    ]);
    expect(find.text('Company: MYSZTECH DEVELOPER'), findsOneWidget);
    expect(find.text('User: Tester'), findsOneWidget);
    await tester.ensureVisible(find.text('Select outlet'));
    await tester.tap(find.text('Select outlet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('North').last);
    await tester.pumpAndSettle();
    expect(find.text('North'), findsOneWidget);
    await tester.tap(find.text('0 categories selected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drinks'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('1 categories selected'), findsOneWidget);
    await tester.tap(find.text('North'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('South').last);
    await tester.pumpAndSettle();
    expect(find.text('South'), findsOneWidget);
    expect(find.text('0 categories selected'), findsOneWidget);
    final fetch = find.widgetWithText(OutlinedButton, 'Fetch Hub items');
    expect(tester.widget<OutlinedButton>(fetch).onPressed, isNull);
    await tester.tap(find.text('0 categories selected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pump();
    expect(find.text('2 categories selected'), findsOneWidget);
    await tester.tap(find.text('Clear selection'));
    await tester.pump();
    expect(find.text('0 categories selected'), findsNWidgets(2));
    await tester.tap(find.text('Select all'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('0 categories selected'), findsOneWidget);
    await tester.tap(find.text('0 categories selected'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search categories'),
      'drink',
    );
    await tester.pumpAndSettle();
    expect(find.text('Food'), findsNothing);
    await tester.tap(find.text('Drinks'));
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('1 categories selected'), findsOneWidget);
    await tester.ensureVisible(find.text('Fetch Hub items'));
    await tester.tap(find.text('Fetch Hub items'));
    await tester.pumpAndSettle();
    expect(transport.outletHeaders, ['2']);
    expect(find.text('Fetched 8 items'), findsOneWidget);
    expect(find.text('Unselected food'), findsNothing);
    expect(find.text('Skipped by validation: 6'), findsOneWidget);
    expect(find.text('Unsupported features: 2'), findsOneWidget);
    expect(
      find.text('Other issues (including invalid data): 4'),
      findsOneWidget,
    );
    expect(find.text('Tea'), findsOneWidget);
    expect(find.textContaining('00123'), findsOneWidget);
    expect(find.text('Save validated items'), findsOneWidget);
    await tester.ensureVisible(find.text('View skipped items (6)'));
    await tester.tap(find.text('View skipped items (6)'));
    await tester.pumpAndSettle();
    expect(find.text('Skipped items'), findsOneWidget);
    expect(
      find.textContaining(
        'The outlet-specific selling price could not be verified for this product. (1)',
      ),
      findsOneWidget,
    );
    expect(find.text('Unsupported product feature'), findsWidgets);
    expect(find.text('Product data or other issue'), findsWidgets);
    await tester.tap(find.text('Copy JSON report'));
    await tester.pumpAndSettle();
    final report = copiedReport!;
    final decoded = jsonDecode(report) as Map<String, dynamic>;
    expect(decoded['skipped_count'], 6);
    for (final name in [
      'Variant B',
      'Variant A',
      'Outlet price',
      'Bad barcode',
      'Wrong outlet',
      'Both',
    ]) {
      expect(report, contains(name));
    }
    expect(report, contains('item-6'));
    expect(report, contains('bad-id'));
    expect(report, contains('Invalid price.'));
    expect(report, contains('validation_reason'));
    expect(
      report,
      contains(
        'The outlet-specific selling price could not be verified for this product.',
      ),
    );
    expect(
      report,
      contains(
        'The outlet-specific selling price could not be verified for these variants.',
      ),
    );
    expect(report, contains('[redacted]'));
    expect(report, isNot(contains('hidden-token')));
    expect(report, isNot(contains('hidden-password')));
    final save = find.widgetWithText(FilledButton, 'Save validated items');
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Imported: 4'), findsOneWidget);
    final repository = RecordRepository(
      database,
      environment: 'https://mysztech.com/api/',
      companyId: 'COMPANY_ID',
      outletId: '2',
    );
    var records = await repository.list();
    expect(records.length, 4);
    final large = records.singleWhere(
      (record) => record.values['hub_variant_id'] == 'large-id',
    );
    final small = records.singleWhere(
      (record) => record.values['hub_variant_id'] == 'small-id',
    );
    expect(large.values['price'], '15');
    expect(small.values['price'], '');
    expect(small.values['hub_variant_price_missing'], 'true');
    expect(large.values['hub_parent_item_id'], 'item-5');
    expect(
      records.singleWhere((record) => record.name == 'Tea').category,
      'Drinks',
    );
    expect((await database.hubCategories('COMPANY_ID')).length, 2);
    final cachedVariants = await database.hubOutletItems(
      companyId: 'COMPANY_ID',
      outletId: '2',
    );
    final parsedVariants =
        jsonDecode(cachedVariants.single.values['variants_json']!) as List;
    expect(parsedVariants.first['id'], 'large-id');
    expect(parsedVariants[1]['price'], isNull);
    final ids = records.map((record) => record.id).toSet();
    await tester.tap(save);
    await tester.pumpAndSettle();
    records = await repository.list();
    expect(records.length, 4);
    expect(records.map((record) => record.id).toSet(), ids);
    await tester.ensureVisible(find.text('1 categories selected'));
    await tester.tap(find.text('1 categories selected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear selection'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('0 categories selected'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(fetch).onPressed, isNull);
    expect(find.text('Fetched 8 items'), findsNothing);
    expect((await repository.list()).length, 4);
    expect(find.text('password'), findsNothing);
    expect(find.text('license'), findsNothing);
  });

  testWidgets('fetch and save outlet prices across outlet switches', (
    tester,
  ) async {
    final database = await AppDatabase.openForTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final transport = FakeTransport(
      items: [
        {
          'id': 'pattya',
          'name': 'NG Pattya',
          'sku': 'pattya',
          'barcode': '12345',
          'variants_enabled': false,
          'outlet_pricing_enabled': true,
        },
      ],
      prices: [
        {
          'id': 'p1',
          'item_id': 'pattya',
          'outlet_id': '1',
          'variant_key': '',
          'selling_price': '15.0000',
          'deleted_at': null,
        },
        {
          'id': 'p2',
          'item_id': 'pattya',
          'outlet_id': '2',
          'variant_key': '',
          'selling_price': '50.0000',
          'deleted_at': null,
        },
      ],
    );
    final container = ProviderContainer(
      overrides: [
        hubAuthClientProvider.overrideWithValue(
          HubAuthClient(transport: transport),
        ),
        hubItemsClientProvider.overrideWithValue(
          HubItemsClient(transport: transport),
        ),
        hubCategoriesClientProvider.overrideWithValue(
          HubCategoriesClient(transport: transport),
        ),
        hubOutletPricesClientProvider.overrideWithValue(
          HubOutletPricesClient(transport: transport),
        ),
        appDatabaseProvider.overrideWith((ref) async => database),
        activeProductTemplateProvider.overrideWith(
          (ref) async => productTemplate,
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(hubSignInProvider.future);
    await container
        .read(hubSignInProvider.notifier)
        .signIn('user', 'password', 'license');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HubSyncCard())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> syncOutlet(String name) async {
      await tester.ensureVisible(find.text('Select outlet'));
      await tester.tap(find.text('Select outlet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('0 categories selected'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks'));
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Fetch Hub items'));
      await tester.tap(find.text('Fetch Hub items'));
      await tester.pumpAndSettle();
      expect(find.text('Skipped by validation: 0'), findsOneWidget);
      await tester.ensureVisible(find.text('Save validated items'));
      await tester.tap(find.text('Save validated items'));
      await tester.pumpAndSettle();
      expect(find.text('Imported: 1'), findsOneWidget);
    }

    await syncOutlet('North');
    // The dropdown displays the selected outlet in place of the hint.
    await tester.ensureVisible(find.text('North'));
    await tester.tap(find.text('North'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('South').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('0 categories selected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drinks'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Fetch Hub items'));
    await tester.tap(find.text('Fetch Hub items'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save validated items'));
    await tester.tap(find.text('Save validated items'));
    await tester.pumpAndSettle();
    final rows = await database.records();
    expect(rows, hasLength(2));
    expect(
      rows.map((r) => r.values['price']),
      containsAll(['15.0000', '50.0000']),
    );
    await container.read(hubSignInProvider.notifier).signOut();
  });

  testWidgets('requires a complete license key before sign-in', (tester) async {
    final transport = FakeTransport();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hubAuthClientProvider.overrideWithValue(
            HubAuthClient(transport: transport),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HubSyncCard())),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'test@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'password',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'License key'),
      '12345-678',
    );
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a complete 20-character license key.'),
      findsOneWidget,
    );
    expect(transport.licenseKeys, isEmpty);
  });
}

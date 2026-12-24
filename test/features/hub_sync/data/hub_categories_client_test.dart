import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_categories_client.dart';
import 'package:labelhub/features/records/domain/entities/catalogue_record.dart';

class CategoryTransport implements HubTransport {
  CategoryTransport({this.wrongCompany = false});
  final bool wrongCompany;
  final pages = <int>[];
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    expect(uri.path, '/api/v2/categories/list');
    expect(token, 'token');
    final page = int.parse(uri.queryParameters['page']!);
    pages.add(page);
    return HubResponse(
      200,
      jsonEncode({
        'is_success': true,
        'data': [
          {
            'id': 'cat-$page',
            'name': ' Drinks ',
            'company_id': wrongCompany ? 'other' : 'company',
            'color': '#123456',
          },
        ],
        'paginator': {'total': 2, 'lastPage': 2},
      }),
    );
  }
}

void main() {
  test(
    'fetches all scoped pages and caches distinct IDs without duplicates',
    () async {
      final transport = CategoryTransport();
      final categories = await HubCategoriesClient(
        transport: transport,
      ).fetchAll('token', 'company');
      expect(transport.pages, [1, 2]);
      expect(categories.map((category) => category.name), ['Drinks', 'Drinks']);
      final db = await AppDatabase.openForTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final values = categories.map((category) => category.toJson()).toList();
      await db.upsertHubCategories(companyId: 'company', categories: values);
      await db.upsertHubCategories(companyId: 'company', categories: values);
      expect((await db.hubCategories('company')).length, 2);
      expect(await db.hubCategories('other'), isEmpty);
      CatalogueRecord record(String categoryId) => CatalogueRecord(
        id: categoryId,
        templateId: 't',
        reference: '',
        barcodeValue: '',
        values: {
          'category': 'Drinks',
          'category_id': categoryId,
          'hub_company_id': 'company',
        },
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      );
      expect(record('cat-1').categoryKey, isNot(record('cat-2').categoryKey));
    },
  );
  test('rejects a category from another company', () async {
    await expectLater(
      HubCategoriesClient(
        transport: CategoryTransport(wrongCompany: true),
      ).fetchAll('token', 'company'),
      throwsA(isA<HubException>()),
    );
  });
}

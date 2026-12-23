import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/core/database/database_provider.dart';
import 'package:labelhub/features/records/data/record_repository.dart';
import 'package:labelhub/features/records/presentation/add_product_page.dart';

void main() {
  testWidgets('adds a product using the shared validation rules', (
    tester,
  ) async {
    final database = await AppDatabase.openForTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final router = GoRouter(
      initialLocation: '/add',
      routes: [
        GoRoute(
          path: '/add',
          builder: (_, _) => const Scaffold(body: AddProductPage()),
        ),
        GoRoute(
          path: '/records',
          builder: (_, _) => const Scaffold(body: Text('Products saved')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWith((ref) async => database)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Item'), 'Tea');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Barcode'),
      'TEA-1',
    );
    final save = find.widgetWithText(FilledButton, 'Add product');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Products saved'), findsOneWidget);
    final products = await RecordRepository(database).list();
    expect(products.single.name, 'Tea');
    expect(products.single.barcodeValue, 'TEA-1');
  });
}

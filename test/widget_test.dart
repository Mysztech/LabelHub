import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:labelhub/core/presentation/widgets/primary_navigation_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/app/app.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/core/database/database_provider.dart';
import 'package:labelhub/features/dashboard/presentation/dashboard_page.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('shows the LabelHub dashboard', (WidgetTester tester) async {
    final database = await AppDatabase.openForTesting(NativeDatabase.memory());
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWith((Ref ref) async => database),
        ],
        child: const LabelHubApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Print Labels'), findsOneWidget);
    expect(find.text('Import Products from File'), findsOneWidget);
    expect(find.byType(DashboardPage), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/internal_logo.png',
      ),
      findsOneWidget,
    );
  });
  for (final size in [const Size(360, 800), const Size(390, 844)]) {
    testWidgets('home and navigation fit at $size', (tester) async {
      final database = await AppDatabase.openForTesting(
        NativeDatabase.memory(),
      );
      addTearDown(database.close);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWith((Ref ref) async => database),
          ],
          child: const LabelHubApp(),
        ),
      );
      await tester.pumpAndSettle();
      final nav = find.byType(PrimaryNavigationBar);
      expect(nav, findsOneWidget);
      expect(tester.getBottomLeft(nav).dy, lessThanOrEqualTo(size.height));
      for (final label in ['Home', 'Products', 'Print']) {
        expect(find.text(label), findsWidgets);
      }
      for (final label in ['Products', 'Print', 'Home']) {
        await tester.tap(find.widgetWithText(NavigationDestination, label));
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(nav).dy, lessThanOrEqualTo(size.height));
        expect(tester.takeException(), isNull, reason: '$label at $size');
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Hub sync is accessed from Home', (tester) async {
    final database = await AppDatabase.openForTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWith((Ref ref) async => database),
        ],
        child: const LabelHubApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(NavigationDestination, 'Sync'), findsNothing);
    expect(
      find.widgetWithText(NavigationDestination, 'Settings'),
      findsNothing,
    );
    await tester.tap(find.text('Sync from MYSZTECH Hub'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

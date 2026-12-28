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
      final systemInset = 24 * tester.view.devicePixelRatio;
      tester.view.padding = FakeViewPadding(bottom: systemInset);
      tester.view.viewPadding = FakeViewPadding(bottom: systemInset);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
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
      final home = find.widgetWithText(NavigationDestination, 'Home');
      final products = find.widgetWithText(NavigationDestination, 'Products');
      final print = find.widgetWithText(NavigationDestination, 'Print');
      expect(
        tester.getCenter(products).dx,
        lessThan(tester.getCenter(home).dx),
      );
      expect(tester.getCenter(home).dx, lessThan(tester.getCenter(print).dx));
      expect(tester.getCenter(home).dx, closeTo(size.width / 2, 1));
      expect(tester.getSize(home).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(home).height, greaterThanOrEqualTo(44));
      final homeDestination = tester.widget<NavigationDestination>(home);
      final homeIcon = homeDestination.selectedIcon! as Container;
      expect(homeIcon.constraints!.maxWidth, 44);
      expect(homeIcon.constraints!.maxHeight, 44);
      expect((homeIcon.child! as Icon).size, 30);
      expect((homeIcon.decoration! as BoxDecoration).border, isNotNull);
      final homeBackground = find.byWidgetPredicate(
        (widget) => identical(widget, homeIcon),
      );
      expect(tester.getSize(homeBackground), const Size(44, 44));
      expect(tester.getBottomLeft(nav).dy, lessThanOrEqualTo(size.height));
      expect(
        tester.getBottomLeft(home).dy,
        lessThanOrEqualTo(size.height - 24),
      );
      expect(
        tester.getBottomLeft(find.byType(DashboardPage)).dy,
        lessThanOrEqualTo(tester.getTopLeft(nav).dy),
      );
      final label = find.descendant(of: home, matching: find.text('Home'));
      expect(
        tester.getBottomLeft(homeBackground).dy,
        lessThanOrEqualTo(tester.getTopLeft(label).dy),
      );
      for (final label in ['Home', 'Products', 'Print']) {
        expect(find.text(label), findsWidgets);
      }
      for (final label in ['Products', 'Print', 'Home']) {
        await tester.tap(find.widgetWithText(NavigationDestination, label));
        await tester.pumpAndSettle();
        final index = {'Products': 0, 'Home': 1, 'Print': 2}[label];
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          index,
        );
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

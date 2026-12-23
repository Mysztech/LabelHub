import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_items_client.dart';
import 'package:labelhub/features/hub_sync/presentation/hub_sign_in_controller.dart';
import 'package:labelhub/features/hub_sync/presentation/hub_sync_card.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';
import 'package:labelhub/features/templates/presentation/active_product_template_provider.dart';

class FakeTransport implements HubTransport {
  FakeTransport({this.otherCompany = false});
  final bool otherCompany;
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
    if (uri.path.endsWith('items/list')) {
      outletHeaders.add(headers['outlet-id']);
      return const HubResponse(
        200,
        '{"is_success":true,"data":[{"id":"item-1","name":"Tea","barcode":"00123"}],"paginator":{"total":1,"lastPage":1}}',
      );
    }
    return const HubResponse(200, '{"id":1,"name":"Tester"}');
  }
}

void main() {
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
    final transport = FakeTransport();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hubAuthClientProvider.overrideWithValue(
            HubAuthClient(transport: transport),
          ),
          hubItemsClientProvider.overrideWithValue(
            HubItemsClient(transport: transport),
          ),
          activeProductTemplateProvider.overrideWith(
            (ref) async => productTemplate,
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
      '12345678901234567890',
    );
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(transport.licenseKeys, [
      '12345-67890-12345-67890',
      '12345-67890-12345-67890',
    ]);
    expect(find.text('Company: MYSZTECH DEVELOPER'), findsOneWidget);
    expect(find.text('User: Tester'), findsOneWidget);
    await tester.ensureVisible(find.text('Select outlet'));
    await tester.tap(find.text('Select outlet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('North').last);
    await tester.pumpAndSettle();
    expect(find.text('North'), findsOneWidget);
    await tester.tap(find.text('North'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('South').last);
    await tester.pumpAndSettle();
    expect(find.text('South'), findsOneWidget);
    await tester.ensureVisible(find.text('Fetch Hub items'));
    await tester.tap(find.text('Fetch Hub items'));
    await tester.pumpAndSettle();
    expect(transport.outletHeaders, ['2']);
    expect(find.text('Fetched 1 items'), findsOneWidget);
    expect(find.text('Tea'), findsOneWidget);
    expect(find.textContaining('00123'), findsOneWidget);
    expect(find.text('Save validated items'), findsOneWidget);
    expect(find.text('password'), findsNothing);
    expect(find.text('license'), findsNothing);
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
    expect(find.text('Enter a complete 20-digit license key.'), findsOneWidget);
    expect(transport.licenseKeys, isEmpty);
  });
}

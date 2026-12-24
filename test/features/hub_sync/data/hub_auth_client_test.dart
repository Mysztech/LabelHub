import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';

class FakeTransport implements HubTransport {
  FakeTransport(this.response);
  HubResponse response;
  Uri? uri;
  String? body;
  String? token;
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    this.uri = uri;
    this.body = body;
    this.token = token;
    return response;
  }
}

void main() {
  test('validates license and extracts company', () async {
    final transport = FakeTransport(
      const HubResponse(
        200,
        '{"is_success":true,"status_code":200,"message":null,"data":{"id":"COMPANY_ID","name":"MYSZTECH DEVELOPER","locale":"en","realtime_sync_enabled":true,"outlet_limit":null,"pos_device_limit":null},"errors":null}',
      ),
    );
    final client = HubAuthClient(transport: transport);
    final company = await client.validateLicense('key');
    expect(company.id, 'COMPANY_ID');
    expect(company.name, 'MYSZTECH DEVELOPER');
    expect(transport.uri!.host, 'mysztech.com');
    expect(transport.uri!.path, '/api/v2/validate-license-key');
    expect(jsonDecode(transport.body!)['license_key'], 'key');
    transport.response = const HubResponse(
      200,
      '{"is_success":true,"data":{}}',
    );
    await expectLater(
      client.validateLicense('key'),
      throwsA(isA<HubException>()),
    );
    transport.response = const HubResponse(200, '{"is_success":false}');
    await expectLater(
      client.validateLicense('key'),
      throwsA(isA<HubException>()),
    );
  });
  test(
    'signs in against production and verifies user with bearer token',
    () async {
      final transport = FakeTransport(
        const HubResponse(
          200,
          '{"is_success":true,"data":{"access_token":"test-token"}}',
        ),
      );
      final client = HubAuthClient(transport: transport);
      final token = await client.signIn(
        email: 'test@example.com',
        password: 'password',
        licenseKey: 'license',
      );
      expect(transport.uri.toString(), 'https://mysztech.com/api/v2/login');
      expect(jsonDecode(transport.body!)['license_key'], 'license');
      transport.response = const HubResponse(200, '{"id":1,"name":"Test"}');
      expect((await client.verifyUser(token))['id'], 1);
      expect(transport.uri!.path, '/api/user');
      expect(transport.uri!.host, 'mysztech.com');
      expect(transport.token, 'test-token');
    },
  );

  test(
    'rejects expired tokens and malformed responses without exposing bodies',
    () async {
      final transport = FakeTransport(const HubResponse(401, 'secret'));
      final client = HubAuthClient(transport: transport);
      await expectLater(
        client.verifyUser('token'),
        throwsA(isA<HubException>()),
      );
      transport.response = const HubResponse(200, '{broken');
      await expectLater(
        client.verifyUser('token'),
        throwsA(isA<HubException>()),
      );
    },
  );
  test('uses verified expiry metadata and rejects malformed expiry', () async {
    final transport = FakeTransport(
      const HubResponse(
        200,
        '{"is_success":true,"data":{"access_token":"token","expires_in":60}}',
      ),
    );
    final client = HubAuthClient(transport: transport);
    final before = DateTime.now().toUtc();
    final login = await client.signInWithExpiry(
      email: 'user',
      password: 'password',
      licenseKey: 'key',
    );
    expect(login.token, 'token');
    expect(
      login.expiresAt!.difference(before).inSeconds,
      inInclusiveRange(59, 60),
    );
    transport.response = const HubResponse(
      200,
      '{"is_success":true,"data":{"access_token":"token","expires_in":"invalid"}}',
    );
    await expectLater(
      client.signInWithExpiry(
        email: 'user',
        password: 'password',
        licenseKey: 'key',
      ),
      throwsA(isA<HubException>()),
    );
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'hub_api.dart';

/// Authentication against Hub. Tokens remain in memory.
class HubAuthClient {
  HubAuthClient({HubTransport? transport})
    : _transport = transport ?? IoHubTransport();

  final HubTransport _transport;
  static final Uri _base = HubApi.base;

  Future<HubCompany> validateLicense(String licenseKey) async {
    final response = await _transport.request(
      'POST',
      _base.resolve('v2/validate-license-key'),
      body: jsonEncode({'license_key': licenseKey}),
    );
    _checkStatus(response.status);
    final json = _decode(response.body);
    final data = json['data'];
    if (json['is_success'] != true || data is! Map) {
      throw const HubException('License validation failed.');
    }
    final id = data['id'];
    final name = data['name'];
    if (id is! String ||
        id.trim().isEmpty ||
        name is! String ||
        name.trim().isEmpty) {
      throw const HubException('Invalid company response.');
    }
    return HubCompany(id: id, name: name);
  }

  Future<List<HubOutlet>> fetchOutlets(String token) async {
    final outlets = <HubOutlet>[];
    final ids = <String>{};
    int? lastPage;
    int? total;
    for (var page = 1; ; page++) {
      final response = await _transport.request(
        'GET',
        _base
            .resolve('v2/outlets/list')
            .replace(queryParameters: {'page': '$page'}),
        token: token,
      );
      _checkStatus(response.status);
      final json = _decode(response.body);
      final data = json['data'];
      final paginator = json['paginator'];
      if (json['is_success'] != true || data is! List || paginator is! Map) {
        throw const HubException('Invalid outlet response.');
      }
      final currentLast = int.tryParse('${paginator['lastPage']}');
      final currentTotal = int.tryParse('${paginator['total']}');
      if (currentLast == null ||
          currentLast < 1 ||
          currentLast > 100000 ||
          currentTotal == null ||
          currentTotal < 0 ||
          (lastPage != null && currentLast != lastPage) ||
          (total != null && currentTotal != total)) {
        throw const HubException('Invalid outlet pagination.');
      }
      lastPage = currentLast;
      total = currentTotal;
      for (final entry in data) {
        if (entry is! Map ||
            (entry['id'] is! String && entry['id'] is! int) ||
            entry['name'] is! String ||
            (entry['name'] as String).trim().isEmpty) {
          throw const HubException('Invalid outlet response.');
        }
        final id = entry['id'].toString();
        if (id.trim().isEmpty || !ids.add(id)) {
          throw const HubException('Invalid outlet response.');
        }
        final companyId = entry['company_id'];
        if (companyId != null && companyId is! String) {
          throw const HubException('Invalid outlet response.');
        }
        outlets.add(
          HubOutlet(id, entry['name'] as String, companyId as String?),
        );
      }
      if (outlets.length > total || (page < lastPage && data.isEmpty)) {
        throw const HubException('Invalid outlet pagination.');
      }
      if (page == lastPage) {
        if (outlets.length != total) {
          throw const HubException('Invalid outlet pagination.');
        }
        return outlets;
      }
    }
  }

  Future<String> signIn({
    required String email,
    required String password,
    required String licenseKey,
  }) async => (await signInWithExpiry(
    email: email,
    password: password,
    licenseKey: licenseKey,
  )).token;

  Future<HubLogin> signInWithExpiry({
    required String email,
    required String password,
    required String licenseKey,
  }) async {
    final response = await _transport.request(
      'POST',
      _base.resolve('v2/login'),
      body: jsonEncode({
        'email': email,
        'password': password,
        'license_key': licenseKey,
      }),
    );
    _checkStatus(response.status);
    final json = _decode(response.body);
    final data = json['data'];
    if (json['is_success'] != true ||
        data is! Map ||
        data['access_token'] is! String ||
        (data['access_token'] as String).isEmpty) {
      throw const HubException('Invalid sign-in response.');
    }
    final now = DateTime.now().toUtc();
    DateTime? expiry;
    if (data['expires_at'] != null) {
      final raw = data['expires_at'];
      if (raw is! String ||
          (expiry = DateTime.tryParse(raw)?.toUtc()) == null) {
        throw const HubException('Invalid session expiry.');
      }
    }
    if (data['expires_in'] != null) {
      final seconds = int.tryParse('${data['expires_in']}');
      if (seconds == null || seconds <= 0) {
        throw const HubException('Invalid session expiry.');
      }
      final candidate = now.add(Duration(seconds: seconds));
      if (expiry == null || candidate.isBefore(expiry)) expiry = candidate;
    }
    if (expiry != null && !expiry.isAfter(now)) {
      throw const HubException('Session expired. Sign in again.');
    }
    return HubLogin(data['access_token'] as String, expiry);
  }

  Future<Map<String, dynamic>> verifyUser(String token) async {
    final response = await _transport.request(
      'GET',
      _base.resolve('user'),
      token: token,
    );
    _checkStatus(response.status);
    final user = _decode(response.body);
    if (user['id'] == null || user['name'] is! String) {
      throw const HubException('Invalid user response.');
    }
    return user;
  }

  void _checkStatus(int status) {
    if (status == 401 || status == 403) {
      throw const HubException('Sign-in failed or session expired.');
    }
    if (status < 200 || status >= 300) {
      throw const HubException('Hub request failed. Please try again.');
    }
  }

  Map<String, dynamic> _decode(String body) {
    try {
      final value = jsonDecode(body);
      if (value is Map<String, dynamic>) return value;
    } on FormatException {
      // Do not include response bodies in errors: they may contain secrets.
    }
    throw const HubException('Invalid response from Hub.');
  }
}

class HubLogin {
  const HubLogin(this.token, this.expiresAt);
  final String token;
  final DateTime? expiresAt;
}

class HubCompany {
  const HubCompany({required this.id, required this.name});
  final String id;
  final String name;
}

class HubOutlet {
  const HubOutlet(this.id, this.name, this.companyId);
  final String id;
  final String name;
  final String? companyId;
}

class HubException implements Exception {
  const HubException(this.message);
  final String message;
  @override
  String toString() => message;
}

class HubResponse {
  const HubResponse(this.status, this.body);
  final int status;
  final String body;
}

abstract interface class HubTransport {
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  });
}

class IoHubTransport implements HubTransport {
  @override
  Future<HubResponse> request(
    String method,
    Uri uri, {
    String? body,
    String? token,
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .openUrl(method, uri)
          .timeout(const Duration(seconds: 20));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      headers.forEach(request.headers.set);
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(body);
      }
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 20));
      return HubResponse(response.statusCode, text);
    } on SocketException {
      throw const HubException(
        'Could not connect to Hub. Check your connection.',
      );
    } on TimeoutException {
      throw const HubException('Hub request timed out. Please try again.');
    } on HttpException {
      throw const HubException('Hub request failed. Please try again.');
    } finally {
      client.close(force: true);
    }
  }
}

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores only an authorized offline scope; Hub passwords and tokens are not
/// persisted. Expiry must come from the verified login response when provided.
class HubLocalSessionStore {
  HubLocalSessionStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _key = 'hub_local_session_v1';
  static const offlineLimit = Duration(
    hours: int.fromEnvironment('HUB_OFFLINE_HOURS', defaultValue: 24),
  );

  Future<void> save(HubLocalSession session) =>
      _storage.write(key: _key, value: jsonEncode(session.toJson()));

  Future<HubLocalSession?> read({
    required String environment,
    DateTime? now,
  }) async {
    final encoded = await _storage.read(key: _key);
    if (encoded == null) return null;
    try {
      final json = jsonDecode(encoded);
      if (json is! Map<String, dynamic>) return null;
      final session = HubLocalSession.fromJson(json);
      final current = (now ?? DateTime.now()).toUtc();
      if (session.environment != environment) return null;
      if (current.isBefore(session.verifiedAt) ||
          !current.isBefore(session.expiresAt)) {
        await clear();
        return null;
      }
      return session;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> clear() => _storage.delete(key: _key);
}

class HubLocalSession {
  const HubLocalSession({
    required this.environment,
    required this.companyId,
    required this.outletId,
    this.companyName = '',
    this.outletName = '',
    this.user = '',
    required this.verifiedAt,
    required this.expiresAt,
  });
  final String environment;
  final String companyId;
  final String outletId;
  final String companyName;
  final String outletName;
  final String user;
  final DateTime verifiedAt;
  final DateTime expiresAt;

  factory HubLocalSession.fromJson(Map<String, dynamic> json) {
    final environment = json['environment'];
    final companyId = json['company_id'];
    final outletId = json['outlet_id'];
    final verifiedAt = DateTime.tryParse('${json['verified_at']}')?.toUtc();
    final expiresAt = DateTime.tryParse('${json['expires_at']}')?.toUtc();
    if (environment is! String ||
        environment.trim().isEmpty ||
        companyId is! String ||
        companyId.trim().isEmpty ||
        outletId is! String ||
        outletId.trim().isEmpty ||
        verifiedAt == null ||
        expiresAt == null ||
        !expiresAt.isAfter(verifiedAt)) {
      throw const FormatException('Invalid local session.');
    }
    return HubLocalSession(
      environment: environment,
      companyId: companyId,
      outletId: outletId,
      companyName: json['company_name'] is String
          ? json['company_name'] as String
          : '',
      outletName: json['outlet_name'] is String
          ? json['outlet_name'] as String
          : '',
      user: json['user'] is String ? json['user'] as String : '',
      verifiedAt: verifiedAt,
      expiresAt: expiresAt,
    );
  }

  Map<String, String> toJson() => {
    'environment': environment,
    'company_id': companyId,
    'outlet_id': outletId,
    'company_name': companyName,
    'outlet_name': outletName,
    'user': user,
    'verified_at': verifiedAt.toUtc().toIso8601String(),
    'expires_at': expiresAt.toUtc().toIso8601String(),
  };
}

import 'dart:convert';

import 'hub_api.dart';
import 'hub_auth_client.dart';

class HubCategoriesClient {
  HubCategoriesClient({HubTransport? transport})
    : _transport = transport ?? IoHubTransport();
  final HubTransport _transport;

  Future<List<HubCategory>> fetchAll(String token, String companyId) async {
    final categories = <HubCategory>[];
    final ids = <String>{};
    int? total;
    int? lastPage;
    for (var page = 1; ; page++) {
      final response = await _transport.request(
        'GET',
        HubApi.base
            .resolve('v2/categories/list')
            .replace(queryParameters: {'page': '$page'}),
        token: token,
      );
      if (response.status == 401 || response.status == 403) {
        throw const HubException(
          'Session expired or access denied. Sign in again.',
        );
      }
      if (response.status != 200) {
        throw const HubException('Could not retrieve categories from Hub.');
      }
      try {
        final body = jsonDecode(response.body);
        if (body is! Map ||
            body['is_success'] != true ||
            body['data'] is! List ||
            body['paginator'] is! Map) {
          throw const FormatException();
        }
        final paginator = body['paginator'] as Map;
        final currentTotal = int.tryParse('${paginator['total']}');
        final currentLast = int.tryParse('${paginator['lastPage']}');
        if (currentTotal == null ||
            currentTotal < 0 ||
            currentLast == null ||
            currentLast < 1 ||
            currentLast > 100000 ||
            (total != null && total != currentTotal) ||
            (lastPage != null && lastPage != currentLast)) {
          throw const FormatException();
        }
        total = currentTotal;
        lastPage = currentLast;
        final rows = body['data'] as List;
        for (final row in rows) {
          if (row is! Map ||
              row['id'] is! String ||
              (row['id'] as String).trim().isEmpty ||
              row['name'] is! String ||
              (row['name'] as String).trim().isEmpty ||
              row['company_id'] != companyId ||
              !ids.add(row['id'] as String)) {
            throw const FormatException();
          }
          categories.add(
            HubCategory(
              id: row['id'] as String,
              name: (row['name'] as String).trim(),
              companyId: companyId,
              color: row['color'],
              createdAt: row['created_at'],
              updatedAt: row['updated_at'],
            ),
          );
        }
        if (categories.length > total || (page < lastPage && rows.isEmpty)) {
          throw const FormatException();
        }
        if (page == lastPage) {
          if (categories.length != total) throw const FormatException();
          return categories;
        }
      } on FormatException {
        throw const HubException('Invalid or out-of-scope category response.');
      }
    }
  }
}

class HubCategory {
  const HubCategory({
    required this.id,
    required this.name,
    required this.companyId,
    this.color,
    this.createdAt,
    this.updatedAt,
  });
  final String id;
  final String name;
  final String companyId;
  final Object? color;
  final Object? createdAt;
  final Object? updatedAt;
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'company_id': companyId,
    'color': color,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };
}

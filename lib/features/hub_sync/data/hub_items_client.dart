import 'dart:convert';

import 'hub_auth_client.dart';

/// Reads the verified page-based item response. This does not establish scope.
class HubItemsClient {
  HubItemsClient({HubTransport? transport})
    : _transport = transport ?? IoHubTransport();
  final HubTransport _transport;
  static final _endpoint = Uri.parse(
    'https://mts-pos-staging.laravel.cloud/api/v2/items/list',
  );

  Future<List<Map<String, dynamic>>> fetchAll(
    String token, {
    required String outletId,
    void Function(int page, int lastPage)? onProgress,
  }) async {
    if (outletId.trim().isEmpty) {
      throw const HubException('Select an outlet before fetching items.');
    }
    final items = <Map<String, dynamic>>[];
    final itemIds = <String>{};
    int? lastPage;
    int? total;
    for (var page = 1; ; page++) {
      final response = await _transport.request(
        'GET',
        _endpoint.replace(queryParameters: {'page': '$page'}),
        token: token,
        headers: {'outlet-id': outletId},
      );
      if (response.status == 401 || response.status == 403) {
        throw const HubException(
          'Session expired or access denied. Sign in again.',
        );
      }
      if (response.status != 200) {
        throw const HubException('Could not retrieve items from Hub.');
      }
      try {
        final body = jsonDecode(response.body);
        if (body is! Map<String, dynamic> ||
            body['is_success'] != true ||
            body['data'] is! List ||
            body['paginator'] is! Map) {
          throw const FormatException();
        }
        final paginator = body['paginator'] as Map;
        final currentLastPage = int.tryParse('${paginator['lastPage']}');
        final currentTotal = int.tryParse('${paginator['total']}');
        if (currentLastPage == null ||
            currentLastPage < 1 ||
            currentLastPage > 100000 ||
            currentTotal == null ||
            currentTotal < 0 ||
            (lastPage != null && lastPage != currentLastPage) ||
            (total != null && total != currentTotal)) {
          throw const FormatException();
        }
        lastPage = currentLastPage;
        total = currentTotal;
        final pageItems = body['data'] as List;
        for (final item in pageItems) {
          if (item is! Map<String, dynamic>) throw const FormatException();
          final id = item['id'];
          if (id is! String || id.isEmpty || !itemIds.add(id)) {
            throw const FormatException();
          }
          items.add(item);
        }
        if (items.length > total || (page < lastPage && pageItems.isEmpty)) {
          throw const FormatException();
        }
        onProgress?.call(page, lastPage);
        if (page == lastPage) {
          if (items.length != total) throw const FormatException();
          return items;
        }
      } on FormatException {
        throw const HubException(
          'Invalid or inconsistent item pagination response.',
        );
      }
    }
  }
}

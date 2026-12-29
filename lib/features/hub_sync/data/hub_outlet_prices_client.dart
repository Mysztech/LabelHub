import 'dart:convert';

import 'hub_api.dart';
import 'hub_auth_client.dart';

/// Reads a single observed price page. A page is not a complete price list,
/// and no claim is made about authorization or effective-price rules.
class HubOutletPricesClient {
  HubOutletPricesClient({HubTransport? transport})
    : _transport = transport ?? IoHubTransport();

  final HubTransport _transport;

  /// Returns records only after all reported pages pass consistency checks.
  Future<List<Map<String, dynamic>>> fetchAll(
    String token, {
    int maxPages = 1000,
  }) async {
    final rows = <Map<String, dynamic>>[];
    final seenIds = <String>{};
    int? total;
    int? lastPage;
    int? perPage;
    for (var page = 1; page <= maxPages; page++) {
      final result = await fetchPage(token, page: page);
      if ((total != null && total != result.total) ||
          (lastPage != null && lastPage != result.lastPage) ||
          (perPage != null && perPage != result.perPage)) {
        throw const HubException('Outlet price pagination changed.');
      }
      total = result.total;
      lastPage = result.lastPage;
      perPage = result.perPage;
      for (final row in result.prices) {
        final id = row['id'];
        if (id is! String || id.isEmpty || !seenIds.add(id)) {
          throw const HubException('Invalid or duplicate outlet price record.');
        }
        rows.add(row);
      }
      if (rows.length > total || (page < lastPage && result.prices.isEmpty)) {
        throw const HubException('Incomplete outlet price pagination.');
      }
      if (page == lastPage) {
        if (rows.length != total) {
          throw const HubException('Incomplete outlet price pagination.');
        }
        return List.unmodifiable(rows);
      }
    }
    throw const HubException('Outlet price page limit reached.');
  }

  Future<HubOutletPricesPage> fetchPage(
    String token, {
    required int page,
  }) async {
    if (page < 1) throw ArgumentError.value(page, 'page');
    final response = await _transport.request(
      'GET',
      HubApi.base
          .resolve('v2/item-outlet-prices/list')
          .replace(queryParameters: {'page': '$page'}),
      token: token,
    );
    if (response.status == 401 || response.status == 403) {
      throw const HubException(
        'Session expired or access denied. Sign in again.',
      );
    }
    if (response.status != 200) {
      throw const HubException('Could not retrieve outlet prices from Hub.');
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
      final total = int.tryParse('${paginator['total']}');
      final lastPage = int.tryParse('${paginator['lastPage']}');
      final count = int.tryParse('${paginator['count']}');
      final perPage = int.tryParse('${paginator['perPage']}');
      final data = body['data'] as List;
      if (total == null ||
          total < 0 ||
          lastPage == null ||
          lastPage < 1 ||
          page > lastPage ||
          count == null ||
          count != data.length ||
          perPage == null ||
          perPage < 1 ||
          count > perPage ||
          count > total) {
        throw const FormatException();
      }
      final rows = <Map<String, dynamic>>[];
      for (final row in data) {
        if (row is! Map<String, dynamic>) throw const FormatException();
        rows.add(Map.unmodifiable(row));
      }
      return HubOutletPricesPage(
        page: page,
        total: total,
        lastPage: lastPage,
        perPage: perPage,
        prices: List.unmodifiable(rows),
      );
    } on FormatException {
      throw const HubException('Invalid outlet price response.');
    }
  }
}

class HubOutletPricesPage {
  const HubOutletPricesPage({
    required this.page,
    required this.total,
    required this.lastPage,
    required this.perPage,
    required this.prices,
  });
  final int page;
  final int total;
  final int lastPage;
  final int perPage;
  final List<Map<String, dynamic>> prices;
}

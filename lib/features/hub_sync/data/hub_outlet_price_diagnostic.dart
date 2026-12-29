import 'hub_outlet_prices_client.dart';

/// A read-only scan of observed pages, not a guarantee of a stable snapshot.
class HubOutletPriceDiagnostic {
  const HubOutletPriceDiagnostic(this.client);
  final HubOutletPricesClient client;

  Future<HubPriceDiagnosticResult> scan({
    required String token,
    required String itemId,
    required Set<String> outletIds,
    int maxPages = 1000,
  }) async {
    if (itemId.trim().isEmpty ||
        outletIds.isEmpty ||
        outletIds.any((id) => id.trim().isEmpty) ||
        maxPages < 1) {
      throw ArgumentError(
        'Item, outlets and positive page limit are required.',
      );
    }
    final matches = <Map<String, dynamic>>[];
    final seenIds = <String>{};
    int? total;
    int? lastPage;
    int? perPage;
    var scanned = 0;
    var count = 0;
    for (var page = 1; page <= maxPages; page++) {
      late final HubOutletPricesPage response;
      try {
        response = await client.fetchPage(token, page: page);
      } on Exception {
        return HubPriceDiagnosticResult(
          matches: List.unmodifiable(matches),
          pagesScanned: scanned,
          lastPage: lastPage,
          complete: false,
          reason: 'Could not read page $page.',
        );
      }
      if ((total != null && response.total != total) ||
          (lastPage != null && response.lastPage != lastPage) ||
          (perPage != null && response.perPage != perPage)) {
        return HubPriceDiagnosticResult(
          matches: List.unmodifiable(matches),
          pagesScanned: scanned,
          lastPage: lastPage,
          complete: false,
          reason: 'Pagination changed on page $page.',
        );
      }
      total = response.total;
      lastPage = response.lastPage;
      perPage = response.perPage;
      for (final row in response.prices) {
        final id = row['id'];
        if (id is! String || id.isEmpty || !seenIds.add(id)) {
          return HubPriceDiagnosticResult(
            matches: List.unmodifiable(matches),
            pagesScanned: scanned,
            lastPage: lastPage,
            complete: false,
            reason: 'Missing or repeated record ID on page $page.',
          );
        }
        if (row['item_id'] == itemId && outletIds.contains(row['outlet_id'])) {
          matches.add({
            for (final key in [
              'id',
              'item_id',
              'outlet_id',
              'variant_key',
              'selling_price',
              'deleted_at',
            ])
              key: row[key],
          });
        }
      }
      scanned++;
      count += response.prices.length;
      if (page == lastPage) {
        return HubPriceDiagnosticResult(
          matches: List.unmodifiable(matches),
          pagesScanned: scanned,
          lastPage: lastPage,
          complete: count == total,
          reason: count == total
              ? null
              : 'Record count does not match the paginator.',
        );
      }
      if (response.prices.isEmpty || count >= total) {
        return HubPriceDiagnosticResult(
          matches: List.unmodifiable(matches),
          pagesScanned: scanned,
          lastPage: lastPage,
          complete: false,
          reason: 'Pagination ended unexpectedly.',
        );
      }
    }
    return HubPriceDiagnosticResult(
      matches: List.unmodifiable(matches),
      pagesScanned: scanned,
      lastPage: lastPage,
      complete: false,
      reason: 'Page limit reached.',
    );
  }
}

class HubPriceDiagnosticResult {
  const HubPriceDiagnosticResult({
    required this.matches,
    required this.pagesScanned,
    required this.lastPage,
    required this.complete,
    required this.reason,
  });
  final List<Map<String, dynamic>> matches;
  final int pagesScanned;
  final int? lastPage;

  /// All reported pages were read consistently; this does not prove snapshot completeness.
  final bool complete;
  final String? reason;
}

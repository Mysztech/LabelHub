/// Relationship evidence from data already obtained within an authorized scope.
/// This does not establish that an item is sellable or that the data is complete.
class HubOutletRelationships {
  const HubOutletRelationships();

  /// Returns an explicit, non-deleted price row for an exact key. The caller
  /// must establish that this row is the effective price; precedence is not
  /// defined by the API schema.
  String? explicitOutletPrice({
    required String itemId,
    required String outletId,
    required String variantKey,
    required List<Map<String, dynamic>> prices,
  }) {
    final matchingKeys = prices
        .where(
          (row) =>
              row['item_id'] == itemId &&
              row['outlet_id'] == outletId &&
              row['variant_key'] == variantKey,
        )
        .toList();
    if (matchingKeys.any((row) => !row.containsKey('deleted_at'))) {
      throw const FormatException('Outlet price deletion status is missing.');
    }
    final matches = matchingKeys
        .where((row) => row['deleted_at'] == null)
        .toList();
    if (matches.length > 1) {
      throw const FormatException('Ambiguous outlet price.');
    }
    if (matches.isEmpty) return null;
    final price = matches.single['selling_price'];
    if (price is! String ||
        price.trim().isEmpty ||
        double.tryParse(price)?.isFinite != true) {
      throw const FormatException('Invalid outlet selling price.');
    }
    return price;
  }

  List<HubOutletCandidate> match({
    required String companyId,
    required String outletId,
    required Map<String, Object?> outlet,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> itemOutlets,
    required List<Map<String, dynamic>> inventories,
    required List<Map<String, dynamic>> inventoryOutlets,
  }) {
    if (companyId.isEmpty ||
        outletId.isEmpty ||
        outlet['id'] != outletId ||
        outlet['company_id'] != companyId) {
      throw const FormatException(
        'Outlet company does not match the requested scope.',
      );
    }
    final itemIds = <String>{};
    final inventoryById = <String, Map<String, dynamic>>{};
    for (final inventory in inventories) {
      final id = inventory['id'];
      if (id is! String ||
          id.isEmpty ||
          inventory['company_id'] != companyId ||
          inventoryById.containsKey(id)) {
        throw const FormatException('Invalid or out-of-scope inventory.');
      }
      inventoryById[id] = inventory;
    }
    final directlyLinked = itemOutlets
        .where((row) => row['outlet_id'] == outletId)
        .map((row) => row['item_id'])
        .whereType<String>()
        .toSet();
    final inventoryLinked = inventoryOutlets
        .where((row) => row['outlet_id'] == outletId)
        .map((row) => row['inventory_id'])
        .whereType<String>()
        .toSet();
    final candidates = <HubOutletCandidate>[];
    for (final item in items) {
      final id = item['id'];
      if (id is! String || id.isEmpty || !itemIds.add(id)) {
        throw const FormatException('Invalid or duplicate item ID.');
      }
      final inventoryId = item['inventory_id'];
      if (inventoryId != null && inventoryId is! String) {
        throw const FormatException('Invalid inventory ID.');
      }
      final inventory = inventoryId == null ? null : inventoryById[inventoryId];
      final direct = directlyLinked.contains(id);
      final viaInventory =
          inventory != null && inventoryLinked.contains(inventoryId);
      if (direct || viaInventory) {
        candidates.add(
          HubOutletCandidate(
            item: item,
            directItemOutlet: direct,
            inventoryOutlet: viaInventory,
            inventoryEnabled: inventory?['is_enabled'] as bool?,
          ),
        );
      }
    }
    return candidates;
  }
}

class HubOutletCandidate {
  const HubOutletCandidate({
    required this.item,
    required this.directItemOutlet,
    required this.inventoryOutlet,
    required this.inventoryEnabled,
  });
  final Map<String, dynamic> item;
  final bool directItemOutlet;
  final bool inventoryOutlet;
  final bool? inventoryEnabled;
}

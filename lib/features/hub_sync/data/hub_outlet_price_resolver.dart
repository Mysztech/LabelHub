import 'hub_outlet_relationships.dart';

/// Resolves only explicitly non-variant items from a complete price scan.
class HubOutletPriceResolver {
  const HubOutletPriceResolver();

  Map<String, dynamic> resolve(
    Map<String, dynamic> item,
    String outletId,
    List<Map<String, dynamic>> prices,
  ) {
    if (item['variants_enabled'] != false) {
      throw const FormatException('Outlet-priced variants cannot be verified.');
    }
    final id = item['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Item ID is missing.');
    }
    final price = const HubOutletRelationships().explicitOutletPrice(
      itemId: id,
      outletId: outletId,
      variantKey: '',
      prices: prices,
    );
    if (price == null) {
      throw const FormatException('No active outlet price found.');
    }
    return {...item, 'price': price, 'outlet_pricing_enabled': false};
  }
}

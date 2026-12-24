import 'dart:convert';

/// Hub variant values. A present price is the verified full selling price.
class HubVariant {
  const HubVariant({
    required this.id,
    required this.name,
    this.sku,
    this.barcode,
    this.rawPrice,
  });
  final String id;
  final String name;
  final String? sku;
  final String? barcode;
  final Object? rawPrice;

  static List<HubVariant> parse(Object? source) {
    final decoded = source is String ? jsonDecode(source) : source;
    if (decoded is! List) {
      throw const FormatException('Invalid variant details.');
    }
    final ids = <String>{};
    return decoded.map((row) {
      if (row is! Map ||
          row['id'] is! String ||
          (row['id'] as String).trim().isEmpty ||
          !ids.add(row['id'] as String) ||
          row['name'] is! String ||
          (row['name'] as String).trim().isEmpty ||
          (row['sku'] != null && row['sku'] is! String) ||
          (row['barcode'] != null && row['barcode'] is! String) ||
          (row['price'] != null &&
              row['price'] is! String &&
              row['price'] is! num)) {
        throw const FormatException('Invalid variant details.');
      }
      return HubVariant(
        id: row['id'] as String,
        name: row['name'] as String,
        sku: row['sku'] as String?,
        barcode: row['barcode'] as String?,
        rawPrice: row['price'],
      );
    }).toList();
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'sku': sku,
    'barcode': barcode,
    'price': rawPrice,
  };
}

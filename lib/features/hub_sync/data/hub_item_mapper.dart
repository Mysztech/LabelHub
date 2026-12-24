import '../../../core/validation/import_validation_service.dart';
import '../../templates/domain/entities/import_template.dart';

/// Maps one Hub item without repairing barcodes or assuming outlet prices.
class HubItemMapper {
  const HubItemMapper();

  HubMappedItem map(
    Map<String, dynamic> item,
    ImportTemplate template, {
    Set<String> existingBarcodes = const {},
  }) {
    final id = item['id'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Item ID is missing.');
    }
    final name = _text(item['name'], 'name');
    final sku = _text(item['sku'], 'SKU');
    final barcode = _text(item['barcode'], 'barcode');
    if (RegExp(r'^\d+\.0+$').hasMatch(barcode)) {
      throw const FormatException(
        'Barcode looks like a decimal number; verify it at the source.',
      );
    }
    final price = item['price'];
    if (price != null && price is! String && price is! num) {
      throw const FormatException('Invalid price.');
    }
    final priceText = price?.toString() ?? '';
    if (priceText.isNotEmpty &&
        (double.tryParse(priceText) == null ||
            !double.parse(priceText).isFinite)) {
      throw const FormatException('Invalid price.');
    }
    if (item['variants_enabled'] == true &&
        item['outlet_pricing_enabled'] == true) {
      throw const HubUnsupportedFeatureException(
        'Products with variants and outlet-specific pricing are not supported.',
      );
    }
    if (item['variants_enabled'] == true) {
      throw const HubUnsupportedFeatureException(
        'Products with variants are not supported.',
      );
    }
    if (item['outlet_pricing_enabled'] == true) {
      throw const HubUnsupportedFeatureException(
        'Products with outlet-specific pricing are not supported.',
      );
    }
    final values = <String, String>{
      'item_name': name,
      'item_code': sku,
      'barcode': barcode,
      'price': priceText,
      'unit': _text(item['unit'], 'unit'),
    };
    final headers = values.keys.toList();
    final validation = const ImportValidationService().validate(
      template: template,
      headers: headers,
      rows: [headers.map((key) => values[key]!).toList()],
      columnMapping: {for (final key in headers) key: key},
      existingBarcodeValues: existingBarcodes,
    );
    return HubMappedItem(id, validation.rows.single);
  }

  String _text(Object? value, String field) {
    if (value == null) return '';
    if (value is! String) {
      throw FormatException('Invalid $field; expected text.');
    }
    return value;
  }
}

class HubUnsupportedFeatureException extends FormatException {
  const HubUnsupportedFeatureException(super.message);
}

class HubMappedItem {
  const HubMappedItem(this.externalId, this.row);
  final String externalId;
  final ValidatedImportRow row;
}

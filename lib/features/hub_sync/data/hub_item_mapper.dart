import '../../../core/validation/import_validation_service.dart';
import '../../templates/domain/entities/import_template.dart';
import 'hub_variant.dart';

/// Maps one Hub item without repairing barcodes or assuming outlet prices.
class HubItemMapper {
  const HubItemMapper();

  /// Maps an individual variant with its own verified price and identity.
  /// The caller must validate the parent scope and persist the parent/variant
  /// identity together; variant IDs alone need not be globally unique.
  HubMappedItem mapVariant(
    Map<String, dynamic> parent,
    HubVariant variant,
    ImportTemplate template,
  ) {
    final parentId = parent['id'];
    if (parentId is! String || parentId.trim().isEmpty) {
      throw const FormatException('Item ID is missing.');
    }
    if (variant.name.trim().isEmpty) {
      throw const FormatException('Variant name is missing.');
    }
    if (parent['outlet_pricing_enabled'] == true) {
      throw const HubUnsupportedFeatureException(
        'The outlet-specific selling price could not be verified for this variant.',
      );
    }
    final parentName = _text(parent['name'], 'name').trim();
    final mapped = map({
      ...parent,
      'id': variant.id,
      'name': parentName.isEmpty
          ? variant.name
          : '$parentName - ${variant.name}',
      'sku': variant.sku,
      'barcode': variant.barcode,
      'price': variant.rawPrice,
      'variants_enabled': false,
    }, template);
    return HubMappedItem(
      mapped.externalId,
      ValidatedImportRow(
        rowNumber: mapped.row.rowNumber,
        values: {
          ...mapped.row.values,
          'hub_parent_item_id': parentId,
          'hub_variant_id': variant.id,
          'hub_variant_name': variant.name,
          'hub_variant_price_missing': (variant.rawPrice == null).toString(),
        },
        issues: mapped.row.issues,
      ),
    );
  }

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
        'The outlet-specific selling price could not be verified for these variants.',
      );
    }
    if (item['variants_enabled'] == true) {
      throw const HubUnsupportedFeatureException(
        'Select an individual variant to import this product.',
      );
    }
    if (item['outlet_pricing_enabled'] == true) {
      throw const HubUnsupportedFeatureException(
        'The outlet-specific selling price could not be verified for this product.',
      );
    }
    final values = <String, String>{
      'item_name': name,
      'item_code': sku,
      'barcode': barcode,
      'category': _text(item['category'], 'category'),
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
    final row = validation.rows.single;
    return HubMappedItem(
      id,
      ValidatedImportRow(
        rowNumber: row.rowNumber,
        values: {
          ...row.values,
          'category_id': _text(item['category_id'], 'category ID'),
          'hub_company_id': _text(item['hub_company_id'], 'company ID'),
          'hub_environment': _text(item['hub_environment'], 'environment'),
        },
        issues: row.issues,
      ),
    );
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

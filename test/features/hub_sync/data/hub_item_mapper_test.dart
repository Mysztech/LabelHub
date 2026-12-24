import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_item_mapper.dart';
import 'package:labelhub/features/templates/data/builtin_templates.dart';

void main() {
  const mapper = HubItemMapper();
  Map<String, dynamic> item() => {
    'id': 'item-1',
    'name': 'Burger',
    'sku': 'FOOD-BUR-001',
    'barcode': '001234',
    'price': 12.5,
    'unit': null,
    'variants_enabled': false,
    'outlet_pricing_enabled': false,
  };

  test('maps numeric price and preserves leading zeroes', () {
    final mapped = mapper.map(item()..['unit'] = 'pcs', productTemplate);
    expect(mapped.externalId, 'item-1');
    expect(mapped.row.isValid, isTrue);
    expect(mapped.row.values['barcode'], '001234');
    expect(mapped.row.values['price'], '12.5');
    expect(mapped.row.values['item_name'], 'Burger');
    expect(mapped.row.values['unit'], 'pcs');
  });

  test('accepts absent optional pricing flags without inventing a price', () {
    final source = item()
      ..remove('variants_enabled')
      ..remove('outlet_pricing_enabled')
      ..['price'] = null;
    expect(mapper.map(source, productTemplate).row.values['price'], '');
  });

  test('flags decimal-looking barcode without changing it', () {
    expect(
      () =>
          mapper.map(item()..['barcode'] = '9550001112223.0', productTemplate),
      throwsFormatException,
    );
  });

  test('uses shared validation for collisions and invalid barcodes', () {
    expect(
      mapper
          .map(item(), productTemplate, existingBarcodes: {'001234'})
          .row
          .isValid,
      isFalse,
    );
    expect(
      mapper
          .map(item()..['barcode'] = 'bad\nbarcode', productTemplate)
          .row
          .isValid,
      isFalse,
    );
  });

  test('rejects uncertain pricing and invalid price or numeric barcode', () {
    expect(
      () => mapper.map(
        item()..['outlet_pricing_enabled'] = true,
        productTemplate,
      ),
      throwsFormatException,
    );
    expect(
      () => mapper.map(item()..['variants_enabled'] = true, productTemplate),
      throwsFormatException,
    );
    expect(
      () => mapper.map(item()..['price'] = 'free', productTemplate),
      throwsFormatException,
    );
    expect(
      () => mapper.map(item()..['barcode'] = 123, productTemplate),
      throwsFormatException,
    );
  });

  test('supports nullable optional fields', () {
    final mapped = mapper.map(
      item()
        ..['sku'] = null
        ..['barcode'] = null
        ..['price'] = null,
      productTemplate,
    );
    expect(mapped.row.isValid, isTrue);
    expect(mapped.row.values['price'], '');
  });

  test('reports unsupported features while preserving data validation', () {
    void expectUnsupported(Map<String, dynamic> value, String message) {
      expect(
        () => mapper.map(value, productTemplate),
        throwsA(
          isA<HubUnsupportedFeatureException>().having(
            (e) => e.message,
            'message',
            message,
          ),
        ),
      );
    }

    expectUnsupported(
      item()..['variants_enabled'] = true,
      'Products with variants are not supported.',
    );
    expectUnsupported(
      item()..['outlet_pricing_enabled'] = true,
      'Products with outlet-specific pricing are not supported.',
    );
    expectUnsupported(
      item()
        ..['variants_enabled'] = true
        ..['outlet_pricing_enabled'] = true,
      'Products with variants and outlet-specific pricing are not supported.',
    );
    expect(
      () => mapper.map(
        item()
          ..['variants_enabled'] = true
          ..['price'] = 'invalid',
        productTemplate,
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          'Invalid price.',
        ),
      ),
    );
  });
}

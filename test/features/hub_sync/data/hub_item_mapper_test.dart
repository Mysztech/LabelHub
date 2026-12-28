import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/printing/label_printer.dart';
import 'package:labelhub/core/printing/tspl_label_command_encoder.dart';
import 'package:labelhub/features/hub_sync/data/hub_item_mapper.dart';
import 'package:labelhub/features/hub_sync/data/hub_variant.dart';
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

  test(
    'maps a variant using its own full price, identity and optional barcode',
    () {
      final parent = item()..['price'] = 99;
      final variant = mapper.mapVariant(
        parent,
        const HubVariant(id: 'variant-small', name: 'Kecik', rawPrice: 15),
        productTemplate,
      );
      expect(variant.row.isValid, isTrue);
      expect(variant.externalId, 'variant-small');
      expect(variant.row.values['hub_parent_item_id'], 'item-1');
      expect(variant.row.values['hub_variant_id'], 'variant-small');
      expect(variant.row.values['item_name'], 'Burger - Kecik');
      expect(variant.row.values['price'], '15');
      expect(variant.row.values['barcode'], '');
      final missing = mapper.mapVariant(
        parent,
        const HubVariant(id: 'v2', name: 'Besar'),
        productTemplate,
      );
      expect(missing.row.values['price'], '');
      String encoded(HubMappedItem value) => String.fromCharCodes(
        const TsplLabelCommandEncoder().encode(
          PrintRequest(
            recordIds: [value.externalId],
            labelWidthMm: 40,
            labelHeightMm: 30,
            isProductTextOnly: true,
            labels: [
              PrintLabelData(
                primaryText: value.row.values['item_name']!,
                secondaryText: value.row.values['price']!,
                barcodeValue: value.row.values['barcode']!,
                copies: 1,
              ),
            ],
          ),
        ),
      );
      expect(encoded(variant), contains('15.00'));
      expect(encoded(missing), isNot(contains('0.00')));
      final iceCream = mapper.mapVariant(
        {'id': 'ice', 'name': 'ICE CREAM', 'variants_enabled': true},
        const HubVariant(id: 'small', name: 'Kecik', rawPrice: 15),
        productTemplate,
      );
      final commands = encoded(iceCream);
      expect(commands, contains('15.00'));
      expect(commands, isNot(contains('BARCODE')));
      expect(
        () => mapper.mapVariant(
          parent..['outlet_pricing_enabled'] = true,
          const HubVariant(id: 'v', name: 'A', rawPrice: 15),
          productTemplate,
        ),
        throwsA(isA<HubUnsupportedFeatureException>()),
      );
    },
  );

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
      'Select an individual variant to import this product.',
    );
    expectUnsupported(
      item()..['outlet_pricing_enabled'] = true,
      'The outlet-specific selling price could not be verified for this product.',
    );
    expectUnsupported(
      item()
        ..['variants_enabled'] = true
        ..['outlet_pricing_enabled'] = true,
      'The outlet-specific selling price could not be verified for these variants.',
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

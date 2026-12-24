import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/data/hub_variant.dart';

void main() {
  test('preserves variant identity and raw null and numeric prices', () {
    final variants = HubVariant.parse(
      '[{"id":"v1","name":"Siakap","price":100,"sku":null,"barcode":null},{"id":"v2","name":"Stim 3 Rasa","price":null,"sku":"SKU2","barcode":"00123"}]',
    );
    expect(variants.first.toJson(), {
      'id': 'v1',
      'name': 'Siakap',
      'sku': null,
      'barcode': null,
      'price': 100,
    });
    expect(variants.last.toJson(), {
      'id': 'v2',
      'name': 'Stim 3 Rasa',
      'sku': 'SKU2',
      'barcode': '00123',
      'price': null,
    });
  });

  test('rejects duplicate or missing variant identity', () {
    expect(
      () => HubVariant.parse([
        {'id': 'v', 'name': 'A'},
        {'id': 'v', 'name': 'B'},
      ]),
      throwsFormatException,
    );
    expect(
      () => HubVariant.parse([
        {'name': 'A'},
      ]),
      throwsFormatException,
    );
  });
}

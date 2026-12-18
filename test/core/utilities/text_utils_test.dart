import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/utilities/text_utils.dart';

void main() {
  test('formats decimal prices for display and leaves other text alone', () {
    expect(TextUtils.formatPrice('RM 7'), 'RM 7.00');
    expect(TextUtils.formatPrice('2.5'), '2.50');
    expect(TextUtils.formatPrice('RM12.9'), 'RM 12.90');
    expect(TextUtils.formatPrice('1.995'), '2.00');
    expect(TextUtils.formatPrice('.5'), '0.50');
    expect(TextUtils.formatPrice('1e3'), '1000.00');
    expect(TextUtils.formatPrice(''), '');
    expect(TextUtils.formatPrice('not a price'), 'not a price');
    expect(TextUtils.productPrice('2.5'), 'RM 2.50 /KG');
  });
  test('formats price per kilogram without duplicating KG', () {
    expect(TextUtils.pricePerKg('12.50'), 'RM 12.50 /KG');
    expect(TextUtils.pricePerKg('12.50 / kg'), 'RM 12.50 / kg');
    expect(TextUtils.pricePerKg('RM 8.60 /KG'), 'RM 8.60 /KG');
    expect(TextUtils.pricePerKg(''), '');
  });

  group('TextUtils', () {
    test('does not split short text', () {
      final result = TextUtils.splitToTwoLines('Short item', limit: 18);
      expect(result, ['Short item']);
    });

    test('splits long text at last space', () {
      final result = TextUtils.splitToTwoLines(
        'Delicious Blueberry Muffin',
        limit: 18,
      );
      expect(result, ['Delicious', 'Blueberry Muffin']);
    });

    test('hard splits long text without space', () {
      final result = TextUtils.splitToTwoLines(
        'Supercalifragilisticexpialidocious',
        limit: 18,
      );
      expect(result, ['Supercalifragilist', 'icexpialidocious']);
    });

    test('handles exactly 18 characters without splitting', () {
      final result = TextUtils.splitToTwoLines('EighteenCharacters', limit: 18);
      expect(result, ['EighteenCharacters']);
    });
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/hub_sync/presentation/license_key_formatter.dart';

void main() {
  final formatter = LicenseKeyFormatter();
  TextEditingValue edit(String text, int offset) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: offset),
  );

  test(
    'formats typed digits and accepts pasted keys with or without separators',
    () {
      var value = TextEditingValue.empty;
      for (final digit in '12345678901234567890'.split('')) {
        value = formatter.formatEditUpdate(
          value,
          edit(value.text + digit, value.text.length + 1),
        );
      }
      expect(value.text, '12345-67890-12345-67890');
      for (final input in ['12345678901234567890', '12345-67890-12345-67890']) {
        final result = formatter.formatEditUpdate(
          TextEditingValue.empty,
          edit(input, input.length),
        );
        expect(result.text, '12345-67890-12345-67890');
        expect(result.selection.baseOffset, 23);
      }
    },
  );

  test(
    'ignores non-digits and limits the formatted value to 23 characters',
    () {
      const input = 'abc12345678901234567890xyz999';
      final result = formatter.formatEditUpdate(
        TextEditingValue.empty,
        edit(input, input.length),
      );
      expect(result.text, '12345-67890-12345-67890');
      expect(result.selection.baseOffset, 23);
    },
  );

  test('backspace after a separator removes the preceding digit', () {
    final result = formatter.formatEditUpdate(
      edit('12345-678', 6),
      edit('12345678', 5),
    );
    expect(result.text, '12346-78');
    expect(result.selection.baseOffset, 4);
  });

  test('preserves cursor position for insertion and selection replacement', () {
    final inserted = formatter.formatEditUpdate(
      edit('12345-678', 2),
      edit('129345-678', 3),
    );
    expect(inserted.text, '12934-5678');
    expect(inserted.selection.baseOffset, 3);
    final replacement = formatter.formatEditUpdate(
      const TextEditingValue(
        text: '12345-67890',
        selection: TextSelection(baseOffset: 2, extentOffset: 8),
      ),
      edit('12990', 3),
    );
    expect(replacement.text, '12990');
    expect(replacement.selection.baseOffset, 3);
  });
}

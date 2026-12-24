import 'package:flutter/services.dart';

class LicenseKeyFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = newValue.text;
    var selection = newValue.selection;
    // Backspace immediately after a separator removes the preceding character.
    final oldOffset = oldValue.selection.baseOffset;
    if (oldValue.selection.isCollapsed &&
        selection.isCollapsed &&
        oldOffset > 1 &&
        oldOffset <= oldValue.text.length &&
        oldValue.text[oldOffset - 1] == '-' &&
        text == oldValue.text.replaceRange(oldOffset - 1, oldOffset, '') &&
        selection.baseOffset == oldOffset - 1) {
      text = text.replaceRange(oldOffset - 2, oldOffset - 1, '');
      selection = TextSelection.collapsed(offset: oldOffset - 2);
    }

    final characters = text.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final limited = characters.length > 20
        ? characters.substring(0, 20)
        : characters;
    final buffer = StringBuffer();
    for (var i = 0; i < limited.length; i++) {
      if (i > 0 && i % 5 == 0) buffer.write('-');
      buffer.write(limited[i]);
    }
    int mapOffset(int offset) {
      if (offset < 0) return -1;
      final end = offset.clamp(0, text.length);
      final count = text
          .substring(0, end)
          .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
          .length
          .clamp(0, limited.length);
      var result = count == 0 ? 0 : count + (count - 1) ~/ 5;
      if (end > 0 &&
          text[end - 1] == '-' &&
          count > 0 &&
          count % 5 == 0 &&
          count < limited.length) {
        result++;
      }
      return result;
    }

    return TextEditingValue(
      text: buffer.toString(),
      selection: TextSelection(
        baseOffset: mapOffset(selection.baseOffset),
        extentOffset: mapOffset(selection.extentOffset),
        affinity: selection.affinity,
        isDirectional: selection.isDirectional,
      ),
    );
  }
}

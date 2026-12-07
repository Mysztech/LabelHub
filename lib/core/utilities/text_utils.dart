/// Utility for handling text layouts.
class TextUtils {
  /// Wraps without discarding characters, breaking long words when necessary.
  static List<String> wrapLines(String text, int limit) {
    final lines = <String>[];
    var remaining = text.trim();
    while (remaining.length > limit) {
      final space = remaining.lastIndexOf(' ', limit);
      final end = space > 0 ? space : limit;
      lines.add(remaining.substring(0, end));
      remaining = remaining.substring(end).trimLeft();
    }
    lines.add(remaining);
    return lines;
  }

  static String productPrice(String value, {bool perKg = true}) {
    var price = value.trim();
    if (price.isEmpty) return '';
    if (!RegExp(
      r'^RM(?=\s|[0-9.,+\-]|$)',
      caseSensitive: false,
    ).hasMatch(price)) {
      price = 'RM $price';
    }
    final unit = RegExp(r'\s*(?:/\s*)?kg$', caseSensitive: false);
    if (perKg && !unit.hasMatch(price)) {
      price = '$price /KG';
    } else if (!perKg) {
      price = price.replaceFirst(unit, '').trimRight();
    }
    return price;
  }

  static String pricePerKg(String value) => productPrice(value);

  /// Splits a string into at most two lines, attempting to wrap at a space
  /// before the [limit] characters. If no space is found, it hard-splits at the limit.
  static List<String> splitToTwoLines(
    String text, {
    int limit = 16,
    int? limitLine2,
  }) {
    final secondLimit = limitLine2 ?? limit;
    if (text.length <= limit) {
      return [text];
    }

    final firstPart = text.substring(0, limit);
    final lastSpaceIndex = firstPart.lastIndexOf(' ');

    String line1;
    String line2;

    if (lastSpaceIndex > 0) {
      line1 = text.substring(0, lastSpaceIndex).trim();
      line2 = text.substring(lastSpaceIndex).trim();
    } else {
      line1 = text.substring(0, limit);
      line2 = text.substring(limit).trim();
    }

    if (line2.length > secondLimit) {
      line2 = line2.substring(0, secondLimit);
    }

    return [line1, line2];
  }
}

/// Identifies common placeholders used when a product has no barcode.
bool isMissingBarcode(String value) {
  final trimmed = value.trim();
  return trimmed.isEmpty || trimmed == '-' || trimmed == '—' || trimmed == '–';
}

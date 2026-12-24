import 'dart:convert';

/// Produces a shareable report from item fields only, never from the session.
class HubSkippedReport {
  const HubSkippedReport();

  static const _fields = [
    'id',
    'name',
    'sku',
    'barcode',
    'price',
    'unit',
    'variants_enabled',
    'variant_option_json',
    'outlet_pricing_enabled',
    'variant_id',
    'variant_name',
    'variant_sku',
    'variant_barcode',
    'variant_price',
  ];

  String encode(Map<String, List<Map<String, dynamic>>> groups) {
    final report = <String, Object?>{
      'skipped_count': groups.values.fold<int>(
        0,
        (sum, items) => sum + items.length,
      ),
      'groups': [
        for (final group in groups.entries)
          {
            'reason': group.key,
            'count': group.value.length,
            'items': [
              for (final item in group.value)
                {
                  for (final field in _fields)
                    field: field == 'variant_option_json'
                        ? _variantDetails(item[field])
                        : _sanitize(item[field]),
                  'validation_reason': group.key,
                },
            ],
          },
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(report);
  }

  Object? _variantDetails(Object? value) {
    if (value is! String) return _sanitize(value);
    try {
      return _sanitize(jsonDecode(value));
    } on FormatException {
      // Do not copy unparseable text that may contain embedded credentials.
      return '[Unparseable variant details omitted]';
    }
  }

  Object? _sanitize(Object? value) {
    if (value is List) return value.map(_sanitize).toList();
    if (value is Map) {
      return {
        for (final entry in value.entries)
          if (entry.key is String)
            entry.key as String: _isSensitive(entry.key as String)
                ? '[redacted]'
                : _sanitize(entry.value),
      };
    }
    if (value == null || value is bool || value is num || value is String) {
      return value;
    }
    return '[unsupported value]';
  }

  bool _isSensitive(String key) {
    final normalized = key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    return [
      'token',
      'password',
      'passwd',
      'credential',
      'secret',
      'license',
      'licence',
      'authorization',
      'apikey',
      'cookie',
    ].any(normalized.contains);
  }
}

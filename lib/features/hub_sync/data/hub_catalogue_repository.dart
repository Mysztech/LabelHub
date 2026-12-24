import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../templates/domain/entities/import_template.dart';
import 'hub_item_mapper.dart';
import 'hub_api.dart';
import 'hub_variant.dart';

/// Stores items fetched for a selected company and outlet.
class HubCatalogueRepository {
  HubCatalogueRepository(this._database, {Uuid uuid = const Uuid()})
    : _uuid = uuid;
  final AppDatabase _database;
  final Uuid _uuid;

  // The V2 items endpoint filters by the authenticated outlet-id header.
  static const bool outletScopedResponseConfirmed = true;

  Future<List<String?>> syncItems({
    required String companyId,
    required String outletId,
    required ImportTemplate template,
    required List<Map<String, dynamic>> items,
    List<HubVariant?>? variants,
    bool outletScopeConfirmed = outletScopedResponseConfirmed,
  }) async {
    if (variants != null && variants.length != items.length) {
      throw ArgumentError('Each item must have a matching variant entry.');
    }
    final results = <String?>[];
    for (var index = 0; index < items.length; index++) {
      final item = items[index];
      try {
        verifyScope(
          item,
          companyId,
          outletId,
          outletScopeConfirmed: outletScopeConfirmed,
        );
        await upsertVerifiedItems(
          companyId: companyId,
          outletId: outletId,
          template: template,
          items: [item],
          variants: [variants?[index]],
        );
        results.add(null);
      } on FormatException catch (error) {
        results.add(error.message);
      }
    }
    return results;
  }

  static void verifyScope(
    Map<String, dynamic> item,
    String companyId,
    String outletId, {
    bool outletScopeConfirmed = outletScopedResponseConfirmed,
  }) {
    if (companyId.trim().isEmpty ||
        outletId.trim().isEmpty ||
        (item.containsKey('company_id') &&
            item['company_id']?.toString() != companyId) ||
        (item.containsKey('outlet_id') &&
            item['outlet_id']?.toString() != outletId) ||
        (!outletScopeConfirmed &&
            (!item.containsKey('company_id') ||
                !item.containsKey('outlet_id')))) {
      throw const FormatException(
        'Item company and outlet membership could not be verified.',
      );
    }
  }

  Future<void> upsertVerifiedItems({
    required String companyId,
    required String outletId,
    required ImportTemplate template,
    required List<Map<String, dynamic>> items,
    List<HubVariant?>? variants,
  }) async {
    if (variants != null && variants.length != items.length) {
      throw ArgumentError('Each item must have a matching variant entry.');
    }
    const mapper = HubItemMapper();
    final records = <DatabaseHubCatalogueInsert>[];
    for (var index = 0; index < items.length; index++) {
      final item = {
        ...items[index],
        'hub_company_id': companyId,
        'hub_environment': HubApi.base.toString(),
      };
      final variant = variants?[index];
      final mapped = variant == null
          ? mapper.map(item, template)
          : mapper.mapVariant(item, variant, template);
      if (!mapped.row.isValid) {
        throw const FormatException('A Hub item failed catalogue validation.');
      }
      records.add(
        DatabaseHubCatalogueInsert(
          externalId: variant == null
              ? mapped.externalId
              : item['id'] as String,
          variantId: variant?.id,
          record: DatabaseRecordInsert(
            id: _uuid.v4(),
            reference: mapped.row.values['item_code'] ?? '',
            barcodeValue: mapped.row.values[template.barcodeFieldKey] ?? '',
            values: mapped.row.values,
          ),
        ),
      );
    }
    await _database.upsertTemplate(
      id: template.id,
      name: template.name,
      description: template.description,
      barcodeType: template.barcodeFormat.name,
      barcodeFieldKey: template.barcodeFieldKey,
      isSystemTemplate: true,
    );
    await _database.upsertHubCatalogue(
      environment: HubApi.base.toString(),
      companyId: companyId,
      outletId: outletId,
      templateId: template.id,
      items: records,
    );
  }
}

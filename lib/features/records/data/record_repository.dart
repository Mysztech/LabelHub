import '../../../core/database/app_database.dart';
import '../../../core/utilities/barcode_value.dart';
import '../domain/entities/catalogue_record.dart';

/// Owns catalogue record persistence and maps database rows to domain records.
class RecordRepository {
  RecordRepository(
    this._database, {
    String? environment,
    String? companyId,
    String? outletId,
    bool Function()? scopeIsValid,
    Map<String, String> additionalOutlets = const {},
  }) : _environment = environment,
       _companyId = companyId,
       _outletId = outletId,
       _scopeIsValid = scopeIsValid,
       _additionalOutlets = Map.unmodifiable(additionalOutlets);

  final AppDatabase _database;
  final String? _environment;
  final String? _companyId;
  final String? _outletId;
  final bool Function()? _scopeIsValid;
  final Map<String, String> _additionalOutlets;

  bool get _active {
    try {
      return _scopeIsValid?.call() ?? true;
    } catch (_) {
      return false;
    }
  }

  String? get environment => _active ? _environment : null;
  String? get companyId => _active ? _companyId : null;
  String? get outletId => _active ? _outletId : null;

  Future<List<CatalogueRecord>> list() async {
    final initiallyActive = _active;
    var records = await _database.recordsForHubScope(
      environment: environment,
      companyId: companyId,
      outletId: outletId,
      additionalOutletIds: _active
          ? _additionalOutlets.keys.toList()
          : const [],
    );
    if (initiallyActive && !_active) {
      records = await _database.recordsForHubScope();
    }
    return records.map(_fromDatabase).toList();
  }

  Future<CatalogueRecord?> getById(String id) async {
    final initiallyActive = _active;
    var record = await _database.recordByIdForHubScope(
      id,
      environment: environment,
      companyId: companyId,
      outletId: outletId,
      additionalOutletIds: _active
          ? _additionalOutlets.keys.toList()
          : const [],
    );
    if (initiallyActive && !_active) {
      record = await _database.recordByIdForHubScope(id);
    }
    return record == null ? null : _fromDatabase(record);
  }

  Future<bool> hasDuplicateBarcode(CatalogueRecord record) async {
    if (isMissingBarcode(record.barcodeValue)) {
      return false;
    }
    final initiallyActive = _active;
    final found = await _database.barcodeExistsForAnotherRecord(
      templateId: record.templateId,
      barcodeValue: record.barcodeValue,
      recordId: record.id,
      environment: environment,
      companyId: companyId,
      outletId: record.hubOutletId ?? outletId,
    );
    if (initiallyActive && !_active) {
      return _database.barcodeExistsForAnotherRecord(
        templateId: record.templateId,
        barcodeValue: record.barcodeValue,
        recordId: record.id,
      );
    }
    return found;
  }

  Future<void> save(CatalogueRecord record) async {
    if (await getById(record.id) == null) {
      throw StateError('Record is outside the current catalogue.');
    }
    return _database.updateRecord(
      id: record.id,
      reference: record.reference,
      barcodeValue: record.barcodeValue,
      values: record.values,
    );
  }

  Future<void> delete(CatalogueRecord record) async {
    if (await getById(record.id) == null) {
      throw StateError('Record is outside the current catalogue.');
    }
    await _database.deleteRecord(record.id);
  }

  Future<void> deleteMany(Iterable<CatalogueRecord> records) async {
    for (final record in records) {
      await delete(record);
    }
  }

  CatalogueRecord _fromDatabase(DatabaseRecord record) {
    return CatalogueRecord(
      id: record.id,
      templateId: record.templateId,
      reference: record.reference,
      barcodeValue: record.barcodeValue,
      values: record.values,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
      hubOutletId: record.hubOutletId,
      hubOutletName: _additionalOutlets[record.hubOutletId],
    );
  }
}

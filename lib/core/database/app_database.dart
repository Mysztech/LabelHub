import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Owns the offline SQLite database and applies schema migrations.
///
/// Tables are deliberately created with versioned SQL during the foundation
/// phase. Feature repositories can move to generated Drift tables without
/// changing the database file or the application's public contracts.
class AppDatabase {
  AppDatabase._(this._executor);

  final QueryExecutor _executor;
  static const _executorUser = _AppDatabaseExecutorUser();

  static Future<AppDatabase> open() async {
    final directory = await getApplicationDocumentsDirectory();
    final databaseFile = File(path.join(directory.path, 'labelhub.sqlite'));
    final executor = NativeDatabase.createInBackground(databaseFile);
    await executor.ensureOpen(_executorUser);
    final database = AppDatabase._(executor);
    await database._migrate();
    return database;
  }

  /// Creates an isolated database for repository tests.
  static Future<AppDatabase> openForTesting(QueryExecutor executor) async {
    await executor.ensureOpen(_executorUser);
    final database = AppDatabase._(executor);
    await database._migrate();
    return database;
  }

  Future<void> _migrate() async {
    await _executor.runCustom('PRAGMA foreign_keys = ON');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS app_metadata (
        key TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS templates (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        barcode_type TEXT NOT NULL,
        barcode_field_key TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        is_system_template INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS import_batches (
        id TEXT PRIMARY KEY NOT NULL,
        template_id TEXT NOT NULL,
        file_name TEXT NOT NULL,
        total_rows INTEGER NOT NULL,
        valid_rows INTEGER NOT NULL,
        invalid_rows INTEGER NOT NULL,
        imported_at TEXT NOT NULL,
        status TEXT NOT NULL,
        FOREIGN KEY(template_id) REFERENCES templates(id)
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS records (
        id TEXT PRIMARY KEY NOT NULL,
        template_id TEXT NOT NULL,
        import_batch_id TEXT,
        record_reference TEXT NOT NULL,
        barcode_value TEXT NOT NULL,
        values_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY(template_id) REFERENCES templates(id),
        FOREIGN KEY(import_batch_id) REFERENCES import_batches(id)
      )
    ''');
    await _executor.runCustom(
      'CREATE INDEX IF NOT EXISTS records_barcode_idx ON records(barcode_value)',
    );
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS print_jobs (
        id TEXT PRIMARY KEY NOT NULL,
        printer_name TEXT NOT NULL,
        label_layout_id TEXT NOT NULL,
        record_count INTEGER NOT NULL,
        copies INTEGER NOT NULL,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        completed_at TEXT,
        error_message TEXT
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS printer_profiles (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        printer_kind TEXT NOT NULL,
        printer_protocol TEXT NOT NULL,
        address TEXT NOT NULL,
        port INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS hub_outlet_items (
        company_id TEXT NOT NULL,
        outlet_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        values_json TEXT NOT NULL,
        PRIMARY KEY (company_id, outlet_id, item_id)
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS hub_catalogue_links (
        company_id TEXT NOT NULL,
        outlet_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        record_id TEXT NOT NULL UNIQUE REFERENCES records(id) ON DELETE CASCADE,
        PRIMARY KEY (company_id, outlet_id, item_id)
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS hub_categories (
        company_id TEXT NOT NULL,
        category_id TEXT NOT NULL,
        values_json TEXT NOT NULL,
        PRIMARY KEY (company_id, category_id)
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS hub_scoped_catalogue_links (
        environment TEXT NOT NULL,
        company_id TEXT NOT NULL,
        outlet_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        record_id TEXT NOT NULL UNIQUE REFERENCES records(id) ON DELETE CASCADE,
        PRIMARY KEY (environment, company_id, outlet_id, item_id)
      )
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS hub_scoped_variant_links (
        environment TEXT NOT NULL,
        company_id TEXT NOT NULL,
        outlet_id TEXT NOT NULL,
        parent_item_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        record_id TEXT NOT NULL UNIQUE REFERENCES records(id) ON DELETE CASCADE,
        PRIMARY KEY (environment, company_id, outlet_id, parent_item_id, variant_id)
      )
    ''');
    // Existing releases used the production endpoint exclusively.
    await _executor.runCustom('''
      INSERT OR IGNORE INTO hub_scoped_catalogue_links
        (environment, company_id, outlet_id, item_id, record_id)
      SELECT 'https://mysztech.com/api/', company_id, outlet_id, item_id, record_id
      FROM hub_catalogue_links
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS hub_scoped_categories (
        environment TEXT NOT NULL, company_id TEXT NOT NULL,
        category_id TEXT NOT NULL, values_json TEXT NOT NULL,
        PRIMARY KEY (environment, company_id, category_id)
      )
    ''');
    await _executor.runCustom('''
      INSERT OR IGNORE INTO hub_scoped_categories
      SELECT 'https://mysztech.com/api/', company_id, category_id, values_json
      FROM hub_categories
    ''');
    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS hub_scoped_outlet_items (
        environment TEXT NOT NULL, company_id TEXT NOT NULL,
        outlet_id TEXT NOT NULL, item_id TEXT NOT NULL, values_json TEXT NOT NULL,
        PRIMARY KEY (environment, company_id, outlet_id, item_id)
      )
    ''');
    await _executor.runCustom('''
      INSERT OR IGNORE INTO hub_scoped_outlet_items
      SELECT 'https://mysztech.com/api/', company_id, outlet_id, item_id, values_json
      FROM hub_outlet_items
    ''');
  }

  Future<void> upsertHubCategories({
    String environment = 'https://mysztech.com/api/',
    required String companyId,
    required List<Map<String, Object?>> categories,
  }) async {
    if (environment.trim().isEmpty || companyId.trim().isEmpty) {
      throw ArgumentError('Company ID is required.');
    }
    final transaction = _executor.beginTransaction();
    try {
      await transaction.ensureOpen(_executorUser);
      final ids = <String>{};
      for (final category in categories) {
        final id = category['id'];
        if (id is! String ||
            id.trim().isEmpty ||
            category['company_id'] != companyId ||
            !ids.add(id)) {
          throw const FormatException('Invalid or out-of-scope category.');
        }
        await transaction.runInsert(
          '''
          INSERT INTO hub_scoped_categories (environment, company_id, category_id, values_json)
          VALUES (?, ?, ?, ?)
          ON CONFLICT(environment, company_id, category_id) DO UPDATE SET values_json = excluded.values_json
        ''',
          [environment, companyId, id, jsonEncode(category)],
        );
      }
      await transaction.send();
    } catch (_) {
      await transaction.rollback();
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> hubCategories(
    String companyId, {
    String environment = 'https://mysztech.com/api/',
  }) async {
    final rows = await _executor.runSelect(
      'SELECT values_json FROM hub_scoped_categories WHERE environment = ? AND company_id = ? ORDER BY category_id',
      [environment, companyId],
    );
    return rows
        .map(
          (row) => Map<String, dynamic>.from(
            jsonDecode(row['values_json'] as String) as Map,
          ),
        )
        .toList();
  }

  /// Applies validated Hub records without modifying imported records.
  Future<void> upsertHubCatalogue({
    String environment = 'https://mysztech.com/api/',
    required String companyId,
    required String outletId,
    required String templateId,
    required List<DatabaseHubCatalogueInsert> items,
  }) async {
    if (environment.trim().isEmpty ||
        companyId.trim().isEmpty ||
        outletId.trim().isEmpty) {
      throw ArgumentError('Company and outlet IDs are required.');
    }
    final transaction = _executor.beginTransaction();
    try {
      await transaction.ensureOpen(_executorUser);
      final seen = <String>{};
      final now = DateTime.now().toUtc().toIso8601String();
      for (final item in items) {
        final variantId = item.variantId;
        final identity = jsonEncode([item.externalId, variantId]);
        if (item.externalId.trim().isEmpty ||
            (variantId != null && variantId.trim().isEmpty) ||
            !seen.add(identity)) {
          throw ArgumentError('Duplicate or missing item ID.');
        }
        final links = variantId == null
            ? await transaction.runSelect(
                'SELECT record_id FROM hub_scoped_catalogue_links WHERE environment = ? AND company_id = ? AND outlet_id = ? AND item_id = ?',
                [environment, companyId, outletId, item.externalId],
              )
            : await transaction.runSelect(
                'SELECT record_id FROM hub_scoped_variant_links WHERE environment = ? AND company_id = ? AND outlet_id = ? AND parent_item_id = ? AND variant_id = ?',
                [environment, companyId, outletId, item.externalId, variantId],
              );
        final recordId = links.isEmpty
            ? item.record.id
            : links.single['record_id'] as String;
        if (item.record.barcodeValue.isNotEmpty) {
          final conflicts = await transaction.runSelect(
            '''SELECT r.id FROM records r
               LEFT JOIN hub_scoped_catalogue_links h ON h.record_id = r.id
               WHERE r.template_id = ? AND r.barcode_value = ? AND r.id != ?
               AND (h.record_id IS NULL OR (h.environment = ? AND h.company_id = ? AND h.outlet_id = ?)) LIMIT 1''',
            [
              templateId,
              item.record.barcodeValue,
              recordId,
              environment,
              companyId,
              outletId,
            ],
          );
          if (conflicts.isNotEmpty) {
            throw const FormatException(
              'Barcode already exists in the catalogue.',
            );
          }
        }
        if (links.isEmpty) {
          await transaction.runInsert(
            '''
            INSERT INTO records (id, template_id, import_batch_id, record_reference, barcode_value, values_json, created_at, updated_at)
            VALUES (?, ?, NULL, ?, ?, ?, ?, ?)
          ''',
            [
              recordId,
              templateId,
              item.record.reference,
              item.record.barcodeValue,
              jsonEncode(item.record.values),
              now,
              now,
            ],
          );
          await transaction.runInsert(
            'INSERT INTO hub_scoped_catalogue_links (environment, company_id, outlet_id, item_id, record_id) VALUES (?, ?, ?, ?, ?)',
            [
              environment,
              companyId,
              outletId,
              variantId == null
                  ? item.externalId
                  : '__labelhub_variant__:$recordId',
              recordId,
            ],
          );
          if (variantId != null) {
            await transaction.runInsert(
              'INSERT INTO hub_scoped_variant_links (environment, company_id, outlet_id, parent_item_id, variant_id, record_id) VALUES (?, ?, ?, ?, ?, ?)',
              [
                environment,
                companyId,
                outletId,
                item.externalId,
                variantId,
                recordId,
              ],
            );
          }
        } else {
          await transaction.runUpdate(
            'UPDATE records SET record_reference = ?, barcode_value = ?, values_json = ?, updated_at = ? WHERE id = ?',
            [
              item.record.reference,
              item.record.barcodeValue,
              jsonEncode(item.record.values),
              now,
              recordId,
            ],
          );
        }
      }
      await transaction.send();
    } catch (_) {
      await transaction.rollback();
      rethrow;
    }
  }

  /// Atomically applies a batch of externally identified items to one outlet.
  Future<void> upsertHubOutletItems({
    String environment = 'https://mysztech.com/api/',
    required String companyId,
    required String outletId,
    required List<DatabaseHubItem> items,
  }) async {
    if (environment.trim().isEmpty ||
        companyId.trim().isEmpty ||
        outletId.trim().isEmpty) {
      throw ArgumentError('Company and outlet IDs are required.');
    }
    final transaction = _executor.beginTransaction();
    try {
      await transaction.ensureOpen(_executorUser);
      final ids = <String>{};
      for (final item in items) {
        if (item.id.trim().isEmpty || !ids.add(item.id)) {
          throw ArgumentError(
            'Item IDs must be present and unique in a batch.',
          );
        }
        await transaction.runInsert(
          '''
          INSERT INTO hub_scoped_outlet_items (environment, company_id, outlet_id, item_id, values_json)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(environment, company_id, outlet_id, item_id) DO UPDATE SET
            values_json = excluded.values_json
        ''',
          [environment, companyId, outletId, item.id, jsonEncode(item.values)],
        );
      }
      await transaction.send();
    } catch (_) {
      await transaction.rollback();
      rethrow;
    }
  }

  Future<List<DatabaseHubItem>> hubOutletItems({
    String environment = 'https://mysztech.com/api/',
    required String companyId,
    required String outletId,
  }) async {
    final rows = await _executor.runSelect(
      'SELECT item_id, values_json FROM hub_scoped_outlet_items WHERE environment = ? AND company_id = ? AND outlet_id = ? ORDER BY item_id',
      [environment, companyId, outletId],
    );
    return rows
        .map(
          (row) => DatabaseHubItem(
            id: row['item_id'] as String,
            values: Map<String, String>.from(
              jsonDecode(row['values_json'] as String) as Map,
            ),
          ),
        )
        .toList();
  }

  Future<void> close() => _executor.close();

  Future<void> upsertTemplate({
    required String id,
    required String name,
    required String description,
    required String barcodeType,
    required String barcodeFieldKey,
    required bool isSystemTemplate,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _executor.runInsert(
      '''
        INSERT INTO templates (
          id, name, description, barcode_type, barcode_field_key,
          created_at, updated_at, is_system_template
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          name = excluded.name,
          description = excluded.description,
          barcode_type = excluded.barcode_type,
          barcode_field_key = excluded.barcode_field_key,
          updated_at = excluded.updated_at,
          is_system_template = excluded.is_system_template
      ''',
      <Object?>[
        id,
        name,
        description,
        barcodeType,
        barcodeFieldKey,
        now,
        now,
        isSystemTemplate ? 1 : 0,
      ],
    );
  }

  Future<String?> metadataValue(String key) async {
    final rows = await _executor.runSelect(
      'SELECT value FROM app_metadata WHERE key = ?',
      <Object?>[key],
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<void> saveMetadata({required String key, required String value}) {
    return _executor.runInsert(
      '''
        INSERT INTO app_metadata (key, value) VALUES (?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
      ''',
      <Object?>[key, value],
    );
  }

  Future<Set<String>> barcodeValuesForTemplate(
    String templateId, {
    String? environment,
    String? companyId,
    String? outletId,
  }) async {
    final rows = await _executor.runSelect(
      '''SELECT r.barcode_value FROM records r
         LEFT JOIN hub_scoped_catalogue_links h ON h.record_id = r.id
         WHERE r.template_id = ? AND (h.record_id IS NULL OR
           (h.environment = ? AND h.company_id = ? AND h.outlet_id = ?))''',
      <Object?>[templateId, environment, companyId, outletId],
    );
    return rows
        .map((Map<String, Object?> row) => row['barcode_value'] as String)
        .toSet();
  }

  Future<List<DatabaseRecord>> records() async {
    final rows = await _executor.runSelect('''
        SELECT id, template_id, record_reference, barcode_value, values_json,
          created_at, updated_at
        FROM records
        ORDER BY updated_at DESC, record_reference COLLATE NOCASE ASC
      ''', const <Object?>[]);
    return rows.map(DatabaseRecord.fromRow).toList();
  }

  /// Local records and Hub records in the explicitly authorized outlets.
  Future<List<DatabaseRecord>> recordsForHubScope({
    String? environment,
    String? companyId,
    String? outletId,
    List<String> additionalOutletIds = const [],
  }) async {
    final rows = await _executor.runSelect(
      """
      SELECT r.id, r.template_id, r.record_reference, r.barcode_value,
        r.values_json, r.created_at, r.updated_at, h.outlet_id AS hub_outlet_id
      FROM records r
      LEFT JOIN hub_scoped_catalogue_links h ON h.record_id = r.id
      WHERE h.record_id IS NULL OR
        (h.environment = ? AND h.company_id = ? AND
          (h.outlet_id = ? OR h.outlet_id IN (SELECT value FROM json_each(?))))
      ORDER BY r.updated_at DESC, r.record_reference COLLATE NOCASE ASC
    """,
      [environment, companyId, outletId, jsonEncode(additionalOutletIds)],
    );
    return rows.map(DatabaseRecord.fromRow).toList();
  }

  Future<DatabaseRecord?> recordByIdForHubScope(
    String id, {
    String? environment,
    String? companyId,
    String? outletId,
    List<String> additionalOutletIds = const [],
  }) async {
    final rows = await _executor.runSelect(
      """
      SELECT r.id, r.template_id, r.record_reference, r.barcode_value,
        r.values_json, r.created_at, r.updated_at, h.outlet_id AS hub_outlet_id
      FROM records r
      LEFT JOIN hub_scoped_catalogue_links h ON h.record_id = r.id
      WHERE r.id = ? AND (h.record_id IS NULL OR
        (h.environment = ? AND h.company_id = ? AND
          (h.outlet_id = ? OR h.outlet_id IN (SELECT value FROM json_each(?)))))
    """,
      [id, environment, companyId, outletId, jsonEncode(additionalOutletIds)],
    );
    return rows.isEmpty ? null : DatabaseRecord.fromRow(rows.single);
  }

  Future<DatabaseRecord?> recordById(String id) async {
    final rows = await _executor.runSelect(
      '''
        SELECT id, template_id, record_reference, barcode_value, values_json,
          created_at, updated_at
        FROM records
        WHERE id = ?
      ''',
      <Object?>[id],
    );
    if (rows.isEmpty) {
      return null;
    }
    return DatabaseRecord.fromRow(rows.single);
  }

  Future<bool> barcodeExistsForAnotherRecord({
    required String templateId,
    required String barcodeValue,
    required String recordId,
    String? environment,
    String? companyId,
    String? outletId,
  }) async {
    final rows = await _executor.runSelect(
      '''
        SELECT r.id FROM records r
        LEFT JOIN hub_scoped_catalogue_links h ON h.record_id = r.id
        WHERE r.template_id = ? AND r.barcode_value = ? AND r.id != ?
          AND (h.record_id IS NULL OR
            (h.environment = ? AND h.company_id = ? AND h.outlet_id = ?))
        LIMIT 1
      ''',
      <Object?>[
        templateId,
        barcodeValue,
        recordId,
        environment,
        companyId,
        outletId,
      ],
    );
    return rows.isNotEmpty;
  }

  Future<void> updateRecord({
    required String id,
    required String reference,
    required String barcodeValue,
    required Map<String, String> values,
  }) {
    return _executor.runUpdate(
      '''
        UPDATE records
        SET record_reference = ?, barcode_value = ?, values_json = ?, updated_at = ?
        WHERE id = ?
      ''',
      <Object?>[
        reference,
        barcodeValue,
        jsonEncode(values),
        DateTime.now().toUtc().toIso8601String(),
        id,
      ],
    );
  }

  Future<void> deleteRecord(String id) {
    return _executor.runDelete('DELETE FROM records WHERE id = ?', <Object?>[
      id,
    ]);
  }

  Future<void> savePrintJob({
    required String id,
    required String printerName,
    required String labelLayoutId,
    required int recordCount,
    required int copies,
    required String status,
  }) {
    return _executor.runInsert(
      '''
        INSERT INTO print_jobs (
          id, printer_name, label_layout_id, record_count, copies, status,
          created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ''',
      <Object?>[
        id,
        printerName,
        labelLayoutId,
        recordCount,
        copies,
        status,
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }

  Future<void> completePrintJob({
    required String id,
    required String status,
    String? errorMessage,
  }) {
    return _executor.runUpdate(
      '''
        UPDATE print_jobs
        SET status = ?, completed_at = ?, error_message = ?
        WHERE id = ?
      ''',
      <Object?>[
        status,
        DateTime.now().toUtc().toIso8601String(),
        errorMessage,
        id,
      ],
    );
  }

  Future<List<DatabasePrintJob>> printJobs({int limit = 10}) async {
    final rows = await _executor.runSelect(
      '''
        SELECT id, printer_name, label_layout_id, record_count, copies, status,
          created_at, completed_at, error_message
        FROM print_jobs
        ORDER BY created_at DESC
        LIMIT ?
      ''',
      <Object?>[limit],
    );
    return rows.map(DatabasePrintJob.fromRow).toList();
  }

  Future<void> savePrinterProfile({
    required String id,
    required String name,
    required String printerKind,
    required String printerProtocol,
    required String address,
    int? port,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _executor.runInsert(
      '''
        INSERT INTO printer_profiles (
          id, name, printer_kind, printer_protocol, address, port,
          created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          name = excluded.name,
          printer_kind = excluded.printer_kind,
          printer_protocol = excluded.printer_protocol,
          address = excluded.address,
          port = excluded.port,
          updated_at = excluded.updated_at
      ''',
      <Object?>[
        id,
        name,
        printerKind,
        printerProtocol,
        address,
        port,
        now,
        now,
      ],
    );
  }

  Future<void> deletePrinterProfile(String id) {
    return _executor.runDelete(
      'DELETE FROM printer_profiles WHERE id = ?',
      <Object?>[id],
    );
  }

  Future<List<DatabasePrinterProfile>> printerProfiles() async {
    final rows = await _executor.runSelect('''
        SELECT id, name, printer_kind, printer_protocol, address, port,
          created_at, updated_at
        FROM printer_profiles
        ORDER BY name COLLATE NOCASE ASC
      ''', const <Object?>[]);
    return rows.map(DatabasePrinterProfile.fromRow).toList();
  }

  Future<void> saveImportBatch({
    required String batchId,
    required String templateId,
    required String fileName,
    required int totalRows,
    required int validRows,
    required int invalidRows,
    required List<DatabaseRecordInsert> records,
  }) async {
    final transaction = _executor.beginTransaction();
    try {
      await transaction.ensureOpen(_executorUser);
      final importedAt = DateTime.now().toUtc().toIso8601String();
      await transaction.runInsert(
        '''
          INSERT INTO import_batches (
            id, template_id, file_name, total_rows, valid_rows, invalid_rows,
            imported_at, status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        <Object?>[
          batchId,
          templateId,
          fileName,
          totalRows,
          validRows,
          invalidRows,
          importedAt,
          'completed',
        ],
      );
      for (final record in records) {
        await transaction.runInsert(
          '''
            INSERT INTO records (
              id, template_id, import_batch_id, record_reference,
              barcode_value, values_json, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          <Object?>[
            record.id,
            templateId,
            batchId,
            record.reference,
            record.barcodeValue,
            jsonEncode(record.values),
            importedAt,
            importedAt,
          ],
        );
      }
      await transaction.send();
    } catch (_) {
      await transaction.rollback();
      rethrow;
    }
  }
}

class DatabaseHubItem {
  const DatabaseHubItem({required this.id, required this.values});
  final String id;
  final Map<String, String> values;
}

class DatabaseHubCatalogueInsert {
  const DatabaseHubCatalogueInsert({
    required this.externalId,
    required this.record,
    this.variantId,
  });
  final String externalId;
  final DatabaseRecordInsert record;
  final String? variantId;
}

class _AppDatabaseExecutorUser implements QueryExecutorUser {
  const _AppDatabaseExecutorUser();

  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

/// A structured record prepared by a feature repository for local storage.
class DatabaseRecordInsert {
  const DatabaseRecordInsert({
    required this.id,
    required this.reference,
    required this.barcodeValue,
    required this.values,
  });

  final String id;
  final String reference;
  final String barcodeValue;
  final Map<String, String> values;
}

/// A row returned from local record storage.
class DatabaseRecord {
  const DatabaseRecord({
    required this.id,
    required this.templateId,
    required this.reference,
    required this.barcodeValue,
    required this.values,
    required this.createdAt,
    required this.updatedAt,
    this.hubOutletId,
  });

  factory DatabaseRecord.fromRow(Map<String, Object?> row) {
    final decodedValues =
        jsonDecode(row['values_json'] as String) as Map<String, dynamic>;
    return DatabaseRecord(
      id: row['id'] as String,
      templateId: row['template_id'] as String,
      reference: row['record_reference'] as String,
      barcodeValue: row['barcode_value'] as String,
      values: decodedValues.map(
        (String key, dynamic value) => MapEntry(key, value?.toString() ?? ''),
      ),
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      hubOutletId: row['hub_outlet_id'] as String?,
    );
  }

  final String id;
  final String templateId;
  final String reference;
  final String barcodeValue;
  final Map<String, String> values;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? hubOutletId;
}

/// A locally stored attempt to create and hand off a label print job.
class DatabasePrintJob {
  const DatabasePrintJob({
    required this.id,
    required this.printerName,
    required this.labelLayoutId,
    required this.recordCount,
    required this.copies,
    required this.status,
    required this.createdAt,
    required this.completedAt,
    required this.errorMessage,
  });

  factory DatabasePrintJob.fromRow(Map<String, Object?> row) {
    return DatabasePrintJob(
      id: row['id'] as String,
      printerName: row['printer_name'] as String,
      labelLayoutId: row['label_layout_id'] as String,
      recordCount: row['record_count'] as int,
      copies: row['copies'] as int,
      status: row['status'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      completedAt: row['completed_at'] == null
          ? null
          : DateTime.parse(row['completed_at'] as String),
      errorMessage: row['error_message'] as String?,
    );
  }

  final String id;
  final String printerName;
  final String labelLayoutId;
  final int recordCount;
  final int copies;
  final String status;
  final DateTime createdAt;
  final DateTime? completedAt;
  final String? errorMessage;
}

/// A user-configured destination retained for offline direct printing.
class DatabasePrinterProfile {
  const DatabasePrinterProfile({
    required this.id,
    required this.name,
    required this.printerKind,
    required this.printerProtocol,
    required this.address,
    required this.port,
    required this.createdAt,
    required this.updatedAt,
  });

  factory DatabasePrinterProfile.fromRow(Map<String, Object?> row) {
    return DatabasePrinterProfile(
      id: row['id'] as String,
      name: row['name'] as String,
      printerKind: row['printer_kind'] as String,
      printerProtocol: row['printer_protocol'] as String,
      address: row['address'] as String,
      port: row['port'] as int?,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  final String id;
  final String name;
  final String printerKind;
  final String printerProtocol;
  final String address;
  final int? port;
  final DateTime createdAt;
  final DateTime updatedAt;
}

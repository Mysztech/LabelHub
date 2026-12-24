import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/printing/label_printer.dart';
import '../../../core/printing/printer_catalog.dart';
import '../../../core/printing/tspl_label_command_encoder.dart';
import '../../../core/presentation/widgets/app_page_content.dart';
import '../../../core/presentation/widgets/page_heading.dart';
import '../../labels/data/label_print_settings_repository.dart';
import '../../labels/domain/entities/label_layout.dart';
import '../../hub_sync/presentation/hub_sign_in_controller.dart';
import '../../records/presentation/catalogue_repository_provider.dart';
import '../../records/domain/entities/catalogue_record.dart';
import '../data/direct_label_print_service.dart';
import '../data/printer_profile_repository.dart';
import '../domain/entities/printer_profile.dart';

class PrintingPage extends ConsumerStatefulWidget {
  const PrintingPage({
    this.initialRecordIds = const <String>[],
    this.initialRecordCopies = const <String, int>{},
    this.initialLayoutId,
    this.initialPrimaryFieldKey = 'item_name',
    this.initialSecondaryFieldKey = 'price',
    this.printerCatalog,
    super.key,
  });

  final List<String> initialRecordIds;
  final Map<String, int> initialRecordCopies;
  final String? initialLayoutId;
  final String initialPrimaryFieldKey;
  final String initialSecondaryFieldKey;
  final PrinterCatalog? printerCatalog;

  @override
  ConsumerState<PrintingPage> createState() => _PrintingPageState();
}

class _PrintingPageState extends ConsumerState<PrintingPage> {
  late final PrinterCatalog _printerCatalog;
  final Map<String, int> _recordCopies = <String, int>{};
  final _searchController = TextEditingController();
  List<PrinterDevice> _availablePrinters = const <PrinterDevice>[];
  List<CatalogueRecord> _records = const <CatalogueRecord>[];
  Object? _loadError;
  String? _printError;
  bool _isLoading = true;
  bool _isCalibratingMedia = false;
  bool _isPrinting = false;
  int _step = 0;
  bool _settingsLoaded = false;
  bool _printSucceeded = false;
  int _loadGeneration = 0;
  String _productSearch = '';
  String? _categoryKey;
  LabelLayout _layout = productLabelLayout;
  PrinterDevice? _selectedPrinter;
  late String _primaryFieldKey;
  late String _secondaryFieldKey;

  @override
  void initState() {
    super.initState();
    _printerCatalog = widget.printerCatalog ?? PrinterCatalog();
    for (final id in widget.initialRecordIds) {
      _recordCopies[id] = widget.initialRecordCopies[id] ?? 1;
    }
    for (final entry in widget.initialRecordCopies.entries) {
      if (entry.value > 0) {
        _recordCopies[entry.key] = entry.value;
      }
    }
    _layout = productLabelLayoutForId(widget.initialLayoutId);
    _primaryFieldKey = widget.initialPrimaryFieldKey;
    _secondaryFieldKey = widget.initialSecondaryFieldKey;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openRecord(CatalogueRecord record) async {
    await context.push('/records/${Uri.encodeComponent(record.id)}');
    if (mounted) await _load();
  }

  List<CatalogueRecord> get _selectedRecords => _records
      .where((CatalogueRecord record) => (_recordCopies[record.id] ?? 0) > 0)
      .toList();

  Future<void> _load() async {
    if (!mounted) {
      return;
    }
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final database = await ref.read(appDatabaseProvider.future);
      final defaultSettings = !_settingsLoaded && widget.initialLayoutId == null
          ? await LabelPrintSettingsRepository(database).load()
          : null;
      final printerProfiles = PrinterProfileRepository(database);
      final results = await Future.wait<Object?>(<Future<Object?>>[
        ref
            .read(catalogueRepositoryProvider.future)
            .then((repository) => repository.list()),
        printerProfiles.list(),
        printerProfiles.defaultProfileId(),
      ]);
      final records = results[0]! as List<CatalogueRecord>;
      final profiles = results[1]! as List<PrinterProfile>;
      final defaultProfileId = results[2] as String?;
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        if (defaultSettings != null) {
          _layout = defaultSettings.layout;
          _primaryFieldKey = defaultSettings.primaryFieldKey;
          _secondaryFieldKey = defaultSettings.secondaryFieldKey;
        }
        _settingsLoaded = true;
        _records = records;
        if (!_records.any((record) => record.categoryKey == _categoryKey)) {
          _categoryKey = null;
        }
        final recordIds = _records.map((record) => record.id).toSet();
        _recordCopies.removeWhere((String id, _) => !recordIds.contains(id));
        _availablePrinters = profiles
            .map((PrinterProfile profile) => profile.toDevice())
            .toList();
        final selectedPrinterIndex = _availablePrinters.indexWhere(
          (PrinterDevice printer) => printer.id == _selectedPrinter?.id,
        );
        if (selectedPrinterIndex >= 0) {
          _selectedPrinter = _availablePrinters[selectedPrinterIndex];
        } else {
          _selectedPrinter = null;
          for (var index = 0; index < profiles.length; index++) {
            final profile = profiles[index];
            if (profile.id == defaultProfileId) {
              _selectedPrinter = _availablePrinters[index];
              break;
            }
          }
        }
      });
    } on Exception catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadError = error);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _updateCopies(CatalogueRecord record, int copies) {
    setState(() {
      if (copies <= 0) {
        _recordCopies.remove(record.id);
      } else {
        _recordCopies[record.id] = copies;
      }
      _printError = null;
    });
  }

  Future<void> _print() async {
    final generation = _loadGeneration;
    final records = _selectedRecords;
    if (records.isEmpty ||
        _isPrinting ||
        _isCalibratingMedia ||
        _selectedPrinter == null) {
      return;
    }
    setState(() {
      _isPrinting = true;
      _printError = null;
      _printSucceeded = false;
    });

    try {
      final database = await ref.read(appDatabaseProvider.future);
      final repository = await ref.read(catalogueRepositoryProvider.future);
      final permitted = (await repository.list())
          .map((record) => record.id)
          .toSet();
      if (!mounted ||
          generation != _loadGeneration ||
          records.any((record) => !permitted.contains(record.id))) {
        return;
      }
      await DirectLabelPrintService(
        printerProfiles: PrinterProfileRepository(database),
        labelSettings: LabelPrintSettingsRepository(database),
        printerCatalog: _printerCatalog,
      ).print(
        records: records,
        recordCopies: _recordCopies,
        layout: _layout,
        primaryFieldKey: _primaryFieldKey,
        secondaryFieldKey: _secondaryFieldKey,
      );
      if (mounted) setState(() => _printSucceeded = true);
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _printError = _errorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _isPrinting = false);
      }
    }
  }

  Future<void> _calibrateMedia() async {
    if (_isPrinting || _isCalibratingMedia || _selectedPrinter == null) {
      return;
    }
    setState(() {
      _isCalibratingMedia = true;
      _printError = null;
    });
    try {
      final database = await ref.read(appDatabaseProvider.future);
      await DirectLabelPrintService(
        printerProfiles: PrinterProfileRepository(database),
        labelSettings: LabelPrintSettingsRepository(database),
        printerCatalog: _printerCatalog,
      ).calibrateMedia(layout: _layout);
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _printError = _errorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _isCalibratingMedia = false);
      }
    }
  }

  String _errorMessage(Object error) {
    final technicalMessage = error.toString().toLowerCase();
    if (technicalMessage.contains('bluetooth_scan') ||
        technicalMessage.contains('bluetooth_connect') ||
        technicalMessage.contains('nearby devices permission')) {
      return 'Allow Nearby devices permission to use paired Bluetooth printers, then try again.';
    }
    return switch (error) {
      TsplPrintingException exception => exception.message,
      PrinterProfileException exception => exception.message,
      PlatformException exception =>
        exception.message ?? 'The selected printer could not be reached.',
      DirectLabelPrintException exception => exception.message,
      _ => 'The labels could not be prepared for printing. Try again.',
    };
  }

  Future<void> _managePrinterProfiles() async {
    await context.push('/settings/printers');
    if (mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(hubSignInProvider, (previous, next) {
      if (previous?.asData?.value != next.asData?.value) {
        setState(() {
          _records = [];
          _recordCopies.clear();
          _categoryKey = null;
          _step = 0;
        });
        _load();
      }
    });
    return Material(
      color: Colors.transparent,
      child: AppPageContent(
        children: <Widget>[
          PageHeading(
            eyebrow: 'Output',
            title: 'Print labels',
            description:
                'Select products, choose a label, then review your print.',
          ),
          const SizedBox(height: 20),
          if (_isLoading)
            const _PrintingLoadingPanel()
          else if (_loadError != null)
            _PrintingLoadError(onRetry: _load)
          else if (_records.isEmpty)
            _NoRecordsToPrint(onImport: () => context.push('/imports'))
          else ...<Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < 3; i++)
                  Chip(
                    label: Text(['1. Products', '2. Label', '3. Review'][i]),
                    backgroundColor: i == _step
                        ? AppTheme.paleBlue
                        : Colors.white,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (_step == 0) ...[
              _RecordSelectionList(
                records: _records,
                recordCopies: _recordCopies,
                search: _productSearch,
                categoryKey: _categoryKey,
                searchController: _searchController,
                onOpenRecord: _openRecord,
                onSearchChanged: (value) =>
                    setState(() => _productSearch = value),
                onCategoryChanged: (value) =>
                    setState(() => _categoryKey = value),
                onUpdateCopies: _updateCopies,
                onSelectAll: () => setState(() {
                  for (final record in _records) {
                    _recordCopies.putIfAbsent(record.id, () => 1);
                  }
                }),
                onClearSelection: () => setState(_recordCopies.clear),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _selectedRecords.isEmpty
                    ? null
                    : () => setState(() => _step = 1),
                child: Text(
                  'Next: Choose label (${_selectedRecords.length} selected)',
                ),
              ),
            ] else if (_step == 1) ...[
              Text(
                'Choose label',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<LabelLayout>(
                initialValue: _layout,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Label and paper size',
                ),
                items: [
                  for (final layout in productLabelLayouts)
                    DropdownMenuItem(
                      value: layout,
                      child: Text(
                        '${layout.name} - ${layout.widthMm.toStringAsFixed(0)} x ${layout.heightMm.toStringAsFixed(0)} mm',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (layout) {
                  if (layout != null) setState(() => _layout = layout);
                },
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => setState(() => _step = 2),
                child: const Text('Next: Review and print'),
              ),
              TextButton(
                onPressed: () => setState(() => _step = 0),
                child: const Text('Back to products'),
              ),
            ] else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Review your print',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      Text('Products: ${_selectedRecords.length}'),
                      Text(
                        'Total labels: ${_recordCopies.values.fold<int>(0, (sum, count) => sum + count)}',
                      ),
                      Text(
                        'Label: ${_layout.name} - ${_layout.widthMm.toStringAsFixed(0)} x ${_layout.heightMm.toStringAsFixed(0)} mm',
                      ),
                      Text(
                        'Printer: ${_selectedPrinter?.name ?? 'Not set up'}',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (_printSucceeded) const Text('Labels sent to the printer.'),
              _PrintConfigurationCard(
                totalLabels: _recordCopies.values.fold<int>(
                  0,
                  (sum, count) => sum + count,
                ),
                hasDefaultPrinter: _selectedPrinter != null,
                isPrinting: _isPrinting,
                isCalibratingMedia: _isCalibratingMedia,
                errorMessage: _printError,
                onManageProfiles: _managePrinterProfiles,
                onCalibrate: _selectedPrinter == null ? null : _calibrateMedia,
                onPrint: _selectedRecords.isEmpty || _selectedPrinter == null
                    ? null
                    : _print,
              ),
              TextButton(
                onPressed: () => setState(() => _step = 1),
                child: const Text('Back to label'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _RecordSelectionList extends StatelessWidget {
  const _RecordSelectionList({
    required this.records,
    required this.recordCopies,
    required this.search,
    required this.categoryKey,
    required this.searchController,
    required this.onOpenRecord,
    required this.onSearchChanged,
    required this.onCategoryChanged,
    required this.onUpdateCopies,
    required this.onSelectAll,
    required this.onClearSelection,
  });

  final List<CatalogueRecord> records;
  final Map<String, int> recordCopies;
  final String search;
  final String? categoryKey;
  final TextEditingController searchController;
  final ValueChanged<CatalogueRecord> onOpenRecord;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String?> onCategoryChanged;
  final void Function(CatalogueRecord record, int copies) onUpdateCopies;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;

  @override
  Widget build(BuildContext context) {
    final selectedCount = recordCopies.values.where((c) => c > 0).length;
    final query = search.trim().toLowerCase();
    final categories = <String, String>{};
    for (final record in records) {
      if (record.categoryKey != null && record.category != null) {
        categories.putIfAbsent(record.categoryKey!, () => record.category!);
      }
    }
    final categoryKeys = categories.keys.toList()..sort();
    final visibleRecords = records.where((record) {
      if (categoryKey != null && record.categoryKey != categoryKey) {
        return false;
      }
      return query.isEmpty ||
          record.name.toLowerCase().contains(query) ||
          record.reference.toLowerCase().contains(query) ||
          record.barcodeValue.toLowerCase().contains(query);
    }).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Choose labels to print',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '$selectedCount of ${records.length}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Set the quantity for each product you want to print.',
              ),
            ),
            const SizedBox(height: 8),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('Tap a product to view or edit its details.'),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: searchController,
                onChanged: onSearchChanged,
                decoration: const InputDecoration(
                  labelText: 'Search products',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            if (categoryKeys.isNotEmpty) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(categoryKey ?? ''),
                  initialValue: categoryKey ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    prefixIcon: Icon(Icons.category_outlined),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('All categories'),
                    ),
                    for (final key in categoryKeys)
                      DropdownMenuItem(
                        value: key,
                        child: Text(categories[key]!),
                      ),
                  ],
                  onChanged: (value) => onCategoryChanged(
                    value == null || value.isEmpty ? null : value,
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: <Widget>[
                  TextButton.icon(
                    onPressed: onSelectAll,
                    icon: const Icon(Icons.done_all_rounded),
                    label: Text('Select all ${records.length}'),
                  ),
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: selectedCount == 0 ? null : onClearSelection,
                    child: const Text('Clear all'),
                  ),
                ],
              ),
            ),
            const Divider(),
            if (visibleRecords.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No matching products. Try another search.'),
              )
            else
              SizedBox(
                height: (visibleRecords.length * 80.0).clamp(0.0, 320.0),
                child: ListView.separated(
                  itemCount: visibleRecords.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  itemBuilder: (context, index) {
                    final record = visibleRecords[index];
                    final copies = recordCopies[record.id] ?? 0;
                    final isSelected = copies > 0;
                    return ListTile(
                      key: ValueKey(record.id),
                      onTap: () => onOpenRecord(record),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      title: Text(
                        record.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                      subtitle: Text(
                        [
                          if (record.reference.trim().isNotEmpty)
                            'SKU: ${record.reference}',
                          if (record.barcodeValue.trim().isNotEmpty)
                            'Barcode: ${record.barcodeValue}',
                          if (record.values['price']?.trim().isNotEmpty == true)
                            'Price: ${record.values['price']}',
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            color: isSelected
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).disabledColor,
                            onPressed: isSelected
                                ? () => onUpdateCopies(record, copies - 1)
                                : null,
                          ),
                          _QuantityEditor(
                            copies: copies,
                            isSelected: isSelected,
                            onChanged: (int newCopies) {
                              onUpdateCopies(record, newCopies);
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            color: Theme.of(context).colorScheme.primary,
                            onPressed: () => onUpdateCopies(record, copies + 1),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PrintConfigurationCard extends StatelessWidget {
  const _PrintConfigurationCard({
    required this.totalLabels,
    required this.hasDefaultPrinter,
    required this.isPrinting,
    required this.isCalibratingMedia,
    required this.errorMessage,
    required this.onManageProfiles,
    required this.onCalibrate,
    required this.onPrint,
  });

  final int totalLabels;
  final bool hasDefaultPrinter;
  final bool isPrinting;
  final bool isCalibratingMedia;
  final String? errorMessage;
  final VoidCallback onManageProfiles;
  final VoidCallback? onCalibrate;
  final VoidCallback? onPrint;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Print Configuration',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (!hasDefaultPrinter) ...<Widget>[
              const Text(
                'Set a default printer in Settings before printing labels.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: isPrinting || isCalibratingMedia
                    ? null
                    : onManageProfiles,
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Open printer settings'),
              ),
            ],
            if (errorMessage != null) ...<Widget>[
              const SizedBox(height: 16),
              _PrintErrorPanel(message: errorMessage!),
            ],
            if (hasDefaultPrinter) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: isPrinting || isCalibratingMedia
                    ? null
                    : onCalibrate,
                icon: const Icon(Icons.straighten_outlined),
                label: Text(
                  isCalibratingMedia
                      ? 'Calibrating media…'
                      : 'Calibrate label media',
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Use after changing label rolls; calibration feeds labels.',
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: isPrinting || isCalibratingMedia ? null : onPrint,
              icon: isPrinting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_outlined),
              label: Text(
                isPrinting
                    ? 'Preparing print…'
                    : 'Print $totalLabels ${totalLabels == 1 ? 'label' : 'labels'}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrintErrorPanel extends StatelessWidget {
  const _PrintErrorPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              Icons.error_outline_rounded,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }
}

class _PrintingLoadingPanel extends StatelessWidget {
  const _PrintingLoadingPanel();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: CircularProgressIndicator(),
      ),
    );
  }
}

class _PrintingLoadError extends StatelessWidget {
  const _PrintingLoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Printing data could not be loaded',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Try again. Your records and print history have not been changed.',
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoRecordsToPrint extends StatelessWidget {
  const _NoRecordsToPrint({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: <Widget>[
            const Icon(
              Icons.inventory_2_outlined,
              size: 40,
              color: AppTheme.navy,
            ),
            const SizedBox(height: 12),
            Text(
              'Add products before printing',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Import a file or add a product manually.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Import products from file'),
            ),
            TextButton(
              onPressed: () => context.push('/records/add'),
              child: const Text('Add product manually'),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuantityEditor extends StatefulWidget {
  const _QuantityEditor({
    required this.copies,
    required this.isSelected,
    required this.onChanged,
  });

  final int copies;
  final bool isSelected;
  final void Function(int) onChanged;

  @override
  State<_QuantityEditor> createState() => _QuantityEditorState();
}

class _QuantityEditorState extends State<_QuantityEditor> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.copies}');
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) {
        _submit();
      }
    });
  }

  @override
  void didUpdateWidget(_QuantityEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.copies != oldWidget.copies &&
        int.tryParse(_controller.text) != widget.copies) {
      _controller.text = '${widget.copies}';
    }
  }

  void _submit() {
    final value = int.tryParse(_controller.text) ?? 0;
    if (value != widget.copies) {
      widget.onChanged(value);
    } else {
      _controller.text = '${widget.copies}';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          border: UnderlineInputBorder(),
        ),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: widget.isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }
}

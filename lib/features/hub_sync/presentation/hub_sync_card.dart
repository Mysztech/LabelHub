import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utilities/text_utils.dart';
import '../data/hub_auth_client.dart';
import '../data/hub_api.dart';
import '../data/hub_catalogue_repository.dart';
import '../data/hub_categories_client.dart';
import '../data/hub_item_mapper.dart';
import '../data/hub_items_client.dart';
import '../data/hub_outlet_prices_client.dart';
import '../data/hub_outlet_price_resolver.dart';
import '../data/hub_skipped_report.dart';
import '../data/hub_variant.dart';
import '../../templates/domain/entities/import_template.dart';
import '../../templates/presentation/active_product_template_provider.dart';
import 'hub_sign_in_controller.dart';
import 'license_key_formatter.dart';

final hubItemsClientProvider = Provider<HubItemsClient>(
  (ref) => HubItemsClient(),
);
final hubCategoriesClientProvider = Provider<HubCategoriesClient>(
  (ref) => HubCategoriesClient(),
);

final hubOutletPricesClientProvider = Provider<HubOutletPricesClient>(
  (ref) => HubOutletPricesClient(),
);

class _HubPreviewItem {
  const _HubPreviewItem(
    this.item,
    this.error, {
    this.variant,
    this.variantName,
    this.variantId,
  });
  final Map<String, dynamic> item;
  final _HubValidationIssue? error;
  final HubVariant? variant;
  final String? variantName;
  final String? variantId;

  String get name {
    final parent = '${item['name'] ?? 'Unnamed item'}';
    return variantName == null ? parent : '$parent — $variantName';
  }

  String get sku =>
      '${variantName == null ? item['sku'] ?? '—' : variant?.sku ?? '—'}';
  String get barcode =>
      '${variantName == null ? item['barcode'] ?? '—' : variant?.barcode ?? '—'}';
  String get price {
    final value = variantName == null ? item['price'] : variant?.rawPrice;
    final formatted = TextUtils.formatPrice(value?.toString() ?? '');
    return formatted.isEmpty ? '—' : formatted;
  }

  Map<String, dynamic> get diagnostic => {
    ...item,
    if (variantName != null) 'variant_name': variantName,
    if (variantId != null) 'variant_id': variantId,
    if (variant != null) ...{
      'variant_sku': variant!.sku,
      'variant_barcode': variant!.barcode,
      'variant_price': variant!.rawPrice,
    },
  };
}

class _HubValidationIssue {
  const _HubValidationIssue(this.message, {this.unsupported = false});
  final String message;
  final bool unsupported;
}

class HubSyncCard extends ConsumerStatefulWidget {
  const HubSyncCard({super.key});
  @override
  ConsumerState<HubSyncCard> createState() => _HubSyncCardState();
}

class _HubSyncCardState extends ConsumerState<HubSyncCard> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _license = TextEditingController();
  List<_HubPreviewItem>? _items;
  String? _error;
  bool _fetching = false;
  bool _saving = false;
  int _imported = 0;
  int _fetchedCount = 0;
  int _page = 0;
  int _lastPage = 0;
  int _requestId = 0;
  int _categoryRequestId = 0;
  List<HubCategory>? _categories;
  final Set<String> _selectedCategories = {};
  bool _loadingCategories = false;
  String? _categoryError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _loadingCategories || _categories != null) return;
      final session = ref.read(hubSignInProvider).asData?.value;
      if (session != null &&
          !session.offline &&
          session.selectedOutletId != null) {
        _loadCategories(session);
      }
    });
  }

  Future<void> _selectCategories(HubSession session) async {
    final categories = _categories;
    if (categories == null) return;
    final requestId = _categoryRequestId;
    final selection = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _CategorySelectionDialog(
        categories: categories,
        initialSelection: _selectedCategories,
      ),
    );
    if (!mounted || selection == null || requestId != _categoryRequestId) {
      return;
    }
    final current = ref.read(hubSignInProvider).asData?.value;
    if (current?.company.id != session.company.id ||
        current?.selectedOutletId != session.selectedOutletId ||
        setEquals(selection, _selectedCategories)) {
      return;
    }
    _clearPreview();
    setState(() {
      _selectedCategories
        ..clear()
        ..addAll(selection);
    });
  }

  Future<void> _loadCategories(HubSession session) async {
    final token = ref.read(hubSignInProvider.notifier).token;
    final requestId = ++_categoryRequestId;
    setState(() {
      _categories = null;
      _selectedCategories.clear();
      _categoryError = null;
      _loadingCategories = token != null && !session.offline;
    });
    if (token == null || session.offline) return;
    try {
      final categories = await ref
          .read(hubCategoriesClientProvider)
          .fetchAll(token, session.company.id);
      if (!mounted || requestId != _categoryRequestId) return;
      setState(() => _categories = categories);
    } on HubException catch (error) {
      if (!mounted || requestId != _categoryRequestId) return;
      setState(() => _categoryError = error.message);
    } catch (_) {
      if (!mounted || requestId != _categoryRequestId) return;
      setState(
        () => _categoryError = 'Could not retrieve categories from Hub.',
      );
    } finally {
      if (mounted && requestId == _categoryRequestId) {
        setState(() => _loadingCategories = false);
      }
    }
  }

  _HubValidationIssue? _validationError(
    Map<String, dynamic> item,
    HubSession session,
    ImportTemplate template, [
    HubVariant? variant,
  ]) {
    try {
      HubCatalogueRepository.verifyScope(
        item,
        session.company.id,
        session.selectedOutletId!,
      );
      if (item['outlet_pricing_enabled'] == true) {
        return _HubValidationIssue(
          item['variants_enabled'] == true
              ? 'The outlet-specific selling price could not be verified for these variants.'
              : 'The outlet-specific selling price could not be verified for this product.',
          unsupported: true,
        );
      }
      final mapped = variant == null
          ? const HubItemMapper().map(item, template)
          : const HubItemMapper().mapVariant(item, variant, template);
      if (!mapped.row.isValid) {
        return _HubValidationIssue(
          mapped.row.issues.map((issue) => issue.message).join(' '),
        );
      }
      return null;
    } on HubUnsupportedFeatureException catch (error) {
      return _HubValidationIssue(error.message, unsupported: true);
    } on FormatException catch (error) {
      return _HubValidationIssue(error.message);
    }
  }

  List<_HubPreviewItem> _expandPreview(
    Map<String, dynamic> item,
    HubSession session,
    ImportTemplate template,
  ) {
    if (item['variants_enabled'] != true ||
        item['outlet_pricing_enabled'] == true) {
      return [_HubPreviewItem(item, _validationError(item, session, template))];
    }
    try {
      HubCatalogueRepository.verifyScope(
        item,
        session.company.id,
        session.selectedOutletId!,
      );
      final source = item['variant_option_json'];
      final decoded = source is String ? jsonDecode(source) : source;
      if (decoded is! List || decoded.isEmpty) {
        return [
          _HubPreviewItem(
            item,
            const _HubValidationIssue(
              'No valid variant details were provided.',
            ),
          ),
        ];
      }
      final seen = <String>{};
      return decoded.map((entry) {
        final row = entry is Map ? entry : const {};
        final name = row['name'] is String
            ? row['name'] as String
            : 'Unnamed variant';
        final id = row['id'] is String ? row['id'] as String : null;
        try {
          final variant = HubVariant.parse([entry]).single;
          if (!seen.add(variant.id)) {
            throw const FormatException('Duplicate variant ID.');
          }
          return _HubPreviewItem(
            item,
            _validationError(item, session, template, variant),
            variant: variant,
            variantName: name,
            variantId: id,
          );
        } on FormatException catch (error) {
          return _HubPreviewItem(
            item,
            _HubValidationIssue(error.message),
            variantName: name,
            variantId: id,
          );
        }
      }).toList();
    } on FormatException catch (error) {
      return [_HubPreviewItem(item, _HubValidationIssue(error.message))];
    }
  }

  void _clearPreview() {
    _requestId++;
    setState(() {
      _items = null;
      _error = null;
      _fetching = false;
      _page = 0;
      _lastPage = 0;
      _imported = 0;
      _fetchedCount = 0;
    });
  }

  void _showSkippedItems(List<_HubPreviewItem> items) {
    final groups = <String, List<_HubPreviewItem>>{};
    for (final item in items) {
      final error = item.error;
      if (error != null) groups.putIfAbsent(error.message, () => []).add(item);
    }
    final report = const HubSkippedReport().encode({
      for (final group in groups.entries)
        group.key: group.value.map((item) => item.diagnostic).toList(),
    });
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Skipped items'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final group in groups.entries) ...[
                  Text(
                    group.value.first.error!.unsupported
                        ? 'Unsupported product feature'
                        : 'Product data or other issue',
                    style: Theme.of(dialogContext).textTheme.labelLarge,
                  ),
                  Text(
                    '${group.key} (${group.value.length})',
                    style: Theme.of(dialogContext).textTheme.titleSmall,
                  ),
                  for (final item in group.value)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item.name),
                      subtitle: Text(
                        'Item ID: ${item.item['id'] ?? 'Unavailable'}${item.variantId == null ? '' : '\nVariant ID: ${item.variantId}'}',
                      ),
                    ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(dialogContext);
              await Clipboard.setData(ClipboardData(text: report));
              if (!dialogContext.mounted) return;
              Navigator.pop(dialogContext);
              messenger.showSnackBar(
                const SnackBar(content: Text('Skipped items copied')),
              );
            },
            child: const Text('Copy JSON report'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _fetch(HubSession session) async {
    final outletId = session.selectedOutletId;
    final token = ref.read(hubSignInProvider.notifier).token;
    final categories = _categories;
    if (outletId == null ||
        token == null ||
        _fetching ||
        categories == null ||
        _selectedCategories.isEmpty) {
      return;
    }
    final selectedCategories = Set<String>.of(_selectedCategories);
    final requestId = ++_requestId;
    setState(() {
      _items = null;
      _error = null;
      _fetching = true;
      _page = 0;
      _lastPage = 0;
      _imported = 0;
      _fetchedCount = 0;
    });
    try {
      final fetchedItems = await ref
          .read(hubItemsClientProvider)
          .fetchAll(
            token,
            outletId: outletId,
            onProgress: (page, lastPage) {
              if (!mounted || requestId != _requestId) return;
              setState(() {
                _page = page;
                _lastPage = lastPage;
              });
            },
          );
      if (!mounted || requestId != _requestId) return;
      final items = fetchedItems
          .where((item) => selectedCategories.contains(item['category_id']))
          .toList();
      List<Map<String, dynamic>>? prices;
      if (items.any(
        (item) =>
            item['outlet_pricing_enabled'] == true &&
            item['variants_enabled'] != true,
      )) {
        try {
          prices = await ref
              .read(hubOutletPricesClientProvider)
              .fetchAll(token);
        } on Exception {
          // Unavailable or incomplete price lists leave outlet-priced items skipped.
        }
        if (!mounted || requestId != _requestId) return;
      }
      final database = await ref.read(appDatabaseProvider.future);
      if (!mounted || requestId != _requestId) return;
      await database.upsertHubCategories(
        environment: HubApi.base.toString(),
        companyId: session.company.id,
        categories: categories.map((category) => category.toJson()).toList(),
      );
      if (!mounted || requestId != _requestId) return;
      final variants = <DatabaseHubItem>[];
      for (final item in items) {
        if (item['variants_enabled'] != true) continue;
        try {
          HubCatalogueRepository.verifyScope(
            item,
            session.company.id,
            outletId,
          );
          final parsed = HubVariant.parse(item['variant_option_json']);
          variants.add(
            DatabaseHubItem(
              id: item['id'] as String,
              values: {
                'name': item['name']?.toString() ?? '',
                'variants_json': jsonEncode(
                  parsed.map((variant) => variant.toJson()).toList(),
                ),
              },
            ),
          );
        } on FormatException {
          // A malformed or out-of-scope product remains in the skipped preview.
        }
      }
      await database.upsertHubOutletItems(
        environment: HubApi.base.toString(),
        companyId: session.company.id,
        outletId: outletId,
        items: variants,
      );
      if (!mounted || requestId != _requestId) return;
      final categoryNames = {
        for (final category in categories) category.id: category.name,
      };
      final template = await ref.read(activeProductTemplateProvider.future);
      if (!mounted || requestId != _requestId) return;
      final preview = items.expand((item) {
        final enriched = <String, dynamic>{
          ...item,
          'category': categoryNames[item['category_id']],
          'hub_company_id': session.company.id,
          'hub_environment': HubApi.base.toString(),
        };
        if (item['outlet_pricing_enabled'] == true &&
            item['variants_enabled'] == false) {
          if (prices == null) {
            return [
              _HubPreviewItem(
                enriched,
                const _HubValidationIssue(
                  'Outlet price scan failed or was incomplete.',
                  unsupported: true,
                ),
              ),
            ];
          }
          try {
            final resolved = const HubOutletPriceResolver().resolve(
              enriched,
              outletId,
              prices,
            );
            return _expandPreview(resolved, session, template);
          } on FormatException catch (error) {
            return [
              _HubPreviewItem(
                enriched,
                _HubValidationIssue(error.message, unsupported: true),
              ),
            ];
          }
        }
        return _expandPreview(enriched, session, template);
      }).toList();
      setState(() {
        _fetchedCount = items.length;
        _items = preview;
      });
    } on HubException catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() => _error = 'Could not retrieve items from Hub.');
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _fetching = false);
      }
    }
  }

  Future<void> _save(HubSession session) async {
    final items = _items;
    final outletId = session.selectedOutletId;
    if (items == null || outletId == null || _saving) return;
    final requestId = _requestId;
    final current = ref.read(hubSignInProvider).asData?.value;
    if (current?.company.id != session.company.id ||
        current?.selectedOutletId != outletId ||
        !session.outlets.any(
          (o) => o.id == outletId && o.companyId == session.company.id,
        )) {
      setState(() => _error = 'Outlet selection changed. Fetch items again.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final database = await ref.read(appDatabaseProvider.future);
      final template = await ref.read(activeProductTemplateProvider.future);
      final eligible = items.where((item) => item.error == null).toList();
      final results = await HubCatalogueRepository(database).syncItems(
        companyId: session.company.id,
        outletId: outletId,
        template: template,
        items: eligible.map((e) => e.item).toList(),
        variants: eligible.map((e) => e.variant).toList(),
      );
      await ref
          .read(hubSignInProvider.notifier)
          .markSynchronized(session.company.id, outletId);
      if (!mounted || requestId != _requestId) return;
      var index = 0;
      setState(() {
        _imported = results.where((error) => error == null).length;
        _items = items.map((item) {
          if (item.error != null) return item;
          final error = results[index++];
          return _HubPreviewItem(
            item.item,
            error == null ? null : _HubValidationIssue(error),
            variant: item.variant,
            variantName: item.variantName,
            variantId: item.variantId,
          );
        }).toList();
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not save Hub items. Some items may already have been saved; retry to update them.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _license.dispose();
    super.dispose();
  }

  void _signIn() {
    if (!_formKey.currentState!.validate()) return;
    final email = _email.text.trim();
    final password = _password.text;
    final license = _license.text;
    _password.clear();
    _license.clear();
    ref.read(hubSignInProvider.notifier).signIn(email, password, license);
  }

  Future<void> _signOut() async {
    _clearPreview();
    _categoryRequestId++;
    _categories = null;
    _selectedCategories.clear();
    _loadingCategories = false;
    _categoryError = null;
    try {
      await ref.read(hubSignInProvider.notifier).signOut();
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Could not clear the saved session. Please try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(hubSignInProvider, (previous, next) {
      final previousSession = previous?.asData?.value;
      final nextSession = next.asData?.value;
      if (previousSession != nextSession &&
          (_items != null || _fetching || _saving)) {
        _clearPreview();
      }
      if (nextSession != null &&
          !nextSession.offline &&
          nextSession.selectedOutletId != null &&
          (previousSession?.selectedOutletId != nextSession.selectedOutletId ||
              previousSession?.offline != nextSession.offline)) {
        _loadCategories(nextSession);
      }
    });
    final auth = ref.watch(hubSignInProvider);
    final session = auth.asData?.value;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MYSZTECH Hub',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text('Select an outlet to fetch and review its Hub items.'),
            const SizedBox(height: 16),
            if (session == null)
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _email,
                      enabled: !auth.isLoading,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(labelText: 'Email'),
                      validator: _required,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      enabled: !auth.isLoading,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: 'Password'),
                      validator: _required,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _license,
                      enabled: !auth.isLoading,
                      keyboardType: TextInputType.text,
                      obscureText: false,
                      inputFormatters: [LicenseKeyFormatter()],
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'License key',
                        hintText: 'XXXXX-XXXXX-XXXXX-XXXXX',
                      ),
                      validator: _validateLicense,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: auth.isLoading ? null : _signIn,
                      child: Text(auth.isLoading ? 'Signing in…' : 'Sign in'),
                    ),
                  ],
                ),
              )
            else ...[
              Text('Company: ${session.company.name}'),
              const SizedBox(height: 8),
              Text('User: ${session.user}'),
              if (session.offline)
                const Text(
                  'Offline catalogue available. Sign in again to sync.',
                ),
              const SizedBox(height: 12),
              if (session.outlets.isEmpty)
                const Text('No outlets available for this account.')
              else
                DropdownButtonFormField<String>(
                  initialValue: session.selectedOutletId,
                  decoration: const InputDecoration(labelText: 'Select outlet'),
                  isExpanded: true,
                  items: [
                    for (final outlet in session.outlets)
                      DropdownMenuItem(
                        value: outlet.id,
                        child: Text(
                          outlet.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (id) {
                          _clearPreview();
                          ref.read(hubSignInProvider.notifier).selectOutlet(id);
                        },
                ),
              if (session.selectedOutletId != null && !session.offline) ...[
                const SizedBox(height: 12),
                Text(
                  'Select categories',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (_loadingCategories)
                  const LinearProgressIndicator()
                else if (_categoryError != null) ...[
                  Text(
                    _categoryError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _loadCategories(session),
                    child: const Text('Retry categories'),
                  ),
                ] else if (_categories?.isEmpty == true)
                  const Text('No categories available.')
                else if (_categories != null) ...[
                  const Text('Select at least one category before fetching.'),
                  OutlinedButton.icon(
                    onPressed: _fetching || _saving
                        ? null
                        : () => _selectCategories(session),
                    icon: const Icon(Icons.checklist),
                    label: Text(
                      '${_selectedCategories.length} categories selected',
                    ),
                  ),
                ],
              ],
              TextButton(
                onPressed: _saving ? null : _signOut,
                child: const Text('Sign out'),
              ),
            ],
            if (auth.isLoading) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (auth.hasError) ...[
              const SizedBox(height: 12),
              Text(
                auth.error.toString(),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed:
                  session?.selectedOutletId == null ||
                      session?.offline == true ||
                      _selectedCategories.isEmpty ||
                      _loadingCategories ||
                      _fetching ||
                      _saving
                  ? null
                  : () => _fetch(session!),
              icon: const Icon(Icons.sync),
              label: const Text('Fetch Hub items'),
            ),
            if (_fetching) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: _lastPage == 0 ? null : _page / _lastPage,
              ),
              Text(
                _lastPage == 0
                    ? 'Fetching items...'
                    : 'Fetched page $_page of $_lastPage',
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_items case final items?) ...[
              const SizedBox(height: 12),
              Text('Fetched $_fetchedCount items'),
              if (items.any((item) => item.variantName != null))
                const Text('Variants are listed separately.'),
              Text(
                'Skipped by validation: ${items.where((item) => item.error != null).length}',
              ),
              if (items.any((item) => item.error != null)) ...[
                Text(
                  'Unsupported features: ${items.where((item) => item.error?.unsupported == true).length}',
                ),
                Text(
                  'Other issues (including invalid data): ${items.where((item) => item.error != null && !item.error!.unsupported).length}',
                ),
              ],
              Text('Imported: $_imported'),
              if (items.any((item) => item.error != null))
                TextButton.icon(
                  onPressed: () => _showSkippedItems(items),
                  icon: const Icon(Icons.list_alt),
                  label: Text(
                    'View skipped items (${items.where((item) => item.error != null).length})',
                  ),
                ),
              if (_saving) const LinearProgressIndicator(),
              FilledButton(
                onPressed:
                    _saving ||
                        items.every((item) => item.error != null) ||
                        session == null
                    ? null
                    : () => _save(session),
                child: Text(_saving ? 'Saving...' : 'Save validated items'),
              ),
              for (final preview in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(preview.name),
                  subtitle: Text(
                    'SKU: ${preview.sku}  •  Barcode: ${preview.barcode}  •  Price: ${preview.price}  •  Unit: ${preview.item['unit'] ?? '—'}${preview.error == null ? '' : '\nSkipped: ${preview.error!.message}'}',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  String? _validateLicense(String? value) =>
      value != null &&
          RegExp(r'^[a-zA-Z0-9]{5}(?:-[a-zA-Z0-9]{5}){3}$').hasMatch(value)
      ? null
      : 'Enter a complete 20-character license key.';
}

class _CategorySelectionDialog extends StatefulWidget {
  const _CategorySelectionDialog({
    required this.categories,
    required this.initialSelection,
  });

  final List<HubCategory> categories;
  final Set<String> initialSelection;

  @override
  State<_CategorySelectionDialog> createState() =>
      _CategorySelectionDialogState();
}

class _CategorySelectionDialogState extends State<_CategorySelectionDialog> {
  late final Set<String> _selection = Set.of(widget.initialSelection);
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final visible = widget.categories
        .where((category) => category.name.toLowerCase().contains(_query))
        .toList();
    final media = MediaQuery.of(context);
    final listHeight = (media.size.height - media.viewInsets.bottom - 320)
        .clamp(80.0, 320.0);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Select categories',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text('${_selection.length} categories selected'),
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Search categories',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
              Wrap(
                children: [
                  TextButton(
                    onPressed: () => setState(
                      () => _selection.addAll(
                        widget.categories.map((category) => category.id),
                      ),
                    ),
                    child: const Text('Select all'),
                  ),
                  TextButton(
                    onPressed: () => setState(_selection.clear),
                    child: const Text('Clear selection'),
                  ),
                ],
              ),
              SizedBox(
                height: listHeight,
                child: visible.isEmpty
                    ? const Center(child: Text('No matching categories.'))
                    : ListView.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final category = visible[index];
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(category.name),
                            value: _selection.contains(category.id),
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _selection.add(category.id);
                              } else {
                                _selection.remove(category.id);
                              }
                            }),
                          );
                        },
                      ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _selection),
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

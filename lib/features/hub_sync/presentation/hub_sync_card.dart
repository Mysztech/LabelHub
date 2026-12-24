import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import '../../../core/utilities/text_utils.dart';
import '../data/hub_auth_client.dart';
import '../data/hub_catalogue_repository.dart';
import '../data/hub_item_mapper.dart';
import '../data/hub_items_client.dart';
import '../data/hub_skipped_report.dart';
import '../../templates/domain/entities/import_template.dart';
import '../../templates/presentation/active_product_template_provider.dart';
import 'hub_sign_in_controller.dart';
import 'license_key_formatter.dart';

final hubItemsClientProvider = Provider<HubItemsClient>(
  (ref) => HubItemsClient(),
);

class _HubPreviewItem {
  const _HubPreviewItem(this.item, this.error, this.variants);
  final Map<String, dynamic> item;
  final _HubValidationIssue? error;
  final String? variants;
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
  int _page = 0;
  int _lastPage = 0;
  int _requestId = 0;

  _HubValidationIssue? _validationError(
    Map<String, dynamic> item,
    HubSession session,
    ImportTemplate template,
  ) {
    try {
      HubCatalogueRepository.verifyScope(
        item,
        session.company.id,
        session.selectedOutletId!,
      );
      final mapped = const HubItemMapper().map(item, template);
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

  String? _variantPreview(Map<String, dynamic> item) {
    if (item['variants_enabled'] != true) return null;
    try {
      final encoded = item['variant_option_json'];
      if (encoded is! String) return 'Variant details unavailable.';
      final variants = jsonDecode(encoded);
      if (variants is! List) return 'Invalid variant details.';
      return variants
          .map((value) {
            if (value is! Map) return 'Invalid variant';
            return 'Variant: ${value['name'] ?? '—'}  •  SKU: ${value['sku'] ?? '—'}  •  Barcode: ${value['barcode'] ?? '—'}  •  Price: ${TextUtils.formatPrice(value['price']?.toString() ?? '')}';
          })
          .join('\n');
    } on FormatException {
      return 'Invalid variant details.';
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
        group.key: group.value.map((item) => item.item).toList(),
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
                      title: Text('${item.item['name'] ?? 'Unnamed item'}'),
                      subtitle: Text('ID: ${item.item['id'] ?? 'Unavailable'}'),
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
    if (outletId == null || token == null || _fetching) return;
    final requestId = ++_requestId;
    setState(() {
      _items = null;
      _error = null;
      _fetching = true;
      _page = 0;
      _lastPage = 0;
      _imported = 0;
    });
    try {
      final items = await ref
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
      final template = await ref.read(activeProductTemplateProvider.future);
      if (!mounted || requestId != _requestId) return;
      final preview = items
          .map(
            (item) => _HubPreviewItem(
              item,
              _validationError(item, session, template),
              _variantPreview(item),
            ),
          )
          .toList();
      setState(() => _items = preview);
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
      );
      if (!mounted) return;
      var index = 0;
      setState(() {
        _imported = results.where((error) => error == null).length;
        _items = items.map((item) {
          if (item.error != null) return item;
          final error = results[index++];
          return _HubPreviewItem(
            item.item,
            error == null ? null : _HubValidationIssue(error),
            item.variants,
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

  @override
  Widget build(BuildContext context) {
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
                      keyboardType: TextInputType.number,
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
              TextButton(
                onPressed: _saving
                    ? null
                    : () {
                        _clearPreview();
                        ref.read(hubSignInProvider.notifier).signOut();
                      },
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
                  session?.selectedOutletId == null || _fetching || _saving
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
              Text('Fetched ${items.length} items'),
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
                  title: Text('${preview.item['name'] ?? 'Unnamed item'}'),
                  subtitle: Text(
                    'SKU: ${preview.item['sku'] ?? '—'}  •  Barcode: ${preview.item['barcode'] ?? '—'}  •  Price: ${TextUtils.formatPrice(preview.item['price']?.toString() ?? '')}  •  Unit: ${preview.item['unit'] ?? '—'}${preview.variants == null ? '' : '\n${preview.variants}'}${preview.error == null ? '' : '\nSkipped: ${preview.error!.message}'}',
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
      value != null && RegExp(r'^\d{5}-\d{5}-\d{5}-\d{5}$').hasMatch(value)
      ? null
      : 'Enter a complete 20-digit license key.';
}

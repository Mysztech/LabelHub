import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/presentation/widgets/app_page_content.dart';
import '../../../core/presentation/widgets/page_heading.dart';
import '../../../core/validation/import_validation_service.dart';
import '../../imports/data/import_repository.dart';
import '../../templates/domain/entities/import_template.dart';
import '../../templates/presentation/active_product_template_provider.dart';
import 'catalogue_repository_provider.dart';

class AddProductPage extends ConsumerStatefulWidget {
  const AddProductPage({super.key});
  @override
  ConsumerState<AddProductPage> createState() => _AddProductPageState();
}

class _AddProductPageState extends ConsumerState<AddProductPage> {
  final _form = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save(ImportTemplate template) async {
    if (!_form.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final database = await ref.read(appDatabaseProvider.future);
      final scope = await ref.read(catalogueRepositoryProvider.future);
      final repository = ImportRepository(
        database,
        environment: scope.environment,
        companyId: scope.companyId,
        outletId: scope.outletId,
      );
      final headers = template.fields.map((f) => f.key).toList();
      final result = const ImportValidationService().validate(
        template: template,
        headers: headers,
        rows: [
          [for (final key in headers) _controllers[key]?.text ?? ''],
        ],
        columnMapping: {for (final key in headers) key: key},
        existingBarcodeValues: await repository.existingBarcodes(template),
      );
      if (result.invalidRowCount > 0) {
        if (mounted) {
          setState(
            () => _error = result.rows.first.issues
                .map((issue) => issue.message)
                .join(' '),
          );
        }
        return;
      }
      await repository.saveValidRows(
        template: template,
        fileName: 'Manual entry',
        validation: result,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Product added.')));
      context.go('/records');
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save the product. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final template = ref.watch(activeProductTemplateProvider);
    return AppPageContent(
      children: [
        const PageHeading(
          title: 'Add product',
          description: 'Enter the product details you want on your label.',
        ),
        const SizedBox(height: 20),
        template.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(activeProductTemplateProvider),
            child: const Text('Could not load fields. Try again'),
          ),
          data: (value) => Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final field in value.fields) ...[
                  TextFormField(
                    controller: _controllers.putIfAbsent(
                      field.key,
                      TextEditingController.new,
                    ),
                    decoration: InputDecoration(
                      labelText: field.displayName,
                      hintText: field.example,
                    ),
                    validator: (text) =>
                        (field.key == 'item_name' || field.required) &&
                            (text == null || text.trim().isEmpty)
                        ? 'Enter ${field.displayName}.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                ],
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                FilledButton(
                  onPressed: _saving ? null : () => _save(value),
                  child: Text(_saving ? 'Saving...' : 'Add product'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

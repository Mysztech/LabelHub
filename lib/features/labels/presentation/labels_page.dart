import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/presentation/widgets/app_page_content.dart';
import '../../../core/presentation/widgets/page_heading.dart';
import '../../templates/data/builtin_templates.dart';
import '../../templates/domain/entities/import_template.dart';
import '../data/barcode_preview_service.dart';
import '../data/label_print_settings_repository.dart';
import '../domain/entities/barcode_request.dart';
import '../domain/entities/label_layout.dart';
import 'widgets/label_layout_selector.dart';

class LabelsPage extends ConsumerStatefulWidget {
  const LabelsPage({super.key});

  @override
  ConsumerState<LabelsPage> createState() => _LabelsPageState();
}

class _LabelsPageState extends ConsumerState<LabelsPage> {
  static const _barcodeService = BarcodePreviewService();
  static const _sampleBarcodeValue = 'DEMO-123456';

  String _primaryFieldKey = 'item_name';
  String _secondaryFieldKey = 'price';
  LabelLayout _layout = productLabelLayout;
  bool _loading = true;
  bool _loadFailed = false;
  Future<void> _saving = Future.value();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final database = await ref.read(appDatabaseProvider.future);
      final settings = await LabelPrintSettingsRepository(database).load();
      if (!mounted) return;
      setState(() {
        _layout = settings.layout;
        _primaryFieldKey = settings.primaryFieldKey;
        _secondaryFieldKey = settings.secondaryFieldKey;
        _loading = false;
        _loadFailed = false;
      });
    } on Exception {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  void _saveSettings() {
    final settings = (
      layout: _layout,
      primaryFieldKey: _primaryFieldKey,
      secondaryFieldKey: _secondaryFieldKey,
    );
    final databaseFuture = ref.read(appDatabaseProvider.future);
    _saving = _saving
        .then((_) async {
          final database = await databaseFuture;
          await LabelPrintSettingsRepository(database).save(settings);
        })
        .catchError((Object error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not save the default label. Try again.'),
              ),
            );
          }
        });
  }

  BarcodePreview get _sampleBarcodePreview => _barcodeService.create(
    BarcodeRequest(
      value: _sampleBarcodeValue,
      format: productTemplate.barcodeFormat,
      widthMm: _layout.barcodeWidthMm,
      heightMm: _layout.barcodeHeightMm,
      showText: false,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadFailed) {
      return Center(
        child: TextButton(
          onPressed: _loadSettings,
          child: const Text('Could not load label settings. Retry'),
        ),
      );
    }
    return AppPageContent(
      children: <Widget>[
        const PageHeading(
          eyebrow: 'Output',
          title: 'Label preview',
          description:
              'Choose your default label for printing, then review its layout before selecting products.',
        ),
        const SizedBox(height: 20),
        _LabelLayoutSummary(layout: _layout),
        const SizedBox(height: 12),
        LabelLayoutSelector(
          selectedLayout: _layout,
          onChanged: (LabelLayout? layout) {
            if (layout != null) {
              setState(() => _layout = layout);
              _saveSettings();
            }
          },
        ),
        const SizedBox(height: 16),
        _LabelPreviewPanel(
          primaryFieldKey: _primaryFieldKey,
          secondaryFieldKey: _secondaryFieldKey,
          layout: _layout,
          barcodePreview: _sampleBarcodePreview,
          onPrimaryFieldChanged: (String? key) {
            if (key != null) {
              setState(() => _primaryFieldKey = key);
              _saveSettings();
            }
          },
          onSecondaryFieldChanged: (String? key) {
            if (key != null) {
              setState(() => _secondaryFieldKey = key);
              _saveSettings();
            }
          },
          onPreparePrint: () => context.push(
            Uri(
              path: '/printing',
              queryParameters: <String, String>{
                'layout': _layout.id,
                'primaryField': _primaryFieldKey,
                'secondaryField': _secondaryFieldKey,
              },
            ).toString(),
          ),
        ),
      ],
    );
  }
}

class _LabelLayoutSummary extends StatelessWidget {
  const _LabelLayoutSummary({required this.layout});

  final LabelLayout layout;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            DecoratedBox(
              decoration: const BoxDecoration(
                color: AppTheme.paleBlue,
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.straighten_outlined, color: AppTheme.navy),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    layout.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${layout.widthMm.toStringAsFixed(0)} × ${layout.heightMm.toStringAsFixed(0)} mm · Code 128',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF5F6B65),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    layout.isProductTextOnly
                        ? 'Product name on the left and price centered, without a barcode.'
                        : 'Fixed layout with configurable product-field bindings.',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabelPreviewPanel extends StatelessWidget {
  const _LabelPreviewPanel({
    required this.primaryFieldKey,
    required this.secondaryFieldKey,
    required this.layout,
    required this.barcodePreview,
    required this.onPrimaryFieldChanged,
    required this.onSecondaryFieldChanged,
    required this.onPreparePrint,
  });

  final String primaryFieldKey;
  final String secondaryFieldKey;
  final LabelLayout layout;
  final BarcodePreview barcodePreview;
  final ValueChanged<String?> onPrimaryFieldChanged;
  final ValueChanged<String?> onSecondaryFieldChanged;
  final VoidCallback onPreparePrint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (!layout.isProductTextOnly)
          _FieldBindingCard(
            primaryFieldKey: primaryFieldKey,
            secondaryFieldKey: secondaryFieldKey,
            onPrimaryFieldChanged: onPrimaryFieldChanged,
            onSecondaryFieldChanged: onSecondaryFieldChanged,
          ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '2. General preview',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const Chip(label: Text('Sample')),
                  ],
                ),
                const SizedBox(height: 16),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: AspectRatio(
                      aspectRatio: layout.aspectRatio,
                      child: _LabelPreviewSurface(
                        layout: layout,
                        primaryText: layout.isProductTextOnly
                            ? 'Item'
                            : _fieldDisplayName(primaryFieldKey),
                        secondaryText: layout.isProductTextOnly
                            ? (layout.productPricePerKg ? 'Price /KG' : 'Price')
                            : layout.isPriceLabel &&
                                  secondaryFieldKey == 'price'
                            ? 'RM 8.00'
                            : _fieldDisplayName(secondaryFieldKey),
                        barcodeValue: 'DEMO-123456',
                        expiryDate: layout.isPriceLabel ? '' : '2027-12-31',
                        receiveDate: layout.isPriceLabel ? '' : '2026-11-19',
                        barcodePreview: barcodePreview,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onPreparePrint,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('Choose products to print'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _fieldDisplayName(String fieldKey) {
    if (fieldKey.isEmpty) {
      return '';
    }
    for (final field in productTemplate.fields) {
      if (field.key == fieldKey) {
        return field.displayName;
      }
    }
    return '';
  }
}

class _FieldBindingCard extends StatelessWidget {
  const _FieldBindingCard({
    required this.primaryFieldKey,
    required this.secondaryFieldKey,
    required this.onPrimaryFieldChanged,
    required this.onSecondaryFieldChanged,
  });

  final String primaryFieldKey;
  final String secondaryFieldKey;
  final ValueChanged<String?> onPrimaryFieldChanged;
  final ValueChanged<String?> onSecondaryFieldChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                DecoratedBox(
                  decoration: const BoxDecoration(
                    color: AppTheme.paleBlue,
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.text_fields_rounded,
                      color: AppTheme.navy,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '1. Label content',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Choose the product fields printed above the barcode.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final primaryField = DropdownButtonFormField<String>(
                  initialValue: primaryFieldKey,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Top line'),
                  items: _fieldItems(),
                  onChanged: onPrimaryFieldChanged,
                );
                final secondaryField = DropdownButtonFormField<String>(
                  initialValue: secondaryFieldKey,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Second line (optional)',
                  ),
                  items: _fieldItems(includeNoSecondLine: true),
                  onChanged: onSecondaryFieldChanged,
                );
                if (constraints.maxWidth >= 520) {
                  return Row(
                    children: <Widget>[
                      Expanded(child: primaryField),
                      const SizedBox(width: 12),
                      Expanded(child: secondaryField),
                    ],
                  );
                }
                return Column(
                  children: <Widget>[
                    primaryField,
                    const SizedBox(height: 12),
                    secondaryField,
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Text(
              'Choose “No second line” for a one-line label.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  List<DropdownMenuItem<String>> _fieldItems({
    bool includeNoSecondLine = false,
  }) {
    return <DropdownMenuItem<String>>[
      if (includeNoSecondLine)
        const DropdownMenuItem<String>(
          value: '',
          child: Text('No second line'),
        ),
      for (final TemplateField field in productTemplate.fields)
        DropdownMenuItem<String>(
          value: field.key,
          child: Text(field.displayName),
        ),
    ];
  }
}

class _LabelPreviewSurface extends StatelessWidget {
  const _LabelPreviewSurface({
    required this.layout,
    required this.primaryText,
    required this.secondaryText,
    required this.barcodeValue,
    required this.expiryDate,
    required this.receiveDate,
    required this.barcodePreview,
  });

  final LabelLayout layout;
  final String primaryText;
  final String secondaryText;
  final String barcodeValue;
  final String expiryDate;
  final String receiveDate;
  final BarcodePreview barcodePreview;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final pixelsPerMm = constraints.maxWidth / layout.widthMm;
        final horizontalPadding = layout.horizontalPaddingMm * pixelsPerMm;
        final barcodeWidth = layout.barcodeWidthMm * pixelsPerMm;
        final barcodeHeight = layout.barcodeHeightMm * pixelsPerMm;
        final barcodeTop = (layout.isPriceLabel ? 14.5 : 9) * pixelsPerMm;
        if (layout.isProductTextOnly) {
          final previewFontSize = 4.2 * pixelsPerMm;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppTheme.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                horizontalPadding,
                horizontalPadding,
                horizontalPadding + 5 * pixelsPerMm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Transform.translate(
                    offset: Offset(0, 3.5 * pixelsPerMm),
                    child: Text(
                      primaryText,
                      key: const ValueKey<String>('label-preview-primary'),
                      textAlign: TextAlign.left,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: previewFontSize,
                        fontWeight: FontWeight.w900,
                        color: AppTheme.navy,
                      ),
                    ),
                  ),
                  Align(
                    key: const ValueKey<String>('label-preview-price-area'),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: layout.productPricePerKg
                                  ? 'Price '
                                  : 'Price',
                              style: TextStyle(
                                fontSize: 5 * pixelsPerMm,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (layout.productPricePerKg)
                              TextSpan(
                                text: '/KG',
                                style: TextStyle(
                                  fontSize: 3 * pixelsPerMm,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                        key: const ValueKey<String>('label-preview-secondary'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppTheme.navy),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: AppTheme.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Stack(
            children: <Widget>[
              Positioned(
                top: 1.5 * pixelsPerMm,
                left: horizontalPadding,
                right: horizontalPadding,
                child: Text(
                  primaryText,
                  key: const ValueKey<String>('label-preview-primary'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize:
                        (layout.isPriceLabel
                            ? 5
                            : primaryText.length <= 11
                            ? 4.2
                            : 2.5) *
                        pixelsPerMm,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.navy,
                  ),
                ),
              ),
              Positioned(
                top: (layout.isPriceLabel ? 8 : 6) * pixelsPerMm,
                left: horizontalPadding,
                right: horizontalPadding,
                child: Text(
                  secondaryText,
                  key: const ValueKey<String>('label-preview-secondary'),
                  textAlign: layout.isPriceLabel
                      ? TextAlign.center
                      : TextAlign.left,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: (layout.isPriceLabel ? 5 : 3) * pixelsPerMm,
                    fontWeight: layout.isPriceLabel
                        ? FontWeight.w800
                        : FontWeight.normal,
                    color: AppTheme.navy,
                  ),
                ),
              ),
              Positioned(
                top: barcodeTop,
                left: horizontalPadding,
                width: barcodeWidth,
                height: barcodeHeight,
                child: _BarcodeGraphic(preview: barcodePreview),
              ),
              Positioned(
                top: barcodeTop + barcodeHeight,
                left: horizontalPadding,
                width: barcodeWidth,
                height: 3 * pixelsPerMm,
                child: Center(
                  child: Text(
                    barcodeValue,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 2 * pixelsPerMm,
                      letterSpacing: .5,
                      color: AppTheme.navy,
                    ),
                  ),
                ),
              ),
              if (expiryDate.isNotEmpty)
                Positioned(
                  top:
                      barcodeTop +
                      barcodeHeight +
                      ((layout.isPriceLabel ? 3 : 3.5) * pixelsPerMm),
                  left: horizontalPadding,
                  right: horizontalPadding,
                  child: Text(
                    'EXP:$expiryDate',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 1.25 * pixelsPerMm),
                  ),
                ),
              if (receiveDate.isNotEmpty)
                Positioned(
                  top:
                      barcodeTop +
                      barcodeHeight +
                      ((layout.isPriceLabel ? 5.5 : 6) * pixelsPerMm),
                  left: horizontalPadding,
                  right: horizontalPadding,
                  child: Text(
                    'RCV:$receiveDate',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 1.25 * pixelsPerMm),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _BarcodeGraphic extends StatelessWidget {
  const _BarcodeGraphic({required this.preview});

  final BarcodePreview preview;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _BarcodePainter(preview));
  }
}

class _BarcodePainter extends CustomPainter {
  const _BarcodePainter(this.preview);

  final BarcodePreview preview;

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / preview.widthMm;
    final scaleY = size.height / preview.heightMm;
    final paint = Paint()..color = AppTheme.navy;
    for (final mark in preview.marks) {
      canvas.drawRect(
        Rect.fromLTWH(
          mark.leftMm * scaleX,
          mark.topMm * scaleY,
          mark.widthMm * scaleX,
          mark.heightMm * scaleY,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarcodePainter oldDelegate) =>
      oldDelegate.preview != preview;
}

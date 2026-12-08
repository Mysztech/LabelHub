import 'dart:typed_data';

import 'package:barcode/barcode.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utilities/label_units.dart';
import '../../../core/utilities/barcode_value.dart';
import '../../../core/utilities/text_utils.dart';
import '../../labels/data/barcode_preview_service.dart';
import '../../labels/domain/entities/barcode_request.dart';
import '../../labels/domain/entities/label_layout.dart';
import '../../records/domain/entities/catalogue_record.dart';
import '../../templates/data/builtin_templates.dart';
import '../../templates/domain/entities/import_template.dart';

/// Builds physically sized, one-label-per-page PDFs for direct-printer output.
class PdfLabelDocumentGenerator {
  const PdfLabelDocumentGenerator({
    BarcodePreviewService barcodePreviewService = const BarcodePreviewService(),
  }) : _barcodePreviewService = barcodePreviewService;

  final BarcodePreviewService _barcodePreviewService;

  Future<Uint8List> generate({
    required List<CatalogueRecord> records,
    required int copies,
    LabelLayout layout = productLabelLayout,
    String primaryFieldKey = 'item_name',
    String secondaryFieldKey = 'price',
  }) async {
    if (records.isEmpty) {
      throw const PdfLabelDocumentException('Select at least one record.');
    }
    if (copies < 1) {
      throw const PdfLabelDocumentException('Copies must be at least one.');
    }

    final document = pw.Document();
    final pageFormat = PdfPageFormat(
      LabelUnits.mmToPoints(layout.widthMm),
      LabelUnits.mmToPoints(layout.heightMm),
      marginAll: 0,
    );
    for (final record in records) {
      if (!layout.isProductTextOnly && !isMissingBarcode(record.barcodeValue)) {
        _validateBarcode(record, layout);
      }
      for (var copy = 0; copy < copies; copy++) {
        document.addPage(
          pw.Page(
            pageFormat: pageFormat,
            margin: pw.EdgeInsets.zero,
            build: (_) => _buildLabel(
              record: record,
              layout: layout,
              primaryFieldKey: primaryFieldKey,
              secondaryFieldKey: secondaryFieldKey,
            ),
          ),
        );
      }
    }
    return document.save();
  }

  void _validateBarcode(CatalogueRecord record, LabelLayout layout) {
    final preview = _barcodePreviewService.create(
      BarcodeRequest(
        value: record.barcodeValue,
        format: productTemplate.barcodeFormat,
        widthMm: layout.barcodeWidthMm,
        heightMm: layout.barcodeHeightMm,
        showText: false,
      ),
    );
    if (!preview.isValid) {
      throw PdfLabelDocumentException(
        '${record.reference} cannot be printed: ${preview.errorMessage}',
      );
    }
  }

  pw.Widget _buildLabel({
    required CatalogueRecord record,
    required LabelLayout layout,
    required String primaryFieldKey,
    required String secondaryFieldKey,
  }) {
    if (layout.isProductTextOnly) {
      final name = TextUtils.wrapLines(_valueFor(record, 'item_name'), 22);
      if (name.length > 4) {
        throw const PdfLabelDocumentException(
          'Product name is too long to fit on this label.',
        );
      }
      final price = TextUtils.productPrice(
        _valueFor(record, 'price'),
        perKg: layout.productPricePerKg,
      );
      final unit = RegExp(
        r'(?:/\s*)?kg$',
        caseSensitive: false,
      ).firstMatch(price);
      return pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(
          LabelUnits.mmToPoints(3),
          LabelUnits.mmToPoints(3),
          LabelUnits.mmToPoints(3),
          LabelUnits.mmToPoints(8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.SizedBox(
              width: LabelUnits.mmToPoints(34),
              height: LabelUnits.mmToPoints(13),
              child: pw.FittedBox(
                fit: pw.BoxFit.scaleDown,
                alignment: pw.Alignment.topLeft,
                child: pw.Text(
                  name.join('\n'),
                  textAlign: pw.TextAlign.left,
                  style: pw.TextStyle(
                    fontSize: LabelUnits.mmToPoints(
                      name.length == 1 && name.first.length <= 8 ? 6 : 4,
                    ),
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ),
            pw.Transform.translate(
              offset: PdfPoint(
                0,
                LabelUnits.mmToPoints(
                  name.length == 1 && name.first.length <= 8 ? 3 : 0,
                ),
              ),
              child: pw.Container(
                width: LabelUnits.mmToPoints(34),
                child: pw.FittedBox(
                  fit: pw.BoxFit.scaleDown,
                  alignment: pw.Alignment.center,
                  child: pw.RichText(
                    text: pw.TextSpan(
                      children: [
                        pw.TextSpan(
                          text: unit == null
                              ? price
                              : price.substring(0, unit.start),
                          style: pw.TextStyle(
                            fontSize: LabelUnits.mmToPoints(6),
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        if (unit != null)
                          pw.TextSpan(
                            text: price.substring(unit.start),
                            style: pw.TextStyle(
                              fontSize: LabelUnits.mmToPoints(3.8),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final horizontalPadding = LabelUnits.mmToPoints(layout.horizontalPaddingMm);
    final verticalPadding = LabelUnits.mmToPoints(layout.verticalPaddingMm);
    final barcodeWidth = LabelUnits.mmToPoints(layout.barcodeWidthMm);
    final barcodeHeight = LabelUnits.mmToPoints(layout.barcodeHeightMm);
    final barcodeTextHeight = LabelUnits.mmToPoints(3);
    final pageHeight = LabelUnits.mmToPoints(layout.heightMm);
    final barcodeTop =
        pageHeight - verticalPadding - barcodeHeight - barcodeTextHeight;
    return pw.Stack(
      children: <pw.Widget>[
        pw.Positioned(
          top: verticalPadding,
          left: horizontalPadding,
          right: horizontalPadding,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Text(
                _valueFor(record, primaryFieldKey),
                maxLines: 3,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(
                  fontSize: LabelUnits.mmToPoints(
                    _valueFor(record, primaryFieldKey).length <= 11 ? 4.2 : 2.5,
                  ),
                ),
              ),
              pw.SizedBox(height: LabelUnits.mmToPoints(0.5)),
              pw.SizedBox(
                width: barcodeWidth,
                child: pw.Text(
                  _valueFor(record, secondaryFieldKey),
                  textAlign: pw.TextAlign.left,
                  maxLines: 1,
                  overflow: pw.TextOverflow.clip,
                  style: pw.TextStyle(fontSize: LabelUnits.mmToPoints(3)),
                ),
              ),
            ],
          ),
        ),
        if (!isMissingBarcode(record.barcodeValue))
          pw.Positioned(
            top: barcodeTop,
            left: horizontalPadding,
            child: pw.BarcodeWidget(
              barcode: _barcodeFor(productTemplate.barcodeFormat),
              data: record.barcodeValue,
              width: barcodeWidth,
              height: barcodeHeight,
              drawText: false,
            ),
          ),
        pw.Positioned(
          top: barcodeTop + barcodeHeight,
          left: horizontalPadding,
          child: pw.SizedBox(
            width: barcodeWidth,
            height: barcodeTextHeight,
            child: pw.Center(
              child: pw.Text(
                isMissingBarcode(record.barcodeValue)
                    ? '-'
                    : record.barcodeValue,
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(
                  fontSize: LabelUnits.mmToPoints(2),
                  letterSpacing: .5,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _valueFor(CatalogueRecord record, String fieldKey) {
    final value = record.values[fieldKey]?.trim();
    return value ?? '';
  }

  Barcode _barcodeFor(BarcodeFormat format) {
    return switch (format) {
      BarcodeFormat.code128 => Barcode.code128(),
      BarcodeFormat.code39 => Barcode.code39(),
      BarcodeFormat.ean13 => Barcode.ean13(),
      BarcodeFormat.qrCode => Barcode.qrCode(),
    };
  }
}

class PdfLabelDocumentException implements Exception {
  const PdfLabelDocumentException(this.message);

  final String message;

  @override
  String toString() => message;
}

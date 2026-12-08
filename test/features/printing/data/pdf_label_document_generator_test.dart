import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/printing/data/pdf_label_document_generator.dart';
import 'package:labelhub/features/records/domain/entities/catalogue_record.dart';
import 'package:labelhub/features/labels/domain/entities/label_layout.dart';

void main() {
  test('generates barcode layouts for missing and valid barcodes', () async {
    final now = DateTime(2026);
    for (final value in ['', '—', '123456']) {
      final record = CatalogueRecord(
        id: value,
        templateId: 'product',
        reference: '1',
        barcodeValue: value,
        values: const {'item_name': 'Milk', 'price': '5.00'},
        createdAt: now,
        updatedAt: now,
      );
      final bytes = await const PdfLabelDocumentGenerator().generate(
        records: [record],
        copies: 1,
        layout: wideProductLabelLayout,
      );
      expect(bytes, isNotEmpty);
    }
  });
  test('generates a product label PDF with a long name and price', () async {
    final now = DateTime(2026);
    final record = CatalogueRecord(
      id: '1',
      templateId: 'product',
      reference: '1',
      barcodeValue: '',
      values: const {
        'item_name': 'MIGHTY WHITE MUFFIN CHOCO CHIPS 70G',
        'price': '5.00',
      },
      createdAt: now,
      updatedAt: now,
    );
    final bytes = await const PdfLabelDocumentGenerator().generate(
      records: [record],
      copies: 1,
    );
    expect(bytes, isNotEmpty);
  });
}

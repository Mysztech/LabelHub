import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/features/printing/data/pdf_label_document_generator.dart';
import 'package:labelhub/features/records/domain/entities/catalogue_record.dart';

void main() {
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

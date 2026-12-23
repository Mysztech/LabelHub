import '../../../core/printing/label_printer.dart';
import '../../../core/printing/printer_catalog.dart';
import '../../labels/domain/entities/label_paper_size.dart';
import '../domain/entities/printer_profile.dart';

/// Sends a small known-good TSPL label so an operator can verify a configured
/// printer independently of imported catalogue data.
class PrinterTestPrintService {
  PrinterTestPrintService({required PrinterCatalog printerCatalog})
    : _printerCatalog = printerCatalog;

  final PrinterCatalog _printerCatalog;

  Future<void> printTestLabel(
    PrinterProfile profile, {
    required LabelPaperSize paper,
  }) async {
    final printer = _printerCatalog.printerFor(profile.connectionType);
    var completed = false;
    try {
      await printer.connect(profile.toDevice());
      final result = await printer.printLabels(
        PrintRequest(
          recordIds: <String>[],
          labels: const <PrintLabelData>[
            PrintLabelData(
              primaryText: 'LabelHub test',
              secondaryText: 'Connection OK',
              barcodeValue: 'TEST-123456',
              copies: 1,
            ),
          ],
          labelWidthMm: paper.widthMm,
          labelHeightMm: paper.heightMm,
        ),
      );
      if (!result.succeeded) {
        throw PrinterTestPrintException(
          result.message ?? 'The printer did not accept the test label.',
        );
      }
      completed = true;
    } finally {
      if (!completed ||
          profile.connectionType != PrinterConnectionType.bluetooth) {
        try {
          await printer.disconnect();
        } on Exception {
          // A best-effort transport close must not mask the test result.
        }
      }
    }
  }
}

class PrinterTestPrintException implements Exception {
  const PrinterTestPrintException(this.message);

  final String message;

  @override
  String toString() => message;
}

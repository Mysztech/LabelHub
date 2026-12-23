import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/database/app_database.dart';
import 'package:labelhub/core/printing/label_printer.dart';
import 'package:labelhub/core/printing/printer_catalog.dart';
import 'package:labelhub/features/labels/data/label_print_settings_repository.dart';
import 'package:labelhub/features/labels/domain/entities/label_layout.dart';
import 'package:labelhub/features/printing/data/direct_label_print_service.dart';
import 'package:labelhub/features/printing/data/printer_profile_repository.dart';
import 'package:labelhub/features/records/domain/entities/catalogue_record.dart';

void main() {
  test('prints and calibrates using the selected label dimensions', () async {
    final database = await AppDatabase.openForTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final profiles = PrinterProfileRepository(database);
    await profiles.saveProfile(
      id: 'p',
      name: 'Printer',
      address: 'AA:BB:CC:DD:EE:FF',
    );
    await profiles.setDefault('p');
    final settings = LabelPrintSettingsRepository(database);
    final printer = _Printer();
    final service = DirectLabelPrintService(
      printerProfiles: profiles,
      printerCatalog: PrinterCatalog(bluetoothPrinter: printer),
      labelSettings: settings,
    );
    final now = DateTime(2026);
    final record = CatalogueRecord(
      id: '1',
      templateId: 'p',
      reference: '1',
      barcodeValue: '1234',
      values: const {'item_name': 'Milk', 'price': '2'},
      createdAt: now,
      updatedAt: now,
    );

    Future<void> printLayout(LabelLayout layout) => service.print(
      records: [record],
      recordCopies: const {},
      layout: layout,
      primaryFieldKey: 'item_name',
      secondaryFieldKey: 'price',
    );

    await printLayout(productLabelLayout);
    expect(printer.request!.labelWidthMm, 40);
    expect(printer.request!.labelHeightMm, 30);

    await settings.save((
      layout: compactProductLabelLayout,
      primaryFieldKey: 'item_name',
      secondaryFieldKey: 'price',
    ));
    await printLayout(compactProductLabelLayout);
    expect(printer.request!.labelWidthMm, 30);
    expect(printer.request!.labelHeightMm, 40);
    await service.calibrateMedia();
    expect(printer.calibration, (30.0, 40.0));
  });
}

class _Printer implements LabelPrinter, TsplMediaCalibratingPrinter {
  int connections = 0;
  PrintRequest? request;
  (double, double)? calibration;

  @override
  Future<void> connect(PrinterDevice device) async {
    connections++;
  }

  @override
  Future<void> disconnect() async {}
  @override
  Future<List<PrinterDevice>> discover() async => [];
  @override
  Future<PrintResult> printLabels(PrintRequest request) async {
    this.request = request;
    return const PrintResult(succeeded: true);
  }

  @override
  Future<PrintResult> calibrateTsplMedia({
    required double widthMm,
    required double heightMm,
  }) async {
    calibration = (widthMm, heightMm);
    return const PrintResult(succeeded: true);
  }
}

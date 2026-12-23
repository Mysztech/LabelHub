import 'package:barcode/barcode.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/printing/bluetooth_thermal_printer.dart';
import 'package:labelhub/core/printing/label_printer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('writes an encoded barcode label to the connected printer', (
    tester,
  ) async {
    const channel = MethodChannel('labelhub/test_bluetooth_printer');
    final calls = <String>[];
    final labelBytes = <int>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call.method);
          if (call.method == 'write') {
            labelBytes.addAll(call.arguments as Uint8List);
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final printer = BluetoothThermalPrinter(
      channel: channel,
      requestBluetoothPermission: () async {},
    );
    await printer.connect(
      const PrinterDevice(id: 'AA:BB:CC:DD:EE:FF#tspl', name: 'Test printer'),
    );

    final result = await tester.runAsync(
      () => printer.printLabels(
        const PrintRequest(
          recordIds: <String>['record-1'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Item',
              secondaryText: 'RM 10.00',
              barcodeValue: 'ITEM-001',
              copies: 1,
            ),
          ],
          labelWidthMm: 50,
          labelHeightMm: 30,
        ),
      ),
    );

    expect(result!.succeeded, isTrue);
    expect(calls.first, 'connect');
    expect(calls.skip(1), everyElement('write'));
    final wire = String.fromCharCodes(labelBytes);
    expect(wire, contains('BAR '));
    expect(wire, isNot(contains('BARCODE ')));
    expect(wire, contains('BITMAP 0,168,50,24,0,'));
  });

  testWidgets('sends binary price-label text and separately drawn bars', (
    tester,
  ) async {
    const channel = MethodChannel('labelhub/test_raster_printer');
    final bytes = <int>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'write') bytes.addAll(call.arguments as Uint8List);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final printer = BluetoothThermalPrinter(
      channel: channel,
      requestBluetoothPermission: () async {},
    );
    await printer.connect(
      const PrinterDevice(id: 'AA:BB:CC:DD:EE:FF#tspl', name: 'Test printer'),
    );
    final result = await tester.runAsync(
      () => printer.printLabels(
        const PrintRequest(
          recordIds: <String>['a'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Ayam',
              secondaryText: '0.00',
              barcodeValue: '2000112005052',
              copies: 1,
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
        ),
      ),
    );
    expect(result!.succeeded, isTrue);
    final wire = String.fromCharCodes(bytes);
    expect(wire, contains('BITMAP 0,12,40,48,0,'));
    expect(wire, contains('BITMAP 0,64,40,48,0,'));
    expect(wire, contains('BAR '));
    expect(wire, isNot(contains('BARCODE ')));
    expect(wire, contains('BITMAP 0,176,40,24,0,'));
    expect(wire, isNot(contains('TEXT 82,176,"1"')));
    final printedBars = RegExp(
      r'BAR (\d+),116,(\d+),52\r\n',
    ).allMatches(wire).toList();
    final expectedBars = Barcode.code128()
        .make('2000112005052', width: 1, height: 1)
        .whereType<BarcodeBar>()
        .where((bar) => bar.black)
        .toList();
    expect(printedBars, hasLength(expectedBars.length));
    final first = int.parse(printedBars.first[1]!);
    final last = printedBars.last;
    expect(first, greaterThanOrEqualTo(20));
    expect(int.parse(last[1]!) + int.parse(last[2]!), lessThanOrEqualTo(300));
    final scale = int.parse(printedBars.first[2]!) / expectedBars.first.width;
    for (var i = 0; i < expectedBars.length; i++) {
      expect(
        int.parse(printedBars[i][1]!) - first,
        closeTo((expectedBars[i].left - expectedBars.first.left) * scale, .01),
      );
      expect(
        int.parse(printedBars[i][2]!),
        closeTo(expectedBars[i].width * scale, .01),
      );
    }
    expect(wire, endsWith('PRINT 1,1\r\n'));
  });
}

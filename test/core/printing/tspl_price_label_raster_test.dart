import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/printing/label_printer.dart';
import 'package:labelhub/core/printing/tspl_label_command_encoder.dart';

void main() {
  testWidgets('product names render at a consistent size', (tester) async {
    PrintRequest request(String name) => PrintRequest(
      recordIds: const ['a'],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isProductTextOnly: true,
      labels: [
        PrintLabelData(
          primaryText: name,
          secondaryText: '10.00',
          barcodeValue: '',
          copies: 1,
        ),
      ],
    );
    Future<void> checkName(String name) async {
      final bytes = (await tester.runAsync(
        () => const TsplLabelCommandEncoder().encodeForPrinter(request(name)),
      ))!;
      final header = RegExp(
        r'BITMAP 0,44,40,48,0,',
      ).firstMatch(String.fromCharCodes(bytes))!;
      final bounds = _blackBoundsForHeight(bytes, header.end, 48);
      expect(bounds.$2, greaterThan(bounds.$1));
    }

    await checkName('Betik Kg');
    await checkName('Bayam Hijau');
    await checkName('Batang Sup/Saderi');
  });

  testWidgets(
    'renders price-label name left and price centered as TSPL bitmaps',
    (tester) async {
      const request = PrintRequest(
        recordIds: <String>['ayam'],
        labels: <PrintLabelData>[
          PrintLabelData(
            primaryText: 'Ayam',
            secondaryText: '0.00',
            barcodeValue: '2000112005052',
            copies: 2,
          ),
        ],
        labelWidthMm: 40,
        labelHeightMm: 30,
        isPriceLabel: true,
      );
      final bytes = (await tester.runAsync(
        () => const TsplLabelCommandEncoder().encodeForPrinter(request),
      ))!;
      final wire = String.fromCharCodes(bytes);
      const nameHeader = 'BITMAP 0,12,40,32,0,';
      const priceHeader = 'BITMAP 0,48,40,48,0,';
      final nameStart = wire.indexOf(nameHeader) + nameHeader.length;
      final priceStart = wire.indexOf(priceHeader) + priceHeader.length;
      expect(nameStart, greaterThanOrEqualTo(nameHeader.length));
      expect(priceStart, greaterThan(nameStart + 40 * 32));
      expect(RegExp('BITMAP 0,12,40,32,0,').allMatches(wire), hasLength(2));
      expect(RegExp('BITMAP 0,48,40,48,0,').allMatches(wire), hasLength(2));
      expect(wire, contains('BAR '));
      expect(wire, contains('BITMAP 0,160,40,24,0,'));
      expect(wire, contains('PRINT 1,1\r\n'));

      final nameBounds = _blackBoundsForHeight(bytes, nameStart, 32);
      final priceBounds = _blackBounds(bytes, priceStart);
      const barcodeTextHeader = 'BITMAP 0,160,40,24,0,';
      final barcodeTextStart =
          wire.indexOf(barcodeTextHeader) + barcodeTextHeader.length;
      expect(barcodeTextStart, greaterThanOrEqualTo(barcodeTextHeader.length));
      final barcodeTextBounds = _blackBoundsForHeight(
        bytes,
        barcodeTextStart,
        24,
      );
      expect(nameBounds.$1, inInclusiveRange(24, 30));
      expect((priceBounds.$1 + priceBounds.$2) / 2, closeTo(160, 5));
      expect(priceBounds.$2 - priceBounds.$1, greaterThan(50));
      expect(barcodeTextBounds.$2, greaterThan(barcodeTextBounds.$1));
      expect(
        (barcodeTextBounds.$1 + barcodeTextBounds.$2) / 2,
        closeTo(160, 5),
      );
    },
  );

  testWidgets('prints a larger dated name and separates left-aligned dates', (
    tester,
  ) async {
    const request = PrintRequest(
      recordIds: <String>['chicken'],
      labels: <PrintLabelData>[
        PrintLabelData(
          primaryText: 'Chicken Chop',
          secondaryText: '25.54',
          barcodeValue: '8885020760019',
          copies: 1,
          expiryDate: '2027-12-31',
          receiveDate: '2026-11-26',
        ),
      ],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isPriceLabel: true,
    );
    final bytes = (await tester.runAsync(
      () => const TsplLabelCommandEncoder().encodeForPrinter(request),
    ))!;
    final wire = String.fromCharCodes(bytes);
    expect(wire, contains('BITMAP 0,8,40,32,0,'));
    expect(wire, contains('BITMAP 0,44,40,40,0,'));
    expect(wire, contains('BITMAP 0,136,40,24,0,'));
    expect(wire, contains('TEXT 24,164,"1",0,1,1,"EXP:2027-12-31"'));
    expect(wire, contains('TEXT 24,186,"1",0,1,1,"RCV:2026-11-26"'));
  });

  testWidgets('product names are left aligned and prices centered', (
    tester,
  ) async {
    const request = PrintRequest(
      recordIds: ['a'],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isProductTextOnly: true,
      labels: [
        PrintLabelData(
          primaryText: 'SUPERLONGPRODUCTNAMEWITHOUTSPACES AND FRESH CHICKEN',
          secondaryText: '12.50',
          barcodeValue: '',
          copies: 1,
        ),
      ],
    );
    final bytes = (await tester.runAsync(
      () => const TsplLabelCommandEncoder().encodeForPrinter(request),
    ))!;
    final wire = String.fromCharCodes(bytes);
    final headers = RegExp(
      r'BITMAP 0,(\d+),40,(\d+),0,',
    ).allMatches(wire).toList();
    expect(headers.length, greaterThan(2));
    for (final header in headers) {
      final top = int.parse(header.group(1)!);
      final height = int.parse(header.group(2)!);
      expect(top + height, lessThanOrEqualTo(240));
      final bounds = _blackBoundsForHeight(bytes, header.end, height);
      expect(bounds.$2, greaterThan(bounds.$1));
      if (header == headers.last) {
        expect((bounds.$1 + bounds.$2) / 2, closeTo(160, 8));
      } else {
        expect(bounds.$1, inInclusiveRange(20, 30));
      }
      expect(bounds.$2, lessThan(300));
    }
  });

  testWidgets('product names use standard size while long names fit', (
    tester,
  ) async {
    for (final name in [
      'Ayam',
      'Mangga Emas',
      'Keropok Keping Pack (1kg)',
      'MIGHTY WHITE MUFFIN CHOCO CHIPS 70G',
    ]) {
      final request = PrintRequest(
        recordIds: const ['a'],
        labelWidthMm: 40,
        labelHeightMm: 30,
        isProductTextOnly: true,
        labels: [
          PrintLabelData(
            primaryText: name,
            secondaryText: '15.00',
            barcodeValue: '',
            copies: 1,
          ),
        ],
      );
      final bytes = (await tester.runAsync(
        () => const TsplLabelCommandEncoder().encodeForPrinter(request),
      ))!;
      final headers = RegExp(
        r'BITMAP 0,(\d+),40,(\d+),0,',
      ).allMatches(String.fromCharCodes(bytes)).toList();
      expect(headers.length, greaterThanOrEqualTo(2));
      for (final line in headers.take(headers.length - 1)) {
        expect(int.parse(line.group(2)!), inInclusiveRange(20, 48));
      }
      expect(int.parse(headers.last.group(2)!), 48);
      final previous = headers[headers.length - 2];
      expect(
        int.parse(headers.last.group(1)!) -
            int.parse(previous.group(1)!) -
            int.parse(previous.group(2)!),
        greaterThanOrEqualTo(8),
      );
    }
  });

  testWidgets('keeps product text native and renders barcode text', (
    tester,
  ) async {
    const request = PrintRequest(
      recordIds: <String>['a'],
      labels: <PrintLabelData>[
        PrintLabelData(
          primaryText: 'Milk',
          secondaryText: '10',
          barcodeValue: '123456',
          copies: 1,
        ),
      ],
      labelWidthMm: 40,
      labelHeightMm: 30,
    );
    const encoder = TsplLabelCommandEncoder();
    final bytes = (await tester.runAsync(
      () => encoder.encodeForPrinter(request),
    ))!;
    final wire = String.fromCharCodes(bytes);
    expect(wire, contains('TEXT 24,12,"5",0,1,1,"Milk"'));
    expect(wire, contains('BITMAP 0,168,40,24,0,'));
    expect(wire, isNot(contains('BARCODE ')));
  });
}

(int, int) _blackBounds(Uint8List bytes, int start) =>
    _blackBoundsForHeight(bytes, start, 48);

(int, int) _blackBoundsForHeight(Uint8List bytes, int start, int height) {
  var left = 320;
  var right = -1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < 320; x++) {
      if (bytes[start + y * 40 + x ~/ 8] & (128 >> (x % 8)) == 0) {
        if (x < left) left = x;
        if (x > right) right = x;
      }
    }
  }
  return (left, right);
}

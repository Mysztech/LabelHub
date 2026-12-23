import 'package:flutter_test/flutter_test.dart';
import 'package:labelhub/core/printing/label_printer.dart';
import 'package:labelhub/core/printing/tspl_label_command_encoder.dart';

void main() {
  const encoder = TsplLabelCommandEncoder();

  test('price labels use the same name size and wrap longer names', () {
    String commands(String name) => String.fromCharCodes(
      encoder.encode(
        PrintRequest(
          recordIds: const ['1'],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
          labels: [
            PrintLabelData(
              primaryText: name,
              secondaryText: '1.00',
              barcodeValue: '1234',
              copies: 1,
            ),
          ],
        ),
      ),
    );
    expect(commands('Teh Tarik'), contains('TEXT 24,12,"4",0,1,1,"Teh Tarik"'));
    expect(commands('seven up'), contains('TEXT 24,12,"4",0,1,1,"seven up"'));
    expect(
      commands('Mineral Water (500ml)'),
      contains('TEXT 24,12,"4",0,1,1,"Mineral Water (500ml)"'),
    );
    const longName = 'MIGHTY WHITE MUFFIN CHOCO CHIPS 70G';
    final longCommands = commands(longName);
    final nameLines = RegExp(r'TEXT 24,\d+,"[2-4]",0,1,1,"([^"]*)"')
        .allMatches(longCommands)
        .map((match) => match.group(1)!)
        .join()
        .replaceAll(' ', '');
    expect(nameLines, longName.replaceAll(' ', ''));
    expect(longCommands, contains('BARCODE '));
  });

  PrintRequest request({
    String barcodeValue = 'ITEM-1001',
    String primaryText = 'Blue T-Shirt',
    String secondaryText = '29.90',
    String expiryDate = '2027-12-31',
    String receiveDate = '',
    double widthMm = 40,
    bool secondaryFieldIsPrice = true,
  }) => PrintRequest(
    recordIds: const <String>['record-1'],
    labels: <PrintLabelData>[
      PrintLabelData(
        primaryText: primaryText,
        secondaryText: secondaryText,
        barcodeValue: barcodeValue,
        copies: 1,
        expiryDate: expiryDate,
        receiveDate: receiveDate,
      ),
    ],
    labelWidthMm: widthMm,
    labelHeightMm: 30,
    secondaryFieldIsPrice: secondaryFieldIsPrice,
  );

  test('formats numeric prices in generic, product and price labels', () {
    for (final layout in [0, 1, 2]) {
      final output = String.fromCharCodes(
        encoder.encode(
          PrintRequest(
            recordIds: const ['one'],
            labelWidthMm: 40,
            labelHeightMm: 30,
            isProductTextOnly: layout == 1,
            isPriceLabel: layout == 2,
            labels: const [
              PrintLabelData(
                primaryText: 'Milk',
                secondaryText: '2.5',
                barcodeValue: '',
                copies: 1,
              ),
            ],
          ),
        ),
      );
      expect(output, contains(layout == 0 ? '2.50' : 'RM 2.50'));
    }
  });

  test('prints a dash instead of barcode bars for missing values', () {
    for (final value in ['', '-', '—']) {
      final commands = String.fromCharCodes(
        encoder.encode(request(barcodeValue: value)),
      );
      expect(commands, isNot(contains('BARCODE ')));
      expect(commands, contains(',"1",0,1,1,"-"'));
    }
  });

  test('product text label left aligns name and centers raised price', () {
    const textRequest = PrintRequest(
      recordIds: ['record-1'],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isProductTextOnly: true,
      labels: [
        PrintLabelData(
          primaryText: 'Milk',
          secondaryText: '29.90',
          barcodeValue: 'ITEM-1001',
          expiryDate: '2027-12-31',
          copies: 1,
        ),
      ],
    );
    final commands = String.fromCharCodes(encoder.encode(textRequest));
    expect(commands, contains('SIZE 40 mm,30 mm'));
    expect(commands, contains('TEXT 24,44,"5",0,1,1,"Milk"'));
    expect(commands, contains('TEXT 0,116,"5",0,1,1,"RM 29.90 /KG"'));
    expect(commands, isNot(contains('BARCODE')));
    expect(commands, isNot(contains('ITEM-1001')));
    expect(commands, isNot(contains('2027-12-31')));
  });

  test('product label without kg omits an existing unit', () {
    const request = PrintRequest(
      recordIds: ['record-1'],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isProductTextOnly: true,
      productPricePerKg: false,
      labels: [
        PrintLabelData(
          primaryText: 'Milk',
          secondaryText: '12.50 /kg',
          barcodeValue: '',
          copies: 1,
        ),
      ],
    );
    final commands = String.fromCharCodes(encoder.encode(request));
    expect(commands, contains('TEXT 32,116,"5",0,1,1,"RM 12.50"'));
    expect(commands, isNot(contains('/kg')));
  });

  test('uses the same font for Betik Kg and Bayam Hijau', () {
    const request = PrintRequest(
      recordIds: ['1'],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isProductTextOnly: true,
      labels: [
        PrintLabelData(
          primaryText: 'Betik Kg',
          secondaryText: '18.90',
          barcodeValue: '',
          copies: 1,
        ),
        PrintLabelData(
          primaryText: 'Bayam Hijau',
          secondaryText: '16.00',
          barcodeValue: '',
          copies: 1,
        ),
      ],
    );
    final commands = String.fromCharCodes(encoder.encode(request));
    expect(commands, contains('TEXT 24,44,"5",0,1,1,"Betik Kg"'));
    expect(commands, contains('TEXT 24,44,"5",0,1,1,"Bayam Hijau"'));
  });

  test('wraps a long product name without losing text', () {
    const name = 'SUPERLONGPRODUCTNAMEWITHOUTSPACES AND FRESH CHICKEN';
    const request = PrintRequest(
      recordIds: ['record-1'],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isProductTextOnly: true,
      labels: [
        PrintLabelData(
          primaryText: name,
          secondaryText: '12.50',
          barcodeValue: '',
          copies: 1,
        ),
      ],
    );
    final commands = String.fromCharCodes(encoder.encode(request));
    final textLines = RegExp(
      r'TEXT (\d+),(\d+),"([2-5])",0,1,1,"([^"]*)"',
    ).allMatches(commands).toList();
    expect(textLines.length, greaterThan(2));
    expect(textLines.last.group(4), 'RM 12.50 /KG');
    expect(textLines.last.group(2), '136');
    expect(
      textLines
          .take(textLines.length - 1)
          .map((m) => m.group(4))
          .join()
          .replaceAll(' ', ''),
      name.replaceAll(' ', ''),
    );
    for (final line in textLines.take(textLines.length - 1)) {
      expect(int.parse(line.group(2)!), lessThan(240));
    }
    expect(commands, isNot(contains('BARCODE')));
  });

  test('encodes a 40 by 30 mm label with native text and barcode commands', () {
    final commands = String.fromCharCodes(encoder.encode(request()));

    expect(commands, contains('SIZE 40 mm,30 mm'));
    expect(commands, isNot(contains('GAP ')));
    expect(commands, contains('TEXT 24,12,"3",0,1,1,"Blue T-Shirt"'));
    expect(commands, contains('TEXT 24,40,"2",0,1,1,"29.90"'));
    expect(commands, contains('BARCODE 26,64,"128",52,0,0,2,2,"ITEM-1001"'));
    expect(commands, contains('TEXT 106,124,"1",0,1,1,"ITEM-1001"'));
    expect(commands, endsWith('PRINT 1,1\r\n'));
    expect(commands, isNot(contains('BITMAP')));
  });

  test('wraps long names and rejects names that cannot fit', () {
    final short = String.fromCharCodes(
      encoder.encode(request(primaryText: 'Milk')),
    );
    expect(short, contains('TEXT 24,12,"4",0,1,1,"Milk"'));
    final long = String.fromCharCodes(
      encoder.encode(
        request(primaryText: 'Delicious blueberry muffin with chocolate chips'),
      ),
    );
    expect(long, contains('"Delicious blueberry"'));
    expect(long, contains('"muffin with chocolate"'));
    expect(long, contains('"chips"'));
    expect(
      () => encoder.encode(request(primaryText: 'x' * 100)),
      throwsFormatException,
    );
  });

  test('enlarges the name and price only when both dates are empty', () {
    final noDates = String.fromCharCodes(
      encoder.encode(
        request(primaryText: 'Milk', expiryDate: '', receiveDate: '  '),
      ),
    );
    expect(noDates, contains('TEXT 24,12,"5",0,1,1,"Milk"'));
    expect(noDates, contains('TEXT 24,64,"2",0,2,2,"29.90"'));
    expect(noDates, contains('BARCODE 26,108,"128",52,0,0,2,2,"ITEM-1001"'));

    for (final dates in [
      (expiry: '2027-12-31', receive: ''),
      (expiry: '', receive: '2026-11-19'),
    ]) {
      final dated = String.fromCharCodes(
        encoder.encode(
          request(
            primaryText: 'Milk',
            expiryDate: dates.expiry,
            receiveDate: dates.receive,
          ),
        ),
      );
      expect(dated, contains('TEXT 24,12,"4",0,1,1,"Milk"'));
      expect(dated, contains('TEXT 24,48,"2",0,1,1,"29.90"'));
    }
  });

  test('wraps an enlarged name and keeps the barcode inside the label', () {
    final commands = String.fromCharCodes(
      encoder.encode(request(primaryText: 'Blue T-Shirt', expiryDate: '')),
    );
    expect(commands, contains('TEXT 24,12,"4",0,1,1,"Blue"'));
    expect(commands, contains('TEXT 24,44,"4",0,1,1,"T-Shirt"'));
    expect(commands, contains('TEXT 24,80,"2",0,2,2,"29.90"'));
    expect(commands, contains('BARCODE 26,124,"128",52,0,0,2,2,"ITEM-1001"'));
  });

  test('keeps long names and second fields within the available width', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        request(
          primaryText: 'x' * 60,
          secondaryText: '123456789012345678',
          secondaryFieldIsPrice: false,
          expiryDate: '',
        ),
      ),
    );
    expect(commands, contains('TEXT 24,12,"2",0,1,1,"${'x' * 22}"'));
    expect(commands, contains('TEXT 24,32,"2",0,1,1,"${'x' * 22}"'));
    expect(commands, contains('TEXT 24,52,"2",0,1,1,"${'x' * 16}"'));
    expect(commands, contains('TEXT 24,76,"2",0,1,1,"123456789012345678"'));
    expect(commands, contains('BARCODE 26,100,"128",52,0,0,2,2,"ITEM-1001"'));
  });

  test('rejects barcode values that cannot form a TSPL command', () {
    expect(
      () => encoder.encode(request(barcodeValue: 'ITEM\n1001')),
      throwsFormatException,
    );
  });

  test('rejects a label that has no room for barcode text and dates', () {
    expect(
      () => encoder.encode(
        const PrintRequest(
          recordIds: ['a'],
          labelWidthMm: 40,
          labelHeightMm: 15,
          labels: [
            PrintLabelData(
              primaryText: 'Milk',
              secondaryText: '2.00',
              barcodeValue: '123456',
              copies: 1,
              expiryDate: '2027-12-31',
            ),
          ],
        ),
      ),
      throwsFormatException,
    );
  });

  test(
    'fits and centers barcodes on a narrow label or rejects oversize values',
    () {
      final commands = String.fromCharCodes(
        encoder.encode(request(widthMm: 30)),
      );
      expect(commands, contains('BARCODE 53,64,"128",52,0,0,1,1,"ITEM-1001"'));
      expect(
        () => encoder.encode(request(widthMm: 30, barcodeValue: 'A' * 30)),
        throwsFormatException,
      );
      expect(
        () => encoder.encode(request(barcodeValue: 'abcé')),
        throwsFormatException,
      );
    },
  );

  test('uses wider bars for a 13-digit numeric barcode when it fits', () {
    final commands = String.fromCharCodes(
      encoder.encode(request(barcodeValue: '2000112005052')),
    );
    expect(
      commands,
      contains('BARCODE 37,64,"128",52,0,0,2,2,"2000112005052"'),
    );
    expect(commands, contains('TEXT 82,124,"1",0,1,1,"2000112005052"'));
  });

  test('omits barcode commands when the barcode is blank', () {
    final commands = String.fromCharCodes(
      encoder.encode(request(barcodeValue: '')),
    );

    expect(commands, isNot(contains('BARCODE')));
  });

  test('encodes a price label with centered price and left-aligned dates', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        PrintRequest(
          recordIds: const <String>['record-1'],
          labels: const <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Blue T-Shirt',
              secondaryText: 'RM 29.90',
              barcodeValue: 'ITEM-1001',
              copies: 1,
              expiryDate: '2027-12-31',
              receiveDate: '2026-11-19',
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
        ),
      ),
    );

    expect(commands, contains('TEXT 24,8,"4",0,1,1,"Blue T-Shirt"'));
    expect(commands, contains('TEXT 64,44,"2",0,2,2,"RM 29.90"'));
    expect(commands, contains('BARCODE 26,88,"128",40,0,0,2,2,"ITEM-1001"'));
    expect(commands, contains('TEXT 106,136,"1",0,1,1,"ITEM-1001"'));
    expect(commands, contains('TEXT 24,164,"1",0,1,1,"EXP:2027-12-31"'));
    expect(commands, contains('TEXT 24,186,"1",0,1,1,"RCV:2026-11-19"'));
  });

  test('keeps price-label dates below a two-line product name', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        PrintRequest(
          recordIds: const <String>['record-1'],
          labels: const <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Delicious Blueberry Muffin',
              secondaryText: 'RM 29.90',
              barcodeValue: '',
              copies: 1,
              expiryDate: '2027-12-31',
              receiveDate: '2026-11-19',
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
        ),
      ),
    );

    expect(commands, contains('TEXT 24,8,"3",0,1,1,"Delicious Blueberry"'));
    expect(commands, contains('TEXT 24,32,"3",0,1,1,"Muffin"'));
    expect(commands, contains('TEXT 64,60,"2",0,2,2,"RM 29.90"'));
    expect(commands, contains('TEXT 24,180,"1",0,1,1,"EXP:2027-12-31"'));
    expect(commands, contains('TEXT 24,202,"1",0,1,1,"RCV:2026-11-19"'));
    expect(commands, isNot(contains('BARCODE')));
  });

  test('prints a reference-style price label without dates', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        const PrintRequest(
          recordIds: <String>['a'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'As-Syifa Rempah Ayam Madu 150g',
              secondaryText: 'RM 8.00',
              barcodeValue: '1111016484',
              copies: 1,
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
        ),
      ),
    );
    expect(commands, contains('TEXT 24,12,"3",0,1,1,"As-Syifa Rempah"'));
    expect(commands, contains('TEXT 24,36,"3",0,1,1,"Ayam Madu 150g"'));
    expect(commands, contains('TEXT 48,64,"3",0,2,2,"RM 8.00"'));
    expect(commands, contains('BARCODE 70,116,"128",52,0,0,2,2,"1111016484"'));
    expect(commands, contains('TEXT 100,176,"1",0,1,1,"1111016484"'));
  });

  test(
    'adds RM to prices once and keeps a centered enlarged price without dates',
    () {
      for (final value in ['8.00', 'RM 8.00', 'rm8.00']) {
        final commands = String.fromCharCodes(
          encoder.encode(
            PrintRequest(
              recordIds: const <String>['a'],
              labels: <PrintLabelData>[
                PrintLabelData(
                  primaryText: 'Milk',
                  secondaryText: value,
                  barcodeValue: '1111016484',
                  copies: 1,
                ),
              ],
              labelWidthMm: 40,
              labelHeightMm: 30,
              isPriceLabel: true,
            ),
          ),
        );
        expect(commands, contains('TEXT 24,12,"4",0,1,1,"Milk"'));
        expect(commands, contains('TEXT 48,48,"3",0,2,2,"RM 8.00"'));
        expect(
          commands,
          contains('BARCODE 70,100,"128",52,0,0,2,2,"1111016484"'),
        );
        expect(commands, isNot(contains('RM RM')));
      }
    },
  );

  test('does not add RM to an empty or non-price second field', () {
    PrintRequest priceLabel(String value, {bool isPrice = true}) =>
        PrintRequest(
          recordIds: const <String>['a'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Milk',
              secondaryText: value,
              barcodeValue: '',
              copies: 1,
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
          secondaryFieldIsPrice: isPrice,
        );
    expect(
      String.fromCharCodes(encoder.encode(priceLabel(''))),
      isNot(contains('RM')),
    );
    final commands = String.fromCharCodes(
      encoder.encode(priceLabel('Fresh', isPrice: false)),
    );
    expect(commands, contains('"Fresh"'));
    expect(commands, isNot(contains('RM')));
  });

  test('fits a long name and uses the standard size for a dated name', () {
    PrintRequest label(String name, String expiry) => PrintRequest(
      recordIds: const <String>['a'],
      labels: <PrintLabelData>[
        PrintLabelData(
          primaryText: name,
          secondaryText: '8.00',
          barcodeValue: '1111016484',
          copies: 1,
          expiryDate: expiry,
        ),
      ],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isPriceLabel: true,
    );
    final long = String.fromCharCodes(encoder.encode(label('x' * 60, '')));
    expect(long, contains('TEXT 24,12,"2",0,1,1,"${'x' * 22}"'));
    expect(long, contains('TEXT 24,52,"2",0,1,1,"${'x' * 16}"'));
    expect(long, contains('TEXT 48,76,"3",0,2,2,"RM 8.00"'));
    expect(long, contains('BARCODE 70,128,"128",52,0,0,2,2,"1111016484"'));
    final dated = String.fromCharCodes(
      encoder.encode(label('Milk', '2027-12-31')),
    );
    expect(dated, contains('TEXT 24,8,"4",0,1,1,"Milk"'));
    expect(dated, contains('TEXT 76,44,"2",0,2,2,"RM 8.00"'));
    expect(dated, contains('TEXT 24,172,"1",0,1,1,"EXP:2027-12-31"'));
  });

  test('rejects price-label names and barcodes that cannot fit', () {
    PrintRequest priceRequest(String name, String barcode) => PrintRequest(
      recordIds: const <String>['a'],
      labels: <PrintLabelData>[
        PrintLabelData(
          primaryText: name,
          secondaryText: 'RM 8.00',
          barcodeValue: barcode,
          copies: 1,
        ),
      ],
      labelWidthMm: 40,
      labelHeightMm: 30,
      isPriceLabel: true,
    );
    expect(
      () => encoder.encode(priceRequest('x' * 100, '123')),
      throwsFormatException,
    );
    expect(
      () => encoder.encode(priceRequest('Milk', 'A' * 40)),
      throwsFormatException,
    );
  });

  test('left-aligns a receive date when no expiry date is present', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        const PrintRequest(
          recordIds: <String>['a'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Milk',
              secondaryText: '8.00',
              barcodeValue: '1111016484',
              copies: 1,
              receiveDate: '2026-11-26',
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
        ),
      ),
    );
    expect(commands, contains('TEXT 24,172,"1",0,1,1,"RCV:2026-11-26"'));
    expect(commands, isNot(contains('EXP:')));
  });

  test('fits a three-line price-label name with both dates', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        const PrintRequest(
          recordIds: <String>['a'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Delicious blueberry muffin with chocolate chips',
              secondaryText: 'RM 8.00',
              barcodeValue: '1111016484',
              copies: 1,
              expiryDate: '2027-12-31',
              receiveDate: '2026-11-19',
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
        ),
      ),
    );
    expect(commands, contains('TEXT 24,48,"2",0,1,1,"chips"'));
    expect(commands, contains('TEXT 76,72,"2",0,2,2,"RM 8.00"'));
    expect(commands, contains('BARCODE 70,116,"128",40,0,0,2,2,"1111016484"'));
    expect(commands, contains('TEXT 24,192,"1",0,1,1,"EXP:2027-12-31"'));
    expect(commands, contains('TEXT 24,214,"1",0,1,1,"RCV:2026-11-19"'));
  });

  test('prints receive date below expiry below the barcode', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        request(expiryDate: '2027-12-31', receiveDate: '2026-11-19'),
      ),
    );

    expect(commands, contains('TEXT 76,152,"1",0,1,1,"EXP:2027-12-31"'));
    expect(commands, contains('TEXT 76,172,"1",0,1,1,"RCV:2026-11-19"'));
  });

  test('keeps stacked dates inside a narrow label', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        PrintRequest(
          recordIds: const <String>['record-1'],
          labels: const <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Delicious Blueberry Muffin',
              secondaryText: '29.90',
              barcodeValue: 'ITEM-1001',
              copies: 1,
              expiryDate: '2027-12-31',
              receiveDate: '2026-11-19',
            ),
          ],
          labelWidthMm: 30,
          labelHeightMm: 40,
        ),
      ),
    );

    expect(commands, contains('TEXT 36,174,"1",0,1,1,"EXP:2027-12-31"'));
    expect(commands, contains('TEXT 36,194,"1",0,1,1,"RCV:2026-11-19"'));
  });

  test('reserves room for both dates after a three-line product name', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        request(
          primaryText: 'Delicious blueberry muffin with chocolate chips',
          expiryDate: '2027-12-31',
          receiveDate: '2026-11-19',
        ),
      ),
    );
    expect(commands, contains('TEXT 24,56,"2",0,1,1,"chips"'));
    expect(commands, contains('TEXT 24,84,"2",0,1,1,"29.90"'));
    expect(commands, contains('BARCODE 26,108,"128",52,0,0,2,2,"ITEM-1001"'));
    expect(commands, contains('TEXT 76,196,"1",0,1,1,"EXP:2027-12-31"'));
    expect(commands, contains('TEXT 76,216,"1",0,1,1,"RCV:2026-11-19"'));
  });

  test('uses the same single-label commands for each requested copy', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        PrintRequest(
          recordIds: const <String>['record-1'],
          labels: const <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Blue T-Shirt',
              secondaryText: '29.90',
              barcodeValue: 'ITEM-1001',
              copies: 50,
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
        ),
      ),
    );

    expect(commands, endsWith('PRINT 1,1\r\n'));
    expect(RegExp(r'PRINT 1,1').allMatches(commands), hasLength(50));
    expect(RegExp(r'CLS').allMatches(commands), hasLength(50));
    final blocks = commands.split('PRINT 1,1\r\n');
    expect(blocks.take(50).toSet(), hasLength(1));
  });

  test('prints multiple products and copies without extra feed commands', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        const PrintRequest(
          recordIds: <String>['a', 'b'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Milk',
              secondaryText: '10',
              barcodeValue: '123456',
              copies: 2,
            ),
            PrintLabelData(
              primaryText: 'Tea',
              secondaryText: '5',
              barcodeValue: '654321',
              copies: 3,
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
        ),
      ),
    );
    expect(
      RegExp(r'^PRINT 1,1\r$', multiLine: true).allMatches(commands),
      hasLength(5),
    );
    expect(commands, isNot(contains('FEED')));
    expect(commands, isNot(contains('GAPDETECT')));
    expect(commands, isNot(contains('GAP ')));
    expect(RegExp('"Milk"').allMatches(commands), hasLength(2));
    expect(RegExp('"Tea"').allMatches(commands), hasLength(3));
  });

  test('prints every requested price-label copy', () {
    final commands = String.fromCharCodes(
      encoder.encode(
        const PrintRequest(
          recordIds: <String>['a'],
          labels: <PrintLabelData>[
            PrintLabelData(
              primaryText: 'Milk',
              secondaryText: '10',
              barcodeValue: '',
              copies: 2,
            ),
          ],
          labelWidthMm: 40,
          labelHeightMm: 30,
          isPriceLabel: true,
        ),
      ),
    );
    expect(RegExp('PRINT 1,1').allMatches(commands), hasLength(2));
    expect(RegExp('"Milk"').allMatches(commands), hasLength(2));
  });
}

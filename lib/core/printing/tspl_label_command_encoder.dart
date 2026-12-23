import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:barcode/barcode.dart';
import '../utilities/barcode_value.dart';

import '../utilities/text_utils.dart';
import 'label_printer.dart';

/// Produces native TSPL commands for a 203-DPI product label.
///
/// Price-label names and prices can be rasterized to avoid printer font differences.
class TsplLabelCommandEncoder {
  const TsplLabelCommandEncoder();

  static const _barcodeTextHeight = 24;
  static const _barcodeTextGap = 8;
  static const _barcodeDateOffset = 36;

  Future<Uint8List> encodeForPrinter(PrintRequest request) async {
    final encoded = encode(request);
    final lines = String.fromCharCodes(encoded).split('\r\n');
    final textPattern = RegExp(
      r'^TEXT (\d+),(\d+),"([2-5])",0,(\d+),(\d+),"((?:\\.|[^"])*)"$',
    );
    final output = BytesBuilder();
    final widthDots = (request.labelWidthMm * 203 / 25.4).round();
    final barcodePattern = RegExp(
      r'^BARCODE \d+,(\d+),"128",(\d+),0,0,\d+,\d+,"((?:\\.|[^"])*)"$',
    );
    final barcodeTextPattern = RegExp(
      r'^TEXT \d+,(\d+),"1",0,1,1,"((?:\\.|[^"])*)"$',
    );
    var block = <int>[];
    final priceLines = <int>{};
    for (var i = 0; i < lines.length; i++) {
      if (textPattern.hasMatch(lines[i])) block.add(i);
      if (lines[i] == 'PRINT 1,1') {
        if (block.isNotEmpty) priceLines.add(block.last);
        block = <int>[];
      }
    }
    final cache = <String, Uint8List>{};
    var barcodeTextLine = -1;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.isEmpty) continue;
      final barcodeMatch = barcodePattern.firstMatch(line);
      if (barcodeMatch != null) {
        barcodeTextLine = i + 1;
        final value = barcodeMatch[3]!.replaceAll(r'\"', '"');
        final bars = Barcode.code128()
            .make(value, width: 1, height: 1)
            .whereType<BarcodeBar>()
            .toList();
        final module = bars
            .map((bar) => bar.width)
            .reduce((a, b) => a < b ? a : b);
        final modules = (1 / module).round();
        final moduleWidth = (modules + 20) * 2 <= widthDots ? 2 : 1;
        if ((modules + 20) * moduleWidth > widthDots) {
          throw const FormatException(
            'Barcode is too long to fit on this label.',
          );
        }
        final left = (widthDots - modules * moduleWidth) ~/ 2;
        for (final bar in bars.where((bar) => bar.black)) {
          final x = left + (bar.left / module).round() * moduleWidth;
          final width = (bar.width / module).round() * moduleWidth;
          output.add(
            'BAR $x,${barcodeMatch[1]},$width,${barcodeMatch[2]}\r\n'.codeUnits,
          );
        }
        continue;
      }
      final barcodeText = i == barcodeTextLine
          ? barcodeTextPattern.firstMatch(line)
          : null;
      if (barcodeText != null) {
        final value = barcodeText[2]!.replaceAll(r'\"', '"');
        const height = _barcodeTextHeight;
        final bitmap = cache['barcode:$value'] ??= await _textBitmap(
          value,
          widthDots,
          height,
          true,
          barcodeText: true,
        );
        final widthBytes = (widthDots + 7) ~/ 8;
        output.add(
          'BITMAP 0,${barcodeText[1]},$widthBytes,$height,0,'.codeUnits,
        );
        output.add(bitmap);
        output.add(const <int>[13, 10]);
        continue;
      }
      final match = textPattern.firstMatch(line);
      if (match == null ||
          (!request.isPriceLabel && !request.isProductTextOnly)) {
        output.add(<int>[...line.codeUnits, 13, 10]);
        continue;
      }
      final text = match[6]!.replaceAll(r'\"', '"');
      if (text.isEmpty) continue;
      final fontHeight = switch (match[3]!) {
        '2' => 20,
        '3' => 24,
        '4' => 32,
        _ => 48,
      };
      final height = fontHeight * int.parse(match[5]!);
      final centered = priceLines.contains(i);
      final mixedPrice = request.isProductTextOnly && priceLines.contains(i);
      final productName = request.isProductTextOnly && !centered;
      final key = '$height:$centered:$mixedPrice:$productName:$text';
      final bitmap = cache[key] ??= await _textBitmap(
        text,
        widthDots,
        height,
        centered,
        mixedPrice: mixedPrice,
        productName: productName,
      );
      final widthBytes = (widthDots + 7) ~/ 8;
      output.add('BITMAP 0,${match[2]},$widthBytes,$height,0,'.codeUnits);
      output.add(bitmap);
      output.add(const <int>[13, 10]);
    }
    return output.takeBytes();
  }

  Future<Uint8List> _textBitmap(
    String text,
    int width,
    int height,
    bool centered, {
    bool mixedPrice = false,
    bool productName = false,
    bool barcodeText = false,
  }) async {
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textDirection: ui.TextDirection.ltr,
        fontSize: height * (productName ? (height == 48 ? .72 : .94) : .85),
        fontWeight: barcodeText
            ? ui.FontWeight.normal
            : productName
            ? ui.FontWeight.w900
            : ui.FontWeight.bold,
        height: 1,
        maxLines: 1,
      ),
    )..pushStyle(ui.TextStyle(color: const ui.Color(0xff000000)));
    final unit = mixedPrice
        ? RegExp(r'(?:/\s*)?kg$', caseSensitive: false).firstMatch(text)
        : null;
    if (unit == null) {
      builder.addText(text);
    } else {
      builder.addText(text.substring(0, unit.start));
      builder.pushStyle(
        ui.TextStyle(fontSize: height * .55, fontWeight: ui.FontWeight.w500),
      );
      builder.addText(text.substring(unit.start));
      builder.pop();
    }
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: 100000));
    final textWidth = paragraph.maxIntrinsicWidth;
    final available = (width - 48).toDouble();
    final scale = textWidth > available ? available / textWidth : 1.0;
    final left = centered ? (width - textWidth * scale) / 2 : 24.0;
    final byteWidth = (width + 7) ~/ 8;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    canvas.translate(left, 0);
    canvas.scale(scale, 1);
    canvas.drawParagraph(paragraph, ui.Offset.zero);
    final picture = recorder.endRecording();
    final image = await picture.toImage(byteWidth * 8, height);
    picture.dispose();
    paragraph.dispose();
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (rgba == null) {
      throw const FormatException('Could not render label text.');
    }
    final bitmap = Uint8List(byteWidth * height)
      ..fillRange(0, byteWidth * height, 255);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = (y * byteWidth * 8 + x) * 4;
        if (rgba.getUint8(pixel) < 128) {
          bitmap[y * byteWidth + x ~/ 8] &= ~(128 >> (x % 8));
        }
      }
    }
    return bitmap;
  }

  Uint8List encode(PrintRequest request) {
    final commands = StringBuffer();
    for (final label in request.labels) {
      _validate(label);
      _validateCopies(label.copies);
      for (var copy = 0; copy < label.copies; copy++) {
        _writeLine(
          commands,
          'SIZE ${_millimetres(request.labelWidthMm)} mm,${_millimetres(request.labelHeightMm)} mm',
        );
        _writeLine(commands, 'DIRECTION 1');
        _writeLine(commands, 'CLS');

        if (request.isProductTextOnly) {
          _writeProductTextLabel(commands, label, request);
          _writeLine(commands, 'PRINT 1,1');
          continue;
        }

        if (request.isPriceLabel) {
          _writePriceLabel(commands, label, request);
          _writeLine(commands, 'PRINT 1,1');
          continue;
        }

        final secondaryText = request.secondaryFieldIsPrice
            ? TextUtils.formatPrice(label.secondaryText)
            : label.secondaryText;
        final maxDots = ((request.labelWidthMm - 6) * 8).floor();
        final largeLimit = maxDots ~/ 24;
        final mediumLimit = maxDots ~/ 16;
        final smallLimit = maxDots ~/ 12;
        if (largeLimit < 1 || smallLimit < 1) {
          throw const FormatException('Label is too narrow for product text.');
        }
        final name = label.primaryText.trim();
        var font = name.length <= largeLimit
            ? '4'
            : name.length <= mediumLimit
            ? '3'
            : '2';
        var nameLines = font != '2'
            ? <String>[name]
            : _wrapName(name, smallLimit);
        if (nameLines.length > 3) {
          throw const FormatException(
            'Product name is too long to fit on this label.',
          );
        }
        var lineHeight = 22;
        var fontHeight = font == '4' ? 32 : 24;
        var secondaryScale = 1;
        if (label.expiryDate.trim().isEmpty &&
            label.receiveDate.trim().isEmpty) {
          final heightDots = (request.labelHeightMm * 203 / 25.4).floor();
          for (final candidate in <(String, int, int)>[
            ('5', 32, 48),
            ('4', 24, 32),
            ('3', 16, 24),
            ('2', 12, 20),
          ]) {
            final limit = maxDots ~/ candidate.$2;
            if (limit < 1) continue;
            final lines = _wrapName(name, limit);
            final scale = secondaryText.length * 24 <= maxDots ? 2 : 1;
            final bottom =
                12 +
                lines.length * candidate.$3 +
                4 +
                (scale == 2 ? 44 : 24) +
                52 +
                _barcodeTextGap +
                _barcodeTextHeight;
            if (lines.length <= 3 && bottom <= heightDots - 24) {
              font = candidate.$1;
              nameLines = lines;
              lineHeight = candidate.$3;
              fontHeight = candidate.$3;
              secondaryScale = scale;
              break;
            }
          }
        }
        for (var i = 0; i < nameLines.length; i++) {
          _writeLine(
            commands,
            'TEXT 24,${12 + i * lineHeight},"$font",0,1,1,"${_escape(nameLines[i])}"',
          );
        }
        final secondaryY =
            12 + (nameLines.length - 1) * lineHeight + fontHeight + 4;
        final barcodeY = secondaryY + (secondaryScale == 2 ? 44 : 24);
        final dateCount =
            (label.expiryDate.trim().isEmpty ? 0 : 1) +
            (label.receiveDate.trim().isEmpty ? 0 : 1);
        final lastBottom = dateCount == 0
            ? barcodeY + 52 + _barcodeTextGap + _barcodeTextHeight
            : barcodeY + 52 + _barcodeDateOffset + (dateCount - 1) * 20 + 16;
        if (lastBottom > (request.labelHeightMm * 203 / 25.4).floor()) {
          throw const FormatException(
            'Label content is too tall to fit on this label.',
          );
        }
        _writeLine(
          commands,
          'TEXT 24,$secondaryY,"2",0,$secondaryScale,$secondaryScale,"${_escape(secondaryText)}"',
        );
        _writeBarcode(
          commands,
          label,
          labelWidthMm: request.labelWidthMm,
          y: barcodeY,
          textY: barcodeY + 52 + _barcodeTextGap,
        );
        _writeDates(
          commands,
          label,
          y: barcodeY + 52 + _barcodeDateOffset,
          labelWidthMm: request.labelWidthMm,
        );

        _writeLine(commands, 'PRINT 1,1');
      }
    }
    return Uint8List.fromList(commands.toString().codeUnits);
  }

  /// Configures the physical label bounds and asks the printer to measure the
  /// gap on the installed media. This moves the media and is intentionally
  /// separate from normal printing.
  Uint8List mediaCalibration({
    required double widthMm,
    required double heightMm,
  }) => _ascii(
    'SIZE ${_millimetres(widthMm)} mm,${_millimetres(heightMm)} mm\r\n'
    'GAPDETECT\r\n',
  );

  void _validate(PrintLabelData label) {
    for (final value in <String>[
      label.primaryText,
      label.secondaryText,
      label.barcodeValue,
      label.expiryDate,
      label.receiveDate,
    ]) {
      if (value.contains('\r') || value.contains('\n')) {
        throw const FormatException(
          'Label fields cannot contain line breaks for direct TSPL printing.',
        );
      }
    }
  }

  void _writeProductTextLabel(
    StringBuffer commands,
    PrintLabelData label,
    PrintRequest request,
  ) {
    final widthDots = (request.labelWidthMm * 203 / 25.4).round();
    final heightDots = (request.labelHeightMm * 203 / 25.4).round();
    final maxDots = widthDots - 48;
    final price = TextUtils.productPrice(
      label.secondaryText,
      perKg: request.productPricePerKg,
    );
    if (price.length * 12 > maxDots) {
      throw const FormatException('Price is too long to fit on this label.');
    }
    const priceFont = '5';
    const priceHeight = 48;
    const top = 44;
    const gap = 8;
    final priceTop = heightDots - 56 - priceHeight;
    final name = label.primaryText.trim();
    final candidates = <(String, int, int)>[
      ('5', 48, 12),
      ('4', 32, 16),
      ('3', 24, 12),
      ('2', 20, 12),
    ];
    for (final candidate in candidates) {
      final limit = maxDots ~/ candidate.$3;
      if (limit < 1) continue;
      final lines = _wrapName(name, limit);
      if (lines.length > 4 ||
          top + lines.length * candidate.$2 + gap > priceTop) {
        continue;
      }
      for (var i = 0; i < lines.length; i++) {
        const x = 24;
        _writeLine(
          commands,
          'TEXT $x,${top + i * candidate.$2},"${candidate.$1}",0,1,1,"${_escape(lines[i])}"',
        );
      }
      final priceX = _centerTextX(request.labelWidthMm, price, 32);
      final adjustedPriceTop = name.length <= 10 && lines.length == 1
          ? (priceTop - (2.5 * 203 / 25.4).round()).clamp(
              top + candidate.$2 + gap,
              priceTop,
            )
          : priceTop;
      _writeLine(
        commands,
        'TEXT $priceX,$adjustedPriceTop,"$priceFont",0,1,1,"${_escape(price)}"',
      );
      return;
    }
    throw const FormatException(
      'Product name is too long to fit on this label.',
    );
  }

  void _writePriceLabel(
    StringBuffer commands,
    PrintLabelData label,
    PrintRequest request,
  ) {
    final labelWidthMm = request.labelWidthMm;
    final maxDots = ((labelWidthMm - 6) * 8).floor();
    final limit = maxDots ~/ 12;
    if (limit < 1) {
      throw const FormatException('Label is too narrow for product text.');
    }
    var nameLines = _wrapName(label.primaryText.trim(), limit);
    if (nameLines.length > 3) {
      throw const FormatException(
        'Product name is too long to fit on this label.',
      );
    }
    var price = request.secondaryFieldIsPrice
        ? TextUtils.formatPrice(label.secondaryText)
        : label.secondaryText.trim();
    if (request.secondaryFieldIsPrice && price.isNotEmpty) {
      final prefix = RegExp(r'^RM(?=\s|[0-9.,+\-]|$)\s*', caseSensitive: false);
      final amount = price.replaceFirst(prefix, '').trim();
      price = amount.isEmpty ? 'RM' : 'RM $amount';
    }
    if (price.length > limit) {
      throw const FormatException('Price is too long to fit on this label.');
    }
    final dateCount =
        (label.expiryDate.trim().isEmpty ? 0 : 1) +
        (label.receiveDate.trim().isEmpty ? 0 : 1);
    final priceFont = dateCount == 0 && price.length * 32 <= maxDots
        ? '3'
        : '2';
    final priceWidth = priceFont == '3' ? 16 : 12;
    final priceScale = price.length * priceWidth * 2 <= maxDots ? 2 : 1;
    final priceHeight = (priceFont == '3' ? 24 : 20) * priceScale;
    final barcodeHeight = dateCount == 2
        ? 40
        : dateCount == 1
        ? 48
        : 52;
    final nameTop = dateCount == 0 ? 12 : 8;
    var nameFont = '2';
    var lineHeight = 22;
    var nameHeight = 20;
    if (dateCount == 0) {
      final heightDots = (request.labelHeightMm * 203 / 25.4).floor();
      for (final candidate in <(String, int, int)>[
        // Allow a single rasterized line to use the full available width.
        ('4', label.primaryText.trim().length <= limit ? 12 : 24, 32),
        ('3', 16, 24),
        ('2', 12, 20),
      ]) {
        final candidateLimit = maxDots ~/ candidate.$2;
        if (candidateLimit < 1) continue;
        final lines = _wrapName(label.primaryText.trim(), candidateLimit);
        final bottom =
            12 +
            lines.length * candidate.$3 +
            4 +
            priceHeight +
            4 +
            barcodeHeight +
            _barcodeTextGap +
            _barcodeTextHeight;
        if (lines.length <= 3 && bottom <= heightDots - 16) {
          nameLines = lines;
          nameFont = candidate.$1;
          lineHeight = candidate.$3;
          nameHeight = candidate.$3;
          break;
        }
      }
    } else {
      final heightDots = (request.labelHeightMm * 203 / 25.4).floor();
      var fits = false;
      for (final candidate in <(String, int, int)>[
        ('4', 20, 32),
        ('3', 14, 24),
        ('2', 12, 20),
      ]) {
        final candidateLimit = maxDots ~/ candidate.$2;
        if (candidateLimit < 1) continue;
        final lines = _wrapName(label.primaryText.trim(), candidateLimit);
        final bottom =
            nameTop +
            lines.length * candidate.$3 +
            4 +
            priceHeight +
            4 +
            barcodeHeight +
            _barcodeDateOffset +
            (dateCount - 1) * 22 +
            20;
        if (lines.length <= 3 && bottom <= heightDots - 4) {
          nameLines = lines;
          nameFont = candidate.$1;
          lineHeight = candidate.$3;
          nameHeight = candidate.$3;
          fits = true;
          break;
        }
      }
      if (!fits) {
        throw const FormatException(
          'Product name and dates cannot fit on this label.',
        );
      }
    }
    for (var i = 0; i < nameLines.length; i++) {
      _writeLine(
        commands,
        'TEXT 24,${nameTop + i * lineHeight},"$nameFont",0,1,1,"${_escape(nameLines[i])}"',
      );
    }
    final priceY =
        nameTop + (nameLines.length - 1) * lineHeight + nameHeight + 4;
    _writeLine(
      commands,
      'TEXT ${_centerTextX(labelWidthMm, price, priceWidth * priceScale)},$priceY,"$priceFont",0,$priceScale,$priceScale,"${_escape(price)}"',
    );
    final barcodeY = priceY + priceHeight + 4;
    final lastBottom = dateCount == 0
        ? barcodeY + barcodeHeight + _barcodeTextGap + _barcodeTextHeight
        : barcodeY +
              barcodeHeight +
              _barcodeDateOffset +
              (dateCount - 1) * 22 +
              20;
    if (lastBottom > (request.labelHeightMm * 203 / 25.4).floor()) {
      throw const FormatException(
        'Label content is too tall to fit on this label.',
      );
    }
    _writeBarcode(
      commands,
      label,
      labelWidthMm: labelWidthMm,
      y: barcodeY,
      height: barcodeHeight,
      textY: barcodeY + barcodeHeight + _barcodeTextGap,
    );
    _writeDates(
      commands,
      label,
      y: barcodeY + barcodeHeight + _barcodeDateOffset,
      lineSpacing: 22,
    );
  }

  List<String> _wrapName(String name, int limit) =>
      TextUtils.wrapLines(name, limit);

  void _writeBarcode(
    StringBuffer commands,
    PrintLabelData label, {
    required double labelWidthMm,
    required int y,
    required int textY,
    int height = 52,
  }) {
    if (isMissingBarcode(label.barcodeValue)) {
      _writeLine(
        commands,
        'TEXT ${_centerTextX(labelWidthMm, '-', 12)},$textY,"1",0,1,1,"-"',
      );
      return;
    }
    if (label.barcodeValue.codeUnits.any((code) => code < 32 || code > 126)) {
      throw const FormatException(
        'Barcode must contain printable ASCII characters.',
      );
    }
    try {
      Barcode.code128().verify(label.barcodeValue);
    } on BarcodeException catch (error) {
      throw FormatException(error.message);
    }
    final widthDots = (labelWidthMm * 203 / 25.4).round();
    final value = label.barcodeValue;
    final numeric = RegExp(r'^\d+$').hasMatch(value);
    final dataCodes = numeric
        ? (value.length + 1) ~/ 2 + (value.length.isOdd ? 1 : 0)
        : value.length;
    final modules = (dataCodes + 2) * 11 + 13 + 20;
    final moduleWidth = modules * 2 <= widthDots ? 2 : 1;
    if (modules > widthDots) {
      throw const FormatException('Barcode is too long to fit on this label.');
    }
    // shortcut: automatic Code 128 compression can shift the barcode left,
    // use verified printer-specific measurements when the model is known.
    final barcodeX = ((widthDots - (modules - 20) * moduleWidth) / 2).round();
    _writeLine(
      commands,
      'BARCODE $barcodeX,$y,"128",$height,0,0,$moduleWidth,$moduleWidth,"${_escape(label.barcodeValue)}"',
    );
    _writeLine(
      commands,
      'TEXT ${_centerTextX(labelWidthMm, label.barcodeValue, 12)},$textY,"1",0,1,1,"${_escape(label.barcodeValue)}"',
    );
  }

  void _writeDates(
    StringBuffer commands,
    PrintLabelData label, {
    required int y,
    double? labelWidthMm,
    int? lineSpacing,
  }) {
    final expiryText = _dateText('EXP', label.expiryDate);
    final receiveText = _dateText('RCV', label.receiveDate);
    if (expiryText == null && receiveText == null) {
      return;
    }

    final receiveDateOffsetDots =
        lineSpacing ?? (labelWidthMm == null ? 16 : 20);
    if (expiryText != null) {
      _writeLine(
        commands,
        'TEXT ${labelWidthMm == null ? 24 : _centerTextX(labelWidthMm, expiryText, 12)},$y,"1",0,1,1,"${_escape(expiryText)}"',
      );
    }
    if (receiveText != null) {
      _writeLine(
        commands,
        'TEXT ${labelWidthMm == null ? 24 : _centerTextX(labelWidthMm, receiveText, 12)},${expiryText == null ? y : y + receiveDateOffsetDots},"1",0,1,1,"${_escape(receiveText)}"',
      );
    }
  }

  String? _dateText(String label, String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : '$label:$trimmed';
  }

  int _centerTextX(double labelWidthMm, String text, int characterWidth) =>
      (((labelWidthMm * 203 / 25.4) - text.length * characterWidth) / 2)
          .round()
          .clamp(0, 0x7fffffff);

  void _validateCopies(int copies) {
    if (copies < 1) {
      throw const FormatException('At least one label copy is required.');
    }
  }

  String _escape(String value) => value.replaceAll('"', r'\"');

  void _writeLine(StringBuffer buffer, String value) =>
      buffer.write('$value\r\n');

  Uint8List _ascii(String value) => Uint8List.fromList(value.codeUnits);

  String _millimetres(double value) =>
      value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);
}

class TsplPrintingException implements Exception {
  const TsplPrintingException(this.message);

  final String message;

  @override
  String toString() => message;
}

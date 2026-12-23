import 'label_layout.dart';

/// Dimensions of the installed media, in the printer's feed orientation.
enum LabelPaperSize {
  product40x30(40, 30),
  wide58x40(58, 40),
  compact30x40(30, 40);

  const LabelPaperSize(this.widthMm, this.heightMm);

  final double widthMm;
  final double heightMm;

  bool supports(LabelLayout layout) =>
      layout.widthMm == widthMm && layout.heightMm == heightMm;

  String get label =>
      '${widthMm.toStringAsFixed(0)} × ${heightMm.toStringAsFixed(0)} mm';
}

/// Physical dimensions for the fixed product-label layout.
///
/// Measurements remain in millimetres until a screen or print renderer draws
/// the layout.
class LabelLayout {
  const LabelLayout({
    required this.id,
    required this.name,
    required this.widthMm,
    required this.heightMm,
    required this.horizontalPaddingMm,
    required this.verticalPaddingMm,
    required this.barcodeWidthMm,
    required this.barcodeHeightMm,
    this.isPriceLabel = false,
  });

  final String id;
  final String name;
  final double widthMm;
  final double heightMm;
  final double horizontalPaddingMm;
  final double verticalPaddingMm;
  final double barcodeWidthMm;
  final double barcodeHeightMm;
  final bool isPriceLabel;

  bool get isProductTextOnly =>
      id == 'product-label-40x30' || id == 'product-label-no-kg-40x30';

  bool get productPricePerKg => id != 'product-label-no-kg-40x30';

  double get aspectRatio => widthMm / heightMm;
}

const productLabelLayout = LabelLayout(
  id: 'product-label-40x30',
  name: 'Product label',
  widthMm: 40,
  heightMm: 30,
  horizontalPaddingMm: 3,
  verticalPaddingMm: 3,
  barcodeWidthMm: 34,
  barcodeHeightMm: 6.5,
);

const productLabelWithoutKgLayout = LabelLayout(
  id: 'product-label-no-kg-40x30',
  name: 'Product label without kg',
  widthMm: 40,
  heightMm: 30,
  horizontalPaddingMm: 3,
  verticalPaddingMm: 3,
  barcodeWidthMm: 34,
  barcodeHeightMm: 6.5,
);

const wideProductLabelLayout = LabelLayout(
  id: 'product-label-58x40',
  name: 'Wide product label',
  widthMm: 58,
  heightMm: 40,
  horizontalPaddingMm: 3,
  verticalPaddingMm: 3,
  barcodeWidthMm: 52,
  barcodeHeightMm: 6.5,
);

const compactProductLabelLayout = LabelLayout(
  id: 'product-label-30x40',
  name: 'Compact product label',
  widthMm: 30,
  heightMm: 40,
  horizontalPaddingMm: 3,
  verticalPaddingMm: 3,
  barcodeWidthMm: 24,
  barcodeHeightMm: 6.5,
);

const priceLabelLayout = LabelLayout(
  id: 'price-label-40x30',
  name: 'Price label',
  widthMm: 40,
  heightMm: 30,
  horizontalPaddingMm: 3,
  verticalPaddingMm: 3,
  barcodeWidthMm: 34,
  barcodeHeightMm: 6.5,
  isPriceLabel: true,
);

const productLabelLayouts = <LabelLayout>[
  productLabelLayout,
  productLabelWithoutKgLayout,
  wideProductLabelLayout,
  compactProductLabelLayout,
  priceLabelLayout,
];

LabelLayout productLabelLayoutForId(String? id) {
  return productLabelLayouts.firstWhere(
    (LabelLayout layout) => layout.id == id,
    orElse: () => productLabelLayout,
  );
}

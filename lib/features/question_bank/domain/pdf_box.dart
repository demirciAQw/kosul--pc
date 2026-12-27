/// Sorunun PDF sayfasındaki yeri (saf Dart).
library;

/// Sayfa üzerinde dikdörtgen (PDF birimi, sol-üst başlangıç, y aşağı).
class PdfBox {
  const PdfBox(this.left, this.top, this.right, this.bottom);
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;

  /// İki köşeden, sırası fark etmeden (kalemle çizilen kutu için).
  factory PdfBox.fromCorners(double x1, double y1, double x2, double y2) => PdfBox(
        x1 < x2 ? x1 : x2,
        y1 < y2 ? y1 : y2,
        x1 < x2 ? x2 : x1,
        y1 < y2 ? y2 : y1,
      );

  bool overlaps(PdfBox o) => left < o.right && o.left < right && top < o.bottom && o.top < bottom;

  /// Kutunun [o] ile kesişen alanının kendi alanına oranı (0..1).
  double coverageBy(PdfBox o) {
    final w = (right < o.right ? right : o.right) - (left > o.left ? left : o.left);
    final h = (bottom < o.bottom ? bottom : o.bottom) - (top > o.top ? top : o.top);
    final area = width * height;
    if (w <= 0 || h <= 0 || area <= 0) return 0;
    return (w * h) / area;
  }

  @override
  bool operator ==(Object other) =>
      other is PdfBox && other.left == left && other.top == top && other.right == right && other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'PdfBox($left, $top, $right, $bottom)';
}

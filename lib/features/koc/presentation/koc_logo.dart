import 'package:flutter/material.dart';

/// Koçun logosu: antrenör düdüğü. Gövdesinde Koçum'un onay işareti, üstünde Koçum'un renkleriyle
/// çıkan ses. Zemini yoktur, açıkta ve koyuda aynı görünür. Resim dosyası yok; vektörle çizilir
/// (APK'ya bayt eklemez, her boyutta keskin).
class KocLogo extends StatelessWidget {
  const KocLogo({super.key, this.boyut = 32});
  final double boyut;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Koç',
        child: CustomPaint(size: Size.square(boyut), painter: const _KocLogoRessami()),
      );
}

class _KocLogoRessami extends CustomPainter {
  const _KocLogoRessami();

  static const _mavi = Color(0xFF1A73E8);
  static const _kirmizi = Color(0xFFD93025);
  static const _sari = Color(0xFFF9AB00);
  static const _yesil = Color(0xFF1E8E3E);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    Paint kalem(Color c, double kalinlik) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = kalinlik
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Düdük: yuvarlak gövde (merkez 45,75; yarıçap 39) ve sağa uzanan ağızlık.
    final duduk = Path()
      ..moveTo(45, 36)
      ..lineTo(108, 36)
      ..arcToPoint(const Offset(116, 44), radius: const Radius.circular(8))
      ..lineTo(116, 57)
      ..arcToPoint(const Offset(108, 65), radius: const Radius.circular(8))
      ..lineTo(82.7, 65)
      ..arcToPoint(const Offset(45, 36), radius: const Radius.circular(39), largeArc: true)
      ..close();
    canvas.drawPath(duduk, Paint()..color = _mavi);
    final onay = Path()
      ..moveTo(28, 76)
      ..lineTo(41, 89)
      ..lineTo(64, 61);
    canvas
      ..drawPath(onay, kalem(Colors.white, 11))
      ..drawLine(const Offset(14, 28), const Offset(8, 18), kalem(_kirmizi, 9.5))
      ..drawLine(const Offset(36, 22), const Offset(34, 10), kalem(_sari, 9.5))
      ..drawLine(const Offset(59, 22), const Offset(64, 10), kalem(_yesil, 9.5));
  }

  @override
  bool shouldRepaint(_KocLogoRessami oldDelegate) => false;
}

/// Koçum'un kendi logosunun (renkli halka ve onay işareti) çizgiyle çizilmiş hali. Koç
/// ekranının sol üstünde durur; resim dosyası yok, her boyutta keskin.
class KocumCizgiLogo extends StatelessWidget {
  const KocumCizgiLogo({super.key, this.boyut = 32});
  final double boyut;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(boyut), painter: const _KocumCizgiRessami());
}

class _KocumCizgiRessami extends CustomPainter {
  const _KocumCizgiRessami();

  static const _kirmizi = Color(0xFFD93025);
  static const _sari = Color(0xFFF9AB00);
  static const _yesil = Color(0xFF1E8E3E);
  static const _mavi = Color(0xFF1A73E8);

  static double _rad(double derece) => derece * 3.141592653589793 / 180;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    Paint kalem(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final halka = Rect.fromCircle(center: const Offset(58, 64), radius: 38);
    // Açılar sağdan, saat yönünde; renkler arasında küçük boşluk kalır.
    for (final (renk, bas, bit) in const [
      (_mavi, -18.0, 40.0),
      (_yesil, 52.0, 122.0),
      (_sari, 134.0, 196.0),
      (_kirmizi, 208.0, 292.0),
    ]) {
      canvas.drawArc(halka, _rad(bas), _rad(bit - bas), false, kalem(renk));
    }
    final onay = Path()
      ..moveTo(40, 62)
      ..lineTo(55, 77)
      ..lineTo(92, 26);
    canvas.drawPath(onay, kalem(_mavi)..strokeWidth = 9);
  }

  @override
  bool shouldRepaint(_KocumCizgiRessami oldDelegate) => false;
}

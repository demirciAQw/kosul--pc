import 'package:flutter/material.dart';

/// Koçun logosu ("konuşan yüz"): mavi kare içinde gülümseyen konuşma balonu.
/// Resim dosyası yok; vektörle çizilir (APK'ya bayt eklemez, her boyutta keskin).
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
  static const _koyu = Color(0xFF202124);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 120;
    canvas.scale(s);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 120, 120), const Radius.circular(28)), Paint()..color = _mavi);
    // Balon: köşeleri 12 yarıçaplı dikdörtgen ve sol altta kuyruk.
    final balon = Path()
      ..moveTo(28, 34)
      ..lineTo(92, 34)
      ..arcToPoint(const Offset(104, 46), radius: const Radius.circular(12))
      ..lineTo(104, 72)
      ..arcToPoint(const Offset(92, 84), radius: const Radius.circular(12))
      ..lineTo(58, 84)
      ..lineTo(42, 96)
      ..lineTo(42, 84)
      ..lineTo(28, 84)
      ..arcToPoint(const Offset(16, 72), radius: const Radius.circular(12))
      ..lineTo(16, 46)
      ..arcToPoint(const Offset(28, 34), radius: const Radius.circular(12))
      ..close();
    canvas.drawPath(balon, Paint()..color = Colors.white);
    final goz = Paint()..color = _koyu;
    canvas
      ..drawCircle(const Offset(47, 54), 5, goz)
      ..drawCircle(const Offset(73, 54), 5, goz);
    final agiz = Path()
      ..moveTo(46, 66)
      ..quadraticBezierTo(60, 77, 74, 66);
    canvas.drawPath(
      agiz,
      Paint()
        ..color = _koyu
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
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

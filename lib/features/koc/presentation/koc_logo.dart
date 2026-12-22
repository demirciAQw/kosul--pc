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

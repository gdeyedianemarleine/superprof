import 'package:flutter/material.dart';
import '../../ui.dart';

/// Original vector artwork, drawn locally even when the network is unavailable.
class Neighbourhood extends StatelessWidget {
  const Neighbourhood({super.key});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AspectRatio(
      aspectRatio: 480 / 176,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          curve: Curves.easeOutCubic,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 900),
          builder: (_, t, _) => CustomPaint(painter: _Village(t)),
        ),
      ),
    ),
  );
}

class _Village extends CustomPainter {
  final double progress;
  const _Village(this.progress);
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 480, size.height / 176);
    const jade = Color(0xff179980),
        leaf = Color(0xff73d4ac),
        pale = Color(0xffafe6ce),
        yellow = Color(0xffffbf52),
        coral = Color(0xffe76639),
        cream = Color(0xfffff8e7);
    void shape(Path path, Color color) =>
        c.drawPath(path, Paint()..color = color);
    void rect(
      double x,
      double y,
      double w,
      double h,
      Color color, [
      double r = 0,
    ]) => c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      Paint()..color = color,
    );
    void circle(double x, double y, double r, Color color) =>
        c.drawCircle(Offset(x, y), r, Paint()..color = color);
    void palm(double x, double y, double s) {
      c.save();
      c.translate(x, y);
      c.scale(s);
      shape(
        Path()
          ..moveTo(-6, 0)
          ..quadraticBezierTo(6, -39, 0, -90)
          ..lineTo(3, -90)
          ..quadraticBezierTo(11, -45, 6, 0),
        ink,
      );
      c.translate(1, -88);
      for (final a in [-1.4, -.65, .3, 1.1, 1.95, 2.8, 3.65]) {
        c.save();
        c.rotate(a);
        shape(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(29, -24, 51, 10)
            ..quadraticBezierTo(26, 0, 0, 0),
          a > 1 ? green : jade,
        );
        c.restore();
      }
      c.restore();
    }

    c.save();
    c.clipRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 480, 176),
        const Radius.circular(22),
      ),
    );
    rect(0, 0, 480, 176, mint);
    circle(368, 77 + 18 * (1 - progress), 56, yellow);
    for (final dx in [54.0, 267.0]) {
      final y = dx == 54 ? 37.0 : 53.0;
      rect(dx, y, 63, 10, Colors.white, 8);
      circle(dx + 27, y - 2, 12, Colors.white);
      circle(dx + 40, y, 8, Colors.white);
    }
    shape(
      Path()
        ..moveTo(0, 105)
        ..quadraticBezierTo(90, 60, 202, 112)
        ..quadraticBezierTo(342, 61, 480, 96)
        ..lineTo(480, 176)
        ..lineTo(0, 176),
      pale,
    );
    for (final x in [0.0, 35.0, 64.0, 286.0, 309.0, 340.0, 358.0, 452.0]) {
      final h = 25 + (x % 17);
      rect(x, 135 - h, 29, h, leaf, 3);
      rect(x + 6, 141 - h, 5, 8, pale);
      rect(x + 16, 141 - h, 5, 8, pale);
    }
    palm(414, 160, 1.24);
    palm(81, 158, .84);
    shape(
      Path()
        ..moveTo(0, 142)
        ..quadraticBezierTo(155, 111, 289, 138)
        ..quadraticBezierTo(420, 98, 480, 129)
        ..lineTo(480, 176)
        ..lineTo(0, 176),
      jade,
    );
    rect(138, 94, 136, 60, cream);
    rect(228, 94, 46, 60, Color(0xffffd498));
    shape(
      Path()
        ..moveTo(127, 99)
        ..lineTo(157, 66)
        ..lineTo(253, 66)
        ..lineTo(285, 99),
      coral,
    );
    shape(
      Path()
        ..moveTo(128, 99)
        ..lineTo(159, 66)
        ..lineTo(190, 99),
      cream,
    );
    circle(159, 88, 6, green);
    rect(154, 113, 21, 41, green, 3);
    circle(170, 134, 1.7, yellow);
    for (final x in [192.0, 241.0]) {
      rect(x, 112, 21, 21, ink, 2);
      rect(x + 9, 112, 3, 21, cream);
      rect(x, 121, 21, 3, cream);
    }
    shape(
      Path()
        ..moveTo(149, 154)
        ..lineTo(177, 154)
        ..quadraticBezierTo(207, 168, 279, 176)
        ..lineTo(195, 176),
      warm,
    );
    for (final x in [
      4.0,
      35.0,
      75.0,
      105.0,
      285.0,
      309.0,
      383.0,
      425.0,
      461.0,
    ]) {
      circle(x, 172, 22 + x % 19, green);
    }
    c.translate(197, 4 + 16 * (1 - progress));
    shape(
      Path()
        ..moveTo(-23, 21)
        ..cubicTo(-23, -8, 23, -8, 23, 21)
        ..quadraticBezierTo(23, 33, 0, 54)
        ..quadraticBezierTo(-23, 33, -23, 21),
      green,
    );
    shape(
      Path()
        ..moveTo(-13, 17)
        ..lineTo(0, 11)
        ..lineTo(13, 17)
        ..lineTo(0, 23),
      Colors.white,
    );
    shape(
      Path()
        ..moveTo(-8, 22)
        ..lineTo(0, 26)
        ..lineTo(8, 22)
        ..lineTo(8, 28)
        ..lineTo(0, 32)
        ..lineTo(-8, 28),
      mint,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_Village oldDelegate) => oldDelegate.progress != progress;
}

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../ui.dart';
import '../../network.dart';

class DistrictMap extends StatefulWidget {
  const DistrictMap({
    super.key,
    required this.zones,
    required this.area,
    required this.selected,
    required this.onSelect,
  });
  final List<Data> zones;
  final String? selected;
  final String area;
  final ValueChanged<String?> onSelect;
  @override
  State<DistrictMap> createState() => _DistrictMapState();
}

class _DistrictMapState extends State<DistrictMap> {
  final transform = TransformationController();
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  void zoom(double scale, Size s) {
    final k = transform.value.getMaxScaleOnAxis();
    final z = (k * scale).clamp(1.0, 3.0);
    transform.value = Matrix4.identity()
      ..translateByDouble(s.width * (1 - z) / 2, s.height * (1 - z) / 2, 0, 1)
      ..scaleByDouble(z, z, 1, 1);
  }

  Widget _zoneButton(Data zone) {
    final selected = widget.selected == zone['id'];
    final color = selected ? Colors.white : ink;
    final count = zone['count'];
    void choose() => widget.onSelect(selected ? null : zone['id']);
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      onTap: choose,
      label: "${zone['label']}, $count fiche${count == 1 ? '' : 's'}",
      hint: selected ? 'Retirer la sélection' : 'Mettre les fiches en évidence',
      child: Material(
        elevation: 4,
        shadowColor: Colors.black38,
        color: selected ? green : Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: choose,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: mint,
                  ),
                  child: bold('$count', 16, green),
                ),
                gap,
                Flexible(child: bold(zone['label'], 15, color)),
                gap,
                Icon(
                  selected ? Icons.check_circle : Icons.layers_outlined,
                  color: selected ? Colors.white : green,
                  size: 19,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: LayoutBuilder(
      builder: (context, c) {
        final s = c.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              transformationController: transform,
              maxScale: 3,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: Streets(widget.area),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            if (widget.zones.isNotEmpty)
              Positioned(
                top: 12,
                left: 12,
                right: 76,
                bottom: 78,
                child: Align(
                  alignment: const Alignment(-.35, -.15),
                  child: SingleChildScrollView(
                    primary: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final zone in widget.zones)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 5,
                              horizontal: 4,
                            ),
                            child: _zoneButton(zone),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 15,
              right: 15,
              child: panel(
                Column(
                  children: [
                    IconButton(
                      tooltip: 'Agrandir',
                      onPressed: () => zoom(1.3, s),
                      icon: const Icon(Icons.add),
                    ),
                    const SizedBox(width: 32, child: Divider(height: 1)),
                    IconButton(
                      tooltip: 'Réduire',
                      onPressed: () => zoom(.75, s),
                      icon: const Icon(Icons.remove),
                    ),
                  ],
                ),
                padding: 0,
                radius: 14,
              ),
            ),
            Positioned(
              bottom: 14,
              left: 14,
              right: 14,
              child: Row(
                children: [
                  Flexible(
                    child: panel(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.shield_outlined,
                            size: 17,
                            color: green,
                          ),
                          gap,
                          Flexible(
                            child: txt(
                              'Schéma indicatif · Positions masquées',
                              12,
                              ink,
                            ),
                          ),
                        ],
                      ),
                      padding: 10,
                      radius: 12,
                    ),
                  ),
                  gap,
                  IconButton.filled(
                    tooltip: 'Recentrer le schéma',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: ink,
                    ),
                    onPressed: () => transform.value = Matrix4.identity(),
                    icon: const Icon(Icons.my_location),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class Streets extends CustomPainter {
  Streets(this.area);
  final String area;
  @override
  bool shouldRepaint(Streets oldDelegate) => area != oldDelegate.area;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 760, size.height / 570);
    canvas.drawColor(const Color(0xffeeede6), BlendMode.src);
    final rng = math.Random(26);
    void grid(double x, double y, double w, double h, double tilt) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(x, y, w, h));
      canvas.translate(x + w / 2, y + h / 2);
      canvas.rotate(tilt);
      final paint = Paint()..color = Colors.white;
      for (double a = -w; a < w; a += 19 + rng.nextInt(17)) {
        paint.strokeWidth = 2 + rng.nextDouble() * 2;
        canvas.drawLine(Offset(a, -h), Offset(a, h), paint);
      }
      for (double b = -h; b < h; b += 36 + rng.nextInt(34)) {
        paint.strokeWidth = 3 + rng.nextDouble() * 2;
        canvas.drawLine(Offset(-w, b), Offset(w, b), paint);
      }
      canvas.restore();
    }

    grid(0, 0, 325, 323, -.32);
    grid(325, 0, 435, 208, .22);
    grid(325, 208, 435, 362, -.48);
    grid(0, 323, 325, 247, .31);
    void patch(List<Offset> points, int color) {
      canvas.drawPath(
        Path()..addPolygon(points, true),
        Paint()..color = Color(color),
      );
    }

    patch(const [
      Offset(0, 0),
      Offset(172, 0),
      Offset(135, 56),
      Offset(61, 93),
      Offset(0, 85),
    ], 0xffbcdcb5);
    patch(const [
      Offset(406, 0),
      Offset(572, 0),
      Offset(542, 101),
      Offset(468, 84),
      Offset(439, 130),
      Offset(382, 88),
    ], 0xffc7e2bc);
    patch(const [
      Offset(533, 234),
      Offset(625, 186),
      Offset(665, 264),
      Offset(597, 265),
      Offset(567, 293),
    ], 0xffbddfb7);
    patch(const [
      Offset(114, 249),
      Offset(178, 226),
      Offset(209, 285),
      Offset(129, 316),
    ], 0xffc8e4bf);
    patch(const [
      Offset(660, 570),
      Offset(599, 518),
      Offset(733, 441),
      Offset(760, 468),
      Offset(760, 570),
    ], 0xffbedeb6);
    final water = Path()
      ..moveTo(0, 302)
      ..cubicTo(31, 321, 32, 362, 69, 348)
      ..cubicTo(96, 334, 66, 302, 113, 318)
      ..cubicTo(134, 325, 108, 378, 159, 404)
      ..cubicTo(217, 443, 229, 371, 281, 402)
      ..cubicTo(302, 440, 242, 435, 307, 485)
      ..cubicTo(354, 533, 392, 495, 431, 546)
      ..lineTo(475, 570)
      ..lineTo(0, 570)
      ..close();
    canvas.drawPath(water, Paint()..color = const Color(0xffaddde8));
    void road(Path path, [double w = 9, bool main = false]) {
      for (final (width, color) in [
        (w + 3, 0xffdfddce),
        (w, 0xffffffff),
        if (main) (w - 4, 0xffffd38b),
      ]) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = Color(color)
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    road(
      Path()
        ..moveTo(0, 96)
        ..lineTo(209, 27)
        ..lineTo(255, 0),
    );
    road(
      Path()
        ..moveTo(75, 0)
        ..lineTo(184, 305)
        ..quadraticBezierTo(210, 348, 279, 321)
        ..lineTo(561, 180)
        ..lineTo(760, 155),
    );
    road(
      Path()
        ..moveTo(20, 330)
        ..lineTo(260, 244)
        ..lineTo(380, 186)
        ..lineTo(451, 0),
    );
    road(
      Path()
        ..moveTo(201, 0)
        ..lineTo(306, 292)
        ..lineTo(350, 410)
        ..lineTo(505, 570),
    );
    road(
      Path()
        ..moveTo(250, 108)
        ..lineTo(760, 212),
    );
    road(
      Path()
        ..moveTo(579, 0)
        ..lineTo(542, 159)
        ..lineTo(662, 363)
        ..lineTo(760, 476),
    );
    road(
      Path()
        ..moveTo(274, 396)
        ..quadraticBezierTo(506, 307, 760, 193),
    );
    road(
      Path()
        ..moveTo(321, 492)
        ..quadraticBezierTo(478, 408, 760, 305),
    );
    road(
      Path()
        ..moveTo(402, 565)
        ..lineTo(760, 387),
    );
    road(
      Path()
        ..moveTo(715, 0)
        ..lineTo(647, 170)
        ..lineTo(760, 351),
    );
    road(
      Path()
        ..moveTo(-10, 229)
        ..cubicTo(80, 216, 246, 114, 328, 156)
        ..cubicTo(480, 223, 532, 127, 770, 78),
      13,
      true,
    );
    road(
      Path()
        ..moveTo(331, -10)
        ..cubicTo(325, 99, 305, 135, 366, 213)
        ..cubicTo(462, 356, 363, 356, 571, 580),
      14,
      true,
    );
    road(
      Path()
        ..moveTo(-5, 472)
        ..cubicTo(203, 413, 309, 375, 474, 299)
        ..lineTo(770, 168),
      12,
      true,
    );
    void label(
      String str,
      double x,
      double y,
      double size, {
      double angle = 0,
      Color color = const Color(0xff65766f),
    }) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      final tp = TextPainter(
        text: TextSpan(
          text: str,
          style: TextStyle(
            fontFamily: 'Manrope',
            fontWeight: FontWeight.w800,
            fontSize: size,
            color: color,
            letterSpacing: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    label(area == 'Cocody' ? 'COCODY' : 'ANGRÉ', 355, 224, 22);
    label('II PLATEAUX', 200, 65, 15);
    label('RIVIERA', 616, 236, 16);
    label('DANGA', 92, 259, 14);
    label('BLOKOSSO', 308, 455, 14);
    label('M’POUTO', 653, 485, 14);
    label(
      'Lagune Ébrié',
      136,
      505,
      19,
      angle: -.16,
      color: const Color(0xff438dad),
    );
    label('Boulevard Latrille', 357, 83, 12, angle: 1.35);
    label('Boulevard de France', 572, 232, 12, angle: -.41);
    label('Av. Jean Mermoz', 235, 258, 11, angle: -.32);
    canvas.restore();
  }
}

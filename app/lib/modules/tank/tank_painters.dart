import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../channel/channel_painters.dart' show waterColor;
import 'tank_core.dart';

/// Şeklin önden görünüş çizgisi (model koordinatı, y yukarı), genişlik ve yükseklik.
/// Yatay silindir uç görünüşüyle (daire) çizilir; seviye–hacim ilişkisi bu görünüşte okunur.
({double w, double h, bool circle, List<Offset> poly}) tankOutline(TankGeometry g) {
  switch (g.shape) {
    case TankShape.rectangular:
      return (w: g.length, h: g.height, circle: false, poly: _box(g.length, g.height));
    case TankShape.verticalCylinder:
      return (w: g.diameter, h: g.height, circle: false, poly: _box(g.diameter, g.height));
    case TankShape.horizontalCylinder:
    case TankShape.sphere:
      return (w: g.diameter, h: g.diameter, circle: true, poly: const []);
    case TankShape.frustum:
    case TankShape.cone:
      final d2 = g.shape == TankShape.cone ? 0.0 : g.bottomDiameter;
      return (w: g.diameter, h: g.height, circle: false, poly: _trap(g.diameter, d2, g.height));
    case TankShape.hopper:
    case TankShape.pyramid:
      final l2 = g.shape == TankShape.pyramid ? 0.0 : g.bottomLength;
      return (w: g.length, h: g.height, circle: false, poly: _trap(g.length, l2, g.height));
  }
}

List<Offset> _box(double w, double h) => [Offset.zero, Offset(w, 0), Offset(w, h), Offset(0, h)];
List<Offset> _trap(double top, double bottom, double h) => [
      Offset((top - bottom) / 2, 0),
      Offset((top + bottom) / 2, 0),
      Offset(top, h),
      Offset(0, h),
    ];

/// Ölçekli tank görünüşü: gövde, sıvı, seviye çizgisi, yükseklik ölçüsü, çıkış.
class TankViewPainter extends CustomPainter {
  TankViewPainter({
    required this.geometry,
    required this.level,
    required this.cs,
    this.roof = true,
    this.levelLabel = '',
    this.heightLabel = '',
    this.widthLabel = '',
    this.endLevel,
    this.showOutlet = false,
  });

  final TankGeometry geometry;
  final double level;
  final ColorScheme cs;
  final bool roof, showOutlet;
  final String levelLabel, heightLabel, widthLabel;
  final double? endLevel;

  @override
  void paint(Canvas canvas, Size size) {
    if (!geometry.isValid) return;
    final o = tankOutline(geometry);
    const padL = 64.0, padR = 64.0, padT = 12.0, padB = 34.0;
    final sc = math.min((size.width - padL - padR) / o.w, (size.height - padT - padB) / o.h);
    if (!(sc > 0) || !sc.isFinite) return;
    final ox = padL + ((size.width - padL - padR) - o.w * sc) / 2;
    final oy = size.height - padB;
    Offset p(Offset m) => Offset(ox + m.dx * sc, oy - m.dy * sc);

    final body = Path();
    if (o.circle) {
      body.addOval(Rect.fromCircle(center: p(Offset(o.w / 2, o.h / 2)), radius: o.w / 2 * sc));
    } else {
      final pts = o.poly.map(p).toList();
      body.addPolygon(pts, true);
    }
    canvas.drawPath(body, Paint()..color = cs.surfaceContainerHigh);

    final lv = level.clamp(0.0, o.h);
    final liquid = Paint()..color = waterColor(cs).withValues(alpha: 0.42);
    if (lv > 0) {
      final clip = Path()..addRect(Rect.fromLTRB(0, p(Offset(0, lv)).dy, size.width, oy + 2));
      canvas.drawPath(Path.combine(PathOperation.intersect, body, clip), liquid);
    }
    // Kenar çizgisi: açık üstlü tankta üst kenar ince kesik
    final edge = Paint()
      ..color = cs.onSurface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round;
    if (o.circle || roof) {
      canvas.drawPath(body, edge);
    } else {
      final pts = o.poly.map(p).toList();
      canvas.drawPath(
          Path()
            ..moveTo(pts[3].dx, pts[3].dy)
            ..lineTo(pts[0].dx, pts[0].dy)
            ..lineTo(pts[1].dx, pts[1].dy)
            ..lineTo(pts[2].dx, pts[2].dy),
          edge);
    }

    // Seviye çizgisi + etiket
    double halfWidthAt(double y) {
      if (o.circle) return math.sqrt(math.max(0, y * (o.w - y)));
      final bottom = o.poly[1].dx - o.poly[0].dx;
      return (bottom + (o.w - bottom) * y / o.h) / 2;
    }

    final water = waterColor(cs);
    void levelLine(double y, String label, {bool dashed = false}) {
      final hw = halfWidthAt(y);
      final a = p(Offset(o.w / 2 - hw, y)), b = p(Offset(o.w / 2 + hw, y));
      final pt = Paint()
        ..color = water
        ..strokeWidth = 2.2;
      if (dashed) {
        for (var x = a.dx; x < b.dx; x += 10) {
          canvas.drawLine(Offset(x, a.dy), Offset(math.min(x + 6, b.dx), a.dy), pt);
        }
      } else {
        canvas.drawLine(a, b, pt);
      }
      if (label.isNotEmpty) {
        final tp = TextPainter(
          text: TextSpan(
              text: label, style: TextStyle(fontSize: 12, color: water, fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: padR + 40);
        final x = math.min(b.dx + 8, size.width - tp.width);
        tp.paint(canvas, Offset(x, a.dy - tp.height / 2));
      }
    }

    if (lv > 0) levelLine(lv, levelLabel);
    final el = endLevel;
    if (el != null && el >= 0 && el <= o.h && (el - lv).abs() > 1e-9) {
      levelLine(el, '', dashed: true);
    }

    // Yükseklik ölçüsü (solda)
    final dim = Paint()
      ..color = cs.onSurfaceVariant
      ..strokeWidth = 1.2;
    final x = ox - 18;
    final a = Offset(x, oy), c = Offset(x, oy - o.h * sc);
    canvas.drawLine(a, c, dim);
    canvas.drawLine(a - const Offset(5, 0), a + const Offset(5, 0), dim);
    canvas.drawLine(c - const Offset(5, 0), c + const Offset(5, 0), dim);
    if (heightLabel.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(
            text: heightLabel, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: padL - 4);
      canvas.save();
      canvas.translate(x - 6 - tp.height, (a.dy + c.dy) / 2 + tp.width / 2);
      canvas.rotate(-math.pi / 2);
      tp.paint(canvas, Offset.zero);
      canvas.restore();
    }
    if (widthLabel.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(text: widthLabel, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      tp.paint(canvas, Offset((size.width - tp.width) / 2, size.height - tp.height - 2));
    }

    if (showOutlet) {
      final bottom = p(Offset(o.w / 2, 0));
      final out = Paint()
        ..color = water
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(bottom, bottom + const Offset(0, 14), out);
      canvas.drawCircle(bottom + const Offset(0, 22), 3, Paint()..color = water);
    }
  }

  @override
  bool shouldRepaint(TankViewPainter old) => true;
}

/// Şekil galerisi küçük resmi (tipik oranlarla).
class TankIconPainter extends CustomPainter {
  TankIconPainter(this.shape, this.color, this.fill);
  final TankShape shape;
  final Color color, fill;

  static TankGeometry sample(TankShape s) => switch (s) {
        TankShape.rectangular => const TankGeometry(TankShape.rectangular, length: 1.4, width: 1, height: 1),
        TankShape.verticalCylinder =>
          const TankGeometry(TankShape.verticalCylinder, diameter: 0.9, height: 1.2),
        TankShape.horizontalCylinder =>
          const TankGeometry(TankShape.horizontalCylinder, diameter: 1, length: 2),
        TankShape.sphere => const TankGeometry(TankShape.sphere, diameter: 1),
        TankShape.frustum =>
          const TankGeometry(TankShape.frustum, diameter: 1.2, bottomDiameter: 0.45, height: 1.1),
        TankShape.cone => const TankGeometry(TankShape.cone, diameter: 1.2, height: 1.1),
        TankShape.hopper => const TankGeometry(TankShape.hopper,
            length: 1.2, width: 1.2, bottomLength: 0.45, bottomWidth: 0.45, height: 1.1),
        TankShape.pyramid =>
          const TankGeometry(TankShape.pyramid, length: 1.2, width: 1.2, height: 1.1),
      };

  @override
  void paint(Canvas canvas, Size size) {
    final g = sample(shape);
    final o = tankOutline(g);
    final sc = math.min((size.width - 6) / o.w, (size.height - 6) / o.h);
    final ox = (size.width - o.w * sc) / 2, oy = size.height - (size.height - o.h * sc) / 2;
    Offset p(Offset m) => Offset(ox + m.dx * sc, oy - m.dy * sc);
    final body = Path();
    if (shape == TankShape.horizontalCylinder) {
      // yandan görünüş: yuvarlak uçlu yatay gövde
      final hh = (size.height - 6) * 0.62;
      body.addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(size.width / 2, size.height / 2), width: size.width - 6, height: hh),
          Radius.circular(hh / 2)));
    } else if (o.circle) {
      body.addOval(Rect.fromCircle(center: p(Offset(o.w / 2, o.h / 2)), radius: o.w / 2 * sc));
    } else {
      body.addPolygon(o.poly.map(p).toList(), true);
    }
    final lv = o.h * 0.55;
    canvas.drawPath(
        Path.combine(PathOperation.intersect, body,
            Path()..addRect(Rect.fromLTRB(0, p(Offset(0, lv)).dy, size.width, size.height))),
        Paint()..color = fill);
    canvas.drawPath(
        body,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(TankIconPainter old) =>
      old.shape != shape || old.color != color || old.fill != fill;
}

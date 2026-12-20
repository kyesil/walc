import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Basit XY çizgi grafiği (kanal anahtar eğrisi, tank seviye–zaman eğrisi).
/// Değerler gösterim biriminde verilir; eksen etiketleri [xLabel]/[yLabel].
class PlotPainter extends CustomPainter {
  PlotPainter({
    required this.points,
    required this.xLabel,
    required this.yLabel,
    required this.cs,
    required this.fmtX,
    required this.fmtY,
    this.marker,
    this.markerLabel,
    this.extraMarker,
    this.extraLabel,
    this.textScale = 1,
  });

  final List<Offset> points;
  final String xLabel, yLabel;
  final ColorScheme cs;
  final String Function(double) fmtX, fmtY;

  /// Vurgulanan nokta (ör. çalışma noktası).
  final Offset? marker;
  final String? markerLabel;

  /// İkinci işaret (ör. azami debi).
  final Offset? extraMarker;
  final String? extraLabel;
  final double textScale;

  static List<double> niceTicks(double lo, double hi, int target) {
    if (!(hi > lo)) return [lo];
    final raw = (hi - lo) / target;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final norm = raw / mag;
    final step = (norm < 1.5 ? 1 : norm < 3 ? 2 : norm < 7 ? 5 : 10) * mag;
    final out = <double>[];
    for (var v = (lo / step).ceil() * step; v <= hi + step * 1e-9; v += step) {
      out.add(v.abs() < step * 1e-9 ? 0 : v);
    }
    return out;
  }

  TextPainter _tp(String s, double size, Color c, {FontWeight w = FontWeight.w500}) =>
      TextPainter(
        text: TextSpan(
            text: s, style: TextStyle(fontSize: size * textScale, color: c, fontWeight: w)),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    var xMax = points.map((p) => p.dx).reduce(math.max);
    var yMax = points.map((p) => p.dy).reduce(math.max);
    for (final m in [marker, extraMarker]) {
      if (m != null) {
        xMax = math.max(xMax, m.dx);
        yMax = math.max(yMax, m.dy);
      }
    }
    if (!(xMax > 0) || !(yMax > 0)) return;
    final xt = niceTicks(0, xMax, 4), yt = niceTicks(0, yMax, 4);
    xMax = math.max(xMax, xt.last);
    yMax = math.max(yMax, yt.last);

    final muted = cs.onSurfaceVariant;
    final yLabW = yt.map((v) => _tp(fmtY(v), 11, muted).width).reduce(math.max);
    final left = yLabW + 10, bottom = 34.0 * textScale, top = 20.0 * textScale, right = 12.0;
    final plot = Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    if (plot.width < 40 || plot.height < 40) return;
    Offset map(Offset p) => Offset(plot.left + p.dx / xMax * plot.width,
        plot.bottom - p.dy / yMax * plot.height);

    final grid = Paint()
      ..color = cs.outlineVariant
      ..strokeWidth = 1;
    for (final v in yt) {
      final y = map(Offset(0, v)).dy;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final tp = _tp(fmtY(v), 11, muted);
      tp.paint(canvas, Offset(plot.left - tp.width - 6, y - tp.height / 2));
    }
    for (final v in xt) {
      final x = map(Offset(v, 0)).dx;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), grid);
      final tp = _tp(fmtX(v), 11, muted);
      tp.paint(canvas, Offset(x - tp.width / 2, plot.bottom + 4));
    }
    final axis = Paint()
      ..color = cs.outline
      ..strokeWidth = 1.4;
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, axis);
    canvas.drawLine(plot.bottomLeft, plot.topLeft, axis);
    final xl = _tp(xLabel, 12, muted, w: FontWeight.w600);
    xl.paint(canvas, Offset(plot.right - xl.width, size.height - xl.height));
    final yl = _tp(yLabel, 12, muted, w: FontWeight.w600);
    yl.paint(canvas, Offset(plot.left - yLabW - 10 + 2, 0));

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = map(points[i]);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = cs.secondary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeJoin = StrokeJoin.round);

    void mark(Offset? m, String? label, Color c) {
      if (m == null) return;
      final o = map(m);
      final dash = Paint()
        ..color = c.withValues(alpha: 0.6)
        ..strokeWidth = 1.2;
      for (var x = plot.left; x < o.dx; x += 8) {
        canvas.drawLine(Offset(x, o.dy), Offset(math.min(x + 4, o.dx), o.dy), dash);
      }
      for (var y = plot.bottom; y > o.dy; y -= 8) {
        canvas.drawLine(Offset(o.dx, y), Offset(o.dx, math.max(y - 4, o.dy)), dash);
      }
      canvas.drawCircle(o, 6, Paint()..color = c);
      canvas.drawCircle(
          o,
          6,
          Paint()
            ..color = cs.surface
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      if (label != null && label.isNotEmpty) {
        final tp = _tp(label, 12, c, w: FontWeight.w700);
        var dx = o.dx + 9;
        if (dx + tp.width > plot.right) dx = o.dx - 9 - tp.width;
        tp.paint(canvas, Offset(dx, math.max(0, o.dy - tp.height - 4)));
      }
    }

    mark(extraMarker, extraLabel, cs.tertiary);
    mark(marker, markerLabel, cs.primary);
  }

  @override
  bool shouldRepaint(PlotPainter old) =>
      old.points != points ||
      old.marker != marker ||
      old.extraMarker != extraMarker ||
      old.cs != cs ||
      old.xLabel != xLabel ||
      old.yLabel != yLabel ||
      old.textScale != textScale;
}

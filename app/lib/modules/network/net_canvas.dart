/// Ağ tuvali: CustomPainter çizimi + dokunmatik öncelikli etkileşim (kaydır/yakınlaştır,
/// araçlar, sürükle-taşı, kutu seçimi), mini harita ve renk ölçeği.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/common.dart';
import '../../ui/unit_field.dart' show settingsOf;
import 'net_editor.dart';
import 'net_hover.dart';
import 'net_model.dart';

// ---------------------------------------------------------------- dönüşüm

/// Dünya (m, y yukarı) ↔ ekran dönüşümü. İzometrik görünümde kot düşey eksene eklenir.
class NetXform {
  final double cx, cy, scale;
  final Size size;
  final bool iso;
  final double zScale; // izometrikte kot abartması

  const NetXform(this.cx, this.cy, this.scale, this.size, {this.iso = false, this.zScale = 1});

  factory NetXform.of(Network n, Size s) =>
      NetXform(n.view.cx, n.view.cy, n.view.scale, s, iso: n.view.iso);

  static const _c30 = 0.8660254037844386;

  Offset toScreen(double x, double y, [double z = 0]) {
    if (!iso) {
      return Offset(size.width / 2 + (x - cx) * scale, size.height / 2 - (y - cy) * scale);
    }
    final dx = x - cx, dy = y - cy;
    final ix = (dx - dy) * _c30;
    final iy = (dx + dy) * 0.5 + z * zScale;
    return Offset(size.width / 2 + ix * scale, size.height / 2 - iy * scale);
  }

  /// Ekran → dünya. İzometrikte bir ekran noktası bir doğruya karşılık gelir; [z] kotundaki
  /// yatay düzlemle kesişimi döndürülür (planda [z] etkisizdir).
  Offset toWorld(Offset p, [double z = 0]) {
    final u = (p.dx - size.width / 2) / scale, v = (size.height / 2 - p.dy) / scale;
    if (!iso) return Offset(cx + u, cy + v);
    final a = u / _c30, b = (v - z * zScale) / 0.5; // dx − dy, dx + dy
    return Offset(cx + (a + b) / 2, cy + (b - a) / 2);
  }

  /// Ekran ötelemesinin plandaki karşılığı (izometrikte kot sabit tutulur; düzlemden bağımsız).
  Offset deltaToWorld(Offset d) {
    if (!iso) return Offset(d.dx / scale, -d.dy / scale);
    final a = d.dx / scale / _c30, b = -d.dy / scale / 0.5;
    return Offset((a + b) / 2, (b - a) / 2);
  }

  Offset nodeAt(NetNode n) => toScreen(n.x, n.y, iso ? n.elev : 0);
}

// ---------------------------------------------------------------- renk ölçeği

/// Sıralı renk ölçeği (düşük → yüksek): mavi, camgöbeği, yeşil, kehribar, kırmızı.
const List<Color> scaleColors = [
  Color(0xFF2563EB),
  Color(0xFF0891B2),
  Color(0xFF16A34A),
  Color(0xFFD97706),
  Color(0xFFDC2626),
];

Color scaleColor(double v, double lo, double hi) {
  if (v.isNaN) return const Color(0xFF94A3B8);
  final f = ((v - lo) / (hi - lo)).clamp(0.0, 1.0) * (scaleColors.length - 1);
  final i = f.floor().clamp(0, scaleColors.length - 2);
  return Color.lerp(scaleColors[i], scaleColors[i + 1], f - i)!;
}

// ---------------------------------------------------------------- isabet testi

class NetHit {
  final String kind; // node | link | label
  final String id;
  const NetHit(this.kind, this.id);
}

/// Ekran noktasındaki öğe (önce düğüm, sonra bağlantı). [tol] piksel.
NetHit? hitTest(Network net, NetXform x, Offset p, {double tol = 18}) {
  String? best;
  var bd = tol * tol;
  for (final n in net.nodes) {
    final d = (x.nodeAt(n) - p).distanceSquared;
    if (d <= bd) {
      bd = d;
      best = n.id;
    }
  }
  if (best != null) return NetHit('node', best);
  final m = linkAt(net, x, p, tol: tol * 0.7);
  if (m != null) return NetHit('link', m);
  return null;
}

List<Offset> linkPoints(Network net, NetLink l, NetXform x) {
  final a = net.node(l.from), b = net.node(l.to);
  if (a == null || b == null) return const [];
  final za = x.iso ? a.elev : 0.0, zb = x.iso ? b.elev : 0.0;
  final pts = <Offset>[x.toScreen(a.x, a.y, za)];
  for (var i = 0; i < l.verts.length; i++) {
    final f = (i + 1) / (l.verts.length + 1);
    pts.add(x.toScreen(l.verts[i][0], l.verts[i][1], za + (zb - za) * f));
  }
  pts.add(x.toScreen(b.x, b.y, zb));
  return pts;
}

double _segDist(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final l2 = ab.distanceSquared;
  if (l2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

String? linkAt(Network net, NetXform x, Offset p, {double tol = 12}) {
  String? best;
  var bd = tol;
  for (final l in net.links) {
    final pts = linkPoints(net, l, x);
    for (var i = 0; i < pts.length - 1; i++) {
      final d = _segDist(p, pts[i], pts[i + 1]);
      if (d < bd) {
        bd = d;
        best = l.id;
      }
    }
  }
  return best;
}

/// Bağlantının [p] ekran noktasına en yakın noktasının plan koordinatı. Eğimli boruda
/// izometrik izdüşüm tek düzlemle çözülemez; parça üzerindeki oran kullanılır.
Offset? planPointOnLink(Network net, NetLink l, NetXform x, Offset p) {
  final a = net.node(l.from), b = net.node(l.to);
  final pts = linkPoints(net, l, x);
  if (a == null || b == null || pts.length < 2) return null;
  final w = [Offset(a.x, a.y), for (final v in l.verts) Offset(v[0], v[1]), Offset(b.x, b.y)];
  var best = double.infinity;
  Offset? out;
  for (var i = 0; i < pts.length - 1; i++) {
    final s = pts[i + 1] - pts[i];
    final l2 = s.distanceSquared;
    final f = l2 == 0 ? 0.0 : (((p - pts[i]).dx * s.dx + (p - pts[i]).dy * s.dy) / l2).clamp(0.0, 1.0).toDouble();
    final d = (p - (pts[i] + s * f)).distance;
    if (d < best) {
      best = d;
      out = w[i] + (w[i + 1] - w[i]) * f;
    }
  }
  return out;
}

/// Seçili bağlantının uç tutamaçları (ekran noktası): uç düğümden çizgi boyunca en çok
/// 28 px (kısa bağlantıda uzunluğun %30'u) içeride. Bağlantı çizilemiyorsa null.
(Offset, Offset)? linkEndHandles(Network net, NetLink l, NetXform x) {
  final pts = linkPoints(net, l, x);
  if (pts.length < 2) return null;
  var total = 0.0;
  for (var i = 0; i < pts.length - 1; i++) {
    total += (pts[i + 1] - pts[i]).distance;
  }
  if (total <= 0) return null;
  final d = math.min(28.0, total * 0.3);
  Offset along(List<Offset> p) {
    var acc = 0.0;
    for (var i = 0; i < p.length - 1; i++) {
      final seg = (p[i + 1] - p[i]).distance;
      if (acc + seg >= d) {
        final f = seg == 0 ? 0.0 : (d - acc) / seg;
        return p[i] + (p[i + 1] - p[i]) * f;
      }
      acc += seg;
    }
    return p.last;
  }

  return (along(pts), along(pts.reversed.toList()));
}

/// [p] ekran noktası seçili bağlantının bir uç tutamacına [tol] px yakınsa hangi uç
/// (true: başlangıç) olduğunu döndürür; değilse null.
bool? hitLinkEnd(Network net, NetLink l, NetXform x, Offset p, {double tol = 22}) {
  final h = linkEndHandles(net, l, x);
  if (h == null) return null;
  final ds = (h.$1 - p).distance, de = (h.$2 - p).distance;
  if (ds > tol && de > tol) return null;
  return ds <= de;
}

// ---------------------------------------------------------------- painter

/// Çizgi dizisinin uzunluğu.
double polyLength(List<Offset> pts) {
  var s = 0.0;
  for (var i = 0; i < pts.length - 1; i++) {
    s += (pts[i + 1] - pts[i]).distance;
  }
  return s;
}

/// Çizgi ortası ve yönü (radyan).
(Offset, double)? polyMid(List<Offset> pts) {
  final total = polyLength(pts);
  if (total == 0) return null;
  var acc = 0.0;
  for (var i = 0; i < pts.length - 1; i++) {
    final d = (pts[i + 1] - pts[i]).distance;
    if (acc + d >= total / 2) {
      final f = d == 0 ? 0.0 : (total / 2 - acc) / d;
      final a = pts[i], b = pts[i + 1];
      return (a + (b - a) * f, math.atan2(b.dy - a.dy, b.dx - a.dx));
    }
    acc += d;
  }
  return null;
}

/// Çizim üzerindeki kısa sonuç etiketi (basınç bar, debi L/s, hız m/s, birim kayıp m/km).
String colorLabel(NetEditor ed, double v, String q, {required bool tr}) {
  final s = switch (q) {
      ColorBy.pressure => ((ed.gaugeRef ? v : v + ed.atmPa) / 1e5).toStringAsFixed(2),
      ColorBy.flow => (v * 1000).toStringAsFixed(1),
      ColorBy.velocity => v.toStringAsFixed(2),
      _ => v.toStringAsFixed(1),
  };
  return tr ? s.replaceAll('.', ',') : s;
}

/// Bağlantı [t] anında kapalı mı (girdi durumu ya da sonuç).
bool linkClosed(NetEditor ed, NetLink l) {
  if (l.status == PipeStatus.closed) return true;
  final st = ed.hasResults ? ed.run!.results!.links[l.id]?.status : null;
  return st != null && st.isNotEmpty && st[ed.t.clamp(0, st.length - 1)] == 0;
}

/// Tankın doluluk oranı (0..1): sonuç varsa [NetEditor.t] anındaki, yoksa başlangıç seviyesi.
double tankFill(NetEditor ed, NetNode n) {
  final lv = ed.hasResults ? ed.run!.results!.nodeValue(n.id, 'level', ed.t) : double.nan;
  return (((lv.isNaN ? n.tInit : lv) - n.tMin) / math.max(n.tMax - n.tMin, 1e-9)).clamp(0.0, 1.0);
}

class NetPainter extends CustomPainter {
  final NetEditor ed;
  final ColorScheme cs;
  final bool interacting;
  final Offset? cursor;
  final Rect? box;
  final TextDirection dir;

  /// Türkçe ondalık ayırıcı (virgül).
  final bool tr;

  /// İzleme için arka plan görseli (AG-044); null: yok.
  final ui.Image? bg;

  /// Tek seçili bağlantının uç tutamaçlarını çiz (düzenlenebilir görünüm).
  final bool handles;

  /// Sürüklenen bağlantı ucu (bağlantı kimliği, başlangıç ucu mu); [cursor] ile çizilir.
  final (String, bool)? endDrag;

  NetPainter(this.ed, this.cs,
      {required this.interacting,
      this.cursor,
      this.box,
      this.dir = TextDirection.ltr,
      this.tr = false,
      this.bg,
      this.handles = false,
      this.endDrag})
      : super(repaint: ed.repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final net = ed.net;
    final x = NetXform.of(net, size);
    canvas.clipRect(Offset.zero & size);
    _background(canvas, x);
    _grid(canvas, size, x);

    final nr = ed.range(true), lr = ed.range(false);
    final sel = cs.primary;
    final base = cs.onSurface.withValues(alpha: 0.75);
    final res = ed.hasResults ? ed.run!.results! : null;

    // --- bağlantılar
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = sel.withValues(alpha: 0.28);
    final showText = !interacting && net.links.length + net.nodes.length < 700;
    for (final l in net.links) {
      final pts = linkPoints(net, l, x);
      if (pts.length < 2) continue;
      final v = ed.linkValue(l.id);
      Color c = l.color != null ? Color(l.color!) : base;
      if (lr != null && !v.isNaN && l.isPipe) c = scaleColor(v, lr.$1, lr.$2);
      final w = (l.isPipe ? 2.2 : 2.0) * l.width;
      final closed = linkClosed(ed, l);
      if (ed.selLinks.contains(l.id)) {
        halo.strokeWidth = w + 10;
        _poly(canvas, pts, halo);
      }
      stroke
        ..color = c
        ..strokeWidth = w;
      if (closed) {
        _dashed(canvas, pts, stroke);
      } else {
        _poly(canvas, pts, stroke);
      }
      final mid = polyMid(pts);
      if (mid == null) continue;
      if (l.isPump) {
        _pump(canvas, mid.$1, mid.$2, c);
      } else if (l.isValve) {
        _valve(canvas, mid.$1, mid.$2, c, l.vtype);
      } else if (l.status == PipeStatus.cv) {
        _cvMark(canvas, mid.$1, mid.$2, c);
      }
      // akış oku
      if (res != null && net.view.showArrows && !interacting) {
        final q = res.linkValue(l.id, 'flow', ed.t);
        if (!q.isNaN && q.abs() > 1e-7 && polyLength(pts) > 36) {
          _arrow(canvas, mid.$1, q >= 0 ? mid.$2 : mid.$2 + math.pi, c, l.isPipe ? 0 : 14);
        }
      }
      if (showText && (net.view.showIds || (net.view.showValues && res != null)) && polyLength(pts) > 46) {
        final parts = <String>[
          if (net.view.showIds) l.id,
          if (net.view.showValues && res != null && ed.linkColor.isNotEmpty && !v.isNaN) colorLabel(ed, v, ed.linkColor, tr: tr),
        ];
        if (parts.isNotEmpty) _label(canvas, mid.$1 + const Offset(0, -12), parts.join(' · '), cs.onSurfaceVariant, 10);
      }
    }

    // --- uç tutamaçları ve uç taşıma
    final single = ed.single;
    if (handles && single != null && single.$1 == 'link') {
      final l = net.link(single.$2);
      final h = l == null ? null : linkEndHandles(net, l, x);
      if (h != null) {
        for (final (i, p) in [h.$1, h.$2].indexed) {
          final dragging = endDrag != null && endDrag!.$1 == l!.id && endDrag!.$2 == (i == 0);
          if (dragging) continue;
          canvas.drawCircle(p, 8, Paint()..color = cs.surface);
          canvas.drawCircle(
              p,
              8,
              Paint()
                ..color = sel
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2.2);
          canvas.drawCircle(p, 3, Paint()..color = sel);
        }
      }
    }
    final ed2 = endDrag;
    if (ed2 != null && cursor != null) {
      final l = net.link(ed2.$1);
      if (l != null) {
        final pts = linkPoints(net, l, x);
        if (pts.length >= 2) {
          final anchor = ed2.$2 ? pts[1] : pts[pts.length - 2];
          final pen = Paint()
            ..color = sel
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(anchor, cursor!, pen);
          canvas.drawCircle(cursor!, 9, Paint()..color = sel.withValues(alpha: 0.35));
          final tgt = hitTest(net, x, cursor!);
          if (tgt?.kind == 'node') {
            final n = net.node(tgt!.id);
            if (n != null) {
              canvas.drawCircle(
                  x.nodeAt(n),
                  16,
                  Paint()
                    ..color = sel
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 2);
            }
          }
        }
      }
    }

    // --- rubber band (boru çizimi)
    if (ed.tool == NetTool.pipe && ed.pipeStart != null && cursor != null) {
      final a = net.node(ed.pipeStart!);
      if (a != null) {
        canvas.drawLine(
            x.nodeAt(a),
            cursor!,
            Paint()
              ..color = sel
              ..strokeWidth = 2);
      }
    }

    // --- düğümler
    for (final n in net.nodes) {
      final p = x.nodeAt(n);
      if (p.dx < -40 || p.dy < -40 || p.dx > size.width + 40 || p.dy > size.height + 40) continue;
      final v = ed.nodeValue(n.id);
      var c = cs.onSurface;
      if (nr != null && !v.isNaN && n.isJunction) c = scaleColor(v, nr.$1, nr.$2);
      if (ed.selNodes.contains(n.id) || ed.pipeStart == n.id) {
        canvas.drawCircle(p, 15, Paint()..color = sel.withValues(alpha: 0.28));
      }
      _node(canvas, p, n, c, res, x);
      if (n.isJunction && !interacting) {
        var q = 0.0;
        for (final d in n.demands) {
          q += d.q;
        }
        if (q.abs() > 1e-12) _demandArrow(canvas, p, q > 0);
      }
      if (showText && (net.view.showIds || (net.view.showValues && res != null))) {
        final parts = <String>[
          if (net.view.showIds) n.id,
          if (net.view.showValues && res != null && ed.nodeColor.isNotEmpty && !v.isNaN) colorLabel(ed, v, ed.nodeColor, tr: tr),
        ];
        if (parts.isNotEmpty) {
          _label(canvas, p + Offset(12 + n.lx * x.scale, 8 - n.ly * x.scale), parts.join(' · '), cs.onSurface, 11,
              center: false);
        }
      }
    }

    // --- serbest etiketler
    for (final lb in net.labels) {
      final p = x.toScreen(lb.x, lb.y);
      _label(canvas, p, lb.text, cs.onSurface, 12 * lb.size, center: false, bold: true);
    }

    // --- kutu seçimi
    if (box != null) {
      canvas.drawRect(box!, Paint()..color = sel.withValues(alpha: 0.08));
      canvas.drawRect(
          box!,
          Paint()
            ..color = sel
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
    }
  }

  void _background(Canvas canvas, NetXform x) {
    final img = bg;
    final v = ed.net.view;
    if (img == null || x.iso || v.bgW <= 0) return;
    final h = v.bgW * img.height / img.width;
    final r = Rect.fromPoints(x.toScreen(v.bgX, v.bgY), x.toScreen(v.bgX + v.bgW, v.bgY - h));
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      r,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, v.bgOpacity.clamp(0.05, 1.0)),
    );
  }

  void _grid(Canvas canvas, Size size, NetXform x) {
    final v = ed.net.view;
    if (v.grid <= 0) return;
    if (x.iso) {
      // çalışma düzleminin ızgarası: yalnız düzenlerken (hangi kotta çizildiğini gösterir)
      if (handles || ed.tool != NetTool.select) _isoGrid(canvas, size, x);
      return;
    }
    var g = v.grid;
    while (g * x.scale < 14) {
      g *= 5;
    }
    final p = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    final tl = x.toWorld(Offset.zero), br = x.toWorld(Offset(size.width, size.height));
    final n = ((br.dx - tl.dx) / g).abs() + ((tl.dy - br.dy) / g).abs();
    if (n > 400) return;
    for (var gx = (tl.dx / g).floor() * g; gx <= br.dx; gx += g) {
      final sx = x.toScreen(gx, 0).dx;
      canvas.drawLine(Offset(sx, 0), Offset(sx, size.height), p);
    }
    for (var gy = (br.dy / g).floor() * g; gy <= tl.dy; gy += g) {
      final sy = x.toScreen(0, gy).dy;
      canvas.drawLine(Offset(0, sy), Offset(size.width, sy), p);
    }
  }

  void _isoGrid(Canvas canvas, Size size, NetXform x) {
    var g = ed.net.view.grid;
    while (g * x.scale < 20) {
      g *= 5;
    }
    final z = ed.isoPlane;
    final cs4 = [
      for (final c in [Offset.zero, Offset(size.width, 0), Offset(0, size.height), Offset(size.width, size.height)])
        x.toWorld(c, z)
    ];
    final x0 = cs4.map((c) => c.dx).reduce(math.min), x1 = cs4.map((c) => c.dx).reduce(math.max);
    final y0 = cs4.map((c) => c.dy).reduce(math.min), y1 = cs4.map((c) => c.dy).reduce(math.max);
    if ((x1 - x0) / g + (y1 - y0) / g > 600) return;
    final p = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var gx = (x0 / g).floor() * g; gx <= x1; gx += g) {
      canvas.drawLine(x.toScreen(gx, y0, z), x.toScreen(gx, y1, z), p);
    }
    for (var gy = (y0 / g).floor() * g; gy <= y1; gy += g) {
      canvas.drawLine(x.toScreen(x0, gy, z), x.toScreen(x1, gy, z), p);
    }
  }

  void _poly(Canvas c, List<Offset> pts, Paint p) {
    if (pts.length == 2) {
      c.drawLine(pts[0], pts[1], p);
      return;
    }
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (final q in pts.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    c.drawPath(path, p);
  }

  void _dashed(Canvas c, List<Offset> pts, Paint p) {
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i], b = pts[i + 1];
      final d = (b - a).distance;
      if (d == 0) continue;
      final u = (b - a) / d;
      for (var s = 0.0; s < d; s += 12) {
        c.drawLine(a + u * s, a + u * math.min(s + 6, d), p);
      }
    }
  }

  void _pump(Canvas c, Offset p, double ang, Color col) {
    final bg = Paint()..color = cs.surface;
    final st = Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    c.drawCircle(p, 9, bg);
    c.drawCircle(p, 9, st);
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(ang);
    final tri = Path()
      ..moveTo(-4, -5)
      ..lineTo(6, 0)
      ..lineTo(-4, 5)
      ..close();
    c.drawPath(tri, Paint()..color = col);
    c.restore();
  }

  void _valve(Canvas c, Offset p, double ang, Color col, String type) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(ang);
    final bow = Path()
      ..moveTo(-8, -6)
      ..lineTo(8, 6)
      ..lineTo(8, -6)
      ..lineTo(-8, 6)
      ..close();
    c.drawPath(bow, Paint()..color = cs.surface);
    c.drawPath(
        bow,
        Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeJoin = StrokeJoin.round);
    c.restore();
    _label(c, p + const Offset(0, 14), type, col, 9);
  }

  void _cvMark(Canvas c, Offset p, double ang, Color col) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(ang);
    c.drawLine(const Offset(4, -6), const Offset(4, 6), Paint()
      ..color = col
      ..strokeWidth = 2);
    final tri = Path()
      ..moveTo(-5, -5)
      ..lineTo(3, 0)
      ..lineTo(-5, 5)
      ..close();
    c.drawPath(tri, Paint()..color = col);
    c.restore();
  }

  void _arrow(Canvas c, Offset p, double ang, Color col, double offset) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(ang);
    c.translate(offset, 0);
    final a = Path()
      ..moveTo(-5, -5)
      ..lineTo(3, 0)
      ..lineTo(-5, 5);
    c.drawPath(
        a,
        Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round);
    c.restore();
  }

  void _node(Canvas c, Offset p, NetNode n, Color col, dynamic res, NetXform x) {
    final fill = Paint()..color = col;
    final bg = Paint()..color = cs.surface;
    final st = Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    switch (n.kind) {
      case NodeKind.reservoir:
        final r = Rect.fromCenter(center: p, width: 18, height: 14);
        c.drawRect(r, bg);
        c.drawRect(r, st);
        c.drawLine(Offset(r.left + 3, p.dy - 1), Offset(r.right - 3, p.dy - 1), st..strokeWidth = 1.5);
      case NodeKind.pnode:
        final d = Path()
          ..moveTo(p.dx, p.dy - 9)
          ..lineTo(p.dx + 9, p.dy)
          ..lineTo(p.dx, p.dy + 9)
          ..lineTo(p.dx - 9, p.dy)
          ..close();
        c.drawPath(d, bg);
        c.drawPath(d, st);
        c.drawCircle(p, 2.5, fill);
      case NodeKind.tank:
        final r = Rect.fromCenter(center: p, width: 16, height: 20);
        c.drawRect(r, bg);
        // seviye dolgusu (sonuç varsa)
        final f = tankFill(ed, n);
        c.drawRect(Rect.fromLTRB(r.left, r.bottom - r.height * f, r.right, r.bottom),
            Paint()..color = const Color(0xFF0891B2).withValues(alpha: 0.55));
        c.drawRect(r, st);
      default:
        if (n.emitK > 0) {
          c.drawCircle(p, 7, bg);
          c.drawCircle(p, 7, st..strokeWidth = 1.6);
          c.drawCircle(p, 3, fill);
        } else {
          c.drawCircle(p, 5.5, fill);
          c.drawCircle(
              p,
              5.5,
              Paint()
                ..color = cs.surface
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.2);
        }
    }
  }

  /// Düğüm talebi oku: çıkış aşağı/dışa (yeşil), giriş yukarı/içe (mavi) (AG-222).
  void _demandArrow(Canvas c, Offset p, bool out) {
    final col = out ? const Color(0xFF15803D) : const Color(0xFF2563EB);
    final pen = Paint()
      ..color = col
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final a = p + const Offset(0, 8), b = p + const Offset(0, 20);
    c.drawLine(a, b, pen);
    final tip = out ? b : a;
    final dir = out ? 1.0 : -1.0;
    c.drawLine(tip, tip + Offset(-4, -4 * dir), pen);
    c.drawLine(tip, tip + Offset(4, -4 * dir), pen);
  }

  void _label(Canvas c, Offset p, String s, Color col, double size,
      {bool center = true, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(
              color: col,
              fontSize: size,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
              shadows: [Shadow(color: cs.surface, blurRadius: 3)])),
      textDirection: dir,
    )..layout();
    final o = center ? p - Offset(tp.width / 2, tp.height / 2) : p;
    tp.paint(c, o);
  }

  @override
  bool shouldRepaint(NetPainter old) =>
      old.interacting != interacting ||
      old.cursor != cursor ||
      old.box != box ||
      old.cs != cs ||
      old.bg != bg ||
      old.handles != handles ||
      old.endDrag != endDrag;
}

// ---------------------------------------------------------------- mini harita

class MiniMapPainter extends CustomPainter {
  final NetEditor ed;
  final ColorScheme cs;
  final Size view;
  MiniMapPainter(this.ed, this.cs, this.view) : super(repaint: ed.repaint);

  /// Mini harita dönüşümü (tüm ağı sığdırır).
  static NetXform? fit(Network n, Size s) {
    final b = n.bounds();
    if (b == null) return null;
    final w = math.max(b[2] - b[0], 1.0), h = math.max(b[3] - b[1], 1.0);
    final sc = math.min(s.width / (w * 1.15), s.height / (h * 1.15));
    return NetXform((b[0] + b[2]) / 2, (b[1] + b[3]) / 2, sc, s);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final x = fit(ed.net, size);
    if (x == null) return;
    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..color = cs.onSurface.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (final l in ed.net.links) {
      final a = ed.net.node(l.from), b = ed.net.node(l.to);
      if (a == null || b == null) continue;
      canvas.drawLine(x.toScreen(a.x, a.y), x.toScreen(b.x, b.y), p);
    }
    // görünür alan
    final v = NetXform.of(ed.net, view);
    final tl = v.toWorld(Offset.zero), br = v.toWorld(Offset(view.width, view.height));
    final r = Rect.fromPoints(x.toScreen(tl.dx, tl.dy), x.toScreen(br.dx, br.dy));
    canvas.drawRect(
        r,
        Paint()
          ..color = cs.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(MiniMapPainter old) => old.view != view || old.cs != cs;
}

// ---------------------------------------------------------------- etkileşimli tuval

/// Tuval widget'ı: araçlara göre dokunma, sürükleme, yakınlaştırma.
class NetCanvas extends StatefulWidget {
  const NetCanvas(
      {super.key, required this.ed, required this.readOnly, this.onLongPress, this.onTextLabel, this.background});
  final NetEditor ed;
  final bool readOnly;
  final ui.Image? background;

  /// Uzun basma (ekran noktası, isabet) — bağlam menüsü için.
  final void Function(Offset global, NetHit? hit)? onLongPress;

  /// Metin aracı: etiket metnini sorar.
  final Future<String?> Function()? onTextLabel;

  @override
  State<NetCanvas> createState() => _NetCanvasState();
}

class _NetCanvasState extends State<NetCanvas> {
  Size _size = Size.zero;
  bool _interacting = false;
  Offset? _cursor;
  Rect? _box;
  Offset? _boxStart;

  // jest durumu
  Offset _lastFocal = Offset.zero;
  double _lastScale = 1;
  bool _moving = false;
  int _pointers = 0;

  /// Sürüklenen bağlantı ucu (kimlik, başlangıç ucu mu).
  (String, bool)? _endDrag;

  /// Son basılan nokta: hareket tanınana kadar parmak eşik kadar kaydığından sürüklenen öğe
  /// ve kutu başlangıcı bu noktadan bulunur.
  Offset _downAt = Offset.zero;

  /// Farenin üzerinde durduğu öğe ve balonun bağlandığı nokta.
  NetHit? _hover;
  Offset _hoverAt = Offset.zero;

  void _setHover(NetHit? h, [Offset at = Offset.zero]) {
    if (h?.kind == _hover?.kind && h?.id == _hover?.id) return;
    setState(() {
      _hover = h;
      _hoverAt = at;
    });
  }

  NetEditor get ed => widget.ed;
  Network get net => ed.net;
  NetXform get _x => NetXform.of(net, _size);

  Offset _snap(Offset w) {
    final g = net.view.grid;
    if (!net.view.snap || g <= 0) return w;
    return Offset((w.dx / g).round() * g, (w.dy / g).round() * g);
  }

  void _zoomAt(Offset focal, double factor) {
    final v = net.view;
    final before = _x.toWorld(focal);
    v.scale = (v.scale * factor).clamp(1e-4, 1e4);
    final after = _x.toWorld(focal);
    v.cx += before.dx - after.dx;
    v.cy += before.dy - after.dy;
    ed.live();
  }

  void _pan(Offset d) {
    final w = _x.deltaToWorld(d);
    net.view
      ..cx -= w.dx
      ..cy -= w.dy;
    ed.live();
  }

  bool get _editable => !widget.readOnly;

  /// Yeni öğelerin kotu: izometrikte çalışma düzlemi, planda ağın varsayılanı.
  double? get _newElev => net.view.iso ? ed.isoPlane : null;

  Future<void> _tap(Offset p) async {
    final hit = hitTest(net, _x, p);
    final add = HardwareKeyboard.instance.isShiftPressed || HardwareKeyboard.instance.isControlPressed;
    final w = _snap(_x.toWorld(p, ed.isoPlane));
    if (!_editable && ed.tool != NetTool.select) {
      if (hit != null) ed.select(hit.kind, hit.id, add: add);
      return;
    }
    switch (ed.tool) {
      case NetTool.select:
      case NetTool.pan:
      case NetTool.box:
        if (hit != null) {
          ed.select(hit.kind, hit.id, add: add);
        } else {
          ed.clearSelection();
        }
      case NetTool.junction:
      case NetTool.reservoir:
      case NetTool.pnode:
      case NetTool.tank:
        if (hit?.kind == 'node') {
          ed.select('node', hit!.id);
          return;
        }
        final kind = switch (ed.tool) {
          NetTool.reservoir => NodeKind.reservoir,
          NetTool.pnode => NodeKind.pnode,
          NetTool.tank => NodeKind.tank,
          _ => NodeKind.junction,
        };
        late NetNode n;
        ed.edit((m) {
          n = m.addNode(kind, w.dx, w.dy, elev: _newElev);
          if (kind == NodeKind.pnode) n.pSurf = 1e5;
          if (kind == NodeKind.reservoir) n.level = 0;
        });
        ed.select('node', n.id);
      case NetTool.pipe:
        String target;
        if (hit?.kind == 'node') {
          target = hit!.id;
        } else {
          late NetNode n;
          ed.edit((m) => n = m.addNode(NodeKind.junction, w.dx, w.dy, elev: _newElev));
          target = n.id;
        }
        final start = ed.pipeStart;
        if (start != null && start != target) {
          late NetLink l;
          ed.edit((m) => l = m.addPipe(start, target));
          ed.select('link', l.id);
        }
        ed.pipeStart = target;
        ed.touch();
      case NetTool.pump:
      case NetTool.valve:
        final id = linkAt(net, _x, p, tol: 20);
        final l = id == null ? null : net.link(id);
        if (l == null || !l.isPipe) return;
        final a = net.node(l.from)!, b = net.node(l.to)!;
        final bool atStart;
        if (net.view.iso) {
          atStart = (_x.nodeAt(a) - p).distance <= (_x.nodeAt(b) - p).distance;
        } else {
          atStart = (Offset(a.x, a.y) - w).distance <= (Offset(b.x, b.y) - w).distance;
        }
        NetLink? c;
        ed.edit((m) => c = m.insertOnPipe(id!, ed.tool == NetTool.pump ? LinkKind.pump : LinkKind.valve,
            atStart: atStart, vtype: ed.valveType));
        if (c != null) ed.select('link', c!.id);
      case NetTool.split:
        final id = linkAt(net, _x, p, tol: 20);
        if (id == null || !(net.link(id)?.isPipe ?? false)) return;
        final at = net.view.iso ? planPointOnLink(net, net.link(id)!, _x, p) ?? w : w;
        NetNode? n;
        ed.edit((m) => n = m.splitPipe(id, at.dx, at.dy));
        if (n != null) ed.select('node', n!.id);
      case NetTool.text:
        final s = await widget.onTextLabel?.call();
        if (s == null || s.trim().isEmpty) return;
        // etiketin kotu yoktur: z = 0 düzlemine yazılır
        final at = net.view.iso ? _x.toWorld(p) : w;
        ed.edit((m) => m.labels.add(NetLabel(x: at.dx, y: at.dy, text: s.trim())));
    }
  }

  void _onScaleStart(ScaleStartDetails d) {
    _lastFocal = d.localFocalPoint;
    _lastScale = 1;
    _moving = false;
    _interacting = true;
    if (d.pointerCount == 1 && _editable) {
      final at = _downAt;
      if (ed.tool == NetTool.box) {
        _boxStart = at;
      } else if (ed.tool == NetTool.select) {
        // seçili bağlantının uç tutamacı: ucu başka düğüme taşı
        final s = ed.single;
        final sl = s != null && s.$1 == 'link' ? net.link(s.$2) : null;
        final end = sl == null ? null : hitLinkEnd(net, sl, _x, at);
        if (end != null) {
          _endDrag = (sl!.id, end);
          _cursor = d.localFocalPoint;
          setState(() {});
          return;
        }
        final hit = hitTest(net, _x, at);
        if (hit?.kind == 'node') {
          _lastFocal = at;
          if (!ed.selNodes.contains(hit!.id)) ed.select('node', hit.id);
          ed.beginLive();
          _moving = true;
        }
      }
    }
    setState(() {});
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_endDrag != null) {
      if (d.pointerCount >= 2) {
        setState(() {
          _endDrag = null;
          _cursor = null;
        });
        return;
      }
      _lastFocal = d.localFocalPoint;
      setState(() => _cursor = d.localFocalPoint);
      return;
    }
    if (d.pointerCount >= 2) {
      if (_moving) {
        _moving = false;
        ed.endLive();
      }
      _boxStart = null;
      _box = null;
      final f = d.scale / _lastScale;
      _lastScale = d.scale;
      if (f.isFinite && f > 0) _zoomAt(d.localFocalPoint, f);
      _pan(d.localFocalPoint - _lastFocal);
      _lastFocal = d.localFocalPoint;
      return;
    }
    final delta = d.localFocalPoint - _lastFocal;
    _lastFocal = d.localFocalPoint;
    if (_moving) {
      final w = _x.deltaToWorld(delta);
      ed.moveSelection(w.dx, w.dy);
    } else if (_boxStart != null) {
      setState(() => _box = Rect.fromPoints(_boxStart!, d.localFocalPoint));
    } else {
      _pan(delta);
    }
    if (ed.tool == NetTool.pipe) setState(() => _cursor = d.localFocalPoint);
  }

  void _onScaleEnd(ScaleEndDetails d) {
    final drag = _endDrag;
    if (drag != null) {
      final c = _cursor;
      _endDrag = null;
      _cursor = null;
      if (c != null) {
        final hit = hitTest(net, _x, c);
        if (hit?.kind == 'node') {
          final l = net.link(drag.$1);
          final cur = l == null ? null : (drag.$2 ? l.from : l.to);
          final other = l == null ? null : (drag.$2 ? l.to : l.from);
          if (l != null && hit!.id != cur && hit.id != other) {
            ed.edit((m) => m.reconnectLink(drag.$1, atStart: drag.$2, nodeId: hit.id));
          }
        }
      }
      setState(() => _interacting = false);
      return;
    }
    if (_moving) {
      _moving = false;
      ed.snapSelection();
      // tek düğüm başka bir düğümün üstüne bırakıldıysa birleştir (AG-033)
      if (ed.selNodes.length == 1) {
        final id = ed.selNodes.first;
        final n = net.node(id)!;
        final p = _x.nodeAt(n);
        for (final o in net.nodes) {
          // izometrikte farklı kottaki düğümler ekranda üst üste düşebilir: birleştirme
          if (net.view.iso && (o.elev - n.elev).abs() > 1e-6) continue;
          if (o.id != id && (_x.nodeAt(o) - p).distance < 12) {
            net.mergeNodes(o.id, id);
            ed.selNodes
              ..clear()
              ..add(o.id);
            break;
          }
        }
      }
      ed.endLive();
    } else if (_box != null) {
      final add = HardwareKeyboard.instance.isShiftPressed;
      if (net.view.iso) {
        final x = _x, box = _box!;
        ed.selectWhere((n) => box.contains(x.nodeAt(n)), add: add);
      } else {
        final a = _x.toWorld(_box!.topLeft), b = _x.toWorld(_box!.bottomRight);
        ed.selectRect(Rect.fromPoints(a, b), add: add);
      }
    } else {
      widget.ed.onChanged?.call(); // görünüm değişti → kaydet
    }
    _boxStart = null;
    setState(() {
      _box = null;
      _interacting = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, c) {
      _size = c.biggest;
      final area = Listener(
        onPointerDown: (e) {
          _pointers++;
          _downAt = e.localPosition;
          _setHover(null);
        },
        onPointerUp: (_) => _pointers = math.max(0, _pointers - 1),
        onPointerCancel: (_) => _pointers = math.max(0, _pointers - 1),
        onPointerHover: (e) {
          if (ed.tool == NetTool.pipe && ed.pipeStart != null) setState(() => _cursor = e.localPosition);
          if (e.kind == PointerDeviceKind.mouse) {
            _setHover(hitTest(net, _x, e.localPosition, tol: 10), e.localPosition);
          }
        },
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            _setHover(null);
            _zoomAt(e.localPosition, math.pow(1.0015, -e.scrollDelta.dy).toDouble());
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tap(d.localPosition),
          onLongPressStart: (d) => widget.onLongPress?.call(d.globalPosition, hitTest(net, _x, d.localPosition)),
          onSecondaryTapUp: (d) => widget.onLongPress?.call(d.globalPosition, hitTest(net, _x, d.localPosition)),
          onScaleStart: _onScaleStart,
          onScaleUpdate: _onScaleUpdate,
          onScaleEnd: _onScaleEnd,
          child: CustomPaint(
            size: Size.infinite,
            isComplex: true,
            willChange: _interacting,
            painter: NetPainter(ed, cs,
                tr: T.of(context).isTr,
                interacting: _interacting,
                cursor: _cursor,
                box: _box,
                bg: widget.background,
                handles: _editable && ed.tool == NetTool.select,
                endDrag: _endDrag,
                dir: Directionality.of(context)),
          ),
        ),
      );
      final h = _hover;
      final info = h == null ? null : netHoverInfo(T.of(context), settingsOf(context), ed, h);
      return MouseRegion(
        onExit: (_) => _setHover(null),
        child: Stack(children: [
          Positioned.fill(child: area),
          if (info != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomSingleChildLayout(delegate: NetHoverLayout(_hoverAt), child: NetHoverCard(info: info)),
              ),
            ),
        ]),
      );
    });
  }
}

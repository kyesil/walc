/// Teknik izometri: tek çizgi boru, boruya paralel ölçüler, izometrik düzlemde çizilen
/// semboller, malzeme listesi numaraları, uç notları ve kuzey oku. Ölçeksizdir.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/fitting_snapshot.dart';
import '../core/model.dart';
import 'common.dart';
import 'friction_units.dart';
import 'iso_bom.dart';
import 'iso_shapes.dart';
import 'iso_view.dart';

Offset _unit(Offset o) => o.distance < 1e-6 ? const Offset(1, 0) : o / o.distance;

const _axes = [Vec3(0, 0, 1), Vec3(1, 0, 0), Vec3(0, 1, 0)];

class TechIso {
  final Canvas canvas;
  final Size size;
  final IsoLayout l;
  final ColorScheme cs;
  final TextStyle base;
  final T t;
  final FrictionUnits u;
  final Bom bom;

  /// Yazı ölçeği (yakınlaştırınca yazı ekranda aynı boyda kalır).
  final double ls;
  final Color? Function(int row) valueColor;
  final String? selectedId;

  /// Dolu alanlar; değer etiketleri de buna bakar.
  final List<Rect> placed;
  TechIso(this.canvas, this.size, this.l, this.cs, this.base, this.t, this.u, this.bom, this.ls,
      this.valueColor, this.selectedId, this.placed);

  Color get _ink => cs.onSurface;

  /// Sembol yarı boyu (px).
  double get _z => (l.scale * 0.2).clamp(5.5, 11.5);

  Paint _pen(double w, [Color? c]) => Paint()
    ..color = c ?? _ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  Offset _dir(Vec3 d) => _unit(isoProject(d));

  /// Boruya dik izometrik eksen (yatayda düşey, düşeyde X).
  Vec3 _perp(Vec3 d) {
    var best = _axes.first;
    var m = 2.0;
    for (final a in _axes) {
      final v = a.dot(d).abs();
      if (v < m - 0.05) {
        m = v;
        best = a;
      }
    }
    return best;
  }

  TextPainter _tp(String s, double fs, Color c, {bool bold = false, TextAlign align = TextAlign.left}) => TextPainter(
      text: TextSpan(
          text: s,
          style: base.copyWith(
              fontSize: fs * ls,
              height: 1.2,
              letterSpacing: 0,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: c,
              fontFeatures: const [FontFeature.tabularFigures()])),
      textAlign: align,
      textDirection: TextDirection.ltr)
    ..layout();

  bool _free(Rect r) => !placed.any((p) => p.overlaps(r));

  /// Verilen alandan geçen boru sayısı.
  int _crossings(Rect r) {
    var n = 0;
    for (final s in l.segs) {
      final b = s.stub != null && (s.b - s.a).distance < 1 ? s.stub! : s.b;
      final steps = math.max(1, ((b - s.a).distance / 6).ceil());
      for (var i = 0; i <= steps; i++) {
        if (r.contains(Offset.lerp(s.a, b, i / steps)!)) {
          n++;
          break;
        }
      }
    }
    return n;
  }

  bool _inside(Rect r) => r.left >= 2 && r.top >= 2 && r.right <= size.width - 2 && r.bottom <= size.height - 2;

  double _cost(Rect r) => (_free(r) ? 0 : 6) + _crossings(r) * 4 + (_inside(r) ? 0 : 5);

  void paint() {
    _pipes();
    for (final (i, s) in l.segs.indexed) {
      _symbol(i, s);
    }
    _northArrow();
    _dimensions();
    _ends();
    _balloons();
  }

  // --------------------------------------------------------- boru, dirsek --

  double _w(int i) => (1.9 + l.segs[i].row.spec.idMm / 220).clamp(2.0, 3.6) * (valueColor(i) == null ? 1 : 1.5);

  Color _c(int i) => l.segs[i].row.el.id == selectedId ? cs.secondary : (valueColor(i) ?? _ink);

  /// Dirsekte boruların köşeden kesildiği boy (px).
  double _bend(int i) {
    final s = l.segs[i];
    if (s.row.el.type != 'elbow' || s.row.el.kind == 'mitre') return 0;
    double near(int k) => k < 0 ? 0 : (l.segs[k].b - l.segs[k].a).distance;
    final m = math.min(near(s.prev), near(s.next));
    return math.min(m * 0.35, (s.row.el.kind == 'lr' ? 1.5 : 1.0) * _z);
  }

  void _pipes() {
    for (final (i, s) in l.segs.indexed) {
      final pen = _pen(_w(i), _c(i));
      final type = s.row.el.type;
      if (type == 'elbow') {
        final b = _bend(i);
        final p = s.a - _dir(s.row.dirIn) * b, q = s.a + _dir(s.row.dirOut) * b;
        if (b > 0) {
          canvas.drawPath(
              Path()
                ..moveTo(p.dx, p.dy)
                ..quadraticBezierTo(s.a.dx, s.a.dy, q.dx, q.dy),
              pen);
        }
        if (s.row.el.kind == 'std') {
          _tick(p, s.row.dirIn, _z * 0.45);
          _tick(q, s.row.dirOut, _z * 0.45);
        } else {
          _weld(p);
          if (b > 0) _weld(q);
        }
        continue;
      }
      if (s.stub != null) canvas.drawLine(s.a, s.stub!, pen);
      if ((s.b - s.a).distance < 1) continue;
      final d = _unit(s.b - s.a);
      final a = s.a + d * (s.prev >= 0 ? _bend(s.prev) : 0), b = s.b - d * (s.next >= 0 ? _bend(s.next) : 0);
      if (type != 'reducer') canvas.drawLine(a, b, pen);
      // akış yönü
      if (type == 'pipe' && (b - a).distance > 46) {
        final c = Offset.lerp(a, b, 0.72)!;
        final n = Offset(-d.dy, d.dx);
        canvas.drawPath(
            Path()..addPolygon([c + d * 5, c - d * 4 + n * 3.6, c - d * 4 - n * 3.6], true),
            Paint()..color = _c(i));
      }
    }
  }

  void _weld(Offset p) => canvas.drawCircle(p, 2.4, Paint()..color = _ink);

  void _tick(Offset p, Vec3 d, double half, [double w = 1.8]) {
    final v = _dir(_perp(d));
    canvas.drawLine(p - v * half, p + v * half, _pen(w));
  }

  // ------------------------------------------------------------- semboller --

  void _symbol(int i, IsoSeg s) {
    final e = s.row.el;
    final ink = e.id == selectedId ? cs.secondary : _ink;
    final d = s.row.dirIn;
    final du = _dir(d), v = _dir(_perp(d));
    final z = _z;
    final pen = _pen(1.5, ink);
    final bg = Paint()..color = cs.surfaceContainerLowest;
    final fill = Paint()..color = ink;
    void block(Offset c, double r) => placed.add(Rect.fromCircle(center: c, radius: r));

    if (e.type == 'pipe' || e.type == 'elbow') return;
    if (e.type == 'tee') {
      final out = e.kind == 'branch' ? s.row.dirOut : (s.row.side?.dirOut ?? d);
      _weld(s.a - du * z);
      _weld(s.a + du * z);
      _weld(s.a + _dir(out) * z);
      if (s.stub != null && s.row.qDraw <= 0) _tick(s.stub!, out, z * 0.75, 2.6); // kör kapalı ağız
      block(s.a, z * 0.8);
      return;
    }
    if ((s.b - s.a).distance < 1) return;
    final c = s.mid;
    Offset at(double a, double b) => c + du * (z * a) + v * (z * b);
    void shape(List<Offset> pts, {bool solid = false}) {
      final p = Path()..addPolygon(pts, true);
      canvas.drawPath(p, solid ? fill : bg);
      canvas.drawPath(p, pen);
    }

    if (e.type == 'reducer') {
      final shrink = s.row.specOut.idMm < s.row.spec.idMm;
      final h1 = shrink ? 0.75 : 0.35, h2 = shrink ? 0.35 : 0.75;
      canvas.drawLine(s.a, at(-1, 0), _pen(_w(i), _c(i)));
      canvas.drawLine(at(1, 0), s.b, _pen(_w(i), _c(i)));
      shape([at(-1, h1), at(1, h2), at(1, -h2), at(-1, -h1)]);
      block(c, z);
      return;
    }

    void flanges([double a = 1.25]) {
      for (final sgn in [-1.0, 1.0]) {
        canvas.drawLine(at(sgn * a, 0.75), at(sgn * a, -0.75), pen);
        canvas.drawLine(at(sgn * (a + 0.3), 0.75), at(sgn * (a + 0.3), -0.75), pen);
      }
    }

    void bowtie({bool solidOut = false}) {
      shape([at(-1.25, 0.65), c, at(-1.25, -0.65)]);
      shape([at(1.25, 0.65), c, at(1.25, -0.65)], solid: solidOut);
    }

    void stem([double h = 1.6]) {
      canvas.drawLine(c, at(0, h), pen);
      canvas.drawLine(at(-0.6, h), at(0.6, h), _pen(2.2, ink));
    }

    block(c, z * 1.3);
    final glyph =
        e.type == 'custom' ? fittingGlyphId(e.rec?['sym'] as String?, e.rec?['group'] as String?) : e.fit;
    if (glyph == null) {
      shape([at(-1, 0.75), at(1, 0.75), at(1, -0.75), at(-1, -0.75)]);
      return;
    }
    switch (fitById(glyph).sym) {
      case 'valve':
        bowtie();
        stem();
        flanges();
      case 'ball':
        bowtie();
        canvas.drawCircle(c, z * 0.42, bg);
        canvas.drawCircle(c, z * 0.42, pen);
        canvas.drawLine(at(0, 0.42), at(0, 1.3), pen);
        canvas.drawLine(at(0, 1.3), at(1.1, 1.3), _pen(2.2, ink));
        flanges();
      case 'globe':
        bowtie();
        canvas.drawCircle(c, z * 0.42, fill);
        stem();
        flanges();
      case 'butterfly':
        shape([at(-0.35, 0.85), at(0.35, 0.85), at(0.35, -0.85), at(-0.35, -0.85)]);
        canvas.drawLine(at(-0.35, -0.75), at(0.35, 0.75), pen);
        stem();
        flanges(0.7);
      case 'check':
        bowtie(solidOut: true);
        flanges();
      case 'strainer':
        canvas.drawLine(at(-0.2, 0), at(0.8, -1.3), _pen(3.2, ink));
        canvas.drawLine(at(0.45, -1.55), at(1.15, -1.05), pen);
        flanges();
      case 'meter':
        canvas.drawCircle(c, z, bg);
        canvas.drawCircle(c, z, pen);
        final tp = _tp('F', 11, ink, bold: true);
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
        flanges();
      case 'entrance' || 'exit':
        final p = fitById(glyph).sym == 'entrance' ? s.a : s.b;
        final o = fitById(glyph).sym == 'entrance' ? -du : du;
        canvas.drawLine(p - v * (z * 1.8), p + v * (z * 1.8), _pen(2.4, ink));
        for (var k = -3; k <= 3; k++) {
          final q = p + v * (z * 0.55 * k);
          canvas.drawLine(q, q + o * (z * 0.5) + v * (z * 0.35), _pen(1, ink));
        }
      default: // bağlantı parçası
        flanges(0.3);
    }
  }

  // --------------------------------------------------------------- ölçüler --

  void _dimensions() {
    var cx = 0.0, cy = 0.0;
    for (final s in l.segs) {
      cx += s.mid.dx;
      cy += s.mid.dy;
    }
    final centre = Offset(cx, cy) / l.segs.length.toDouble();
    // aynı doğrultuda art arda gelen elemanlar tek ölçü zinciridir
    for (final e in l.ends) {
      final first = e.line.first, end = first + e.line.rows.length;
      var i = first;
      while (i < end) {
        final d = l.segs[i].row.dirIn;
        var k = i;
        while (k < end && (l.segs[k].row.dirIn - d).length < 1e-6) {
          k++;
        }
        final pipes = [
          for (var n = i; n < k; n++)
            if (l.segs[n].row.el.type == 'pipe' && l.segs[n].row.len > 0) n
        ];
        if (pipes.isNotEmpty) _chain(pipes, d, centre);
        i = k;
      }
    }
  }

  void _chain(List<int> pipes, Vec3 d, Offset centre) {
    final du = _dir(d);
    final total = pipes.length > 1;
    final texts = {
      for (final i in pipes) i: _tp(l.segs[i].label ?? '', 11.5, _ink),
    };
    var best = (_dir(_perp(d)), 24.0);
    var bestCost = double.infinity;
    for (final ax in _axes) {
      if (ax.dot(d).abs() > 0.1) continue;
      for (final sgn in [1.0, -1.0]) {
        final v = _dir(ax) * sgn;
        for (final off in [24.0, 40.0, 58.0]) {
          var c = off / 24;
          for (final i in pipes) {
            final s = l.segs[i];
            for (final r in _boxes(s.mid + v * off, du, texts[i]!)) {
              c += _cost(r);
            }
          }
          final mid = (l.segs[pipes.first].a + l.segs[pipes.last].b) / 2;
          if ((mid + v * off - centre).distance < (mid - centre).distance) c += 1.5;
          if (c < bestCost) {
            bestCost = c;
            best = (v, off);
          }
        }
      }
    }
    final (v, off) = best;
    for (final i in pipes) {
      _dim(l.segs[i].a, l.segs[i].b, v, off, texts[i]!);
    }
    if (total) {
      final sum = pipes.fold(0.0, (a, i) => a + l.segs[i].row.len);
      _dim(l.segs[pipes.first].a, l.segs[pipes.last].b, v, off + 20,
          _tp('Σ ${u.trimU(t, 'length', sum)}', 11.5, _ink, bold: true));
    }
  }

  /// Eğik yazının kapladığı alan, küçük karelerle.
  Iterable<Rect> _boxes(Offset c, Offset du, TextPainter tp) sync* {
    final n = math.max(1, (tp.width / tp.height).ceil());
    for (var i = 0; i < n; i++) {
      final f = n == 1 ? 0.0 : (i / (n - 1) - 0.5) * (tp.width - tp.height);
      yield Rect.fromCircle(center: c + du * f, radius: tp.height / 2);
    }
  }

  void _dim(Offset a, Offset b, Offset v, double off, TextPainter tp) {
    final thin = _pen(0.9, _ink.withValues(alpha: 0.75));
    final p = a + v * off, q = b + v * off;
    final d = _unit(q - p);
    canvas.drawLine(a + v * 6, p + v * 4, thin);
    canvas.drawLine(b + v * 6, q + v * 4, thin);
    canvas.drawLine(p, q, thin);
    // oklar; dar ölçüde dışarıdan içeri bakar
    final inside = (q - p).distance > 22;
    void arrow(Offset tip, Offset dir) {
      final n = Offset(-dir.dy, dir.dx);
      canvas.drawPath(Path()..addPolygon([tip, tip - dir * 7 + n * 2.2, tip - dir * 7 - n * 2.2], true),
          Paint()..color = _ink);
    }

    arrow(p, inside ? -d : d);
    arrow(q, inside ? d : -d);
    final c = (p + q) / 2;
    var ang = math.atan2(d.dy, d.dx);
    if (ang > math.pi / 2 - 1e-6) ang -= math.pi;
    if (ang <= -math.pi / 2 - 1e-6) ang += math.pi;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(ang);
    canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: tp.width + 6 * ls, height: tp.height),
        Paint()..color = cs.surfaceContainerLowest);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
    placed.addAll(_boxes(c, d, tp));
  }

  // ------------------------------------------------------------- uç notları --

  void _ends() {
    if (l.segs.isEmpty) return;
    final first = l.segs.first.row;
    String el(double z) =>
        'EL ${z.abs() < 0.0005 ? '±' : (z > 0 ? '+' : '−')}${u.nu(t, 'elevation', z.abs())}';
    String q(double flow, PipeSpec s) => '${u.trimFlow(t, flow)} · ${s.short}';
    _tick(l.start, first.dirIn, _z * 0.9, 2.2);
    _note(l.start, -_dir(first.dirIn), t('Hat başı', 'Start'), [el(0), q(first.qIn, first.spec)], cs.tertiary);
    final branched = l.ends.length > 1;
    for (final e in l.ends) {
      final crit = e.line.index == l.critical;
      final d = _dir(e.line.endDir);
      final n = Offset(-d.dy, d.dx);
      final color = crit ? cs.tertiary : _ink;
      final tip = e.at + d * 15;
      canvas.drawPath(
          Path()..addPolygon([tip, e.at + d * 4 + n * 5, e.at + d * 4 - n * 5], true), Paint()..color = color);
      final name = !branched
          ? t('Hat sonu', 'End')
          : crit
              ? '${lineLabel(t, e.line.index)} · ${t('kritik', 'critical')}'
              : lineLabel(t, e.line.index);
      _note(tip, d, name, [el(e.line.hStatic), q(e.line.qOut, e.line.endSpec)], color);
    }
    for (final s in l.segs) {
      if (s.stub == null || s.row.qDraw <= 0) continue;
      _note(s.stub!, _unit(s.stub! - s.a), t('Çekiş', 'Draw-off'), [u.trimFlow(t, s.row.qDraw)], _ink);
    }
  }

  void _note(Offset p, Offset d, String title, List<String> lines, Color color) {
    final a = _tp(title, 11.5, color, bold: true), b = _tp(lines.join('\n'), 11, _ink);
    final w = math.max(a.width, b.width) + 8 * ls, h = a.height + b.height + 4 * ls;
    Rect? best;
    var bestCost = double.infinity;
    for (final turn in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6]) {
      final v = Offset(d.dx * math.cos(turn) - d.dy * math.sin(turn), d.dx * math.sin(turn) + d.dy * math.cos(turn));
      for (final gap in [8.0, 24.0, 44.0]) {
        // kutunun kenarı uca [gap] kadar uzak
        final reach = math.min(v.dx.abs() < 1e-6 ? 1e9 : w / 2 / v.dx.abs(), v.dy.abs() < 1e-6 ? 1e9 : h / 2 / v.dy.abs());
        var r = Rect.fromCenter(center: p + v * (gap + reach), width: w, height: h);
        r = r.shift(Offset(
            r.left < 2 ? 2 - r.left : math.min(0, size.width - 2 - r.right),
            r.top < 2 ? 2 - r.top : math.min(0, size.height - 2 - r.bottom)));
        final c = _cost(r) + turn.abs() + gap / 30;
        if (c < bestCost) {
          bestCost = c;
          best = r;
        }
      }
    }
    final r = best!;
    placed.add(r);
    canvas.drawRect(r, Paint()..color = cs.surfaceContainerLowest.withValues(alpha: 0.9));
    a.paint(canvas, r.topLeft + Offset(4 * ls, 2 * ls));
    b.paint(canvas, r.topLeft + Offset(4 * ls, 2 * ls + a.height));
  }

  // --------------------------------------------------------------- balonlar --

  void _balloons() {
    final shown = <int>{};
    for (final (i, s) in l.segs.indexed) {
      final no = i < bom.ofRow.length ? bom.ofRow[i] : 0;
      if (no == 0) continue;
      final from = s.row.el.type == 'pipe' ? Offset.lerp(s.a, s.b, 0.3)! : s.mid;
      final tp = _tp('$no', 10.5, _ink, bold: true);
      final rad = math.max(tp.width / 2 + 3.5 * ls, 8.5 * ls);
      Offset? best;
      var bestCost = double.infinity;
      for (final dist in [24.0, 34.0, 48.0, 64.0]) {
        for (var k = 0; k < 12; k++) {
          final a = k * math.pi / 6 + math.pi / 12;
          final c = from + Offset(math.cos(a), math.sin(a)) * dist;
          final cost = _cost(Rect.fromCircle(center: c, radius: rad + 1.5)) + dist / 40;
          if (cost < bestCost) {
            bestCost = cost;
            best = c;
          }
        }
      }
      // yer yoksa ve numara başka yerde yazıyorsa atlanır
      if (bestCost > 4 && shown.contains(no)) continue;
      shown.add(no);
      final c = best!;
      final d = _unit(c - from);
      canvas.drawLine(from + d * 3, c - d * rad, _pen(0.8, _ink.withValues(alpha: 0.7)));
      canvas.drawCircle(from + d * 3, 1.6, Paint()..color = _ink);
      canvas.drawCircle(c, rad, Paint()..color = cs.surfaceContainerLowest);
      canvas.drawCircle(c, rad, _pen(1.2));
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      placed.add(Rect.fromCircle(center: c, radius: rad));
    }
  }

  // -------------------------------------------------------------- kuzey oku --

  /// Kuzey = Y+ yönü.
  void _northArrow() {
    final c = Offset(92, size.height - 34);
    final d = _dir(const Vec3(0, 1, 0)), n = Offset(-d.dy, d.dx);
    canvas.drawCircle(c, 13, _pen(1.1));
    canvas.drawPath(Path()..addPolygon([c + d * 19, c - d * 11 + n * 6, c - d * 6], true), Paint()..color = _ink);
    canvas.drawPath(Path()..addPolygon([c + d * 19, c - d * 11 - n * 6, c - d * 6], true), _pen(1.1));
    final tp = _tp(t('K', 'N'), 12, _ink, bold: true);
    tp.paint(canvas, c + d * 27 - Offset(tp.width / 2, tp.height / 2));
    placed.add(Rect.fromLTRB(0, size.height - 66, 116, size.height));
  }
}

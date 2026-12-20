/// Isometric illustration kernel and the equipment shape family of the
/// friction module (pipes, elbows, tees, reducers, valves, check valves,
/// strainers, joints, meters, tank connections …).
///
/// Everything is vector, drawn with a tiny shaded 3D kernel: primitives live
/// in 3D, are projected with the same isometric projection as the line
/// drawing and lit by one light (upper left, from above). Tones derive from a
/// material base colour, so the family is coherent at 24 px and at 200 px and
/// in both themes.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/fitting_snapshot.dart';
import '../core/model.dart';

// ---------------------------------------------------------------- kernel ---

const _c30 = 0.8660254;

/// Screen length of a unit radius after projection (isometric drawing scale).
const isoRadiusScale = 1.2247449;

/// Isometric projection used by the line drawing (x right-up, y left-up, z up).
Offset isoProject(Vec3 v) => Offset((v.x - v.y) * _c30, -(v.x + v.y) * 0.5 - v.z);

Vec3 _cross(Vec3 a, Vec3 b) =>
    Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);

/// Direction towards the viewer.
const _view = Vec3(-0.5773503, -0.5773503, 0.5773503);
final _light = const Vec3(-0.45, -0.15, 1).unit;
final _half = (_light + _view).unit;
const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

/// Surface material: a base colour plus gloss; tones are derived from it.
class IsoMat {
  final Color base;
  final double gloss;

  /// Longitudinal stripe colour (e.g. blue stripe on black HDPE).
  final Color? stripe;

  /// Inner lining seen at a cut end (e.g. cement lining).
  final Color? lining;

  const IsoMat(this.base, {this.gloss = 0.2, this.stripe, this.lining});

  /// Lit tone of a surface with unit normal [n].
  Color tone(Vec3 n) {
    final d = math.max(0.0, n.dot(_light));
    final i = 0.3 + 0.7 * d;
    final dark = Color.lerp(base, _black, 0.55)!;
    final light = Color.lerp(base, _white, 0.45)!;
    var c = i < 0.62
        ? Color.lerp(dark, base, i / 0.62)!
        : Color.lerp(base, light, (i - 0.62) / 0.38)!;
    if (gloss > 0) {
      final s = math.pow(math.max(0.0, n.dot(_half)), 28).toDouble();
      c = Color.lerp(c, _white, (gloss * s).clamp(0.0, 0.85))!;
    }
    return c;
  }

  IsoMat tinted(Color c, double t) =>
      IsoMat(Color.lerp(base, c, t)!, gloss: gloss, stripe: stripe, lining: lining);
}

/// Theme-derived colours of the illustration family.
class IsoPalette {
  final bool dark;
  final Color outline;
  final Color interior;
  final Color selection;
  final IsoMat body; // cast valve / fitting bodies (epoxy coated)
  final IsoMat operator; // handwheels, levers
  final IsoMat steel; // stems, bolts, stainless parts
  final IsoMat zinc; // plated flanges, tie rods
  final IsoMat brass;
  final IsoMat rubber;
  final IsoMat dial; // meter dial face / glass
  final IsoMat head; // instrument housings
  final IsoMat wall; // tank wall (concrete)
  final Color screen;
  final Color signal;
  final Color water;

  const IsoPalette._({
    required this.dark,
    required this.outline,
    required this.interior,
    required this.selection,
    required this.body,
    required this.operator,
    required this.steel,
    required this.zinc,
    required this.brass,
    required this.rubber,
    required this.dial,
    required this.head,
    required this.wall,
    required this.screen,
    required this.signal,
    required this.water,
  });

  factory IsoPalette.of(ColorScheme cs) {
    final dark = cs.brightness == Brightness.dark;
    final hue = HSLColor.fromColor(cs.secondary).hue;
    Color hsl(double h, double s, double l) => HSLColor.fromAHSL(1, h, s, l).toColor();
    return IsoPalette._(
      dark: dark,
      outline: dark ? const Color(0x8CA9B9CE) : const Color(0xC0142030),
      interior: dark ? const Color(0xFF05080D) : const Color(0xFF151B24),
      selection: cs.secondary,
      body: IsoMat(hsl(hue, 0.52, dark ? 0.52 : 0.42), gloss: 0.35),
      operator: IsoMat(hsl(28, 0.82, dark ? 0.58 : 0.52), gloss: 0.3),
      steel: const IsoMat(Color(0xFFB5C0CB), gloss: 0.7),
      zinc: const IsoMat(Color(0xFF9EABB8), gloss: 0.45),
      brass: const IsoMat(Color(0xFFC49A3C), gloss: 0.55),
      rubber: IsoMat(dark ? const Color(0xFF3A4049) : const Color(0xFF2B3036), gloss: 0.12),
      dial: IsoMat(dark ? const Color(0xFFDCE5EE) : const Color(0xFFF2F6F9), gloss: 0.5),
      head: IsoMat(dark ? const Color(0xFFC9D2DC) : const Color(0xFFD9E0E7), gloss: 0.25),
      wall: IsoMat(dark ? const Color(0xFF9C978E) : const Color(0xFFB9B3A8), gloss: 0),
      screen: const Color(0xFF15222E),
      signal: const Color(0xFF3DDC97),
      water: dark ? const Color(0xFF5DA9F0) : const Color(0xFF3B8DE0),
    );
  }

  String get key => '${dark ? 'd' : 'l'}${body.base.toARGB32()}';
}

/// Material of a pipe series (catalogue id) — the pipe "skin" colours.
IsoMat pipeMat(String series) => switch (series) {
      'steel_sch40' || 'steel_sch80' || 'steel_en10255' =>
        const IsoMat(Color(0xFF5E6975), gloss: 0.3),
      'galv_en10255' => const IsoMat(Color(0xFFA7B2BC), gloss: 0.4),
      'ss_sch10s' => const IsoMat(Color(0xFFC6CFD8), gloss: 0.75),
      'hdpe_sdr11' || 'hdpe_sdr17' || 'hdpe_sdr26' =>
        const IsoMat(Color(0xFF2E333A), gloss: 0.18, stripe: Color(0xFF2F7FE6)),
      'pvc_pn10' || 'pvc_pn16' => const IsoMat(Color(0xFF8F979F), gloss: 0.22),
      'ppr_pn20' || 'ppr_pn10' => const IsoMat(Color(0xFF5E9C58), gloss: 0.22),
      'pex_sdr74' => const IsoMat(Color(0xFFC9524A), gloss: 0.25),
      'copper_en1057' => const IsoMat(Color(0xFFC57A43), gloss: 0.65),
      'di_k9' => const IsoMat(Color(0xFF34465C), gloss: 0.2, lining: Color(0xFFB9BEC4)),
      'ci' => const IsoMat(Color(0xFF70503C), gloss: 0.05),
      'ac' => const IsoMat(Color(0xFFB4B6AF), gloss: 0),
      'grp' => const IsoMat(Color(0xFFC6A24C), gloss: 0.3),
      'concrete' => const IsoMat(Color(0xFFA9A398), gloss: 0, lining: Color(0xFF8E887E)),
      _ => const IsoMat(Color(0xFF7A8795), gloss: 0.3),
    };

/// Projection of world coordinates to the screen: `o + isoProject(v)·k`.
class IsoProjection {
  final double k;
  final Offset o;
  const IsoProjection(this.k, this.o);
  Offset call(Vec3 v) => o + isoProject(v) * k;
  Offset vec(Vec3 v) => isoProject(v) * k;
}

/// End treatment of a cylinder.
enum IsoCap {
  /// nothing (continued by a neighbour with the same axis)
  none,

  /// joint to a neighbour at an angle: fill the round end, no outline
  joint,

  /// closed face (flange, cap, body end)
  closed,

  /// open pipe end: wall ring + dark bore
  open,
}

class _Ctx {
  final IsoPalette pal;
  final double sw; // outline width px
  final bool outline;
  const _Ctx(this.pal, this.sw, this.outline);

  Paint get line => Paint()
    ..color = pal.outline
    ..style = PaintingStyle.stroke
    ..strokeWidth = sw
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
}

abstract class _Op {
  double bias = 0;
  double get depth;
  void bounds(List<Offset> out, IsoProjection pr);
  void draw(Canvas c, IsoProjection pr, _Ctx x);
}

Path _ellipse(Offset c, Offset a, Offset b) {
  final m = Float64List(16)
    ..[0] = a.dx
    ..[1] = a.dy
    ..[4] = b.dx
    ..[5] = b.dy
    ..[10] = 1
    ..[12] = c.dx
    ..[13] = c.dy
    ..[15] = 1;
  return (Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 1))).transform(m);
}

(Vec3, Vec3) _basis(Vec3 d) {
  final h = d.z.abs() < 0.9 ? const Vec3(0, 0, 1) : const Vec3(1, 0, 0);
  final e1 = _cross(d, h).unit;
  return (e1, _cross(d, e1));
}

double _dot2(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

/// Cylinder or cone from [a] to [b].
class _Cyl extends _Op {
  final Vec3 a, b;
  final double ra, rb;
  final IsoMat m;
  final IsoCap capA, capB;
  final double bore; // inner/outer ratio for open ends
  final int bolts;
  final bool stroke;

  /// Normals of oblique cut planes through [a] / [b] (mitres, bend slices).
  final Vec3? cutA, cutB;
  _Cyl(this.a, this.b, this.ra, this.rb, this.m,
      {this.capA = IsoCap.closed,
      this.capB = IsoCap.closed,
      this.bore = 0.78,
      this.bolts = 0,
      this.stroke = true,
      this.cutA,
      this.cutB});

  @override
  double get depth => ((a + b) * 0.5).dot(_view) + bias;

  @override
  void bounds(List<Offset> out, IsoProjection pr) {
    final d = (b - a).length < 1e-9 ? const Vec3(1, 0, 0) : (b - a).unit;
    final (e1, e2) = _basis(d);
    for (final (c, r) in [(a, ra), (b, rb)]) {
      for (var i = 0; i < 8; i++) {
        final t = i * math.pi / 4;
        out.add(pr(c + (e1 * math.cos(t) + e2 * math.sin(t)) * r));
      }
    }
  }

  @override
  void draw(Canvas c, IsoProjection pr, _Ctx x) {
    final d3 = b - a;
    final len = d3.length;
    final d = len < 1e-9 ? const Vec3(1, 0, 0) : d3 * (1 / len);
    final (e1, e2) = _basis(d);
    final ua = pr.vec(e1), ub = pr.vec(e2);
    final pa = pr(a), pb = pr(b);
    final facing = d.dot(_view);
    final ax = pb - pa;
    Path ell(Offset ctr, double r) => _ellipse(ctr, ua * r, ub * r);
    // end ellipse vectors (radius included), tilted by an oblique cut
    (Offset, Offset) endVecs(double r, Vec3? cut) {
      if (cut == null) return (ua * r, ub * r);
      final dn = d.dot(cut);
      if (dn.abs() < 0.2) return (ua * r, ub * r);
      return (pr.vec(e1 * r + d * (-e1.dot(cut) * r / dn)),
          pr.vec(e2 * r + d * (-e2.dot(cut) * r / dn)));
    }

    final (aA, aB) = endVecs(ra, cutA);
    final (bA, bB) = endVecs(rb, cutB);

    void face(Offset ctr, double r, Vec3 n, IsoCap cap) {
      if (cap == IsoCap.none) return;
      final p = ell(ctr, r);
      if (cap == IsoCap.joint) return; // handled with the body shader
      c.drawPath(p, Paint()..color = m.tone(n));
      if (cap == IsoCap.open) {
        final inner = ell(ctr, r * bore);
        if (m.lining != null) {
          c.drawPath(inner, Paint()..color = m.lining!);
          c.drawPath(ell(ctr, r * bore * 0.86), Paint()..color = x.pal.interior);
        } else {
          c.drawPath(inner, Paint()..color = x.pal.interior);
        }
        if (x.outline) c.drawPath(inner, x.line..strokeWidth = x.sw * 0.7);
      }
      if (bolts > 0 && cap == IsoCap.closed) {
        final rr = r * 0.8;
        final dot = math.max(0.55, r * pr.k * 0.085);
        final bp = Paint()..color = Color.lerp(m.tone(n), _black, 0.45)!;
        for (var i = 0; i < bolts; i++) {
          final t = (i + 0.5) * 2 * math.pi / bolts;
          final p = ctr + (ua * math.cos(t) + ub * math.sin(t)) * rr;
          c.drawCircle(p, dot, bp);
        }
      }
      if (x.outline) c.drawPath(p, x.line);
    }

    if (ax.distance < 0.35) {
      // looking straight along the axis: only the visible face
      final front = facing >= 0;
      face(front ? pb : pa, math.max(ra, rb), front ? d : d * -1,
          front ? (capB == IsoCap.none ? IsoCap.closed : capB) : capA);
      return;
    }
    final nrm = Offset(-ax.dy, ax.dx) / ax.distance;
    final t = math.atan2(_dot2(nrm, ub), _dot2(nrm, ua));
    final off = ua * math.cos(t) + ub * math.sin(t); // unit radius silhouette
    final offA = aA * math.cos(t) + aB * math.sin(t);
    final offB = bA * math.cos(t) + bB * math.sin(t);
    final s3 = e1 * math.cos(t) + e2 * math.sin(t);
    var nf = _view - d * _view.dot(d);
    nf = nf.length < 1e-6 ? s3 : nf.unit;
    final w = _dot2(off, nrm).abs() * math.max(ra, rb);
    final colors = <Color>[];
    final stops = <double>[];
    for (var i = 0; i <= 8; i++) {
      final th = -math.pi / 2 + math.pi * i / 8;
      colors.add(m.tone(nf * math.cos(th) + s3 * math.sin(th)));
      stops.add((1 + math.sin(th)) / 2);
    }
    final shader = Paint()
      ..shader = ui.Gradient.linear(pa - nrm * w, pa + nrm * w, colors, stops);

    final bHidden = facing <= 0;
    final hidCtr = bHidden ? pb : pa;
    final hidCap = bHidden ? capB : capA;
    final (hA, hB) = bHidden ? (bA, bB) : (aA, aB);
    if (hidCap != IsoCap.none) c.drawPath(_ellipse(hidCtr, hA, hB), shader);
    final body = Path()
      ..moveTo((pa + offA).dx, (pa + offA).dy)
      ..lineTo((pb + offB).dx, (pb + offB).dy)
      ..lineTo((pb - offB).dx, (pb - offB).dy)
      ..lineTo((pa - offA).dx, (pa - offA).dy)
      ..close();
    c.drawPath(body, shader);
    if (capA == IsoCap.none || capB == IsoCap.none) {
      // seal anti-aliasing seams against the neighbour piece
      c.drawPath(
          body,
          Paint()
            ..shader = shader.shader
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8);
    }
    if (m.stripe != null) {
      // stripe on the upper visible side of the pipe
      var best = t, bestL = -2.0;
      for (var i = 0; i < 16; i++) {
        final th = t + i * math.pi / 8;
        final n = e1 * math.cos(th) + e2 * math.sin(th);
        if (n.dot(_view) < 0.35) continue;
        final l = n.dot(_light);
        if (l > bestL) {
          bestL = l;
          best = th;
        }
      }
      final sOff = ua * math.cos(best) + ub * math.sin(best);
      final sp = Paint()
        ..color = m.stripe!
        ..strokeWidth = math.max(0.8, math.min(ra, rb) * pr.k * 0.22)
        ..strokeCap = StrokeCap.butt;
      if (bestL > -2) c.drawLine(pa + sOff * ra, pb + sOff * rb, sp);
    }
    final visCtr = bHidden ? pa : pb, visR = bHidden ? ra : rb;
    final visCap = bHidden ? capA : capB;
    if (visCap == IsoCap.joint) {
      final (vA, vB) = bHidden ? (aA, aB) : (bA, bB);
      c.drawPath(_ellipse(visCtr, vA, vB), shader);
    }
    face(visCtr, visR, bHidden ? d * -1 : d, visCap);

    if (stroke && x.outline) {
      final ln = x.line;
      c.drawLine(pa + offA, pb + offB, ln);
      c.drawLine(pa - offA, pb - offB, ln);
      if (hidCap == IsoCap.closed || hidCap == IsoCap.open) {
        // outer half of the hidden end
        final other = bHidden ? pa : pb;
        final mid = hA * -math.sin(t) + hB * math.cos(t);
        final from = _dot2(mid, other - hidCtr) < 0 ? t : t + math.pi;
        final arc = Path();
        for (var i = 0; i <= 16; i++) {
          final th = from + math.pi * i / 16;
          final p = hidCtr + hA * math.cos(th) + hB * math.sin(th);
          i == 0 ? arc.moveTo(p.dx, p.dy) : arc.lineTo(p.dx, p.dy);
        }
        c.drawPath(arc, ln);
      }
    }
  }
}

/// Regular prism (hex nuts, square bodies).
class _Prism extends _Op {
  final Vec3 a, b;
  final double r;
  final int n;
  final double phase;
  final IsoMat m;
  final Vec3? up;
  _Prism(this.a, this.b, this.r, this.n, this.m, {this.phase = 0, this.up});

  @override
  double get depth => ((a + b) * 0.5).dot(_view) + bias;

  List<Vec3> _ring(Vec3 c) {
    final d = (b - a).unit;
    var (e1, e2) = _basis(d);
    if (up != null) {
      e1 = (up! - d * up!.dot(d)).unit;
      e2 = _cross(d, e1);
    }
    return [
      for (var i = 0; i < n; i++)
        c + (e1 * math.cos(phase + 2 * math.pi * i / n) + e2 * math.sin(phase + 2 * math.pi * i / n)) * r
    ];
  }

  @override
  void bounds(List<Offset> out, IsoProjection pr) {
    out.addAll([for (final p in [..._ring(a), ..._ring(b)]) pr(p)]);
  }

  @override
  void draw(Canvas c, IsoProjection pr, _Ctx x) {
    final ra = _ring(a), rb = _ring(b);
    final d = (b - a).unit;
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      final mid = (ra[i] + ra[j]) * 0.5 - a;
      final nn = mid.unit;
      if (nn.dot(_view) <= 0) continue;
      final p = Path()
        ..moveTo(pr(ra[i]).dx, pr(ra[i]).dy)
        ..lineTo(pr(ra[j]).dx, pr(ra[j]).dy)
        ..lineTo(pr(rb[j]).dx, pr(rb[j]).dy)
        ..lineTo(pr(rb[i]).dx, pr(rb[i]).dy)
        ..close();
      final col = m.tone(nn);
      c.drawPath(p, Paint()..color = col);
      c.drawPath(
          p,
          Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.6);
      if (x.outline) c.drawPath(p, x.line..strokeWidth = x.sw * 0.8);
    }
    final front = d.dot(_view) >= 0;
    final cap = front ? rb : ra;
    final p = Path()..addPolygon([for (final v in cap) pr(v)], true);
    c.drawPath(p, Paint()..color = m.tone(front ? d : d * -1));
    if (x.outline) c.drawPath(p, x.line);
  }
}

/// Box with half-extent vectors.
class _Box extends _Op {
  final Vec3 ctr, ex, ey, ez;
  final IsoMat m;
  _Box(this.ctr, this.ex, this.ey, this.ez, this.m);

  @override
  double get depth => ctr.dot(_view) + bias;

  List<Vec3> get _corners => [
        for (final sx in [-1.0, 1.0])
          for (final sy in [-1.0, 1.0])
            for (final sz in [-1.0, 1.0]) ctr + ex * sx + ey * sy + ez * sz
      ];

  @override
  void bounds(List<Offset> out, IsoProjection pr) =>
      out.addAll([for (final v in _corners) pr(v)]);

  @override
  void draw(Canvas c, IsoProjection pr, _Ctx x) {
    for (final (n, a, b) in [
      (ex, ey, ez),
      (ex * -1, ey, ez),
      (ey, ex, ez),
      (ey * -1, ex, ez),
      (ez, ex, ey),
      (ez * -1, ex, ey),
    ]) {
      final nn = n.unit;
      if (nn.dot(_view) <= 1e-6) continue;
      final f = ctr + n;
      final pts = [f + a + b, f + a - b, f - a - b, f - a + b];
      final p = Path()..addPolygon([for (final v in pts) pr(v)], true);
      final col = m.tone(nn);
      c.drawPath(p, Paint()..color = col);
      c.drawPath(
          p,
          Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.6);
      if (x.outline) c.drawPath(p, x.line..strokeWidth = x.sw * 0.85);
    }
  }
}

class _Sphere extends _Op {
  final Vec3 ctr;
  final double r;
  final IsoMat m;
  _Sphere(this.ctr, this.r, this.m);

  @override
  double get depth => ctr.dot(_view) + bias;

  @override
  void bounds(List<Offset> out, IsoProjection pr) {
    final c = pr(ctr), rr = r * pr.k * isoRadiusScale;
    out.addAll([c + Offset(rr, rr), c - Offset(rr, rr)]);
  }

  @override
  void draw(Canvas c, IsoProjection pr, _Ctx x) {
    final ctrS = pr(ctr), rr = r * pr.k * isoRadiusScale;
    final lDir = isoProject(_light);
    final hl = ctrS + lDir / lDir.distance * rr * 0.42;
    final shadowN = (_light * -1 - _view * (_light * -1).dot(_view)).unit;
    final p = Paint()
      ..shader = ui.Gradient.radial(hl, rr * 1.45, [
        m.tone(_half),
        m.tone((_view + _light * 0.3).unit),
        m.tone((shadowN + _view * 0.4).unit),
        m.tone(shadowN),
      ], [
        0,
        0.35,
        0.78,
        1
      ]);
    c.drawCircle(ctrS, rr, p);
    if (x.outline) c.drawCircle(ctrS, rr, x.line);
  }
}

/// Torus approximated by a stroked ellipse (handwheel rims, bellows rings).
class _Ring extends _Op {
  final Vec3 ctr, axis;
  final double r, tube;
  final IsoMat m;
  _Ring(this.ctr, this.axis, this.r, this.tube, this.m);

  @override
  double get depth => ctr.dot(_view) + bias;

  @override
  void bounds(List<Offset> out, IsoProjection pr) {
    final (e1, e2) = _basis(axis.unit);
    for (var i = 0; i < 8; i++) {
      final t = i * math.pi / 4;
      out.add(pr(ctr + (e1 * math.cos(t) + e2 * math.sin(t)) * (r + tube)));
    }
  }

  @override
  void draw(Canvas c, IsoProjection pr, _Ctx x) {
    final (e1, e2) = _basis(axis.unit);
    final p = _ellipse(pr(ctr), pr.vec(e1) * r, pr.vec(e2) * r);
    final w = 2 * tube * pr.k * isoRadiusScale;
    if (x.outline) {
      c.drawPath(
          p,
          Paint()
            ..color = x.pal.outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = w + 2 * x.sw);
    }
    c.drawPath(
        p,
        Paint()
          ..color = m.tone((_light * -0.2 + _view).unit)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w);
    final l = isoProject(_light);
    c.drawPath(
        p.shift(l / l.distance * w * 0.18),
        Paint()
          ..color = m.tone(_half)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.42);
  }
}

class _Poly extends _Op {
  final List<Vec3> pts;
  final IsoMat? m;
  final Color? color;
  _Poly(this.pts, {this.m, this.color});

  @override
  double get depth => pts.fold(const Vec3(0, 0, 0), (a, b) => a + b).dot(_view) / pts.length + bias;

  @override
  void bounds(List<Offset> out, IsoProjection pr) => out.addAll([for (final v in pts) pr(v)]);

  @override
  void draw(Canvas c, IsoProjection pr, _Ctx x) {
    var n = _cross(pts[1] - pts[0], pts[2] - pts[0]).unit;
    if (n.dot(_view) < 0) n = n * -1;
    final p = Path()..addPolygon([for (final v in pts) pr(v)], true);
    c.drawPath(p, Paint()..color = color ?? m!.tone(n));
    if (x.outline && m != null) c.drawPath(p, x.line..strokeWidth = x.sw * 0.8);
  }
}

class _Seg extends _Op {
  final List<Vec3> pts;
  final double width; // world units
  final Color color;
  _Seg(this.pts, this.width, this.color);

  @override
  double get depth => pts.fold(const Vec3(0, 0, 0), (a, b) => a + b).dot(_view) / pts.length + bias;

  @override
  void bounds(List<Offset> out, IsoProjection pr) => out.addAll([for (final v in pts) pr(v)]);

  @override
  void draw(Canvas c, IsoProjection pr, _Ctx x) {
    final p = Path();
    for (final (i, v) in pts.indexed) {
      final o = pr(v);
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    c.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, width * pr.k)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
  }
}

/// A list of 3D primitives that is projected, depth sorted and painted.
class IsoScene {
  final _ops = <_Op>[];

  bool get isEmpty => _ops.isEmpty;

  /// Straight tube or cone from [a] to [b].
  void tube(Vec3 a, Vec3 b, double r, IsoMat m,
      {double? r2,
      IsoCap capA = IsoCap.closed,
      IsoCap capB = IsoCap.closed,
      int bolts = 0,
      double bore = 0.78,
      bool stroke = true,
      double bias = 0}) {
    _ops.add(_Cyl(a, b, r, r2 ?? r, m,
        capA: capA, capB: capB, bolts: bolts, bore: bore, stroke: stroke)
      ..bias = bias);
  }

  /// Bent tube turning at [corner] from [dIn] to [dOut] with bend radius
  /// [radius] (centre line). Returns the tangent length T used on each leg.
  double bend(Vec3 corner, Vec3 dIn, Vec3 dOut, double r, double radius, IsoMat m,
      {bool mitre = false, double bias = 0}) {
    final cosT = dIn.dot(dOut).clamp(-1.0, 1.0);
    final th = math.acos(cosT);
    if (th < 1e-3) return 0;
    final tanLen = radius * math.tan(th / 2);
    if (mitre) {
      final nb = (dIn + dOut).unit;
      final l1 = _Cyl(corner - dIn * tanLen, corner, r, r, m,
          capA: IsoCap.none, capB: IsoCap.none, cutB: nb);
      final l2 = _Cyl(corner, corner + dOut * tanLen, r, r, m,
          capA: IsoCap.none, capB: IsoCap.none, cutA: nb);
      for (final o in l1.depth < l2.depth ? [l1, l2] : [l2, l1]) {
        _ops.add(o..bias = bias);
      }
      // weld seam: front half of the cut ellipse
      final (e1, e2) = _basis(dIn);
      final dn = dIn.dot(nb);
      final pts = <Vec3>[];
      for (var i = 0; i <= 32; i++) {
        final t = i * 2 * math.pi / 32;
        final n = e1 * math.cos(t) + e2 * math.sin(t);
        if (n.dot(_view) < -0.05) continue;
        pts.add(corner + n * r + dIn * (-n.dot(nb) * r / dn));
      }
      if (pts.length > 1) {
        _ops.add(_Seg(pts, r * 0.1, Color.lerp(m.base, _black, 0.5)!)..bias = bias + 0.6);
      }
      return tanLen;
    }
    final n = (dOut - dIn * cosT).unit;
    final ctr = corner - dIn * tanLen + n * radius;
    final steps = math.max(3, (th / (math.pi / 14)).ceil());
    Vec3 at(double phi) => ctr + (dIn * math.sin(phi) - n * math.cos(phi)) * radius;
    final pts = [for (var i = 0; i <= steps; i++) at(th * i / steps)];
    sweep(pts, r, m, bias: bias);
    return tanLen;
  }

  /// Ball joint (covers a sharp corner between two tubes).
  void joint(Vec3 c, double r, IsoMat m, {double bias = 0}) =>
      _ops.add(_Sphere(c, r, m)..bias = bias);

  /// Tube swept along a polyline, slices joined on bisector planes.
  void sweep(List<Vec3> pts, double r, IsoMat m,
      {double bias = 0, IsoCap capA = IsoCap.none, IsoCap capB = IsoCap.none}) {
    final n = pts.length - 1;
    if (n < 1) return;
    final dirs = [for (var i = 0; i < n; i++) (pts[i + 1] - pts[i]).unit];
    final segs = [
      for (var i = 0; i < n; i++)
        _Cyl(pts[i], pts[i + 1], r, r, m,
            capA: i == 0 ? capA : IsoCap.joint,
            capB: i == n - 1 ? capB : IsoCap.joint,
            cutA: i == 0 ? null : (dirs[i - 1] + dirs[i]).unit,
            cutB: i == n - 1 ? null : (dirs[i] + dirs[i + 1]).unit)
          ..bias = bias
    ];
    segs.sort((a, b) => a.depth.compareTo(b.depth));
    _ops.addAll(segs);
  }

  /// Thin ring marker around a tube (station tick), drawn flat in [color].
  void band(Vec3 ctr, Vec3 axis, double r, double width, Color color) {
    final (e1, e2) = _basis(axis.unit);
    final pts = <Vec3>[];
    for (var i = 0; i <= 32; i++) {
      final t = i * 2 * math.pi / 32;
      pts.add(ctr + (e1 * math.cos(t) + e2 * math.sin(t)) * r);
    }
    _ops.add(_Seg(pts, width, color)..bias = 0.5);
  }

  /// Rough screen bounds of everything in the scene.
  Rect bounds(IsoProjection pr) {
    final pts = <Offset>[];
    for (final o in _ops) {
      o.bounds(pts, pr);
    }
    if (pts.isEmpty) return Rect.zero;
    var r = Rect.fromPoints(pts.first, pts.first);
    for (final p in pts) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r;
  }

  /// Paints the scene; [sort] = painter's algorithm by depth.
  void draw(Canvas canvas, IsoProjection pr, IsoPalette pal,
      {bool sort = true, double? strokeWidth, bool outline = true}) {
    final ops = sort ? ([..._ops]..sort((a, b) => a.depth.compareTo(b.depth))) : _ops;
    final x = _Ctx(pal, strokeWidth ?? (pr.k * 0.045).clamp(0.6, 1.4), outline);
    for (final o in ops) {
      o.draw(canvas, pr, x);
    }
  }
}

// ------------------------------------------------------------- shapes -----

/// What to draw: an element type plus the details that change its look.
class IsoSpec {
  /// pipe | elbow | tee | reducer | fit | custom | flange
  final String kind;

  /// Catalogue id for `fit`.
  final String fit;
  final String variant;

  /// Pipe series id (material colour).
  final String series;
  final int angle;
  final String elbowKind;

  /// Outlet / inlet diameter ratio (reducer) or branch / run ratio (tee).
  final double ratio;

  /// Tee: flow turns into the branch.
  final bool branch;

  /// Large size (butterfly valves get a gearbox).
  final bool big;

  const IsoSpec(this.kind,
      {this.fit = '',
      this.variant = '',
      this.series = 'steel_sch40',
      this.angle = 90,
      this.elbowKind = 'lr',
      this.ratio = 1,
      this.branch = true,
      this.big = false});

  /// Spec of a catalogue fitting.
  factory IsoSpec.fit(String id, {String variant = '', String series = 'steel_sch40', bool big = false}) =>
      IsoSpec('fit', fit: id, variant: variant, series: series, big: big);

  /// Spec of a user fitting: its chosen [symbol], else the default of its [group];
  /// the generic box when there is neither.
  factory IsoSpec.user(String? symbol, String? group,
      {String series = 'steel_sch40', bool big = false}) {
    final id = fittingGlyphId(symbol, group);
    return id == null
        ? IsoSpec('custom', series: series)
        : IsoSpec.fit(id, series: series, big: big);
  }

  /// Spec of a line element; [spec] is the inlet pipe, [out] the outlet pipe.
  factory IsoSpec.el(El e, {PipeSpec? spec, PipeSpec? out}) {
    final s = spec?.series ?? 'steel_sch40';
    final dIn = spec?.idMm ?? 50;
    return switch (e.type) {
      'pipe' => IsoSpec('pipe', series: s),
      'elbow' => IsoSpec('elbow', series: s, angle: e.angle, elbowKind: e.kind),
      'tee' => IsoSpec('tee',
          series: s,
          branch: e.kind == 'branch',
          ratio: e.spec == null || dIn <= 0 ? 1 : (e.spec!.idMm / dIn).clamp(0.3, 1.0)),
      'reducer' => IsoSpec('reducer',
          series: s,
          ratio: e.spec == null || dIn <= 0
              ? (out == null ? 0.65 : (out.idMm / dIn).clamp(0.3, 2.5))
              : (e.spec!.idMm / dIn).clamp(0.3, 2.5)),
      'custom' => IsoSpec.user(e.rec?['sym'] as String?, e.rec?['group'] as String?,
          series: s, big: dIn > 160),
      _ => IsoSpec.fit(e.fit, variant: e.variant, series: s, big: dIn > 160),
    };
  }

  String get key =>
      '$kind|$fit|$variant|$series|$angle|$elbowKind|${ratio.toStringAsFixed(2)}|$branch|$big';
}

/// Local frame: a along the flow, b up, c towards the viewer.
class _F {
  final Vec3 o, u, v, w;
  final double s;
  const _F(this.o, this.u, this.v, this.w, this.s);

  Vec3 p(double a, [double b = 0, double c = 0]) => o + (u * a + v * b + w * c) * s;
  Vec3 dir(double a, double b, double c) => (u * a + v * b + w * c).unit;

  /// Frame for a flow direction [d]: "up" is world up projected, or a
  /// horizontal screen-right axis on vertical runs; front faces the viewer.
  factory _F.along(Vec3 o, Vec3 d, double s) {
    final u = d.unit;
    var v = const Vec3(0, 0, 1) - u * u.z;
    v = v.length < 0.3 ? const Vec3(0.7071068, -0.7071068, 0) : v.unit;
    v = (v - u * v.dot(u)).unit;
    var w = _cross(u, v);
    if (w.dot(_view) < 0) w = w * -1;
    return _F(o, u, v, w, s);
  }
}

class _B {
  final _F f;
  final IsoPalette pal;
  final IsoMat pipe;
  final bool inline;
  final IsoScene sc = IsoScene();
  _B(this.f, this.pal, this.pipe, this.inline);

  double get s => f.s;

  void cylU(double a0, double a1, double r, IsoMat m,
          {double b = 0, double c = 0, IsoCap capA = IsoCap.closed, IsoCap capB = IsoCap.closed,
          int bolts = 0, double? r2, double bias = 0}) =>
      sc.tube(f.p(a0, b, c), f.p(a1, b, c), r * s, m,
          r2: r2 == null ? null : r2 * s, capA: capA, capB: capB, bolts: bolts, bias: bias);

  void cylV(double b0, double b1, double r, IsoMat m,
          {double a = 0, double c = 0, int bolts = 0, double bias = 0}) =>
      sc.tube(f.p(a, b0, c), f.p(a, b1, c), r * s, m, bolts: bolts, bias: bias);

  void cylW(double c0, double c1, double r, IsoMat m, {double a = 0, double b = 0, double bias = 0}) =>
      sc.tube(f.p(a, b, c0), f.p(a, b, c1), r * s, m, bias: bias);

  void cylAt(List<double> p0, List<double> p1, double r, IsoMat m,
          {IsoCap capA = IsoCap.closed, IsoCap capB = IsoCap.closed, double bias = 0}) =>
      sc.tube(f.p(p0[0], p0[1], p0[2]), f.p(p1[0], p1[1], p1[2]), r * s, m,
          capA: capA, capB: capB, bias: bias);

  /// Pipe stubs outside a fitting (thumbnails only; in the line the pipe runs under).
  void stubs(double a0, double a1, {double r = 0.5, double len = 0.75}) {
    if (inline) return;
    cylU(a0 - len, a0, r, pipe, capA: IsoCap.open, capB: IsoCap.none, bias: -0.02);
    cylU(a1, a1 + len, r, pipe, capA: IsoCap.none, capB: IsoCap.open, bias: -0.02);
  }

  void flange(double a, {double r = 1.0, double t = 0.2, IsoMat? m, int bolts = 8}) =>
      cylU(a - t / 2, a + t / 2, r, m ?? pal.body, bolts: bolts);

  void box(double a, double b, double c, double ha, double hb, double hc, IsoMat m,
      {double bias = 0}) {
    sc._ops.add(_Box(f.p(a, b, c), f.u * (ha * s), f.v * (hb * s), f.w * (hc * s), m)..bias = bias);
  }

  void sphere(double a, double b, double c, double r, IsoMat m, {double bias = 0}) =>
      sc._ops.add(_Sphere(f.p(a, b, c), r * s, m)..bias = bias);

  void hexU(double a0, double a1, double r, IsoMat m) =>
      sc._ops.add(_Prism(f.p(a0), f.p(a1), r * s, 6, m, up: f.v, phase: math.pi / 6));

  void seg(List<List<double>> pts, double width, Color color, {double bias = 0.01}) =>
      sc._ops.add(_Seg([for (final q in pts) f.p(q[0], q[1], q[2])], width * s, color)..bias = bias);

  void poly(List<List<double>> pts, {IsoMat? m, Color? color, double bias = 0.01}) =>
      sc._ops.add(_Poly([for (final q in pts) f.p(q[0], q[1], q[2])], m: m, color: color)
        ..bias = bias);

  /// Handwheel with hub and spokes, axis along v at height [b].
  void handwheel(double b, double r, {double a = 0, double c = 0}) {
    final ctr = f.p(a, b, c);
    for (var i = 0; i < 3; i++) {
      final t = i * 2 * math.pi / 3 + 0.4;
      final e = f.u * math.cos(t) + f.w * math.sin(t);
      sc._ops.add(_Cyl(ctr, ctr + e * (r * s), 0.05 * s, 0.05 * s, pal.operator,
          capA: IsoCap.none, capB: IsoCap.none, stroke: false)
        ..bias = 0.02);
    }
    sc._ops.add(_Cyl(f.p(a, b - 0.08, c), f.p(a, b + 0.1, c), 0.13 * s, 0.13 * s, pal.operator)
      ..bias = 0.03);
    sc._ops.add(_Ring(ctr, f.v, r * s, 0.075 * s, pal.operator)..bias = 0.05);
  }

  /// Flow direction arrow cast on the front of a body.
  void arrow(double a, double b, double c, double len) {
    final col = Color.lerp(pal.body.base, _white, 0.55)!;
    seg([
      [a - len / 2, b, c],
      [a + len / 2, b, c]
    ], 0.07, col, bias: 0.3);
    seg([
      [a + len / 2 - 0.16, b + 0.12, c],
      [a + len / 2, b, c],
      [a + len / 2 - 0.16, b - 0.12, c]
    ], 0.07, col, bias: 0.3);
  }
}

/// Builds the scene of [spec] in frame [f]. Returns the half length along
/// the flow axis in local units (for fitting into a line segment).
double _build(_B g, IsoSpec spec) {
  final p = g.pal;
  final pipe = g.pipe;
  switch (spec.kind) {
    case 'pipe':
      g.cylU(-1.7, 1.7, 0.55, pipe, capA: IsoCap.open, capB: IsoCap.open);
      return 1.7;
    case 'elbow':
      _elbow(g, spec);
      return 1.2;
    case 'tee':
      _tee(g, spec);
      return 1.4;
    case 'reducer':
      final r2 = (0.5 * spec.ratio).clamp(0.2, 0.9);
      g.cylU(-1.5, -0.45, 0.5, pipe, capA: g.inline ? IsoCap.none : IsoCap.open, capB: IsoCap.none);
      g.cylU(-0.45, 0.45, 0.5, pipe, r2: r2, capA: IsoCap.none, capB: IsoCap.none);
      g.cylU(0.45, 1.5, r2, pipe, capA: IsoCap.none, capB: g.inline ? IsoCap.none : IsoCap.open);
      final seam = Color.lerp(pipe.base, _black, 0.45)!;
      for (final (a, r) in [(-0.45, 0.5), (0.45, r2)]) {
        _ring(g, a, r * 1.01, seam);
      }
      return 1.5;
    case 'custom':
      g.stubs(-1.15, 1.15);
      g.flange(-1.05, r: 0.85, t: 0.16, m: p.zinc, bolts: 6);
      g.flange(1.05, r: 0.85, t: 0.16, m: p.zinc, bolts: 6);
      g.cylU(-0.95, -0.75, 0.42, p.zinc);
      g.cylU(0.75, 0.95, 0.42, p.zinc);
      g.box(0, 0.25, 0, 0.75, 0.95, 0.8, p.body);
      g.poly([
        [-0.4, 0.75, 0.81],
        [0.4, 0.75, 0.81],
        [0.4, 0.3, 0.81],
        [-0.4, 0.3, 0.81]
      ], color: p.dial.base, bias: 0.5);
      for (final b in [0.62, 0.52, 0.42]) {
        g.seg([
          [-0.3, b, 0.82],
          [0.22, b, 0.82]
        ], 0.04, p.interior, bias: 0.6);
      }
      return 1.15;
    case 'flange':
      g.stubs(-0.25, 0.25);
      g.flange(-0.13, r: 1.0, t: 0.22, m: p.zinc);
      g.cylU(-0.03, 0.03, 0.92, p.rubber);
      g.flange(0.13, r: 1.0, t: 0.22, m: p.zinc);
      return 0.6;
  }
  return _fitting(g, spec);
}

void _ring(_B g, double a, double r, Color c) {
  final pts = <List<double>>[];
  for (var i = 0; i <= 24; i++) {
    final t = i * 2 * math.pi / 24;
    pts.add([a, math.cos(t) * r, math.sin(t) * r]);
  }
  g.sc._ops.add(_Seg([for (final q in pts) g.f.p(q[0], q[1], q[2])], 0.05 * g.s, c)..bias = 0.2);
}

void _elbow(_B g, IsoSpec spec) {
  final kind = spec.elbowKind;
  final th = (spec.angle == 45 ? 45 : 90) * math.pi / 180;
  final dIn = g.f.u;
  final dOut = (g.f.u * math.cos(th) + g.f.v * math.sin(th)).unit;
  final radius = switch (kind) { 'lr' => 1.5, 'sr' => 1.0, 'mitre' => 0.9, _ => 0.85 };
  final r = 0.5 * g.s;
  final k = g.f.p(0.35, -0.35);
  final tl = g.sc.bend(k, dIn, dOut, r, radius * g.s, g.pipe, mitre: kind == 'mitre');
  const leg = 0.55;
  final a0 = k - dIn * (tl + leg * g.s), a1 = k - dIn * tl;
  final b0 = k + dOut * tl, b1 = k + dOut * (tl + leg * g.s);
  g.sc.tube(a0, a1, r, g.pipe, capA: IsoCap.open, capB: IsoCap.none);
  g.sc.tube(b0, b1, r, g.pipe, capA: IsoCap.none, capB: IsoCap.open);
  if (kind == 'std') {
    // threaded hubs
    final hub = Color.lerp(g.pipe.base, _white, 0.12)!;
    final m = IsoMat(hub, gloss: g.pipe.gloss);
    g.sc.tube(a1 - dIn * (0.05 * g.s), a1 + dIn * (0.18 * g.s), r * 1.22, m);
    g.sc.tube(b0 - dOut * (0.18 * g.s), b0 + dOut * (0.05 * g.s), r * 1.22, m);
  }
}

void _tee(_B g, IsoSpec spec) {
  final rb = (0.5 * spec.ratio).clamp(0.22, 0.5);
  final cap = g.inline ? IsoCap.none : IsoCap.open;
  g.cylU(-1.4, -0.55, 0.5, g.pipe, capA: cap, capB: IsoCap.none);
  g.cylU(0.55, 1.4, 0.5, g.pipe, capA: IsoCap.none, capB: cap);
  g.cylU(-0.62, 0.62, 0.6, g.pipe, bias: -0.01);
  g.cylV(0.2, 0.85, rb + 0.09, g.pipe, bias: 0.02);
  g.sc.tube(g.f.p(0, 0.85), g.f.p(0, 1.4), rb * g.s, g.pipe,
      capA: IsoCap.none, capB: IsoCap.open, bias: 0.03);
}

double _fitting(_B g, IsoSpec spec) {
  final p = g.pal;
  final v = spec.variant;
  bool has(String s) => v.toLowerCase().contains(s.toLowerCase());
  switch (spec.fit) {
    case 'gate':
      if (has('Threaded') || has('Dişli')) {
        g.stubs(-1.0, 1.0, len: 0.6);
        g.hexU(-1.0, -0.62, 0.66, p.brass);
        g.hexU(0.62, 1.0, 0.66, p.brass);
        g.cylU(-0.62, 0.62, 0.62, p.brass);
        g.cylV(0.3, 1.25, 0.42, p.brass);
        g.cylV(1.25, 1.65, 0.08, p.steel);
        g.handwheel(1.66, 0.6);
        return 1.0;
      }
      final long = has('F5') || has('558-15');
      final osy = has('OS&Y');
      final hl = long || osy ? 1.4 : 1.0;
      g.stubs(-hl, hl);
      g.flange(-hl + 0.1, r: 1.05);
      g.flange(hl - 0.1, r: 1.05);
      g.cylU(-hl + 0.2, hl - 0.2, 0.62, p.body);
      g.cylU(-0.55, 0.55, 0.8, p.body, bias: 0.01);
      g.cylV(0.4, 1.35, 0.55, p.body);
      g.cylV(1.25, 1.45, 0.72, p.body, bolts: 6);
      if (osy) {
        for (final c in [-0.42, 0.42]) {
          g.box(0, 2.05, c, 0.09, 0.62, 0.07, p.body);
        }
        g.box(0, 2.72, 0, 0.16, 0.1, 0.55, p.body);
        g.cylV(1.45, 3.45, 0.075, p.steel);
        for (var i = 0; i < 6; i++) {
          final b = 2.9 + i * 0.09;
          g.seg([
            [-0.075, b, 0.06],
            [0.075, b + 0.04, 0.06]
          ], 0.02, p.interior, bias: 0.4);
        }
        g.handwheel(2.86, 0.82);
      } else {
        g.cylV(1.45, 2.0, 0.085, p.steel);
        g.handwheel(2.02, long ? 0.82 : 0.72);
      }
      return hl;
    case 'knife':
      g.stubs(-0.32, 0.32);
      g.box(0, 0.35, 0, 0.28, 1.35, 0.95, p.body);
      g.cylU(-0.3, 0.3, 0.46, p.body, bias: 0.5);
      for (final c in [-0.62, 0.62]) {
        g.box(0, 2.3, c, 0.07, 0.62, 0.07, p.body);
      }
      g.box(0, 2.95, 0, 0.14, 0.08, 0.72, p.body);
      g.box(0, 1.98, 0, 0.03, 0.28, 0.56, p.steel);
      g.cylV(1.7, 3.1, 0.07, p.steel);
      g.handwheel(3.12, 0.62);
      return 0.42;
    case 'butterfly':
      final lug = has('Lug');
      final flanged = has('flanş') || has('flanged');
      final hl = flanged ? 0.62 : 0.38;
      g.stubs(-hl, hl);
      if (!g.inline) {
        g.flange(-hl - 0.1, r: 1.0, t: 0.18, m: p.zinc, bolts: lug ? 0 : 8);
        g.flange(hl + 0.1, r: 1.0, t: 0.18, m: p.zinc, bolts: lug ? 0 : 8);
      }
      if (flanged) {
        g.flange(-hl + 0.08, r: 1.08, t: 0.16);
        g.flange(hl - 0.08, r: 1.08, t: 0.16);
      }
      g.cylU(-hl + 0.02, hl - 0.02, 0.92, p.body);
      if (lug) {
        for (var i = 0; i < 4; i++) {
          final t = math.pi / 4 + i * math.pi / 2;
          g.box(0, math.sin(t) * 0.98, math.cos(t) * 0.98, hl - 0.04, 0.16, 0.16, p.body);
        }
      }
      g.cylV(0.85, 1.38, 0.2, p.body);
      g.cylV(1.38, 1.48, 0.34, p.body);
      if (spec.big) {
        g.box(0, 1.78, 0, 0.42, 0.3, 0.38, p.body);
        g.cylW(0.38, 0.62, 0.07, p.steel, b: 1.82);
        final ctr = g.f.p(0, 1.82, 0.7);
        g.sc._ops.add(_Ring(ctr, g.f.w, 0.5 * g.s, 0.06 * g.s, p.operator)..bias = 0.2);
      } else {
        g.cylV(1.48, 1.62, 0.07, p.steel);
        g.box(0.55, 1.66, 0, 0.78, 0.05, 0.11, p.operator);
        g.box(1.3, 1.66, 0, 0.12, 0.08, 0.13, p.operator);
      }
      return hl + 0.1;
    case 'ball':
    case 'plug':
      final threaded = has('Threaded') || has('Dişli');
      final mat = threaded ? p.brass : p.body;
      final hl = threaded ? 1.0 : 1.15;
      g.stubs(-hl, hl, len: 0.6);
      if (threaded) {
        g.hexU(-hl, -0.6, 0.64, p.brass);
        g.hexU(0.6, hl, 0.64, p.brass);
      } else {
        g.flange(-hl + 0.1, r: 1.0);
        g.flange(hl - 0.1, r: 1.0);
        g.cylU(-hl + 0.2, hl - 0.2, 0.58, mat);
      }
      if (spec.fit == 'plug') {
        g.cylU(-0.62, 0.62, 0.78, mat, r2: 0.7);
        g.box(0, 0.62, 0, 0.5, 0.36, 0.5, mat);
        g.box(0, 1.08, 0, 0.12, 0.1, 0.12, p.steel);
        g.box(0.62, 1.22, 0, 0.92, 0.06, 0.1, p.operator);
      } else {
        g.sphere(0, 0, 0, 0.86, mat);
        g.cylV(0.6, 1.02, 0.17, mat);
        g.box(0.62, 1.12, 0, 0.82, 0.05, 0.13, p.operator);
        g.box(1.38, 1.0, 0, 0.12, 0.14, 0.14, p.operator);
      }
      return hl;
    case 'globe':
    case 'diaphragm':
    case 'angle':
      return _globeFamily(g, spec, has);
    case 'chk_swing':
      final threaded = has('Threaded') || has('Dişli');
      if (threaded) {
        g.stubs(-1.0, 1.0, len: 0.6);
        g.hexU(-1.0, -0.62, 0.64, p.brass);
        g.hexU(0.62, 1.0, 0.64, p.brass);
        g.cylU(-0.62, 0.62, 0.64, p.brass);
        g.cylV(0.3, 0.86, 0.48, p.brass);
        g.cylV(0.86, 1.02, 0.4, p.brass);
        return 1.0;
      }
      g.stubs(-1.3, 1.3);
      g.flange(-1.2, r: 1.05);
      g.flange(1.2, r: 1.05);
      g.cylU(-1.1, 1.1, 0.66, p.body);
      g.sphere(0.1, 0.2, 0, 0.78, p.body);
      g.sc.tube(g.f.p(0.18, 0.62), g.f.p(0.32, 0.98), 0.62 * g.s, p.body, bolts: 6, bias: 0.05);
      g.cylW(0.6, 0.86, 0.16, p.body, a: -0.42, b: 0.42);
      g.arrow(0.05, -0.12, 0.78, 0.8);
      return 1.3;
    case 'chk_dual':
    case 'chk_disc':
      final dual = spec.fit == 'chk_dual';
      final threaded = has('Threaded') || has('Dişli');
      if (threaded) {
        g.stubs(-0.8, 0.8, len: 0.6);
        g.hexU(-0.8, -0.45, 0.62, p.brass);
        g.hexU(0.45, 0.8, 0.62, p.brass);
        g.cylU(-0.45, 0.45, 0.58, p.brass);
        g.arrow(0, 0, 0.6, 0.55);
        return 0.8;
      }
      final hl = dual ? 0.36 : 0.26;
      g.stubs(-hl, hl);
      if (!g.inline) {
        g.flange(-hl - 0.1, r: 1.02, t: 0.18, m: p.zinc);
        g.flange(hl + 0.1, r: 1.02, t: 0.18, m: p.zinc);
      }
      g.cylU(-hl, hl, dual ? 0.84 : 0.78, p.body);
      if (dual) {
        g.cylV(0.82, 1.0, 0.1, p.body);
        g.sc._ops.add(_Ring(g.f.p(0, 1.15), g.f.u, 0.15 * g.s, 0.05 * g.s, p.steel)..bias = 0.1);
      }
      g.arrow(0, -0.05, dual ? 0.86 : 0.8, hl * 1.3);
      return hl + 0.12;
    case 'chk_lift':
    case 'chk_ball':
      g.stubs(-1.2, 1.2);
      g.flange(-1.1, r: 1.0);
      g.flange(1.1, r: 1.0);
      g.cylU(-1.0, 1.0, 0.6, p.body);
      if (spec.fit == 'chk_ball') {
        g.sphere(0, -0.32, 0, 0.88, p.body);
        g.cylV(0.4, 0.75, 0.55, p.body, bolts: 6);
      } else {
        g.sphere(0, 0, 0, 0.86, p.body);
        g.cylV(0.45, 1.05, 0.46, p.body);
        g.cylV(1.0, 1.18, 0.62, p.body, bolts: 6);
      }
      g.arrow(0, -0.1, 0.88, 0.7);
      return 1.2;
    case 'chk_tilt':
      g.stubs(-1.1, 1.1);
      g.flange(-1.0, r: 1.05);
      g.flange(1.0, r: 1.05);
      g.cylU(-0.9, -0.45, 0.66, p.body, r2: 0.95);
      g.cylU(-0.45, 0.45, 0.95, p.body);
      g.cylU(0.45, 0.9, 0.95, p.body, r2: 0.66);
      g.cylW(0.9, 1.2, 0.18, p.body, a: -0.1, b: 0.15);
      g.cylW(1.2, 1.28, 0.24, p.steel, a: -0.1, b: 0.15);
      g.cylV(0.9, 1.08, 0.36, p.body, bolts: 4);
      return 1.1;
    case 'foot':
      // check body with a strainer basket on the inlet side
      g.cylU(0.45, 1.25, 0.5, g.pipe, capA: IsoCap.none, capB: g.inline ? IsoCap.none : IsoCap.open);
      g.flange(0.42, r: 1.0);
      g.cylU(-0.35, 0.32, 0.72, p.body);
      g.cylU(-1.55, -0.35, 0.88, p.steel, capA: IsoCap.closed);
      final slot = Color.lerp(p.steel.base, _black, 0.55)!;
      for (var i = 0; i < 7; i++) {
        final t = -0.95 + i * 0.32;
        final pts = <List<double>>[];
        for (var j = 0; j <= 8; j++) {
          final a = -1.45 + j * 0.13;
          pts.add([a, math.sin(t) * 0.89, math.cos(t) * 0.89]);
        }
        g.seg(pts, 0.05, slot, bias: 0.2);
      }
      _ring(g, -0.82, 0.9, slot);
      return 1.25;
    case 'strainer':
      g.stubs(-1.2, 1.2);
      g.flange(-1.1, r: 1.0);
      g.flange(1.1, r: 1.0);
      g.cylU(-1.0, 1.0, 0.6, p.body);
      g.sphere(0, 0, 0, 0.72, p.body);
      final leg = g.f.dir(0.62, -0.78, 0);
      final o = g.f.p(0.05, -0.1);
      g.sc.tube(o, o + leg * (1.35 * g.s), 0.5 * g.s, p.body);
      g.sc.tube(o + leg * (1.3 * g.s), o + leg * (1.5 * g.s), 0.62 * g.s, p.body, bolts: 4);
      g.sc._ops.add(_Prism(o + leg * (1.5 * g.s), o + leg * (1.66 * g.s), 0.2 * g.s, 6, p.brass)
        ..bias = 0.1);
      g.arrow(-0.2, 0.35, 0.62, 0.6);
      return 1.2;
    case 'expjoint':
      g.stubs(-1.3, 1.3);
      g.flange(-1.2, r: 1.05, m: p.zinc);
      g.flange(1.2, r: 1.05, m: p.zinc);
      g.cylU(-1.1, 1.1, 0.6, p.steel);
      for (var i = 0; i < 7; i++) {
        final a = -0.84 + i * 0.28;
        g.cylU(a - 0.07, a + 0.07, 0.82, p.steel);
      }
      for (final c in [-0.62, 0.62]) {
        g.cylAt([-1.45, 1.12, c], [1.45, 1.12, c], 0.05, p.zinc);
      }
      for (final a in [-1.2, 1.2]) {
        g.box(a, 1.02, 0, 0.1, 0.18, 0.75, p.zinc);
      }
      return 1.3;
    case 'flex':
      g.stubs(-1.15, 1.15);
      g.flange(-1.05, r: 1.0, m: p.zinc);
      g.flange(1.05, r: 1.0, m: p.zinc);
      g.cylU(-0.95, 0.95, 0.6, p.rubber);
      g.sphere(-0.42, 0, 0, 0.82, p.rubber);
      g.sphere(0.42, 0, 0, 0.82, p.rubber);
      return 1.15;
    case 'meter':
      g.stubs(-1.25, 1.25);
      g.flange(-1.15, r: 1.0);
      g.flange(1.15, r: 1.0);
      g.cylU(-1.05, 1.05, 0.62, p.body);
      g.cylV(0.3, 0.95, 0.74, p.body);
      g.cylV(0.95, 1.08, 0.66, p.dial);
      final c = g.f.p(0, 1.09);
      g.sc._ops.add(_Seg([c, c + g.f.dir(0.6, 0, -0.8) * (0.48 * g.s)], 0.05 * g.s, p.interior)
        ..bias = 1);
      g.sc._ops.add(_Seg([g.f.p(0.25, 1.09, 0.25), g.f.p(0.34, 1.09, 0.34)], 0.12 * g.s,
          const Color(0xFFE0483A))
        ..bias = 1);
      g.arrow(0, -0.05, 0.64, 0.8);
      return 1.25;
    case 'flowmeter':
      g.stubs(-1.15, 1.15);
      g.flange(-1.05, r: 1.02);
      g.flange(1.05, r: 1.02);
      g.cylU(-0.95, 0.95, 0.62, p.body);
      g.cylU(-0.55, 0.55, 0.9, p.head);
      g.cylV(0.85, 1.25, 0.16, p.head);
      g.box(0, 1.6, 0, 0.42, 0.36, 0.34, p.head);
      g.poly([
        [-0.3, 1.82, 0.345],
        [0.3, 1.82, 0.345],
        [0.3, 1.46, 0.345],
        [-0.3, 1.46, 0.345]
      ], color: p.screen, bias: 0.5);
      g.seg([
        [-0.22, 1.62, 0.35],
        [-0.05, 1.7, 0.35],
        [0.08, 1.58, 0.35],
        [0.22, 1.68, 0.35]
      ], 0.035, p.signal, bias: 0.6);
      return 1.15;
    case 'union':
      g.stubs(-0.85, 0.85, len: 0.7);
      g.cylU(-0.85, -0.2, 0.6, p.brass);
      g.cylU(0.2, 0.85, 0.6, p.brass);
      g.hexU(-0.3, 0.3, 0.78, p.brass);
      return 0.85;
    case 'return180':
      if (g.inline) {
        final pts = <Vec3>[];
        for (var i = 0; i <= 16; i++) {
          final t = i / 16;
          pts.add(g.f.p(-1.0 + 2.0 * t, 1.1 * math.pow(math.sin(math.pi * t), 2).toDouble()));
        }
        g.sc.sweep(pts, 0.5 * g.s, g.pipe);
        return 1.0;
      }
      final k1 = g.f.p(0.4, 0);
      final k2 = g.f.p(0.4, 1.6);
      g.sc.bend(k1, g.f.u, g.f.v, 0.5 * g.s, 0.8 * g.s, g.pipe);
      g.sc.bend(k2, g.f.v, g.f.u * -1, 0.5 * g.s, 0.8 * g.s, g.pipe);
      g.cylU(-1.3, -0.4, 0.5, g.pipe, capA: IsoCap.open, capB: IsoCap.none);
      g.cylU(-0.4, -1.3, 0.5, g.pipe, b: 1.6, capA: IsoCap.none, capB: IsoCap.open);
      return 1.3;
    case 'entrance':
    case 'entrance_round':
    case 'entrance_proj':
      final wall = -0.95;
      g.box(wall - 0.14, 0, 0, 0.14, 1.35, 1.35, p.wall, bias: -0.5);
      g.cylU(wall, 1.2, 0.5, g.pipe, capA: IsoCap.none, capB: g.inline ? IsoCap.none : IsoCap.open);
      if (spec.fit == 'entrance_round') {
        g.cylU(wall + 0.01, wall + 0.42, 0.82, g.pipe, r2: 0.52, bias: 0.1);
      } else if (spec.fit == 'entrance_proj') {
        g.cylU(wall - 0.75, wall - 0.28, 0.5, g.pipe, capA: IsoCap.open, capB: IsoCap.none);
      }
      if (spec.fit != 'entrance_round') {
        g.cylU(wall, wall + 0.1, 0.62, g.pipe, bias: 0.05);
      }
      return 1.2;
    case 'exit':
      final wall = 0.95;
      g.box(wall + 0.14, 0, 0, 0.14, 1.35, 1.35, p.wall, bias: 0.4);
      g.cylU(-1.2, wall, 0.5, g.pipe, capA: g.inline ? IsoCap.none : IsoCap.open, capB: IsoCap.none);
      g.cylU(wall - 0.1, wall, 0.62, g.pipe, bias: 0.05);
      return 1.2;
  }
  // unknown: generic body
  g.stubs(-0.9, 0.9);
  g.flange(-0.8, r: 0.95);
  g.flange(0.8, r: 0.95);
  g.cylU(-0.7, 0.7, 0.7, p.body);
  return 0.9;
}

double _globeFamily(_B g, IsoSpec spec, bool Function(String) has) {
  final p = g.pal;
  final dia = spec.fit == 'diaphragm';
  final angle = spec.fit == 'angle';
  if (angle && !g.inline) {
    // true angle pattern: inlet from the left, outlet downwards
    g.cylU(-1.6, -1.0, 0.5, g.pipe, capA: IsoCap.open, capB: IsoCap.none);
    g.flange(-0.95, r: 1.0);
    g.cylU(-0.85, 0, 0.6, p.body);
    g.sphere(0, 0, 0, 0.8, p.body);
    g.cylV(-0.85, 0, 0.6, p.body);
    g.cylV(-1.05, -0.85, 1.0, p.body, bolts: 8);
    g.cylV(-1.6, -1.05, 0.5, g.pipe);
    g.cylV(0.45, 1.25, 0.42, p.body);
    g.cylV(1.15, 1.3, 0.56, p.body, bolts: 6);
    g.cylV(1.3, 1.75, 0.08, p.steel);
    g.handwheel(1.76, 0.62);
    return 1.6;
  }
  final hl = dia ? 1.15 : 1.25;
  g.stubs(-hl, hl);
  g.flange(-hl + 0.1, r: dia ? 0.95 : 1.05);
  g.flange(hl - 0.1, r: dia ? 0.95 : 1.05);
  if (dia) {
    g.cylU(-hl + 0.2, hl - 0.2, 0.58, p.body);
    g.cylV(0.35, 0.62, 0.86, p.body, bolts: 6);
    g.cylV(0.62, 0.9, 0.62, p.body);
    g.sphere(0, 0.88, 0, 0.46, p.body);
    g.cylV(1.1, 1.38, 0.07, p.steel);
    g.handwheel(1.4, 0.5);
    return hl;
  }
  g.cylU(-hl + 0.2, hl - 0.2, 0.6, p.body);
  if (angle) {
    g.box(0, 0.05, 0, 0.72, 0.72, 0.72, p.body);
  } else {
    g.sphere(0, 0, 0, 0.9, p.body);
  }
  final bellows = has('Körüklü') || has('Bellows');
  final top = bellows ? 1.8 : 1.3;
  g.cylV(0.55, top, 0.4, p.body);
  if (bellows) {
    for (var i = 0; i < 4; i++) {
      final b = 0.85 + i * 0.22;
      g.cylV(b, b + 0.08, 0.5, p.body);
    }
  }
  g.cylV(top - 0.08, top + 0.08, 0.56, p.body, bolts: 6);
  g.cylV(top + 0.08, top + 0.55, 0.08, p.steel);
  g.handwheel(top + 0.56, 0.66);
  return hl;
}

/// Local half length along the flow axis of [spec] (for fitting into a line
/// segment).
double isoHalfLength(IsoSpec spec) => _halfLen.putIfAbsent(spec.key, () {
      final g = _B(_F.along(const Vec3(0, 0, 0), const Vec3(1, 0, 0), 1), _neutral,
          pipeMat(spec.series), true);
      return _build(g, spec);
    });

final _halfLen = <String, double>{};

/// Default thumbnail direction: flow rising to the right; tank connections
/// face the viewer with the wall behind.
Vec3 isoGlyphDir(IsoSpec spec) =>
    spec.kind == 'fit' && spec.fit.startsWith('entrance')
        ? const Vec3(0, -1, 0)
        : const Vec3(1, 0, 0);

final _neutral = IsoPalette.of(const ColorScheme.light());

/// Every distinct illustration of the family (all elements, catalogue
/// fittings and their variants, all pipe materials).
List<IsoSpec> isoCatalog() => [
      for (final s in pipeCatalog) IsoSpec('pipe', series: s.id),
      for (final k in elbowKinds)
        for (final a in [90, 45]) IsoSpec('elbow', elbowKind: k, angle: a),
      const IsoSpec('tee'),
      const IsoSpec('tee', ratio: 0.6),
      const IsoSpec('reducer', ratio: 0.62),
      const IsoSpec('reducer', ratio: 1.5),
      const IsoSpec('custom'),
      const IsoSpec('flange'),
      for (final f in fitCatalog) ...[
        IsoSpec.fit(f.id),
        for (final v in f.specs) IsoSpec.fit(f.id, variant: v),
      ],
      IsoSpec.fit('butterfly', big: true),
    ];

/// Paints equipment illustrations; see [IsoGlyph] for the widget.
class IsoShape {
  IsoShape._();

  static final _cache = <String, ui.Picture>{};
  static const _cacheMax = 400;

  static ui.Picture? _get(String key) {
    final p = _cache.remove(key);
    if (p != null) _cache[key] = p; // LRU touch
    return p;
  }

  static void _put(String key, ui.Picture p) {
    _cache[key] = p;
    while (_cache.length > _cacheMax) {
      final k = _cache.keys.first;
      _cache.remove(k)!.dispose();
    }
  }

  /// Draws [spec] fitted into [rect] (thumbnail view: flow along world +x,
  /// pipe stubs shown). [dir] may orient it differently.
  static void paint(Canvas canvas, Rect rect, IsoSpec spec, IsoPalette pal,
      {Vec3? dir, double padding = 0.08, IsoMat? tint}) {
    if (rect.width < 2 || rect.height < 2) return;
    final d = dir ?? isoGlyphDir(spec);
    final key =
        'g|${spec.key}|${pal.key}|${rect.width.round()}x${rect.height.round()}|${d.x},${d.y},${d.z}|${tint?.base.toARGB32()}';
    var pic = _get(key);
    if (pic == null) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      final g = _B(_F.along(const Vec3(0, 0, 0), d, 1), pal,
          tint ?? pipeMat(spec.series), false);
      _build(g, spec);
      final b = g.sc.bounds(const IsoProjection(1, Offset.zero));
      final sz = rect.size;
      final avail = Size(sz.width * (1 - 2 * padding), sz.height * (1 - 2 * padding));
      // one scale for the family: short items do not blow up
      final k = math.min(sz.shortestSide / 4.6,
          math.min(avail.width / math.max(b.width, 1e-6), avail.height / math.max(b.height, 1e-6)));
      final o = Offset(sz.width / 2, sz.height / 2) - b.center * k;
      g.sc.draw(c, IsoProjection(k, o), pal, strokeWidth: (k * 0.05).clamp(0.55, 1.4));
      pic = rec.endRecording();
      _put(key, pic);
    }
    canvas.save();
    canvas.translate(rect.left, rect.top);
    canvas.drawPicture(pic);
    canvas.restore();
  }

  /// Draws [spec] in a line drawing: centred at [at], flow along [dir],
  /// [k] = pixels per local unit (pipe radius = 0.5 local units).
  static void paintAt(Canvas canvas, Offset at, Vec3 dir, double k, IsoSpec spec,
      IsoPalette pal, {IsoMat? pipe}) {
    final kk = (k * 4).round() / 4;
    final key =
        'l|${spec.key}|${pal.key}|$kk|${dir.x.toStringAsFixed(3)},${dir.y.toStringAsFixed(3)},${dir.z.toStringAsFixed(3)}|${pipe?.base.toARGB32()}';
    var pic = _get(key);
    if (pic == null) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      final g = _B(_F.along(const Vec3(0, 0, 0), dir, 1), pal, pipe ?? pipeMat(spec.series), true);
      _build(g, spec);
      g.sc.draw(c, IsoProjection(kk, Offset.zero), pal, strokeWidth: (kk * 0.05).clamp(0.55, 1.2));
      pic = rec.endRecording();
      _put(key, pic);
    }
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.drawPicture(pic);
    canvas.restore();
  }
}

/// Isometric thumbnail of an element or catalogue fitting.
class IsoGlyph extends StatelessWidget {
  final IsoSpec spec;
  final double size;
  final String? semanticLabel;
  const IsoGlyph(this.spec, {super.key, this.size = 40, this.semanticLabel});

  /// Glyph of a line element ([spec] = inlet pipe).
  factory IsoGlyph.el(El e, {Key? key, PipeSpec? spec, PipeSpec? out, double size = 40}) =>
      IsoGlyph(IsoSpec.el(e, spec: spec, out: out), key: key, size: size);

  /// Glyph of a catalogue fitting.
  factory IsoGlyph.fit(String id,
          {Key? key, String variant = '', String series = 'steel_sch40', double size = 40}) =>
      IsoGlyph(IsoSpec.fit(id, variant: variant, series: series), key: key, size: size);

  @override
  Widget build(BuildContext context) {
    final pal = IsoPalette.of(Theme.of(context).colorScheme);
    final child = SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _GlyphPainter(spec, pal)),
    );
    return semanticLabel == null
        ? ExcludeSemantics(child: child)
        : Semantics(label: semanticLabel, image: true, child: child);
  }
}

class _GlyphPainter extends CustomPainter {
  final IsoSpec spec;
  final IsoPalette pal;
  _GlyphPainter(this.spec, this.pal);

  @override
  void paint(Canvas canvas, Size size) =>
      IsoShape.paint(canvas, Offset.zero & size, spec, pal);

  @override
  bool shouldRepaint(covariant _GlyphPainter old) =>
      old.spec.key != spec.key || old.pal.key != pal.key;
}

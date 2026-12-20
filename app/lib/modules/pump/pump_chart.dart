/// Pompa performans grafiği: H–Q (pompa, birleşik, sistem), verim (sağ eksen),
/// NPSHr ve güç alt grafikleri, BEP, tercih edilen bölge, asgari debi, çalışma
/// noktası. Dokun/sürükle → değer okuma; iki parmak → yakınlaştır/kaydır;
/// çift dokunuş → sıfırla. Aynı çizer PDF için PNG üretir.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Grafiğin altına soldurulmuş olarak çizilen görsel (ör. sayısallaştırılan
/// katalog eğrisi). Görselin kenarlarının SI karşılıkları: sol/sağ debi,
/// üst/alt basma (doğrusal eksen kalibrasyonu).
class ChartBackdrop {
  const ChartBackdrop(this.image, {required this.qLeft, required this.qRight, required this.hTop, required this.hBottom, this.opacity = 0.35});
  final ui.Image image;
  final double qLeft, qRight, hTop, hBottom;

  /// 0–1 (1 = soldurmasız).
  final double opacity;

  bool get valid =>
      [qLeft, qRight, hTop, hBottom].every((v) => v.isFinite) && (qRight - qLeft).abs() > 0 && (hTop - hBottom).abs() > 0;
}

/// Eş-verim çizgisi (grafik için): verim 0–1, noktalar (SI).
typedef ChartIsoLine = (double eta, List<(double, double)> points);

/// Grafik verisi (SI).
class PumpChartData {
  const PumpChartData({
    required this.qMax,
    this.pump = const [],
    this.base,
    this.members = const [],
    this.combined,
    this.system,
    this.eta,
    this.npshr,
    this.power,
    this.op,
    this.bep,
    this.por,
    this.minFlow,
    this.marks = const [],
    this.headAt,
    this.sysAt,
    this.etaAt,
    this.npshrAt,
    this.powerAt,
    this.envUpper,
    this.envLower,
    this.iso = const [],
    this.backdrop,
    this.raw,
    this.family = const [],
  });

  /// Eğri ayarı uygulanmamış eğri (kesikli, karşılaştırma için).
  final List<(double, double)>? raw;

  /// Ölçülmüş çap eğrileri: (çap [m], noktalar).
  final List<(double, List<(double, double)>)> family;

  /// Çark zarfı: en büyük / en küçük çap eğrileri (null = zarf yok).
  final List<(double, double)>? envUpper, envLower;

  /// Eş-verim çizgileri.
  final List<ChartIsoLine> iso;

  /// Altta soldurulmuş görsel.
  final ChartBackdrop? backdrop;

  final double qMax;
  final List<(double, double)> pump;
  final List<(double, double)>? base;
  final List<List<(double, double)>> members;
  final List<(double, double)>? combined;
  final List<(double, double)>? system;
  final List<(double, double)>? eta, npshr, power;
  final (double, double)? op, bep, por;
  final double? minFlow;
  final List<(double, double)> marks;
  final double? Function(double q)? headAt, sysAt, etaAt, npshrAt, powerAt;

  bool get isEmpty => pump.isEmpty && (system == null || system!.isEmpty) && combined == null;
}

/// Eksen biçimleri (görüntü = SI × çarpan; bu büyüklüklerde ofset yok).
class ChartFmt {
  const ChartFmt({
    required this.qk,
    required this.hk,
    required this.pk,
    required this.qUnit,
    required this.hUnit,
    required this.pUnit,
    required this.num,
    required this.labels,
    this.dia,
  });

  /// Çap [m] → metin (ölçülmüş çap etiketleri).
  final String Function(double v)? dia;
  final double qk, hk, pk;
  final String qUnit, hUnit, pUnit;
  final String Function(double v, int digits) num;

  /// [Debi, Basma, Verim, NPSHr, Güç, Sistem, Pompa, BEP, Çalışma noktası,
  /// (isteğe bağlı) Ø maks, Ø min]
  final List<String> labels;

  String label(int i, String fallback) => i < labels.length ? labels[i] : fallback;
}

/// Renkler (temadan ya da PDF için sabit açık palet).
class ChartColors {
  const ChartColors({
    required this.bg,
    required this.grid,
    required this.axis,
    required this.text,
    required this.pump,
    required this.system,
    required this.eta,
    required this.npshr,
    required this.power,
    required this.op,
    required this.por,
    required this.min,
  });

  factory ChartColors.of(ColorScheme cs) {
    final dark = cs.brightness == Brightness.dark;
    return ChartColors(
      bg: cs.surfaceContainerLowest,
      grid: cs.outlineVariant,
      axis: cs.outline,
      text: cs.onSurfaceVariant,
      pump: cs.primary,
      system: cs.secondary,
      eta: cs.tertiary,
      npshr: dark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
      power: dark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
      op: cs.error,
      por: cs.tertiary,
      min: dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
    );
  }

  static const light = ChartColors(
    bg: Color(0xFFFFFFFF),
    grid: Color(0xFFD5DCE5),
    axis: Color(0xFF94A3B8),
    text: Color(0xFF475569),
    pump: Color(0xFF1E3A5F),
    system: Color(0xFF2563EB),
    eta: Color(0xFF047857),
    npshr: Color(0xFF6D28D9),
    power: Color(0xFFB91C1C),
    op: Color(0xFFC62828),
    por: Color(0xFF047857),
    min: Color(0xFFB45309),
  );

  final Color bg, grid, axis, text, pump, system, eta, npshr, power, op, por, min;
}

/// Görünür pencere (SI).
class ChartView {
  const ChartView(this.q0, this.q1, this.h0, this.h1);
  final double q0, q1, h0, h1;
}

double _niceStep(double span, int target) {
  if (!(span > 0)) return 1;
  final raw = span / target;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / mag;
  final n = f < 1.5 ? 1 : f < 3 ? 2 : f < 7 ? 5 : 10;
  return n * mag;
}

int _digitsFor(double step) {
  if (step >= 1) return 0;
  return math.min(6, (-(math.log(step) / math.ln10)).ceil());
}

/// Çizer.
class PumpChartPainter extends CustomPainter {
  PumpChartPainter({
    required this.data,
    required this.fmt,
    required this.colors,
    required this.show,
    this.view,
    this.readQ,
    this.textScale = 1,
  });

  final PumpChartData data;
  final ChartFmt fmt;
  final ChartColors colors;
  final Set<String> show;
  final ChartView? view;
  final double? readQ;
  final double textScale;

  /// Son çizimdeki ana grafik dikdörtgeni (dokunma eşlemesi için).
  Rect plot = Rect.zero;
  double vq0 = 0, vq1 = 1;

  double _hTop() {
    var m = 0.0;
    void scan(List<(double, double)>? l) {
      if (l == null) return;
      for (final p in l) {
        if (p.$1 <= data.qMax * 1.0001 && p.$2.isFinite) m = math.max(m, p.$2);
      }
    }

    scan(data.pump);
    if (show.contains('env')) scan(data.envUpper);
    scan(data.combined);
    scan(data.base);
    scan(data.raw);
    for (final (_, l) in data.family) {
      scan(l);
    }
    for (final l in data.members) {
      scan(l);
    }
    if (data.pump.isEmpty && data.combined == null) scan(data.system);
    if (data.op != null) m = math.max(m, data.op!.$2);
    if (m <= 0) {
      scan(data.system);
    }
    return m <= 0 ? 10 : m * 1.12;
  }

  TextPainter _tp(String s, double size, Color c, {FontWeight w = FontWeight.w500}) =>
      TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontSize: size * textScale, color: c, fontWeight: w)),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final showEta = show.contains('eta') && data.eta != null && data.eta!.isNotEmpty;
    final subs = <String>[
      if (show.contains('npshr') && data.npshr != null && data.npshr!.isNotEmpty) 'npshr',
      if (show.contains('power') && data.power != null && data.power!.isNotEmpty) 'power',
    ];
    final left = 52.0 * textScale, right = showEta ? 44.0 * textScale : 14.0, top = 10.0;
    final bottom = 40.0 * textScale;
    final w = size.width - left - right;
    final totalH = size.height - top - bottom;
    final subH = subs.isEmpty ? 0.0 : math.min(110.0, totalH * 0.22);
    final gap = 14.0;
    final mainH = totalH - subs.length * (subH + gap);
    if (w < 40 || mainH < 40) return;

    final v = view ?? ChartView(0, data.qMax, 0, _hTop());
    vq0 = v.q0;
    vq1 = v.q1;
    plot = Rect.fromLTWH(left, top, w, mainH);
    double x(double q) => left + (q - v.q0) / (v.q1 - v.q0) * w;
    double yM(double h) => top + mainH - (h - v.h0) / (v.h1 - v.h0) * mainH;

    final bg = Paint()..color = colors.bg;
    canvas.drawRect(Offset.zero & size, bg);
    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    final axis = Paint()
      ..color = colors.axis
      ..strokeWidth = 1.2;

    // x ızgara (tüm grafikler)
    final qd0 = v.q0 * fmt.qk, qd1 = v.q1 * fmt.qk;
    final qs = _niceStep(qd1 - qd0, math.max(3, (w / 80).floor()));
    final qDig = _digitsFor(qs);
    final xs = <double>[];
    for (var t = (qd0 / qs).ceil() * qs; t <= qd1 + qs * 1e-6; t += qs) {
      xs.add(t);
    }

    void frame(Rect r) {
      for (final t in xs) {
        final px = x(t / fmt.qk);
        canvas.drawLine(Offset(px, r.top), Offset(px, r.bottom), grid);
      }
      canvas.drawLine(r.bottomLeft, r.bottomRight, axis);
      canvas.drawLine(r.topLeft, r.bottomLeft, axis);
    }

    canvas.save();
    // ---- ana grafik ----
    final hd0 = v.h0 * fmt.hk, hd1 = v.h1 * fmt.hk;
    final hs = _niceStep(hd1 - hd0, math.max(3, (mainH / 48).floor()));
    final hDig = _digitsFor(hs);
    for (var t = (hd0 / hs).ceil() * hs; t <= hd1 + hs * 1e-6; t += hs) {
      final py = yM(t / fmt.hk);
      canvas.drawLine(Offset(left, py), Offset(left + w, py), grid);
      final tp = _tp(fmt.num(t, hDig), 11, colors.text);
      tp.paint(canvas, Offset(left - tp.width - 6, py - tp.height / 2));
    }
    frame(plot);
    canvas.save();
    canvas.clipRect(plot);

    // tercih edilen bölge
    if (show.contains('por') && data.por != null) {
      final r = Rect.fromLTRB(x(data.por!.$1), top, x(data.por!.$2), top + mainH);
      canvas.drawRect(r, Paint()..color = colors.por.withValues(alpha: 0.10));
    }
    // altta soldurulmuş görsel
    final bd = data.backdrop;
    if (show.contains('img') && bd != null && bd.valid) {
      final img = bd.image;
      final dst = Rect.fromLTRB(x(bd.qLeft), yM(bd.hTop), x(bd.qRight), yM(bd.hBottom));
      canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          dst,
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, bd.opacity.clamp(0.05, 1.0))
            ..filterQuality = FilterQuality.medium);
    }
    // çark zarfı (min–maks çap arası gölgeli)
    final envU = data.envUpper, envL = data.envLower;
    if (show.contains('env') && envU != null && envL != null && envU.length >= 2 && envL.length >= 2) {
      final poly = Path();
      final all = [...envU, ...envL.reversed];
      for (var i = 0; i < all.length; i++) {
        final o = Offset(x(all[i].$1), yM(all[i].$2));
        i == 0 ? poly.moveTo(o.dx, o.dy) : poly.lineTo(o.dx, o.dy);
      }
      poly.close();
      canvas.drawPath(poly, Paint()..color = colors.pump.withValues(alpha: 0.08));
      final edge = Paint()
        ..color = colors.pump.withValues(alpha: 0.55)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      for (final (l, lab) in [(envU, fmt.label(9, 'Ø max')), (envL, fmt.label(10, 'Ø min'))]) {
        final pth = Path()..moveTo(x(l.first.$1), yM(l.first.$2));
        for (final pt in l.skip(1)) {
          pth.lineTo(x(pt.$1), yM(pt.$2));
        }
        canvas.drawPath(pth, edge);
        final tp = _tp(lab, 10, colors.pump.withValues(alpha: 0.85), w: FontWeight.w700);
        final end = Offset(x(l.last.$1), yM(l.last.$2));
        tp.paint(canvas, Offset(end.dx - tp.width - 2, end.dy - tp.height - 1));
      }
    }
    // eş-verim çizgileri
    if (show.contains('iso') && data.iso.isNotEmpty) {
      final ip = Paint()
        ..color = colors.eta.withValues(alpha: 0.75)
        ..strokeWidth = 1.3
        ..style = PaintingStyle.stroke;
      for (final (eta, pts) in data.iso) {
        if (pts.length < 2) continue;
        final pth = Path()..moveTo(x(pts.first.$1), yM(pts.first.$2));
        for (final pt in pts.skip(1)) {
          pth.lineTo(x(pt.$1), yM(pt.$2));
        }
        _dashedPath(canvas, pth, ip);
        final tp = _tp('${fmt.num(eta * 100, 0)} %', 10, colors.eta, w: FontWeight.w700);
        final end = Offset(x(pts.last.$1), yM(pts.last.$2));
        final box = Rect.fromLTWH(end.dx - tp.width / 2 - 2, end.dy - tp.height - 3, tp.width + 4, tp.height);
        canvas.drawRect(box, Paint()..color = colors.bg.withValues(alpha: 0.8));
        tp.paint(canvas, box.topLeft + const Offset(2, 0));
      }
    }
    // asgari debi
    if (data.minFlow != null && data.minFlow! > 0) {
      _dashed(canvas, Offset(x(data.minFlow!), top), Offset(x(data.minFlow!), top + mainH),
          Paint()
            ..color = colors.min
            ..strokeWidth = 1.4);
    }

    Path path(List<(double, double)> pts, double Function(double) ty) {
      final p = Path();
      var first = true;
      for (final pt in pts) {
        if (!pt.$2.isFinite) continue;
        final o = Offset(x(pt.$1), ty(pt.$2));
        if (first) {
          p.moveTo(o.dx, o.dy);
          first = false;
        } else {
          p.lineTo(o.dx, o.dy);
        }
      }
      return p;
    }

    Paint line(Color c, double wd) => Paint()
      ..color = c
      ..strokeWidth = wd
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    // verim (sağ eksen 0–100 %)
    double yE(double e) => top + mainH - e * mainH;
    if (showEta) {
      canvas.drawPath(path(data.eta!, yE), line(colors.eta.withValues(alpha: 0.9), 2));
    }
    if (data.system != null) {
      canvas.drawPath(path(data.system!, yM), line(colors.system, 2.4));
    }
    if (data.base != null) {
      _dashedPath(canvas, path(data.base!, yM), line(colors.pump.withValues(alpha: 0.45), 1.6));
    }
    if (data.raw != null) {
      _dashedPath(canvas, path(data.raw!, yM), line(colors.text.withValues(alpha: 0.75), 1.6));
    }
    for (final (dia, l) in data.family) {
      if (l.length < 2) continue;
      canvas.drawPath(path(l, yM), line(colors.pump.withValues(alpha: 0.5), 1.3));
      final tp = _tp('Ø ${fmt.dia?.call(dia) ?? fmt.num(dia * 1000, 0)}', 10, colors.pump.withValues(alpha: 0.9),
          w: FontWeight.w700);
      // etiket eğrinin başında, çizginin hemen altında
      final at = l[math.min(l.length - 1, l.length ~/ 12)];
      tp.paint(canvas, Offset(x(at.$1), yM(at.$2) + 2));
    }
    for (final m in data.members) {
      canvas.drawPath(path(m, yM), line(colors.pump.withValues(alpha: 0.45), 1.6));
    }
    if (data.combined != null) {
      canvas.drawPath(path(data.combined!, yM), line(colors.pump, 3));
    } else if (data.pump.isNotEmpty) {
      canvas.drawPath(path(data.pump, yM), line(colors.pump, 3));
    }
    for (final m in data.marks) {
      canvas.drawCircle(Offset(x(m.$1), yM(m.$2)), 3.2, Paint()..color = colors.pump);
    }
    if (show.contains('bep') && data.bep != null) {
      final c = Offset(x(data.bep!.$1), yM(data.bep!.$2));
      final d = Path()
        ..moveTo(c.dx, c.dy - 7)
        ..lineTo(c.dx + 7, c.dy)
        ..lineTo(c.dx, c.dy + 7)
        ..lineTo(c.dx - 7, c.dy)
        ..close();
      canvas.drawPath(d, Paint()..color = colors.eta);
      canvas.drawPath(d, line(colors.bg, 1.5));
    }
    if (data.op != null) {
      final c = Offset(x(data.op!.$1), yM(data.op!.$2));
      canvas.drawCircle(c, 8, Paint()..color = colors.op);
      canvas.drawCircle(c, 8, line(colors.bg, 2.5));
    }
    canvas.restore();

    // sol eksen başlığı + sağ verim ekseni
    final ht = _tp('${fmt.labels[1]} [${fmt.hUnit}]', 11, colors.text, w: FontWeight.w700);
    canvas.save();
    canvas.translate(4, top + mainH / 2 + ht.width / 2);
    canvas.rotate(-math.pi / 2);
    ht.paint(canvas, Offset.zero);
    canvas.restore();
    if (showEta) {
      for (var e = 0; e <= 100; e += 20) {
        final py = yE(e / 100);
        final tp = _tp('$e', 11, colors.eta);
        tp.paint(canvas, Offset(left + w + 6, py - tp.height / 2));
      }
      final et = _tp('${fmt.labels[2]} %', 11, colors.eta, w: FontWeight.w700);
      canvas.save();
      canvas.translate(size.width - 2, top + mainH / 2 - et.width / 2);
      canvas.rotate(math.pi / 2);
      et.paint(canvas, Offset.zero);
      canvas.restore();
    }

    // ---- alt grafikler ----
    var y0 = top + mainH + gap;
    for (final s in subs) {
      final pts = s == 'npshr' ? data.npshr! : data.power!;
      final k = s == 'npshr' ? fmt.hk : fmt.pk;
      final col = s == 'npshr' ? colors.npshr : colors.power;
      var mx = 0.0;
      for (final p in pts) {
        if (p.$1 >= v.q0 && p.$1 <= v.q1 && p.$2.isFinite) mx = math.max(mx, p.$2);
      }
      if (mx <= 0) mx = 1;
      mx *= 1.15;
      final r = Rect.fromLTWH(left, y0, w, subH);
      double ys(double val) => r.bottom - val / mx * subH;
      final st = _niceStep(mx * k, 2);
      final dg = _digitsFor(st);
      for (var t = 0.0; t <= mx * k + 1e-9; t += st) {
        final py = ys(t / k);
        canvas.drawLine(Offset(left, py), Offset(left + w, py), grid);
        final tp = _tp(fmt.num(t, dg), 10, colors.text);
        tp.paint(canvas, Offset(left - tp.width - 6, py - tp.height / 2));
      }
      frame(r);
      canvas.save();
      canvas.clipRect(r);
      canvas.drawPath(path(pts, ys), line(col, 2.2));
      if (data.op != null) {
        final f = s == 'npshr' ? data.npshrAt : data.powerAt;
        final val = f?.call(data.op!.$1);
        if (val != null) {
          canvas.drawCircle(Offset(x(data.op!.$1), ys(val)), 5, Paint()..color = colors.op);
        }
      }
      canvas.restore();
      final lab = _tp('${s == 'npshr' ? fmt.labels[3] : fmt.labels[4]} [${s == 'npshr' ? fmt.hUnit : fmt.pUnit}]',
          10, col,
          w: FontWeight.w700);
      lab.paint(canvas, Offset(left + 6, y0 + 2));
      y0 += subH + gap;
    }

    // x etiketleri (en alt)
    final bottomY = y0 - gap;
    for (final t in xs) {
      final tp = _tp(fmt.num(t, qDig), 11, colors.text);
      tp.paint(canvas, Offset(x(t / fmt.qk) - tp.width / 2, bottomY + 4));
    }
    final qt = _tp('${fmt.labels[0]} [${fmt.qUnit}]', 11, colors.text, w: FontWeight.w700);
    qt.paint(canvas, Offset(left + w / 2 - qt.width / 2, bottomY + 4 + 15 * textScale));

    // ---- değer okuma ----
    final rq = readQ;
    if (rq != null && rq >= v.q0 && rq <= v.q1) {
      final px = x(rq);
      canvas.drawLine(Offset(px, top), Offset(px, bottomY),
          Paint()
            ..color = colors.text
            ..strokeWidth = 1);
      final lines = <(String, Color)>[
        ('${fmt.labels[0]}: ${fmt.num(rq * fmt.qk, qDig + 1)} ${fmt.qUnit}', colors.text),
      ];
      final hp = data.headAt?.call(rq);
      if (hp != null && hp.isFinite) {
        lines.add(('${fmt.labels[6]}: ${fmt.num(hp * fmt.hk, hDig + 2)} ${fmt.hUnit}', colors.pump));
        canvas.drawCircle(Offset(px, yM(hp)), 4.5, Paint()..color = colors.pump);
      }
      final hsys = data.sysAt?.call(rq);
      if (hsys != null && hsys.isFinite) {
        lines.add(('${fmt.labels[5]}: ${fmt.num(hsys * fmt.hk, hDig + 2)} ${fmt.hUnit}', colors.system));
        canvas.drawCircle(Offset(px, yM(hsys)), 4.5, Paint()..color = colors.system);
      }
      final e = data.etaAt?.call(rq);
      if (e != null) lines.add(('${fmt.labels[2]}: ${fmt.num(e * 100, 1)} %', colors.eta));
      final n = data.npshrAt?.call(rq);
      if (n != null) lines.add(('${fmt.labels[3]}: ${fmt.num(n * fmt.hk, 2)} ${fmt.hUnit}', colors.npshr));
      final p = data.powerAt?.call(rq);
      if (p != null) lines.add(('${fmt.labels[4]}: ${fmt.num(p * fmt.pk, 2)} ${fmt.pUnit}', colors.power));
      final tps = [for (final l in lines) _tp(l.$1, 12, l.$2, w: FontWeight.w600)];
      final bw = tps.map((e) => e.width).reduce(math.max) + 16;
      final bh = tps.fold(0.0, (s, e) => s + e.height + 2) + 12;
      var bx = px + 10;
      if (bx + bw > left + w) bx = px - 10 - bw;
      bx = bx.clamp(left, math.max(left, left + w - bw));
      final box = RRect.fromRectAndRadius(Rect.fromLTWH(bx, top + 6, bw, bh), const Radius.circular(8));
      canvas.drawRRect(box, Paint()..color = colors.bg.withValues(alpha: 0.94));
      canvas.drawRRect(box, line(colors.axis, 1));
      var ty = top + 12;
      for (final tp in tps) {
        tp.paint(canvas, Offset(bx + 8, ty));
        ty += tp.height + 2;
      }
    }
    canvas.restore();
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p) {
    final d = (b - a).distance;
    if (d <= 0) return;
    final dir = (b - a) / d;
    for (var s = 0.0; s < d; s += 9) {
      c.drawLine(a + dir * s, a + dir * math.min(d, s + 5), p);
    }
  }

  void _dashedPath(Canvas c, Path path, Paint p) {
    for (final m in path.computeMetrics()) {
      for (var s = 0.0; s < m.length; s += 10) {
        c.drawPath(m.extractPath(s, math.min(m.length, s + 6)), p);
      }
    }
  }

  @override
  bool shouldRepaint(PumpChartPainter old) => true;
}

/// Etkileşimli grafik.
class PumpChart extends StatefulWidget {
  const PumpChart({
    super.key,
    required this.data,
    required this.fmt,
    required this.show,
    this.height = 380,
    this.semantics = '',
  });

  final PumpChartData data;
  final ChartFmt fmt;
  final Set<String> show;
  final double height;

  /// Ekran okuyucu özeti.
  final String semantics;

  @override
  State<PumpChart> createState() => _PumpChartState();
}

class _PumpChartState extends State<PumpChart> {
  ChartView? _view;
  double? _readQ;
  PumpChartPainter? _painter;
  ChartView? _startView;
  Offset? _startFocal;

  ChartView _full() {
    final p = PumpChartPainter(
        data: widget.data, fmt: widget.fmt, colors: ChartColors.light, show: widget.show);
    return ChartView(0, widget.data.qMax, 0, p._hTop());
  }

  void _read(Offset local) {
    final p = _painter;
    if (p == null || p.plot.width <= 0) return;
    final f = ((local.dx - p.plot.left) / p.plot.width).clamp(0.0, 1.0);
    setState(() => _readQ = p.vq0 + f * (p.vq1 - p.vq0));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    final painter = PumpChartPainter(
      data: widget.data,
      fmt: widget.fmt,
      colors: ChartColors.of(cs),
      show: widget.show,
      view: _view,
      readQ: _readQ,
      textScale: scale,
    );
    _painter = painter;
    return Semantics(
      label: widget.semantics,
      image: true,
      child: SizedBox(
        height: widget.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: GestureDetector(
            onTapDown: (d) => _read(d.localPosition),
            onDoubleTap: () => setState(() {
              _view = null;
              _readQ = null;
            }),
            onScaleStart: (d) {
              _startView = _view ?? _full();
              _startFocal = d.localFocalPoint;
              if (d.pointerCount < 2) _read(d.localFocalPoint);
            },
            onScaleUpdate: (d) {
              if (d.pointerCount < 2) {
                _read(d.localFocalPoint);
                return;
              }
              final sv = _startView, sf = _startFocal, p = _painter;
              if (sv == null || sf == null || p == null || p.plot.width <= 0) return;
              final s = d.scale.clamp(0.2, 20.0);
              final fx = ((sf.dx - p.plot.left) / p.plot.width).clamp(0.0, 1.0);
              final fy = ((p.plot.bottom - sf.dy) / p.plot.height).clamp(0.0, 1.0);
              final qw = (sv.q1 - sv.q0) / s, hw = (sv.h1 - sv.h0) / s;
              final dq = -(d.localFocalPoint.dx - sf.dx) / p.plot.width * qw;
              final dh = (d.localFocalPoint.dy - sf.dy) / p.plot.height * hw;
              final full = _full();
              var q0 = sv.q0 + (sv.q1 - sv.q0) * fx - qw * fx + dq;
              var h0 = sv.h0 + (sv.h1 - sv.h0) * fy - hw * fy + dh;
              final qwC = math.min(qw, full.q1), hwC = math.min(hw, full.h1);
              q0 = q0.clamp(0.0, math.max(0.0, full.q1 - qwC));
              h0 = h0.clamp(0.0, math.max(0.0, full.h1 - hwC));
              setState(() => _view = ChartView(q0, q0 + qwC, h0, h0 + hwC));
            },
            child: CustomPaint(painter: painter, size: Size.infinite),
          ),
        ),
      ),
    );
  }
}

/// Grafiği PNG olarak üretir (PDF veri sayfası için; açık palet).
Future<Uint8List> renderChartPng(PumpChartData data, ChartFmt fmt, Set<String> show,
    {double width = 900, double height = 560}) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, width, height));
  PumpChartPainter(data: data, fmt: fmt, colors: ChartColors.light, show: show, textScale: 1.3)
      .paint(canvas, Size(width, height));
  final img = await rec.endRecording().toImage(width.round(), height.round());
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

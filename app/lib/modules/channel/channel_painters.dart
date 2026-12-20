import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'channel_core.dart';

/// Su rengi (tema bağımsız mavi tonu).
Color waterColor(ColorScheme cs) =>
    cs.brightness == Brightness.dark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);

TextPainter _tp(String s, double size, Color c, {FontWeight w = FontWeight.w600}) => TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: c, fontWeight: w)),
      textDirection: TextDirection.ltr,
    )..layout();

void _dashed(Canvas canvas, Offset a, Offset b, Paint p, {double dash = 7, double gap = 5}) {
  final d = b - a;
  final len = d.distance;
  if (len <= 0) return;
  final u = d / len;
  for (var s = 0.0; s < len; s += dash + gap) {
    canvas.drawLine(a + u * s, a + u * math.min(s + dash, len), p);
  }
}

/// Ölçekli kesit çizimi: duvarlar, su (normal derinlik), kritik derinlik kesik çizgisi.
class CrossSectionPainter extends CustomPainter {
  CrossSectionPainter({
    required this.section,
    required this.depth,
    required this.cs,
    this.criticalDepth,
    this.depthLabel = '',
    this.critLabel = '',
    this.widthLabel = '',
  });

  final ChannelSection section;
  final double depth;
  final double? criticalDepth;
  final ColorScheme cs;
  final String depthLabel, critLabel, widthLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final s = section;
    if (!s.isValid) return;
    final y = depth.isFinite ? math.max(0.0, depth) : 0.0;
    final yc = criticalDepth;
    double hTot;
    if (s.isClosed) {
      hTot = s.depthLimit;
    } else {
      hTot = s.height > 0
          ? math.max(s.height, y)
          : math.max(y, yc ?? 0) * 1.35;
      if (!(hTot > 0)) hTot = 1;
    }
    final b = s.kind == SectionKind.triangular ? 0.0 : s.width;
    final wTot = switch (s.kind) {
      SectionKind.circular => s.diameter,
      SectionKind.rectTube || SectionKind.rectangular => s.width,
      _ => b + (s.zLeft + s.zRight) * hTot,
    };
    const padX = 56.0, padTop = 14.0, padBot = 30.0;
    final scale = math.min((size.width - 2 * padX) / wTot, (size.height - padTop - padBot) / hTot);
    if (!(scale > 0) || !scale.isFinite) return;
    final ox = (size.width - wTot * scale) / 2;
    final oy = size.height - padBot;
    Offset p(double x, double yy) => Offset(ox + x * scale, oy - yy * scale);

    final wall = Paint()
      ..color = cs.onSurface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final water = Paint()..color = waterColor(cs).withValues(alpha: 0.35);
    final surface = Paint()
      ..color = waterColor(cs)
      ..strokeWidth = 2.4;

    // Kesit iç çizgisi ve su alanı
    Path outline;
    Path inside;
    double Function(double) xl, xr;
    switch (s.kind) {
      case SectionKind.circular:
        final c = p(s.diameter / 2, s.diameter / 2);
        final r = s.diameter / 2 * scale;
        inside = Path()..addOval(Rect.fromCircle(center: c, radius: r));
        outline = inside;
        xl = (yy) => s.diameter / 2 - math.sqrt(math.max(0, yy * (s.diameter - yy)));
        xr = (yy) => s.diameter / 2 + math.sqrt(math.max(0, yy * (s.diameter - yy)));
      case SectionKind.rectTube:
        inside = Path()..addRect(Rect.fromPoints(p(0, 0), p(s.width, s.height)));
        outline = inside;
        xl = (_) => 0;
        xr = (_) => s.width;
      case SectionKind.rectangular:
      case SectionKind.trapezoidal:
      case SectionKind.triangular:
        final x0 = s.kind == SectionKind.rectangular ? 0.0 : s.zLeft * hTot;
        final zl = s.kind == SectionKind.rectangular ? 0.0 : s.zLeft;
        final zr = s.kind == SectionKind.rectangular ? 0.0 : s.zRight;
        final bb = s.kind == SectionKind.rectangular ? s.width : b;
        outline = Path()
          ..moveTo(p(x0 - zl * hTot, hTot).dx, p(0, hTot).dy)
          ..lineTo(p(x0, 0).dx, p(0, 0).dy)
          ..lineTo(p(x0 + bb, 0).dx, p(0, 0).dy)
          ..lineTo(p(x0 + bb + zr * hTot, hTot).dx, p(0, hTot).dy);
        inside = Path.from(outline)..close();
        xl = (yy) => x0 - zl * yy;
        xr = (yy) => x0 + bb + zr * yy;
    }
    // Zemin gölgesi (açık kanal) — sade dolgu
    if (!s.isClosed) {
      final ground = Path.from(outline)
        ..lineTo(size.width, p(0, hTot).dy)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..lineTo(0, p(0, hTot).dy)
        ..close();
      canvas.drawPath(ground, Paint()..color = cs.surfaceContainerHighest);
    }
    if (y > 0) {
      final wy = math.min(y, hTot);
      final clip = Path()..addRect(Rect.fromLTRB(0, p(0, wy).dy, size.width, oy + 1));
      canvas.drawPath(Path.combine(PathOperation.intersect, inside, clip), water);
      if (!(s.isClosed && wy >= hTot)) {
        canvas.drawLine(p(xl(wy), wy), p(xr(wy), wy), surface);
      }
    }
    canvas.drawPath(outline, wall);

    // Kritik derinlik
    if (yc != null && yc > 0 && yc <= hTot) {
      final cp = Paint()
        ..color = warnColor(cs)
        ..strokeWidth = 1.8;
      _dashed(canvas, p(xl(yc), yc) - const Offset(14, 0), p(xr(yc), yc) + const Offset(14, 0), cp);
      if (critLabel.isNotEmpty) {
        final tp = _tp(critLabel, 12, warnColor(cs));
        final a = p(xr(yc), yc) + const Offset(18, 0);
        tp.paint(canvas, Offset(math.min(a.dx, size.width - tp.width), a.dy - tp.height / 2));
      }
    }
    // Derinlik ölçü çizgisi (solda)
    if (y > 0 && depthLabel.isNotEmpty) {
      final wy = math.min(y, hTot);
      final x = p(xl(wy), 0).dx - 16;
      final dim = Paint()
        ..color = waterColor(cs)
        ..strokeWidth = 1.4;
      final a = Offset(x, p(0, 0).dy), c = Offset(x, p(0, wy).dy);
      canvas.drawLine(a, c, dim);
      canvas.drawLine(a - const Offset(5, 0), a + const Offset(5, 0), dim);
      canvas.drawLine(c - const Offset(5, 0), c + const Offset(5, 0), dim);
      final tp = _tp(depthLabel, 12, waterColor(cs));
      tp.paint(canvas, Offset(math.max(0, x - tp.width - 6), (a.dy + c.dy) / 2 - tp.height / 2));
    }
    if (widthLabel.isNotEmpty) {
      final tp = _tp(widthLabel, 12, cs.onSurfaceVariant, w: FontWeight.w500);
      tp.paint(canvas, Offset((size.width - tp.width) / 2, size.height - tp.height - 4));
    }
  }

  @override
  bool shouldRepaint(CrossSectionPainter old) =>
      old.section != section ||
      old.depth != depth ||
      old.criticalDepth != criticalDepth ||
      old.cs != cs ||
      old.depthLabel != depthLabel ||
      old.critLabel != critLabel ||
      old.widthLabel != widthLabel;
}

/// Uyarı rengi (kritik derinlik çizgisi).
Color warnColor(ColorScheme cs) =>
    cs.brightness == Brightness.dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);

/// Kesit tipi simgesi (kesit seçici düğmeleri için).
class SectionIconPainter extends CustomPainter {
  SectionIconPainter(this.kind, this.color);
  final String kind; // rect | trap | tri | tube | circ
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final pt = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color.withValues(alpha: 0.25);
    switch (kind) {
      case 'circ':
        final c = Offset(w / 2, h / 2);
        final r = math.min(w, h) / 2 - 2;
        final circle = Path()..addOval(Rect.fromCircle(center: c, radius: r));
        canvas.drawPath(
            Path.combine(PathOperation.intersect, circle,
                Path()..addRect(Rect.fromLTRB(0, c.dy + r * 0.1, w, h))),
            fill);
        canvas.drawPath(circle, pt);
      case 'tube':
        final r = Rect.fromLTRB(3, 4, w - 3, h - 4);
        canvas.drawRect(Rect.fromLTRB(r.left, r.top + r.height * 0.45, r.right, r.bottom), fill);
        canvas.drawRect(r, pt);
      case 'rect':
        canvas.drawRect(Rect.fromLTRB(6, h * 0.45, w - 6, h - 4), fill);
        canvas.drawPath(
            Path()
              ..moveTo(6, 3)
              ..lineTo(6, h - 4)
              ..lineTo(w - 6, h - 4)
              ..lineTo(w - 6, 3),
            pt);
      case 'trap':
        canvas.drawPath(
            Path()
              ..moveTo(w * 0.22, h * 0.45)
              ..lineTo(w * 0.32, h - 4)
              ..lineTo(w * 0.68, h - 4)
              ..lineTo(w * 0.78, h * 0.45)
              ..close(),
            fill);
        canvas.drawPath(
            Path()
              ..moveTo(2, 3)
              ..lineTo(w * 0.32, h - 4)
              ..lineTo(w * 0.68, h - 4)
              ..lineTo(w - 2, 3),
            pt);
      default: // tri
        canvas.drawPath(
            Path()
              ..moveTo(w * 0.27, h * 0.45)
              ..lineTo(w / 2, h - 4)
              ..lineTo(w * 0.73, h * 0.45)
              ..close(),
            fill);
        canvas.drawPath(
            Path()
              ..moveTo(3, 3)
              ..lineTo(w / 2, h - 4)
              ..lineTo(w - 3, 3),
            pt);
    }
  }

  @override
  bool shouldRepaint(SectionIconPainter old) => old.kind != kind || old.color != color;
}

/// Savak önden görünüş: savak levhası, ağız şekli ve tepe üstündeki su yükü.
class WeirPainter extends CustomPainter {
  WeirPainter({
    required this.kind,
    required this.cs,
    this.crestLength = 1,
    this.head = 0.2,
    this.angleDeg = 90,
    this.headLabel = '',
    this.lengthLabel = '',
  });

  final WeirKind kind;
  final ColorScheme cs;
  final double crestLength, head, angleDeg;
  final String headLabel, lengthLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final plate = Paint()..color = cs.surfaceContainerHighest;
    final edge = Paint()
      ..color = cs.onSurface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeJoin = StrokeJoin.round;
    final water = Paint()..color = waterColor(cs).withValues(alpha: 0.4);

    // Oranlar (ölçeksiz şema; yük/genişlik oranı korunur, okunabilirlik için sınırlandırılır)
    final crestY = h * 0.62;
    final channelL = w * 0.08, channelR = w * 0.92;
    final ratio = kind == WeirKind.vNotch
        ? 0.5
        : (crestLength > 0 ? (head / crestLength).clamp(0.08, 0.6) : 0.2);
    double openW;
    if (kind == WeirKind.rectangularSuppressed) {
      openW = channelR - channelL;
    } else if (kind == WeirKind.vNotch) {
      openW = 0;
    } else {
      openW = (channelR - channelL) * 0.62;
    }
    final cx = w / 2;
    final headPx = kind == WeirKind.vNotch
        ? h * 0.42
        : math.min(h * 0.42, math.max(16.0, (openW > 0 ? openW : w * 0.5) * ratio));
    final topY = crestY - headPx - 14;

    // Savak levhası (ağzı çıkarılmış)
    final plateRect = Path()..addRect(Rect.fromLTRB(channelL, topY, channelR, h - 6));
    Path notch;
    switch (kind) {
      case WeirKind.rectangularContracted:
      case WeirKind.rectangularSuppressed:
        notch = Path()..addRect(Rect.fromLTRB(cx - openW / 2, topY - 2, cx + openW / 2, crestY));
      case WeirKind.cipolletti:
        final off = (crestY - topY) / 4; // 1:4 yan eğim
        notch = Path()
          ..moveTo(cx - openW / 2 - off, topY - 2)
          ..lineTo(cx - openW / 2, crestY)
          ..lineTo(cx + openW / 2, crestY)
          ..lineTo(cx + openW / 2 + off, topY - 2)
          ..close();
      case WeirKind.vNotch:
        final half = math.tan(angleDeg.clamp(10, 170) * math.pi / 360) * (crestY - topY);
        notch = Path()
          ..moveTo(cx - half, topY - 2)
          ..lineTo(cx, crestY)
          ..lineTo(cx + half, topY - 2)
          ..close();
    }
    final plateShape = Path.combine(PathOperation.difference, plateRect, notch);
    // Arkadaki su (savak tepesinin üstünde headPx kadar)
    final waterTop = crestY - headPx;
    canvas.drawRect(Rect.fromLTRB(channelL, waterTop, channelR, h - 6), water);
    canvas.drawPath(plateShape, plate);
    canvas.drawPath(plateShape, edge);
    canvas.drawLine(Offset(channelL, waterTop), Offset(channelR, waterTop),
        Paint()
          ..color = waterColor(cs)
          ..strokeWidth = 2.2);
    // Kanal yan duvarları
    final side = Paint()
      ..color = cs.onSurface
      ..strokeWidth = 4;
    canvas.drawLine(Offset(channelL, 4), Offset(channelL, h - 6), side);
    canvas.drawLine(Offset(channelR, 4), Offset(channelR, h - 6), side);

    // H ölçüsü
    final dim = Paint()
      ..color = waterColor(cs)
      ..strokeWidth = 1.4;
    final x = channelR - 18;
    canvas.drawLine(Offset(x, waterTop), Offset(x, crestY), dim);
    canvas.drawLine(Offset(x - 5, waterTop), Offset(x + 5, waterTop), dim);
    canvas.drawLine(Offset(x - 5, crestY), Offset(x + 5, crestY), dim);
    _dashed(canvas, Offset(cx, crestY), Offset(x, crestY), dim, dash: 4, gap: 4);
    if (headLabel.isNotEmpty) {
      final tp = _tp(headLabel, 12, waterColor(cs));
      tp.paint(canvas, Offset(x - tp.width - 8, (waterTop + crestY) / 2 - tp.height / 2));
    }
    if (lengthLabel.isNotEmpty && kind != WeirKind.vNotch) {
      final y = crestY + 14;
      final l = cx - openW / 2, r = cx + openW / 2;
      final d2 = Paint()
        ..color = cs.onSurfaceVariant
        ..strokeWidth = 1.2;
      canvas.drawLine(Offset(l, y), Offset(r, y), d2);
      canvas.drawLine(Offset(l, y - 5), Offset(l, y + 5), d2);
      canvas.drawLine(Offset(r, y - 5), Offset(r, y + 5), d2);
      final tp = _tp(lengthLabel, 12, cs.onSurface);
      tp.paint(canvas, Offset(cx - tp.width / 2, y + 4));
    }
  }

  @override
  bool shouldRepaint(WeirPainter old) =>
      old.kind != kind ||
      old.cs != cs ||
      old.crestLength != crestLength ||
      old.head != head ||
      old.angleDeg != angleDeg ||
      old.headLabel != headLabel ||
      old.lengthLabel != lengthLabel;
}

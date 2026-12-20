/// Sayısallaştırma oturumu: görsel, eksen referansları, eğiklik düzeltmesi ve
/// okunan noktalar (basma, verim, NPSHr). Arayüzden bağımsızdır; aynı görselden
/// başka bir çark çapının eğrisi okunurken kalibrasyon yeniden kullanılır.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'pump_core.dart';
import 'pump_digitiser.dart';
import 'pump_imaging.dart';

/// Görselden okunan eğri.
enum DigSeries { head, eta, npshr }

/// Birleştirilmiş noktalar ve aktarılamayan okuma sayısı.
typedef DigMerge = ({List<PumpPoint> points, int dropped});

class DigitiserSession {
  DigitiserSession(this.image);

  /// Görsel (özgün, düzeltilmemiş).
  final Image image;

  /// Eğik görsel düzeltmesi: dört köşe, bilinen eksen değerlerinin kesişimleri.
  bool skew = false;

  /// Köşeler [görsel pikseli]: sol alt (X1,Y1), sağ alt (X2,Y1), sağ üst (X2,Y2),
  /// sol üst (X1,Y2).
  final List<Offset?> corners = [null, null, null, null];

  /// Düz görselde eksen referansları [görsel pikseli].
  Offset? x1, x2, y1, y2;

  /// Debi ve basma ekseni değerleri (SI).
  double? vx1 = 0, vx2, vy1 = 0, vy2;
  bool xLog = false, yLog = false;

  /// Verim ve NPSHr eğrilerinin kendi değer eksenleri: iki referans ve değeri
  /// (verim 0–1, NPSHr m). Debi ekseni ortaktır.
  Offset? e1, e2, n1, n2;
  double? ve1 = 0, ve2, vn1 = 0, vn2;

  /// Okunan noktalar [görsel pikseli].
  final Map<DigSeries, List<Offset>> pts = {for (final s in DigSeries.values) s: []};

  /// Kalibrasyonu koruyup okunan noktaları siler (yeni eğri için).
  void clearPoints() {
    for (final l in pts.values) {
      l.clear();
    }
  }

  // ---- düzlem ----

  List<Offset>? get _quad => corners.any((c) => c == null) ? null : [for (final c in corners) c!];

  /// Düzeltilmiş dörtgenin boyu (karşılıklı kenarların ortalaması) [px].
  Size? get rectSize {
    final q = _quad;
    if (q == null) return null;
    return Size(((q[0] - q[1]).distance + (q[3] - q[2]).distance) / 2,
        ((q[0] - q[3]).distance + (q[1] - q[2]).distance) / 2);
  }

  List<Offset> _target(Size s) => [Offset(0, s.height), Offset(s.width, s.height), Offset(s.width, 0), Offset.zero];

  /// Görsel → düzeltilmiş düzlem (düzeltme kapalı ya da köşeler geçersizse null).
  Homography? get homography {
    final q = _quad, s = rectSize;
    if (!skew || q == null || s == null) return null;
    return Homography.fromPoints(q, _target(s));
  }

  /// Düzeltilmiş düzlem → görsel.
  Homography? get inverse {
    final q = _quad, s = rectSize;
    if (!skew || q == null || s == null) return null;
    return Homography.fromPoints(_target(s), q);
  }

  /// Köşelerin hepsi işaretli ama dörtgen kullanılamıyor (sıra yanlış ya da çok dar).
  bool get badCorners => skew && _quad != null && homography == null;

  /// Görsel pikseli → ölçüm düzlemi (düzeltme yoksa aynısı).
  Offset? plane(Offset p) {
    if (!skew) return p;
    return homography?.map(p);
  }

  // ---- eksenler (ölçüm düzleminde) ----

  static AxisCal? _cal(double? p1, double? v1, double? p2, double? v2, {bool log = false}) {
    if (p1 == null || p2 == null || v1 == null || v2 == null) return null;
    final c = AxisCal(p1, v1, p2, v2, log: log);
    return c.valid ? c : null;
  }

  AxisCal? get xCal {
    if (skew) {
      return homography == null ? null : _cal(0, vx1, rectSize!.width, vx2, log: xLog);
    }
    return _cal(x1?.dx, vx1, x2?.dx, vx2, log: xLog);
  }

  AxisCal? get yCal {
    if (skew) {
      return homography == null ? null : _cal(rectSize!.height, vy1, 0, vy2, log: yLog);
    }
    return _cal(y1?.dy, vy1, y2?.dy, vy2, log: yLog);
  }

  AxisCal? _own(Offset? a, double? va, Offset? b, double? vb) =>
      _cal(a == null ? null : plane(a)?.dy, va, b == null ? null : plane(b)?.dy, vb);

  AxisCal? get etaCal => _own(e1, ve1, e2, ve2);
  AxisCal? get npshrCal => _own(n1, vn1, n2, vn2);

  /// Seçili serinin değer ekseni.
  AxisCal? valueCal(DigSeries s) => switch (s) {
        DigSeries.head => yCal,
        DigSeries.eta => etaCal,
        DigSeries.npshr => npshrCal,
      };

  bool get calibrated => xCal != null && yCal != null;

  /// Bir serinin okunan (debi, değer) çiftleri, debiye göre sıralı; negatifler
  /// sıfıra, verim 1'e kırpılır. Kalibrasyon eksikse boş.
  List<(double, double)> values(DigSeries s) {
    final x = xCal, v = valueCal(s);
    if (x == null || v == null) return const [];
    final out = <(double, double)>[];
    for (final p in pts[s]!) {
      final o = plane(p);
      if (o == null) continue;
      final q = x.value(o.dx), y = v.value(o.dy);
      if (!q.isFinite || !y.isFinite) continue;
      out.add((math.max(0, q), s == DigSeries.eta ? y.clamp(0.0, 1.0) : math.max(0, y)));
    }
    return out..sort((a, b) => a.$1.compareTo(b.$1));
  }

  /// Üç seriyi tek nokta tablosunda birleştirir. Verim/NPSHr okunan her debide
  /// bir satır olur; o satırın basması uydurulan H–Q eğrisinden alınır (okunan
  /// verim değeri değişmez). Okuma bir basma noktasına çok yakınsa (aralığın
  /// %1'i) ayrı satır açılmaz, değer o debide uydurmadan alınır. H–Q eğrisinin
  /// debi aralığı dışındaki okumalar aktarılmaz ([DigMerge.dropped]).
  DigMerge merge() {
    final head = values(DigSeries.head);
    final base = [for (final p in head) PumpPoint(p.$1, p.$2)];
    if (head.length < 2 || head.last.$1 <= head.first.$1) return (points: base, dropped: 0);
    final f = FittedCurve.fit([for (final p in head) p.$1], [for (final p in head) p.$2]);
    final span = f.xMax - f.xMin, tol = 0.01 * span;
    var dropped = 0;
    // debi → (basma, verim, NPSHr)
    final rows = <double, (double, double?, double?)>{for (final p in head) p.$1: (p.$2, null, null)};
    for (final s in const [DigSeries.eta, DigSeries.npshr]) {
      final v = values(s);
      if (v.length < 2 || v.last.$1 <= v.first.$1) {
        dropped += pts[s]!.length;
        continue;
      }
      final g = FittedCurve.fit([for (final p in v) p.$1], [for (final p in v) p.$2]);
      void put(double q, double value) {
        final r = rows[q]!;
        rows[q] = s == DigSeries.eta ? (r.$1, value.clamp(0.0, 1.0), r.$3) : (r.$1, r.$2, math.max(0, value));
      }

      for (final (q, y) in v) {
        if (q < f.xMin - 2 * tol || q > f.xMax + 2 * tol) {
          dropped++;
          continue;
        }
        double? near;
        for (final k in rows.keys) {
          if ((k - q).abs() <= 2 * tol && (near == null || (k - q).abs() < (near - q).abs())) near = k;
        }
        if (near != null && ((near - q).abs() <= tol || q < f.xMin || q > f.xMax)) {
          put(near, near == q ? y : g.eval(near));
        } else {
          rows[q] = (f.eval(q), null, null);
          put(q, y);
        }
      }
    }
    final out = [for (final e in rows.entries) PumpPoint(e.key, e.value.$1, eta: e.value.$2, npshr: e.value.$3)]
      ..sort((a, b) => a.q.compareTo(b.q));
    return (points: out, dropped: dropped);
  }

  /// Serinin uydurulmuş eğrisi, görsel pikselleri olarak (önizleme).
  List<Offset>? fitPath(DigSeries s) {
    final v = values(s), x = xCal, y = valueCal(s);
    if (v.length < 2 || x == null || y == null || v.last.$1 <= v.first.$1) return null;
    final f = FittedCurve.fit([for (final p in v) p.$1], [for (final p in v) p.$2]);
    final inv = inverse;
    if (skew && inv == null) return null;
    return [
      for (var i = 0; i <= 60; i++)
        () {
          final q = f.xMin + (f.xMax - f.xMin) * i / 60;
          final o = Offset(x.pixel(q), y.pixel(f.eval(q)));
          return inv == null ? o : inv.map(o);
        }()
    ].where((o) => o.isFinite).toList();
  }

  /// Düzeltmenin denetimi için çerçeve ve 4×4 ızgara çizgileri [görsel pikseli].
  List<(Offset, Offset)> guideLines() {
    final inv = inverse, s = rectSize;
    if (inv == null || s == null) return const [];
    return [
      for (var i = 0; i <= 4; i++) ...[
        (inv.map(Offset(s.width * i / 4, 0)), inv.map(Offset(s.width * i / 4, s.height))),
        (inv.map(Offset(0, s.height * i / 4)), inv.map(Offset(s.width, s.height * i / 4))),
      ]
    ];
  }

  /// Sonuç: noktalar ile grafiğin altına konacak görsel ve kalibrasyonu. Eğik
  /// görselde dört köşe çevresi (her yanda %12 pay) düzeltilmiş olarak çizilir.
  Future<DigitiseResult> finish() async {
    final m = merge();
    final h = homography;
    final x = xCal, y = yCal;
    if (h == null || x == null || y == null) {
      return DigitiseResult(m.points, image: image, x: x, y: y, session: this);
    }
    final s = rectSize!;
    final dx = s.width * 0.12, dy = s.height * 0.12;
    final w = s.width + 2 * dx, hh = s.height + 2 * dy;
    final k = math.min(1.0, 1600 / math.max(w, hh));
    final img = await warpImage(image, h, math.max(1, (w * k).round()), math.max(1, (hh * k).round()),
        dx: dx, dy: dy, scale: k);
    AxisCal shift(AxisCal c, double d) => AxisCal((c.p1 + d) * k, c.v1, (c.p2 + d) * k, c.v2, log: c.log);
    return DigitiseResult(m.points, image: img, x: shift(x, dx), y: shift(y, dy), session: this);
  }
}

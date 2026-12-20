/// Açık kanal, kısmi dolu boru ve savak hesap çekirdeği (F10-1 … F10-7) — saf Dart, SI.
///
/// Birimler: uzunluk m, alan m², debi m³/s, hız m/s, eğim m/m, Manning n s/m^(1/3).
/// Kaynakta bulunmayan ayrıntılar açık kanal hidroliği literatüründen tamamlanmıştır
/// ve yorumlarda `genel-bilgi` olarak işaretlidir.
library;

import 'dart:math' as math;

/// Standart yerçekimi ivmesi, m/s².
const double gStd = 9.80665;

/// Kesit tipleri (kanal-kesit-tipleri.csv): kısmi/tam dolu daire boru, kısmi/tam dolu
/// dikdörtgen tüp, dikdörtgen açık kanal, düz tabanlı eğimli yanlı (trapez), V kanal.
enum SectionKind { circular, rectTube, rectangular, trapezoidal, triangular }

/// Bir derinlikteki ıslak kesit geometrisi (F10-2 … F10-5).
class SectionGeometry {
  const SectionGeometry({
    required this.depth,
    required this.area,
    required this.wettedPerimeter,
    required this.topWidth,
    this.pressurized = false,
  });

  /// Su derinliği y, m.
  final double depth;

  /// Islak alan A, m².
  final double area;

  /// Islak çevre P, m.
  final double wettedPerimeter;

  /// Serbest yüzey genişliği T, m (tam dolu kapalı kesitte 0).
  final double topWidth;

  /// Kapalı kesit tamamen dolu (serbest yüzey yok).
  final bool pressurized;

  /// Hidrolik yarıçap R = A/P, m.
  double get hydraulicRadius => wettedPerimeter > 0 ? area / wettedPerimeter : 0;

  /// Hidrolik derinlik D_h = A/T, m (T = 0 ise sonsuz).
  double get hydraulicDepth => topWidth > 0 ? area / topWidth : double.infinity;
}

/// Kanal / boru kesiti. Tüm ölçüler iç ölçü, m. Şevler z = yatay/düşey.
class ChannelSection {
  const ChannelSection._(
    this.kind, {
    this.diameter = 0,
    this.width = 0,
    this.height = 0,
    this.zLeft = 0,
    this.zRight = 0,
  });

  /// Daire kesitli boru, iç çap [diameter].
  const ChannelSection.circular(double diameter)
      : this._(SectionKind.circular, diameter: diameter);

  /// Kapalı dikdörtgen tüp, iç genişlik [width] × iç yükseklik [height].
  const ChannelSection.rectTube(double width, double height)
      : this._(SectionKind.rectTube, width: width, height: height);

  /// Açık dikdörtgen kanal; [height] kanal derinliği (0 = sınırsız; yalnız çizim ve hacim için).
  const ChannelSection.rectangular(double width, {double height = 0})
      : this._(SectionKind.rectangular, width: width, height: height);

  /// Trapez kanal: taban [bottomWidth], sol/sağ şev z (yatay:düşey).
  const ChannelSection.trapezoidal(double bottomWidth, double zLeft, double zRight,
      {double height = 0})
      : this._(SectionKind.trapezoidal,
            width: bottomWidth, zLeft: zLeft, zRight: zRight, height: height);

  /// V (üçgen) kanal: sol/sağ şev z (yatay:düşey), taban genişliği 0.
  const ChannelSection.triangular(double zLeft, double zRight, {double height = 0})
      : this._(SectionKind.triangular, zLeft: zLeft, zRight: zRight, height: height);

  final SectionKind kind;

  /// Daire iç çapı D, m.
  final double diameter;

  /// Dikdörtgen genişliği / trapez taban genişliği b, m.
  final double width;

  /// İç yükseklik (tüp) veya kanal derinliği (açık kesitte 0 = sınırsız), m.
  final double height;

  /// Sol ve sağ şev z (yatay/düşey).
  final double zLeft, zRight;

  /// Kapalı kesit mi (daire boru, dikdörtgen tüp)?
  bool get isClosed => kind == SectionKind.circular || kind == SectionKind.rectTube;

  /// Serbest yüzeyli akış için en büyük derinlik, m (sınırsız açık kanalda ∞).
  double get depthLimit {
    switch (kind) {
      case SectionKind.circular:
        return diameter;
      case SectionKind.rectTube:
        return height;
      case SectionKind.rectangular:
      case SectionKind.trapezoidal:
      case SectionKind.triangular:
        return height > 0 ? height : double.infinity;
    }
  }

  /// Kesit ölçüleri geçerli mi?
  bool get isValid {
    bool ok(double v) => v.isFinite && v > 0;
    bool okZ(double v) => v.isFinite && v >= 0;
    final hOk = height.isFinite && height >= 0;
    switch (kind) {
      case SectionKind.circular:
        return ok(diameter);
      case SectionKind.rectTube:
        return ok(width) && ok(height);
      case SectionKind.rectangular:
        return ok(width) && hOk;
      case SectionKind.trapezoidal:
        return ok(width) && okZ(zLeft) && okZ(zRight) && hOk;
      case SectionKind.triangular:
        return okZ(zLeft) && okZ(zRight) && zLeft + zRight > 0 && hOk;
    }
  }

  /// Ölçek katsayısı [k] ile benzer kesit (şevler değişmez).
  ChannelSection scaled(double k) => ChannelSection._(kind,
      diameter: diameter * k,
      width: width * k,
      height: height * k,
      zLeft: zLeft,
      zRight: zRight);

  /// Genişliği / taban genişliğini değiştirilmiş kopya.
  ChannelSection withWidth(double b) => ChannelSection._(kind,
      diameter: diameter, width: b, height: height, zLeft: zLeft, zRight: zRight);

  /// [y] derinliğinde serbest yüzeyli ıslak geometri (F10-2…F10-5).
  ///
  /// Kapalı kesitte y ≥ iç yükseklik verilirse tam dolu (basınçlı) geometri döner:
  /// daire A = πD²/4, P = πD; tüp A = b·h, P = 2(b + h) (F10-2, F10-3).
  SectionGeometry at(double y) {
    if (!(y > 0)) {
      return const SectionGeometry(depth: 0, area: 0, wettedPerimeter: 0, topWidth: 0);
    }
    switch (kind) {
      case SectionKind.circular:
        final d = diameter;
        if (y >= d) return full;
        // F10-2: θ = 2·acos(1 − 2y/D), A = D²/8(θ − sinθ), P = Dθ/2, T = D·sin(θ/2)
        final th = 2 * math.acos(1 - 2 * y / d);
        return SectionGeometry(
          depth: y,
          area: d * d / 8 * (th - math.sin(th)),
          wettedPerimeter: d * th / 2,
          topWidth: d * math.sin(th / 2),
        );
      case SectionKind.rectTube:
        if (y >= height) return full;
        return SectionGeometry(
            depth: y, area: width * y, wettedPerimeter: width + 2 * y, topWidth: width);
      case SectionKind.rectangular:
        // F10-3: A = b·y, P = b + 2y
        return SectionGeometry(
            depth: y, area: width * y, wettedPerimeter: width + 2 * y, topWidth: width);
      case SectionKind.trapezoidal:
      case SectionKind.triangular:
        // F10-4 / F10-5 (asimetrik şevlere genelleştirilmiş, genel-bilgi):
        // A = (b + (zL+zR)y/2)·y, P = b + y(√(1+zL²) + √(1+zR²)), T = b + (zL+zR)y
        final b = kind == SectionKind.triangular ? 0.0 : width;
        final zs = zLeft + zRight;
        return SectionGeometry(
          depth: y,
          area: (b + zs * y / 2) * y,
          wettedPerimeter:
              b + y * (math.sqrt(1 + zLeft * zLeft) + math.sqrt(1 + zRight * zRight)),
          topWidth: b + zs * y,
        );
    }
  }

  /// Kapalı kesitin tam dolu geometrisi (F10-2 dolu boru, F10-3 dolu tüp).
  /// Açık kesitte [depthLimit] derinliğindeki geometri (sınırsızsa sıfır geometri).
  SectionGeometry get full {
    switch (kind) {
      case SectionKind.circular:
        return SectionGeometry(
          depth: diameter,
          area: math.pi * diameter * diameter / 4,
          wettedPerimeter: math.pi * diameter,
          topWidth: 0,
          pressurized: true,
        );
      case SectionKind.rectTube:
        return SectionGeometry(
          depth: height,
          area: width * height,
          wettedPerimeter: 2 * (width + height),
          topWidth: 0,
          pressurized: true,
        );
      case SectionKind.rectangular:
      case SectionKind.trapezoidal:
      case SectionKind.triangular:
        return height > 0
            ? at(height)
            : const SectionGeometry(depth: 0, area: 0, wettedPerimeter: 0, topWidth: 0);
    }
  }
}

// ---------------------------------------------------------------------------
// Manning (F10-1)
// ---------------------------------------------------------------------------

/// Eğim = düşü / uzunluk (F10-1, `görülen`: ürün uzunluk + düşü ile girer). m/m.
double slopeFromDrop(double drop, double length) => length > 0 ? drop / length : 0;

/// Eğim açısı, derece: atan(S).
double slopeAngleDeg(double slope) => math.atan(slope) * 180 / math.pi;

/// Manning hızı v = (1/n)·R^(2/3)·S^(1/2) (F10-1, SI, k_n = 1). R m, S m/m → m/s.
double manningVelocity(double n, double hydraulicRadius, double slope) {
  if (!(n > 0) || !(hydraulicRadius > 0) || !(slope > 0)) return 0;
  return math.pow(hydraulicRadius, 2 / 3) * math.sqrt(slope) / n;
}

/// Manning debisi Q = (1/n)·A·R^(2/3)·S^(1/2) (F10-1) bir geometri için, m³/s.
double manningFlow(SectionGeometry g, double n, double slope) =>
    g.area * manningVelocity(n, g.hydraulicRadius, slope);

/// Manning debisi derinlikten (F10-1 + F10-2…5), m³/s.
double manningFlowAt(ChannelSection s, double depth, double n, double slope) =>
    manningFlow(s.at(depth), n, slope);

/// Manning n geri hesabı (Manning hesaplayıcı; `genel-bilgi`):
/// n = A·(A/P)^(2/3)·√S / Q. A m², P m, S m/m, Q m³/s → s/m^(1/3).
double manningNFromFlow({
  required double flow,
  required double area,
  required double wettedPerimeter,
  required double slope,
}) {
  if (!(flow > 0) || !(area > 0) || !(wettedPerimeter > 0) || !(slope > 0)) {
    return double.nan;
  }
  return area * math.pow(area / wettedPerimeter, 2 / 3) * math.sqrt(slope) / flow;
}

/// Froude sayısı Fr = v / √(g·A/T) (F10-1 notu, `genel-bilgi`). Basınçlı (T = 0) → NaN.
double froudeNumber(double velocity, double hydraulicDepth) {
  if (!hydraulicDepth.isFinite || !(hydraulicDepth > 0)) return double.nan;
  return velocity / math.sqrt(gStd * hydraulicDepth);
}

/// Akış rejimi (KT-014).
enum FlowRegime { subcritical, critical, supercritical, pressurized, none }

/// Fr'den rejim: |Fr − 1| ≤ 0.02 kritik (`genel-bilgi`, ölçüm belirsizliği bandı).
FlowRegime regimeOf(double froude) {
  if (froude.isNaN) return FlowRegime.pressurized;
  if (froude <= 0) return FlowRegime.none;
  if ((froude - 1).abs() <= 0.02) return FlowRegime.critical;
  return froude < 1 ? FlowRegime.subcritical : FlowRegime.supercritical;
}

/// Kritik yakını kararsız akış bandı 0.86 < Fr < 1.13 (`genel-bilgi`, ABD ıslah idaresi
/// kanal tasarım önerisi): bu aralıkta su yüzeyi dalgalıdır, tasarımda kaçınılır.
bool isUnstableFroude(double froude) => froude > 0.86 && froude < 1.13;

/// Özgül enerji E = y + v²/(2g) (α = 1, `genel-bilgi`), m.
double specificEnergy(ChannelSection s, double depth, double flow) {
  final g = s.at(depth);
  if (!(g.area > 0)) return double.nan;
  final v = flow / g.area;
  return depth + v * v / (2 * gStd);
}

double _bisect(double Function(double) f, double lo, double hi,
    {int iter = 200, double tol = 1e-12}) {
  var flo = f(lo);
  for (var i = 0; i < iter; i++) {
    final mid = 0.5 * (lo + hi);
    final fm = f(mid);
    if (fm == 0 || (hi - lo) < tol * math.max(1.0, hi.abs())) return mid;
    if ((fm < 0) == (flo < 0)) {
      lo = mid;
      flo = fm;
    } else {
      hi = mid;
    }
  }
  return 0.5 * (lo + hi);
}

/// Daire kesitte azami debi derinliği ve oranları (KT-016, F10-2).
class CircularMaxFlow {
  const CircularMaxFlow({
    required this.depth,
    required this.maxFlow,
    required this.fullFlow,
    required this.maxVelocityDepth,
  });

  /// Azami debinin oluştuğu derinlik, m (≈ 0.938·D).
  final double depth;

  /// Azami debi, m³/s (≈ 1.0757·Q_dolu).
  final double maxFlow;

  /// Tam dolu Manning debisi, m³/s.
  final double fullFlow;

  /// Azami hızın oluştuğu derinlik, m (≈ 0.813·D, `genel-bilgi`).
  final double maxVelocityDepth;
}

double _goldenMax(double Function(double) f, double a, double b) {
  const r = 0.6180339887498949;
  var c = b - r * (b - a), d = a + r * (b - a);
  var fc = f(c), fd = f(d);
  for (var i = 0; i < 200 && (b - a) > 1e-13 * math.max(1.0, b.abs()); i++) {
    if (fc > fd) {
      b = d;
      d = c;
      fd = fc;
      c = b - r * (b - a);
      fc = f(c);
    } else {
      a = c;
      c = d;
      fc = fd;
      d = a + r * (b - a);
      fd = f(d);
    }
  }
  return 0.5 * (a + b);
}

/// Daire kesit azami debisi (KT-016, `görülen` 0.938D; doğrulama E10: y/D = 0.9382,
/// Q_maks/Q_dolu = 1.07571). Altın oran araması, D ve n, S ile.
CircularMaxFlow circularMaxFlow(ChannelSection s, double n, double slope) {
  final d = s.diameter;
  final yq = _goldenMax((y) => manningFlowAt(s, y, n, slope), 0.5 * d, d);
  final yv = _goldenMax(
      (y) => manningVelocity(n, s.at(y).hydraulicRadius, slope), 0.5 * d, d);
  return CircularMaxFlow(
    depth: yq,
    maxFlow: manningFlowAt(s, yq, n, slope),
    fullFlow: manningFlow(s.full, n, slope),
    maxVelocityDepth: yv,
  );
}

/// Debinin bu eğimde kesitin taşıyabileceğinden büyük olduğunu belirtir.
class NormalDepthResult {
  const NormalDepthResult(this.depth, {this.secondDepth});

  /// Normal derinlik, m (daire kesitte azami debi derinliği altındaki çözüm).
  final double depth;

  /// Daire kesitte Q_dolu < Q < Q_maks iken ikinci (üst) çözüm, m.
  final double? secondDepth;
}

/// Normal derinlik: Q_Manning(y) = Q, aralıklı ikiye bölme (F10-6).
///
/// Daire kesitte 0 < y ≤ y_maks (≈0.938D) aralığında tek çözüm aranır; üstündeki ikinci
/// çözüm [NormalDepthResult.secondDepth] olarak verilir. Dikdörtgen tüpte 0 < y < h.
/// Sınırsız açık kanalda üst sınır kendiliğinden genişletilir. Debi kesitin
/// kapasitesini aşıyorsa veya girdiler geçersizse `null`.
NormalDepthResult? normalDepth(ChannelSection s, double flow, double n, double slope) {
  if (!s.isValid || !(flow > 0) || !(n > 0) || !(slope > 0)) return null;
  double f(double y) => manningFlowAt(s, y, n, slope) - flow;
  double hi;
  if (s.kind == SectionKind.circular) {
    final mx = circularMaxFlow(s, n, slope);
    if (flow > mx.maxFlow) return null;
    hi = mx.depth;
    final y = _bisect(f, 0, hi);
    double? second;
    if (flow > mx.fullFlow) {
      // Q(y) y_maks → D arasında azalır; ikinci kök.
      second = _bisect((y) => -(manningFlowAt(s, y, n, slope) - flow), mx.depth, s.diameter);
    }
    return NormalDepthResult(y, secondDepth: second);
  }
  if (s.kind == SectionKind.rectTube) {
    hi = s.height * (1 - 1e-12);
    if (f(hi) < 0) return null;
    return NormalDepthResult(_bisect(f, 0, hi));
  }
  // Açık kesitler: debi derinlikle monoton artar.
  hi = 1.0;
  var k = 0;
  while (f(hi) < 0 && k < 80) {
    hi *= 2;
    k++;
  }
  if (f(hi) < 0) return null;
  return NormalDepthResult(_bisect(f, 0, hi));
}

/// Kritik derinlik: Q²·T / (g·A³) = 1 (Fr = 1), ikiye bölme (`genel-bilgi`), m.
///
/// Daire kesitte çözüm her zaman (0, D) içindedir; dikdörtgen tüpte y ≥ h ise `null`.
double? criticalDepth(ChannelSection s, double flow) {
  if (!s.isValid || !(flow > 0)) return null;
  // g(y) = A³/T − Q²/g ; y ile artar.
  double f(double y) {
    if (!(y > 0)) return -flow * flow / gStd;
    final g = s.at(y);
    if (!(g.topWidth > 0)) return double.infinity;
    return g.area * g.area * g.area / g.topWidth - flow * flow / gStd;
  }

  if (s.kind == SectionKind.circular) {
    return _bisect(f, 0, s.diameter * (1 - 1e-12));
  }
  if (s.kind == SectionKind.rectTube) {
    final hi = s.height * (1 - 1e-12);
    if (f(hi) < 0) return null;
    return _bisect(f, 0, hi);
  }
  var hi = 1.0;
  var k = 0;
  while (f(hi) < 0 && k < 80) {
    hi *= 2;
    k++;
  }
  return _bisect(f, 0, hi);
}

/// Gereken eğim S = (Q·n / (A·R^(2/3)))² (F10-1 tersi), m/m.
double requiredSlope(ChannelSection s, double depth, double flow, double n) {
  final g = s.at(depth);
  if (!(g.area > 0) || !(flow > 0) || !(n > 0)) return double.nan;
  final k = g.area * math.pow(g.hydraulicRadius, 2 / 3);
  final r = flow * n / k;
  return r * r;
}

/// Kritik eğim: verilen debide normal derinliğin kritik derinliğe eşit olduğu eğim
/// (`genel-bilgi`), m/m.
double criticalSlope(ChannelSection s, double flow, double n) {
  final yc = criticalDepth(s, flow);
  if (yc == null) return double.nan;
  return requiredSlope(s, yc, flow, n);
}

/// Gereken boyut, şekil ve doluluk oranı sabit tutularak (F10-1 benzerlik; `genel-bilgi`):
/// tüm boylar k katına çıkınca Q ∝ k^(8/3) → k = (Q / Q₀)^(3/8).
///
/// [reference] başlangıç kesiti, [depth] o kesitteki derinlik (daire/tüpte doluluk oranını,
/// açık kanalda y/b oranını belirler). Döner: ölçeklenmiş kesit ve yeni derinlik.
({ChannelSection section, double depth})? requiredSize(
    ChannelSection reference, double depth, double flow, double n, double slope) {
  final q0 = manningFlowAt(reference, depth, n, slope);
  if (!(q0 > 0) || !(flow > 0)) return null;
  final k = math.pow(flow / q0, 3 / 8).toDouble();
  return (section: reference.scaled(k), depth: depth * k);
}

/// Sabit derinlikte gereken genişlik / taban genişliği (dikdörtgen, trapez, tüp), ikiye bölme
/// (F10-6 benzeri, `genel-bilgi`), m. Uygun değilse `null`.
double? requiredWidth(ChannelSection s, double depth, double flow, double n, double slope) {
  if (!(depth > 0) || !(flow > 0) || !(n > 0) || !(slope > 0)) return null;
  if (s.kind == SectionKind.circular || s.kind == SectionKind.triangular) return null;
  double f(double b) => manningFlowAt(s.withWidth(b), depth, n, slope) - flow;
  // Trapezde b → 0 iken debi > 0 olabilir.
  if (f(1e-9) >= 0) return 0;
  var hi = 1.0;
  var k = 0;
  while (f(hi) < 0 && k < 80) {
    hi *= 2;
    k++;
  }
  if (f(hi) < 0) return null;
  return _bisect(f, 1e-9, hi);
}

/// Tek derinlikteki tam kanal sonucu (KT-008, KT-013, KT-014, KT-016).
class ChannelResult {
  const ChannelResult({
    required this.geometry,
    required this.flow,
    required this.velocity,
    required this.froude,
    required this.regime,
    required this.specificEnergy,
    required this.criticalDepth,
    required this.criticalSlope,
    required this.slope,
    this.fullFlow,
    this.fullVelocity,
    this.maxFlow,
    this.fillRatio,
  });

  final SectionGeometry geometry;

  /// Debi Q, m³/s.
  final double flow;

  /// Ortalama hız v, m/s.
  final double velocity;

  /// Froude sayısı (basınçlıda NaN).
  final double froude;
  final FlowRegime regime;

  /// Özgül enerji, m.
  final double specificEnergy;

  /// Kritik derinlik, m (bulunamazsa null).
  final double? criticalDepth;

  /// Kritik eğim, m/m.
  final double criticalSlope;

  /// Kullanılan eğim, m/m.
  final double slope;

  /// Kapalı kesitte tam dolu debi / hız (KT-016 karşılaştırması).
  final double? fullFlow, fullVelocity;

  /// Daire kesitte azami debi bilgisi.
  final CircularMaxFlow? maxFlow;

  /// Doluluk oranı y / iç yükseklik (kapalı ya da yükseklikli açık kesitte).
  final double? fillRatio;
}

/// Derinlikten tam kanal çözümü: geometri, Manning debisi ve hızı, Froude ve rejim,
/// özgül enerji, kritik derinlik/eğim, tam dolu kıyaslaması (F10-1…F10-6).
ChannelResult analyzeChannel(ChannelSection s, double depth, double n, double slope) {
  final g = s.at(depth);
  final v = manningVelocity(n, g.hydraulicRadius, slope);
  final q = g.area * v;
  final fr = g.pressurized ? double.nan : froudeNumber(v, g.hydraulicDepth);
  final yc = criticalDepth(s, q);
  double? qFull, vFull, fill;
  CircularMaxFlow? mx;
  if (s.isClosed) {
    final fg = s.full;
    qFull = manningFlow(fg, n, slope);
    vFull = fg.area > 0 ? qFull / fg.area : 0;
    fill = depth / s.depthLimit;
    if (s.kind == SectionKind.circular) mx = circularMaxFlow(s, n, slope);
  } else if (s.height > 0) {
    fill = depth / s.height;
  }
  return ChannelResult(
    geometry: g,
    flow: q,
    velocity: v,
    froude: fr,
    regime: g.pressurized ? FlowRegime.pressurized : regimeOf(fr),
    specificEnergy: depth + v * v / (2 * gStd),
    criticalDepth: yc,
    criticalSlope: criticalSlope(s, q, n),
    slope: slope,
    fullFlow: qFull,
    fullVelocity: vFull,
    maxFlow: mx,
    fillRatio: fill,
  );
}

/// Derinlik–debi anahtar eğrisi noktası.
class RatingPoint {
  const RatingPoint(this.depth, this.flow, this.velocity);
  final double depth, flow, velocity;
}

/// Anahtar (derinlik–debi) eğrisi, 0 … [maxDepth] arası eşit aralıklı [points] nokta (F10-1).
/// [maxDepth] verilmezse kesitin derinlik sınırı (sınırsız açık kanalda 1 m).
List<RatingPoint> ratingCurve(ChannelSection s, double n, double slope,
    {double? maxDepth, int points = 41}) {
  var top = maxDepth ?? s.depthLimit;
  if (!top.isFinite || !(top > 0)) top = 1;
  final out = <RatingPoint>[];
  for (var i = 0; i < points; i++) {
    final y = top * i / (points - 1);
    final g = s.at(y);
    final v = manningVelocity(n, g.hydraulicRadius, slope);
    out.add(RatingPoint(y, g.area * v, v));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Hacim ve ağırlık (KT-018)
// ---------------------------------------------------------------------------

/// Kanal / boru hacim ve ağırlık sonucu.
class ChannelVolume {
  const ChannelVolume({
    required this.internalVolume,
    required this.fluidVolume,
    required this.materialVolume,
    required this.materialMass,
    required this.fluidMass,
  });

  /// İç hacim, m³ (kapalı kesitte tam dolu; açık kesitte kanal derinliğine kadar).
  final double internalVolume;

  /// Akışkan hacmi A(y)·L, m³.
  final double fluidVolume;

  /// Cidar / kaplama malzeme hacmi, m³.
  final double materialVolume;

  /// Malzeme kütlesi, kg.
  final double materialMass;

  /// Akışkan kütlesi, kg.
  final double fluidMass;

  /// Toplam kütle, kg.
  double get totalMass => materialMass + fluidMass;
}

/// Cidar kesit alanı, m² (`genel-bilgi`, geometri):
/// daire π/4((D+2t)² − D²); tüp (b+2t)(h+2t) − bh; açık dikdörtgen (b+2t)(h+t) − bh;
/// trapez / V: ince kaplama yaklaşımı t × (kanal derinliğindeki ıslak çevre).
double wallArea(ChannelSection s, double t) {
  if (!(t > 0)) return 0;
  switch (s.kind) {
    case SectionKind.circular:
      final d = s.diameter;
      return math.pi / 4 * ((d + 2 * t) * (d + 2 * t) - d * d);
    case SectionKind.rectTube:
      return (s.width + 2 * t) * (s.height + 2 * t) - s.width * s.height;
    case SectionKind.rectangular:
      return (s.width + 2 * t) * (s.height + t) - s.width * s.height;
    case SectionKind.trapezoidal:
    case SectionKind.triangular:
      return t * s.full.wettedPerimeter;
  }
}

/// Kanal/boru hacim ve ağırlığı (KT-018): uzunluk [length] m, derinlik [depth] m,
/// cidar kalınlığı [wallThickness] m, yoğunluklar kg/m³.
ChannelVolume channelVolume(
  ChannelSection s, {
  required double length,
  required double depth,
  required double wallThickness,
  required double materialDensity,
  required double fluidDensity,
}) {
  final inner = s.full.area * length;
  final fluid = s.at(depth).area * length;
  final mat = wallArea(s, wallThickness) * length;
  return ChannelVolume(
    internalVolume: inner,
    fluidVolume: fluid,
    materialVolume: mat,
    materialMass: mat * materialDensity,
    fluidMass: fluid * fluidDensity,
  );
}

// ---------------------------------------------------------------------------
// Savaklar (F10-7, KT-020, KT-021)
// ---------------------------------------------------------------------------

/// Savak tipleri (kanal-kesit-tipleri.csv): uç daralmalı dikdörtgen, daralmasız
/// (düz kanal) dikdörtgen, trapez (1:4 şevli), üçgen V-çentik.
enum WeirKind { rectangularContracted, rectangularSuppressed, cipolletti, vNotch }

/// Francis sabiti, SI: 3.33·√0.3048 = 1.83845 m^0.5/s (F10-7a, ürün örneğinden `türetilen`).
const double francisC = 1.838449542413389;

/// Trapez (1:4) savak sabiti, SI: 3.367·√0.3048 = 1.8589 m^0.5/s (F10-7c, `genel-bilgi`).
const double cipollettiC = 1.8588767595513156;

/// Varsayılan V-çentik boşaltma katsayısı Cd ≈ 0.58 (F10-7d, `genel-bilgi`).
const double vNotchCdDefault = 0.58;

/// Savak debisi, m³/s (F10-7):
/// a) uç daralmalı dikdörtgen Q = 1.83845·(L − 0.2H)·H^1.5;
/// b) daralmasız Q = 1.83845·L·H^1.5;
/// c) trapez Q = 1.8589·L·H^1.5;
/// d) V-çentik Q = (8/15)·Cd·√(2g)·tan(θ/2)·H^2.5.
/// [crestLength] L m, [head] H m, [notchAngleDeg] θ derece, [cd] boyutsuz.
double weirFlow(
  WeirKind kind, {
  required double head,
  double crestLength = 0,
  double notchAngleDeg = 90,
  double cd = vNotchCdDefault,
}) {
  if (!(head > 0)) return 0;
  final h15 = math.pow(head, 1.5).toDouble();
  switch (kind) {
    case WeirKind.rectangularContracted:
      final le = crestLength - 0.2 * head;
      return le > 0 ? francisC * le * h15 : 0;
    case WeirKind.rectangularSuppressed:
      return crestLength > 0 ? francisC * crestLength * h15 : 0;
    case WeirKind.cipolletti:
      return crestLength > 0 ? cipollettiC * crestLength * h15 : 0;
    case WeirKind.vNotch:
      final th = notchAngleDeg * math.pi / 180;
      if (!(th > 0) || th >= math.pi) return 0;
      return 8 / 15 * cd * math.sqrt(2 * gStd) * math.tan(th / 2) * math.pow(head, 2.5);
  }
}

/// Verilen debi için savak üzerindeki su yükü (F10-7 tersi, ikiye bölme), m. Bulunamazsa null.
double? weirHead(
  WeirKind kind, {
  required double flow,
  double crestLength = 0,
  double notchAngleDeg = 90,
  double cd = vNotchCdDefault,
}) {
  if (!(flow > 0)) return null;
  double f(double h) =>
      weirFlow(kind,
          head: h, crestLength: crestLength, notchAngleDeg: notchAngleDeg, cd: cd) -
      flow;
  // Uç daralmalı savakta dQ/dH = 0 → H = 3L'de tepe yapar; arama sınırı 3L (zaten uyarı alanı).
  var hi = kind == WeirKind.rectangularContracted ? crestLength * 3 : 1.0;
  if (kind != WeirKind.rectangularContracted) {
    var k = 0;
    while (f(hi) < 0 && k < 60) {
      hi *= 2;
      k++;
    }
  }
  if (!(hi > 0) || f(hi) < 0) return null;
  return _bisect(f, 0, hi);
}

/// Savak tasarım / ölçüm uyarıları (KT-021).
enum WeirWarning {
  /// Yan daralma boyu < 3H (`görülen`).
  sideContractionShort,

  /// Yük ölçüm noktası savaktan 2 m'den yakın (`görülen`) veya < 4H (`genel-bilgi`).
  measurementTooClose,

  /// Savak ağzı genişliği < 4H (`görülen`).
  crestTooShort,

  /// Savak ağzı genişliği 4H…8H arası; 8H tercih edilir (`görülen`).
  crestBelowPreferred,

  /// Yük çok küçük (< 0.06 m): su tabakası savağa yapışabilir (`genel-bilgi`).
  headTooLow,

  /// V-çentikte yük 0.05…0.6 m dışında (`genel-bilgi`, kalibrasyon aralığı).
  vNotchHeadRange,

  /// V-çentik açısı 20°…100° dışında; Cd = 0.58 geçerliliği şüpheli (`genel-bilgi`).
  vNotchAngleRange,

  /// Savak tepesi yaklaşım kanalı tabanından < 2H yüksekte; yaklaşım hızı etkisi (`genel-bilgi`).
  crestHeightLow,
}

/// Savak uyarı denetimi (KT-021). İsteğe bağlı ölçüler ≤ 0 ise o denetim atlanır.
/// [sideContraction] savak kenarından kanal yan duvarına uzaklık m, [measureDistance] yük
/// ölçüm noktasının savaktan uzaklığı m, [crestHeight] savak tepesinin taban üstü yüksekliği m.
List<WeirWarning> weirChecks(
  WeirKind kind, {
  required double head,
  double crestLength = 0,
  double notchAngleDeg = 90,
  double sideContraction = 0,
  double measureDistance = 0,
  double crestHeight = 0,
}) {
  final w = <WeirWarning>[];
  if (!(head > 0)) return w;
  // Sınır eşitliğinde kayan nokta gürültüsüyle uyarı vermemek için küçük pay.
  const tol = 1 - 1e-9;
  if (head < 0.06) w.add(WeirWarning.headTooLow);
  final contracted =
      kind == WeirKind.rectangularContracted || kind == WeirKind.cipolletti;
  if (contracted && sideContraction > 0 && sideContraction < 3 * head * tol) {
    w.add(WeirWarning.sideContractionShort);
  }
  if (measureDistance > 0 && (measureDistance < 2 * tol || measureDistance < 4 * head * tol)) {
    w.add(WeirWarning.measurementTooClose);
  }
  if (kind != WeirKind.vNotch && crestLength > 0) {
    if (crestLength < 4 * head * tol) {
      w.add(WeirWarning.crestTooShort);
    } else if (crestLength < 8 * head * tol) {
      w.add(WeirWarning.crestBelowPreferred);
    }
  }
  if (kind == WeirKind.vNotch) {
    if (head < 0.05 || head > 0.6) w.add(WeirWarning.vNotchHeadRange);
    if (notchAngleDeg < 20 || notchAngleDeg > 100) w.add(WeirWarning.vNotchAngleRange);
  }
  if (crestHeight > 0 && crestHeight < 2 * head * tol) w.add(WeirWarning.crestHeightLow);
  return w;
}

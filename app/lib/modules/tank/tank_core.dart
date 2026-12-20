/// Tank hacim/ağırlık ve boşalma süresi hesap çekirdeği (F10-8 … F10-10) — saf Dart, SI.
///
/// Birimler: uzunluk m, alan m², hacim m³, debi m³/s, süre s, yoğunluk kg/m³.
/// Seviye h her şekilde tankın en alt noktasından ölçülür; çıkış ağzı en alt noktadadır.
library;

import 'dart:math' as math;

/// Standart yerçekimi ivmesi, m/s².
const double gStd = 9.80665;

/// Birleşik Krallık galonu, m³.
const double ukGallon = 4.54609e-3;

/// ABD galonu, m³.
const double usGallon = 3.785411784e-3;

/// Sekiz tank şekli (tank-sekilleri.csv, KT-022): dikdörtgen, dik silindir (dairesel),
/// yatay silindir, küre, kesik koni, koni (tepe aşağıda), dikdörtgen hazne (kesik piramit),
/// ters piramit.
enum TankShape {
  rectangular,
  verticalCylinder,
  horizontalCylinder,
  sphere,
  frustum,
  cone,
  hopper,
  pyramid,
}

/// Tank iç ölçüleri, m. Kullanılan alanlar şekle göre:
/// - dikdörtgen: [length] × [width] × [height]
/// - dik silindir: [diameter], [height]
/// - yatay silindir: [diameter], [length]
/// - küre: [diameter]
/// - kesik koni: üst çap [diameter], alt çap [bottomDiameter], [height]
/// - koni: üst çap [diameter], [height] (alt çap 0)
/// - hazne: üst [length] × [width], alt [bottomLength] × [bottomWidth], [height]
/// - piramit: üst [length] × [width], [height] (alt 0 × 0)
class TankGeometry {
  const TankGeometry(
    this.shape, {
    this.length = 0,
    this.width = 0,
    this.height = 0,
    this.diameter = 0,
    this.bottomDiameter = 0,
    this.bottomLength = 0,
    this.bottomWidth = 0,
  });

  final TankShape shape;
  final double length, width, height, diameter, bottomDiameter, bottomLength, bottomWidth;

  double get _d2 => shape == TankShape.frustum ? bottomDiameter : 0;
  double get _l2 => shape == TankShape.hopper ? bottomLength : 0;
  double get _w2 => shape == TankShape.hopper ? bottomWidth : 0;

  /// Ölçüler geçerli mi?
  bool get isValid {
    bool ok(double v) => v.isFinite && v > 0;
    bool ok0(double v) => v.isFinite && v >= 0;
    switch (shape) {
      case TankShape.rectangular:
        return ok(length) && ok(width) && ok(height);
      case TankShape.verticalCylinder:
        return ok(diameter) && ok(height);
      case TankShape.horizontalCylinder:
        return ok(diameter) && ok(length);
      case TankShape.sphere:
        return ok(diameter);
      case TankShape.frustum:
        return ok(diameter) && ok0(bottomDiameter) && ok(height);
      case TankShape.cone:
        return ok(diameter) && ok(height);
      case TankShape.hopper:
        return ok(length) && ok(width) && ok0(bottomLength) && ok0(bottomWidth) && ok(height);
      case TankShape.pyramid:
        return ok(length) && ok(width) && ok(height);
    }
  }

  /// Toplam iç yükseklik (en alt noktadan en üst noktaya), m.
  double get totalHeight {
    switch (shape) {
      case TankShape.horizontalCylinder:
      case TankShape.sphere:
        return diameter;
      case TankShape.rectangular:
      case TankShape.verticalCylinder:
      case TankShape.frustum:
      case TankShape.cone:
      case TankShape.hopper:
      case TankShape.pyramid:
        return height;
    }
  }

  /// Sıvı yüzey alanı A_s(h), m² (F10-9 integrandı; geometri `genel-bilgi`).
  double surfaceAreaAt(double h) {
    final top = totalHeight;
    if (!(h >= 0) || h > top) return 0;
    switch (shape) {
      case TankShape.rectangular:
        return length * width;
      case TankShape.verticalCylinder:
        return math.pi * diameter * diameter / 4;
      case TankShape.horizontalCylinder:
        return 2 * math.sqrt(math.max(0, h * (diameter - h))) * length;
      case TankShape.sphere:
        return math.pi * h * (diameter - h);
      case TankShape.frustum:
      case TankShape.cone:
        final dh = _d2 + (diameter - _d2) * h / height;
        return math.pi * dh * dh / 4;
      case TankShape.hopper:
      case TankShape.pyramid:
        return (_l2 + (length - _l2) * h / height) * (_w2 + (width - _w2) * h / height);
    }
  }

  /// Sıvı hacmi V(h), m³ (F10-10 tablosu). h, [0, totalHeight] aralığına kırpılır.
  double volumeAt(double level) {
    final h = level.clamp(0.0, totalHeight);
    if (h <= 0) return 0;
    switch (shape) {
      case TankShape.rectangular:
        return length * width * h;
      case TankShape.verticalCylinder:
        return math.pi * diameter * diameter * h / 4;
      case TankShape.horizontalCylinder:
        // V = L·[r²·acos((r−h)/r) − (r−h)·√(2rh − h²)]
        final r = diameter / 2;
        final c = ((r - h) / r).clamp(-1.0, 1.0);
        return length *
            (r * r * math.acos(c) - (r - h) * math.sqrt(math.max(0, 2 * r * h - h * h)));
      case TankShape.sphere:
        // V = πh²(3R − h)/3
        return math.pi * h * h * (1.5 * diameter - h) / 3;
      case TankShape.frustum:
      case TankShape.cone:
        // V = πh(d_h² + d_h·d₂ + d₂²)/12
        final d2 = _d2;
        final dh = d2 + (diameter - d2) * h / height;
        return math.pi * h * (dh * dh + dh * d2 + d2 * d2) / 12;
      case TankShape.hopper:
      case TankShape.pyramid:
        // Prizmatoid: V = (h/6)[A_h + A₂ + 4·A_orta]
        final l2 = _l2, w2 = _w2;
        final lh = l2 + (length - l2) * h / height;
        final wh = w2 + (width - w2) * h / height;
        return h / 6 * (lh * wh + l2 * w2 + 4 * ((lh + l2) / 2) * ((wh + w2) / 2));
    }
  }

  /// Toplam iç hacim (kapasite), m³.
  double get capacity => volumeAt(totalHeight);

  /// Verilen hacmin oluşturduğu seviye (V(h) tersi, ikiye bölme), m.
  double levelForVolume(double volume) {
    final top = totalHeight;
    if (!(volume > 0)) return 0;
    if (volume >= capacity) return top;
    var lo = 0.0, hi = top;
    for (var i = 0; i < 200 && hi - lo > 1e-13 * math.max(1.0, top); i++) {
      final mid = 0.5 * (lo + hi);
      if (volumeAt(mid) < volume) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return 0.5 * (lo + hi);
  }

  /// Kapalı tavanlı mı? Yatay silindir ve küre her zaman kapalıdır.
  bool isClosed(bool roof) =>
      roof || shape == TankShape.horizontalCylinder || shape == TankShape.sphere;

  /// İç yüzey alanı (taban + yanlar + kapalıysa tavan), m² (`genel-bilgi`, geometri).
  double innerSurfaceArea({bool roof = false}) {
    final r = isClosed(roof) ? 1.0 : 0.0;
    switch (shape) {
      case TankShape.rectangular:
        return 2 * (length + width) * height + length * width * (1 + r);
      case TankShape.verticalCylinder:
        return math.pi * diameter * height + math.pi * diameter * diameter / 4 * (1 + r);
      case TankShape.horizontalCylinder:
        return math.pi * diameter * length + 2 * math.pi * diameter * diameter / 4;
      case TankShape.sphere:
        return math.pi * diameter * diameter;
      case TankShape.frustum:
      case TankShape.cone:
        final r1 = diameter / 2, r2 = _d2 / 2;
        final s = math.sqrt((r1 - r2) * (r1 - r2) + height * height);
        return math.pi * (r1 + r2) * s + math.pi * r2 * r2 + r * math.pi * r1 * r1;
      case TankShape.hopper:
      case TankShape.pyramid:
        final l2 = _l2, w2 = _w2;
        final sw = math.sqrt(height * height + math.pow((width - w2) / 2, 2));
        final sl = math.sqrt(height * height + math.pow((length - l2) / 2, 2));
        return 2 * (length + l2) / 2 * sw +
            2 * (width + w2) / 2 * sl +
            l2 * w2 +
            r * length * width;
    }
  }

  /// Kabuk (cidar) malzeme hacmi, m³, cidar kalınlığı [t] m dışa doğru (`genel-bilgi`):
  /// - yatay silindir: π/4((D+2t)² − D²)·L + 2·π/4·(D+2t)²·t (uç kapakları dış çapla;
  ///   ürün örneğiyle birebir, E10)
  /// - küre: 4/3·π((R+t)³ − R³)
  /// - dikdörtgen / dik silindir: yan duvarlar (dış − iç kesit)·H + taban dış kesit·t (+ tavan)
  /// - kesik koni / koni, hazne / piramit: yatay t ile ötelenmiş dış gövde − iç gövde
  ///   + taban (dış alt kesit)·t (+ tavan dış üst kesit·t). Kesik koni ürün örneğine %0.03
  ///   yakın (E10; ürünün kesin yöntemi `belirsiz`).
  double shellVolume(double t, {bool roof = false}) {
    if (!(t > 0)) return 0;
    final r = isClosed(roof) ? 1.0 : 0.0;
    switch (shape) {
      case TankShape.rectangular:
        final outer = (length + 2 * t) * (width + 2 * t);
        return (outer - length * width) * height + outer * t * (1 + r);
      case TankShape.verticalCylinder:
        final ao = math.pi * math.pow(diameter + 2 * t, 2) / 4;
        final ai = math.pi * diameter * diameter / 4;
        return (ao - ai) * height + ao * t * (1 + r);
      case TankShape.horizontalCylinder:
        final ao = math.pi * math.pow(diameter + 2 * t, 2) / 4;
        final ai = math.pi * diameter * diameter / 4;
        return (ao - ai) * length + 2 * ao * t;
      case TankShape.sphere:
        final ri = diameter / 2;
        return 4 / 3 * math.pi * (math.pow(ri + t, 3) - ri * ri * ri);
      case TankShape.frustum:
      case TankShape.cone:
        double fr(double r1, double r2) => math.pi * height / 3 * (r1 * r1 + r1 * r2 + r2 * r2);
        final r1 = diameter / 2, r2 = _d2 / 2;
        final lateral = fr(r1 + t, r2 + t) - fr(r1, r2);
        final bottom = shape == TankShape.cone ? 0.0 : math.pi * (r2 + t) * (r2 + t) * t;
        return lateral + bottom + r * math.pi * (r1 + t) * (r1 + t) * t;
      case TankShape.hopper:
      case TankShape.pyramid:
        double pm(double l1, double w1, double l2, double w2) =>
            height / 6 * (l1 * w1 + l2 * w2 + (l1 + l2) * (w1 + w2));
        final l2 = _l2, w2 = _w2;
        final lateral = pm(length + 2 * t, width + 2 * t, l2 + 2 * t, w2 + 2 * t) -
            pm(length, width, l2, w2);
        final bottom = shape == TankShape.pyramid ? 0.0 : (l2 + 2 * t) * (w2 + 2 * t) * t;
        return lateral + bottom + r * (length + 2 * t) * (width + 2 * t) * t;
    }
  }
}

/// Hacim ve ağırlık sonucu (KT-022…KT-025).
class TankVolumeResult {
  const TankVolumeResult({
    required this.capacity,
    required this.liquidVolume,
    required this.fillRatio,
    required this.shellVolume,
    required this.shellMass,
    required this.liquidMass,
    required this.innerSurface,
  });

  /// İç hacim, m³.
  final double capacity;

  /// Sıvı hacmi, m³.
  final double liquidVolume;

  /// Hacimce doluluk oranı (0…1).
  final double fillRatio;

  /// Kabuk malzeme hacmi, m³.
  final double shellVolume;

  /// Kabuk (tank) kütlesi, kg.
  final double shellMass;

  /// Sıvı kütlesi, kg.
  final double liquidMass;

  /// İç yüzey alanı, m².
  final double innerSurface;

  /// Toplam kütle, kg.
  double get totalMass => shellMass + liquidMass;

  /// Sıvı hacmi UK / US galon.
  double get liquidUkGallons => liquidVolume / ukGallon;
  double get liquidUsGallons => liquidVolume / usGallon;
}

/// Hacim ve ağırlık (F10-10): seviye [level] m, cidar [wallThickness] m,
/// yoğunluklar kg/m³, [roof] üstü kapalı mı.
TankVolumeResult tankVolume(
  TankGeometry g, {
  required double level,
  required double wallThickness,
  required double materialDensity,
  required double liquidDensity,
  bool roof = false,
}) {
  final cap = g.capacity;
  final v = g.volumeAt(level);
  final sv = g.shellVolume(wallThickness, roof: roof);
  return TankVolumeResult(
    capacity: cap,
    liquidVolume: v,
    fillRatio: cap > 0 ? v / cap : 0,
    shellVolume: sv,
    shellMass: sv * materialDensity,
    liquidMass: v * liquidDensity,
    innerSurface: g.innerSurfaceArea(roof: roof),
  );
}

/// Kalibrasyon (seviye–hacim) tablosu satırı.
class StrapRow {
  const StrapRow(this.percent, this.level, this.volume);

  /// Yükseklik yüzdesi (0…100).
  final double percent;

  /// Seviye, m.
  final double level;

  /// Hacim, m³.
  final double volume;
}

/// Yüksekliğin [stepPercent] %'lik adımlarıyla kalibrasyon tablosu (F10-10).
List<StrapRow> strappingTable(TankGeometry g, {double stepPercent = 10}) {
  final out = <StrapRow>[];
  final n = (100 / stepPercent).round();
  for (var i = 0; i <= n; i++) {
    final p = i * 100 / n;
    final h = g.totalHeight * p / 100;
    out.add(StrapRow(p, h, g.volumeAt(h)));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Boşalma (F10-8, F10-9; KT-028…KT-033)
// ---------------------------------------------------------------------------

/// Çıkış ağzı şekli (KT-030).
enum OutletShape { circular, square }

/// Çıkış ağzı alanı, m²: daire πd²/4, kare a².
double outletArea(OutletShape shape, double size) =>
    shape == OutletShape.circular ? math.pi * size * size / 4 : size * size;

/// Boşalma tanımı.
class DrainSpec {
  const DrainSpec({
    required this.tank,
    required this.outletShape,
    required this.outletSize,
    required this.cd,
    required this.startLevel,
    this.endLevel = 0,
    this.inflow = 0,
    this.pipeDrop = 0,
    this.pipeLength = 0,
    this.pipeRoughness = 4.5e-5,
    this.kinematicViscosity = 1.004e-6,
  });

  final TankGeometry tank;
  final OutletShape outletShape;

  /// Çıkış çapı / kenarı, m.
  final double outletSize;

  /// Boşaltma katsayısı C_d (tank-cikis-tipleri.csv).
  final double cd;

  /// Başlangıç ve son seviye, m.
  final double startLevel, endLevel;

  /// Sabit giriş debisi, m³/s (`genel-bilgi`).
  final double inflow;

  /// Çıkış borusunun tank tabanının altına indiği düşey mesafe (ek statik yük), m.
  final double pipeDrop;

  /// Çıkışa bağlı borunun uzunluğu, m (0 = boru yok; çapı çıkış ağzı ölçüsü).
  final double pipeLength;

  /// Boru mutlak pürüzlülüğü, m (varsayılan 0.045 mm ticari çelik).
  final double pipeRoughness;

  /// Akışkan kinematik viskozitesi, m²/s (varsayılan su ~20 °C).
  final double kinematicViscosity;

  double get area => outletArea(outletShape, outletSize);

  bool get isValid =>
      tank.isValid &&
      outletSize > 0 &&
      cd > 0 &&
      cd <= 1 &&
      startLevel > 0 &&
      startLevel <= tank.totalHeight * (1 + 1e-9) &&
      endLevel >= 0 &&
      endLevel < startLevel &&
      inflow >= 0 &&
      pipeDrop >= 0 &&
      pipeLength >= 0;
}

/// Darcy sürtünme katsayısı: Re < 2300 → 64/Re; aksi hâlde Swamee-Jain (F02-4, `genel-bilgi`).
double _darcyF(double re, double relRough) {
  if (re <= 0) return 0;
  if (re < 2300) return 64 / re;
  final x = math.log(relRough / 3.7 + 5.74 / math.pow(re, 0.9)) / math.ln10;
  return 0.25 / (x * x);
}

/// Seviye [level] m iken çıkış debisi, m³/s.
///
/// Borusuz: Torricelli Q = C_d·a·√(2gH), H = h + Δz (F10-8).
/// Borulu (öneri, F10-8 notu, `genel-bilgi`): H = (1/C_d² + f·L/D)·v²/(2g), Q = a·v; f, Re'ye göre
/// yinelenir. D çıkış çapı (karede kenar = hidrolik çap).
double outletFlow(DrainSpec s, double level) {
  final head = math.max(0.0, level) + s.pipeDrop;
  if (head <= 0 || !(s.outletSize > 0) || !(s.cd > 0)) return 0;
  final a = s.area;
  if (s.pipeLength <= 0) return s.cd * a * math.sqrt(2 * gStd * head);
  final d = s.outletSize;
  final k0 = 1 / (s.cd * s.cd);
  var f = 0.02;
  var v = 0.0;
  for (var i = 0; i < 50; i++) {
    v = math.sqrt(2 * gStd * head / (k0 + f * s.pipeLength / d));
    final fn = _darcyF(v * d / s.kinematicViscosity, s.pipeRoughness / d);
    if ((fn - f).abs() < 1e-10) {
      f = fn;
      break;
    }
    f = fn;
  }
  v = math.sqrt(2 * gStd * head / (k0 + f * s.pipeLength / d));
  return a * v;
}

/// Boşalma tablosu satırı (KT-028).
class DrainStep {
  const DrainStep(this.level, this.discharged, this.time);

  /// Yeni sıvı seviyesi, m.
  final double level;

  /// Başlangıçtan beri tankta azalan hacim, m³.
  final double discharged;

  /// Geçen süre, s (ulaşılamıyorsa null).
  final double? time;
}

/// Boşalma uyarıları (KT-033 ve `genel-bilgi`).
enum DrainWarning {
  /// Son seviye çıkış ölçüsünün 2 katından az: girdap / hava emme, son bölüm yaklaşık.
  lowLevelVortex,

  /// Çıkış alanı / sıvı yüzeyi > 0.05: yarı-kararlı Torricelli varsayımı zayıflar.
  largeOutlet,

  /// Giriş debisi nedeniyle son seviyeye ulaşılamaz (denge seviyesi var).
  cannotReachEnd,

  /// Giriş debisi başlangıç çıkış debisinden büyük: seviye düşmez.
  noDrain,
}

/// Boşalma sonucu.
class DrainResult {
  const DrainResult({
    required this.totalTime,
    required this.initialFlow,
    required this.finalFlow,
    required this.steps,
    required this.curve,
    required this.warnings,
    this.equilibriumLevel,
  });

  /// Başlangıçtan son seviyeye toplam süre, s (ulaşılamıyorsa null).
  final double? totalTime;

  /// Başlangıç seviyesinde çıkış debisi, m³/s (KT-032).
  final double initialFlow;

  /// Son seviyede çıkış debisi, m³/s.
  final double finalFlow;

  /// Seviyenin (h1 − h2)/10 adımlarla düştüğü 10 satır (KT-028).
  final List<DrainStep> steps;

  /// Seviye–zaman eğrisi (t s, h m), artan zaman.
  final List<({double time, double level})> curve;

  final List<DrainWarning> warnings;

  /// Giriş debisi varsa çıkış = giriş dengesindeki seviye, m.
  final double? equilibriumLevel;
}

/// [hTop] seviyesinden [hBot] seviyesine düşme süresi, s:
/// t = ∫ A_s(h) / (Q_çıkış(h) − Q_giriş) dh (F10-9); h = u² dönüşümüyle (h → 0 tekilliği
/// giderilir) bileşik Simpson, [n] çift aralık.
double drainSegmentTime(DrainSpec s, double hTop, double hBot, {int n = 200}) {
  if (hTop <= hBot) return 0;
  final u0 = math.sqrt(math.max(0, hBot)), u1 = math.sqrt(hTop);
  double fu(double u) {
    // u = 0'da 0/0 olur; integrand sonlu limite sahip olduğundan çok küçük u ile değerlendir.
    final ue = math.max(u, 1e-9 * u1);
    final h = ue * ue;
    final q = outletFlow(s, h) - s.inflow;
    if (q <= 0) return double.infinity;
    return 2 * ue * s.tank.surfaceAreaAt(h) / q;
  }

  final m = n.isEven ? n : n + 1;
  final dx = (u1 - u0) / m;
  var sum = fu(u0) + fu(u1);
  for (var i = 1; i < m; i++) {
    sum += (i.isOdd ? 4 : 2) * fu(u0 + i * dx);
  }
  return sum * dx / 3;
}

/// Boşalma süresi, 10 adımlı tablo ve seviye–zaman eğrisi (F10-9, KT-028…KT-033).
/// [curvePoints] eğrideki seviye adımı sayısı.
DrainResult drainTime(DrainSpec s, {int curvePoints = 60}) {
  final h1 = math.min(s.startLevel, s.tank.totalHeight);
  final h2 = math.max(0.0, s.endLevel);
  final q1 = outletFlow(s, h1);
  final warnings = <DrainWarning>[];
  double? heq;
  if (s.inflow > 0) {
    if (s.inflow >= q1) {
      warnings.add(DrainWarning.noDrain);
      return DrainResult(
        totalTime: null,
        initialFlow: q1,
        finalFlow: q1,
        steps: const [],
        curve: [(time: 0, level: h1)],
        warnings: warnings,
        equilibriumLevel: null,
      );
    }
    // Q_çıkış(h) monoton artan → Q_çıkış(h_eq) = Q_giriş
    if (outletFlow(s, 0) < s.inflow) {
      var lo = 0.0, hi = h1;
      for (var i = 0; i < 200; i++) {
        final mid = 0.5 * (lo + hi);
        if (outletFlow(s, mid) < s.inflow) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      heq = 0.5 * (lo + hi);
      if (heq >= h2) warnings.add(DrainWarning.cannotReachEnd);
    }
  }
  if (h2 < 2 * s.outletSize) warnings.add(DrainWarning.lowLevelVortex);
  final as1 = s.tank.surfaceAreaAt(h1);
  if (as1 > 0 && s.area / as1 > 0.05) warnings.add(DrainWarning.largeOutlet);

  bool reachable(double h) => heq == null || h > heq;

  final v1 = s.tank.volumeAt(h1);
  final steps = <DrainStep>[];
  double? t = 0;
  var hPrev = h1;
  for (var i = 1; i <= 10; i++) {
    final h = h1 - (h1 - h2) * i / 10;
    if (t != null) {
      t = reachable(h) ? t + drainSegmentTime(s, hPrev, h) : null;
    }
    steps.add(DrainStep(h, v1 - s.tank.volumeAt(h), t));
    hPrev = h;
  }

  final curve = <({double time, double level})>[(time: 0, level: h1)];
  var tc = 0.0;
  hPrev = h1;
  for (var i = 1; i <= curvePoints; i++) {
    final h = h1 - (h1 - h2) * i / curvePoints;
    if (!reachable(h)) break;
    tc += drainSegmentTime(s, hPrev, h, n: 40);
    curve.add((time: tc, level: h));
    hPrev = h;
  }

  return DrainResult(
    totalTime: steps.isEmpty ? null : steps.last.time,
    initialFlow: q1,
    finalFlow: outletFlow(s, h2),
    steps: steps,
    curve: curve,
    warnings: warnings,
    equilibriumLevel: heq,
  );
}

/// Doldurma süresi (`genel-bilgi`, F10-9'un tersi): sabit giriş debisi [DrainSpec.inflow] ile
/// seviye [DrainSpec.startLevel]'den [DrainSpec.endLevel]'e (> başlangıç) yükselir; çıkış açıksa
/// ([DrainSpec.outletSize] > 0) aynı anda boşaltır: t = ∫ A_s(h) / (Q_giriş − Q_çıkış(h)) dh.
/// Adımlarda [DrainStep.discharged] tanka eklenen hacimdir (m³).
DrainResult fillTime(DrainSpec s, {int curvePoints = 60}) {
  final h1 = math.max(0.0, s.startLevel);
  final h2 = math.min(s.endLevel, s.tank.totalHeight);
  final warnings = <DrainWarning>[];
  final q1 = outletFlow(s, h1);
  double? heq;
  if (s.inflow <= q1) {
    warnings.add(DrainWarning.noDrain);
    return DrainResult(
        totalTime: null,
        initialFlow: q1,
        finalFlow: q1,
        steps: const [],
        curve: [(time: 0, level: h1)],
        warnings: warnings);
  }
  if (s.outletSize > 0 && outletFlow(s, h2) >= s.inflow) {
    var lo = h1, hi = h2;
    for (var i = 0; i < 200; i++) {
      final mid = 0.5 * (lo + hi);
      if (outletFlow(s, mid) < s.inflow) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    heq = 0.5 * (lo + hi);
    warnings.add(DrainWarning.cannotReachEnd);
  }
  bool reachable(double h) => heq == null || h < heq;
  double seg(double a, double b, int n) {
    double f(double h) {
      final q = s.inflow - outletFlow(s, h);
      return q <= 0 ? double.infinity : s.tank.surfaceAreaAt(h) / q;
    }

    final m = n.isEven ? n : n + 1;
    final dx = (b - a) / m;
    var sum = f(a) + f(b);
    for (var i = 1; i < m; i++) {
      sum += (i.isOdd ? 4 : 2) * f(a + i * dx);
    }
    return sum * dx / 3;
  }

  final v1 = s.tank.volumeAt(h1);
  final steps = <DrainStep>[];
  double? t = 0;
  var hPrev = h1;
  for (var i = 1; i <= 10; i++) {
    final h = h1 + (h2 - h1) * i / 10;
    if (t != null) t = reachable(h) ? t + seg(hPrev, h, 200) : null;
    steps.add(DrainStep(h, s.tank.volumeAt(h) - v1, t));
    hPrev = h;
  }
  final curve = <({double time, double level})>[(time: 0, level: h1)];
  var tc = 0.0;
  hPrev = h1;
  for (var i = 1; i <= curvePoints; i++) {
    final h = h1 + (h2 - h1) * i / curvePoints;
    if (!reachable(h)) break;
    tc += seg(hPrev, h, 40);
    curve.add((time: tc, level: h));
    hPrev = h;
  }
  return DrainResult(
    totalTime: steps.isEmpty ? null : steps.last.time,
    initialFlow: q1,
    finalFlow: outletFlow(s, h2),
    steps: steps,
    curve: curve,
    warnings: warnings,
    equilibriumLevel: heq,
  );
}

/// Dik silindir / dikdörtgen (sabit kesitli) tank için kapalı biçim boşalma süresi (F10-9):
/// t = A_s/(C_d·a)·√(2/g)·(√h₁ − √h₂), s.
double drainTimePrismatic({
  required double surfaceArea,
  required double outletArea,
  required double cd,
  required double h1,
  required double h2,
}) =>
    surfaceArea / (cd * outletArea) * math.sqrt(2 / gStd) * (math.sqrt(h1) - math.sqrt(h2));

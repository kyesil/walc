/// Tek boru (sıvı) hesap çekirdeği — dört bilinmeyen: basınç kaybı, debi, iç çap, uzunluk.
///
/// Saf Dart, yalnız SI birimleri: m, m³/s, kg/s, Pa, kg/m³, Pa·s, m/s.
/// Yöntem: Darcy-Weisbach (F03-1) + Colebrook-White (F02-3) — geçiş bölgesi
/// [frictionFactor] ile aynı (Re < 2000 laminer 64/Re, 2000–4000 doğrusal ara
/// değer, ≥ 4000 Colebrook). İsteğe bağlı ikinci yöntem: Hazen-Williams (F03-3, SI).
/// Yerel kayıplar K yöntemiyle (F04-1), kot ve basınç F05-1 / F05-3 ile.
///
/// İşaret kuralı: `dz = z2 − z1` (çıkış kotu − giriş kotu, m). Pozitif dz yükseliştir
/// ve basınç kaybına eklenir. Basınç kaybı `Δp = p1 − p2` (Pa), toplam
/// `Δp = ρ·g·(h_sürtünme + h_bağlantı + dz)`.
library;

import 'dart:math' as math;

import '../../core/hydraulics.dart' show frictionFactor, gravity;

/// Çözülen bilinmeyen.
enum SingleUnknown { pressureDrop, flow, diameter, length }

/// Akış rejimi (F01-2; sınırlar [frictionFactor] ile aynı: 2000 / 4000).
enum FlowRegime { none, laminar, transition, turbulent }

/// Sürtünme kaybı yöntemi.
enum FrictionMethod { darcyWeisbach, hazenWilliams }

/// Hesabın neden yapılamadığı (UI bunu iki dilli metne çevirir).
enum SingleFailure {
  /// Girdi eksik/geçersiz (sıfır/negatif yoğunluk, viskozite, çap...).
  invalidInput,

  /// Kot farkı tek başına mevcut basınç farkını karşılıyor ya da aşıyor → akış yok
  /// (fark negatifse akış ters yönde olurdu).
  elevationExceedsDrop,

  /// Kot + bağlantı elemanı kayıpları izin verilen kaybı aşıyor → uzunluk için pay kalmıyor.
  fixedLossesExceedDrop,

  /// Makul aralıkta (çap 0.01 mm…100 m, debi ≤ 1e6 m³/s) çözüm bulunamadı.
  noSolution,
}

/// Mühendislik uyarıları (hesap yapıldı ama dikkat edilmeli).
enum SingleWarning {
  /// Re 2000–4000: sürtünme katsayısı ara değerle, sonuç belirsiz.
  transitionRegime,

  /// Hız üst sınırın üstünde.
  highVelocity,

  /// Hız alt sınırın altında (çökelme / hava cebi riski).
  lowVelocity,

  /// Hazen-Williams yalnız suya yakın akışkan (ν ≈ 1 cSt) için geçerlidir.
  hwFluidNotWater,

  /// Hazen-Williams 50 mm altı çaplarda güvenilmez.
  hwSmallDiameter,

  /// Hazen-Williams 3 m/s üstü hızda güvenilmez.
  hwHighVelocity,

  /// Hazen-Williams laminer/geçiş akışında geçersiz.
  hwNotTurbulent,

  /// Verilen giriş basıncıyla çıkış basıncı negatif (manometrik) ya da mutlak sıfırın altında.
  negativeOutletPressure,
}

/// Laminer üst sınırı ([frictionFactor] ile aynı).
const double reLaminar = 2000;

/// Türbülans alt sınırı.
const double reTurbulent = 4000;

/// Bir bağlantı elemanı satırı: K (borunun kendi hızına göre) × adet.
class PipeFitting {
  const PipeFitting({required this.k, this.qty = 1, this.label = '', this.atOutlet = false});

  /// Kayıp katsayısı, boru hızına göre (boyutsuz).
  final double k;

  /// Adet.
  final int qty;

  /// Görünen ad (rapor için; hesapta kullanılmaz).
  final String label;

  /// Konum: false = giriş tarafı, true = çıkış tarafı (sıvıda kaybı değiştirmez,
  /// enerji çizgisi çiziminde ve kırılımda kullanılır).
  final bool atOutlet;

  /// K × adet.
  double get kTotal => k * qty;
}

/// Tek boru tanımı: akışkan, boru, uzunluk, kot ve bağlantı elemanları.
/// Çözülen bilinmeyene göre [diameter] (çap modunda) veya [length] (uzunluk modunda) yok sayılır.
class SinglePipe {
  const SinglePipe({
    required this.rho,
    required this.mu,
    required this.diameter,
    this.roughness = 0,
    required this.length,
    this.dz = 0,
    this.fittings = const [],
    this.kEntrance = 0,
    this.kExit = 0,
    this.inletPressure,
    this.method = FrictionMethod.darcyWeisbach,
    this.hwC = 140,
    this.vMin = 0.3,
    this.vMax = 3.0,
  });

  /// Yoğunluk, kg/m³.
  final double rho;

  /// Dinamik viskozite, Pa·s.
  final double mu;

  /// İç çap, m.
  final double diameter;

  /// Mutlak iç pürüzlülük, m.
  final double roughness;

  /// Boru uzunluğu (bağlantı elemanları hariç), m.
  final double length;

  /// Kot farkı z2 − z1, m (pozitif = yükseliş).
  final double dz;

  /// Bağlantı elemanları.
  final List<PipeFitting> fittings;

  /// Ek giriş kaybı katsayısı (ör. depodan keskin giriş 0.5), boru hızına göre.
  final double kEntrance;

  /// Ek çıkış kaybı katsayısı (ör. depoya / atmosfere boşalma 1.0), boru hızına göre.
  final double kExit;

  /// Giriş basıncı, Pa (manometrik ya da mutlak — çıkış aynı referansta verilir). null = yok.
  final double? inletPressure;

  /// Sürtünme yöntemi.
  final FrictionMethod method;

  /// Hazen-Williams C katsayısı.
  final double hwC;

  /// Hız uyarı sınırları, m/s.
  final double vMin, vMax;

  /// Kinematik viskozite ν = μ/ρ, m²/s.
  double get nu => mu / rho;

  /// ΣK = Σ(K·adet) + K_giriş + K_çıkış.
  double get sumK => fittings.fold<double>(0, (s, f) => s + f.kTotal) + kEntrance + kExit;

  /// Giriş tarafındaki ΣK (giriş elemanları + K_giriş).
  double get sumKInlet =>
      fittings.where((f) => !f.atOutlet).fold<double>(0, (s, f) => s + f.kTotal) + kEntrance;

  /// Çıkış tarafındaki ΣK (çıkış elemanları + K_çıkış).
  double get sumKOutlet =>
      fittings.where((f) => f.atOutlet).fold<double>(0, (s, f) => s + f.kTotal) + kExit;

  SinglePipe copyWith({
    double? rho,
    double? mu,
    double? diameter,
    double? roughness,
    double? length,
    double? dz,
    List<PipeFitting>? fittings,
    double? kEntrance,
    double? kExit,
    double? inletPressure,
    bool clearInletPressure = false,
    FrictionMethod? method,
    double? hwC,
    double? vMin,
    double? vMax,
  }) =>
      SinglePipe(
        rho: rho ?? this.rho,
        mu: mu ?? this.mu,
        diameter: diameter ?? this.diameter,
        roughness: roughness ?? this.roughness,
        length: length ?? this.length,
        dz: dz ?? this.dz,
        fittings: fittings ?? this.fittings,
        kEntrance: kEntrance ?? this.kEntrance,
        kExit: kExit ?? this.kExit,
        inletPressure: clearInletPressure ? null : (inletPressure ?? this.inletPressure),
        method: method ?? this.method,
        hwC: hwC ?? this.hwC,
        vMin: vMin ?? this.vMin,
        vMax: vMax ?? this.vMax,
      );
}

/// Tek boru hesap sonucu. [ok] false ise yalnız [failure] (ve girdiler) anlamlıdır.
class SingleResult {
  SingleResult._({
    required this.unknown,
    required this.method,
    required this.ok,
    this.failure,
    required this.rho,
    required this.mu,
    required this.flow,
    required this.diameter,
    required this.length,
    required this.roughness,
    required this.dz,
    required this.sumK,
    required this.sumKInlet,
    required this.sumKOutlet,
    required this.re,
    required this.f,
    required this.velocity,
    required this.hFriction,
    required this.hFittings,
    required this.inletPressure,
    required this.iterations,
    required this.converged,
    required this.warnings,
  });

  /// Çözülen bilinmeyen.
  final SingleUnknown unknown;

  /// Kullanılan sürtünme yöntemi.
  final FrictionMethod method;

  /// Hesap başarılı mı.
  final bool ok;

  /// Başarısızlık nedeni.
  final SingleFailure? failure;

  /// Yoğunluk kg/m³, dinamik viskozite Pa·s.
  final double rho, mu;

  /// Hacimsel debi, m³/s.
  final double flow;

  /// İç çap, m.
  final double diameter;

  /// Uzunluk, m.
  final double length;

  /// Mutlak pürüzlülük, m.
  final double roughness;

  /// Kot farkı z2 − z1, m.
  final double dz;

  /// ΣK toplamı ve giriş / çıkış tarafı payları.
  final double sumK, sumKInlet, sumKOutlet;

  /// Reynolds sayısı (F01-1).
  final double re;

  /// Darcy sürtünme katsayısı (Hazen-Williams'ta eşdeğer Darcy f).
  final double f;

  /// Ortalama hız, m/s.
  final double velocity;

  /// Sürtünme kaybı (yük), m.
  final double hFriction;

  /// Bağlantı elemanı kaybı (yük), m.
  final double hFittings;

  /// Giriş basıncı, Pa (null = verilmedi).
  final double? inletPressure;

  /// Yineleme sayısı (doğrudan çözümde 0).
  final int iterations;

  /// Yakınsama oldu mu.
  final bool converged;

  /// Uyarılar.
  final List<SingleWarning> warnings;

  /// Bağıl pürüzlülük e/D.
  double get relRoughness => diameter > 0 ? roughness / diameter : 0;

  /// Akış rejimi.
  FlowRegime get regime => regimeOf(re);

  /// Hız yükü v²/2g, m.
  double get velocityHead => velocity * velocity / (2 * gravity);

  /// Kot kaybı (yük), m (= dz; negatifse kazanç).
  double get hElevation => dz;

  /// Toplam yük kaybı (sürtünme + bağlantı + kot), m.
  double get hTotal => hFriction + hFittings + dz;

  /// Kayıplar (sürtünme + bağlantı), m.
  double get hLosses => hFriction + hFittings;

  /// Basınç karşılıkları, Pa (F05-3: p = ρ·g·h).
  double get dpFriction => rho * gravity * hFriction;
  double get dpFittings => rho * gravity * hFittings;
  double get dpElevation => rho * gravity * dz;

  /// Toplam basınç kaybı p1 − p2, Pa.
  double get dpTotal => rho * gravity * hTotal;

  /// Hidrolik eğim (yalnız sürtünme), m / 100 m.
  double get gradient => length > 0 ? hFriction / length * 100 : 0;

  /// Kütlesel debi, kg/s.
  double get massFlow => flow * rho;

  /// Boru iç hacmi, m³.
  double get volume => math.pi * diameter * diameter / 4 * length;

  /// Borudaki akışkan kütlesi, kg.
  double get fluidMass => volume * rho;

  /// Çıkış basıncı p2 = p1 − Δp, Pa (giriş basıncı verilmediyse null).
  double? get outletPressure => inletPressure == null ? null : inletPressure! - dpTotal;

  /// Bağlantı elemanlarının eşdeğer uzunluğu L_e = ΣK·D/f, m (F04-2).
  double get equivalentLength => f > 0 ? sumK * diameter / f : 0;
}

/// Ana sonuç + diğer yöntemle (D-W ↔ H-W) karşılaştırma.
class SingleSolution {
  const SingleSolution(this.main, this.alt);

  /// Seçili yöntemle sonuç.
  final SingleResult main;

  /// Diğer yöntemle aynı problem (karşılaştırma için; hesaplanmadıysa null).
  final SingleResult? alt;

  /// Çözülen büyüklüğün diğer yönteme göre farkı, % ((alt − main)/main·100).
  double? get altDiffPercent {
    final a = alt;
    if (a == null || !a.ok || !main.ok) return null;
    final m = solvedValue(main), v = solvedValue(a);
    if (m == 0) return null;
    return (v - m) / m * 100;
  }
}

/// Sonuçtaki çözülen büyüklük (SI): Δp Pa, debi m³/s, çap m, uzunluk m.
double solvedValue(SingleResult r) => switch (r.unknown) {
      SingleUnknown.pressureDrop => r.dpTotal,
      SingleUnknown.flow => r.flow,
      SingleUnknown.diameter => r.diameter,
      SingleUnknown.length => r.length,
    };

/// Akış rejimi Re'ye göre (F01-2; sınırlar 2000 / 4000, [frictionFactor] ile aynı).
FlowRegime regimeOf(double re) {
  if (!(re > 0)) return FlowRegime.none;
  if (re < reLaminar) return FlowRegime.laminar;
  if (re < reTurbulent) return FlowRegime.transition;
  return FlowRegime.turbulent;
}

// ---------------------------------------------------------------------------
// Temel bağıntılar
// ---------------------------------------------------------------------------

/// Kesit alanı A = π·D²/4, m² ([d] m).
double pipeArea(double d) => math.pi * d * d / 4;

/// Hız v = Q/A (F01-1 hesap adımı), m/s. [q] m³/s, [d] m.
double velocityFromFlow(double q, double d) => d > 0 ? q / pipeArea(d) : 0;

/// Debi Q = v·A (TB-037 hız → debi yardımcısı), m³/s. [v] m/s, [d] m.
double flowFromVelocity(double v, double d) => v * pipeArea(d);

/// Kütlesel debi → hacimsel debi Q = ṁ/ρ, m³/s. [mass] kg/s, [rho] kg/m³.
double flowFromMass(double mass, double rho) => rho > 0 ? mass / rho : 0;

/// Hacimsel debi → kütlesel debi ṁ = ρ·Q, kg/s.
double massFromFlow(double q, double rho) => q * rho;

/// Reynolds sayısı Re = ρ·v·D/μ (F01-1).
double reynolds({required double rho, required double mu, required double v, required double d}) =>
    mu > 0 ? rho * v * d / mu : 0;

/// Darcy-Weisbach sürtünme yük kaybı h_f = f·(L/D)·v²/(2g) (F03-1), m.
double darcyHead({required double f, required double length, required double d, required double v}) =>
    d > 0 ? f * length / d * v * v / (2 * gravity) : 0;

/// Hazen-Williams sürtünme yük kaybı (F03-3, SI biçimi), m:
/// h_f = 10.67·L·Q^1.852 / (C^1.852·D^4.8704). [q] m³/s, [d] m, [length] m.
double hazenWilliamsHead({required double q, required double d, required double length, required double c}) {
  if (q <= 0 || d <= 0 || c <= 0) return 0;
  return 10.67 * length * math.pow(q, 1.852) / (math.pow(c, 1.852) * math.pow(d, 4.8704));
}

/// Tam türbülans (tam pürüzlü) sürtünme katsayısı f_T = [2·log10(3.7·D/ε)]⁻² (F02-7).
/// [d] ve [roughness] aynı birimde (m). ε = 0 ise 0 döner.
double fullyTurbulentF(double d, double roughness) {
  if (d <= 0 || roughness <= 0) return 0;
  final x = 2 * math.log(3.7 * d / roughness) / math.ln10;
  return 1 / (x * x);
}

// ---------------------------------------------------------------------------
// Yerel kayıp yardımcıları (F04-1, F04-2, F04-6…F04-10)
// ---------------------------------------------------------------------------

/// Hız tabanı değiştirme: [dFrom] çapındaki hıza göre tanımlı K'yı [dTo] çapındaki hıza
/// göre verir: K_to = K_from·(D_to/D_from)⁴ (F04-1).
double rebaseK(double k, {required double dFrom, required double dTo}) =>
    dFrom > 0 ? k * math.pow(dTo / dFrom, 4).toDouble() : 0;

/// Eşdeğer uzunluk L_e = K·D/f (F04-2), m.
double equivalentLengthFromK(double k, double d, double f) => f > 0 ? k * d / f : 0;

/// K = f·L_e/D (F04-2).
double kFromEquivalentLength(double le, double d, double f) => d > 0 ? f * le / d : 0;

/// Kademeli/ani daralma K'sı, **küçük boru hızına göre** (F04-10 el kitabı formülü):
/// θ ≤ 45°: K = 0.8·sin(θ/2)·(1−β²); 45° < θ ≤ 180°: K = 0.5·(1−β²)·√sin(θ/2); β = d_küçük/d_büyük.
/// [theta] toplam koni açısı, derece (180 = ani).
double contractionK({required double dLarge, required double dSmall, double theta = 180}) {
  if (dLarge <= 0 || dSmall <= 0 || dSmall >= dLarge) return 0;
  final b2 = math.pow(dSmall / dLarge, 2).toDouble();
  final s = math.sin(theta.clamp(0, 180) * math.pi / 360);
  return theta <= 45 ? 0.8 * s * (1 - b2) : 0.5 * (1 - b2) * math.sqrt(s);
}

/// Kademeli/ani genişleme K'sı, **küçük boru hızına göre** (F04-10 el kitabı formülü):
/// θ ≤ 45°: K = 2.6·sin(θ/2)·(1−β²)²; 45° < θ ≤ 180°: K = (1−β²)² (Borda-Carnot).
double expansionK({required double dSmall, required double dLarge, double theta = 180}) {
  if (dLarge <= 0 || dSmall <= 0 || dSmall >= dLarge) return 0;
  final b2 = math.pow(dSmall / dLarge, 2).toDouble();
  final s = math.sin(theta.clamp(0, 180) * math.pi / 360);
  final x = (1 - b2) * (1 - b2);
  return theta <= 45 ? 2.6 * s * x : x;
}

/// Ani/konik genişleme, Re'ye bağlı (F04-6 / F04-7), **memba (küçük) boru hızına göre**.
/// [re1], [f1] memba borusunun Re'si ve Darcy f'si; [theta] derece (180 = ani).
double expansionKHooper({
  required double d1,
  required double d2,
  required double re1,
  required double f1,
  double theta = 180,
}) {
  if (d1 <= 0 || d2 <= d1) return 0;
  final r = d1 / d2;
  final sudden = re1 <= 4000
      ? 2 * (1 - math.pow(r, 4))
      : (1 + 0.8 * f1) * math.pow(1 - r * r, 2);
  if (theta >= 45) return sudden.toDouble();
  final s = math.sin(theta * math.pi / 360);
  return (re1 <= 4000 ? 5.2 * (1 - math.pow(r, 4)) * s : 2.6 * (1 + 0.8 * f1) * math.pow(1 - r * r, 2) * s)
      .toDouble();
}

/// Ani/konik daralma, Re'ye bağlı (F04-8 / F04-9), **memba (büyük) boru hızına göre**.
double contractionKHooper({
  required double d1,
  required double d2,
  required double re1,
  required double f1,
  double theta = 180,
}) {
  if (d2 <= 0 || d1 <= d2) return 0;
  final r = d1 / d2;
  final sudden = re1 <= 2500
      ? (1.2 + 160 / re1) * (math.pow(r, 4) - 1)
      : (0.6 + 0.48 * f1) * r * r * (r * r - 1);
  final s = math.sin(theta.clamp(0, 180) * math.pi / 360);
  return (theta < 45 ? 1.6 * sudden * s : sudden * math.sqrt(s)).toDouble();
}

/// Depodan boruya giriş K'sı (F04-10, genel-bilgi): içeri çıkıntılı 0.78, keskin kenar 0.5,
/// yuvarlatılmış girişte r/d'ye göre tablodan doğrusal ara değer (0 → 0.5 … ≥0.15 → 0.04).
double entranceK({double rOverD = 0, bool projecting = false}) {
  if (projecting) return 0.78;
  const pts = <List<double>>[
    [0, 0.5],
    [0.02, 0.28],
    [0.04, 0.24],
    [0.06, 0.15],
    [0.10, 0.09],
    [0.15, 0.04],
  ];
  if (rOverD <= 0) return 0.5;
  if (rOverD >= 0.15) return 0.04;
  for (var i = 1; i < pts.length; i++) {
    if (rOverD <= pts[i][0]) {
      final a = pts[i - 1], b = pts[i];
      return a[1] + (b[1] - a[1]) * (rOverD - a[0]) / (b[0] - a[0]);
    }
  }
  return 0.04;
}

/// Depoya / atmosfere boşalma (çıkış) K'sı: hız yükünün tamamı kaybolur, K = 1.0 (F05-6).
const double exitK = 1.0;

// ---------------------------------------------------------------------------
// Hazen-Williams C tablosu (12-1)
// ---------------------------------------------------------------------------

/// Hazen-Williams C tablo satırı.
class HwCRow {
  const HwCRow(this.tr, this.en, this.c);
  final String tr, en;
  final double c;
}

/// Tasarım için tipik Hazen-Williams C değerleri (12-1; yaşlanma payı içerir).
const List<HwCRow> hwCTable = [
  HwCRow('PVC boru', 'PVC pipe', 150),
  HwCRow('Plastik boru (PE, PP)', 'Plastic pipe (PE, PP)', 140),
  HwCRow('Asbestli çimento', 'Asbestos cement', 140),
  HwCRow('Pürüzsüz borular (genel)', 'Smooth pipes (general)', 140),
  HwCRow('Bakır boru', 'Copper pipe', 130),
  HwCRow('Pirinç boru', 'Brass pipe', 130),
  HwCRow('Cam boru', 'Glass pipe', 130),
  HwCRow('Çelik boru', 'Steel pipe', 120),
  HwCRow('Galvanizli boru', 'Galvanised pipe', 120),
  HwCRow('Beton boru', 'Concrete pipe', 110),
  HwCRow('Dökme demir boru', 'Cast iron pipe', 100),
  HwCRow('Perçinli çelik boru', 'Riveted steel pipe', 100),
  HwCRow('Oluklu çelik boru', 'Corrugated steel pipe', 60),
];

// ---------------------------------------------------------------------------
// Kayıp hesabı (ortak)
// ---------------------------------------------------------------------------

class _Loss {
  _Loss(this.re, this.f, this.v, this.hf, this.hm);
  final double re, f, v, hf, hm;
  double get h => hf + hm;
}

/// Verilen debi, çap ve uzunlukta sürtünme + bağlantı kayıpları.
_Loss _loss(SinglePipe p, double q, double d, double length) {
  if (q <= 0 || d <= 0) return _Loss(0, 0, 0, 0, 0);
  final v = velocityFromFlow(q, d);
  final re = reynolds(rho: p.rho, mu: p.mu, v: v, d: d);
  final hv = v * v / (2 * gravity);
  final hm = p.sumK * hv;
  if (p.method == FrictionMethod.hazenWilliams) {
    final hf = hazenWilliamsHead(q: q, d: d, length: length, c: p.hwC);
    final fEq = length > 0 && hv > 0 ? hf * d / (length * hv) : 0.0;
    return _Loss(re, fEq, v, hf, hm);
  }
  final f = frictionFactor(re, p.roughness / d);
  return _Loss(re, f, v, darcyHead(f: f, length: length, d: d, v: v), hm);
}

bool _finitePos(double v) => v.isFinite && v > 0;

bool _validBase(SinglePipe p) =>
    _finitePos(p.rho) &&
    _finitePos(p.mu) &&
    p.roughness.isFinite &&
    p.roughness >= 0 &&
    p.dz.isFinite &&
    p.fittings.every((f) => f.k.isFinite && f.k >= 0 && f.qty >= 0) &&
    p.kEntrance.isFinite &&
    p.kEntrance >= 0 &&
    p.kExit.isFinite &&
    p.kExit >= 0 &&
    (p.method == FrictionMethod.darcyWeisbach || _finitePos(p.hwC)) &&
    (p.inletPressure == null || p.inletPressure!.isFinite);

SingleResult _fail(SinglePipe p, SingleUnknown u, SingleFailure why,
        {double q = 0, double d = 0, double length = 0}) =>
    SingleResult._(
      unknown: u,
      method: p.method,
      ok: false,
      failure: why,
      rho: p.rho,
      mu: p.mu,
      flow: q,
      diameter: d,
      length: length,
      roughness: p.roughness,
      dz: p.dz,
      sumK: p.sumK,
      sumKInlet: p.sumKInlet,
      sumKOutlet: p.sumKOutlet,
      re: 0,
      f: 0,
      velocity: 0,
      hFriction: 0,
      hFittings: 0,
      inletPressure: p.inletPressure,
      iterations: 0,
      converged: false,
      warnings: const [],
    );

SingleResult _build(SinglePipe p, SingleUnknown u, double q, double d, double length,
    {int iterations = 0, bool converged = true}) {
  final l = _loss(p, q, d, length);
  final w = <SingleWarning>[];
  final reg = regimeOf(l.re);
  if (reg == FlowRegime.transition) w.add(SingleWarning.transitionRegime);
  if (q > 0 && l.v > p.vMax) w.add(SingleWarning.highVelocity);
  if (q > 0 && l.v < p.vMin) w.add(SingleWarning.lowVelocity);
  if (p.method == FrictionMethod.hazenWilliams) {
    final nuCst = p.nu * 1e6;
    if (nuCst < 0.5 || nuCst > 2.0) w.add(SingleWarning.hwFluidNotWater);
    if (d < 0.05) w.add(SingleWarning.hwSmallDiameter);
    if (l.v > 3.0) w.add(SingleWarning.hwHighVelocity);
    if (q > 0 && reg != FlowRegime.turbulent) w.add(SingleWarning.hwNotTurbulent);
  }
  final p1 = p.inletPressure;
  if (p1 != null && p1 - p.rho * gravity * (l.h + p.dz) < 0) {
    w.add(SingleWarning.negativeOutletPressure);
  }
  return SingleResult._(
    unknown: u,
    method: p.method,
    ok: true,
    rho: p.rho,
    mu: p.mu,
    flow: q,
    diameter: d,
    length: length,
    roughness: p.roughness,
    dz: p.dz,
    sumK: p.sumK,
    sumKInlet: p.sumKInlet,
    sumKOutlet: p.sumKOutlet,
    re: l.re,
    f: l.f,
    velocity: l.v,
    hFriction: l.hf,
    hFittings: l.hm,
    inletPressure: p.inletPressure,
    iterations: iterations,
    converged: converged,
    warnings: w,
  );
}

/// Monoton artan [fn] için fn(x) = 0 kökünü [lo, hi] aralığında ikiye bölmeyle bulur.
/// fn(lo) < 0 < fn(hi) varsayılır. (x, yineleme, yakınsadı).
(double, int, bool) _bisect(double Function(double) fn, double lo, double hi) {
  var it = 0;
  while (it < 400) {
    it++;
    final m = 0.5 * (lo + hi);
    if (fn(m) > 0) {
      hi = m;
    } else {
      lo = m;
    }
    if ((hi - lo) <= 1e-13 * hi) return (0.5 * (lo + hi), it, true);
  }
  return (0.5 * (lo + hi), it, false);
}

// ---------------------------------------------------------------------------
// Dört çözücü
// ---------------------------------------------------------------------------

/// Basınç kaybı bul (TB-020, MB-052): debi [flow] (m³/s) verilir;
/// Δp = ρ·g·(h_f + ΣK·v²/2g + dz) (F03-1 + F04-1 + F05-1), Pa. Doğrudan çözüm.
SingleResult solvePressureDrop(SinglePipe pipe, {required double flow}) {
  const u = SingleUnknown.pressureDrop;
  if (!_validBase(pipe) ||
      !_finitePos(pipe.diameter) ||
      !pipe.length.isFinite ||
      pipe.length < 0 ||
      !flow.isFinite ||
      flow < 0) {
    return _fail(pipe, u, SingleFailure.invalidInput, q: flow, d: pipe.diameter, length: pipe.length);
  }
  return _build(pipe, u, flow, pipe.diameter, pipe.length);
}

/// Debi bul (TB-024, MB-053): toplam basınç farkı [pressureDrop] = p1 − p2 (Pa) verilir;
/// h_f(Q) + ΣK·v²/2g = Δp/(ρg) − dz denklemi Q üzerinde ikiye bölmeyle çözülür
/// (F03-1 ters problem). Kullanılabilir yük ≤ 0 ise [SingleFailure.elevationExceedsDrop].
SingleResult solveFlow(SinglePipe pipe, {required double pressureDrop}) {
  const u = SingleUnknown.flow;
  if (!_validBase(pipe) ||
      !_finitePos(pipe.diameter) ||
      (!_finitePos(pipe.length) && pipe.sumK <= 0) ||
      !pipe.length.isFinite ||
      pipe.length < 0 ||
      !pressureDrop.isFinite) {
    return _fail(pipe, u, SingleFailure.invalidInput, d: pipe.diameter, length: pipe.length);
  }
  final target = pressureDrop / (pipe.rho * gravity) - pipe.dz;
  if (target <= 0) {
    return _fail(pipe, u, SingleFailure.elevationExceedsDrop, d: pipe.diameter, length: pipe.length);
  }
  double res(double q) => _loss(pipe, q, pipe.diameter, pipe.length).h - target;
  var hi = 1e-6;
  while (res(hi) <= 0) {
    hi *= 4;
    if (hi > 1e6) {
      return _fail(pipe, u, SingleFailure.noSolution, d: pipe.diameter, length: pipe.length);
    }
  }
  final (q, it, conv) = _bisect(res, 0, hi);
  return _build(pipe, u, q, pipe.diameter, pipe.length, iterations: it, converged: conv);
}

/// Çap bul (TB-027, MB-054): debi [flow] (m³/s) ve izin verilen toplam basınç kaybı
/// [pressureDrop] (Pa) verilir; kaybı tam karşılayan **asgari iç çap** (m) ikiye bölmeyle
/// bulunur (F03-1 ters problem). Katalog çapına yuvarlama UI'dadır ([nextSizeUp]).
SingleResult solveDiameter(SinglePipe pipe, {required double flow, required double pressureDrop}) {
  const u = SingleUnknown.diameter;
  if (!_validBase(pipe) ||
      !pipe.length.isFinite ||
      pipe.length < 0 ||
      !_finitePos(flow) ||
      !pressureDrop.isFinite ||
      (pipe.length == 0 && pipe.sumK <= 0)) {
    return _fail(pipe, u, SingleFailure.invalidInput, q: flow, length: pipe.length);
  }
  final target = pressureDrop / (pipe.rho * gravity) - pipe.dz;
  if (target <= 0) {
    return _fail(pipe, u, SingleFailure.elevationExceedsDrop, q: flow, length: pipe.length);
  }
  // Kayıp çapla azalır → g(D) = target − h(D) artan.
  double g(double d) => target - _loss(pipe, flow, d, pipe.length).h;
  var lo = 1e-5;
  if (g(lo) >= 0) {
    return _fail(pipe, u, SingleFailure.noSolution, q: flow, length: pipe.length);
  }
  var hi = 0.05;
  while (g(hi) <= 0) {
    lo = hi;
    hi *= 2;
    if (hi > 100) return _fail(pipe, u, SingleFailure.noSolution, q: flow, length: pipe.length);
  }
  final (d, it, conv) = _bisect(g, lo, hi);
  return _build(pipe, u, flow, d, pipe.length, iterations: it, converged: conv);
}

/// Uzunluk bul (TB-031, MB-055): debi [flow] (m³/s) ve izin verilen toplam basınç kaybı
/// [pressureDrop] (Pa) verilir; en uzun boru L = (Δp/(ρg) − dz − ΣK·v²/2g) / (h_f / L)
/// (F03-1, kayıp L ile doğrusal; bağlantı kayıpları izin verilen kayıptan düşülür). Doğrudan çözüm.
SingleResult solveLength(SinglePipe pipe, {required double flow, required double pressureDrop}) {
  const u = SingleUnknown.length;
  if (!_validBase(pipe) || !_finitePos(pipe.diameter) || !_finitePos(flow) || !pressureDrop.isFinite) {
    return _fail(pipe, u, SingleFailure.invalidInput, q: flow, d: pipe.diameter);
  }
  final avail = pressureDrop / (pipe.rho * gravity) - pipe.dz;
  if (avail <= 0) {
    return _fail(pipe, u, SingleFailure.elevationExceedsDrop, q: flow, d: pipe.diameter);
  }
  final unit = _loss(pipe, flow, pipe.diameter, 1.0); // L = 1 m
  final forPipe = avail - unit.hm;
  if (forPipe <= 0 || unit.hf <= 0) {
    return _fail(pipe, u, SingleFailure.fixedLossesExceedDrop, q: flow, d: pipe.diameter);
  }
  return _build(pipe, u, flow, pipe.diameter, forPipe / unit.hf);
}

/// Seçilen bilinmeyeni çözer; [compare] true ise aynı problemi diğer yöntemle (D-W ↔ H-W)
/// de çözüp [SingleSolution.alt] olarak verir (öneri #24).
SingleSolution solveSingle(
  SinglePipe pipe,
  SingleUnknown unknown, {
  double flow = 0,
  double pressureDrop = 0,
  bool compare = true,
}) {
  SingleResult run(SinglePipe p) => switch (unknown) {
        SingleUnknown.pressureDrop => solvePressureDrop(p, flow: flow),
        SingleUnknown.flow => solveFlow(p, pressureDrop: pressureDrop),
        SingleUnknown.diameter => solveDiameter(p, flow: flow, pressureDrop: pressureDrop),
        SingleUnknown.length => solveLength(p, flow: flow, pressureDrop: pressureDrop),
      };
  final main = run(pipe);
  if (!compare) return SingleSolution(main, null);
  final other = pipe.method == FrictionMethod.darcyWeisbach
      ? FrictionMethod.hazenWilliams
      : FrictionMethod.darcyWeisbach;
  return SingleSolution(main, run(pipe.copyWith(method: other)));
}

// ---------------------------------------------------------------------------
// Çap önerisi (öneri #25) ve katalog yuvarlama
// ---------------------------------------------------------------------------

/// Hız sınırından asgari iç çap D = √(4Q/(π·v_max)), m. [q] m³/s, [vMax] m/s.
double diameterForVelocity(double q, double vMax) =>
    q > 0 && vMax > 0 ? math.sqrt(4 * q / (math.pi * vMax)) : 0;

/// Azami hidrolik eğimden (yalnız sürtünme, [gradientMax] m/100 m) asgari iç çap, m.
/// Darcy-Weisbach + Colebrook ile ikiye bölme; çözülemezse null.
double? diameterForGradient(SinglePipe pipe, double q, double gradientMax) {
  if (!_validBase(pipe) || !_finitePos(q) || !_finitePos(gradientMax)) return null;
  final p = pipe.copyWith(fittings: const [], kEntrance: 0, kExit: 0);
  final target = gradientMax / 100; // m/m
  double g(double d) => target - _loss(p, q, d, 1.0).hf;
  if (g(1e-5) >= 0) return null;
  var hi = 0.05;
  while (g(hi) <= 0) {
    hi *= 2;
    if (hi > 100) return null;
  }
  return _bisect(g, 1e-5, hi).$1;
}

/// Katalogdaki iç çaplardan [dExact]'e eşit ya da büyük en küçüğünü verir (yoksa null).
/// [innerDiameters] m, sırasız olabilir.
double? nextSizeUp(Iterable<double> innerDiameters, double dExact) {
  double? best;
  for (final d in innerDiameters) {
    if (d >= dExact * (1 - 1e-9) && (best == null || d < best)) best = d;
  }
  return best;
}

// ---------------------------------------------------------------------------
// Su darbesi tahmini (öneri #32) — Joukowsky
// ---------------------------------------------------------------------------

/// Tipik basınç dalgası hızları (m/s), malzeme bilgisi yetersizse kullanılan **tahmini** değerler
/// (13 §D; suyla dolu boru, genel-bilgi).
const Map<String, double> typicalWaveSpeed = {
  'steel': 1200,
  'cast_iron': 1100,
  'ductile_iron': 1100,
  'copper': 1100,
  'concrete': 1000,
  'asbestos_cement': 900,
  'grp': 500,
  'pvc': 400,
  'pe': 300,
};

/// Basınç dalgası hızı (Korteweg), m/s: a = √((K/ρ) / (1 + c1·K·D/(E·e))).
/// [bulkModulus] akışkan K Pa (su ≈ 2.2e9), [rho] kg/m³, [d] iç çap m, [wall] et kalınlığı m,
/// [youngModulus] boru E Pa, [c1] ankraj katsayısı (≈1; ince cidar).
double waveSpeed({
  required double bulkModulus,
  required double rho,
  required double d,
  required double wall,
  required double youngModulus,
  double c1 = 1,
}) {
  if (bulkModulus <= 0 || rho <= 0) return 0;
  final rigid = bulkModulus / rho;
  if (d <= 0 || wall <= 0 || youngModulus <= 0) return math.sqrt(rigid);
  return math.sqrt(rigid / (1 + c1 * bulkModulus * d / (youngModulus * wall)));
}

/// Su darbesi **tahmini** (Joukowsky, ani kapanma): Δp = ρ·a·Δv (Pa), Δh = a·Δv/g (m),
/// kritik kapanma süresi t_c = 2L/a (s).
class WaterHammer {
  const WaterHammer({required this.waveSpeed, required this.dp, required this.dh, required this.tCritical});

  /// Dalga hızı a, m/s.
  final double waveSpeed;

  /// Basınç artışı, Pa.
  final double dp;

  /// Yük artışı, m.
  final double dh;

  /// 2L/a, s — bundan kısa kapanma "ani" sayılır.
  final double tCritical;
}

/// Joukowsky tahmini: [rho] kg/m³, [deltaV] hız değişimi m/s, [a] dalga hızı m/s, [length] m.
WaterHammer joukowsky({required double rho, required double deltaV, required double a, double length = 0}) =>
    WaterHammer(
      waveSpeed: a,
      dp: rho * a * deltaV.abs(),
      dh: a * deltaV.abs() / gravity,
      tCritical: a > 0 ? 2 * length / a : 0,
    );

// ---------------------------------------------------------------------------
// Enerji / hidrolik eğim çizgisi (TB-036, F05-2)
// ---------------------------------------------------------------------------

/// Çizgi noktası: x (m, borunun başından), EGL ve HGL (m, giriş kotu = 0 referansı).
class GradePoint {
  const GradePoint(this.x, this.egl, this.hgl, this.z);
  final double x, egl, hgl, z;
}

/// Enerji (EGL) ve hidrolik (HGL) eğim çizgisi noktaları (F05-2): giriş kotu z1 = 0,
/// çıkış kotu z2 = dz. Giriş basınç yükü: giriş basıncı varsa p1/(ρg), yoksa çıkış
/// basıncı 0 olacak şekilde toplam kayıp. Giriş tarafı elemanları x = 0'da, çıkış tarafı
/// elemanları x = L'de basamak olarak düşer; sürtünme boyunca doğrusal.
List<GradePoint> gradeLine(SingleResult r) {
  if (!r.ok) return const [];
  final hv = r.velocityHead;
  final p1 = r.inletPressure != null ? r.inletPressure! / (r.rho * gravity) : r.hTotal;
  final hIn = r.sumKInlet * hv, hOut = r.sumKOutlet * hv;
  final len = r.length;
  final hgl0 = p1; // z1 = 0
  final pts = <GradePoint>[
    GradePoint(0, hgl0 + hv, hgl0, 0),
    GradePoint(0, hgl0 + hv - hIn, hgl0 - hIn, 0),
    GradePoint(len, hgl0 + hv - hIn - r.hFriction, hgl0 - hIn - r.hFriction, r.dz),
    GradePoint(len, hgl0 + hv - hIn - r.hFriction - hOut, hgl0 - hIn - r.hFriction - hOut, r.dz),
  ];
  return pts;
}

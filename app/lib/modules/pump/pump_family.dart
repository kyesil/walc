/// Ölçülmüş çok çaplı eğri ailesi ve eğri ayarı — saf Dart (Flutter yok), SI.
///
/// - [ImpellerFamily]: aynı devirde farklı çark çaplarında ölçülmüş eğriler;
///   ölçülmüş çaplar arasında ara değer, aralık dışında en yakın ölçümden
///   benzeşim (F06-4).
/// - [diameterForDuty]: aileden bir çalışma noktası için gereken çap.
/// - [adjustPoints]: basma kaydırma ve eğrilik ayarı (AG-096).
library;

import 'dart:math' as math;

import 'pump_core.dart';

/// Başka bir çark çapında ölçülmüş eğri (kullanıcı girdisi).
class MeasuredCurve {
  MeasuredCurve({this.dia = 0, List<PumpPoint>? pts}) : pts = pts ?? [];

  /// Çark çapı [m] (0 = girilmedi).
  double dia;

  /// Noktalar (aynı devirde ölçülmüş).
  List<PumpPoint> pts;

  /// Hesapta kullanılabilir mi (çap > 0, ≥ 2 farklı debi, negatif değer yok).
  bool get valid {
    if (!(dia > 0)) return false;
    final v = PumpCurve.validate(pts);
    return !v.contains(CurveIssue.tooFewPoints) && !v.contains(CurveIssue.negativeValue);
  }

  Map<String, dynamic> toJson() => {
        'd': dia,
        'pts': [for (final p in pts) p.toJson()],
      };

  static MeasuredCurve fromJson(Map<String, dynamic> j) => MeasuredCurve(
        dia: j['d'] is num && (j['d'] as num).isFinite ? (j['d'] as num).toDouble() : 0,
        pts: [
          for (final p in (j['pts'] is List ? j['pts'] as List : const []))
            if (p is Map) PumpPoint.fromJson(p.cast<String, dynamic>())
        ],
      );
}

/// Bir çaptaki eğrinin nasıl bulunduğu.
enum DiameterMethod {
  /// Girilen (referans) eğri, çap değişimi yok.
  reference,

  /// Bu çapta ölçülmüş eğri.
  measured,

  /// İki ölçülmüş çap arasında ara değer.
  interpolated,

  /// Ölçülmüş aralığın dışında: en yakın ölçülmüş çaptan benzeşim yasası.
  affinityNearest,

  /// Tek eğriden benzeşim yasası.
  affinity,
}

/// Aynı devirde farklı çaplarda ölçülmüş eğriler.
///
/// Ara değer: D₁ ≤ D ≤ D₂ için iki komşu eğri benzeşimle (F06-4, rᵢ = D/Dᵢ) D
/// çapına taşınır ve w = (D − D₁)/(D₂ − D₁) ile ağırlıklandırılır:
/// H(Q) = (1−w)·r₁²·H₁(Q/r₁) + w·r₂²·H₂(Q/r₂). Ölçülmüş çaplarda sonuç ölçümün
/// kendisidir; veriler benzeşime uyuyorsa sonuç benzeşimle aynıdır. Verim ve
/// NPSHr aynı ağırlıklarla, eşdeğer debide (r çarpanı olmadan) bulunur.
class ImpellerFamily {
  /// Çapı bilinmeyen eğriler atlanır; aynı çaptan yalnız ilki alınır.
  ImpellerFamily(Iterable<PumpCurve> curves) : members = _clean(curves);

  static List<PumpCurve> _clean(Iterable<PumpCurve> curves) {
    final out = <PumpCurve>[];
    for (final c in curves) {
      if (!(c.diameterM > 0)) continue;
      if (out.any((o) => _same(o.diameterM, c.diameterM))) continue;
      out.add(c);
    }
    out.sort((a, b) => a.diameterM.compareTo(b.diameterM));
    return List.unmodifiable(out);
  }

  static bool _same(double a, double b) => (a - b).abs() <= 1e-6 * math.max(a, b);

  /// Üyeler, çapa göre artan.
  final List<PumpCurve> members;

  /// Ara değer için en az iki farklı çap var mı.
  bool get usable => members.length >= 2;

  double get dMin => members.first.diameterM;
  double get dMax => members.last.diameterM;

  /// [d] çapında kullanılan yöntem.
  DiameterMethod methodFor(double d) {
    if (members.any((m) => _same(m.diameterM, d))) return DiameterMethod.measured;
    return d > dMin && d < dMax ? DiameterMethod.interpolated : DiameterMethod.affinityNearest;
  }

  /// [d]'yi çevreleyen üyeler ve üst üyenin ağırlığı (ölçülmüş çapta ve aralık
  /// dışında lo == hi, w = 0).
  ({PumpCurve lo, PumpCurve hi, double w}) bracket(double d) {
    for (final m in members) {
      if (_same(m.diameterM, d)) return (lo: m, hi: m, w: 0);
    }
    if (d < dMin) return (lo: members.first, hi: members.first, w: 0);
    if (d > dMax) return (lo: members.last, hi: members.last, w: 0);
    var i = 0;
    while (members[i + 1].diameterM < d) {
      i++;
    }
    final a = members[i], b = members[i + 1];
    return (lo: a, hi: b, w: (d - a.diameterM) / (b.diameterM - a.diameterM));
  }

  double? _blend(double d, double q, double? Function(PumpCurve c, double qEq, double r) f) {
    final b = bracket(d);
    final ra = d / b.lo.diameterM;
    final va = f(b.lo, q / ra, ra);
    if (b.w == 0) return va;
    final rb = d / b.hi.diameterM;
    final vb = f(b.hi, q / rb, rb);
    // yalnız birinde veri varsa o kullanılır
    if (va == null) return vb;
    if (vb == null) return va;
    return (1 - b.w) * va + b.w * vb;
  }

  /// H(Q) [m], [d] çapında.
  double headAt(double d, double q) => _blend(d, q, (c, x, r) => r * r * c.head.eval(x))!;

  /// η(Q) [0–1] (kırpma cezası içermez) veya null.
  double? etaAt(double d, double q) => _blend(d, q, (c, x, r) => c.etaAt(x));

  /// NPSHr(Q) [m] veya null.
  double? npshrAt(double d, double q) {
    final v = _blend(d, q, (c, x, r) => c.npshr?.eval(x));
    return v == null ? null : math.max(0, v);
  }

  /// Eğri sonu debisi [m³/s].
  double qEnd(double d) => _blend(d, 0, (c, x, r) => r * c.qMax)!;

  /// [d] çapındaki pompa durumu. Ölçülmüş çapta ve aralık dışında üyenin kendi
  /// eğrisi (aralık dışında benzeşim ve [etaTrimPer10] cezasıyla); arada [n]
  /// parçada örneklenmiş ara değer eğrisi.
  PumpState stateAt(double d,
      {double speedRatio = 1, double etaDropPer50 = 0, double etaTrimPer10 = 0, int n = 40}) {
    final b = bracket(d);
    if (b.w == 0) {
      final r = d / b.lo.diameterM;
      return PumpState.ratios(b.lo,
          speedRatio: speedRatio,
          diameterRatio: _same(d, b.lo.diameterM) ? 1 : r,
          etaDropPer50: etaDropPer50,
          etaTrimPer10: etaTrimPer10);
    }
    final end = qEnd(d);
    final c = PumpCurve(
      [
        for (var i = 0; i <= n; i++)
          () {
            final q = end * i / n;
            final e = etaAt(d, q);
            return PumpPoint(q, headAt(d, q), eta: e, npshr: npshrAt(d, q));
          }()
      ],
      speedRpm: b.lo.speedRpm,
      diameterM: d,
      method: FitMethod.spline,
      refDensity: b.lo.refDensity,
    );
    return PumpState.ratios(c, speedRatio: speedRatio, etaDropPer50: etaDropPer50, etaTrimPer10: etaTrimPer10);
  }
}

/// [diameterForDuty] sonucu.
class DiameterHit {
  const DiameterHit(this.diameterM, this.method, this.eta);

  /// Gereken çap [m].
  final double diameterM;

  /// Bu çaptaki eğrinin nasıl bulunduğu.
  final DiameterMethod method;

  /// Çalışma noktasındaki verim (kırpma cezasız) veya null.
  final double? eta;
}

/// Ailede (Q, H) noktasından geçen en küçük çapı bulur: H(Q; D) = H. Arama
/// aralığı 0,6·D_min … 1,1·D_maks. [extrapolation] eğri sonunun ötesine izin
/// (kesir). Nokta ailenin dışındaysa null.
DiameterHit? diameterForDuty(ImpellerFamily f, double q, double h, {double extrapolation = 0.1}) {
  if (!f.usable || !(q > 0) || !(h > 0)) return null;
  double g(double d) => f.headAt(d, q) - h;
  bool inRange(double d) => q <= f.qEnd(d) * (1 + extrapolation);
  final lo = 0.6 * f.dMin, hi = 1.1 * f.dMax;
  const n = 240;
  double? a;
  for (var i = 0; i <= n; i++) {
    final d = lo + (hi - lo) * i / n;
    if (!inRange(d)) {
      a = null;
      continue;
    }
    final v = g(d);
    if (v >= 0) {
      if (a == null) return null; // eğrinin ulaştığı ilk çapta basma zaten fazla
      var x0 = a, x1 = d;
      for (var k = 0; k < 80; k++) {
        final m = (x0 + x1) / 2;
        g(m) < 0 ? x0 = m : x1 = m;
      }
      final r = (x0 + x1) / 2;
      return DiameterHit(r, f.methodFor(r), f.etaAt(r, q));
    }
    a = d;
  }
  return null;
}

/// Eğri ayarı (AG-096): H'(Q) = H(Q) + ΔH − κ·H(0)·(Q/Q_son)².
/// [dH] kapama basıncını ve bütün eğriyi kaydırır [m]; [curvature] κ kapama
/// basıncını değiştirmeden eğriyi dikleştirir (+) ya da yatıklaştırır (−):
/// κ = 0,1 eğri sonunda basmayı kapama basıncının %10'u kadar düşürür. Verim,
/// NPSHr ve güç değerleri değişmez; basma 0'ın altına inmez.
List<PumpPoint> adjustPoints(List<PumpPoint> pts, {double dH = 0, double curvature = 0}) {
  if (pts.isEmpty || (dH == 0 && curvature == 0)) return pts;
  final s = [...pts]..sort((a, b) => a.q.compareTo(b.q));
  final qm = s.last.q, h0 = s.first.h;
  return [
    for (final p in s)
      () {
        final x = qm > 0 ? p.q / qm : 0.0;
        return PumpPoint(p.q, math.max(0, p.h + dH - curvature * h0 * x * x),
            eta: p.eta, npshr: p.npshr, powerW: p.powerW);
      }()
  ];
}

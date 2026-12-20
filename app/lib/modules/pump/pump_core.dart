/// Pompa hesap çekirdeği (lane P) — saf Dart, yalnız SI birimleri.
///
/// Birimler: debi Q [m³/s], basma yüksekliği H [m akışkan sütunu], güç [W],
/// devir [rpm], çark çapı [m], verim [0–1 kesir], yoğunluk [kg/m³], basınç [Pa].
///
/// Formül kimlikleri iç formül listesine (F06-x) ve
/// (F09-x) listesine aittir.
///
/// İçerik:
/// - [FittedCurve]: noktalardan sürekli eğri (F06-2): en küçük kareler polinomu,
///   doğal kübik spline, şekil koruyan (PCHIP) kübik, doğrusal; uç dışı politika.
/// - [PumpCurve] / [PumpState]: H(Q), η(Q), P(Q), NPSHr(Q); devir/çark benzeşimi (F06-4).
/// - [SystemCurve]: H = Hs + k·Qⁿ (F06-3) tasarım noktasından, basınç+kot farkından
///   veya örnek noktalardan.
/// - [solveDuty], [solveFixedFlow], [solveFixedHead]: çalışma noktası, BEP, tercih
///   edilen bölge, uyarılar (F06-1, F06-3, F06-8).
/// - [CombinedCurve]: seri / paralel birleşik eğri ve pompa payları (F06-5).
/// - [npshAvailable]: NPSHa ve pay kontrolü (F06-7), su buhar basıncı (F09-6).
/// - [annualEnergy], [compareThrottleVsVfd]: enerji ve maliyet.
/// - [searchPumps]: görev noktasına göre kütüphane araması (AG-104).
library;

import 'dart:math' as math;

import 'pump_family.dart';

/// Standart yerçekimi ivmesi g₀ [m/s²].
const double g0 = 9.80665;

/// 20 °C su yoğunluğu [kg/m³] (F09-4 Kell, 998.20) — varsayılan akışkan.
const double rhoWater20 = 998.2;

// ---------------------------------------------------------------------------
// Güç (F06-6)
// ---------------------------------------------------------------------------

/// Hidrolik güç P_hid = ρ·g·Q·H [W] (F06-6). [q] m³/s, [h] m, [rho] kg/m³.
double hydraulicPower(double q, double h, double rho) => rho * g0 * q * h;

/// Mil gücü P_mil = ρ·g·Q·H / η [W] (F06-6). [eta] 0–1 kesir; η ≤ 0 → NaN.
double shaftPower(double q, double h, double rho, double eta) =>
    eta > 0 ? hydraulicPower(q, h, rho) / eta : double.nan;

/// Özgül hız n_q = n·√Q / H^0.75 (metrik, Q m³/s, H m, n rpm) — pompa tipini
/// sınıflandırmak için bilgi amaçlı (`genel-bilgi`). H ≤ 0 → NaN.
double specificSpeed(double speedRpm, double q, double h) =>
    h > 0 && q >= 0 ? speedRpm * math.sqrt(q) / math.pow(h, 0.75) : double.nan;

// ---------------------------------------------------------------------------
// Eğri uydurma (F06-2)
// ---------------------------------------------------------------------------

/// Eğri uydurma yöntemi (F06-2).
enum FitMethod {
  /// Otomatik: 2 nokta doğrusal, 3 nokta parabol (tam), 4+ nokta doğal kübik
  /// spline; spline veride olmayan bir eğim tersine dönmesi (aşma) üretirse PCHIP.
  auto,

  /// Parçalı doğrusal (noktalardan geçer).
  linear,

  /// H = a₀ + a₁Q + a₂Q² en küçük kareler (F06-2, önerilen yöntem).
  quadratic,

  /// H = a₀ + a₁Q + a₂Q² + a₃Q³ en küçük kareler (F06-2, 6+ nokta önerisi).
  cubic,

  /// Doğal kübik spline (noktalardan geçer; görülen ürün değerlerine en yakın).
  spline,

  /// Şekil koruyan parçalı kübik Hermite (PCHIP; sayısallaştırılmış gürültülü
  /// noktalarda salınım yapmaz).
  pchip,
}

/// Noktalardan uydurulmuş sürekli tek değişkenli eğri y(x).
///
/// Uç dışı politika: en küçük kareler polinomları (parabol/kübik) modelin
/// kendisidir ve aralık dışında da polinomla hesaplanır (F06-5 örneğindeki seri
/// çalışma noktası son noktanın ötesindedir); ara değer yöntemlerinde (spline,
/// PCHIP, doğrusal) veri aralığı [xMin, xMax] dışında uçtaki değer ve eğimle
/// doğrusal devam edilir. Pompa tarafında uç dışı pay [PumpState.extrapolation]
/// ile sınırlanır ve sonuç "uç dışı / run-out" olarak işaretlenir.
class FittedCurve {
  FittedCurve._(this.xs, this.ys, this.method, this._poly, this._scale,
      this._m, this.throughOrigin);

  /// [xs]/[ys] noktalarından eğri uydurur. Noktalar x'e göre sıralanır; aynı x
  /// değerleri ortalanır. En az 1 nokta gerekir (1 nokta → sabit).
  /// [throughOrigin] yalnız polinom yöntemlerinde y(0)=0 kısıtı koyar (verim).
  factory FittedCurve.fit(List<double> xs, List<double> ys,
      {FitMethod method = FitMethod.auto, bool throughOrigin = false}) {
    if (xs.length != ys.length || xs.isEmpty) {
      throw ArgumentError('FittedCurve.fit: need ≥1 point and equal lengths');
    }
    // sırala + yinelenen x'leri birleştir
    final idx = List<int>.generate(xs.length, (i) => i)
      ..sort((a, b) => xs[a].compareTo(xs[b]));
    final sx = <double>[], sy = <double>[];
    var i = 0;
    while (i < idx.length) {
      final x = xs[idx[i]];
      var sum = 0.0;
      var n = 0;
      while (i < idx.length && (xs[idx[i]] - x).abs() <= 1e-12 * (1 + x.abs())) {
        sum += ys[idx[i]];
        n++;
        i++;
      }
      sx.add(x);
      sy.add(sum / n);
    }
    final n = sx.length;
    var m = method;
    if (m == FitMethod.auto) {
      m = n <= 2
          ? FitMethod.linear
          : n == 3
              ? FitMethod.quadratic
              : FitMethod.spline;
    }
    // derece için yeterli nokta yoksa düşür (d. derece: d+1 nokta; orijin kısıtında d)
    final free = throughOrigin ? 0 : 1;
    if (m == FitMethod.cubic && n < 3 + free) m = FitMethod.quadratic;
    if (m == FitMethod.quadratic && n < 2 + free) m = FitMethod.linear;
    if ((m == FitMethod.spline || m == FitMethod.pchip) && n < 3) {
      m = FitMethod.linear;
    }
    if (n == 1) m = FitMethod.linear;

    final scale = sx.last.abs() > 0 ? sx.last.abs() : 1.0;
    switch (m) {
      case FitMethod.quadratic:
      case FitMethod.cubic:
        final deg = m == FitMethod.quadratic ? 2 : 3;
        final c = _lsq(sx.map((x) => x / scale).toList(), sy, deg, throughOrigin);
        return FittedCurve._(sx, sy, m, c, scale, null, throughOrigin);
      case FitMethod.spline:
        final c = FittedCurve._(sx, sy, m, null, scale, _naturalSplineM(sx, sy), false);
        if (method == FitMethod.auto && c._overshoots()) {
          return FittedCurve._(sx, sy, FitMethod.pchip, null, scale, _pchipSlopes(sx, sy), false);
        }
        return c;
      case FitMethod.pchip:
        return FittedCurve._(sx, sy, m, null, scale, _pchipSlopes(sx, sy), false);
      case FitMethod.linear:
      case FitMethod.auto:
        return FittedCurve._(sx, sy, FitMethod.linear, null, scale, null, false);
    }
  }

  /// Sıralanmış, birleştirilmiş veri noktaları.
  final List<double> xs, ys;

  /// Kullanılan (çözümlenmiş, hiçbir zaman [FitMethod.auto] olmayan) yöntem.
  final FitMethod method;

  /// Polinom için y(0)=0 kısıtı kullanıldı mı.
  final bool throughOrigin;

  final List<double>? _poly; // ölçekli x için katsayılar a0..ad
  final double _scale;
  // spline: ikinci türevler M_i ; pchip: eğimler m_i
  final List<double>? _m;

  /// Veri aralığı başlangıcı.
  double get xMin => xs.first;

  /// Veri aralığı sonu.
  double get xMax => xs.last;

  /// Polinom katsayıları a₀..a_d (ölçeksiz x için: y = Σ a_k x^k), polinom
  /// olmayan yöntemlerde null. F06-2 örneği: (60, 0.0125, −0.0015625) [Q m³/h].
  List<double>? get coefficients {
    final p = _poly;
    if (p == null) return null;
    return [for (var k = 0; k < p.length; k++) p[k] / math.pow(_scale, k)];
  }

  /// Aralık içindeki değer (uç dışı doğrusal devam).
  double eval(double x) {
    if (xs.length == 1) return ys.first;
    if (_poly != null) return _inner(x);
    if (x < xMin) return _inner(xMin) + _innerSlope(xMin) * (x - xMin);
    if (x > xMax) return _inner(xMax) + _innerSlope(xMax) * (x - xMax);
    return _inner(x);
  }

  /// dy/dx (uç dışında uç eğimi).
  double slope(double x) {
    if (xs.length == 1) return 0;
    if (_poly != null) return _innerSlope(x);
    return _innerSlope(x.clamp(xMin, xMax));
  }

  /// Veri noktalarındaki en büyük mutlak artık |yᵢ − y(xᵢ)|.
  double get maxResidual {
    var r = 0.0;
    for (var i = 0; i < xs.length; i++) {
      r = math.max(r, (ys[i] - _inner(xs[i])).abs());
    }
    return r;
  }

  /// Artıkların karesel ortalamasının karekökü.
  double get rmsResidual {
    var s = 0.0;
    for (var i = 0; i < xs.length; i++) {
      final d = ys[i] - _inner(xs[i]);
      s += d * d;
    }
    return math.sqrt(s / xs.length);
  }

  int _seg(double x) {
    var lo = 0, hi = xs.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (xs[mid] <= x) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  double _inner(double x) {
    switch (method) {
      case FitMethod.quadratic:
      case FitMethod.cubic:
        final p = _poly!;
        final t = x / _scale;
        var y = 0.0;
        for (var k = p.length - 1; k >= 0; k--) {
          y = y * t + p[k];
        }
        return y;
      case FitMethod.spline:
        final i = _seg(x);
        final h = xs[i + 1] - xs[i];
        final a = (xs[i + 1] - x) / h, b = (x - xs[i]) / h;
        final m = _m!;
        return a * ys[i] +
            b * ys[i + 1] +
            ((a * a * a - a) * m[i] + (b * b * b - b) * m[i + 1]) * h * h / 6;
      case FitMethod.pchip:
        final i = _seg(x);
        final h = xs[i + 1] - xs[i];
        final t = (x - xs[i]) / h;
        final t2 = t * t, t3 = t2 * t;
        final m = _m!;
        return (2 * t3 - 3 * t2 + 1) * ys[i] +
            (t3 - 2 * t2 + t) * h * m[i] +
            (-2 * t3 + 3 * t2) * ys[i + 1] +
            (t3 - t2) * h * m[i + 1];
      case FitMethod.linear:
      case FitMethod.auto:
        final i = _seg(x);
        final h = xs[i + 1] - xs[i];
        return ys[i] + (ys[i + 1] - ys[i]) * (x - xs[i]) / h;
    }
  }

  double _innerSlope(double x) {
    switch (method) {
      case FitMethod.quadratic:
      case FitMethod.cubic:
        final p = _poly!;
        final t = x / _scale;
        var d = 0.0;
        for (var k = p.length - 1; k >= 1; k--) {
          d = d * t + k * p[k];
        }
        return d / _scale;
      case FitMethod.spline:
        final i = _seg(x);
        final h = xs[i + 1] - xs[i];
        final a = (xs[i + 1] - x) / h, b = (x - xs[i]) / h;
        final m = _m!;
        return (ys[i + 1] - ys[i]) / h -
            (3 * a * a - 1) / 6 * h * m[i] +
            (3 * b * b - 1) / 6 * h * m[i + 1];
      case FitMethod.pchip:
        final i = _seg(x);
        final h = xs[i + 1] - xs[i];
        final t = (x - xs[i]) / h;
        final t2 = t * t;
        final m = _m!;
        return ((6 * t2 - 6 * t) * ys[i] +
                    (3 * t2 - 4 * t + 1) * h * m[i] +
                    (-6 * t2 + 6 * t) * ys[i + 1] +
                    (3 * t2 - 2 * t) * h * m[i + 1]) /
                h;
      case FitMethod.linear:
      case FitMethod.auto:
        final i = math.min(_seg(x), xs.length - 2);
        return (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]);
    }
  }

  /// Veri tekdüze (artmayan/azalmayan) iken eğri aralık içinde ters yönde eğim
  /// üretiyor mu (spline aşması).
  bool _overshoots() {
    var nonInc = true, nonDec = true;
    for (var i = 1; i < ys.length; i++) {
      if (ys[i] > ys[i - 1]) nonInc = false;
      if (ys[i] < ys[i - 1]) nonDec = false;
    }
    if (!nonInc && !nonDec) return false;
    final span = ys.reduce(math.max) - ys.reduce(math.min);
    const steps = 400;
    var prev = _inner(xMin);
    for (var k = 1; k <= steps; k++) {
      final y = _inner(xMin + (xMax - xMin) * k / steps);
      if (nonInc && y > prev + 1e-9 * (1 + span)) return true;
      if (nonDec && y < prev - 1e-9 * (1 + span)) return true;
      prev = y;
    }
    return false;
  }

  static List<double> _lsq(List<double> x, List<double> y, int deg, bool origin) {
    final k0 = origin ? 1 : 0;
    final nc = deg + 1 - k0;
    final a = List.generate(nc, (_) => List<double>.filled(nc + 1, 0));
    for (var i = 0; i < x.length; i++) {
      final pw = [for (var k = k0; k <= deg; k++) math.pow(x[i], k).toDouble()];
      for (var r = 0; r < nc; r++) {
        for (var c = 0; c < nc; c++) {
          a[r][c] += pw[r] * pw[c];
        }
        a[r][nc] += pw[r] * y[i];
      }
    }
    final sol = _gauss(a);
    return [if (origin) 0.0, ...sol];
  }

  /// Kısmi pivotlamalı Gauss eliminasyonu (normal denklemler, F06-2 adım 1).
  static List<double> _gauss(List<List<double>> a) {
    final n = a.length;
    for (var c = 0; c < n; c++) {
      var p = c;
      for (var r = c + 1; r < n; r++) {
        if (a[r][c].abs() > a[p][c].abs()) p = r;
      }
      final t = a[c];
      a[c] = a[p];
      a[p] = t;
      final d = a[c][c];
      if (d.abs() < 1e-300) continue;
      for (var r = c + 1; r < n; r++) {
        final f = a[r][c] / d;
        for (var k = c; k <= n; k++) {
          a[r][k] -= f * a[c][k];
        }
      }
    }
    final x = List<double>.filled(n, 0);
    for (var i = n - 1; i >= 0; i--) {
      var s = a[i][n];
      for (var j = i + 1; j < n; j++) {
        s -= a[i][j] * x[j];
      }
      x[i] = a[i][i].abs() < 1e-300 ? 0 : s / a[i][i];
    }
    return x;
  }

  static List<double> _naturalSplineM(List<double> x, List<double> y) {
    final n = x.length;
    final m = List<double>.filled(n, 0);
    if (n < 3) return m;
    // üç köşegenli sistem (Thomas)
    final a = List<double>.filled(n, 0), b = List<double>.filled(n, 1);
    final c = List<double>.filled(n, 0), d = List<double>.filled(n, 0);
    for (var i = 1; i < n - 1; i++) {
      final h0 = x[i] - x[i - 1], h1 = x[i + 1] - x[i];
      a[i] = h0 / 6;
      b[i] = (h0 + h1) / 3;
      c[i] = h1 / 6;
      d[i] = (y[i + 1] - y[i]) / h1 - (y[i] - y[i - 1]) / h0;
    }
    for (var i = 1; i < n; i++) {
      final w = a[i] / b[i - 1];
      b[i] -= w * c[i - 1];
      d[i] -= w * d[i - 1];
    }
    m[n - 1] = d[n - 1] / b[n - 1];
    for (var i = n - 2; i >= 0; i--) {
      m[i] = (d[i] - c[i] * m[i + 1]) / b[i];
    }
    return m;
  }

  static List<double> _pchipSlopes(List<double> x, List<double> y) {
    final n = x.length;
    final h = [for (var i = 0; i < n - 1; i++) x[i + 1] - x[i]];
    final dl = [for (var i = 0; i < n - 1; i++) (y[i + 1] - y[i]) / h[i]];
    final m = List<double>.filled(n, 0);
    for (var i = 1; i < n - 1; i++) {
      if (dl[i - 1] * dl[i] <= 0) {
        m[i] = 0;
      } else {
        final w1 = 2 * h[i] + h[i - 1], w2 = h[i] + 2 * h[i - 1];
        m[i] = (w1 + w2) / (w1 / dl[i - 1] + w2 / dl[i]);
      }
    }
    double endSlope(double h0, double h1, double d0, double d1) {
      var s = ((2 * h0 + h1) * d0 - h0 * d1) / (h0 + h1);
      if (s * d0 <= 0) {
        s = 0;
      } else if (d0 * d1 <= 0 && s.abs() > (3 * d0).abs()) {
        s = 3 * d0;
      }
      return s;
    }

    if (n == 2) {
      m[0] = dl[0];
      m[1] = dl[0];
    } else {
      m[0] = endSlope(h[0], h[1], dl[0], dl[1]);
      m[n - 1] = endSlope(h[n - 2], h[n - 3], dl[n - 2], dl[n - 3]);
    }
    return m;
  }
}

// ---------------------------------------------------------------------------
// Kök bulma yardımcıları
// ---------------------------------------------------------------------------

/// [a, b] aralığında f'nin tüm işaret değişimlerini [samples] eşit parçada tarar
/// ve her birini Illinois (düzeltilmiş regula falsi) ile inceltir. Artan sırada
/// kökleri döndürür. Saf sayısal yardımcı.
List<double> findRoots(double Function(double) f, double a, double b,
    {int samples = 400}) {
  final roots = <double>[];
  if (!(b > a)) return roots;
  var x0 = a, f0 = f(a);
  if (f0 == 0) roots.add(a);
  for (var i = 1; i <= samples; i++) {
    final x1 = a + (b - a) * i / samples;
    final f1 = f(x1);
    if (f1 == 0) {
      roots.add(x1);
    } else if (f0 != 0 && (f0 < 0) != (f1 < 0)) {
      roots.add(_illinois(f, x0, x1, f0, f1));
    }
    x0 = x1;
    f0 = f1;
  }
  return roots;
}

double _illinois(double Function(double) f, double a, double b, double fa, double fb) {
  var side = 0;
  var c = a;
  for (var it = 0; it < 200; it++) {
    c = (a * fb - b * fa) / (fb - fa);
    final fc = f(c);
    if (fc == 0 || (b - a).abs() <= 1e-14 * (1 + c.abs())) return c;
    if ((fc < 0) == (fb < 0)) {
      b = c;
      fb = fc;
      if (side == -1) fa /= 2;
      side = -1;
    } else {
      a = c;
      fa = fc;
      if (side == 1) fb /= 2;
      side = 1;
    }
  }
  return c;
}

/// [a, b] aralığında f'nin en büyük değerinin yerini bulur (yoğun tarama +
/// altın oran inceltmesi).
double argMax(double Function(double) f, double a, double b, {int samples = 200}) {
  var best = a, fb = f(a);
  for (var i = 1; i <= samples; i++) {
    final x = a + (b - a) * i / samples;
    final v = f(x);
    if (v > fb) {
      fb = v;
      best = x;
    }
  }
  final step = (b - a) / samples;
  var lo = math.max(a, best - step), hi = math.min(b, best + step);
  const gr = 0.6180339887498949;
  var c = hi - gr * (hi - lo), d = lo + gr * (hi - lo);
  for (var it = 0; it < 80; it++) {
    if (f(c) > f(d)) {
      hi = d;
    } else {
      lo = c;
    }
    c = hi - gr * (hi - lo);
    d = lo + gr * (hi - lo);
  }
  final x = (lo + hi) / 2;
  return f(x) >= fb ? x : best;
}

// ---------------------------------------------------------------------------
// Pompa eğrisi (F06-1, F06-2)
// ---------------------------------------------------------------------------

/// Pompa eğrisinin bir noktası (referans devir ve çapta).
class PumpPoint {
  const PumpPoint(this.q, this.h, {this.eta, this.npshr, this.powerW});

  /// Debi [m³/s].
  final double q;

  /// Basma yüksekliği [m].
  final double h;

  /// Verim [0–1], bilinmiyorsa null. Kapama noktasında genelde 0.
  final double? eta;

  /// Gerekli NPSH [m], bilinmiyorsa null.
  final double? npshr;

  /// Mil gücü [W] (eğrinin [PumpCurve.refDensity] yoğunluğunda), bilinmiyorsa null.
  final double? powerW;

  /// JSON (kısa anahtarlar; SI).
  Map<String, dynamic> toJson() => {
        'q': q,
        'h': h,
        if (eta != null) 'e': eta,
        if (npshr != null) 'n': npshr,
        if (powerW != null) 'p': powerW,
      };

  /// JSON'dan okur; eksik/bozuk alanlar 0/null olur.
  static PumpPoint fromJson(Map<String, dynamic> j) => PumpPoint(
        _d(j['q']) ?? 0,
        _d(j['h']) ?? 0,
        eta: _d(j['e']),
        npshr: _d(j['n']),
        powerW: _d(j['p']),
      );
}

double? _d(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

/// Eğri nokta tablosu doğrulama sorunları.
enum CurveIssue {
  /// İkiden az farklı debili nokta.
  tooFewPoints,

  /// Negatif debi veya basma.
  negativeValue,

  /// Aynı debi birden fazla kez.
  duplicateFlow,

  /// Verim 0–1 aralığı dışında.
  etaOutOfRange,

  /// Basma debiyle artıyor (kararsız/düşen — "drooping" — eğri) — uyarı.
  risingHead,

  /// Kapama (Q = 0) noktası yok; eğri sıfıra uç dışı uzatılır — uyarı.
  noShutoff,
}

/// Referans devir [speedRpm] ve çark çapında [diameterM] ölçülmüş pompa eğrisi
/// (F06-1 "eğri" modeli, F06-2 uydurma). Debi–basma zorunlu; verim, NPSHr ve
/// güç noktaları isteğe bağlı.
class PumpCurve {
  /// [points] sıralanır. [method] H(Q), NPSHr(Q) ve P(Q) için; [etaMethod]
  /// verih için (null → [method]). [refDensity] güç sütununun ölçüldüğü
  /// akışkan yoğunluğu (güç ρ ile orantılı ölçeklenir).
  PumpCurve(List<PumpPoint> points,
      {this.speedRpm = 0,
      this.diameterM = 0,
      this.method = FitMethod.auto,
      FitMethod? etaMethod,
      this.refDensity = rhoWater20})
      : points = List.unmodifiable([...points]..sort((a, b) => a.q.compareTo(b.q))),
        etaMethod = etaMethod ?? method {
    if (this.points.isEmpty) throw ArgumentError('PumpCurve: no points');
    head = FittedCurve.fit([for (final p in this.points) p.q],
        [for (final p in this.points) p.h],
        method: method);
    final ep = this.points.where((p) => p.eta != null).toList();
    eta = ep.length >= 2
        ? FittedCurve.fit([for (final p in ep) p.q], [for (final p in ep) p.eta!],
            method: this.etaMethod, throughOrigin: true)
        : null;
    final np = this.points.where((p) => p.npshr != null).toList();
    npshr = np.length >= 2
        ? FittedCurve.fit([for (final p in np) p.q], [for (final p in np) p.npshr!],
            method: method)
        : null;
    final pp = this.points.where((p) => p.powerW != null).toList();
    power = pp.length >= 2
        ? FittedCurve.fit([for (final p in pp) p.q], [for (final p in pp) p.powerW!],
            method: method)
        : null;
    final qm = qMax;
    _peakQ = qm > 0 ? argMax(head.eval, 0, qm) : 0;
    if (eta != null && qm > 0) {
      final f = eta!;
      final lo = f.xMin, hi = f.xMax;
      _bepQ = argMax(f.eval, lo, hi);
      _bepEta = f.eval(_bepQ!);
    } else if (power != null && qm > 0) {
      double e(double q) => _etaFromPower(q) ?? 0;
      _bepQ = argMax(e, 0, qm);
      _bepEta = e(_bepQ!);
    }
  }

  /// Nokta tablosu (debiye göre sıralı).
  final List<PumpPoint> points;

  /// Eğrinin referans devri [rpm] (0 = bilinmiyor; benzeşim yalnız oranla).
  final double speedRpm;

  /// Eğrinin referans çark çapı [m] (0 = bilinmiyor).
  final double diameterM;

  /// H, NPSHr, P uydurma yöntemi.
  final FitMethod method;

  /// Verim uydurma yöntemi.
  final FitMethod etaMethod;

  /// Güç noktalarının yoğunluğu [kg/m³].
  final double refDensity;

  /// H(Q) [m].
  late final FittedCurve head;

  /// η(Q) [0–1] (polinomlarda orijinden geçer) veya null.
  late final FittedCurve? eta;

  /// NPSHr(Q) [m] veya null.
  late final FittedCurve? npshr;

  /// P_mil(Q) [W] (ρ = [refDensity]) veya null.
  late final FittedCurve? power;

  double _peakQ = 0;
  double? _bepQ, _bepEta;

  /// Son nokta debisi (veri aralığı sonu) [m³/s].
  double get qMax => points.last.q;

  /// Kapama basıncı H(0) [m].
  double get shutoffHead => head.eval(0);

  /// H'nin en büyük olduğu debi [m³/s]; > 0 ise eğri bu debiye kadar yükselir
  /// (düşen/"drooping" eğri; bu bölgede çalışma kararsız olabilir).
  double get peakHeadQ => _peakQ;

  /// En büyük basma [m].
  double get peakHead => head.eval(_peakQ);

  /// Eğri Q > 0'da yükselen bir bölge içeriyor mu.
  bool get hasRisingSegment => _peakQ > 1e-9 * (1 + qMax) && peakHead > shutoffHead + 1e-9;

  /// En iyi verim noktası debisi (BEP) [m³/s], verim/güç yoksa null.
  double? get bepQ => _bepQ;

  /// BEP verimi [0–1].
  double? get bepEta => _bepEta;

  /// Uç dışı mı ([q] veri aralığı dışında).
  bool isExtrapolated(double q) => q > qMax * (1 + 1e-9) || q < points.first.q - 1e-12;

  /// H(Q) [m] referans koşulda.
  double headAt(double q) => head.eval(q);

  double? _etaFromPower(double q) {
    final p = power?.eval(q);
    if (p == null || p <= 0) return null;
    return (refDensity * g0 * q * head.eval(q) / p).clamp(0.0, 1.0);
  }

  /// η(Q) [0–1] referans koşulda; verim eğrisi yoksa güç eğrisinden
  /// η = ρ_ref·g·Q·H / P türetilir; ikisi de yoksa null.
  double? etaAt(double q) {
    final e = eta;
    if (e != null) return e.eval(q).clamp(0.0, 1.0);
    return _etaFromPower(q);
  }

  /// Nokta tablosu doğrulaması (boş liste = sorun yok).
  static List<CurveIssue> validate(List<PumpPoint> pts) {
    final out = <CurveIssue>[];
    final qs = pts.map((p) => p.q).toSet();
    if (qs.length < 2) out.add(CurveIssue.tooFewPoints);
    if (qs.length < pts.length) out.add(CurveIssue.duplicateFlow);
    if (pts.any((p) => p.q < 0 || p.h < 0 || (p.npshr ?? 0) < 0 || (p.powerW ?? 0) < 0)) {
      out.add(CurveIssue.negativeValue);
    }
    if (pts.any((p) => p.eta != null && (p.eta! < 0 || p.eta! > 1))) {
      out.add(CurveIssue.etaOutOfRange);
    }
    if (pts.isNotEmpty && !pts.any((p) => p.q == 0)) out.add(CurveIssue.noShutoff);
    final s = [...pts]..sort((a, b) => a.q.compareTo(b.q));
    for (var i = 1; i < s.length; i++) {
      if (s[i].q > s[i - 1].q && s[i].h > s[i - 1].h + 1e-9) {
        out.add(CurveIssue.risingHead);
        break;
      }
    }
    return out;
  }

  /// JSON nokta listesi ölçülmüş eğri olarak kullanılabilir mi (≥ 2 farklı debi,
  /// negatif değer yok).
  static bool usable(Object? pts) {
    if (pts is! List) return false;
    final v = validate([
      for (final p in pts)
        if (p is Map) PumpPoint.fromJson(p.cast<String, dynamic>())
    ]);
    return !v.contains(CurveIssue.tooFewPoints) && !v.contains(CurveIssue.negativeValue);
  }

  /// JSON (SI).
  Map<String, dynamic> toJson() => {
        'pts': [for (final p in points) p.toJson()],
        'n': speedRpm,
        'd': diameterM,
        'fit': method.name,
        'efit': etaMethod.name,
        'rho': refDensity,
      };

  /// JSON'dan okur. Geçersiz/eksik nokta listesinde [ArgumentError].
  static PumpCurve fromJson(Map<String, dynamic> j) {
    final pts = [
      for (final p in (j['pts'] as List? ?? const []))
        if (p is Map) PumpPoint.fromJson(p.cast<String, dynamic>())
    ];
    FitMethod m(Object? v) =>
        FitMethod.values.firstWhere((e) => e.name == v, orElse: () => FitMethod.auto);
    return PumpCurve(pts,
        speedRpm: _d(j['n']) ?? 0,
        diameterM: _d(j['d']) ?? 0,
        method: m(j['fit']),
        etaMethod: m(j['efit'] ?? j['fit']),
        refDensity: _d(j['rho']) ?? rhoWater20);
  }
}

// ---------------------------------------------------------------------------
// Basma kaynağı arayüzü + benzeşimli pompa durumu (F06-4)
// ---------------------------------------------------------------------------

/// H(Q) veren her şey (tek pompa, seri/paralel birleşik eğri).
abstract class HeadSource {
  /// H(Q) [m].
  double headAt(double q);

  /// Veri aralığı sonu [m³/s] (bu debinin ötesi uç dışı).
  double get qEnd;

  /// İzin verilen en büyük debi [m³/s] (uç dışı pay dahil).
  double get qLimit;
}

/// Bir [PumpCurve]'ün belirli devir ve çark çapında çalışması (benzeşim, F06-4):
/// r = (n/n₀)·(D/D₀); Q = r·Q₀, H = r²·H₀, P = r³·P₀ (eşdeğer noktada verim sabit).
class PumpState implements HeadSource {
  /// [speedRpm]/[diameterM] null → eğrinin referans değeri. Referans 0 ise oran 1.
  /// [etaDropPer50]: devir %50 düşünce verimdeki puan düşüşü (0–1 kesir; görülen
  /// kural ≈ 0.05; varsayılan 0 = saf benzeşim). [extrapolation]: son noktanın
  /// ötesine izin verilen uç dışı pay (kesir).
  PumpState(this.curve,
      {double? speedRpm,
      double? diameterM,
      this.etaDropPer50 = 0,
      this.etaTrimPer10 = 0,
      this.extrapolation = 0.1})
      : speedRatio =
            speedRpm != null && curve.speedRpm > 0 ? speedRpm / curve.speedRpm : 1.0,
        diameterRatio =
            diameterM != null && curve.diameterM > 0 ? diameterM / curve.diameterM : 1.0;

  /// Oranlarla kurar (referans devir/çap bilinmese de çalışır): n/n₀ = [speedRatio],
  /// D/D₀ = [diameterRatio].
  const PumpState.ratios(this.curve,
      {this.speedRatio = 1,
      this.diameterRatio = 1,
      this.etaDropPer50 = 0,
      this.etaTrimPer10 = 0,
      this.extrapolation = 0.1});

  /// Taban eğri.
  final PumpCurve curve;

  /// n/n₀.
  final double speedRatio;

  /// D/D₀.
  final double diameterRatio;

  /// Devir düşüşünde verim cezası (kesir, %50 devir düşüşü başına).
  final double etaDropPer50;

  /// Çark kırpmada verim cezası (kesir, %10 çap küçülmesi başına; 0 = saf
  /// benzeşim). Yalnız [diameterRatio] < 1 iken uygulanır: Δη = k·(1 − D/D₀)/0,10
  /// (`genel-bilgi`: kırpmada kanat–salyangoz boşluğu büyür, verim düşer).
  final double etaTrimPer10;

  /// Uç dışı pay (kesir).
  final double extrapolation;

  /// Toplam benzeşim oranı r = (n/n₀)(D/D₀).
  double get ratio => speedRatio * diameterRatio;

  /// Etkin devir [rpm] (referans bilinmiyorsa 0).
  double get effectiveSpeed => curve.speedRpm * speedRatio;

  /// Etkin çap [m] (referans bilinmiyorsa 0).
  double get effectiveDiameter => curve.diameterM * diameterRatio;

  /// Oranları değiştirilmiş kopya.
  PumpState copyWith({double? speedRatio, double? diameterRatio, double? etaDropPer50}) =>
      PumpState.ratios(curve,
          speedRatio: speedRatio ?? this.speedRatio,
          diameterRatio: diameterRatio ?? this.diameterRatio,
          etaDropPer50: etaDropPer50 ?? this.etaDropPer50,
          etaTrimPer10: etaTrimPer10,
          extrapolation: extrapolation);

  @override
  double get qEnd => ratio * curve.qMax;

  @override
  double get qLimit => qEnd * (1 + extrapolation);

  /// [q] veri aralığının ötesinde mi.
  bool isExtrapolated(double q) => q > qEnd * (1 + 1e-9);

  /// H(Q) = r²·H₀(Q/r) [m] (F06-4).
  @override
  double headAt(double q) {
    final r = ratio;
    return r * r * curve.head.eval(q / r);
  }

  /// η(Q) = η₀(Q/r) − ceza [0–1] (eşdeğer noktada sabit verim, F06-4); yoksa null.
  double? etaAt(double q) {
    final e = curve.etaAt(q / ratio);
    if (e == null) return null;
    final sr = speedRatio;
    final dr = diameterRatio;
    final pen = (sr < 1 ? etaDropPer50 * (1 - sr) / 0.5 : 0.0) + (dr < 1 ? etaTrimPer10 * (1 - dr) / 0.1 : 0.0);
    return (e - pen).clamp(0.0, 1.0);
  }

  /// NPSHr(Q) = (n/n₀)²·NPSHr₀(Q/r) [m] (F06-4 notu: NPSHr devirle ≈ kare);
  /// çap değişiminde yalnız eşdeğer noktaya kaydırılır. Yoksa null.
  double? npshrAt(double q) {
    final f = curve.npshr;
    if (f == null) return null;
    final sr = speedRatio;
    return math.max(0, sr * sr * f.eval(q / ratio));
  }

  /// Mil gücü [W] [rho] akışkanında: η biliniyorsa ρgQH/η; yalnız güç eğrisi
  /// varsa P₀(Q/r)·r³·ρ/ρ_ref (F06-4, F06-6). Bilinmiyorsa null.
  double? shaftPowerAt(double q, double rho) {
    final e = etaAt(q);
    if (e != null && e > 0) return shaftPower(q, headAt(q), rho, e);
    final p = curve.power;
    if (p == null) return null;
    final r = ratio;
    return p.eval(q / r) * r * r * r * rho / curve.refDensity;
  }

  /// BEP debisi bu koşulda [m³/s] (Q_BEP·r).
  double? get bepQ => curve.bepQ == null ? null : curve.bepQ! * ratio;

  /// En büyük basmanın debisi bu koşulda [m³/s].
  double get peakHeadQ => curve.peakHeadQ * ratio;
}

/// Benzeşim yasası ile tek nokta ölçekleme (F06-4): Q₂ = Q₁·r, H₂ = H₁·r²,
/// P₂ = P₁·r³; r = N₂/N₁ (devir) veya D₂/D₁ (çap). Birimler korunur.
({double q, double h, double p}) affinityScale(double q, double h, double p, double ratio) =>
    (q: q * ratio, h: h * ratio * ratio, p: p * ratio * ratio * ratio);

/// Benzeşim çözümü sonucu ([ratioForDuty]).
class AffinityResult {
  const AffinityResult({
    required this.ratio,
    required this.equivalentQ,
    required this.equivalentH,
    this.speedRpm,
    this.diameterM,
    this.eta,
    this.unstableBranch = false,
  });

  /// r = Q/Q₀ (taban eğriye göre).
  final double ratio;

  /// Taban eğride eşdeğer nokta Q₀ = Q/r [m³/s].
  final double equivalentQ;

  /// Taban eğride eşdeğer basma H₀ = H/r² [m].
  final double equivalentH;

  /// Gerekli devir [rpm] (taban çapta), referans devir yoksa null.
  final double? speedRpm;

  /// Gerekli çark çapı [m] (taban devirde), referans çap yoksa null.
  final double? diameterM;

  /// Eşdeğer noktadaki verim [0–1] (cezasız) veya null.
  final double? eta;

  /// Kök eğrinin yükselen (kararsız) bölgesinde bulundu.
  final bool unstableBranch;

  /// Çark kırpma oranı 1 − r (r < 1 iken) — %10 üstü yaklaşık, %20 üstü geçersiz
  /// sayılır (F06-4 sınırlama notu).
  double get trimFraction => ratio < 1 ? 1 - ratio : 0;
}

/// Taban eğrinin hangi benzeşim oranında (r) görev noktasından (Q, H) geçtiğini
/// bulur (F06-4): r²·H₀(Q/r) = H. Eşdeğer nokta benzeşim parabolü H = (H/Q²)·Q₀²
/// ile taban eğrinin kesişimidir. [extrapolation] taban eğrinin son noktasının
/// ötesine izin (kesir). Q ≤ 0, H ≤ 0 veya kesişim yoksa null.
AffinityResult? ratioForDuty(PumpCurve curve, double q, double h,
    {double extrapolation = 0.1}) {
  if (!(q > 0) || !(h > 0)) return null;
  final c = h / (q * q);
  double f(double x) => curve.head.eval(x) - c * x * x;
  final lim = curve.qMax * (1 + extrapolation);
  final roots = findRoots(f, 0, lim, samples: 600);
  if (roots.isEmpty) return null;
  final x = roots.last; // kararlı dal: en büyük debili kesişim
  if (x <= 0) return null;
  final r = q / x;
  return AffinityResult(
    ratio: r,
    equivalentQ: x,
    equivalentH: curve.head.eval(x),
    speedRpm: curve.speedRpm > 0 ? curve.speedRpm * r : null,
    diameterM: curve.diameterM > 0 ? curve.diameterM * r : null,
    eta: curve.etaAt(x),
    unstableBranch: curve.hasRisingSegment && x < curve.peakHeadQ,
  );
}

/// Moody ölçek düzeltmesi (F06-4 notu, `genel-bilgi`): (1−η₂)/(1−η₁) = (D₁/D₂)^[exp].
/// Geometrik benzer farklı boyutlu pompalar için; [eta1] 0–1.
double moodyEfficiency(double eta1, double d1, double d2, {double exp = 0.25}) =>
    1 - (1 - eta1) * math.pow(d1 / d2, exp);

// ---------------------------------------------------------------------------
// Sistem eğrisi (F06-3)
// ---------------------------------------------------------------------------

/// Sistem direnç eğrisi H = Hs + k·Qⁿ (F06-3) veya örnek noktalar.
class SystemCurve {
  /// Doğrudan katsayılarla: [staticHead] m, [k] m/(m³/s)ⁿ, [exponent] n.
  const SystemCurve({required this.staticHead, required this.k, this.exponent = 2})
      : _pts = null,
        _interp = null;

  SystemCurve._pts(this.staticHead, this.k, this.exponent, this._pts, this._interp);

  /// Statik yük + bir tasarım noktası: k = (H − Hs)/Qⁿ (F06-3).
  /// Q ≤ 0 → k = 0 (yatay eğri).
  factory SystemCurve.fromDesignPoint(
      {required double staticHead, required double q, required double h, double exponent = 2}) {
    final k = q > 0 ? (h - staticHead) / math.pow(q, exponent) : 0.0;
    return SystemCurve(staticHead: staticHead, k: k, exponent: exponent);
  }

  /// Basınç farkı [dpPa] (çıkış − giriş yüzey basıncı) ve kot farkı [dzM]
  /// (çıkış − giriş) ile statik yük Hs = Δz + Δp/(ρg) (F05-1); [q], [hLoss]
  /// tasarım debisindeki toplam kayıp (sürtünme + yerel) [m].
  factory SystemCurve.fromPressure(
      {required double dpPa,
      required double dzM,
      required double rho,
      required double q,
      required double hLoss,
      double exponent = 2}) {
    final hs = dzM + dpPa / (rho * g0);
    return SystemCurve.fromDesignPoint(
        staticHead: hs, q: q, h: hs + hLoss, exponent: exponent);
  }

  /// Örnek noktalardan (ör. sürtünme modülünün `systemCurve(project)` çıktısı,
  /// (Q m³/s, H m)). Aralık içinde şekil koruyan (PCHIP) ara değer; dışında
  /// Hs + k·Qⁿ uydurması (log-log en küçük kareler, n ∈ [1, 3]) sürekli olacak
  /// biçimde kaydırılarak. Q = 0 noktası varsa Hs = H(0). En az 1 nokta.
  factory SystemCurve.fromPoints(List<(double, double)> pts) {
    if (pts.isEmpty) throw ArgumentError('SystemCurve.fromPoints: no points');
    final s = [...pts]..sort((a, b) => a.$1.compareTo(b.$1));
    final hs = s.first.$1 <= 0 ? s.first.$2 : _extrapolateHs(s);
    final lx = <double>[], ly = <double>[];
    for (final p in s) {
      if (p.$1 > 0 && p.$2 - hs > 1e-12) {
        lx.add(math.log(p.$1));
        ly.add(math.log(p.$2 - hs));
      }
    }
    var n = 2.0, k = 0.0;
    if (lx.length >= 2) {
      // log(H − Hs) = log k + n·log Q doğrusal en küçük kareler
      final mx = lx.reduce((a, b) => a + b) / lx.length;
      final my = ly.reduce((a, b) => a + b) / ly.length;
      var sxx = 0.0, sxy = 0.0;
      for (var i = 0; i < lx.length; i++) {
        sxx += (lx[i] - mx) * (lx[i] - mx);
        sxy += (lx[i] - mx) * (ly[i] - my);
      }
      n = sxx > 0 ? (sxy / sxx).clamp(1.0, 3.0) : 2.0;
      k = math.exp(my - n * mx);
    } else if (lx.length == 1) {
      k = math.exp(ly.first) / math.pow(math.exp(lx.first), 2);
    }
    final interp = s.length >= 2
        ? FittedCurve.fit([for (final p in s) p.$1], [for (final p in s) p.$2],
            method: s.length >= 3 ? FitMethod.pchip : FitMethod.linear)
        : null;
    return SystemCurve._pts(hs, k, n, List.unmodifiable(s), interp);
  }

  static double _extrapolateHs(List<(double, double)> s) {
    if (s.length < 2) return 0;
    // ilk iki noktadan H = Hs + kQ² ile Hs tahmini
    final (q1, h1) = s[0];
    final (q2, h2) = s[1];
    final d = q2 * q2 - q1 * q1;
    if (d.abs() < 1e-30) return h1;
    final k = (h2 - h1) / d;
    return h1 - k * q1 * q1;
  }

  /// Statik yük Hs [m] (Q = 0'daki basma; negatif olabilir).
  final double staticHead;

  /// Direnç katsayısı k [m/(m³/s)ⁿ].
  final double k;

  /// Üs n (Darcy türbülanslı ≈ 2).
  final double exponent;

  final List<(double, double)>? _pts;
  final FittedCurve? _interp;

  /// Örnek noktalar (fromPoints ile kurulduysa).
  List<(double, double)>? get points => _pts;

  double _model(double q) => staticHead + k * math.pow(q.abs(), exponent);

  /// H_sistem(Q) [m].
  double headAt(double q) {
    final f = _interp;
    final p = _pts;
    if (p == null) return _model(q);
    if (f == null) return _model(q) - _model(p.first.$1) + p.first.$2;
    if (q < f.xMin) return f.eval(f.xMin) + _model(q) - _model(f.xMin);
    if (q > f.xMax) return f.eval(f.xMax) + _model(q) - _model(f.xMax);
    return f.eval(q);
  }

  /// Örnek noktaların en büyük debisi (yoksa null).
  double? get qMaxSampled => _pts?.last.$1;

  /// JSON (yalnız katsayılı veya noktalı biçim).
  Map<String, dynamic> toJson() => {
        'hs': staticHead,
        'k': k,
        'n': exponent,
        if (_pts != null) 'pts': [for (final p in _pts) [p.$1, p.$2]],
      };

  /// JSON'dan okur.
  static SystemCurve fromJson(Map<String, dynamic> j) {
    final pts = j['pts'];
    if (pts is List && pts.isNotEmpty) {
      return SystemCurve.fromPoints([
        for (final p in pts)
          if (p is List && p.length >= 2) ((_d(p[0]) ?? 0), (_d(p[1]) ?? 0))
      ]);
    }
    return SystemCurve(
        staticHead: _d(j['hs']) ?? 0, k: _d(j['k']) ?? 0, exponent: _d(j['n']) ?? 2);
  }
}

// ---------------------------------------------------------------------------
// Çalışma noktası (F06-1, F06-3, F06-8)
// ---------------------------------------------------------------------------

/// Çalışma noktası uyarıları (çağıran TR/EN metne çevirir).
enum DutyWarning {
  /// Pompa ile sistem eğrisi kesişmiyor.
  noIntersection,

  /// Kapama basıncı statik yükün altında (pompa akış veremez).
  shutoffBelowStatic,

  /// Birden fazla kesişim (düşen eğri) — en büyük debili seçildi.
  multipleIntersections,

  /// Çalışma noktası eğrinin yükselen (kararsız) bölgesinde.
  unstableRegion,

  /// Asgari debi çizgisinin solunda.
  belowMinFlow,

  /// Tercih edilen bölgenin solunda (BEP'in çok altında).
  leftOfPor,

  /// Tercih edilen bölgenin sağında.
  rightOfPor,

  /// Eğri sonunun ötesinde (run-out) — uç dışı değer.
  runOut,

  /// Sabit basma statik yükün altında: debi yok.
  headBelowStatic,

  /// Gereken basma negatif (sistem pompasız akar).
  negativeHead,

  /// Pompa verimi/gücü bilinmiyor; güç hesaplanmadı.
  noEfficiency,
}

/// Tercih edilen çalışma bölgesine (POR) göre konum.
enum PorPosition { left, inside, right }

/// Çalışma noktası seçenekleri.
class DutyOptions {
  const DutyOptions({
    this.rho = rhoWater20,
    this.porLow = 0.7,
    this.porHigh = 1.2,
    this.minFlowFraction = 0.2,
    this.motorEff,
    this.fixedEta,
  });

  /// Akışkan yoğunluğu [kg/m³].
  final double rho;

  /// Tercih edilen bölge alt sınırı, BEP debisinin kesri (F06-8; görülen
  /// örnekler %70–130, %75–125; varsayılan %70–120 — kullanıcı ayarlı).
  final double porLow;

  /// Tercih edilen bölge üst sınırı (kesir).
  final double porHigh;

  /// Asgari debi çizgisi = eğrideki azami debinin kesri (F06-8; görülen ör. %20).
  /// 0 = kapalı.
  final double minFlowFraction;

  /// Motor verimi (0–1) — verilirse motor (elektrik) giriş gücü hesaplanır.
  final double? motorEff;

  /// Sabit debi/basma modelinde kullanıcı verimi (0–1) — verilirse güç hesaplanır.
  final double? fixedEta;
}

/// Çalışma noktası sonucu.
class DutyPoint {
  const DutyPoint({
    required this.q,
    required this.h,
    required this.ok,
    this.eta,
    this.npshr,
    this.hydraulicPowerW = 0,
    this.shaftPowerW,
    this.motorPowerW,
    this.bepQ,
    this.por,
    this.porRange,
    this.minFlow,
    this.extrapolated = false,
    this.intersections = const [],
    this.warnings = const [],
  });

  /// Geçersiz (çözüm yok) sonuç.
  const DutyPoint.none(this.warnings, {this.intersections = const []})
      : q = 0,
        h = 0,
        ok = false,
        eta = null,
        npshr = null,
        hydraulicPowerW = 0,
        shaftPowerW = null,
        motorPowerW = null,
        bepQ = null,
        por = null,
        porRange = null,
        minFlow = null,
        extrapolated = false;

  /// Debi [m³/s].
  final double q;

  /// Basma [m].
  final double h;

  /// Çözüm bulundu mu.
  final bool ok;

  /// Verim [0–1] veya null.
  final double? eta;

  /// NPSHr [m] veya null.
  final double? npshr;

  /// Hidrolik güç [W] (F06-6).
  final double hydraulicPowerW;

  /// Mil gücü [W] veya null (F06-6).
  final double? shaftPowerW;

  /// Motor giriş gücü [W] veya null.
  final double? motorPowerW;

  /// BEP debisi [m³/s] veya null.
  final double? bepQ;

  /// POR'a göre konum (BEP yoksa null).
  final PorPosition? por;

  /// POR aralığı [m³/s] (BEP yoksa null).
  final (double, double)? porRange;

  /// Asgari debi [m³/s] veya null.
  final double? minFlow;

  /// Değerler uç dışı (eğri sonunun ötesi).
  final bool extrapolated;

  /// Bulunan tüm kesişim debileri [m³/s].
  final List<double> intersections;

  /// Uyarılar.
  final List<DutyWarning> warnings;

  /// Q / Q_BEP (BEP yoksa null).
  double? get bepRatio => bepQ != null && bepQ! > 0 ? q / bepQ! : null;

  /// Pompa verimsizliğinden kaybolan güç P_mil − P_hid [W] (F06-6) veya null.
  double? get lossPowerW => shaftPowerW == null ? null : shaftPowerW! - hydraulicPowerW;
}

/// Eğrili pompa(lar) ile sistemin çalışma noktası (F06-3): H_p(Q) = H_s(Q)
/// kesişimi [0, qLimit] aralığında sağlam köşeleme ile. Birden fazla kesişimde
/// en büyük debili (kararlı) seçilir. [pump] bir [PumpState] ise verim, güç,
/// NPSHr, BEP, POR ve asgari debi kontrolleri de yapılır.
DutyPoint solveDuty(HeadSource pump, SystemCurve system,
    {DutyOptions options = const DutyOptions()}) {
  double f(double q) => pump.headAt(q) - system.headAt(q);
  final lim = pump.qLimit;
  final roots = findRoots(f, 0, lim, samples: 400);
  final w = <DutyWarning>[];
  if (roots.isEmpty) {
    if (f(0) < 0) {
      w.add(DutyWarning.shutoffBelowStatic);
    } else {
      w.add(DutyWarning.runOut);
    }
    w.insert(0, DutyWarning.noIntersection);
    return DutyPoint.none(w);
  }
  final q = roots.last;
  if (roots.length > 1) w.add(DutyWarning.multipleIntersections);
  return _describe(pump, q, pump.headAt(q), options, w, roots);
}

/// Sabit debili pompa (F06-1): Q verilir, gereken basma H = H_s(Q). Verim
/// bilinmediğinden güç yalnız [DutyOptions.fixedEta] verilirse hesaplanır.
DutyPoint solveFixedFlow(double q, SystemCurve system,
    {DutyOptions options = const DutyOptions()}) {
  final h = system.headAt(q);
  final w = <DutyWarning>[];
  if (h < 0) w.add(DutyWarning.negativeHead);
  return _fixed(q, h, options, w);
}

/// Sabit basma artışlı pompa (F06-1): H verilir, debi H_s(Q) = H çözülür.
/// H < Hs → debi yok uyarısı.
DutyPoint solveFixedHead(double h, SystemCurve system,
    {DutyOptions options = const DutyOptions(), double qSearchMax = 100}) {
  if (h < system.headAt(0)) {
    return const DutyPoint.none([DutyWarning.headBelowStatic]);
  }
  double f(double q) => system.headAt(q) - h;
  // üst sınırı genişleterek köşele
  var hi = 1e-3;
  while (f(hi) < 0 && hi < qSearchMax) {
    hi *= 2;
  }
  final roots = findRoots(f, 0, hi, samples: 200);
  if (roots.isEmpty) return const DutyPoint.none([DutyWarning.noIntersection]);
  return _fixed(roots.last, h, options, <DutyWarning>[]);
}

DutyPoint _fixed(double q, double h, DutyOptions o, List<DutyWarning> w) {
  final ph = hydraulicPower(q, h, o.rho);
  final e = o.fixedEta;
  final ps = e != null && e > 0 ? ph / e : null;
  if (ps == null) w.add(DutyWarning.noEfficiency);
  return DutyPoint(
    q: q,
    h: h,
    ok: true,
    eta: e,
    hydraulicPowerW: ph,
    shaftPowerW: ps,
    motorPowerW: ps != null && o.motorEff != null && o.motorEff! > 0 ? ps / o.motorEff! : null,
    intersections: [q],
    warnings: w,
  );
}

/// Verilen bir debide pompanın görev noktası değerleri (AG-094 "görev noktası
/// hesabı"): H, η, NPSHr, güçler ve konum uyarıları. Sistemden bağımsız.
DutyPoint dutyAtFlow(PumpState pump, double q, {DutyOptions options = const DutyOptions()}) =>
    _describe(pump, q, pump.headAt(q), options, <DutyWarning>[], [q]);

/// Verilen bir basmada pompanın debisi (kararlı dal) ve görev noktası değerleri
/// (AG-094). Basma kapama/en büyük basmanın üstündeyse sonuç geçersiz.
DutyPoint dutyAtHead(PumpState pump, double h, {DutyOptions options = const DutyOptions()}) {
  final q = flowAtHead(pump, h);
  if (q == null) return const DutyPoint.none([DutyWarning.noIntersection]);
  return _describe(pump, q, h, options, <DutyWarning>[], [q]);
}

/// Bir pompanın [h] basmasındaki debisi [m³/s] — kararlı dal (en büyük basmanın
/// sağı). h en büyük basmanın üstündeyse null; eğri sınırının altındaysa null.
double? flowAtHead(HeadSource pump, double h) {
  final q0 = pump is PumpState ? pump.peakHeadQ : 0.0;
  final hPeak = pump.headAt(q0);
  if (h > hPeak + 1e-12) return null;
  if (h >= hPeak) return q0;
  final lim = pump.qLimit;
  if (pump.headAt(lim) > h) return null;
  final r = findRoots((q) => pump.headAt(q) - h, q0, lim, samples: 120);
  return r.isEmpty ? null : r.last;
}

DutyPoint _describe(HeadSource pump, double q, double h, DutyOptions o,
    List<DutyWarning> w, List<double> roots) {
  double? eta, npshr, ps, bepQ, minFlow;
  PorPosition? por;
  (double, double)? porRange;
  var extrap = q > pump.qEnd * (1 + 1e-9);
  if (pump is PumpState) {
    eta = pump.etaAt(q);
    npshr = pump.npshrAt(q);
    ps = pump.shaftPowerAt(q, o.rho);
    bepQ = pump.bepQ;
    if (bepQ != null && bepQ > 0) {
      porRange = (bepQ * o.porLow, bepQ * o.porHigh);
      por = q < porRange.$1
          ? PorPosition.left
          : q > porRange.$2
              ? PorPosition.right
              : PorPosition.inside;
      if (por == PorPosition.left) w.add(DutyWarning.leftOfPor);
      if (por == PorPosition.right) w.add(DutyWarning.rightOfPor);
    }
    if (o.minFlowFraction > 0) {
      minFlow = pump.qEnd * o.minFlowFraction;
      if (q < minFlow) w.add(DutyWarning.belowMinFlow);
    }
    if (pump.curve.hasRisingSegment && q < pump.peakHeadQ) {
      w.add(DutyWarning.unstableRegion);
    }
  } else if (pump is CombinedCurve) {
    extrap = pump.isExtrapolated(q);
  }
  if (extrap) w.add(DutyWarning.runOut);
  if (pump is PumpState && ps == null) w.add(DutyWarning.noEfficiency);
  final ph = hydraulicPower(q, h, o.rho);
  return DutyPoint(
    q: q,
    h: h,
    ok: true,
    eta: eta,
    npshr: npshr,
    hydraulicPowerW: ph,
    shaftPowerW: ps,
    motorPowerW: ps != null && o.motorEff != null && o.motorEff! > 0 ? ps / o.motorEff! : null,
    bepQ: bepQ,
    por: por,
    porRange: porRange,
    minFlow: minFlow,
    extrapolated: extrap,
    intersections: List.unmodifiable(roots),
    warnings: List.unmodifiable(w),
  );
}

/// Bir basma kaynağını grafik için örnekler: [n]+1 nokta (Q, H), 0..[qTo]
/// (varsayılan qLimit).
List<(double, double)> sampleHead(HeadSource s, {int n = 80, double? qTo}) {
  final end = qTo ?? s.qLimit;
  return [for (var i = 0; i <= n; i++) (end * i / n, s.headAt(end * i / n))];
}

// ---------------------------------------------------------------------------
// Seri / paralel (F06-5)
// ---------------------------------------------------------------------------

/// Bir pompanın birleşik çalışmadaki payı.
class PumpShare {
  const PumpShare(this.index, this.q, this.h, this.eta, this.shaftPowerW, this.npshr,
      {this.idle = false, this.extrapolated = false});

  /// Pompa sırası.
  final int index;

  /// Pompa debisi [m³/s].
  final double q;

  /// Pompa basması [m].
  final double h;

  /// Verim [0–1] veya null.
  final double? eta;

  /// Mil gücü [W] veya null.
  final double? shaftPowerW;

  /// NPSHr [m] veya null.
  final double? npshr;

  /// Paralelde basma pompanın kapama basıncının üstünde: çekvalf kapalı, debi yok.
  final bool idle;

  /// Pompanın kendi eğri sonunun ötesinde.
  final bool extrapolated;
}

/// Seri veya paralel pompaların birleşik eğrisi (F06-5; öneri #34, AG-186):
/// paralel Q_top(H) = Σ Qᵢ(H) (her pompa kararlı dalında; H > kapama ise Qᵢ = 0,
/// çekvalf varsayımı), seri H_top(Q) = Σ Hᵢ(Q). Özdeş veya farklı pompalar.
class CombinedCurve implements HeadSource {
  /// Paralel bağlı pompalar.
  CombinedCurve.parallel(List<PumpState> pumps)
      : pumps = List.unmodifiable(pumps),
        parallel = true {
    if (pumps.isEmpty) throw ArgumentError('CombinedCurve: no pumps');
    _init();
  }

  /// Seri bağlı pompalar.
  CombinedCurve.series(List<PumpState> pumps)
      : pumps = List.unmodifiable(pumps),
        parallel = false {
    if (pumps.isEmpty) throw ArgumentError('CombinedCurve: no pumps');
    _init();
  }

  /// Pompalar.
  final List<PumpState> pumps;

  /// true = paralel, false = seri.
  final bool parallel;

  late final double _hTop; // paralel: en büyük tepe basma
  late final double _qLimit, _qEnd;

  void _init() {
    if (parallel) {
      _hTop = pumps.map((p) => p.headAt(p.peakHeadQ)).reduce(math.max);
      final hFloor = pumps.map((p) => p.headAt(p.qLimit)).reduce(math.max);
      final hFloorEnd = pumps.map((p) => p.headAt(p.qEnd)).reduce(math.max);
      _qLimit = _sumQ(hFloor);
      _qEnd = _sumQ(hFloorEnd);
    } else {
      _hTop = 0;
      _qLimit = pumps.map((p) => p.qLimit).reduce(math.min);
      _qEnd = pumps.map((p) => p.qEnd).reduce(math.min);
    }
  }

  /// Paralelde tek pompa debisi Qᵢ(H) (kararlı dal; H tepe basmanın üstünde → 0).
  double _qi(PumpState p, double h) {
    final q0 = p.peakHeadQ;
    final hp = p.headAt(q0);
    if (h >= hp) return h > hp + 1e-12 ? 0 : q0;
    final lim = p.qLimit;
    if (p.headAt(lim) >= h) return lim;
    var a = q0, b = lim;
    for (var i = 0; i < 100; i++) {
      final m = (a + b) / 2;
      if (p.headAt(m) > h) {
        a = m;
      } else {
        b = m;
      }
      if (b - a <= 1e-15 * (1 + b)) break;
    }
    return (a + b) / 2;
  }

  double _sumQ(double h) => pumps.fold(0.0, (s, p) => s + _qi(p, h));

  @override
  double get qEnd => _qEnd;

  @override
  double get qLimit => _qLimit;

  /// [q] herhangi bir pompanın veri aralığı dışına düşüyor mu.
  bool isExtrapolated(double q) {
    if (!parallel) return q > _qEnd * (1 + 1e-9);
    final h = headAt(q);
    return pumps.any((p) => _qi(p, h) > p.qEnd * (1 + 1e-9));
  }

  /// Birleşik H(Q) [m] (F06-5).
  @override
  double headAt(double q) {
    if (!parallel) return pumps.fold(0.0, (s, p) => s + p.headAt(q));
    if (q <= _sumQ(_hTop)) return _hTop;
    // Σ Qᵢ(H) = q, H içinde azalan → ikiye bölme
    var lo = pumps.map((p) => p.headAt(p.qLimit)).reduce(math.max);
    var hi = _hTop;
    if (_sumQ(lo) < q) {
      // aralık dışı: son iki noktadan doğrusal devam
      final q1 = _sumQ(lo);
      final h2 = lo + (hi - lo) * 0.01;
      final q2 = _sumQ(h2);
      final s = (q2 - q1).abs() > 0 ? (h2 - lo) / (q2 - q1) : 0.0;
      return lo + s * (q - q1);
    }
    for (var i = 0; i < 100; i++) {
      final m = (lo + hi) / 2;
      if (_sumQ(m) > q) {
        lo = m;
      } else {
        hi = m;
      }
      if (hi - lo <= 1e-13 * (1 + hi.abs())) break;
    }
    return (lo + hi) / 2;
  }

  /// Çalışma noktasında (q, h) her pompanın payı: paralelde ortak basma, seride
  /// ortak debi.
  List<PumpShare> sharesAt(double q, double h, {double rho = rhoWater20}) => [
        for (var i = 0; i < pumps.length; i++)
          () {
            final p = pumps[i];
            final qi = parallel ? _qi(p, h) : q;
            final hi = parallel ? h : p.headAt(q);
            final idle = parallel && qi <= 0;
            return PumpShare(
              i,
              qi,
              hi,
              idle ? null : p.etaAt(qi),
              idle ? null : p.shaftPowerAt(qi, rho),
              idle ? null : p.npshrAt(qi),
              idle: idle,
              extrapolated: qi > p.qEnd * (1 + 1e-9),
            );
          }()
      ];
}

/// Birleşik çalışma noktası + paylar.
class CombinedDuty {
  const CombinedDuty(this.duty, this.shares);

  /// Birleşik çalışma noktası (verim = toplam hidrolik / toplam mil gücü).
  final DutyPoint duty;

  /// Pompa payları.
  final List<PumpShare> shares;

  /// Toplam mil gücü [W] (bir pompanın gücü bilinmiyorsa null).
  double? get totalShaftPowerW {
    var s = 0.0;
    for (final p in shares) {
      if (p.idle) continue;
      if (p.shaftPowerW == null) return null;
      s += p.shaftPowerW!;
    }
    return s;
  }
}

/// Seri/paralel pompaların sistemle çalışma noktası ve her pompanın payı (F06-5).
CombinedDuty solveCombined(CombinedCurve c, SystemCurve system,
    {DutyOptions options = const DutyOptions()}) {
  final d = solveDuty(c, system, options: options);
  if (!d.ok) return CombinedDuty(d, const []);
  final shares = c.sharesAt(d.q, d.h, rho: options.rho);
  final w = [...d.warnings];
  double? total = 0;
  for (final s in shares) {
    if (s.idle) continue;
    if (s.shaftPowerW == null) {
      total = null;
      break;
    }
    total = total! + s.shaftPowerW!;
  }
  final ph = d.hydraulicPowerW;
  final eta = total != null && total > 0 ? ph / total : null;
  if (total == null) w.add(DutyWarning.noEfficiency);
  return CombinedDuty(
    DutyPoint(
      q: d.q,
      h: d.h,
      ok: true,
      eta: eta,
      hydraulicPowerW: ph,
      shaftPowerW: total,
      motorPowerW: total != null && options.motorEff != null && options.motorEff! > 0
          ? total / options.motorEff!
          : null,
      extrapolated: d.extrapolated,
      intersections: d.intersections,
      warnings: w,
    ),
    shares,
  );
}

// ---------------------------------------------------------------------------
// NPSH (F06-7, F09-6)
// ---------------------------------------------------------------------------

/// Standart atmosfer basıncı [Pa] rakıma göre (ISA troposfer, `genel-bilgi`):
/// p = 101325·(1 − 2.25577·10⁻⁵·z)^5.25588, [altitudeM] m (0–11 000 m).
double atmosphericPressureAtAltitude(double altitudeM) =>
    101325 * math.pow(1 - 2.25577e-5 * altitudeM.clamp(-500.0, 11000.0), 5.25588).toDouble();

/// Suyun buhar basıncı [Pa] sıcaklığa göre (F09-6 Antoine). 1–100 °C:
/// log₁₀P[mmHg] = 8.07131 − 1730.63/(233.426 + t); 100–374 °C için ikinci küme
/// 8.14019 − 1810.94/(244.485 + t) (`genel-bilgi`). [tC] °C.
double waterVapourPressure(double tC) {
  final t = tC.clamp(0.0, 374.0);
  final mmHg = t <= 100
      ? math.pow(10, 8.07131 - 1730.63 / (233.426 + t))
      : math.pow(10, 8.14019 - 1810.94 / (244.485 + t));
  return mmHg * 101325 / 760;
}

/// Suyun yoğunluğu [kg/m³] (F09-4 Kell 1975, 0–150 °C). [tC] °C.
double waterDensity(double tC) {
  final t = tC;
  return (999.83952 +
          16.945176 * t -
          7.9870401e-3 * t * t -
          46.170461e-6 * t * t * t +
          105.56302e-9 * t * t * t * t -
          280.54253e-12 * t * t * t * t * t) /
      (1 + 16.879850e-3 * t);
}

/// NPSH durum sınıfı.
enum NpshStatus {
  /// NPSHr bilinmiyor.
  unknown,

  /// NPSHa ≥ NPSHr·(1 + pay).
  ok,

  /// NPSHr ≤ NPSHa < NPSHr·(1 + pay): önerilen pay sağlanmıyor.
  lowMargin,

  /// NPSHa < NPSHr: kavitasyon.
  cavitation,
}

/// NPSHa hesabı sonucu (F06-7) ve bileşenleri [m].
class NpshResult {
  const NpshResult({
    required this.npsha,
    required this.pressureHead,
    required this.staticHead,
    required this.lossHead,
    required this.vapourHead,
    required this.velocityHead,
    this.npshr,
    this.marginFraction = 0.2,
  });

  /// NPSHa [m].
  final double npsha;

  /// p_yüzey,a/(ρg) [m].
  final double pressureHead;

  /// ±z_statik [m] (yüzey pompa ekseninin üstündeyse +).
  final double staticHead;

  /// h_f,emme [m] (pozitif sayı; çıkarılır).
  final double lossHead;

  /// p_v/(ρg) [m].
  final double vapourHead;

  /// v²/2g [m] (dahil edilmediyse 0).
  final double velocityHead;

  /// NPSHr [m] veya null.
  final double? npshr;

  /// Önerilen pay (kesir; görülen varsayılan %20).
  final double marginFraction;

  /// NPSHa − NPSHr [m] veya null.
  double? get margin => npshr == null ? null : npsha - npshr!;

  /// NPSHa / NPSHr veya null.
  double? get ratio => npshr == null || npshr! <= 0 ? null : npsha / npshr!;

  /// Durum.
  NpshStatus get status {
    final r = npshr;
    if (r == null) return NpshStatus.unknown;
    if (npsha < r) return NpshStatus.cavitation;
    if (npsha < r * (1 + marginFraction)) return NpshStatus.lowMargin;
    return NpshStatus.ok;
  }
}

/// Mevcut NPSH (F06-7):
/// NPSHa = (p_yüzey,a − p_v)/(ρg) ± z_statik − h_f,emme (+ v²/2g).
/// [surfacePressureAbsPa] sıvı yüzeyindeki MUTLAK basınç [Pa] (açık tank:
/// [atmosphericPressureAtAltitude]; kapalı kap: gösterge + atmosfer);
/// [staticHeadM] yüzeyin pompa ekseni üstündeki yüksekliği [m] (altındaysa −);
/// [suctionLossM] emme hattı toplam kaybı [m]; [vapourPressurePa] [Pa];
/// [rho] [kg/m³]. Hız yükü kuralı: kaynak ürün tanımı hız yükünü içermez
/// (varsayılan, tutucu); pompa standartları giriş flanşında [inletVelocity]
/// ile v²/2g ekler ([includeVelocityHead] = true).
NpshResult npshAvailable({
  required double surfacePressureAbsPa,
  required double staticHeadM,
  required double suctionLossM,
  required double vapourPressurePa,
  required double rho,
  double inletVelocity = 0,
  bool includeVelocityHead = false,
  double? npshr,
  double marginFraction = 0.2,
}) {
  final pg = rho * g0;
  final ph = surfacePressureAbsPa / pg;
  final pv = vapourPressurePa / pg;
  final vh = includeVelocityHead ? inletVelocity * inletVelocity / (2 * g0) : 0.0;
  return NpshResult(
    npsha: ph - pv + staticHeadM - suctionLossM + vh,
    pressureHead: ph,
    staticHead: staticHeadM,
    lossHead: suctionLossM,
    vapourHead: pv,
    velocityHead: vh,
    npshr: npshr,
    marginFraction: marginFraction,
  );
}

// ---------------------------------------------------------------------------
// Enerji (video-21 fikri)
// ---------------------------------------------------------------------------

/// Yıllık enerji ve maliyet sonucu.
class EnergyResult {
  const EnergyResult({
    required this.inputPowerW,
    required this.annualKWh,
    required this.annualCost,
    required this.specificKWhPerM3,
    required this.annualVolumeM3,
    required this.hoursPerYear,
  });

  /// Şebekeden çekilen güç [W] (mil gücü / (motor·sürücü verimi)).
  final double inputPowerW;

  /// Yıllık enerji [kWh].
  final double annualKWh;

  /// Yıllık maliyet [para birimi] (tarife × kWh).
  final double annualCost;

  /// Özgül enerji [kWh/m³] = P_giriş[kW] / Q[m³/h].
  final double specificKWhPerM3;

  /// Yıllık basılan hacim [m³].
  final double annualVolumeM3;

  /// Yıllık çalışma saati [h].
  final double hoursPerYear;
}

/// Yıllık enerji/maliyet: E = P_mil/(η_motor·η_sürücü)·t, maliyet = E·tarife,
/// özgül enerji = P_giriş[kW]/Q[m³/h]. [shaftPowerW] W, [q] m³/s, [hoursPerYear] h,
/// [tariffPerKWh] para birimi/kWh, verimler 0–1.
EnergyResult annualEnergy({
  required double shaftPowerW,
  required double q,
  required double hoursPerYear,
  double tariffPerKWh = 0,
  double motorEff = 1,
  double driveEff = 1,
}) {
  final eff = (motorEff > 0 ? motorEff : 1) * (driveEff > 0 ? driveEff : 1);
  final pin = shaftPowerW / eff;
  final kwh = pin / 1000 * hoursPerYear;
  final qh = q * 3600;
  return EnergyResult(
    inputPowerW: pin,
    annualKWh: kwh,
    annualCost: kwh * tariffPerKWh,
    specificKWhPerM3: qh > 0 ? pin / 1000 / qh : double.nan,
    annualVolumeM3: qh * hoursPerYear,
    hoursPerYear: hoursPerYear,
  );
}

/// Yük profili adımı: debi [m³/s] ve yıllık saat [h].
class LoadStep {
  const LoadStep(this.q, this.hours);

  /// Debi [m³/s].
  final double q;

  /// Yıllık saat [h].
  final double hours;
}

/// Bir yük adımının kısma ve hız kontrolü sonuçları.
class ControlStep {
  const ControlStep({
    required this.step,
    this.throttleHead,
    this.throttleEta,
    this.throttleInputW,
    this.vfdSpeedRatio,
    this.vfdHead,
    this.vfdEta,
    this.vfdInputW,
  });

  /// Adım.
  final LoadStep step;

  /// Kısmada pompa basması [m] (fazlası vanada kısılır).
  final double? throttleHead;

  /// Kısmada verim.
  final double? throttleEta;

  /// Kısmada giriş gücü [W] (null = olanaksız: pompa bu debiyi veremiyor).
  final double? throttleInputW;

  /// Hız kontrolünde devir oranı n/n_nominal.
  final double? vfdSpeedRatio;

  /// Hız kontrolünde basma = sistem basması [m].
  final double? vfdHead;

  /// Hız kontrolünde verim.
  final double? vfdEta;

  /// Hız kontrolünde giriş gücü [W] (null = olanaksız).
  final double? vfdInputW;
}

/// Kısma ile hız kontrolü (VFD) karşılaştırması.
class ControlComparison {
  const ControlComparison(this.steps, this.tariffPerKWh);

  /// Adımlar.
  final List<ControlStep> steps;

  /// Tarife.
  final double tariffPerKWh;

  double _sum(double? Function(ControlStep s) p) {
    var e = 0.0;
    for (final s in steps) {
      final w = p(s);
      if (w == null) return double.nan;
      e += w / 1000 * s.step.hours;
    }
    return e;
  }

  /// Kısmada yıllık enerji [kWh] (bir adım olanaksızsa NaN).
  double get throttleKWh => _sum((s) => s.throttleInputW);

  /// Hız kontrolünde yıllık enerji [kWh] (bir adım olanaksızsa NaN).
  double get vfdKWh => _sum((s) => s.vfdInputW);

  /// Yıllık tasarruf [kWh].
  double get savingKWh => throttleKWh - vfdKWh;

  /// Yıllık tasarruf [para birimi].
  double get savingCost => savingKWh * tariffPerKWh;
}

/// Kısma vanası ile debi azaltma ve hız kontrolü (VFD) karşılaştırması (video-21
/// enerji tasarrufu fikri; benzeşim F06-4, güç F06-6). Kısma: pompa nominal
/// devirde, Q'da H_p(Q) basar; P = ρgQH_p/η(Q). VFD: devir, pompa eğrisi
/// (Q, H_s(Q)) noktasından geçecek kadar düşürülür ([ratioForDuty]); verimde
/// [PumpState.etaDropPer50] cezası uygulanır; sürücü verimi [vfdEff].
ControlComparison compareThrottleVsVfd({
  required PumpState pump,
  required SystemCurve system,
  required List<LoadStep> profile,
  double rho = rhoWater20,
  double motorEff = 1,
  double vfdEff = 0.97,
  double tariffPerKWh = 0,
}) {
  final steps = <ControlStep>[];
  final me = motorEff > 0 ? motorEff : 1.0;
  for (final st in profile) {
    final q = st.q;
    // kısma
    double? th, te, tw;
    if (q >= 0 && q <= pump.qLimit) {
      th = pump.headAt(q);
      if (th >= system.headAt(q)) {
        te = pump.etaAt(q);
        final ps = pump.shaftPowerAt(q, rho);
        tw = ps == null ? null : ps / me;
      } else {
        th = null;
      }
    }
    // hız kontrolü (taban eğriye göre oran; çap sabit)
    double? vr, vh, ve, vw;
    final hs = system.headAt(q);
    if (q > 0 && hs > 0) {
      final ar = ratioForDuty(pump.curve, q, hs, extrapolation: pump.extrapolation);
      if (ar != null) {
        final sr = ar.ratio / pump.diameterRatio;
        final atSpeed = pump.copyWith(speedRatio: sr);
        ve = atSpeed.etaAt(q);
        vr = sr / pump.speedRatio;
        vh = hs;
        if (ve != null && ve > 0) {
          vw = shaftPower(q, hs, rho, ve) / me / (vfdEff > 0 ? vfdEff : 1);
        }
      }
    } else if (q == 0 || hs <= 0) {
      vr = 0;
      vh = hs;
      vw = 0;
    }
    steps.add(ControlStep(
      step: st,
      throttleHead: th,
      throttleEta: te,
      throttleInputW: tw,
      vfdSpeedRatio: vr,
      vfdHead: vh,
      vfdEta: ve,
      vfdInputW: vw,
    ));
  }
  return ControlComparison(List.unmodifiable(steps), tariffPerKWh);
}

// ---------------------------------------------------------------------------
// Kütüphane araması (AG-104…AG-108, AG-227)
// ---------------------------------------------------------------------------

/// Kütüphanedeki bir pompa (sabit eğri + izinli devir/çap aralığı).
class LibraryPump {
  const LibraryPump({
    required this.id,
    required this.nameTr,
    required this.nameEn,
    required this.curve,
    this.series = '',
    this.hz,
    this.minSpeedRpm,
    this.maxSpeedRpm,
    this.minDiameterM,
    this.maxDiameterM,
    this.source = '',
    this.user = false,
    this.family = const [],
  });

  /// Kimlik.
  final String id;

  /// Türkçe ad.
  final String nameTr;

  /// İngilizce ad.
  final String nameEn;

  /// Eğri (referans devir/çapta).
  final PumpCurve curve;

  /// Aynı devirde başka çark çaplarında ölçülmüş eğriler ([curve] hariç).
  final List<PumpCurve> family;

  /// Seri/katalog grubu (marka içermez).
  final String series;

  /// Şebeke frekansı [Hz] veya null.
  final double? hz;

  /// İzinli devir aralığı [rpm] (null = sınırsız/arama ölçütüne bırak).
  final double? minSpeedRpm, maxSpeedRpm;

  /// İzinli çark çapı aralığı [m] (null → en büyük = referans çap).
  final double? minDiameterM, maxDiameterM;

  /// Veri kökeni notu.
  final String source;

  /// Kullanıcı ("pompalarım") kaydı mı.
  final bool user;

  /// JSON (kullanıcı pompaları proje yükünde saklanır).
  Map<String, dynamic> toJson() => {
        'id': id,
        'tr': nameTr,
        'en': nameEn,
        'c': curve.toJson(),
        if (series.isNotEmpty) 's': series,
        if (hz != null) 'hz': hz,
        if (minSpeedRpm != null) 'n0': minSpeedRpm,
        if (maxSpeedRpm != null) 'n1': maxSpeedRpm,
        if (minDiameterM != null) 'd0': minDiameterM,
        if (maxDiameterM != null) 'd1': maxDiameterM,
        if (source.isNotEmpty) 'src': source,
        if (user) 'u': true,
        if (family.isNotEmpty) 'f': [for (final c in family) c.toJson()],
      };

  /// JSON'dan okur (bozuk eğri → null).
  static LibraryPump? fromJson(Map<String, dynamic> j) {
    try {
      final c = j['c'];
      if (c is! Map) return null;
      return LibraryPump(
        id: '${j['id'] ?? ''}',
        nameTr: '${j['tr'] ?? ''}',
        nameEn: '${j['en'] ?? j['tr'] ?? ''}',
        curve: PumpCurve.fromJson(c.cast<String, dynamic>()),
        series: '${j['s'] ?? ''}',
        hz: _d(j['hz']),
        minSpeedRpm: _d(j['n0']),
        maxSpeedRpm: _d(j['n1']),
        minDiameterM: _d(j['d0']),
        maxDiameterM: _d(j['d1']),
        source: '${j['src'] ?? ''}',
        user: j['u'] == true,
        family: [
          for (final m in (j['f'] is List ? j['f'] as List : const []))
            if (m is Map && PumpCurve.usable(m['pts'])) PumpCurve.fromJson(m.cast<String, dynamic>())
        ],
      );
    } on ArgumentError {
      return null;
    }
  }
}

/// Arama sonucunda pompanın nasıl kullanılacağı.
enum SearchMode {
  /// Olduğu gibi (referans devir ve çap).
  asIs,

  /// Devir ayarı (VFD veya farklı motor devri), referans çap.
  speed,

  /// Çark kırpma, referans devir.
  trim,
}

/// Sıralama ölçütü.
enum SearchRank {
  /// Görev noktasında en yüksek verim (ürünün "en iyi verim" tercihi).
  efficiency,

  /// BEP'e en yakın (|Q/Q_BEP − 1| en küçük).
  bep,

  /// En küçük mil gücü.
  power,
}

/// Arama ölçütleri (AG-104).
class PumpSearch {
  const PumpSearch({
    required this.q,
    required this.h,
    this.tolerance = 0.05,
    this.allowAsIs = true,
    this.allowSpeed = true,
    this.allowTrim = true,
    this.speedMin = 0,
    this.speedMax = 3600,
    this.trimMinRatio = 0.8,
    this.maxSpeedRatio = 1.1,
    this.minFlowFraction = 0.2,
    this.rank = SearchRank.efficiency,
  });

  /// Pompanın kendi devir üst sınırı yoksa izin verilen en büyük n/n₀ (aşırı
  /// devir; varsayılan %10 — sabit devirli motorlu örnek eğrilerin gerçek dışı
  /// hızlarda önerilmesini engeller).
  final double maxSpeedRatio;

  /// Görev debisi [m³/s].
  final double q;

  /// Görev basması [m].
  final double h;

  /// Olduğu gibi kullanımda kabul edilen basma sapması (kesir, görülen ön değer %5).
  final double tolerance;

  /// Olduğu gibi kullanım adayları.
  final bool allowAsIs;

  /// Devir ayarlı adaylar.
  final bool allowSpeed;

  /// Çark kırpmalı adaylar.
  final bool allowTrim;

  /// Devir aralığı [rpm] (görülen ön değer 0–3600).
  final double speedMin, speedMax;

  /// En küçük çap oranı D/D₀ (pompanın kendi sınırı yoksa; F06-4: %20'ye kadar).
  final double trimMinRatio;

  /// Asgari debi kesri — görev debisi (eşdeğer) bunun altındaysa elenir (F06-8).
  final double minFlowFraction;

  /// Sıralama.
  final SearchRank rank;
}

/// Bir arama sonucu.
class SearchHit {
  const SearchHit({
    required this.pump,
    required this.mode,
    required this.state,
    required this.headAtQ,
    required this.deviation,
    this.eta,
    this.bepRatio,
    this.shaftPowerW,
  });

  /// Pompa.
  final LibraryPump pump;

  /// Kullanım biçimi.
  final SearchMode mode;

  /// Önerilen devir/çapta pompa durumu.
  final PumpState state;

  /// Görev debisinde pompa basması [m].
  final double headAtQ;

  /// (H_pompa − H_görev)/H_görev.
  final double deviation;

  /// Görev debisinde verim [0–1] veya null.
  final double? eta;

  /// Q/Q_BEP veya null.
  final double? bepRatio;

  /// Mil gücü [W] veya null.
  final double? shaftPowerW;

  /// Önerilen devir [rpm] (referans bilinmiyorsa 0).
  double get speedRpm => state.effectiveSpeed;

  /// Önerilen çap [m] (bilinmiyorsa 0).
  double get diameterM => state.effectiveDiameter;
}

/// Görev noktasına (Q, H) göre kütüphane araması (AG-104, AG-227): her pompa
/// için olduğu gibi (|ΔH|/H ≤ tolerans), devir ayarlı (benzeşimle tam geçiş,
/// devir aralığında) ve çark kırpmalı (r ≤ 1, r ≥ en küçük çap oranı) adaylar
/// üretilir; görev debisi eğri sonunu (uç dışı payı) aşan ya da asgari debinin
/// altında kalanlar elenir; [PumpSearch.rank] ile sıralanır.
List<SearchHit> searchPumps(Iterable<LibraryPump> library, PumpSearch s,
    {double rho = rhoWater20}) {
  final hits = <SearchHit>[];
  if (!(s.q > 0) || !(s.h > 0)) return hits;
  SearchHit? make(LibraryPump lp, SearchMode m, PumpState st) {
    if (s.q > st.qLimit) return null;
    if (s.minFlowFraction > 0 && s.q < st.qEnd * s.minFlowFraction) return null;
    final hq = st.headAt(s.q);
    final bq = st.bepQ;
    return SearchHit(
      pump: lp,
      mode: m,
      state: st,
      headAtQ: hq,
      deviation: (hq - s.h) / s.h,
      eta: st.etaAt(s.q),
      bepRatio: bq != null && bq > 0 ? s.q / bq : null,
      shaftPowerW: st.shaftPowerAt(s.q, rho),
    );
  }

  for (final lp in library) {
    final c = lp.curve;
    if (s.allowAsIs) {
      final hit = make(lp, SearchMode.asIs, PumpState(c));
      if (hit != null && hit.deviation.abs() <= s.tolerance) hits.add(hit);
    }
    if (!s.allowSpeed && !s.allowTrim) continue;
    final fam = lp.family.isEmpty ? null : ImpellerFamily([c, ...lp.family]);
    final measured = fam != null && fam.usable && c.diameterM > 0;
    if (measured && s.allowTrim) {
      // ölçülmüş çaplar arasında ara değer; benzeşim yalnız aralık dışında
      final hit0 = diameterForDuty(fam, s.q, s.h);
      final inSpeed = c.speedRpm <= 0 || (c.speedRpm >= s.speedMin && c.speedRpm <= s.speedMax);
      final dMax = lp.maxDiameterM ?? fam.dMax;
      final dMin = lp.minDiameterM ?? math.min(fam.dMin, c.diameterM * s.trimMinRatio);
      if (hit0 != null &&
          inSpeed &&
          hit0.diameterM <= dMax * (1 + 1e-9) &&
          hit0.diameterM >= dMin * (1 - 1e-9) &&
          (hit0.diameterM / c.diameterM - 1).abs() > 1e-6) {
        final hit = make(lp, SearchMode.trim, fam.stateAt(hit0.diameterM));
        if (hit != null) hits.add(hit);
      }
    }
    final ar = ratioForDuty(c, s.q, s.h);
    if (ar == null || ar.unstableBranch) continue;
    if (s.allowSpeed && c.speedRpm > 0) {
      final n = c.speedRpm * ar.ratio;
      final lo = math.max(s.speedMin, lp.minSpeedRpm ?? 0);
      final hi = math.min(s.speedMax, lp.maxSpeedRpm ?? c.speedRpm * s.maxSpeedRatio);
      if (n >= lo && n <= hi && (ar.ratio - 1).abs() > 1e-6) {
        final hit = make(lp, SearchMode.speed, PumpState(c, speedRpm: n));
        if (hit != null) hits.add(hit);
      }
    }
    if (s.allowTrim && !measured && c.diameterM > 0 && ar.ratio < 1 - 1e-6) {
      final d = c.diameterM * ar.ratio;
      final dMax = lp.maxDiameterM ?? c.diameterM;
      final dMin = lp.minDiameterM ?? c.diameterM * s.trimMinRatio;
      final inSpeed = c.speedRpm <= 0 ||
          (c.speedRpm >= s.speedMin && c.speedRpm <= s.speedMax);
      if (d >= dMin && d <= dMax && inSpeed) {
        final hit = make(lp, SearchMode.trim, PumpState(c, diameterM: d));
        if (hit != null) hits.add(hit);
      }
    }
  }
  int cmpNull(double? a, double? b, {bool desc = false}) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return desc ? b.compareTo(a) : a.compareTo(b);
  }

  switch (s.rank) {
    case SearchRank.efficiency:
      hits.sort((a, b) => cmpNull(a.eta, b.eta, desc: true));
    case SearchRank.bep:
      hits.sort((a, b) => cmpNull(
          a.bepRatio == null ? null : (a.bepRatio! - 1).abs(),
          b.bepRatio == null ? null : (b.bepRatio! - 1).abs()));
    case SearchRank.power:
      hits.sort((a, b) => cmpNull(a.shaftPowerW, b.shaftPowerW));
  }
  return hits;
}

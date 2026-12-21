/// Sürtünme kaybı hesap motoru.
/// Düz boru: Darcy-Weisbach + Colebrook-White.
/// Ekipman: K = n·fT (Crane TP-410), redüksiyon: Crane konik geçiş formülleri.
library;

import 'dart:math' as math;

import 'catalog.dart';
import 'fitting_snapshot.dart';
import 'model.dart';

const gravity = 9.80665;
const _steelRough = 0.045; // mm, fT referansı

double _log10(double v) => math.log(v) / math.ln10;

/// Darcy sürtünme katsayısı.
double frictionFactor(double re, double relRough) {
  if (re <= 0) return 0;
  double turb(double r) {
    var f = 0.25 / math.pow(_log10(relRough / 3.7 + 5.74 / math.pow(r, 0.9)), 2);
    for (var i = 0; i < 40; i++) {
      final nf = 1 /
          math.pow(-2 * _log10(relRough / 3.7 + 2.51 / (r * math.sqrt(f))), 2);
      final done = (nf - f).abs() < 1e-12;
      f = nf.toDouble();
      if (done) break;
    }
    return f.toDouble();
  }

  if (re < 2000) return 64 / re;
  if (re < 4000) {
    const fl = 64 / 2000;
    return fl + (turb(4000) - fl) * (re - 2000) / 2000;
  }
  return turb(re);
}

/// Tam türbülans sürtünme katsayısı (ticari çelik boru, Crane fT).
double fT(double dMm) =>
    0.25 / math.pow(_log10(_steelRough / dMm / 3.7), 2).toDouble();

/// Konik redüksiyon K değeri, küçük çaptaki hıza göre. [theta] derece.
double reducerK(double d1Mm, double d2Mm, {double theta = 30}) {
  if ((d1Mm - d2Mm).abs() < 1e-6) return 0;
  final small = math.min(d1Mm, d2Mm), large = math.max(d1Mm, d2Mm);
  final b2 = math.pow(small / large, 2).toDouble();
  final s = math.sin(theta * math.pi / 360);
  if (d2Mm < d1Mm) {
    // daralma
    return theta <= 45 ? 0.8 * s * (1 - b2) : 0.5 * (1 - b2) * math.sqrt(s);
  }
  // genişleme
  return theta <= 45 ? 2.6 * s * math.pow(1 - b2, 2) : math.pow(1 - b2, 2).toDouble();
}

class ElRow {
  final El el;
  final PipeSpec spec; // elemanın girişindeki boru
  final PipeSpec specOut;
  final double dMm; // hesapta kullanılan iç çap
  final double v; // m/s
  final double re;
  final double f;
  final double k;
  final double hf; // m
  final double len; // m
  final double dz; // m
  final Vec3 dirIn;
  final Vec3 dirOut;

  /// Elemana giren ve çıkan debi (m³/s); te'de yan çıkıştan çekilen kadar azalır.
  final double qIn;
  final double qOut;
  ElRow(this.el, this.spec, this.specOut, this.dMm, this.v, this.re, this.f, this.k,
      this.hf, this.len, this.dz, this.dirIn, this.dirOut, {this.qIn = 0, double? qOut})
      : qOut = qOut ?? qIn;

  /// Te'nin yan çıkışından çekilen debi (m³/s).
  double get qDraw => math.max(0.0, qIn - qOut);
}

class CalcResult {
  final List<ElRow> rows;
  final double q; // m3/s
  final double rho;
  final double nu;
  final double totalLen;
  final double hMajor;
  final double hMinor;
  final double hStatic;
  final double hPressure;
  final double vOut;
  final double vMax;
  final double vMin;
  final PipeSpec endSpec;
  final Vec3 endDir;
  final double pumpEff;
  CalcResult(this.rows, this.q, this.rho, this.nu, this.totalLen, this.hMajor,
      this.hMinor, this.hStatic, this.hPressure, this.vOut, this.vMax, this.vMin,
      this.endSpec, this.endDir, this.pumpEff);

  double get hLoss => hMajor + hMinor;

  /// Gerekli toplam basma yüksekliği (Hm).
  double get hTotal => hStatic + hPressure + hLoss;

  /// Hidrolik güç (kW)
  double get pHyd => rho * gravity * q * hTotal / 1000;

  /// Mil gücü (kW)
  double get pShaft => pumpEff > 0 ? pHyd / (pumpEff / 100) : 0;

  /// Sürtünme kaybının basınç karşılığı (bar)
  double get lossBar => rho * gravity * hLoss / 1e5;
}

double _area(double dMm) => math.pi * math.pow(dMm / 1000, 2) / 4;

/// [qOverride] verilirse (m3/s) sistem eğrisi için farklı debide hesaplar.
CalcResult calculate(Project p, {double? qOverride}) {
  final qDesign = flowToM3s(p.flow, p.flowUnit);
  final q0 = qOverride ?? qDesign;
  // Yan çıkışlardan çekilen debiler sistem eğrisinde debiyle orantılı ölçeklenir.
  final drawScale = qOverride == null || qDesign <= 0 ? 1.0 : qOverride / qDesign;
  var q = q0;
  final rho = p.rho, nu = p.nu;
  var spec = p.startSpec.copy();
  var dir = dirVec(p.startDir);
  final rows = <ElRow>[];
  double totalLen = 0, hMajor = 0, hMinor = 0, z = 0;
  double vMax = 0, vMin = double.infinity;

  double vel(double dMm) => q <= 0 ? 0 : q / _area(dMm);
  double hv(double v) => v * v / (2 * gravity);

  for (final e in p.els) {
    final d = spec.idMm;
    final v = vel(d);
    final re = nu > 0 ? v * d / 1000 / nu : 0.0;
    final specIn = spec;
    final dirIn = dir;
    final qIn = q;
    double k = 0, hf = 0, f = 0, len = 0, dz = 0, dCalc = d, vCalc = v;

    switch (e.type) {
      case 'pipe':
        len = e.len;
        f = frictionFactor(re, spec.roughMm / d);
        hf = f * len / (d / 1000) * hv(v);
        dz = dir.z * len;
        totalLen += len;
        hMajor += hf;
        if (len > 0) {
          vMax = math.max(vMax, v);
          vMin = math.min(vMin, v);
        }
      case 'elbow':
        k = elbowFt(e.kind, e.angle) * fT(d);
        hf = k * hv(v);
        dir = turn(dir, e.to, e.angle);
      case 'tee':
        if (e.kind == 'branch') {
          k = 60 * fT(d);
          hf = k * hv(v);
          dir = turn(dir, e.to, 90);
          if (e.spec != null) {
            final d2 = e.spec!.idMm;
            final ds = math.min(d, d2);
            final kr = reducerK(d, d2, theta: 180);
            hf += kr * hv(vel(ds));
            spec = e.spec!.copy();
          }
        } else {
          k = 20 * fT(d);
          hf = k * hv(v);
        }
        // hesaplanmayan çıkıştan çekilen debi: sonraki elemanlar kalan debiyle hesaplanır
        if (e.draw > 0) q = math.max(0.0, q - e.draw * drawScale);
      case 'reducer':
        if (e.spec != null) {
          final d2 = e.spec!.idMm;
          dCalc = math.min(d, d2);
          vCalc = vel(dCalc);
          k = reducerK(d, d2);
          hf = k * hv(vCalc);
          spec = e.spec!.copy();
        }
      case 'fit':
        final fd = fitById(e.fit);
        k = throttledK(fd, fitK(fd, d, fT(d)), e.open);
        hf = k * hv(v);
      case 'custom':
        // kütüphaneden eklenen eleman: K projedeki tanımdan (çap / Re'ye bağlı olabilir)
        final kr = e.rec == null
            ? double.nan
            : snapshotK(e.rec!, dMm: d, re: nu > 0 ? v * d / 1000 / nu : null);
        k = kr.isFinite && kr >= 0 ? kr : e.k;
        hf = k * hv(v);
        if (e.dh > 0) {
          final ratio = qDesign > 0 ? q / qDesign : 1.0;
          hf += e.dh * ratio * ratio;
        }
    }
    if (e.type != 'pipe') hMinor += hf;
    z += dz;
    rows.add(ElRow(e, specIn, spec, dCalc, vCalc,
        nu > 0 ? vCalc * dCalc / 1000 / nu : 0, f, k, hf, len, dz, dirIn, dir,
        qIn: qIn, qOut: q));
  }

  final hPressure = (p.p2Bar - p.p1Bar) * 1e5 / (rho * gravity);
  return CalcResult(rows, q0, rho, nu, totalLen, hMajor, hMinor, z, hPressure,
      vel(spec.idMm), vMax, vMin.isFinite ? vMin : 0, spec, dir, p.pumpEff);
}

/// Sistem eğrisi noktaları: (Q m3/s, H m)
List<(double, double)> systemCurve(Project p, {int n = 16, double span = 1.6}) {
  final qd = flowToM3s(p.flow, p.flowUnit);
  if (qd <= 0) return const [];
  return [
    for (var i = 0; i <= n; i++)
      () {
        final q = qd * span * i / n;
        return (q, calculate(p, qOverride: q).hTotal);
      }()
  ];
}

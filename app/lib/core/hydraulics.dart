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

  /// Te: diğer çıkışa giden yolun satırı (kendi K'si, kaybı, çapı ve yönüyle).
  final ElRow? side;
  ElRow(this.el, this.spec, this.specOut, this.dMm, this.v, this.re, this.f, this.k,
      this.hf, this.len, this.dz, this.dirIn, this.dirOut, {this.qIn = 0, double? qOut, this.side})
      : qOut = qOut ?? qIn;

  /// Te'nin yan çıkışından çekilen debi (m³/s).
  double get qDraw => math.max(0.0, qIn - qOut);
}

/// Hattın bir kolu. 0 numaralı kol ana hattır; diğerleri bir te'nin ikinci çıkışından başlar.
/// `h...` ve [totalLen] değerleri hat başından bu kolun ucuna kadar olan yolun toplamıdır.
class LineRun {
  final int index;

  /// Ayrıldığı kol (-1: ana hat) ve te'nin `CalcResult.rows` içindeki sırası.
  final int parent;
  final int teeAt;

  /// Te'nin bu kola bakan satırı (ana hatta null).
  final ElRow? teeRow;

  /// İlk satırının `CalcResult.rows` içindeki sırası.
  final int first;
  final List<ElRow> rows;
  final double qIn;
  final double qOut;
  final double totalLen;
  final double hMajor;
  final double hMinor;
  final double hStatic;
  final PipeSpec endSpec;
  final Vec3 endDir;
  final double vOut;
  const LineRun(this.index, this.parent, this.teeAt, this.teeRow, this.first, this.rows,
      this.qIn, this.qOut, this.totalLen, this.hMajor, this.hMinor, this.hStatic,
      this.endSpec, this.endDir, this.vOut);

  bool get isMain => index == 0;

  /// Kolun ayrıldığı te (ana hatta null).
  El? get tee => teeRow?.el;
  double get hLoss => hMajor + hMinor;

  /// Kolun kendi kaybı (te'nin bu kola yazılan kaybı dahil), m.
  double get ownLoss => rows.fold(teeRow?.hf ?? 0, (a, x) => a + x.hf);
}

/// Hesap sonucu. Toplamlar ([hLoss], [hStatic], [totalLen], [endSpec] …) kritik hattın,
/// yani en yüksek basma yüksekliği isteyen uca giden yolun değerleridir.
class CalcResult {
  /// Bütün satırlar: önce ana hat, sonra [lines] sırasıyla kollar.
  final List<ElRow> rows;

  /// Ana hat ve kollar (en az bir öğe).
  final List<LineRun> lines;

  /// Kritik hattın [lines] içindeki sırası.
  final int critical;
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
      this.endSpec, this.endDir, this.pumpEff, this.lines, this.critical);

  bool get branched => lines.length > 1;

  /// Bütün borular (kollar dahil), m.
  double get pipeLen => rows.fold(0.0, (a, x) => a + x.len);

  /// Hat başından [line] kolunun ucuna giden yol: (rows sırası, satır).
  List<(int, ElRow)> pathOf(int line) {
    final l = lines[line];
    return [
      if (l.parent >= 0) ...[
        ...pathOf(l.parent).takeWhile((e) => e.$1 != l.teeAt),
        (l.teeAt, l.teeRow!),
      ],
      for (final (i, x) in l.rows.indexed) (l.first + i, x),
    ];
  }

  /// Kritik hattın yolu.
  List<(int, ElRow)> get path => pathOf(critical);

  /// [row] satırının bulunduğu kol.
  LineRun lineOfRow(int row) => lines.lastWhere((l) => l.first <= row && l.rows.isNotEmpty,
      orElse: () => lines.first);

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
  final rho = p.rho, nu = p.nu;
  final all = <ElRow>[];
  final lines = <LineRun?>[];
  double vMax = 0, vMin = double.infinity;
  double hv(double v) => v * v / (2 * gravity);

  void walk(List<El> els, PipeSpec spec, Vec3 dir, double q, double len0, double maj0,
      double min0, double z0,
      {int parent = -1, int teeAt = -1, ElRow? teeRow}) {
    final index = lines.length;
    lines.add(null); // sıra numarası alt kollardan önce ayrılır
    final first = all.length;
    final rows = <ElRow>[];
    final branches = <void Function()>[];
    final qStart = q;
    var totalLen = len0, hMajor = maj0, hMinor = min0, z = z0;
    double vel(double dMm) => q <= 0 ? 0 : q / _area(dMm);

    for (final e in els) {
      final d = spec.idMm;
      final v = vel(d);
      final re = nu > 0 ? v * d / 1000 / nu : 0.0;
      final specIn = spec;
      final dirIn = dir;
      final qIn = q;
      double k = 0, hf = 0, f = 0, len = 0, dz = 0, dCalc = d, vCalc = v;
      ElRow? side;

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
            if (v > 0) vMin = math.min(vMin, v);
          }
        case 'elbow':
          k = elbowFt(e.kind, e.angle) * fT(d);
          hf = k * hv(v);
          dir = turn(dir, e.to, e.angle);
        case 'tee':
          // iki çıkışın kaybı ayrı: branşa dönüş 60·fT (+ daralma), düz geçiş 20·fT
          (double, double, PipeSpec, Vec3) leg(bool toBranch) {
            if (!toBranch) return (20 * fT(d), 20 * fT(d) * hv(v), specIn, dirIn);
            final kb = 60 * fT(d);
            var h = kb * hv(v);
            if (e.spec != null) {
              final d2 = e.spec!.idMm;
              h += reducerK(d, d2, theta: 180) * hv(vel(math.min(d, d2)));
            }
            return (kb, h, e.spec?.copy() ?? specIn, turn(dirIn, e.to, 90));
          }

          final toBranch = e.kind == 'branch';
          final (sk, sh, sSpec, sDir) = leg(!toBranch);
          final sideQ = math.min(q, e.sideFlow * drawScale);
          side = ElRow(e, specIn, sSpec, d, v, re, 0, sk, sideQ > 0 ? sh : 0, 0, 0, dirIn, sDir,
              qIn: qIn, qOut: sideQ);
          if (e.side.isNotEmpty) {
            final (l, mj, mn, zz, at, s) = (totalLen, hMajor, hMinor, z, first + rows.length, side);
            branches.add(() => walk(e.side, sSpec, sDir, sideQ, l, mj, mn + s.hf, zz,
                parent: index, teeAt: at, teeRow: s));
          }
          (k, hf, spec, dir) = leg(toBranch);
          // kola giden debi: sonraki elemanlar kalan debiyle hesaplanır
          q = math.max(0.0, q - sideQ);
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
          // sabit kayıp, elemandan tasarımda geçen debi içindir
          if (e.dh > 0 && (q > 0 || qDesign <= 0)) hf += e.dh * drawScale * drawScale;
      }
      if (e.type != 'pipe') hMinor += hf;
      z += dz;
      rows.add(ElRow(e, specIn, spec, dCalc, vCalc,
          nu > 0 ? vCalc * dCalc / 1000 / nu : 0, f, k, hf, len, dz, dirIn, dir,
          qIn: qIn, qOut: q, side: side));
    }
    all.addAll(rows);
    lines[index] = LineRun(index, parent, teeAt, teeRow, first, rows, qStart, q, totalLen,
        hMajor, hMinor, z, spec, dir, vel(spec.idMm));
    for (final b in branches) {
      b();
    }
  }

  walk(p.els, p.startSpec.copy(), dirVec(p.startDir), q0, 0, 0, 0, 0);
  final runs = [for (final l in lines) l!];

  // Kritik hat: akış olan uçlardan en yüksek basma yüksekliğini isteyen. Debi sıfırken
  // hangi uçların çalıştığı tasarım debisinden belli olur.
  final ref = runs.length > 1 && q0 <= 0 && qDesign > 0 ? calculate(p).lines : runs;
  final qMin = 1e-9 * (q0 <= 0 ? qDesign : q0);
  var crit = -1;
  for (final (i, l) in runs.indexed) {
    if (ref[i].qOut <= qMin) continue;
    if (crit < 0 || l.hStatic + l.hLoss > runs[crit].hStatic + runs[crit].hLoss) crit = i;
  }
  if (crit < 0) crit = 0;
  final c = runs[crit];
  final hPressure = (p.p2Bar - p.p1Bar) * 1e5 / (rho * gravity);
  return CalcResult(all, q0, rho, nu, c.totalLen, c.hMajor, c.hMinor, c.hStatic, hPressure,
      c.vOut, vMax, vMin.isFinite ? vMin : 0, c.endSpec, c.endDir, p.pumpEff, runs, crit);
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

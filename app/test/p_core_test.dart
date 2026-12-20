// Lane P — pompa çekirdeği doğrulama testleri.
// Kaynaklar: yayımlanmış pompa örnekleri (E06),
// çözümlü örnekler (E06, E09), dogrulama-vakalari.csv
// (ag-sivi-13/14/15/36), ornek-pompa-egrileri.csv (+ek), ag-analiz AG-094/161,
// video-05 sayısal örneği.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/pump/pump_core.dart';
import 'package:walc/modules/pump/pump_data.dart';

const _m3h = 1 / 3600; // m³/h → m³/s
const _gpm = 3.785411784e-3 / 60;
const _ft = 0.3048;
const _lmin = 1e-3 / 60;
const _hp = 745.69987;
const _psi = 6894.757293168;

void _rel(double actual, double expected, double tol, [String? what]) {
  expect((actual - expected).abs() / expected.abs(), lessThanOrEqualTo(tol),
      reason: '${what ?? ''} actual=$actual expected=$expected tol=$tol');
}

/// E06 pompası: (Q m³/h, H m) = (0,60),(40,58),(80,51),(120,39) → parabol.
PumpCurve _e06({FitMethod method = FitMethod.quadratic}) => PumpCurve([
      const PumpPoint(0, 60),
      const PumpPoint(40 * _m3h, 58),
      const PumpPoint(80 * _m3h, 51),
      const PumpPoint(120 * _m3h, 39),
    ], method: method);

/// E06 sistemi: H = 20 + 0.0015·Q² (Q m³/h) → k_SI = 0.0015·3600².
const _e06Sys = SystemCurve(staticHead: 20, k: 0.0015 * 3600 * 3600);

void main() {
  group('F06-2 eğri uydurma', () {
    test('E06 egri: en küçük kareler parabolü a=60, b=0.0125, c=-0.0015625', () {
      final f = FittedCurve.fit([0, 40, 80, 120], [60, 58, 51, 39],
          method: FitMethod.quadratic);
      final c = f.coefficients!;
      expect(c[0], closeTo(60, 1e-9));
      expect(c[1], closeTo(0.0125, 1e-12));
      expect(c[2], closeTo(-0.0015625, 1e-14));
      expect(f.maxResidual, lessThan(1e-9));
    });

    test('kübik en küçük kareler parabolü de tam üretir (E06)', () {
      final f = FittedCurve.fit([0, 40, 80, 120, 100], [60, 58, 51, 39, 45.625],
          method: FitMethod.cubic);
      expect(f.coefficients![3], closeTo(0, 1e-12));
      expect(f.maxResidual, lessThan(1e-9));
    });

    test('ornek-pompa-egrileri.csv: tüm örnek eğriler noktalardan geçer (spline/PCHIP)', () {
      for (final p in builtinPumps) {
        expect(p.curve.head.maxResidual, lessThan(1e-9), reason: p.id);
        expect(p.curve.eta!.maxResidual, lessThan(1e-9), reason: p.id);
        // örnek eğrilerin hiçbiri yükselen bölge içermez
        expect(p.curve.hasRisingSegment, isFalse, reason: p.id);
        expect(PumpCurve.validate(p.curve.points), isEmpty, reason: p.id);
        // uydurulan eğri aralıkta artmaz (tekdüzelik kontrolü)
        var prev = p.curve.headAt(0);
        for (var i = 1; i <= 200; i++) {
          final h = p.curve.headAt(p.curve.qMax * i / 200);
          expect(h, lessThanOrEqualTo(prev + 1e-9), reason: '${p.id} i=$i');
          prev = h;
        }
      }
    });

    test('ornek-pompa-egrileri.csv: parabol ve kübik EKK uydurmalarının artığı makul', () {
      for (final p in builtinPumps) {
        final xs = [for (final pt in p.curve.points) pt.q];
        final ys = [for (final pt in p.curve.points) pt.h];
        final q2 = FittedCurve.fit(xs, ys, method: FitMethod.quadratic);
        final q3 = FittedCurve.fit(xs, ys, method: FitMethod.cubic);
        final hs = ys.first;
        // kübik ≤ parabol artığı ve kapama basıncının %3'ünden küçük
        expect(q3.rmsResidual, lessThanOrEqualTo(q2.rmsResidual + 1e-12), reason: p.id);
        expect(q3.maxResidual / hs, lessThan(0.03), reason: p.id);
      }
    });

    test('auto: veride olmayan aşmada PCHIP\'e geçer; uç dışı doğrusal devam', () {
      // keskin kırılımlı tekdüze azalan veri — doğal spline aşar
      final f = FittedCurve.fit([0, 1, 2, 3, 4], [10, 10, 10, 2, 1]);
      expect(f.method, FitMethod.pchip);
      for (var i = 0; i <= 400; i++) {
        final x = 4 * i / 400;
        expect(f.eval(x), lessThanOrEqualTo(10 + 1e-9));
      }
      expect(f.eval(5), closeTo(f.eval(4) + f.slope(4), 1e-12));
      final g = FittedCurve.fit([0, 1, 2], [3, 2, 0]);
      expect(g.method, FitMethod.quadratic);
      // parabol modeli aralık dışında da parabol: y = 3 − 0.5x − 0.5x²
      expect(g.eval(3), closeTo(3 - 1.5 - 4.5, 1e-12));
    });

    test('doğrulama: yükselen basma ve kapamasız tablo işaretlenir', () {
      final issues = PumpCurve.validate(const [
        PumpPoint(0.01, 50),
        PumpPoint(0.02, 52),
        PumpPoint(0.03, 40),
      ]);
      expect(issues, containsAll([CurveIssue.risingHead, CurveIssue.noShutoff]));
      expect(PumpCurve.validate(const [PumpPoint(0, 10)]), contains(CurveIssue.tooFewPoints));
    });
  });

  group('F06-3 çalışma noktası', () {
    test('E06 calisma noktasi: Q=116.345 m³/h, H=40.3042 m', () {
      final d = solveDuty(PumpState(_e06()), _e06Sys);
      expect(d.ok, isTrue);
      expect(d.q / _m3h, closeTo(116.345, 1e-3));
      expect(d.h, closeTo(40.3042, 1e-4));
      expect(d.intersections, hasLength(1));
    });

    test('kapama basıncı statik yükün altında → kesişim yok uyarısı', () {
      final d = solveDuty(PumpState(_e06()),
          const SystemCurve(staticHead: 65, k: 1000));
      expect(d.ok, isFalse);
      expect(d.warnings,
          containsAll([DutyWarning.noIntersection, DutyWarning.shutoffBelowStatic]));
    });

    test('düşen (drooping) eğri: iki kesişim, kararlı (büyük debili) seçilir', () {
      final c = PumpCurve(const [
        PumpPoint(0, 50),
        PumpPoint(0.01, 55),
        PumpPoint(0.02, 54),
        PumpPoint(0.03, 45),
        PumpPoint(0.04, 30),
      ]);
      expect(c.hasRisingSegment, isTrue);
      final d = solveDuty(PumpState(c), const SystemCurve(staticHead: 52, k: 1000));
      expect(d.intersections.length, 2);
      expect(d.q, d.intersections.last);
      expect(d.warnings, contains(DutyWarning.multipleIntersections));
      expect(d.warnings, isNot(contains(DutyWarning.unstableRegion)));
    });

    test('BEP, tercih edilen bölge ve asgari debi uyarıları', () {
      final pump = PumpState(builtinPumpById('es4')!.curve);
      final bep = pump.bepQ!;
      // BEP'te çalışan sistem → POR içinde
      final hb = pump.headAt(bep);
      final inside = solveDuty(pump, SystemCurve.fromDesignPoint(staticHead: 0, q: bep, h: hb));
      expect(inside.por, PorPosition.inside);
      expect(inside.bepRatio, closeTo(1, 1e-6));
      // çok dik sistem → BEP'in solunda, asgari debinin altında
      final steep = solveDuty(pump, const SystemCurve(staticHead: 7.6, k: 1e6));
      expect(steep.warnings, containsAll([DutyWarning.leftOfPor, DutyWarning.belowMinFlow]));
      // pompanın son noktasının ötesi (uç dışı pay içinde) → run-out
      final qx = pump.qEnd * 1.05;
      final flat = solveDuty(
          pump, SystemCurve.fromDesignPoint(staticHead: 0, q: qx, h: pump.headAt(qx)));
      expect(flat.ok, isTrue);
      expect(flat.warnings, containsAll([DutyWarning.runOut, DutyWarning.rightOfPor]));
    });

    test('sabit debi ve sabit basma modelleri (F06-1)', () {
      final ff = solveFixedFlow(100 * _m3h, _e06Sys);
      expect(ff.h, closeTo(20 + 0.0015 * 100 * 100, 1e-9));
      expect(ff.shaftPowerW, isNull);
      expect(ff.warnings, contains(DutyWarning.noEfficiency));
      final fh = solveFixedHead(35, _e06Sys, options: const DutyOptions(fixedEta: 0.7));
      expect(fh.q / _m3h, closeTo(100, 1e-6));
      expect(fh.shaftPowerW, closeTo(hydraulicPower(fh.q, 35, rhoWater20) / 0.7, 1e-6));
      expect(solveFixedHead(10, _e06Sys).warnings, contains(DutyWarning.headBelowStatic));
    });

    test('sistem eğrisi örnek noktalardan: Hs, k, n geri bulunur ve sürekli', () {
      double h(double q) => 10 + 5000 * math.pow(q, 1.9).toDouble();
      final pts = [for (var i = 0; i <= 16; i++) (0.01 * i, h(0.01 * i))];
      final s = SystemCurve.fromPoints(pts);
      expect(s.staticHead, closeTo(10, 1e-12));
      expect(s.exponent, closeTo(1.9, 1e-9));
      expect(s.k, closeTo(5000, 1e-6));
      for (final p in pts) {
        expect(s.headAt(p.$1), closeTo(p.$2, 1e-9));
      }
      expect(s.headAt(0.2), closeTo(h(0.2), 1e-6));
      // basınç + kot farkından: Hs = Δz + Δp/(ρg)
      final sp = SystemCurve.fromPressure(
          dpPa: 2e5, dzM: 15, rho: 1000, q: 0.05, hLoss: 8);
      expect(sp.staticHead, closeTo(15 + 2e5 / (1000 * g0), 1e-9));
      expect(sp.headAt(0.05), closeTo(sp.staticHead + 8, 1e-9));
    });
  });

  group('F06-4 benzeşim', () {
    test('E06 benzesim hiz: 1450→1200 rpm Q2=82.7586, H2=34.2449, P2=10.2026', () {
      final r = affinityScale(100, 50, 18, 1200 / 1450);
      expect(r.q, closeTo(82.7586, 1e-4));
      expect(r.h, closeTo(34.2449, 1e-4));
      expect(r.p, closeTo(10.2026, 1e-4));
    });

    test('E06 benzesim cark: 260→240 mm Q2=92.3077, H2=42.6036, P2=14.1575', () {
      final r = affinityScale(100, 50, 18, 240 / 260);
      expect(r.q, closeTo(92.3077, 1e-4));
      expect(r.h, closeTo(42.6036, 1e-4));
      expect(r.p, closeTo(14.1575, 1e-4));
    });

    test('gidiş-dönüş: ölçeklenmiş eğri üzerindeki noktadan oran geri bulunur', () {
      final c = builtinPumpById('es4')!.curve;
      for (final r in [0.8, 0.93, 1.0, 1.12]) {
        final st = PumpState.ratios(c, speedRatio: r);
        final q = 0.6 * st.qEnd;
        final ar = ratioForDuty(c, q, st.headAt(q))!;
        expect(ar.ratio, closeTo(r, 1e-9));
        expect(ar.speedRpm, closeTo(1000 * r, 1e-6));
        // r sonra 1/r → özgün eğri
        final back = PumpState.ratios(c, speedRatio: r * (1 / r));
        expect(back.headAt(q), closeTo(c.headAt(q), 1e-12));
      }
    });

    test('AG-095: 960→1020 rpm benzeşim eğrisi ve tercih bölgesi ölçeklenir', () {
      final c = builtinPumpById('ex1')!.curve;
      final st = PumpState(c, speedRpm: 1020, diameterM: 0.262);
      final r = 1020 / 960 * 262 / 250;
      expect(st.ratio, closeTo(r, 1e-12));
      expect(st.headAt(0), closeTo(8.885 * r * r, 1e-9));
      expect(st.bepQ, closeTo(c.bepQ! * r, 1e-12));
    });

    test('video-05: 2450→2500 rpm, 1650 L/dk → 45.994 m, %72.77', () {
      final st = PumpState(builtinPumpById('cw2450')!.curve, speedRpm: 2500);
      final d = dutyAtFlow(st, 1650 * _lmin);
      _rel(d.h, 45.994, 0.002, 'H');
      // verim: ürünün verim ara değer yöntemi bilinmiyor → ±0.5 puan
      expect(d.eta! * 100, closeTo(72.77, 0.5));
    });

    test('video-05: çalışma noktası 1697.65 L/dk → 45.217 m, NPSHr 2.701, 17.248 kW', () {
      final st = PumpState(builtinPumpById('cw2450')!.curve, speedRpm: 2500);
      final d = dutyAtFlow(st, 1697.6494 * _lmin, options: const DutyOptions(rho: 1000));
      _rel(d.h, 45.217, 0.002, 'H');
      // NPSHr (n/n0)² ölçeklemesi ile; ±%1
      _rel(d.npshr!, 2.701, 0.01, 'NPSHr');
      // güç: verim ±0.5 puan farkından ±%1
      _rel(d.shaftPowerW! / 1000, 17.248, 0.01, 'P');
    });

    test('kırpma çözümü: hedef noktaya giden çap ve kırpma oranı', () {
      final c = builtinPumpById('es4')!.curve;
      final q = 200 * _gpm, h = 18 * _ft;
      final ar = ratioForDuty(c, q, h)!;
      expect(ar.ratio, lessThan(1));
      final st = PumpState(c, diameterM: ar.diameterM);
      expect(st.headAt(q), closeTo(h, 1e-9));
      expect(ar.trimFraction, closeTo(1 - ar.ratio, 1e-15));
    });
  });

  group('F06-5 seri / paralel', () {
    test('E06 paralel/seri: Qpar=147.117, Hpar=52.465, Qser=149.77, Hser=53.6468', () {
      final p = PumpState(_e06());
      final par = solveCombined(CombinedCurve.parallel([p, p]), _e06Sys);
      expect(par.duty.q / _m3h, closeTo(147.117, 1e-3));
      expect(par.duty.h, closeTo(52.465, 1e-3));
      expect(par.shares.map((s) => s.q / _m3h),
          everyElement(closeTo(147.117 / 2, 1e-3)));
      // seri çalışma noktası (149.8 m³/h) son eğri noktasının (120) ötesinde:
      // örnek parabolü model kabul eder → uç dışı pay %30'a açılır, run-out uyarısı beklenir.
      final px = PumpState(_e06(), extrapolation: 0.3);
      final ser = solveCombined(CombinedCurve.series([px, px]), _e06Sys);
      expect(ser.duty.warnings, contains(DutyWarning.runOut));
      expect(ser.duty.q / _m3h, closeTo(149.77, 1e-3));
      expect(ser.duty.h, closeTo(53.6468, 1e-3));
      expect(ser.shares.map((s) => s.h), everyElement(closeTo(53.6468 / 2, 1e-3)));
    });

    test('analitik: iki özdeş pompa paralel, saf statik sistemde debi tam iki katı', () {
      final p = PumpState(builtinPumpById('es4')!.curve);
      final hs = 20 * _ft;
      const k0 = 0.0;
      final sys = SystemCurve(staticHead: hs, k: k0);
      final single = solveDuty(p, sys);
      final par = solveCombined(CombinedCurve.parallel([p, p]), sys);
      expect(par.duty.q, closeTo(2 * single.q, 1e-9));
      expect(par.duty.h, closeTo(single.h, 1e-9));
      // toplam güç iki katı, birleşik verim tek pompayla aynı
      expect(par.duty.eta, closeTo(single.eta!, 1e-9));
    });

    test('farklı pompalar paralel: paylar toplamı = toplam debi; zayıf pompa kapalı kalabilir', () {
      final a = PumpState(builtinPumpById('esA60')!.curve);
      final b = PumpState(builtinPumpById('esA50')!.curve);
      final cc = CombinedCurve.parallel([a, b]);
      final sys = SystemCurve.fromDesignPoint(staticHead: 5, q: 0.03, h: 9);
      final res = solveCombined(cc, sys);
      final sum = res.shares.fold(0.0, (s, e) => s + e.q);
      expect(sum, closeTo(res.duty.q, 1e-9));
      for (final s in res.shares) {
        if (!s.idle) expect(s.h, closeTo(res.duty.h, 1e-12));
      }
      // statik yük zayıf pompanın kapama basıncının üstünde → zayıf pompa debisiz
      final hi = SystemCurve(staticHead: b.headAt(0) + 0.5, k: 2000);
      final r2 = solveCombined(cc, hi);
      expect(r2.duty.ok, isTrue);
      expect(r2.shares[1].idle, isTrue);
      expect(r2.shares[0].q, closeTo(r2.duty.q, 1e-9));
    });

    test('birleşik eğri seri: H toplamı; paralel: aynı H\'de Q toplamı', () {
      final a = PumpState(builtinPumpById('esB50')!.curve);
      final b = PumpState(builtinPumpById('esA50')!.curve);
      final ser = CombinedCurve.series([a, b]);
      expect(ser.headAt(0.01), closeTo(a.headAt(0.01) + b.headAt(0.01), 1e-12));
      final par = CombinedCurve.parallel([a, b]);
      final h = par.headAt(0.03);
      expect((flowAtHead(a, h) ?? 0) + (flowAtHead(b, h) ?? 0), closeTo(0.03, 1e-9));
    });
  });

  group('F06-6 güç', () {
    test('E06 hidrolik guc: 1136 L/dk, 28 m, 998 kg/m³ → 5.188 kW; η=0.70 → 7.41 kW', () {
      // kaynak g = 9.806 kullanır, biz g₀ = 9.80665 → %0.007 fark (tolerans %0.05)
      _rel(hydraulicPower(1136 / 1000 / 60, 28, 998) / 1000, 5.18809, 5e-4);
      _rel(shaftPower(1136 / 1000 / 60, 28, 998, 0.7) / 1000, 7.41156, 5e-4);
    });

    test('E06 hidrolik guc 2: 30 L/s, 34 m → 10.002 kW; η=0.63 → 15.876 kW', () {
      _rel(hydraulicPower(0.030, 34, 1000) / 1000, 10.0021, 5e-4);
      _rel(shaftPower(0.030, 34, 1000, 0.63) / 1000, 15.8764, 5e-4);
    });

    test('ag-sivi-36: 100 gpm, 420.458 ft, η=%70 → 15.2 HP', () {
      // 70 °F su ρ ≈ 998.0; yayımlanan 15.2 HP, yazılım 15.233 HP. Bizim 15.16 HP:
      // yayımlanan değere %0.3 (tolerans %1: yoğunluk/HP dönüşümü varsayımı farkı).
      final p = shaftPower(100 * _gpm, 420.458 * _ft, 998.0, 0.70) / _hp;
      _rel(p, 15.2, 0.01);
    });

    test('AG-094: 4×3-8 eğrisi 150 gpm → 23.24 ft, NPSHr 1.43 ft, %64.7, 1.359 hp', () {
      final st = PumpState(builtinPumpById('es4')!.curve);
      final d = dutyAtFlow(st, 150 * _gpm, options: const DutyOptions(rho: 998.2));
      _rel(d.h / _ft, 23.24, 0.002, 'H');
      expect(d.eta! * 100, closeTo(64.7, 0.5));
      // NPSHr: kapama satırında veri yok; ara değer yöntemi farkı → ±%3
      _rel(d.npshr! / _ft, 1.43, 0.03, 'NPSHr');
      _rel(d.shaftPowerW! / _hp, 1.359, 0.01, 'P');
    });

    test('ornek-pompa-egrileri #2: 164.56 gpm → 165.22 ft, NPSHr 8.91, %62.6, 10.968 hp', () {
      final st = PumpState(builtinPumpById('ex2')!.curve);
      final d = dutyAtFlow(st, 164.56 * _gpm, options: const DutyOptions(rho: 998.2));
      _rel(d.h / _ft, 165.22, 0.005, 'H');
      expect(d.eta! * 100, closeTo(62.6, 0.5));
      _rel(d.npshr! / _ft, 8.91, 0.03, 'NPSHr');
      _rel(d.shaftPowerW! / _hp, 10.968, 0.01, 'P');
    });

    test('ornek-pompa-egrileri #3: 132.64 ft³/s → 130.87 ft, NPSHr 4.04 ft, %74.2', () {
      final st = PumpState(builtinPumpById('ex3')!.curve);
      final d = dutyAtFlow(st, 132.64 * 0.028316846592);
      _rel(d.h / _ft, 130.87, 0.005, 'H');
      // 6 seyrek noktadan verim: ürün yöntemi bilinmiyor → ±1.5 puan
      expect(d.eta! * 100, closeTo(74.2, 1.5));
      _rel(d.npshr! / _ft, 4.04, 0.05, 'NPSHr');
    });

    test('AG-161 / ornek #1: 0.2660 m³/dk → 7.769 m, %78.2, 0.705 kW (1632 kg/m³); BEP %78.3', () {
      final st = PumpState(builtinPumpById('ex1')!.curve);
      final d = dutyAtFlow(st, 0.2660 / 60, options: const DutyOptions(rho: 1632));
      _rel(d.h, 7.769, 0.005, 'H');
      expect(d.eta! * 100, closeTo(78.2, 1.0));
      _rel(d.shaftPowerW! / 1000, 0.705, 0.015, 'P');
      // BEP: görülen %78.3 @ 0.277 m³/dk (POR %70–130 → 0.194–0.360). 6 seyrek
      // noktadan BEP konumu kötü koşullu → debide ±%10, verimde ±0.5 puan.
      final c = st.curve;
      expect(c.bepEta! * 100, closeTo(78.3, 0.5));
      _rel(c.bepQ! * 60, 0.277, 0.10, 'BEP Q');
    });
  });

  group('F06-7 NPSHa, F09-6 buhar basıncı', () {
    test('E09 Antoine: pv20=2.32958, pv60=19.8702, pv100=101.337 kPa; Kell ρ', () {
      expect(waterVapourPressure(20) / 1000, closeTo(2.32958, 1e-4));
      expect(waterVapourPressure(60) / 1000, closeTo(19.8702, 1e-3));
      expect(waterVapourPressure(100) / 1000, closeTo(101.337, 1e-2));
      expect(waterDensity(20), closeTo(998.204, 1e-3));
      expect(waterDensity(60), closeTo(983.199, 1e-3));
    });

    test('E06 NPSHa 20C = 10.914 m, 60C = 9.23328 m', () {
      final a = npshAvailable(
          surfacePressureAbsPa: 101325,
          staticHeadM: 2,
          suctionLossM: 1.2,
          vapourPressurePa: 2339,
          rho: 998);
      expect(a.npsha, closeTo(10.914, 1e-3));
      final b = npshAvailable(
          surfacePressureAbsPa: 101325,
          staticHeadM: 2,
          suctionLossM: 1.2,
          vapourPressurePa: 19946,
          rho: 984);
      expect(b.npsha, closeTo(9.23328, 1e-4));
      expect(b.vapourHead - a.vapourHead, closeTo(1.82801, 1e-4));
    });

    test('ag-sivi-13: 68 °F su, emme kaybı 2.92 ft; kaynak 10 ft altta 20.26, üstte 40.26 ft', () {
      final rho = waterDensity(20), pv = waterVapourPressure(20);
      final ex1 = npshAvailable(
          surfacePressureAbsPa: 14.696 * _psi,
          staticHeadM: -10 * _ft,
          suctionLossM: 2.92 * _ft,
          vapourPressurePa: pv,
          rho: rho);
      expect(ex1.npsha / _ft, closeTo(20.26, 0.02));
      final ex2 = npshAvailable(
          surfacePressureAbsPa: 14.696 * _psi,
          staticHeadM: 10 * _ft,
          suctionLossM: 2.92 * _ft,
          vapourPressurePa: pv,
          rho: rho);
      expect(ex2.npsha / _ft, closeTo(40.26, 0.02));
    });

    test('ag-sivi-14: kaynayan su (212 °F) → NPSHa = 10 − 2.92 = 7.08 ft', () {
      final a = npshAvailable(
          surfacePressureAbsPa: atmosphericPressureAtAltitude(0),
          staticHeadM: 10 * _ft,
          suctionLossM: 2.92 * _ft,
          vapourPressurePa: waterVapourPressure(100),
          rho: waterDensity(100));
      expect(a.npsha / _ft, closeTo(7.08, 0.01));
    });

    test('ag-sivi-15: basınçlı kap 350 °F, 119.90 psig, pv 134.60 psia → 7.08 ft', () {
      final a = npshAvailable(
          surfacePressureAbsPa: (119.90 + 14.696) * _psi,
          staticHeadM: 10 * _ft,
          suctionLossM: 2.92 * _ft,
          vapourPressurePa: 134.60 * _psi,
          rho: 0.8904 * 999.0);
      expect(a.npsha / _ft, closeTo(7.08, 0.015));
    });

    test('NPSH pay sınıflaması (%20 önerilen pay) ve hız yükü seçeneği', () {
      NpshResult r(double npshr) => npshAvailable(
          surfacePressureAbsPa: 101325,
          staticHeadM: 0,
          suctionLossM: 4,
          vapourPressurePa: 2339,
          rho: 998,
          npshr: npshr);
      final a = r(1).npsha;
      expect(r(a / 1.3).status, NpshStatus.ok);
      expect(r(a / 1.1).status, NpshStatus.lowMargin);
      expect(r(a * 1.1).status, NpshStatus.cavitation);
      final v = npshAvailable(
          surfacePressureAbsPa: 101325,
          staticHeadM: 0,
          suctionLossM: 4,
          vapourPressurePa: 2339,
          rho: 998,
          inletVelocity: 2,
          includeVelocityHead: true);
      expect(v.npsha - a, closeTo(4 / (2 * g0), 1e-12));
    });

    test('standart atmosfer: 0 m 101325 Pa, 1000 m ≈ 89875 Pa', () {
      expect(atmosphericPressureAtAltitude(0), closeTo(101325, 1e-6));
      expect(atmosphericPressureAtAltitude(1000), closeTo(89875, 15));
    });
  });

  group('enerji', () {
    test('yıllık enerji, maliyet ve özgül enerji', () {
      final e = annualEnergy(
          shaftPowerW: 9000, q: 36 * _m3h, hoursPerYear: 4000, tariffPerKWh: 3, motorEff: 0.9);
      expect(e.inputPowerW, closeTo(10000, 1e-9));
      expect(e.annualKWh, closeTo(40000, 1e-6));
      expect(e.annualCost, closeTo(120000, 1e-6));
      expect(e.specificKWhPerM3, closeTo(10 / 36, 1e-12));
      expect(e.annualVolumeM3, closeTo(36 * 4000, 1e-6));
    });

    test('analitik: saf sürtünmeli sistemde yarım debide VFD gücü = P_nom·(1/2)³/η_VFD', () {
      final p = PumpState(builtinPumpById('es4')!.curve);
      final pf = SystemCurve.fromDesignPoint(
          staticHead: 0, q: 250 * _gpm, h: p.headAt(250 * _gpm));
      final nom = solveDuty(p, pf);
      final cmp = compareThrottleVsVfd(
          pump: p,
          system: pf,
          profile: [LoadStep(nom.q / 2, 1000)],
          vfdEff: 0.95,
          tariffPerKWh: 2);
      final s = cmp.steps.single;
      expect(s.vfdSpeedRatio, closeTo(0.5, 1e-6));
      expect(s.vfdInputW, closeTo(nom.shaftPowerW! / 8 / 0.95, 1e-3 * nom.shaftPowerW!));
      expect(s.throttleInputW, greaterThan(s.vfdInputW!));
      expect(cmp.savingKWh, greaterThan(0));
      expect(cmp.savingCost, closeTo(cmp.savingKWh * 2, 1e-9));
    });
  });

  group('kütüphane araması (AG-104, AG-227)', () {
    test('video-05: 1650 L/dk, 45 m → soğutulmuş su pompası devir ayarıyla (~2475 rpm)', () {
      final hits = searchPumps(builtinPumps, const PumpSearch(q: 1650 * _lmin, h: 45));
      final cw = hits.where((h) => h.pump.id == 'cw2450' && h.mode == SearchMode.speed);
      expect(cw, isNotEmpty);
      final hit = cw.first;
      expect(hit.speedRpm, inInclusiveRange(2450, 2500));
      expect(hit.headAtQ, closeTo(45, 1e-6));
      expect(hit.eta! * 100, closeTo(72.7, 0.5));
      // 1450 rpm'lik pompanın 2550 rpm'de önerilmesi (aşırı devir) engellenir
      expect(hits.any((h) => h.pump.id == 'esB50'), isFalse);
      // sıralama: verim azalan
      for (var i = 1; i < hits.length; i++) {
        expect((hits[i - 1].eta ?? 0) >= (hits[i].eta ?? 0), isTrue);
      }
    });

    test('olduğu gibi aday toleransa uyar; kırpmalı aday hedefe tam oturur; asgari debi elemesi', () {
      final es4 = builtinPumpById('es4')!;
      final q = 200 * _gpm;
      final h = es4.curve.headAt(q) * 1.02; // %2 üstü
      final hits = searchPumps([es4], PumpSearch(q: q, h: h, tolerance: 0.05));
      expect(hits.where((x) => x.mode == SearchMode.asIs), hasLength(1));
      expect(hits.where((x) => x.mode == SearchMode.speed), hasLength(1));
      // hedef pompanın üstünde → kırpma (r<1) olanaksız
      expect(hits.where((x) => x.mode == SearchMode.trim), isEmpty);
      final low = searchPumps([es4], PumpSearch(q: q, h: es4.curve.headAt(q) * 0.9));
      final trim = low.where((x) => x.mode == SearchMode.trim).single;
      expect(trim.headAtQ, closeTo(es4.curve.headAt(q) * 0.9, 1e-9));
      expect(trim.diameterM, greaterThanOrEqualTo(6.0 * 0.0254));
      // çok küçük debi → asgari debi altında elenir
      expect(searchPumps([es4], PumpSearch(q: 10 * _gpm, h: 25 * _ft)), isEmpty);
    });
  });

  group('JSON', () {
    test('PumpCurve / LibraryPump / SystemCurve gidiş-dönüş', () {
      final lp = builtinPumpById('es4')!;
      final back = LibraryPump.fromJson(lp.toJson())!;
      expect(back.curve.points.length, lp.curve.points.length);
      expect(back.curve.headAt(0.01), closeTo(lp.curve.headAt(0.01), 1e-12));
      expect(back.curve.npshr!.eval(0.01), closeTo(lp.curve.npshr!.eval(0.01), 1e-12));
      expect(back.maxSpeedRpm, 1475);
      final s = SystemCurve.fromPoints(const [(0.0, 5.0), (0.01, 6.0), (0.02, 9.0)]);
      final s2 = SystemCurve.fromJson(s.toJson());
      expect(s2.headAt(0.015), closeTo(s.headAt(0.015), 1e-12));
      const s3 = SystemCurve(staticHead: 3, k: 100, exponent: 1.85);
      expect(SystemCurve.fromJson(s3.toJson()).headAt(0.1), closeTo(s3.headAt(0.1), 1e-12));
      expect(LibraryPump.fromJson({'id': 'x'}), isNull);
    });
  });
}

// Lane gaz (v3) — investigation of the two validation cases that deviated in v2
// (internal list of published cases, not in the repository: ag-gaz-07, ag-gaz-23). Each test recomputes the case
// and pins WHERE the difference comes from. No tolerance of the v2 tests was changed.
//
// Findings
// * ag-gaz-07 (software column 0.3–2 % below the graph and below us): the software values are reproduced
//   to ≤ 0.5 psi (AGA at 200 MMSCFD: 0.9 psi) by our unchanged equations when the standard condition is
//   25 °C · 101.325 kPa a instead of the stated 60 °F · 14.696 psia. With 60 °F the flow our model carries
//   between the software inlet pressure and 800 psig is a constant 0.965–0.968 of the stated flow for all
//   six equation variants, Z = 1 included — exactly the ratio T(60 °F)/T(25 °C) = 0.9683 (Panhandle:
//   its (T_b/P_b) exponent). Cause: inconsistent source inputs (the software run used a different
//   standard condition than recorded). Not our formula, not the compressibility (Z = 1 column shows it too).
// * ag-gaz-23 (hydrogen, published 0.200 kg/s, software 0.199): with the recorded inputs the Complete
//   isothermal equation gives 0.1885 kg/s, reproduced by an independent hand calculation (own
//   Colebrook-White iteration). Real-gas Z of hydrogen (≈ 1.014) lowers the flow by 0.7 %, i.e. away
//   from the record, so the compressibility choice is not the cause. The recorded results need a Darcy
//   friction factor of ≈ 0.018 (0.0181 for 0.199, 0.0179 for 0.200) while the recorded 0.05 mm roughness
//   on a 50 mm pipe gives f = 0.0202; a roughness of 0.03 mm reproduces 0.199. Cause: inconsistent source
//   inputs (roughness / friction factor of the record). Our code is unchanged.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/gas/gas_core.dart';

double f2k(double f) => (f - 32) / 1.8 + 273.15;
double psig(double v) => v * psiPa + 14.696 * psiPa;
double toPsig(double pa) => pa / psiPa - 14.696;
final ft3 = math.pow(ftM, 3).toDouble();
Matcher rel(num expected, double tol) => closeTo(expected, expected.abs() * tol);

/// Colebrook-White, own fixed-point iteration (independent of the core's friction routine).
double colebrook(double re, double eD) {
  var x = 0.02;
  for (var i = 0; i < 200; i++) {
    final n = math.pow(-2 * math.log(eD / 3.7 + 2.51 / (re * math.sqrt(x))) / math.ln10, -2).toDouble();
    if ((n - x).abs() < 1e-15) return n;
    x = n;
  }
  return x;
}

void main() {
  group('ag-gaz-07: inlet pressure vs flow, 29 in, 100 mi, 800 psig delivery', () {
    final g = GasFluid(molarMass: 0.6 * mAir, viscosity: 0.0119e-3, k: 1.3);
    GasPipeInput line(GasEquation e, bool ideal, StdCondition b, double mmscfd) => GasPipeInput(
          equation: e,
          unknown: GasUnknown.inletPressure,
          gas: g,
          tK: f2k(80),
          roughness: 0.0007 * inchM,
          base: b,
          zMethod: ideal ? ZMethod.ideal : ZMethod.cnga,
          efficiency: e == GasEquation.panhandleA || e == GasEquation.panhandleB || e == GasEquation.weymouth
              ? 0.95
              : 1.0,
          p2: psig(800),
          massFlow: stdFlowToMass(mmscfd * 1e6 * ft3 / 86400, g.molarMass, b),
          d: 29 * inchM,
          length: 100 * mileM,
        );
    const q = [200.0, 300.0, 400.0, 500.0, 600.0];
    // software column of the record (psig)
    final sw = <String, (GasEquation, bool, List<double>)>{
      'Panhandle A': (GasEquation.panhandleA, false, [838.5, 879.5, 931.1, 991.0, 1057.3]),
      'Panhandle B': (GasEquation.panhandleB, false, [836.8, 879.3, 934.6, 1000.1, 1073.6]),
      'General': (GasEquation.general, false, [842.2, 890.1, 952.1, 1025.4, 1107.4]),
      'AGA': (GasEquation.aga, false, [840.8, 885.5, 946.3, 1018.5, 1099.8]),
      'AGA Z=1': (GasEquation.aga, true, [845.5, 895.3, 963.0, 1043.7, 1134.7]),
      'Weymouth': (GasEquation.weymouth, false, [848.2, 904.6, 977.6, 1063.4, 1158.8]),
    };

    test('ag-gaz-07: software column = our equations with a 25 °C standard condition (≤ 0.5 psi)', () {
      final b25 = stdConditionById('25C');
      sw.forEach((name, v) {
        for (var j = 0; j < q.length; j++) {
          final r = solveGasPipe(line(v.$1, v.$2, b25, q[j]));
          // AGA (both Z variants) at 200 MMSCFD is 0.8–0.9 psi (0.1 %) off — not explained further;
          // all other 28 values are within 0.5 psi.
          final tol = v.$1 == GasEquation.aga && j == 0 ? 1.0 : 0.5;
          expect(toPsig(r.p1), closeTo(v.$3[j], tol), reason: '$name ${q[j]}');
        }
      });
    });

    test('ag-gaz-07: with the stated 60 °F base the software flow is a constant T60F/T25C of ours', () {
      final b60 = stdConditionById('60F');
      final tRatio = b60.tK / stdConditionById('25C').tK; // 0.96833
      expect(tRatio, closeTo(0.96833, 1e-5));
      sw.forEach((name, v) {
        // empirical equations carry (T_b/P_b)^a: Panhandle A a = 1.0788, B a = 1.02, Weymouth a = 1
        final a = switch (v.$1) {
          GasEquation.panhandleA => 1.0788,
          GasEquation.panhandleB => 1.02,
          _ => 1.0,
        };
        final expected = math.pow(tRatio, a).toDouble();
        for (var j = 1; j < q.length; j++) {
          final i = line(v.$1, v.$2, b60, q[j]);
          // flow our model carries between the software inlet pressure and 800 psig, over the stated flow
          final r = solveGasPipe(i.copyWith(unknown: GasUnknown.flow, p1: psig(v.$3[j])));
          expect(r.massFlow / i.massFlow, closeTo(expected, 0.0012), reason: '$name ${q[j]}');
        }
        // the deviation from us grows with the flow: 1.6–3.2 psi at 200 up to 15–20 psi at 600 MMSCFD
        final lo = toPsig(solveGasPipe(line(v.$1, v.$2, b60, 200)).p1) - v.$3[0];
        final hi = toPsig(solveGasPipe(line(v.$1, v.$2, b60, 600)).p1) - v.$3[4];
        expect(hi, greaterThan(5 * lo), reason: name);
      });
    });
  });

  group('ag-gaz-23: hydrogen, Complete isothermal, 2.5 -> 2.0 MN/m², 500 m, 50 mm', () {
    // recorded inputs: 295 K, density 0.084 kg/m³ at 0 bar g (-> M), 0.009 cP, roughness 0.05 mm
    final mH = 0.084 * rGas * 295 / pStdAtm;
    final h2 = GasFluid(molarMass: mH, viscosity: 9e-6, k: 1.41);
    final input = GasPipeInput(
        equation: GasEquation.complete,
        unknown: GasUnknown.flow,
        gas: h2,
        tK: 295,
        p1: 2.5e6,
        p2: 2.0e6,
        d: 0.05,
        length: 500,
        roughness: 0.05e-3);

    test('ag-gaz-23: hand calculation with the recorded inputs = solver = 0.1885 kg/s (record 0.199/0.200)', () {
      const p1 = 2.5e6, p2 = 2.0e6, d = 0.05, l = 500.0, mu = 9e-6;
      final a = math.pi * d * d / 4;
      final rtm = rGas * 295 / mH; // p·v for the ideal gas, J/kg
      var m = 0.2, f = 0.02;
      for (var k = 0; k < 100; k++) {
        f = colebrook(4 * m / (math.pi * d * mu), 0.05e-3 / d);
        m = a * math.sqrt((p1 * p1 - p2 * p2) / (rtm * (f * l / d + 2 * math.log(p1 / p2))));
      }
      expect(f, closeTo(0.0202, 1e-4));
      expect(m, closeTo(0.1885, 2e-4));
      final r = solveGasPipe(input);
      expect(r.massFlow, rel(m, 1e-6));
      expect(r.f, rel(f, 1e-5));
    });

    test('ag-gaz-23: real-gas Z of hydrogen (≈ 1.014) lowers the flow by 0.7 % — not the cause', () {
      final rec = gasById('hydrogen')!;
      final zIn = gasState(rec, 295, 2.5e6, zMethod: ZMethod.pengRobinson).z;
      final zOut = gasState(rec, 295, 2.0e6, zMethod: ZMethod.pengRobinson).z;
      expect(zIn, inInclusiveRange(1.010, 1.020));
      expect(zOut, inInclusiveRange(1.008, 1.018));
      final ideal = solveGasPipe(input).massFlow;
      final real = solveGasPipe(input.copyWith(
              gas: GasFluid(molarMass: mH, viscosity: 9e-6, k: 1.41, record: rec), zMethod: ZMethod.pengRobinson))
          .massFlow;
      expect(real / ideal, closeTo(0.993, 0.002));
      expect(real, lessThan(ideal)); // moves away from 0.199
    });

    test('ag-gaz-23: the recorded results need f ≈ 0.018 (e ≈ 0.03 mm) — inconsistent source inputs', () {
      double fFor(double target) {
        var lo = 0.01, hi = 0.03;
        for (var k = 0; k < 100; k++) {
          final mid = (lo + hi) / 2;
          final m = solveGasPipe(input.copyWith(fixedFriction: mid)).massFlow;
          if (m > target) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        return (lo + hi) / 2;
      }

      expect(fFor(0.199), closeTo(0.0181, 2e-4)); // software value
      expect(fFor(0.200), closeTo(0.0179, 2e-4)); // published value
      // the recorded roughness gives 0.0202; ~0.03 mm reproduces the software value
      expect(solveGasPipe(input.copyWith(roughness: 0.03e-3)).massFlow, closeTo(0.199, 0.0006));
      // the textbook-style fixed f = 0.02 changes little (0.1894), and a 2.6 MN/m² inlet overshoots (0.209)
      expect(solveGasPipe(input.copyWith(fixedFriction: 0.02)).massFlow, closeTo(0.1894, 3e-4));
      expect(solveGasPipe(input.copyWith(p1: 2.6e6)).massFlow, closeTo(0.209, 5e-4));
    });
  });
}

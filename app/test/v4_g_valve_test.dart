// Lane gaz (v4) — control valve on the gas line (IEC 60534-2-1 gas equations: Kv, x_T, expansion factor Y,
// choked at x >= Fk*x_T) and the velocity of approach of the restriction orifice (beta = d/D).
// Expected numbers come from the hand calculations written out in each test.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/gas/gas_core.dart';

Matcher rel(num expected, double tol) => closeTo(expected, expected.abs() * tol);

void main() {
  const air = GasFluid(molarMass: mAir, viscosity: 1.81e-5, k: 1.4);

  group('valve equations, hand calculations (IEC 60534-2-1)', () {
    test('subcritical air, 7 -> 5 bar a, Kv 25, xT 0.70', () {
      // rho1 = p1*M/(R*T) = 7e5*0.0289586/(8.314463*293.15)      = 8.3167 kg/m3
      // Fk = 1.4/1.4 = 1 ; x = (7-5)/7 = 0.285714 < Fk*xT = 0.70  -> not choked
      // Y = 1 - 0.285714/(3*0.70)                                 = 0.863946
      // W = N6*Kv*Y*sqrt(x*p1*rho1), N6 = 31.6 (kg/h, bar, Kv)
      //   = 31.6*25*0.863946*sqrt(0.285714*7*8.3167)
      //   = 31.6*25*0.863946*4.078409                             = 2783.6 kg/h
      final r = valveMassFlow(pUp: 7e5, pDown: 5e5, tK: 293.15, k: 1.4, molarMass: mAir, kv: 25, xT: 0.7);
      expect(r.choked, isFalse);
      expect(r.x, closeTo(0.285714, 1e-6));
      expect(r.y, closeTo(0.863946, 1e-6));
      // N6 is published rounded (31.6); the definition of Kv gives sqrt(1000) = 31.623 (0.07 %)
      expect(r.m * 3600, rel(2783.6, 1e-3));
      expect(r.m * 3600, closeTo(math.sqrt(1000) * 25 * 0.863946 * 4.078409, 0.01));
      final kv = valveRequiredKv(
          pUp: 7e5, pDown: 5e5, tK: 293.15, k: 1.4, molarMass: mAir, massFlow: 2783.6 / 3600, xT: 0.7);
      expect(kv, rel(25, 1e-3));
    });

    test('choked natural gas, 40 -> 10 bar a, Cv 20, xT 0.72, k 1.3, Z 0.9', () {
      // rho1 = 40e5*0.0174/(0.9*8.314463*288.15)        = 32.2785 kg/m3
      // Fk = 1.3/1.4 = 0.928571 ; x_choked = 0.928571*0.72 = 0.668571
      // x = (40-10)/40 = 0.75 > 0.668571 -> choked: x = 0.668571, Y = 2/3
      // W = N6*Cv*Y*sqrt(x*p1*rho1), N6 = 27.3 (kg/h, bar, Cv)
      //   = 27.3*20*0.666667*sqrt(0.668571*40*32.2785)
      //   = 27.3*20*0.666667*29.38061                   = 10694.5 kg/h
      ({double m, bool choked, double x, double y}) at(double pDown) => valveMassFlow(
          pUp: 40e5, pDown: pDown, tK: 288.15, k: 1.3, molarMass: 0.0174, kv: 20 * kvPerCv, xT: 0.72, z: 0.9);
      final r = at(10e5);
      expect(valveFk(1.3), closeTo(0.928571, 1e-6));
      expect(valveChokedX(1.3, 0.72), closeTo(0.668571, 1e-6));
      expect(r.choked, isTrue);
      expect(r.y, closeTo(2 / 3, 1e-12));
      expect(r.m * 3600, rel(10694.5, 2.5e-3)); // N6 for Cv is rounded to 27.3 (exact 27.353, 0.19 %)
      expect(at(1e5).m, r.m); // downstream pressure no longer matters
      // continuous at the choke point, and the flow is largest there
      expect(at(40e5 * (1 - valveChokedX(1.3, 0.72) + 1e-6)).m, rel(r.m, 1e-5));
      expect(at(40e5 * (1 - 0.6)).m, lessThan(r.m));
      // required Cv at the same choked condition
      expect(
          valveRequiredKv(
                  pUp: 40e5, pDown: 10e5, tK: 288.15, k: 1.3, molarMass: 0.0174, massFlow: r.m, xT: 0.72, z: 0.9) /
              kvPerCv,
          rel(20, 1e-12));
    });

    test('US customary volumetric form: air 60 °F, 100 -> 80 psia, Cv 10, xT 0.70 -> 24139 scfh', () {
      // Q = N7*Cv*p1*Y*sqrt(x/(Gg*T1*Z1)), N7 = 1360 (scfh at 60 °F, psia, °R), Gg = 1, T1 = 519.67 °R
      // x = 0.20, Y = 1 - 0.20/(3*0.70) = 0.904762
      // Q = 1360*10*100*0.904762*sqrt(0.20/519.67) = 24139 scfh
      const psi = 6894.757293168, ft = 0.3048;
      const tK = (60 - 32) / 1.8 + 273.15;
      final m = valveMassFlow(
              pUp: 100 * psi, pDown: 80 * psi, tK: tK, k: 1.4, molarMass: mAir, kv: 10 * kvPerCv, xT: 0.7)
          .m;
      // standard volume at 60 °F, 14.696 psia: V = n*R*T/p
      final scfh = m / mAir * 8.314462618 * tK / (14.696 * psi) * 3600 / (ft * ft * ft);
      // N7 is published to 3 digits (1355...1365). The definition of Kv/Cv gives 1364: compare the constant
      // itself after the same rounding, and the flow within what that rounding allows (5/1360 = 0.37 %).
      final n7 = scfh / (10 * 100 * 0.9047619 * math.sqrt(0.20 / 519.67));
      expect((n7 / 10).round() * 10, 1360);
      expect(scfh, rel(24139, 5 / 1360));
    });

    test('small pressure drop: gas equation tends to the liquid Kv definition W = Kv*sqrt(1000*rho*dp)', () {
      final m = valveMassFlow(pUp: 5e5, pDown: 5e5 - 50, tK: 300, k: 1.4, molarMass: mAir, kv: 8, xT: 0.7).m;
      final rho = 5e5 * mAir / (8.314462618 * 300);
      expect(m * 3600, rel(8 * math.sqrt(1000 * rho * 50 / 1e5), 1e-4));
    });

    test('a very large Fk*xT never chokes before the pressure ratio reaches zero', () {
      expect(valveChokedX(5 / 3, 0.9), 1.0); // 1.0714 limited to 1
      final r = valveMassFlow(pUp: 5e5, pDown: 1e3, tK: 300, k: 5 / 3, molarMass: 0.004, kv: 5, xT: 0.9);
      expect(r.choked, isFalse);
      expect(r.m.isFinite && r.m > 0, isTrue);
    });
  });

  group('valve on the line', () {
    const base = GasPipeInput(
      unknown: GasUnknown.flow,
      gas: air,
      tK: 293.15,
      p1: 7e5,
      p2: 5e5,
      d: 0.0525,
      length: 50,
      roughness: 0.045e-3,
      restriction: GasRestriction.valve(kv: 12, xT: 0.7),
    );

    test('flow from Kv: pipe and valve carry the same flow; pressure budget closes', () {
      for (final pos in RestrictionPosition.values) {
        final i = base.copyWith(restriction: GasRestriction.valve(kv: 12, xT: 0.7, position: pos));
        final r = solveGasPipe(i);
        expect(r.ok, isTrue, reason: pos.name);
        final rs = r.restriction!;
        expect(rs.choked, isFalse);
        expect(rs.spec.isValve, isTrue);
        final v = valveMassFlow(pUp: rs.pUp, pDown: rs.pDown, tK: 293.15, k: 1.4, molarMass: mAir, kv: 12, xT: 0.7);
        expect(v.m, rel(r.massFlow, 1e-8));
        expect(rs.x, closeTo(v.x, 1e-12));
        expect(rs.y, closeTo(v.y, 1e-12));
        expect(rs.criticalRatio, closeTo(1 - 0.7, 1e-12));
        expect(r.dpFriction + r.dpFittings + r.dpElevation + r.dpRestriction, rel(r.dp, 1e-9));
      }
    });

    test('choked valve limits the line; too much flow is refused with the line limit', () {
      final i = base.copyWith(p2: 1.2e5, restriction: const GasRestriction.valve(kv: 4, xT: 0.7));
      final r = solveGasPipe(i);
      expect(r.restriction!.choked, isTrue);
      expect(r.warnings, contains(GasWarning.restrictionChoked));
      expect(r.massFlow, rel(r.restriction!.massFlowChoked, 1e-8));
      expect(solveGasPipe(i.copyWith(p2: 1.9e5)).massFlow, rel(r.massFlow, 1e-8));
      final bad = solveGasPipe(i.copyWith(unknown: GasUnknown.outletPressure, massFlow: 1.05 * r.massFlow));
      expect(bad.error, GasError.restrictionChoked);
      expect(bad.massFlowMax, rel(r.massFlow, 1e-6));
    });

    test('required Kv from flow is the inverse of flow from Kv (all equations, both positions)', () {
      for (final e in GasEquation.values) {
        for (final pos in RestrictionPosition.values) {
          final i = base.copyWith(equation: e, restriction: GasRestriction.valve(kv: 12, xT: 0.7, position: pos));
          final f = solveGasPipe(i);
          expect(f.ok, isTrue, reason: '${e.name} ${pos.name}');
          final s = solveGasPipe(i.copyWith(
              unknown: GasUnknown.restrictionSize,
              massFlow: f.massFlow,
              restriction: GasRestriction.valve(kv: 0, xT: 0.7, position: pos)));
          expect(s.ok, isTrue, reason: '${e.name} ${pos.name} ${s.error}');
          expect(solvedValue(s), rel(12, 1e-6), reason: '${e.name} ${pos.name}');
          expect(s.p1, 7e5);
          expect(s.p2, 5e5);
        }
      }
    });

    test('required Kv, choked: sized at x = Fk*xT, flagged; Kv by hand from the pipe outlet pressure', () {
      final i = base.copyWith(
          unknown: GasUnknown.restrictionSize,
          p2: pStdAtm,
          massFlow: 0.2,
          restriction: const GasRestriction.valve(kv: 1, xT: 0.6));
      final r = solveGasPipe(i);
      final pUp = solveGasPipe(i.copyWith(unknown: GasUnknown.outletPressure, clearRestriction: true)).p2;
      expect(r.restriction!.pUp, rel(pUp, 1e-12));
      expect(r.restriction!.choked, isTrue);
      expect(r.warnings, contains(GasWarning.restrictionChoked));
      // Kv = W/(sqrt(1000)*Y*sqrt(x*p1*rho1)) with x = 0.6, Y = 2/3, p1 in bar
      final rho1 = pUp * mAir / (8.314462618 * 293.15);
      final kv = 0.2 * 3600 / (math.sqrt(1000) * 2 / 3 * math.sqrt(0.6 * pUp / 1e5 * rho1));
      expect(solvedValue(r), rel(kv, 1e-9));
    });

    test('inlet pressure, outlet pressure, diameter and length round trips', () {
      for (final pos in RestrictionPosition.values) {
        final i = base.copyWith(restriction: GasRestriction.valve(kv: 12, xT: 0.7, position: pos));
        final m = solveGasPipe(i).massFlow;
        double solve(GasUnknown u) => solvedValue(solveGasPipe(i.copyWith(unknown: u, massFlow: m)));
        expect(solve(GasUnknown.inletPressure), rel(7e5, 1e-6), reason: pos.name);
        expect(solve(GasUnknown.outletPressure), rel(5e5, 1e-6), reason: pos.name);
        expect(solve(GasUnknown.diameter), rel(0.0525, 1e-5), reason: pos.name);
        expect(solve(GasUnknown.length), rel(50, 1e-4), reason: pos.name);
      }
    });

    test('errors: pipe alone needs the whole drop, missing k, bad xT, size unknown without a restriction', () {
      final s = base.copyWith(unknown: GasUnknown.restrictionSize);
      expect(solveGasPipe(s.copyWith(massFlow: 2)).ok, isFalse);
      expect(
          solveGasPipe(s.copyWith(massFlow: 0.1, gas: const GasFluid(molarMass: mAir, viscosity: 1.81e-5))).error,
          GasError.missingK);
      expect(solveGasPipe(base.copyWith(restriction: const GasRestriction.valve(kv: 5, xT: 0))).error,
          GasError.invalidInput);
      expect(solveGasPipe(base.copyWith(restriction: const GasRestriction.valve(kv: 0))).error,
          GasError.invalidInput);
      expect(solveGasPipe(s.copyWith(massFlow: 0.1, clearRestriction: true)).error, GasError.invalidInput);
    });
  });

  group('orifice with velocity of approach', () {
    const p = 3e5, t = 293.15, k = 1.4, d = 0.03, pipeD = 0.05;
    const area = math.pi * d * d / 4;

    test('hand calculation: air 3 -> 2.7 bar a, 30 mm in 50 mm, Cd 0.61', () {
      // beta = 0.6, beta^4 = 0.1296, r = 0.9, r^(2/k) = 0.860265, r^((k+1)/k) = 0.834754
      // without approach: 0.188417 kg/s
      // factor 1/sqrt(1 - 0.1296*0.860265) = 1.060886 -> 0.199889 kg/s
      double m(double beta) =>
          nozzleMassFlow(pUp: p, pDown: 0.9 * p, tK: t, k: k, molarMass: mAir, cdArea: 0.61 * area, beta: beta).m;
      expect(m(0), closeTo(0.188417, 1e-6));
      expect(m(0.6), closeTo(0.199889, 1e-6));
      expect(m(0.6) / m(0), closeTo(1.060886, 1e-6));
    });

    test('same flow as the stagnation-state nozzle: T0 = T + v^2/(2cp), p0 = p*(T0/T)^(k/(k-1))', () {
      const rs = 8.314462618 / mAir, cp = k * rs / (k - 1);
      for (final r in [0.95, 0.9, 0.7, 0.3]) {
        for (final beta in [0.3, 0.6, 0.8]) {
          final dUp = d / beta;
          final n = nozzleMassFlow(pUp: p, pDown: r * p, tK: t, k: k, molarMass: mAir, cdArea: area, beta: beta);
          final v1 = n.m / (p / (rs * t) * math.pi * dUp * dUp / 4);
          final t0 = t + v1 * v1 / (2 * cp);
          final p0 = p * math.pow(t0 / t, k / (k - 1));
          final s = nozzleMassFlow(pUp: p0, pDown: r * p, tK: t0, k: k, molarMass: mAir, cdArea: area);
          expect(n.m, rel(s.m, 1e-9), reason: 'r $r beta $beta');
          expect(n.choked, s.choked, reason: 'r $r beta $beta');
        }
      }
    });

    test('limits: beta 0 is the old nozzle; small drop gives E = 1/sqrt(1 - beta^4); continuous at choking', () {
      expect(criticalPressureRatioApproach(k, 0), criticalPressureRatio(k));
      double m(double r, double beta) =>
          nozzleMassFlow(pUp: p, pDown: r * p, tK: t, k: k, molarMass: mAir, cdArea: area, beta: beta).m;
      expect(m(0.99999, 0.7) / m(0.99999, 0), closeTo(1 / math.sqrt(1 - math.pow(0.7, 4)), 1e-5));
      final rc = criticalPressureRatioApproach(k, 0.7);
      expect(rc, greaterThan(criticalPressureRatio(k)));
      expect(m(rc * (1 + 1e-9), 0.7), rel(m(rc * 0.5, 0.7), 1e-7));
    });

    const line = GasPipeInput(
      unknown: GasUnknown.flow,
      gas: air,
      tK: t,
      p1: 6e5,
      p2: 5e5,
      d: pipeD,
      length: 40,
      roughness: 0.045e-3,
      restriction: GasRestriction(d: d, cd: 0.61, approach: true),
    );

    test('on the line: beta from the pipe bore, more flow than without; round trips incl. diameter and bore', () {
      for (final pos in RestrictionPosition.values) {
        for (final p2 in [5e5, 2.2e5]) {
          final i = line.copyWith(p2: p2, restriction: GasRestriction(d: d, cd: 0.61, position: pos, approach: true));
          final tag = '${pos.name} $p2';
          final r = solveGasPipe(i);
          expect(r.ok, isTrue, reason: '$tag ${r.error}');
          expect(r.restriction!.beta, closeTo(0.6, 1e-12), reason: tag);
          final off = solveGasPipe(i.copyWith(restriction: GasRestriction(d: d, cd: 0.61, position: pos)));
          expect(off.restriction!.beta, 0);
          expect(r.massFlow, greaterThan(off.massFlow), reason: tag);
          double solve(GasUnknown u) => solvedValue(solveGasPipe(i.copyWith(unknown: u, massFlow: r.massFlow)));
          expect(solve(GasUnknown.restrictionSize), rel(d, 1e-5), reason: tag);
          if (!r.restriction!.choked) {
            expect(solve(GasUnknown.inletPressure), rel(6e5, 1e-5), reason: tag);
            expect(solve(GasUnknown.diameter), rel(pipeD, 1e-5), reason: tag);
            expect(solve(GasUnknown.outletPressure), rel(p2, 1e-5), reason: tag);
            expect(solve(GasUnknown.length), rel(40, 1e-3), reason: tag);
          }
        }
      }
    });

    test('choked orifice at the supply: the diameter search returns a pipe that passes the flow', () {
      final i = line.copyWith(
          p2: 2.5e5,
          length: 5,
          d: 0.04,
          restriction:
              const GasRestriction(d: 0.024, cd: 0.61, position: RestrictionPosition.inlet, approach: true));
      final f = solveGasPipe(i);
      expect(f.ok, isTrue, reason: '${f.error}');
      expect(f.restriction!.choked, isTrue);
      final s = solveGasPipe(i.copyWith(unknown: GasUnknown.diameter, massFlow: f.massFlow));
      expect(s.ok, isTrue, reason: '${s.error}');
      expect(s.d, greaterThan(0.024));
      expect(s.d, lessThanOrEqualTo(0.04 * (1 + 1e-6)));
      // the pipe found really passes the flow
      final back = solveGasPipe(i.copyWith(d: s.d * (1 + 1e-6)));
      expect(back.ok, isTrue, reason: '${back.error}');
      expect(back.massFlow, greaterThanOrEqualTo(f.massFlow * (1 - 1e-5)));
    });

    test('bore >= pipe bore is refused with approach velocity, beta > 0.75 is flagged; old behaviour without', () {
      GasPipeResult at(double bore, bool approach) =>
          solveGasPipe(line.copyWith(restriction: GasRestriction(d: bore, cd: 0.61, approach: approach)));
      expect(at(0.05, true).error, GasError.restrictionBore);
      expect(at(0.05, false).ok, isTrue);
      expect(at(0.04, true).warnings, contains(GasWarning.restrictionBeta));
      expect(at(0.04, true).warnings, isNot(contains(GasWarning.restrictionLargeBore)));
      expect(at(0.04, false).warnings, contains(GasWarning.restrictionLargeBore));
      expect(at(0.03, true).warnings, isNot(contains(GasWarning.restrictionBeta)));
    });

    test('required bore without approach velocity: closed form round trip', () {
      final i = line.copyWith(restriction: const GasRestriction(d: 0.025, cd: 0.7));
      final m = solveGasPipe(i).massFlow;
      final s = solveGasPipe(i.copyWith(
          unknown: GasUnknown.restrictionSize, massFlow: m, restriction: const GasRestriction(d: 0, cd: 0.7)));
      expect(solvedValue(s), rel(0.025, 1e-7));
    });
  });
}

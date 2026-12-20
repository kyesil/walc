// Lane gaz (v3) — valve/orifice restriction on the gas line: choked flow through a restriction (F08-12),
// checked against the textbook isentropic nozzle relations (critical pressure ratio, critical mass flux
// constant 0.6847 for k = 1.4, Mach-number form of the subcritical flux), then in series with the pipe.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/gas/gas_core.dart';

Matcher rel(num expected, double tol) => closeTo(expected, expected.abs() * tol);

/// Isentropic mass flux from the Mach-number relations (independent of the pressure-ratio form used by
/// the code): Ma from p/p0 = (1 + (k−1)/2·Ma²)^(−k/(k−1)), G = p0·Ma·sqrt(k/(R_s·T0))·(1 + (k−1)/2·Ma²)^(−(k+1)/(2(k−1))).
double fluxFromMach(double p0, double r, double k, double rs, double t0) {
  final ma = math.sqrt(2 / (k - 1) * (math.pow(r, -(k - 1) / k) - 1));
  return p0 * ma * math.sqrt(k / (rs * t0)) * math.pow(1 + (k - 1) / 2 * ma * ma, -(k + 1) / (2 * (k - 1)));
}

void main() {
  final air = GasFluid(molarMass: mAir, viscosity: 1.81e-5, k: 1.4);
  final rsAir = rGas / mAir;

  group('isentropic nozzle relations (F08-12)', () {
    test('critical pressure ratio: k 1.4 -> 0.5283, 1.3 -> 0.5457, 1.667 -> 0.4871 (textbook tables)', () {
      expect(criticalPressureRatio(1.4), closeTo(0.52828, 1e-5));
      expect(criticalPressureRatio(1.3), closeTo(0.54573, 1e-5));
      expect(criticalPressureRatio(5 / 3), closeTo(0.48714, 1e-5));
    });

    test('critical mass flux, k 1.4: G* = 0.6847·p0/sqrt(R_s·T0)', () {
      const p0 = 5e5, t0 = 293.15, d = 0.01;
      final a = math.pi * d * d / 4;
      final m = nozzleChokedMassFlow(pUp: p0, tK: t0, k: 1.4, molarMass: mAir, cdArea: a);
      expect(m / a / (p0 / math.sqrt(rsAir * t0)), closeTo(0.6847, 1e-4));
      // same through the general function below the critical ratio, any downstream pressure
      for (final pd in [0.0, 1e5, 2.6e5]) {
        final r = nozzleMassFlow(pUp: p0, pDown: pd, tK: t0, k: 1.4, molarMass: mAir, cdArea: a);
        expect(r.choked, isTrue);
        expect(r.m, closeTo(m, 1e-15));
      }
    });

    test('subcritical flux equals the Mach-number form (k 1.4 and 1.3, r 0.6…0.99)', () {
      const p0 = 3e5, t0 = 300.0;
      for (final k in [1.4, 1.3]) {
        for (final r in [0.6, 0.7, 0.8, 0.9, 0.95, 0.99]) {
          final n = nozzleMassFlow(pUp: p0, pDown: r * p0, tK: t0, k: k, molarMass: mAir, cdArea: 1);
          expect(n.choked, isFalse, reason: 'k $k r $r');
          expect(n.m, rel(fluxFromMach(p0, r, k, rsAir, t0), 1e-10), reason: 'k $k r $r');
        }
      }
    });

    test('flux is continuous at r* and largest there; Cd and Z scale it', () {
      const p0 = 4e5, t0 = 290.0, k = 1.3;
      final rc = criticalPressureRatio(k);
      double m(double r, {double cd = 1, double z = 1}) =>
          nozzleMassFlow(pUp: p0, pDown: r * p0, tK: t0, k: k, molarMass: 0.017, cdArea: cd, z: z).m;
      expect(m(rc * (1 + 1e-9)), rel(m(rc), 1e-8));
      expect(m(rc + 0.02), lessThan(m(rc)));
      expect(m(1), 0);
      expect(m(0.8, cd: 0.61), closeTo(0.61 * m(0.8), 1e-12));
      expect(m(0.3, z: 0.9), rel(m(0.3) / math.sqrt(0.9), 1e-12));
    });
  });

  group('restriction on the line', () {
    // air at 20 °C, 6 bar a supply, 50 m of 52.5 mm steel pipe, 10 mm orifice Cd 0.61 at the outlet
    final base = GasPipeInput(
      equation: GasEquation.general,
      unknown: GasUnknown.flow,
      gas: air,
      tK: 293.15,
      p1: 6e5,
      p2: pStdAtm,
      d: 0.0525,
      length: 50,
      roughness: 0.045e-3,
      restriction: const GasRestriction(d: 0.01, cd: 0.61),
    );

    test('flow: choked orifice limits the flow to the critical flow at the pipe outlet pressure', () {
      final r = solveGasPipe(base);
      expect(r.ok, isTrue);
      final rs = r.restriction!;
      expect(rs.choked, isTrue);
      expect(r.warnings, contains(GasWarning.restrictionChoked));
      expect(r.pipeP1, 6e5);
      expect(r.pipeP2, rs.pUp);
      expect(r.p2, pStdAtm);
      expect(rs.pDown / rs.pUp, lessThan(criticalPressureRatio(1.4)));
      // mass flow = critical flow of the orifice at its upstream pressure
      final mStar = nozzleChokedMassFlow(
          pUp: rs.pUp, tK: 293.15, k: 1.4, molarMass: mAir, cdArea: 0.61 * math.pi * 0.01 * 0.01 / 4);
      expect(r.massFlow, rel(mStar, 1e-9));
      expect(rs.massFlowChoked, rel(mStar, 1e-12));
      // the pipe alone carries the same flow between p1 and the orifice upstream pressure
      final pipe = solveGasPipe(base.copyWith(clearRestriction: true, p2: rs.pUp));
      expect(pipe.massFlow, rel(r.massFlow, 1e-8));
      // pressure budget: pipe + restriction = total
      expect(r.dpFriction + r.dpFittings + r.dpElevation + r.dpRestriction, rel(r.dp, 1e-9));
      // downstream pressure no longer matters while choked
      final r2 = solveGasPipe(base.copyWith(p2: 2.5e5));
      expect(r2.restriction!.choked, isTrue);
      expect(r2.massFlow, rel(r.massFlow, 1e-9));
    });

    test('flow: high back pressure -> subcritical, less flow, no choke flag', () {
      final r = solveGasPipe(base.copyWith(p2: 5.5e5));
      expect(r.ok, isTrue);
      expect(r.restriction!.choked, isFalse);
      expect(r.warnings, isNot(contains(GasWarning.restrictionChoked)));
      expect(r.massFlow, lessThan(solveGasPipe(base).massFlow));
      final n = nozzleMassFlow(
          pUp: r.restriction!.pUp,
          pDown: 5.5e5,
          tK: 293.15,
          k: 1.4,
          molarMass: mAir,
          cdArea: 0.61 * math.pi * 0.01 * 0.01 / 4);
      expect(n.m, rel(r.massFlow, 1e-8));
    });

    test('outlet pressure: round trip, and too much flow -> restrictionChoked with the line limit', () {
      final lim = solveGasPipe(base).massFlow;
      final r = solveGasPipe(base.copyWith(unknown: GasUnknown.outletPressure, massFlow: 0.5 * lim));
      expect(r.ok, isTrue);
      expect(r.restriction!.choked, isFalse);
      final back = solveGasPipe(base.copyWith(p2: r.p2));
      expect(back.massFlow, rel(0.5 * lim, 1e-7));
      final bad = solveGasPipe(base.copyWith(unknown: GasUnknown.outletPressure, massFlow: 1.05 * lim));
      expect(bad.error, GasError.restrictionChoked);
      expect(bad.massFlowMax, rel(lim, 1e-6));
    });

    test('inlet pressure, diameter and length round trips (outlet and inlet positions)', () {
      for (final pos in RestrictionPosition.values) {
        // inlet bore large enough to stay subcritical (a choked inlet valve makes the pipe size non-unique)
        final bore = pos == RestrictionPosition.inlet ? 0.02 : 0.012;
        final b = base.copyWith(restriction: GasRestriction(d: bore, cd: 0.7, position: pos), p2: 3e5);
        final f = solveGasPipe(b);
        expect(f.ok, isTrue, reason: pos.name);
        if (pos == RestrictionPosition.inlet) expect(f.restriction!.choked, isFalse);
        final m = f.massFlow;
        final pin = solveGasPipe(b.copyWith(unknown: GasUnknown.inletPressure, massFlow: m));
        expect(pin.p1, rel(6e5, 1e-6), reason: pos.name);
        final dd = solveGasPipe(b.copyWith(unknown: GasUnknown.diameter, massFlow: m));
        expect(dd.d, rel(0.0525, 1e-5), reason: pos.name);
        final ll = solveGasPipe(b.copyWith(unknown: GasUnknown.length, massFlow: m));
        expect(ll.length, rel(50, 1e-4), reason: pos.name);
        final p2 = solveGasPipe(b.copyWith(unknown: GasUnknown.outletPressure, massFlow: m));
        if (f.restriction!.choked) {
          // choked: every downstream pressure ≤ r*·p_up passes this flow; the highest one is reported
          expect(p2.restriction!.choked, isTrue);
          expect(p2.p2, rel(criticalPressureRatio(1.4) * p2.restriction!.pUp, 1e-6), reason: pos.name);
          expect(p2.p2, greaterThanOrEqualTo(3e5));
        } else {
          expect(p2.p2, rel(3e5, 1e-6), reason: pos.name);
        }
      }
    });

    test('inlet position: choked valve at the supply gives critical flow at p1', () {
      final b = base.copyWith(restriction: const GasRestriction(d: 0.006, cd: 0.8, position: RestrictionPosition.inlet));
      final r = solveGasPipe(b);
      expect(r.restriction!.choked, isTrue);
      expect(r.restriction!.pUp, 6e5);
      expect(r.pipeP1, r.restriction!.pDown);
      expect(r.massFlow,
          rel(nozzleChokedMassFlow(pUp: 6e5, tK: 293.15, k: 1.4, molarMass: mAir, cdArea: 0.8 * math.pi * 36e-6 / 4), 1e-8));
    });

    test('inlet position, choked: diameter is the minimum one (pipe inlet at r*·p1), flagged', () {
      final b = base.copyWith(
          restriction: const GasRestriction(d: 0.012, cd: 0.7, position: RestrictionPosition.inlet), p2: 3e5);
      final f = solveGasPipe(b);
      expect(f.restriction!.choked, isTrue);
      final dd = solveGasPipe(b.copyWith(unknown: GasUnknown.diameter, massFlow: f.massFlow));
      expect(dd.ok, isTrue);
      expect(dd.d, lessThan(0.0525)); // any larger pipe passes the same choked flow
      expect(dd.pipeP1, rel(criticalPressureRatio(1.4) * 6e5, 1e-9));
      expect(dd.warnings, contains(GasWarning.restrictionChoked));
      final more = solveGasPipe(b.copyWith(unknown: GasUnknown.diameter, massFlow: 1.01 * f.massFlow));
      expect(more.error, GasError.restrictionChoked);
      expect(more.massFlowMax, rel(f.massFlow, 1e-9));
    });

    test('Complete isothermal equation with a restriction solves; large bore is flagged', () {
      final r = solveGasPipe(base.copyWith(equation: GasEquation.complete));
      expect(r.ok, isTrue);
      expect(r.restriction!.choked, isTrue);
      final big = solveGasPipe(base.copyWith(restriction: const GasRestriction(d: 0.045, cd: 0.95), p2: 5e5));
      expect(big.warnings, contains(GasWarning.restrictionLargeBore));
    });

    test('missing k -> missingK; invalid bore -> invalidInput; no restriction -> plain pipe unchanged', () {
      final noK = GasFluid(molarMass: mAir, viscosity: 1.81e-5);
      expect(solveGasPipe(base.copyWith(gas: noK)).error, GasError.missingK);
      expect(solveGasPipe(base.copyWith(restriction: const GasRestriction(d: 0))).error, GasError.invalidInput);
      final plain = solveGasPipe(base.copyWith(clearRestriction: true, p2: 5e5));
      expect(plain.restriction, isNull);
      expect(plain.pipeP2, plain.p2);
      expect(plain.dpRestriction, 0);
    });
  });
}

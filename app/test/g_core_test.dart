// Lane G — gas core validation. Case ids refer to an internal list of published cases (not in the repository)
// (ag-gaz-*, tb-gaz-*), research 03-formuller-katsayilar/08 examples (F08-x, "E08") and
// worked examples. Each test states the reference value(s) and the reason for
// its tolerance. "pub" = published (textbook) value, "sw" = value of the reviewed software.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/gas/gas_core.dart';

double f2k(double f) => (f - 32) / 1.8 + 273.15;
double psia(double v) => v * psiPa;
double psig(double v) => v * psiPa + 14.696 * psiPa;
double toPsig(double pa) => pa / psiPa - 14.696;
const lbft3 = 16.01846337; // kg/m³ per lb/ft³
final ft3 = math.pow(ftM, 3).toDouble();

/// Relative closeness.
Matcher rel(num expected, double tol) => closeTo(expected, expected.abs() * tol);

GasFluid fluidSg(double sg, {double muCp = 0.0119, double? k = 1.3}) =>
    GasFluid(molarMass: sg * mAir, viscosity: muCp * 1e-3, k: k);

/// Fluid whose molar mass is implied by a density [rho] (kg/m³) at [tK], [pPa] (ideal gas).
GasFluid fluidRho(double rho, double tK, double pPa, {required double muCp, double? k = 1.4}) =>
    GasFluid(molarMass: rho * rGas * tK / pPa, viscosity: muCp * 1e-3, k: k);

double mmscfdToKgs(double q, GasFluid g, StdCondition b) =>
    stdFlowToMass(q * 1e6 * ft3 / 86400, g.molarMass, b);
double kgsToMmscfd(double m, GasFluid g, StdCondition b) =>
    massToStdFlow(m, g.molarMass, b) * 86400 / ft3 / 1e6;

void main() {
  final b60 = stdConditionById('60F');
  final b15 = stdConditionById('15C');
  final b68 = stdConditionById('68F');

  group('helpers (research 08 examples, E08)', () {
    test('F08-2 average pressure: 1000 / 968.35 psia -> 984.26 psia', () {
      expect(averagePressure(psia(1000), psia(968.35)) / psiPa, closeTo(984.26, 0.01));
    });
    test('F08-4 AGA: Re 1e7, D 288 mm, e 0.02 mm, Df 0.96 -> f 0.011190', () {
      final a = agaFriction(1e7, 288, 0.02, 0.96);
      expect(a.fr, closeTo(18.906, 0.001));
      expect(a.ft, closeTo(22.028, 0.001));
      expect(a.fp, closeTo(21.147, 0.001));
      expect(a.f, closeTo(0.011190, 2e-6));
    });
    test('F08-9 s parameter: G 0.6, dH 50 m, 293.15 K, Z 0.9 -> s 0.007778, Le/L 1.0039', () {
      final s = elevationS(0.6, 50, 293.15, 0.9);
      expect(s, closeTo(0.0077776, 1e-6));
      expect(sEquivalentLength(1, s), closeTo(1.0039, 1e-4));
    });
    test('F08-10 transmission factor F = 2/sqrt(f) and inverse', () {
      expect(transmissionFactor(0.01), closeTo(20, 1e-12));
      expect(frictionFromTransmission(20), closeTo(0.01, 1e-15));
    });
    test('F08-11 speed of sound, air 20 °C: 343.3 (adiabatic) / 290.1 m/s (isothermal)', () {
      // E08 used M_air 28.9647 g/mol; with our 28.9586 the speeds differ by 0.01 %.
      expect(sonicSpeed(1.4, 1, 293.15, mAir), closeTo(343.3, 0.1));
      expect(sonicSpeedIsothermal(1, 293.15, mAir), closeTo(290.1, 0.1));
    });
    test('F08-12 critical pressure ratio: k 1.4 -> 0.5283, k 1.3 -> 0.5457', () {
      expect(criticalPressureRatio(1.4), closeTo(0.52828, 1e-5));
      expect(criticalPressureRatio(1.3), closeTo(0.54573, 1e-5));
    });
    test('F08-13 limiting lengths, Ma 0.3, k 1.4: isothermal 4.865, Fanno 5.299', () {
      expect(isothermalFlMaxOverD(0.3, 1.4), closeTo(4.86503, 1e-4));
      expect(fannoFlStarOverD(0.3, 1.4), closeTo(5.29925, 1e-4));
    });
    test('F08-15 densities and standard flow (E08)', () {
      // air 20 °C, 1 atm ideal density 1.203847 (product screen), Z 0.999628 -> 1.204295.
      // 4e-6: the product's implied M is 28.9587 g/mol, ours 28.9586 (reference air EOS value).
      expect(gasDensity(101325, 293.15, mAir), closeTo(1.203847, 4e-6));
      expect(gasDensity(101325, 293.15, mAir, z: 0.999628), closeTo(1.204295, 4e-6));
      // 1.2047 kg/m³ air compressed to 6 bar g -> 8.3384; 10 m³/s free air -> 1.445 m³/s
      expect(compressedDensity(1.2047, 6e5), closeTo(8.3384, 1e-4));
      expect(compressedFlow(10, 6e5), closeTo(1.4448, 1e-4));
      // G 0.6, 15 °C, 101.325 kPa -> rho_b 0.7348; 1000 SCMH -> 0.2041 kg/s
      expect(stdDensity(0.6 * mAir, b15), closeTo(0.73484, 1e-5));
      expect(stdFlowToMass(1000 / 3600, 0.6 * mAir, b15), closeTo(0.20412, 1e-5));
      // AG-226 specific-gravity helper round trip
      final rho = densityFromSg(0.6, 293.15, 101325);
      expect(sgFromDensity(rho, 293.15, 101325), closeTo(0.6, 1e-12));
    });
    test('standard conditions: 7 rows, 25 °C row is 101.325 kPa a (research 13 B-8)', () {
      expect(stdConditions.length, 7);
      expect(stdConditionById('25C').pPa, 101325);
      expect(stdConditionById('nope').id, '15C');
      // Nm³/h is pinned to 0 °C / 101.325 kPa a
      expect(stdFlowUnitById('Nm3h').fixedBaseId, '0C');
      expect(stdFlowUnitById('MMSCFD').factor, closeTo(1e6 * ft3 / 86400, 1e-9));
    });
    test('F04-2 / TB-056 fitting equivalent length: K 0.75, D 0.1, f 0.02 -> 3.75 m', () {
      expect(fittingEquivalentLength(0.75, 0.1, 0.02), closeTo(3.75, 1e-12));
    });
  });

  group('compressibility (F08-16, E08/E09)', () {
    test('G 0.6, 80 °F, 984.2 psia: CNGA 0.8777, DAK 0.8737, Papay 0.8715', () {
      final t = f2k(80);
      final p = psia(984.2);
      expect(zCnga(p, t, 0.6), closeTo(0.8777, 2e-4));
      final pc = suttonPseudoCritical(0.6);
      expect(pc.tK * 1.8, closeTo(352.26, 0.01));
      expect(pc.pPa / psiPa, closeTo(676.904, 0.001));
      expect(zDak(t / pc.tK, p / pc.pPa), closeTo(0.8737, 2e-4));
      expect(zPapay(t / pc.tK, p / pc.pPa), closeTo(0.8715, 2e-4));
    });
  });

  group('gas data calculator (AG-111, TB-046, MB-060)', () {
    test('air 20 °C, 0 bar g: rho 1.203847, Z 0.999628, real 1.204295, mu 0.018206 cP, k 1.401968', () {
      final s = gasState(gasById('air')!, 293.15, 101325);
      // 4e-6 on densities: product's implied M_air 28.9587 g/mol vs ours 28.9586
      expect(s.rhoIdeal, closeTo(1.203847, 4e-6));
      // Z: Peng-Robinson + second-virial correction fitted to this very table value -> exact
      expect(s.z, closeTo(0.999628, 1e-7));
      expect(s.rhoReal, closeTo(1.204295, 4e-6));
      expect(s.viscosity * 1e3, closeTo(0.018206, 1e-6));
      expect(s.k, closeTo(1.401968, 2e-5));
    });
    test('methane 15 °C, 4.15 bar g (video-50): rho 3.457421 / 3.492619, Z 0.989922, k 1.323002', () {
      final s = gasState(gasById('methane')!, 288.15, 4.15e5 + 101325);
      // our methane M = 16.0428 g/mol (table) vs the product's implied 16.0428 -> 1e-5 relative
      expect(s.rhoIdeal, rel(3.457421, 1e-4));
      // Z: virial-corrected Peng-Robinson; product uses a reference EOS -> 3e-4 absolute
      expect(s.z, closeTo(0.989922, 3e-4));
      expect(s.rhoReal, rel(3.492619, 5e-4));
      // k: 1-atm table value + PR residual pressure correction; 0.2 % (different EOS)
      expect(s.k, rel(1.323002, 2e-3));
      // viscosity: reference table 0.01087 cP at 15 °C vs product 0.010801 (different correlation) -> 1 %
      expect(s.viscosity * 1e3, rel(0.010801, 0.01));
    });
    test('table gases: Z at 1 atm reproduces the reference column (gazlar-ek.csv)', () {
      for (final g in gasTable) {
        for (var j = 0; j < g.zTempsC.length; j++) {
          final s = gasState(g, g.zTempsC[j] + 273.15, 101325);
          expect(s.z, closeTo(g.zRef[j], 1e-7), reason: g.id);
        }
      }
    });
    test('every listed gas gives finite, positive properties at 20 °C, 5 bar a', () {
      expect(gasTable.length, 31); // 28 pure gases (TB-047) + 3 natural gases (TB-042)
      for (final g in gasTable) {
        final s = gasState(g, 293.15, 5e5);
        expect(s.z > 0.8 && s.z < 1.01, isTrue, reason: '${g.id} Z ${s.z}');
        expect(s.viscosity > 1e-6 && s.viscosity < 5e-5, isTrue, reason: g.id);
        expect(s.k > 1.0 && s.k < 1.75, isTrue, reason: '${g.id} k ${s.k}');
        expect(s.sonic > 50, isTrue, reason: g.id);
      }
    });
    test('natural gas viscosity (CKB, general knowledge): G 0.6, 60 °F ≈ 0.0105 cP', () {
      expect(naturalGasViscosity(0.6, f2k(60)) * 1e3, closeTo(0.01050, 5e-5));
    });
  });

  group('validation: General isothermal (F08-1)', () {
    test('ag-gaz-03 General: 192.98 MMSCFD (pub = sw)', () {
      final g = fluidSg(0.59);
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.flow, gas: g, tK: f2k(75), p1: psia(1200), p2: psia(750),
          d: 12.25 * inchM, length: 15 * mileM, roughness: 700e-6 * inchM,
          zMethod: ZMethod.fixed, zFixed: 0.94, base: b60));
      // ours 193.06: same Re 1.569e7 and f 0.010986 as E08; 0.04 % from the coefficient's M_air
      expect(kgsToMmscfd(r.massFlow, g, b60), rel(192.98, 1e-3));
      expect(r.f, closeTo(0.010986, 2e-6));
    });
    test('ag-gaz-15 / tb-gaz-basinc-05: inlet 5.077 MPa a (pub), 5.078 (sw)', () {
      final g = fluidSg(0.65);
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.inletPressure, gas: g, tK: 293.15, p2: 4e6,
          massFlow: stdFlowToMass(5e6 / 86400, g.molarMass, b15), d: 0.476, length: 60000,
          roughness: 0.015e-3, zMethod: ZMethod.fixed, zFixed: 0.88, base: b15));
      expect(r.p1 / 1e6, closeTo(5.077, 0.002));
    });
    test('ag-gaz-18 A / tb-gaz-basinc-07: inlet 985.66 psig (pub), 985.62 (sw), CNGA Z 0.8662', () {
      final g = fluidSg(0.6, muCp: 0.01191);
      final i = GasPipeInput(
          unknown: GasUnknown.inletPressure, gas: g, tK: f2k(60), p2: psig(870),
          massFlow: mmscfdToKgs(100, g, b60), d: 15.5 * inchM, length: 50 * mileM,
          roughness: 0.0007 * inchM, zMethod: ZMethod.cnga, base: b60);
      final r = solveGasPipe(i);
      expect(toPsig(r.p1), closeTo(985.62, 0.5));
      expect(r.zAvg, closeTo(0.8662, 3e-4));
      // ag-gaz-18 B: inlet 100 ft, outlet 450 ft. Average-density method (product) -> sw 992.71;
      // s-parameter method (textbook) -> pub 993.64. Product modelled 3 pipes, we one: 0.5 psi.
      final rb = solveGasPipe(i.copyWith(z1: 100 * ftM, z2: 450 * ftM));
      expect(toPsig(rb.p1), closeTo(992.71, 0.5));
      expect(rb.dpElevation > 0, isTrue);
      final rs = solveGasPipe(
          i.copyWith(z1: 100 * ftM, z2: 450 * ftM, elevation: ElevationMethod.sParameter));
      expect(toPsig(rs.p1), closeTo(993.64, 0.5));
    });
    test('ag-gaz-21: air, f 0.02 fixed -> outlet 94.18 psia, dp 20.52 psi (pub)', () {
      final g = fluidRho(0.0736 * lbft3, f2k(80), psia(14.696), muCp: 0.0185);
      final p1 = psig(100);
      final rho1 = gasDensity(p1, f2k(80), g.molarMass);
      final m = rho1 * 50 * ftM * math.pi * math.pow(2 * inchM, 2) / 4;
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.outletPressure, gas: g, tK: f2k(80), p1: p1, massFlow: m,
          d: 2 * inchM, length: 1000 * ftM, fixedFriction: 0.02));
      // 0.1 psi (0.5 % of dp): textbook rounds the inlet velocity/density chain
      expect(r.p2 / psiPa, closeTo(94.18, 0.15));
      expect(r.dp / psiPa, closeTo(20.52, 0.15));
    });
    test('ag-gaz-25: compressed air 7 bar g, 100 m Sch 40 (sw dp in bar)', () {
      final p1 = 7e5 + 101325;
      final g = fluidRho(9.685785, 288.15, p1, muCp: 0.018069);
      final rhoStd = 9.685785 * 101325 / p1;
      const cases = [
        (1.049, 0.8, 0.0439),
        (1.610, 10.0, 0.6673),
        (2.067, 20.0, 0.7180),
        (2.469, 32.0, 0.7226),
        (3.068, 30.0, 0.2004),
      ];
      for (final c in cases) {
        final r = solveGasPipe(GasPipeInput(
            unknown: GasUnknown.outletPressure, gas: g, tK: 288.15, p1: p1,
            massFlow: c.$2 / 60 * rhoStd, d: c.$1 * inchM, length: 100, roughness: 0.046e-3));
        // 0.5 %: Sch 40 inner diameters taken from the standard to 3 decimals of an inch
        expect(r.dp / 1e5, rel(c.$3, 0.005), reason: 'ID ${c.$1} in');
      }
    });
    test('ag-gaz-26: compressed air 100 psig, 100 ft Sch 40 (sw dp in psi)', () {
      final p1 = psig(100);
      final t = f2k(60);
      final g = fluidRho(0.595574 * lbft3, t, p1, muCp: 0.018095);
      // The record names 60 °F as standard, but the software's free-air flows match a 68 °F basis
      // (60 °F gives a uniform +3 % dp on all five rows; 68 °F matches to 0.3 %).
      final rhoFree = stdDensity(g.molarMass, b68);
      const cases = [
        (4.026, 650.0, 0.0832),
        (6.065, 14000.0, 4.2228),
        (7.981, 16000.0, 1.3122),
        (10.020, 24000.0, 0.9029),
        (11.938, 28000.0, 0.4957),
      ];
      for (final c in cases) {
        final r = solveGasPipe(GasPipeInput(
            unknown: GasUnknown.outletPressure, gas: g, tK: t, p1: p1,
            massFlow: c.$2 * ft3 / 60 * rhoFree, d: c.$1 * inchM, length: 100 * ftM,
            roughness: 0.001811 * inchM));
        expect(r.dp / psiPa, rel(c.$3, 0.006), reason: 'ID ${c.$1} in');
      }
    });
    test('ag-gaz-27: CO2, 160 -> 150 psig, 120 ft, 6 in: 25.5278 lb/s (sw), 25.3 (pub)', () {
      final t = f2k(100);
      final g = fluidRho(1.244 * lbft3, t, psig(155), muCp: 0.0155, k: 1.29);
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.flow, gas: g, tK: t, p1: psig(160), p2: psig(150), d: 6 * inchM,
          length: 120 * ftM, roughness: 0.024 * inchM));
      // The record's "0.0024 in" software roughness is a typo for 0.024 in (= published 0.002 ft):
      // only 0.024 in reproduces the software's f 0.0284 and Re 6.24e6.
      expect(r.massFlow / lbKg, rel(25.5278, 2e-3));
      expect(r.f, closeTo(0.0284, 2e-4));
      expect(r.re, rel(6241276, 2e-3));
    });
    test('tb-gaz-cap-04: free air 150 CFM at 100 psig, 5 psi/100 ft -> ID 1.056 in (sw), 1.049 (pub)', () {
      final t = f2k(80);
      final p1 = psig(100);
      final g = fluidRho(0.574 * lbft3, t, p1, muCp: 0.017141);
      final m = 150 * ft3 / 60 * stdDensity(g.molarMass, b60);
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.diameter, gas: g, tK: t, p1: p1, p2: p1 - 5 * psiPa, massFlow: m,
          length: 100 * ftM, roughness: 0.0018 * inchM));
      expect(r.d / inchM, closeTo(1.056, 0.002));
    });
    test('tb-gaz-uzunluk-01: air 2.0394 kg/s, 483 -> 448 kPa a, D 150 mm -> L 171.25 m (sw)', () {
      final g = GasFluid(molarMass: mAir, viscosity: 0.018e-3, k: 1.4);
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.length, gas: g, tK: 293.15, p1: 483e3, p2: 448e3, massFlow: 2.0394,
          d: 0.15, roughness: 0.4e-3));
      // pub 173 m uses a chart f 0.025; ours f 0.02548 like the software (0.02545)
      expect(r.length, rel(171.25, 2e-3));
      expect(r.re, rel(961736, 2e-3));
      expect(r.f, closeTo(0.02545, 1e-4));
    });
    test('tb-gaz-uzunluk-02: 900 MMSCFD, 1400 -> 600 psig, NPS 30 -> 111.996 mi (sw), 112.31 (pub F=20)', () {
      final g = fluidSg(0.6);
      final i = GasPipeInput(
          unknown: GasUnknown.length, gas: g, tK: f2k(80), p1: psig(1400), p2: psig(600),
          massFlow: mmscfdToKgs(900, g, b60), d: 29 * inchM, roughness: 0.001 * inchM,
          zMethod: ZMethod.fixed, zFixed: 0.85, base: b60);
      // viscosity not given: 0.0119 cP assumed -> 0.15 %
      expect(solveGasPipe(i).length / mileM, rel(111.996, 2e-3));
      expect(solveGasPipe(i.copyWith(fixedFriction: 0.01)).length / mileM, rel(112.31, 1e-3));
    });
    test('tb-gaz-uzunluk-03: 1300 SCFM air at 100 psig, dp 0.103 psi, 5 in Sch 40 -> 99.66 ft (sw)', () {
      final g = GasFluid(molarMass: mAir, viscosity: 0.018e-3, k: 1.4);
      final p1 = psig(100);
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.length, gas: g, tK: f2k(60), p1: p1, p2: p1 - 0.103 * psiPa,
          massFlow: stdFlowToMass(1300 * ft3 / 60, mAir, b60), d: 5.047 * inchM,
          roughness: 0.001811 * inchM));
      expect(r.length / ftM, rel(99.66, 2e-3));
    });
    test('video-67 / TB-024: methane, 5 elbows K 3.65, 0.02 bar g, 1.5 mbar -> 5.238386 SCMH', () {
      final g = fluidRho(0.667, 293.15, 101325, muCp: 0.011, k: 1.31);
      final p1 = 0.02e5 + 101325;
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.flow, gas: g, tK: 293.15, p1: p1, p2: p1 - 150, d: 0.020222,
          length: 10, roughness: 0.001499e-3, kFittings: 3.65, base: b15));
      // 0.1 %: product Re 5652 / f 0.036221 vs ours 5655 / 0.036188 (transition-zone sensitivity)
      expect(r.qStd * 3600, rel(5.238386, 1e-3));
      expect(r.re, rel(5652, 1e-3));
      expect(r.f, closeTo(0.036221, 1e-4));
      expect(r.massFlow, closeTo(0.000987, 2e-6));
      expect(r.rhoIn, closeTo(0.680166, 1e-5));
      // TB-056 loss split: friction 0.001246 bar + fittings 0.000254 bar
      expect(r.dpFittings / 1e5, closeTo(0.000254, 2e-6));
      expect(r.dpFriction / 1e5, closeTo(0.001246, 2e-6));
      expect(r.vIn, closeTo(4.520010, 0.01));
    });
    test('video-66 / TB-030: methane, 5 SCMH, 12 m, 0.001 bar -> ID 21.65 mm, Re 5039, f 0.037416', () {
      final g = fluidRho(0.667, 293.15, 101325, muCp: 0.011, k: 1.31);
      final p1 = 0.02e5 + 101325;
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.diameter, gas: g, tK: 293.15, p1: p1, p2: p1 - 100,
          massFlow: stdFlowToMass(5 / 3600, g.molarMass, b15), length: 12,
          roughness: 0.001499e-3, base: b15));
      expect(r.d * 1000, closeTo(21.65, 0.01));
      expect(r.re, rel(5039, 1e-3));
      expect(r.f, closeTo(0.037416, 1e-4));
      expect(r.vOut, closeTo(3.77, 0.01));
    });
    test('ag-gaz-10: 3 pipes in series, f 0.02 -> inlet 980.1 psig (pub), 982.7 (sw, e 0.0145 in)', () {
      final g = fluidSg(0.6);
      const segs = [(12.0, 15.25), (24.0, 13.5), (8.0, 12.25)];
      double chain({double? f, double e = 0}) {
        var p = psig(500);
        for (final s in segs.reversed) {
          final r = solveGasPipe(GasPipeInput(
              unknown: GasUnknown.inletPressure, gas: g, tK: f2k(60), p2: p,
              massFlow: mmscfdToKgs(100, g, b60), d: s.$2 * inchM, length: s.$1 * mileM,
              roughness: e, fixedFriction: f, zMethod: ZMethod.fixed, zFixed: 0.9, base: b60));
          p = r.p1;
        }
        return toPsig(p);
      }

      expect(chain(f: 0.02), closeTo(980.1, 0.5));
      // pipe-by-pipe Colebrook f vs the software's network solution: 1.5 psi (0.15 %)
      expect(chain(e: 0.0145 * inchM), closeTo(982.7, 1.6));
    });
  });

  group('validation: Complete isothermal (F08-3)', () {
    test('ag-gaz-01: air, 82 -> 65 psia, 550 ft, 6 in: f 0.0095 -> 14.5 lb/s (pub); Colebrook -> 14.38 (sw)', () {
      final g = GasFluid(molarMass: mAir, viscosity: 0.0181e-3, k: 1.4);
      final i = GasPipeInput(
          equation: GasEquation.complete, unknown: GasUnknown.flow, gas: g, tK: f2k(65),
          p1: psia(82), p2: psia(65), d: 6 * inchM, length: 550 * ftM, roughness: 1e-6 * inchM);
      expect(solveGasPipe(i.copyWith(fixedFriction: 0.0095)).massFlow / lbKg, closeTo(14.503, 0.01));
      final r = solveGasPipe(i);
      // software f 0.00973, ours 0.009728 -> 14.339 vs 14.38 (0.3 %)
      expect(r.f, closeTo(0.00973, 2e-5));
      expect(r.massFlow / lbKg, rel(14.38, 4e-3));
      expect(r.ok, isTrue);
    });
    test('ag-gaz-02: air 45.887 kg/s, 550 kPa a, 200 m, 0.3 m: P2 233 kPa a (pub f 0.008), 231.3 (sw)', () {
      final g = GasFluid(molarMass: mAir, viscosity: 0.0181e-3, k: 1.4);
      final i = GasPipeInput(
          equation: GasEquation.complete, unknown: GasUnknown.outletPressure, gas: g,
          tK: 291.15, p1: 550e3, massFlow: 45.887, d: 0.3, length: 200, roughness: 1e-9);
      final r = solveGasPipe(i.copyWith(fixedFriction: 0.008));
      // E08: ours 231.9 vs pub 233 (0.5 %). The flow is 99.4 % of the choked maximum (46.16 kg/s at
      // P2* 189 kPa), so P2 reacts ~10x to any small difference in R·T/M or f -> 1.5 % accepted
      // (research 13 B-15).
      expect(r.p2 / 1000, rel(233, 0.015));
      expect(r.p2 > 189e3, isTrue); // subsonic branch
      expect(r.warnings, contains(GasWarning.nearChoke));
      final rs = solveGasPipe(i.copyWith(fixedFriction: 0.00802));
      expect(rs.p2 / 1000, rel(231.3, 0.015));
      expect(rs.massFlowMax, closeTo(46.16, 0.1));
    });
    test('ag-gaz-02 above the choked maximum -> choked error, limiting state reported', () {
      final g = GasFluid(molarMass: mAir, viscosity: 0.0181e-3, k: 1.4);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.complete, unknown: GasUnknown.outletPressure, gas: g,
          tK: 291.15, p1: 550e3, massFlow: 50, d: 0.3, length: 200, fixedFriction: 0.008));
      expect(r.error, GasError.choked);
      expect(r.vOut / r.sonicIsoOut, closeTo(1, 0.01));
    });
    test('ag-gaz-14: methane 50 m³/s (288 K, 101.3 kPa), 3 km, 0.6 m -> compressor 408.2 kPa (sw), 405 (pub)', () {
      const mm = 0.016043;
      final g = GasFluid(molarMass: mm, viscosity: 0.0108e-3, k: 1.31);
      final m = 50 * gasDensity(101.3e3, 288, mm);
      final i = GasPipeInput(
          equation: GasEquation.complete, unknown: GasUnknown.inletPressure, gas: g, tK: 293,
          p2: 170e3, massFlow: m, d: 0.6, length: 3000, roughness: 0.06e-3);
      expect(solveGasPipe(i).p1 / 1000, rel(408.2, 1e-3));
      // the textbook uses 288 K throughout
      expect(solveGasPipe(i.copyWith(tK: 288)).p1 / 1000, rel(405, 2e-3));
    });
    test('ag-gaz-24: air 40 lb/min, 50 psia, 2000 ft, 3 in: 39.3 psia (pub f 0.0145), 38.96 (sw)', () {
      final t = f2k(100);
      final g = fluidRho(0.071 * lbft3, t, psia(14.696), muCp: 0.0191);
      final i = GasPipeInput(
          equation: GasEquation.complete, unknown: GasUnknown.outletPressure, gas: g, tK: t,
          p1: psia(50), massFlow: 40 * lbKg / 60, d: 3 * inchM, length: 2000 * ftM,
          roughness: 1e-6 * inchM);
      // pub neglects the 2·ln term (simplified form): 0.15 % with the full equation
      expect(solveGasPipe(i.copyWith(fixedFriction: 0.0145)).p2 / psiPa, rel(39.3, 2e-3));
      final r = solveGasPipe(i);
      expect(r.p2 / psiPa, rel(38.96, 1e-3));
      expect(r.f, closeTo(0.014818, 5e-5));
    });
    test('ag-gaz-23: hydrogen 2.5 -> 2.0 MN/m², 500 m, 50 mm: 0.200 kg/s (pub), 0.199 (sw) — documented gap', () {
      final g = fluidRho(0.084, 295, 101325, muCp: 0.009, k: 1.41);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.complete, unknown: GasUnknown.flow, gas: g, tK: 295, p1: 2.5e6,
          p2: 2.0e6, d: 0.05, length: 500, roughness: 0.05e-3));
      // The formula with the recorded inputs gives 0.1885 kg/s (f 0.0202), confirmed by an independent
      // hand calculation in v3_g_validation_test.dart. Cause of the 5.3 % gap (investigated there): the
      // record's inputs are inconsistent with its results — 0.199 / 0.200 kg/s need a Darcy f of about
      // 0.0181 / 0.0179, while the recorded 0.05 mm roughness gives 0.0202 (0.03 mm reproduces 0.199);
      // hydrogen's real-gas Z (about 1.014) is not the cause (it lowers the flow by 0.7 %). The test pins
      // our first-principles value and keeps the published one within 6 %.
      expect(r.f, closeTo(0.0202, 2e-4));
      expect(r.massFlow, closeTo(0.1885, 5e-4));
      expect(r.massFlow, rel(0.199, 0.06));
    });
    test('F08-14 example: air 20 °C, 0.1 m, 100 m, 6 bar a, 0.5 kg/s -> Re 349791, f 0.017724, dp 5.065 kPa', () {
      final g = GasFluid(molarMass: mAir, viscosity: 0.0182e-3, k: 1.4);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.complete, unknown: GasUnknown.outletPressure, gas: g,
          tK: 293.15, p1: 6e5, massFlow: 0.5, d: 0.1, length: 100, roughness: 0.045e-3));
      // E08's Re 349791 implies a viscosity of 0.0182 cP
      expect(r.re, rel(349791, 1e-3));
      expect(r.f, closeTo(0.017724, 5e-6));
      expect(r.dp / 1000, closeTo(5.0646, 0.002));
    });
  });

  group('validation: AGA (F08-4)', () {
    test('ag-gaz-08: AGA Df 0.96, Z 0.85, 4 sections with off-takes (sw node pressures)', () {
      final g = fluidSg(0.65);
      const segs = [(20.0, 250.0), (60.0, 200.0), (20.0, 130.0), (50.0, 190.0)];
      var p = psig(300);
      final out = <double>[];
      for (final s in segs.reversed) {
        final r = solveGasPipe(GasPipeInput(
            equation: GasEquation.aga, unknown: GasUnknown.inletPressure, gas: g, tK: f2k(60),
            p2: p, massFlow: mmscfdToKgs(s.$2, g, b60), d: 19 * inchM, length: s.$1 * mileM,
            roughness: 150e-6 * inchM, zMethod: ZMethod.fixed, zFixed: 0.85, base: b60));
        p = r.p1;
        out.add(toPsig(p));
      }
      // D, C, B, A — software network solution; ours chains single pipes: 0.6 psi (0.07 %)
      expect(out[0], closeTo(572.52, 0.6));
      expect(out[1], closeTo(612.59, 0.6));
      expect(out[2], closeTo(832.58, 0.6));
      expect(out[3], closeTo(924.19, 0.6));
    });
  });

  group('validation: equation comparison along a line (ag-gaz-06, ag-gaz-07)', () {
    final g = fluidSg(0.6);
    GasPipeInput base(GasEquation e, {bool ideal = false}) => GasPipeInput(
        equation: e, gas: g, tK: f2k(80), roughness: 0.0007 * inchM, base: b60,
        zMethod: ideal ? ZMethod.ideal : ZMethod.cnga,
        efficiency: e == GasEquation.panhandleA ||
                e == GasEquation.panhandleB ||
                e == GasEquation.weymouth
            ? 0.95
            : 1.0);

    test('ag-gaz-06: outlet pressure at 25/50/75/100 mi, 1400 psig, 100 MMSCFD, 15.5 in (sw)', () {
      final sw = <String, (GasEquation, bool, List<double>)>{
        'PanB': (GasEquation.panhandleB, false, [1368.7, 1336.5, 1303.4, 1269.3]),
        'PanA': (GasEquation.panhandleA, false, [1366.9, 1332.9, 1297.9, 1261.7]),
        'General': (GasEquation.general, false, [1361, 1320.7, 1278.9, 1235.5]),
        'AGA': (GasEquation.aga, false, [1362.8, 1324.4, 1284.7, 1243.5]),
        'AGA Z=1': (GasEquation.aga, true, [1355.4, 1309.2, 1261.4, 1211.7]),
        'Weymouth': (GasEquation.weymouth, false, [1348.7, 1295.1, 1238.8, 1179.4]),
      };
      sw.forEach((name, v) {
        for (var j = 0; j < 4; j++) {
          final r = solveGasPipe(base(v.$1, ideal: v.$2).copyWith(
              unknown: GasUnknown.outletPressure, p1: psig(1400),
              massFlow: mmscfdToKgs(100, g, b60), d: 15.5 * inchM, length: 25.0 * (j + 1) * mileM));
          // software read at intermediate nodes of one line; we solve each length directly: 0.5 psi
          expect(toPsig(r.p2), closeTo(v.$3[j], 0.5), reason: '$name ${25 * (j + 1)} mi');
        }
      });
    });
    test('ag-gaz-07: inlet pressure for 200…600 MMSCFD to 800 psig, 29 in, 100 mi (pub, graph read)', () {
      final pub = <String, (GasEquation, bool, List<double>)>{
        'PanA': (GasEquation.panhandleA, false, [837, 882, 942, 1010, 1074]),
        'PanB': (GasEquation.panhandleB, false, [837, 882, 947, 1020, 1093]),
        'General': (GasEquation.general, false, [844, 894, 960, 1040, 1132]),
        'AGA Z=1': (GasEquation.aga, true, [846, 900, 977, 1060, 1156]),
        'Weymouth': (GasEquation.weymouth, false, [850, 909, 987, 1080, 1172]),
      };
      const q = [200.0, 300.0, 400.0, 500.0, 600.0];
      pub.forEach((name, v) {
        for (var j = 0; j < q.length; j++) {
          final r = solveGasPipe(base(v.$1, ideal: v.$2).copyWith(
              unknown: GasUnknown.inletPressure, p2: psig(800), massFlow: mmscfdToKgs(q[j], g, b60),
              d: 29 * inchM, length: 100 * mileM));
          // Published values are read from a graph (±1 %). The software column of this record is
          // 0.3–2 % lower than both the graph and our results. Explained in v3_g_validation_test.dart:
          // the software run used a 25 °C · 101.325 kPa a standard condition instead of the recorded
          // 60 °F · 14.696 psia; with that base our unchanged equations reproduce it to ≤ 0.5 psi (AGA at
          // 200 MMSCFD 0.9 psi)
          // (inconsistent source inputs, not our formula or Z).
          expect(toPsig(r.p1), rel(v.$3[j], 0.012), reason: '$name ${q[j]}');
        }
      });
    });
    test('ag-gaz-13: minimum diameter, 100 mi, 1400 -> 800 psig, 100 MMSCFD, Z 0.9 (sw inches)', () {
      final sw = {
        GasEquation.aga: 12.461,
        GasEquation.general: 12.538,
        GasEquation.panhandleB: 11.930,
        GasEquation.weymouth: 13.305,
      };
      sw.forEach((e, d) {
        final r = solveGasPipe(base(e).copyWith(
            unknown: GasUnknown.diameter, tK: f2k(60), p1: psig(1400), p2: psig(800),
            massFlow: mmscfdToKgs(100, g, b60), length: 100 * mileM, zMethod: ZMethod.fixed,
            zFixed: 0.9));
        expect(r.d / inchM, closeTo(d, 0.003), reason: e.name);
      });
    });
  });

  group('validation: Weymouth / Panhandle / IGT (F08-5…F08-8)', () {
    test('ag-gaz-03 Weymouth E 0.95: 163.26 MMSCFD (pub), 163.18 (sw)', () {
      final g = fluidSg(0.59);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.weymouth, unknown: GasUnknown.flow, gas: g, tK: f2k(75),
          p1: psia(1200), p2: psia(750), d: 12.25 * inchM, length: 15 * mileM, efficiency: 0.95,
          zMethod: ZMethod.fixed, zFixed: 0.94, base: b60));
      expect(kgsToMmscfd(r.massFlow, g, b60), closeTo(163.237, 0.01)); // E08 recomputation
      expect(kgsToMmscfd(r.massFlow, g, b60), rel(163.26, 1e-3));
    });
    test('ag-gaz-04 Panhandle A, CNGA: P2 968.35 psia (pub), 968.19 (sw); Z 0.8777', () {
      final g = fluidSg(0.6);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.panhandleA, unknown: GasUnknown.outletPressure, gas: g,
          tK: f2k(80), p1: psia(1000), massFlow: mmscfdToKgs(100, g, b60), d: 15.5 * inchM,
          length: 15 * mileM, efficiency: 0.92, zMethod: ZMethod.cnga, base: b60));
      // E08: 968.49 with Pb 14.696 psia (the textbook used 14.73 -> 968.34)
      expect(r.p2 / psiPa, closeTo(968.35, 0.2));
      expect(r.zAvg, closeTo(0.8777, 2e-4));
    });
    test('ag-gaz-05 Panhandle A (SI): P1 7471 kPa (pub), 7480 (sw)', () {
      final g = fluidSg(0.6);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.panhandleA, unknown: GasUnknown.inletPressure, gas: g,
          tK: 293.15, p2: 6000e3, massFlow: stdFlowToMass(3.5e6 / 86400, g.molarMass, b15),
          d: 0.288, length: 24000, efficiency: 0.92, zMethod: ZMethod.fixed, zFixed: 0.9,
          base: b15));
      expect(r.p1 / 1000, closeTo(7478.7, 0.5)); // E08 recomputation
      expect(r.p1 / 1000, rel(7471, 2e-3)); // textbook Pb 101.0 kPa gives 7470.2
    });
    test('F08-7 / F08-8 / F08-5 examples: PanB 103.45, IGT 95.38, Weymouth 81.10 MMSCFD', () {
      final g = fluidSg(0.6);
      final b = stdConditionById('60F');
      final base = StdCondition('x', b.tK, 101325, '');
      GasPipeInput i(GasEquation e) => GasPipeInput(
          equation: e, unknown: GasUnknown.flow, gas: g, tK: f2k(80), p1: psia(1000),
          p2: psia(968.35), d: 15.5 * inchM, length: 15 * mileM, efficiency: 0.92,
          zMethod: ZMethod.fixed, zFixed: 0.8666, base: base);
      double q(GasEquation e) => kgsToMmscfd(solveGasPipe(i(e)).massFlow, g, base);
      expect(q(GasEquation.panhandleB), closeTo(103.451, 0.01));
      expect(q(GasEquation.igt), closeTo(95.3835, 0.01));
      expect(q(GasEquation.weymouth), closeTo(81.1035, 0.01));
    });
    test('ag-gaz-11 IGT: 1000 -> 800 psig, 15 mi, NPS 16 x 0.25 -> 263.1 MMSCFD (pub), 263.37 (sw)', () {
      final g = fluidSg(0.6);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.igt, unknown: GasUnknown.flow, gas: g, tK: f2k(80),
          p1: psig(1000), p2: psig(800), d: 15.5 * inchM, length: 15 * mileM, efficiency: 0.95,
          zMethod: ZMethod.fixed, zFixed: 0.9, base: b60));
      expect(kgsToMmscfd(r.massFlow, g, b60), rel(263.1, 1e-3));
    });
    test('tb-gaz-debi-04 IGT: DN400 x 6 mm, 7000 -> 5500 kPa g -> 7.640 MMSCMD, v 9.771 / 12.387 m/s (sw)', () {
      final g = fluidSg(0.6);
      // The software's inner diameter is 400 − 2·6 = 388 mm (DN 400 taken as 400 mm OD) — only this
      // reproduces flow and both velocities; viscosity 0.0119 cP (the record's 0.00119 is a typo:
      // it would give 10.3 MMSCMD).
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.igt, unknown: GasUnknown.flow, gas: g, tK: 293.15,
          p1: 7000e3 + 101325, p2: 5500e3 + 101325, d: 0.388, length: 24000, efficiency: 0.95,
          zMethod: ZMethod.fixed, zFixed: 0.9, base: b15));
      expect(r.qStd * 86400 / 1e6, rel(7.640, 1e-3));
      expect(r.vIn, rel(9.771, 1e-3));
      expect(r.vOut, rel(12.387, 1e-3));
    });
    test('ag-gaz-22 Panhandle B: 78 mi, 600 psig, dp 145 psi, 100 MMSCFD, Z 0.8337 -> ID 18.80 in', () {
      final t = f2k(70);
      final g = fluidRho(0.0650 * lbft3, t, psia(14.696), muCp: 0.0119);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.panhandleB, unknown: GasUnknown.diameter, gas: g, tK: t,
          p1: psig(600), p2: psig(455), massFlow: mmscfdToKgs(100, g, b60), length: 78 * mileM,
          efficiency: 0.92, zMethod: ZMethod.fixed, zFixed: 0.8337, base: b60));
      // record's "0.650 lb/ft3" is 0.0650 (G 0.87 as stated); 0.1 %
      expect(r.d / inchM, rel(18.80, 1e-3));
    });
    test('tb-gaz-cap-03 Weymouth: air 4000 SCFM, 150 -> 100 psia, 20000 ft -> ID 6.531 in (sw), 6.53 (pub)', () {
      final g = GasFluid(molarMass: mAir, viscosity: 0.018e-3, k: 1.4);
      final r = solveGasPipe(GasPipeInput(
          equation: GasEquation.weymouth, unknown: GasUnknown.diameter, gas: g, tK: f2k(60),
          p1: psia(150), p2: psia(100), massFlow: stdFlowToMass(4000 * ft3 / 60, mAir, b60),
          length: 20000 * ftM, base: b60));
      expect(r.d / inchM, closeTo(6.531, 0.002));
      expect(r.warnings, contains(GasWarning.notNaturalGas)); // air with a natural-gas equation
    });
  });

  group('conversions (ag-gaz-19, ag-gaz-20)', () {
    test('ag-gaz-19: 4000 Sm³/h air (15 °C, 1.01325 bar), 30 bar g, 40.3 mm -> 4904 kg/h, v_in 28.459 m/s', () {
      final g = fluidRho(1.226, 288.15, 101325, muCp: 0.01795);
      final m = stdFlowToMass(4000 / 3600, g.molarMass, b15);
      expect(m * 3600, closeTo(4904, 1));
      final rho1 = gasDensity(30e5 + 101325, 288.15, g.molarMass);
      expect(m / (rho1 * math.pi * 0.0403 * 0.0403 / 4), closeTo(28.459, 0.01));
    });
    test('ag-gaz-20: natural gas G 0.62, 34000 Sm³/h, 200 mm -> 25844 kg/h, Re 3808527, f 0.014369', () {
      final g = fluidRho(0.760, 288.15, 101325, muCp: 0.0120);
      final m = stdFlowToMass(34000 / 3600, g.molarMass, b15);
      expect(m * 3600, rel(25844, 3e-4)); // the record's density 0.760 is rounded (0.76012)
      final re = 4 * m / (math.pi * 0.2 * 0.012e-3);
      expect(re, rel(3808527, 3e-4));
    });
  });

  group('solver properties', () {
    final g = fluidSg(0.6, k: 1.3);
    final b = stdConditionById('15C');
    for (final e in GasEquation.values) {
      test('round trip P2 -> Q, D, L, P1 (${e.name})', () {
        final i = GasPipeInput(
            equation: e, unknown: GasUnknown.outletPressure, gas: g, tK: 288.15, p1: 40e5,
            massFlow: stdFlowToMass(20000 / 3600, g.molarMass, b), d: 0.2, length: 20000,
            roughness: 0.045e-3, z1: 10, z2: 60, kFittings: 12, efficiency: 0.95,
            zMethod: ZMethod.cnga, base: b);
        final r = solveGasPipe(i);
        expect(r.ok, isTrue, reason: '${r.error}');
        expect(r.p2 < i.p1 && r.p2 > 0, isTrue);
        final q = solveGasPipe(i.copyWith(unknown: GasUnknown.flow, p2: r.p2));
        expect(q.massFlow, rel(i.massFlow, 1e-8));
        final d = solveGasPipe(i.copyWith(unknown: GasUnknown.diameter, p2: r.p2, d: 0));
        expect(d.d, rel(i.d, 1e-8));
        final l = solveGasPipe(i.copyWith(unknown: GasUnknown.length, p2: r.p2, length: 0));
        expect(l.length, rel(i.length, 1e-7));
        final p = solveGasPipe(i.copyWith(unknown: GasUnknown.inletPressure, p2: r.p2, p1: 0));
        expect(p.p1, rel(i.p1, 1e-9));
        // loss split adds up
        expect(r.dpFriction + r.dpFittings + r.dpElevation, rel(r.dp, 1e-9));
        expect(r.dpElevation > 0, isTrue);
      });
    }
    test('compare mode returns all seven equations', () {
      final res = compareEquations(GasPipeInput(
          unknown: GasUnknown.flow, gas: g, tK: 288.15, p1: 40e5, p2: 35e5, d: 0.2, length: 20000,
          roughness: 0.045e-3, zMethod: ZMethod.cnga, base: b));
      expect(res.length, 7);
      for (final r in res.values) {
        expect(r.ok, isTrue);
        expect(solvedValue(r) > 0, isTrue);
      }
      // Weymouth is the most conservative (lowest flow) in this range (research F08-5)
      final w = solvedValue(res[GasEquation.weymouth]!);
      expect(res.values.every((r) => solvedValue(r) >= w * 0.999), isTrue);
    });
    test('invalid input and impossible requests are reported, not NaN', () {
      final i = GasPipeInput(
          unknown: GasUnknown.outletPressure, gas: g, tK: 288.15, p1: 2e5, massFlow: 100, d: 0.05,
          length: 1000, base: b);
      expect(solveGasPipe(i).error, GasError.noSolution);
      expect(solveGasPipe(i.copyWith(d: 0)).error, GasError.invalidInput);
      expect(solveGasPipe(i.copyWith(unknown: GasUnknown.flow, p2: 3e5)).error,
          GasError.noSolution);
    });
    test('general equation at high velocity flags choking (v_out >= c_iso)', () {
      final r = solveGasPipe(GasPipeInput(
          unknown: GasUnknown.flow, gas: g, tK: 288.15, p1: 5e5, p2: 1.2e5, d: 0.05, length: 10,
          base: b));
      expect(r.error, GasError.choked);
      expect(r.machOut > 1 / math.sqrt(1.3), isTrue);
      expect(r.warnings, contains(GasWarning.highMach));
    });
  });
}

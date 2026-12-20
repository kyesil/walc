/// Gas line calculation core — compressible, isothermal, single pipe (research file 08) and the gas
/// data calculator (research 08 F08-15/F08-16, 09 F09-7/F09-10).
///
/// Pure Dart, SI units everywhere: pressure Pa **absolute**, temperature K, length m, mass flow kg/s,
/// standard volume flow std m³/s at a stated base condition, viscosity Pa·s, molar mass kg/mol.
/// The empirical equations (F08-1, F08-5…F08-8) are published in mixed units (Q std m³/day, P kPa a,
/// T K, L km, D mm); they are converted internally and their results converted back.
///
/// Documented positions on open research questions (13-eksikler-ve-oneriler.md):
/// * B-7 / F08-9: the elevation parameter s uses L and L_e in the same unit (km).
/// * B-8: the 25 °C standard condition is 101.325 kPa a (101.225 in the documents is a typo).
/// * B-14: fittings are converted to equivalent length with the pipe's own friction factor
///   (product behaviour); for Weymouth/Panhandle/IGT the Colebrook-White f of the pipe is used.
/// * B-15 / ag-gaz-02: the Complete Isothermal case lies at 99.4 % of the choked (maximum) flow,
///   where outlet pressure is extremely sensitive; the 1 % gap to the product is accepted.
/// * C-4: AGA drag factor D_f defaults to 0.96 (textbook typical, used by validation case ag-gaz-08).
/// * C-6: sonic check — isothermal choking occurs at v = c_iso = sqrt(Z R T / M), i.e. adiabatic
///   Mach 1/sqrt(k); Mach numbers are reported against the adiabatic speed of sound when k is known.
/// * Elevation: default is the average-density method of F08-2 (network product behaviour, also the
///   only one valid for the Complete equation); the s-parameter method of F08-9 is selectable.
/// * Z in the flow equations is evaluated at the average pressure P_avg (F08-2); local densities
///   use Z at the local pressure.
/// * Restrictions on the line: an orifice/nozzle is the isentropic nozzle of F08-12 with a discharge
///   coefficient, optionally with the velocity of approach (diameter ratio β = d/D); a control valve is
///   sized with the compressible-flow equations of IEC 60534-2-1 (Kv, x_T, expansion factor Y). The valve
///   equations assume a line-size valve (piping geometry factor F_P = 1) and turbulent flow (F_R = 1).
library;

import 'dart:math' as math;

import '../../core/hydraulics.dart' show frictionFactor;
import 'gas_data.dart';

export 'gas_data.dart';

/// Universal gas constant, J/(mol·K).
const double rGas = 8.314462618;

/// Molar mass of dry air, kg/mol (reference air equation of state; reproduces the product's
/// ideal-gas air density 1.203847 kg/m³ at 20 °C, 1 atm — research F08-15).
const double mAir = 0.0289586;

/// Standard gravity, m/s².
const double gAcc = 9.80665;

/// Standard atmosphere, Pa (research MB-013: 1.01325 bar a, editable).
const double pStdAtm = 101325.0;

/// Exact unit factors used by conversions and tests.
const double psiPa = 6894.757293168;
const double ftM = 0.3048;
const double inchM = 0.0254;
const double mileM = 1609.344;
const double lbKg = 0.45359237;

double _log10(double v) => math.log(v) / math.ln10;

double _f2k(double f) => (f - 32) / 1.8 + 273.15;

// ───────────────────────────── standard conditions and flow units ─────────────────────────────

/// A standard (base) condition for standard volume flow (research AG-126, TB-053, MB-014).
class StdCondition {
  const StdCondition(this.id, this.tK, this.pPa, this.label);

  final String id;

  /// Base temperature, K.
  final double tK;

  /// Base pressure, Pa absolute.
  final double pPa;

  /// Language-neutral label (numbers and units only).
  final String label;
}

/// The seven standard conditions of the research list (hesap-secenekleri-listeleri.csv). The 25 °C row
/// uses 101.325 kPa a (research 13 §B-8: "101.225" in the documents is a typo).
final List<StdCondition> stdConditions = [
  const StdCondition('0C_100', 273.15, 100000, '0 °C · 100.000 kPa a'),
  const StdCondition('0C', 273.15, 101325, '0 °C · 101.325 kPa a'),
  const StdCondition('15C', 288.15, 101325, '15 °C · 101.325 kPa a'),
  const StdCondition('20C', 293.15, 101325, '20 °C · 101.325 kPa a'),
  const StdCondition('25C', 298.15, 101325, '25 °C · 101.325 kPa a'),
  StdCondition('60F', _f2k(60), 14.696 * psiPa, '60 °F · 14.696 psi a'),
  StdCondition('68F', _f2k(68), 14.696 * psiPa, '68 °F · 14.696 psi a'),
];

/// Default standard condition (research default row: 15 °C, 101.325 kPa a).
const String defaultStdConditionId = '15C';

/// Looks up a standard condition; unknown ids fall back to 15 °C / 101.325 kPa a.
StdCondition stdConditionById(String id) => stdConditions.firstWhere((c) => c.id == id,
    orElse: () => stdConditions.firstWhere((c) => c.id == defaultStdConditionId));

/// Standard volume flow unit. [factor] = std m³/s per unit. [fixedBaseId] forces a base condition
/// (Nm³/h is always 0 °C / 101.325 kPa a).
class StdFlowUnit {
  const StdFlowUnit(this.id, this.symbol, this.factor, {this.fixedBaseId});

  final String id;
  final String symbol;
  final double factor;
  final String? fixedBaseId;
}

const double _ft3 = ftM * ftM * ftM;

/// Standard flow units (research TB-054: SCCM … MMSCFD; plus Sm³/h and Nm³/h used in Turkey).
const List<StdFlowUnit> stdFlowUnits = [
  StdFlowUnit('Sm3h', 'Sm³/h', 1 / 3600),
  StdFlowUnit('Nm3h', 'Nm³/h', 1 / 3600, fixedBaseId: '0C'),
  StdFlowUnit('Sm3d', 'Sm³/d', 1 / 86400),
  StdFlowUnit('SCCM', 'SCCM', 1e-6 / 60),
  StdFlowUnit('SLM', 'SLM', 1e-3 / 60),
  StdFlowUnit('MMSCMH', 'MMSCMH', 1e6 / 3600),
  StdFlowUnit('MMSCMD', 'MMSCMD', 1e6 / 86400),
  StdFlowUnit('SCFM', 'SCFM', _ft3 / 60),
  StdFlowUnit('SCFH', 'SCFH', _ft3 / 3600),
  StdFlowUnit('SCFD', 'SCFD', _ft3 / 86400),
  StdFlowUnit('MMSCFH', 'MMSCFH', 1e6 * _ft3 / 3600),
  StdFlowUnit('MMSCFD', 'MMSCFD', 1e6 * _ft3 / 86400),
];

StdFlowUnit stdFlowUnitById(String id) =>
    stdFlowUnits.firstWhere((u) => u.id == id, orElse: () => stdFlowUnits.first);

/// Mass flow unit, [factor] = kg/s per unit (research TB-055).
class MassFlowUnit {
  const MassFlowUnit(this.id, this.symbol, this.factor);
  final String id;
  final String symbol;
  final double factor;
}

const List<MassFlowUnit> massFlowUnits = [
  MassFlowUnit('kg/s', 'kg/s', 1),
  MassFlowUnit('kg/min', 'kg/min', 1 / 60),
  MassFlowUnit('kg/h', 'kg/h', 1 / 3600),
  MassFlowUnit('lb/s', 'lb/s', lbKg),
  MassFlowUnit('lb/min', 'lb/min', lbKg / 60),
  MassFlowUnit('lb/h', 'lb/h', lbKg / 3600),
];

MassFlowUnit massFlowUnitById(String id) =>
    massFlowUnits.firstWhere((u) => u.id == id, orElse: () => massFlowUnits.first);

// ───────────────────────────── densities and conversions (F08-15) ─────────────────────────────

/// F08-15 gas density ρ = P·M / (Z·R·T). [pPa] absolute, [tK] K, [molarMass] kg/mol → kg/m³.
double gasDensity(double pPa, double tK, double molarMass, {double z = 1}) =>
    pPa * molarMass / (z * rGas * tK);

/// F08-15 density at the standard (base) condition, Z_b = 1: ρ_b = P_b·M / (R·T_b), kg/m³.
double stdDensity(double molarMass, StdCondition base) =>
    gasDensity(base.pPa, base.tK, molarMass);

/// F08-15 standard volume flow (std m³/s at [base]) → mass flow kg/s: ṁ = ρ_b·Q_std.
double stdFlowToMass(double qStd, double molarMass, StdCondition base) =>
    qStd * stdDensity(molarMass, base);

/// F08-15 mass flow kg/s → standard volume flow std m³/s at [base].
double massToStdFlow(double massFlow, double molarMass, StdCondition base) =>
    massFlow / stdDensity(molarMass, base);

/// AG-226 specific-gravity helper: ideal-gas density from G (dry air = 1) at [tK], [pPa] abs, kg/m³.
double densityFromSg(double sg, double tK, double pPa, {double z = 1}) =>
    gasDensity(pPa, tK, sg * mAir, z: z);

/// Inverse of [densityFromSg]: G = ρ·Z·R·T / (P·M_air).
double sgFromDensity(double rho, double tK, double pPa, {double z = 1}) =>
    rho * z * rGas * tK / (pPa * mAir);

/// F08-15 product shortcut (same temperature, Z = 1): compressed density from a density at
/// atmospheric pressure, ρ = ρ_atm·(P_g + P_atm)/P_atm. Pressures Pa.
double compressedDensity(double rhoAtm, double pGauge, {double pAtm = pStdAtm}) =>
    rhoAtm * (pGauge + pAtm) / pAtm;

/// F08-15 product shortcut: actual volume flow of a free-air flow compressed to [pGauge] (same T, Z = 1).
double compressedFlow(double qFree, double pGauge, {double pAtm = pStdAtm}) =>
    qFree * pAtm / (pGauge + pAtm);

/// F08-2 average pressure of an isothermal pipe, P_avg = 2/3·(P1 + P2 − P1·P2/(P1 + P2)). Pa abs.
double averagePressure(double p1, double p2) => 2 / 3 * (p1 + p2 - p1 * p2 / (p1 + p2));

// ───────────────────────────── compressibility (F08-16) ─────────────────────────────

/// Z method. CNGA, DAK and Papay are natural-gas correlations; Peng-Robinson needs critical data.
enum ZMethod { ideal, fixed, cnga, dak, papay, pengRobinson }

/// F08-16c CNGA: Z = 1 / (1 + P_g·344400·10^(1.785·G) / T^3.825), P_g psig (gauge, from [pAtm]),
/// T °R. Inputs SI: [pAbs] Pa abs, [tK] K.
double zCnga(double pAbs, double tK, double sg, {double pAtm = pStdAtm}) {
  final pg = math.max(0.0, (pAbs - pAtm) / psiPa);
  final tR = tK * 1.8;
  return 1 / (1 + pg * 344400 * math.pow(10, 1.785 * sg) / math.pow(tR, 3.825));
}

/// F08-16d Sutton pseudo-critical properties of natural gas from G: returns (T_pc K, P_pc Pa).
/// T_pc = 169.2 + 349.5G − 74.0G² (°R), P_pc = 756.8 − 131.0G − 3.6G² (psia).
({double tK, double pPa}) suttonPseudoCritical(double sg) => (
      tK: (169.2 + 349.5 * sg - 74.0 * sg * sg) / 1.8,
      pPa: (756.8 - 131.0 * sg - 3.6 * sg * sg) * psiPa,
    );

/// F08-16d Papay: Z = 1 − 3.53·P_pr/10^(0.9813·T_pr) + 0.274·P_pr²/10^(0.8157·T_pr).
double zPapay(double tpr, double ppr) =>
    1 - 3.53 * ppr / math.pow(10, 0.9813 * tpr) + 0.274 * ppr * ppr / math.pow(10, 0.8157 * tpr);

/// F08-16d Dranchuk–Abou-Kassem fit of the Standing-Katz chart (11 constants), solved for the reduced
/// density ρ_r = 0.27·P_pr/(Z·T_pr) by Newton iteration. Valid 1.0 ≤ T_pr ≤ 3.0, 0.2 ≤ P_pr ≤ 30.
double zDak(double tpr, double ppr) {
  if (ppr <= 0) return 1;
  const a1 = 0.3265, a2 = -1.0700, a3 = -0.5339, a4 = 0.01569, a5 = -0.05165;
  const a6 = 0.5475, a7 = -0.7361, a8 = 0.1844, a9 = 0.1056, a10 = 0.6134, a11 = 0.7210;
  final t = tpr;
  final c1 = a1 + a2 / t + a3 / (t * t * t) + a4 / math.pow(t, 4) + a5 / math.pow(t, 5);
  final c2 = a6 + a7 / t + a8 / (t * t);
  final c3 = a9 * (a7 / t + a8 / (t * t));
  double zOf(double rr) {
    final r2 = rr * rr;
    return 1 +
        c1 * rr +
        c2 * r2 -
        c3 * math.pow(rr, 5) +
        a10 * (1 + a11 * r2) * (r2 / (t * t * t)) * math.exp(-a11 * r2);
  }

  // residual F(ρr) = Z(ρr) − 0.27 P_pr/(ρr T_pr)
  var rr = 0.27 * ppr / t; // ideal start
  for (var i = 0; i < 100; i++) {
    final f = zOf(rr) - 0.27 * ppr / (rr * t);
    const h = 1e-7;
    final df = (zOf(rr + h) - 0.27 * ppr / ((rr + h) * t) - f) / h;
    if (df == 0 || !df.isFinite) break;
    var step = f / df;
    if (rr - step <= 0) step = rr / 2;
    rr -= step;
    if (step.abs() < 1e-13 * rr) break;
  }
  return 0.27 * ppr / (rr * t);
}

/// Peng-Robinson state: compressibility and (if an ideal-gas k0 is supplied) the real-gas k = cp/cv.
class PrState {
  const PrState(this.z, this.k);
  final double z;
  final double? k;
}

/// Peng-Robinson (1976) cubic, vapour root, with residual heat capacities for k (general knowledge).
/// [dB] (m³/mol) is a second-virial correction added as Z += dB·P/(R·T) so that the equation reproduces
/// reference Z at 1 atm (see [GasRecord.dB]). [k0] = ideal-gas cp/cv at [tK].
PrState pengRobinson(double tK, double pPa, double tcK, double pcPa, double omega,
    {double? k0, double dB = 0}) {
  final kap = 0.37464 + 1.54226 * omega - 0.26992 * omega * omega;
  final ac = 0.45724 * rGas * rGas * tcK * tcK / pcPa;
  final b = 0.07780 * rGas * tcK / pcPa;
  final sq = math.sqrt(tK / tcK);
  final s = 1 + kap * (1 - sq);
  final a = ac * s * s;
  final da = -ac * kap * s / math.sqrt(tK * tcK);
  final d2a = ac * kap / (2 * tK) * (kap / tcK + s / math.sqrt(tK * tcK));
  final aa = a * pPa / math.pow(rGas * tK, 2);
  final bb = b * pPa / (rGas * tK);
  // Z³ − (1−B)Z² + (A − 3B² − 2B)Z − (AB − B² − B³) = 0 ; vapour root by Newton from Z = 1
  final c2 = -(1 - bb), c1 = aa - 3 * bb * bb - 2 * bb, c0 = -(aa * bb - bb * bb - bb * bb * bb);
  var z = 1.0;
  for (var i = 0; i < 100; i++) {
    final f = ((z + c2) * z + c1) * z + c0;
    final df = (3 * z + 2 * c2) * z + c1;
    if (df == 0) break;
    final step = f / df;
    z -= step;
    if (step.abs() < 1e-14) break;
  }
  if (!(z > bb)) z = math.max(1.0, bb * 1.01);
  final zOut = z + dB * pPa / (rGas * tK);
  if (k0 == null) return PrState(zOut, null);
  final v = z * rGas * tK / pPa;
  const s2 = math.sqrt2;
  final cv0 = rGas / (k0 - 1);
  final cvRes = tK * d2a / (2 * s2 * b) * math.log((v + b * (1 + s2)) / (v + b * (1 - s2)));
  final cv = cv0 + cvRes;
  final den = v * v + 2 * b * v - b * b;
  final dPdT = rGas / (v - b) - da / den;
  final dPdv = -rGas * tK / math.pow(v - b, 2) + a * (2 * v + 2 * b) / (den * den);
  final cp = cv - tK * dPdT * dPdT / dPdv;
  return PrState(zOut, cp / cv);
}

// ───────────────────────────── gas dynamics helpers (F08-10…F08-13) ─────────────────────────────

/// F08-11 adiabatic speed of sound c = sqrt(k·Z·R·T/M), m/s.
double sonicSpeed(double k, double z, double tK, double molarMass) =>
    math.sqrt(k * z * rGas * tK / molarMass);

/// F08-11 isothermal speed of sound c_iso = sqrt(Z·R·T/M), m/s (isothermal choking limit).
double sonicSpeedIsothermal(double z, double tK, double molarMass) =>
    math.sqrt(z * rGas * tK / molarMass);

/// F08-12 critical pressure ratio p*/p1 = (2/(k+1))^(k/(k−1)).
double criticalPressureRatio(double k) => math.pow(2 / (k + 1), k / (k - 1)).toDouble();

/// F08-13 isothermal limiting length: f·L_max/D = (1 − kMa²)/(kMa²) + ln(kMa²). [ma] adiabatic Mach.
double isothermalFlMaxOverD(double ma, double k) {
  final x = k * ma * ma;
  return (1 - x) / x + math.log(x);
}

/// F08-13 adiabatic (Fanno) limiting length f·L*/D.
double fannoFlStarOverD(double ma, double k) {
  final m2 = ma * ma;
  return (1 - m2) / (k * m2) + (k + 1) / (2 * k) * math.log((k + 1) * m2 / (2 + (k - 1) * m2));
}

/// F08-10 transmission factor F = 2/sqrt(f) (Darcy f).
double transmissionFactor(double f) => 2 / math.sqrt(f);

/// F08-10 Darcy friction factor from transmission factor, f = 4/F².
double frictionFromTransmission(double fT) => 4 / (fT * fT);

/// F08-4 AGA (NB-13) transmission factor → Darcy f. Fully turbulent F_r = 4·log10(3.7D/e); partially
/// turbulent F_p = 4·D_f·log10(Re/(1.4125·F_t)) with the implicit smooth-pipe F_t = 4·log10(Re/F_t) − 0.6;
/// F = min(F_r, F_p); f = 4/F². [d] and [e] in the same unit.
({double f, double fr, double fp, double ft}) agaFriction(double re, double d, double e,
    double dragFactor) {
  final fr = e > 0 ? 4 * _log10(3.7 * d / e) : double.infinity;
  var ft = 10.0;
  for (var i = 0; i < 100; i++) {
    final n = 4 * _log10(re / ft) - 0.6;
    if ((n - ft).abs() < 1e-12) {
      ft = n;
      break;
    }
    ft = n;
  }
  final fp = 4 * dragFactor * _log10(re / (1.4125 * ft));
  final fTr = math.min(fr, fp);
  return (f: 4 / (fTr * fTr), fr: fr, fp: fp, ft: ft);
}

/// F08-9 elevation parameter s = 0.0684·G·(H2 − H1)/(T·Z), with H in m and T in K.
double elevationS(double sg, double dz, double tK, double z) => 0.0684 * sg * dz / (tK * z);

/// F08-9 equivalent length L_e = L·(e^s − 1)/s (same unit as L).
double sEquivalentLength(double length, double s) =>
    s.abs() < 1e-12 ? length : length * (math.exp(s) - 1) / s;

/// F04-2 / TB-056 fitting equivalent length L_e = K·D/f (m), f = friction factor of the pipe.
double fittingEquivalentLength(double k, double d, double f) => f > 0 ? k * d / f : 0;

// ───────────────────────────── gas properties (calculator) ─────────────────────────────

/// Natural gas viscosity at atmospheric pressure, Carr-Kobayashi-Burrows chart (Standing's fit,
/// general knowledge): μ1[cP] = (1.709e-5 − 2.062e-6·G)·T[°F] + 8.188e-3 − 6.15e-3·log10(G). → Pa·s.
double naturalGasViscosity(double sg, double tK) {
  final tF = (tK - 273.15) * 1.8 + 32;
  final cp = (1.709e-5 - 2.062e-6 * sg) * tF + 8.188e-3 - 6.15e-3 * _log10(sg);
  return cp * 1e-3;
}

/// F09-7 viscosity of a listed gas at [tK] (Pa·s), Sutherland's law anchored at the table value.
/// Not corrected for pressure (product behaviour, F09-7).
double gasViscosity(GasRecord g, double tK) {
  if (g.fixedViscosity) return g.muRef;
  if (g.naturalGas) return naturalGasViscosity(g.sg ?? g.molarMass / mAir, tK);
  final t0 = g.muRefTempC + 273.15;
  final s = g.sutherlandK;
  return g.muRef * math.pow(tK / t0, 1.5) * (t0 + s) / (tK + s);
}

double _interp(List<double> xs, List<double> ys, double x) {
  if (ys.isEmpty) return double.nan;
  if (ys.length == 1) return ys.first;
  if (x <= xs.first) return ys.first;
  if (x >= xs.last) return ys.last;
  for (var i = 1; i < xs.length; i++) {
    if (x <= xs[i]) {
      final w = (x - xs[i - 1]) / (xs[i] - xs[i - 1]);
      return ys[i - 1] + w * (ys[i] - ys[i - 1]);
    }
  }
  return ys.last;
}

double _interpLinearExtrap(List<double> xs, List<double> ys, double x) {
  if (ys.length < 2) return ys.isEmpty ? double.nan : ys.first;
  final i = x <= xs.first ? 1 : (x >= xs.last ? xs.length - 1 : xs.indexWhere((v) => v >= x));
  final w = (x - xs[i - 1]) / (xs[i] - xs[i - 1]);
  return ys[i - 1] + w * (ys[i] - ys[i - 1]);
}

/// Table k = cp/cv at 1 atm and [tK] (linear in T, mild linear extrapolation clamped to 1.0…1.7).
double gasKAtmospheric(GasRecord g, double tK) {
  final k = _interpLinearExtrap(g.kTempsC, g.kRef, tK - 273.15);
  return k.isNaN ? double.nan : k.clamp(1.0, 1.7).toDouble();
}

double _dBAt(GasRecord g, double tK) => g.dB.isEmpty ? 0 : _interp(g.zTempsC, g.dB, tK - 273.15);

/// Whether a record has the data needed for Peng-Robinson.
bool hasCriticalData(GasRecord g) => g.tcK != null && g.pcPa != null && g.omega != null;

/// Default Z method of the gas calculator for a record.
///
/// A user gas with T_c and P_c but no acentric factor uses the two-parameter corresponding-states fit
/// (DAK) with its own critical point; without T_c/P_c only the ideal gas is left.
ZMethod defaultZMethod(GasRecord g) => g.naturalGas
    ? ZMethod.dak
    : (hasCriticalData(g)
        ? ZMethod.pengRobinson
        : (g.tcK != null && g.pcPa != null ? ZMethod.dak : ZMethod.ideal));

/// Pseudo-critical constants used by DAK/Papay: the gas's own critical point when known (pure gas),
/// otherwise Sutton's natural-gas correlation from G.
({double tK, double pPa}) pseudoCritical(GasRecord? g, double sg) {
  if (g != null && !g.naturalGas && g.tcK != null && g.pcPa != null) {
    return (tK: g.tcK!, pPa: g.pcPa!);
  }
  return suttonPseudoCritical(sg);
}

/// Z by [method] at absolute pressure [pPa] and [tK]. [record] may be null (custom gas).
/// Returns (z, outOfRange) where outOfRange flags correlation limits.
({double z, bool outOfRange}) zFactor(ZMethod method, double pPa, double tK, double sg,
    {GasRecord? record, double zFixed = 1, double pAtm = pStdAtm}) {
  switch (method) {
    case ZMethod.ideal:
      return (z: 1.0, outOfRange: false);
    case ZMethod.fixed:
      return (z: zFixed, outOfRange: false);
    case ZMethod.cnga:
      return (z: zCnga(pPa, tK, sg, pAtm: pAtm), outOfRange: false);
    case ZMethod.dak:
    case ZMethod.papay:
      final pc = pseudoCritical(record, sg);
      final tpr = tK / pc.tK, ppr = pPa / pc.pPa;
      final z = method == ZMethod.dak ? zDak(tpr, ppr) : zPapay(tpr, ppr);
      final out = tpr < 1.0 || tpr > 3.0 || ppr > (method == ZMethod.dak ? 30 : 15);
      return (z: z, outOfRange: out);
    case ZMethod.pengRobinson:
      if (record == null || !hasCriticalData(record)) {
        final pc = pseudoCritical(record, sg); // the gas's own T_c/P_c when only ω is missing
        return (z: zDak(tK / pc.tK, pPa / pc.pPa), outOfRange: true);
      }
      final st = pengRobinson(tK, pPa, record.tcK!, record.pcPa!, record.omega!,
          dB: _dBAt(record, tK));
      return (z: st.z, outOfRange: tK < record.tcK!);
  }
}

/// Gas data calculator result (AG-111, TB-046…TB-049, MB-060).
class GasState {
  const GasState({
    required this.tK,
    required this.pPa,
    required this.molarMass,
    required this.rhoIdeal,
    required this.z,
    required this.rhoReal,
    required this.viscosity,
    required this.k,
    required this.zMethod,
    required this.zOutOfRange,
  });

  final double tK;
  final double pPa;
  final double molarMass;

  /// Ideal-gas density P·M/(R·T), kg/m³.
  final double rhoIdeal;
  final double z;

  /// Real density ρ_ideal / Z, kg/m³.
  final double rhoReal;

  /// Dynamic viscosity, Pa·s (not pressure corrected).
  final double viscosity;

  /// Specific heat ratio cp/cv (real gas where Peng-Robinson data exist), NaN if unknown.
  final double k;
  final ZMethod zMethod;
  final bool zOutOfRange;

  double get sg => molarMass / mAir;
  double get specificVolume => 1 / rhoReal;
  double get kinematicViscosity => viscosity / rhoReal;

  /// F08-11 adiabatic speed of sound (NaN when k is unknown).
  double get sonic => k.isNaN ? double.nan : sonicSpeed(k, z, tK, molarMass);
  double get sonicIsothermal => sonicSpeedIsothermal(z, tK, molarMass);
  double get criticalRatio => k.isNaN ? double.nan : criticalPressureRatio(k);
}

/// Gas data calculator: gas + T + P (absolute) → ρ_ideal, Z, ρ_real, μ, k, speed of sound
/// (F08-15, F08-16, F09-7, F09-10, F08-11).
///
/// [pAtm] is accepted for API compatibility only: Z depends on the absolute pressure alone, so the CNGA
/// correlation always uses its own gauge base (14.696 psia, [pStdAtm]) whatever the local atmosphere is.
GasState gasState(GasRecord g, double tK, double pPa,
    {ZMethod? zMethod, double zFixed = 1, double pAtm = pStdAtm}) {
  final method = zMethod ?? defaultZMethod(g);
  final sg = g.molarMass / mAir;
  final zr = zFactor(method, pPa, tK, sg, record: g, zFixed: zFixed);
  var k = gasKAtmospheric(g, tK);
  if (!k.isNaN && hasCriticalData(g) && tK > g.tcK!) {
    // pressure correction of the 1-atm table value with Peng-Robinson residual heat capacities
    final hi = pengRobinson(tK, pPa, g.tcK!, g.pcPa!, g.omega!, k0: k).k;
    final lo = pengRobinson(tK, pStdAtm, g.tcK!, g.pcPa!, g.omega!, k0: k).k;
    if (hi != null && lo != null && hi.isFinite && lo.isFinite) k = k + (hi - lo);
  }
  final rhoI = gasDensity(pPa, tK, g.molarMass);
  return GasState(
    tK: tK,
    pPa: pPa,
    molarMass: g.molarMass,
    rhoIdeal: rhoI,
    z: zr.z,
    rhoReal: rhoI / zr.z,
    viscosity: gasViscosity(g, tK),
    k: k,
    zMethod: method,
    zOutOfRange: zr.outOfRange,
  );
}

/// Looks up a built-in gas by id (null if unknown).
GasRecord? gasById(String id) {
  for (final g in gasTable) {
    if (g.id == id) return g;
  }
  return null;
}

// ───────────────────────────── restriction (valve / orifice / nozzle) ─────────────────────────────

/// Where a restriction sits on the line: before the pipe (line inlet) or after it (line outlet).
enum RestrictionPosition { inlet, outlet }

/// Restriction model: orifice/nozzle by bore and C_d (F08-12), or control valve by Kv and x_T
/// (IEC 60534-2-1).
enum RestrictionKind { orifice, valve }

/// A restriction on the gas line.
///
/// * [RestrictionKind.orifice]: isentropic nozzle with a discharge coefficient (F08-12), from the static
///   pressure upstream at the line temperature. With [approach] the velocity of approach is included
///   through the diameter ratio β = d/D, D being the bore of the line; without it β = 0 (upstream state =
///   stagnation state, e.g. a vessel).
/// * [RestrictionKind.valve]: control valve with flow coefficient [kv] and pressure-drop ratio factor
///   [xT] (IEC 60534-2-1; line-size valve, F_P = 1; turbulent, F_R = 1).
class GasRestriction {
  const GasRestriction(
      {required this.d, this.cd = 0.61, this.position = RestrictionPosition.outlet, this.approach = false})
      : kind = RestrictionKind.orifice,
        kv = 0,
        xT = 0.7;

  const GasRestriction.valve({required this.kv, this.xT = 0.7, this.position = RestrictionPosition.outlet})
      : kind = RestrictionKind.valve,
        d = 0,
        cd = 1,
        approach = false;

  final RestrictionKind kind;

  /// Orifice: bore (throat) diameter, m.
  final double d;

  /// Orifice: discharge coefficient C_d (sharp orifice ≈ 0.61, nozzle ≈ 0.95…0.99).
  final double cd;

  /// Orifice: include the velocity of approach with β = d / (line bore).
  final bool approach;

  /// Valve: flow coefficient Kv, m³/h of water at 1 bar (Cv = Kv / 0.86497767, F04-13).
  final double kv;

  /// Valve: pressure differential ratio factor x_T at choked flow (air, no fittings), from the maker.
  final double xT;
  final RestrictionPosition position;

  bool get isValve => kind == RestrictionKind.valve;

  /// Size of the restriction: Kv (valve) or bore in m (orifice).
  double get size => isValve ? kv : d;

  /// Effective flow area C_d·π·d²/4, m² (orifice).
  double get cdArea => cd * math.pi * d * d / 4;

  /// The same restriction with another [size].
  GasRestriction withSize(double v) => isValve
      ? GasRestriction.valve(kv: v, xT: xT, position: position)
      : GasRestriction(d: v, cd: cd, position: position, approach: approach);
}

/// F08-12 with velocity of approach: ratio r* = p_throat/p1 (p1 = static pressure in the upstream pipe)
/// at which a nozzle of diameter ratio [beta] chokes. Energy and continuity with Ma = 1 in the throat give
/// r^((1−k)/k) + (k−1)/2·β⁴·r^(2/k) = (k+1)/2; β = 0 gives [criticalPressureRatio].
double criticalPressureRatioApproach(double k, double beta) {
  final r0 = criticalPressureRatio(k);
  if (beta <= 0) return r0;
  final b4 = math.pow(beta, 4).toDouble();
  double g(double r) => math.pow(r, (1 - k) / k) + (k - 1) / 2 * b4 * math.pow(r, 2 / k);
  // g falls from r0 (g > target) to r = 1 (g < target for β < 1)
  return _bisect(g, r0, 1, (k + 1) / 2, increasing: false);
}

/// F08-12 critical (choked) mass flow of an isentropic nozzle:
/// ṁ* = C_d·A·p0·sqrt(k·M/(Z·R·T0))·(2/(k+1))^((k+1)/(2(k−1))). [pUp] Pa abs, [tK] K, [molarMass] kg/mol,
/// [cdArea] m² → kg/s.
///
/// [beta] > 0 includes the velocity of approach: [pUp], [tK] are then the static state in the upstream
/// pipe and ṁ* = C_d·A·p1·sqrt(k·M/(Z·R·T))·r*^((k+1)/(2k)), r* = [criticalPressureRatioApproach].
double nozzleChokedMassFlow(
    {required double pUp,
    required double tK,
    required double k,
    required double molarMass,
    required double cdArea,
    double z = 1,
    double beta = 0}) {
  final g0 = cdArea * pUp * math.sqrt(k * molarMass / (z * rGas * tK));
  return beta > 0
      ? g0 * math.pow(criticalPressureRatioApproach(k, beta), (k + 1) / (2 * k))
      : g0 * math.pow(2 / (k + 1), (k + 1) / (2 * (k - 1)));
}

/// F08-12 isentropic nozzle mass flow from [pUp] to [pDown] (Pa abs). Subcritical
/// (p_down/p_up > r*): ṁ = C_d·A·p0·sqrt(2k/(k−1)·M/(Z·R·T0)·(r^(2/k) − r^((k+1)/k))); at or below the
/// critical ratio r* = (2/(k+1))^(k/(k−1)) the flow is choked and equals [nozzleChokedMassFlow].
///
/// [beta] = d/D > 0 includes the velocity of approach (static state [pUp], [tK] in the upstream pipe):
/// the term under the root is divided by 1 − β⁴·r^(2/k). For r → 1 this is the incompressible factor
/// E = 1/sqrt(1 − β⁴) of differential-pressure flow meters.
({double m, bool choked}) nozzleMassFlow(
    {required double pUp,
    required double pDown,
    required double tK,
    required double k,
    required double molarMass,
    required double cdArea,
    double z = 1,
    double beta = 0}) {
  if (!(pUp > 0) || pDown >= pUp) return (m: 0.0, choked: false);
  final r = math.max(0.0, pDown) / pUp;
  if (r <= criticalPressureRatioApproach(k, beta)) {
    return (
      m: nozzleChokedMassFlow(
          pUp: pUp, tK: tK, k: k, molarMass: molarMass, cdArea: cdArea, z: z, beta: beta),
      choked: true
    );
  }
  var term = math.pow(r, 2 / k) - math.pow(r, (k + 1) / k);
  if (beta > 0) term /= 1 - math.pow(beta, 4) * math.pow(r, 2 / k);
  final m = cdArea * pUp * math.sqrt(2 * k / (k - 1) * molarMass / (z * rGas * tK) * math.max(0, term));
  return (m: m, choked: false);
}

// ───────────────────────────── control valve (IEC 60534-2-1, compressible flow) ─────────────────────────────

/// F04-13: Kv = 0.86497767·Cv.
const double kvPerCv = 0.86497767;

/// IEC 60534-2-1 specific heat ratio factor F_k = k/1.40.
double valveFk(double k) => k / 1.4;

/// IEC 60534-2-1 choked pressure-drop ratio x_choked = F_k·x_T (x = Δp/p1). Above 1 the valve cannot
/// choke, so the value is limited to 1.
double valveChokedX(double k, double xT) => math.min(1.0, valveFk(k) * xT);

/// IEC 60534-2-1 expansion factor Y = 1 − x/(3·F_k·x_T), with x limited to the choked value (Y ≥ 2/3).
double valveExpansionFactor(double x, double k, double xT) =>
    1 - math.min(x, valveChokedX(k, xT)) / (3 * valveFk(k) * xT);

/// IEC 60534-2-1 gas flow through a control valve: W = Kv·N6·Y·sqrt(x·p1·ρ1), choked at x ≥ F_k·x_T.
///
/// In SI: ṁ [kg/s] = Kv/36000·Y·sqrt(x·p1·ρ1) with p1 in Pa abs and ρ1 = p1·M/(Z1·R·T1) in kg/m³; the
/// constant follows from the definition of Kv (1 m³/h of water, 1000 kg/m³, at 1 bar:
/// ṁ = Kv/3600·sqrt(1000·ρ·Δp/10⁵)) and equals N6 = 31.6 in kg/h, bar, kg/m³. Line-size valve (F_P = 1),
/// turbulent flow (F_R = 1). [kv] m³/h at 1 bar, [xT] maker's value, [z] at the valve inlet.
({double m, bool choked, double x, double y}) valveMassFlow(
    {required double pUp,
    required double pDown,
    required double tK,
    required double k,
    required double molarMass,
    required double kv,
    required double xT,
    double z = 1}) {
  if (!(pUp > 0) || pDown >= pUp) return (m: 0.0, choked: false, x: 0.0, y: 1.0);
  final x = (pUp - math.max(0.0, pDown)) / pUp;
  final xc = valveChokedX(k, xT);
  final y = valveExpansionFactor(x, k, xT);
  final rho1 = gasDensity(pUp, tK, molarMass, z: z);
  return (
    m: kv / 36000 * y * math.sqrt(math.min(x, xc) * pUp * rho1),
    choked: x >= valveFk(k) * xT,
    x: x,
    y: y,
  );
}

/// IEC 60534-2-1 required flow coefficient Kv for [massFlow] (kg/s) from [pUp] to [pDown]; inverse of
/// [valveMassFlow]. Infinite when there is no pressure drop.
double valveRequiredKv(
    {required double pUp,
    required double pDown,
    required double tK,
    required double k,
    required double molarMass,
    required double massFlow,
    required double xT,
    double z = 1}) {
  final m1 = valveMassFlow(pUp: pUp, pDown: pDown, tK: tK, k: k, molarMass: molarMass, kv: 1, xT: xT, z: z).m;
  return m1 > 0 ? massFlow / m1 : double.infinity;
}

/// Restriction state of a solved line.
class RestrictionResult {
  const RestrictionResult({
    required this.pUp,
    required this.pDown,
    required this.criticalRatio,
    required this.choked,
    required this.massFlowChoked,
    required this.z,
    required this.spec,
    this.beta = 0,
    this.x = double.nan,
    this.xChoked = double.nan,
    this.y = double.nan,
  });

  /// The restriction itself (with the solved Kv/bore when that was the unknown).
  final GasRestriction spec;

  /// Orifice: diameter ratio β = d/D used for the velocity of approach (0 = not included).
  final double beta;

  /// Valve: pressure-drop ratio x = Δp/p1, its choked limit F_k·x_T and the expansion factor Y (NaN for
  /// an orifice).
  final double x, xChoked, y;

  /// Upstream / downstream pressure, Pa abs. When [choked], [pDown] is the line pressure on that side
  /// (any value ≤ r*·p_up gives the same flow).
  final double pUp, pDown;

  /// Critical pressure ratio r*: F08-12 for an orifice (β included when used), 1 − F_k·x_T for a valve.
  final double criticalRatio;
  final bool choked;

  /// Critical mass flow at [pUp], kg/s (the most this restriction passes at that upstream pressure).
  final double massFlowChoked;

  /// Z at the upstream pressure.
  final double z;

  double get ratio => pUp > 0 ? pDown / pUp : double.nan;
  double get dp => pUp - pDown;
}

// ───────────────────────────── single gas pipe ─────────────────────────────

/// The seven isothermal flow equations (research F08-1, F08-3…F08-8; AG-130, TB-050, MB-011).
enum GasEquation { general, complete, aga, weymouth, panhandleA, panhandleB, igt }

/// Unknown solved for (TB-023/TB-030, MB-056…MB-059).
///
/// [restrictionSize]: all line data are given; the required valve Kv or orifice bore is solved.
enum GasUnknown { outletPressure, inletPressure, flow, diameter, length, restrictionSize }

/// Elevation treatment: F08-2 average density (default) or F08-9 s-parameter.
enum ElevationMethod { averageDensity, sParameter }

/// Solver failures.
enum GasError {
  /// Missing or non-physical input.
  invalidInput,

  /// No pressure/size/length can carry the requested flow (e.g. flow too large for the inlet pressure).
  noSolution,

  /// Isothermal choking (outlet velocity ≥ isothermal speed of sound): the flow cannot be carried.
  choked,

  /// Iteration did not converge.
  notConverged,

  /// The restriction (valve/orifice) is choked and cannot pass the requested flow at the available
  /// upstream pressure ([GasPipeResult.massFlowMax] holds the limit).
  restrictionChoked,

  /// A restriction needs the specific heat ratio k of the gas.
  missingK,

  /// Orifice with velocity of approach: the bore must be smaller than the pipe bore.
  restrictionBore,
}

/// Engineering warnings (UI translates them).
enum GasWarning {
  laminar,
  transition,
  highMach,
  nearChoke,
  kineticTerm,
  highVelocity,
  belowAtmosphere,
  notNaturalGas,
  zCorrelationNotNaturalGas,
  zOutOfRange,
  zMethodFallback,
  reynoldsOutsideRange,
  agaLowReynolds,
  sParameterComplete,

  /// Critical (choked) flow at the restriction: the flow is limited and independent of the
  /// downstream pressure.
  restrictionChoked,

  /// Restriction bore larger than 0.75·D: the approach velocity (neglected) is no longer small.
  restrictionLargeBore,

  /// Velocity of approach included, but β = d/D is above 0.75: outside the range where published
  /// discharge coefficients hold.
  restrictionBeta,
}

/// Gas properties used by the pipe solver.
class GasFluid {
  const GasFluid({required this.molarMass, required this.viscosity, this.k, this.record});

  /// Builds the fluid of a built-in gas at the flow temperature (viscosity and k from the calculator
  /// at [pPa]).
  factory GasFluid.fromRecord(GasRecord g, double tK, {double pPa = pStdAtm}) {
    final st = gasState(g, tK, pPa, zMethod: ZMethod.ideal);
    return GasFluid(
        molarMass: g.molarMass, viscosity: st.viscosity, k: st.k.isNaN ? null : st.k, record: g);
  }

  /// Molar mass, kg/mol.
  final double molarMass;

  /// Dynamic viscosity, Pa·s.
  final double viscosity;

  /// Specific heat ratio cp/cv (optional; enables the adiabatic speed of sound and Mach number).
  final double? k;

  /// Source record (critical data for Peng-Robinson Z, natural-gas flag), null for a custom gas.
  final GasRecord? record;

  /// Specific gravity G = M/M_air.
  double get sg => molarMass / mAir;

  bool get naturalGasLike =>
      record?.naturalGas == true ||
      record?.id == 'methane' ||
      ((record == null || record!.userDefined) && sg >= 0.55 && sg <= 0.9);
}

/// Single gas pipe input. All SI; pressures absolute.
class GasPipeInput {
  const GasPipeInput({
    this.equation = GasEquation.general,
    this.unknown = GasUnknown.outletPressure,
    required this.gas,
    required this.tK,
    this.p1 = 0,
    this.p2 = 0,
    this.massFlow = 0,
    this.d = 0,
    this.length = 0,
    this.roughness = 0,
    this.z1 = 0,
    this.z2 = 0,
    this.kFittings = 0,
    this.efficiency = 1,
    this.dragFactor = 0.96,
    this.zMethod = ZMethod.ideal,
    this.zFixed = 1,
    this.fixedFriction,
    this.pAtm = pStdAtm,
    this.base = const StdCondition('15C', 288.15, 101325, '15 °C · 101.325 kPa a'),
    this.elevation = ElevationMethod.averageDensity,
    this.restriction,
  });

  final GasEquation equation;
  final GasUnknown unknown;
  final GasFluid gas;

  /// Flow (average) temperature, K.
  final double tK;

  /// Inlet / outlet pressure, Pa abs.
  final double p1;
  final double p2;

  /// Mass flow, kg/s (convert standard flows with [stdFlowToMass]).
  final double massFlow;

  /// Inner diameter, pipe length, absolute roughness — m.
  final double d;
  final double length;
  final double roughness;

  /// Inlet / outlet elevation, m.
  final double z1;
  final double z2;

  /// Sum of fitting K values (converted to equivalent length, TB-056).
  final double kFittings;

  /// Pipeline efficiency E (Weymouth, Panhandle A/B, IGT), ≤ 1 typically.
  final double efficiency;

  /// AGA drag factor D_f (0.90…0.99, default 0.96).
  final double dragFactor;
  final ZMethod zMethod;
  final double zFixed;

  /// Fixed Darcy friction factor (General, Complete, AGA); null = computed.
  final double? fixedFriction;

  /// Local atmospheric pressure, Pa: gauge conversions and the below-atmosphere warning only
  /// (all equations work in absolute pressure; CNGA uses its own 14.696 psia base).
  final double pAtm;

  /// Standard condition for standard volume flows and the empirical equations' T_b, P_b.
  final StdCondition base;
  final ElevationMethod elevation;

  /// Optional valve/orifice in series with the pipe (null = plain pipe).
  final GasRestriction? restriction;

  GasPipeInput copyWith({
    GasEquation? equation,
    GasUnknown? unknown,
    GasFluid? gas,
    double? tK,
    double? p1,
    double? p2,
    double? massFlow,
    double? d,
    double? length,
    double? roughness,
    double? z1,
    double? z2,
    double? kFittings,
    double? efficiency,
    double? dragFactor,
    ZMethod? zMethod,
    double? zFixed,
    double? fixedFriction,
    bool clearFixedFriction = false,
    double? pAtm,
    StdCondition? base,
    ElevationMethod? elevation,
    GasRestriction? restriction,
    bool clearRestriction = false,
  }) =>
      GasPipeInput(
        equation: equation ?? this.equation,
        unknown: unknown ?? this.unknown,
        gas: gas ?? this.gas,
        tK: tK ?? this.tK,
        p1: p1 ?? this.p1,
        p2: p2 ?? this.p2,
        massFlow: massFlow ?? this.massFlow,
        d: d ?? this.d,
        length: length ?? this.length,
        roughness: roughness ?? this.roughness,
        z1: z1 ?? this.z1,
        z2: z2 ?? this.z2,
        kFittings: kFittings ?? this.kFittings,
        efficiency: efficiency ?? this.efficiency,
        dragFactor: dragFactor ?? this.dragFactor,
        zMethod: zMethod ?? this.zMethod,
        zFixed: zFixed ?? this.zFixed,
        fixedFriction: clearFixedFriction ? null : (fixedFriction ?? this.fixedFriction),
        pAtm: pAtm ?? this.pAtm,
        base: base ?? this.base,
        elevation: elevation ?? this.elevation,
        restriction: clearRestriction ? null : (restriction ?? this.restriction),
      );
}

/// Single gas pipe result. [error] null = valid. When [error] is [GasError.choked] the numbers describe
/// the limiting (maximum) state where available.
class GasPipeResult {
  GasPipeResult._({
    required this.input,
    this.error,
    this.warnings = const [],
    this.p1 = double.nan,
    this.p2 = double.nan,
    this.massFlow = double.nan,
    this.d = double.nan,
    this.length = double.nan,
    this.pAvg = double.nan,
    this.zAvg = double.nan,
    this.zIn = double.nan,
    this.zOut = double.nan,
    this.rhoIn = double.nan,
    this.rhoOut = double.nan,
    this.rhoAvg = double.nan,
    this.vIn = double.nan,
    this.vOut = double.nan,
    this.re = double.nan,
    this.f = double.nan,
    this.sonicIn = double.nan,
    this.sonicOut = double.nan,
    this.sonicIsoOut = double.nan,
    this.machIn = double.nan,
    this.machOut = double.nan,
    this.dpFriction = double.nan,
    this.dpFittings = double.nan,
    this.dpElevation = double.nan,
    this.leFittings = double.nan,
    this.lengthEffective = double.nan,
    this.s = 0,
    this.qStd = double.nan,
    this.qIn = double.nan,
    this.qOut = double.nan,
    this.lMax = double.nan,
    this.massFlowMax = double.nan,
    this.restriction,
    double? pipeP1,
    double? pipeP2,
  })  : pipeP1 = pipeP1 ?? p1,
        pipeP2 = pipeP2 ?? p2;

  final GasPipeInput input;
  final GasError? error;
  final List<GasWarning> warnings;

  /// Pressures Pa abs, mass flow kg/s, lengths m.
  final double p1, p2, massFlow, d, length;
  final double pAvg, zAvg, zIn, zOut;
  final double rhoIn, rhoOut, rhoAvg;
  final double vIn, vOut;
  final double re;

  /// Darcy friction factor used (for Weymouth/Panhandle/IGT: the equivalent f that makes the General
  /// equation give the same flow).
  final double f;

  /// Adiabatic speed of sound at inlet/outlet (NaN without k), isothermal speed at outlet, m/s.
  final double sonicIn, sonicOut, sonicIsoOut;

  /// Mach numbers (adiabatic speed of sound; isothermal speed when k is unknown).
  final double machIn, machOut;

  /// Pressure-drop split, Pa: pipe friction, fittings, elevation (sum = p1 − p2).
  final double dpFriction, dpFittings, dpElevation;

  /// Fitting equivalent length and total effective length, m.
  final double leFittings, lengthEffective;

  /// F08-9 elevation parameter (s-method only).
  final double s;

  /// Standard volume flow at the base condition (std m³/s) and actual volume flows at inlet/outlet (m³/s).
  final double qStd, qIn, qOut;

  /// F08-13 isothermal limiting length from inlet conditions (m), NaN without k.
  final double lMax;

  /// Complete equation: maximum (choked) mass flow for the given inlet state, kg/s. With a restriction
  /// that cannot pass the flow ([GasError.restrictionChoked]): the most the line passes, kg/s.
  final double massFlowMax;

  /// Restriction state (null without a restriction).
  final RestrictionResult? restriction;

  /// Pressures at the pipe ends, Pa abs (equal to [p1]/[p2] without a restriction). Densities,
  /// velocities, Mach numbers and the friction/fittings/elevation split refer to the pipe.
  final double pipeP1, pipeP2;

  bool get ok => error == null;

  /// Total pressure drop of the line (pipe + restriction), Pa.
  double get dp => p1 - p2;

  /// Pressure drop across the restriction, Pa (0 without one).
  double get dpRestriction => restriction?.dp ?? 0;

  GasPipeResult _asLine(GasPipeInput line,
          {required double p1,
          required double p2,
          required RestrictionResult? restriction,
          GasError? error,
          List<GasWarning> extraWarnings = const [],
          double? massFlowMax}) =>
      GasPipeResult._(
        input: line,
        error: error ?? this.error,
        warnings: [...warnings, for (final w in extraWarnings) if (!warnings.contains(w)) w],
        p1: p1,
        p2: p2,
        massFlow: massFlow,
        d: d,
        length: length,
        pAvg: pAvg,
        zAvg: zAvg,
        zIn: zIn,
        zOut: zOut,
        rhoIn: rhoIn,
        rhoOut: rhoOut,
        rhoAvg: rhoAvg,
        vIn: vIn,
        vOut: vOut,
        re: re,
        f: f,
        sonicIn: sonicIn,
        sonicOut: sonicOut,
        sonicIsoOut: sonicIsoOut,
        machIn: machIn,
        machOut: machOut,
        dpFriction: dpFriction,
        dpFittings: dpFittings,
        dpElevation: dpElevation,
        leFittings: leFittings,
        lengthEffective: lengthEffective,
        s: s,
        qStd: qStd,
        qIn: qIn,
        qOut: qOut,
        lMax: lMax,
        massFlowMax: massFlowMax ?? this.massFlowMax,
        restriction: restriction,
        pipeP1: this.p1,
        pipeP2: this.p2,
      );

  /// Transmission factor F = 2/sqrt(f) (F08-10).
  double get transmission => f > 0 ? transmissionFactor(f) : double.nan;
}

class _Eval {
  const _Eval(this.m, this.f, this.re, this.z, this.pa, this.rhoAvg, this.p2h, this.s, this.le,
      this.lfit, this.zOutOfRange, this.fallback);
  final double m, f, re, z, pa, rhoAvg, p2h, s, le, lfit;
  final bool zOutOfRange, fallback;
}

double _rhoB(GasPipeInput i) => stdDensity(i.gas.molarMass, i.base);

bool _isEmpirical(GasEquation e) =>
    e == GasEquation.weymouth ||
    e == GasEquation.panhandleA ||
    e == GasEquation.panhandleB ||
    e == GasEquation.igt;

({double z, bool out, bool fallback}) _zAt(GasPipeInput i, double p) {
  // Z is a function of the absolute pressure only: CNGA keeps its 14.696 psia gauge base (pStdAtm);
  // the local atmosphere [GasPipeInput.pAtm] must not change the equation of state.
  final r = zFactor(i.zMethod, p, i.tK, i.gas.sg, record: i.gas.record, zFixed: i.zFixed);
  final fallback = i.zMethod == ZMethod.pengRobinson &&
      (i.gas.record == null || !hasCriticalData(i.gas.record!));
  return (z: r.z, out: r.outOfRange && !fallback, fallback: fallback);
}

double _pipeFriction(GasPipeInput i, double re, double d) {
  if (i.fixedFriction != null && !_isEmpirical(i.equation)) return i.fixedFriction!;
  if (i.equation == GasEquation.aga && re >= 4000) {
    return agaFriction(re, d, i.roughness, i.dragFactor).f;
  }
  return frictionFactor(re, d > 0 ? i.roughness / d : 0);
}

/// Q (std m³/day) of the empirical equations F08-5…F08-8, mixed units: P kPa a, T K, L km, D mm.
double _empiricalQ(GasEquation e, GasPipeInput i, double p1kPa, double p2kPa, double es,
    double lKm, double z, double dMm) {
  final tb = i.base.tK, pb = i.base.pPa / 1000, tf = i.tK, g = i.gas.sg, ef = i.efficiency;
  final dp2 = p1kPa * p1kPa - es * p2kPa * p2kPa;
  switch (e) {
    case GasEquation.weymouth: // F08-5
      return 3.7435e-3 * ef * (tb / pb) * math.sqrt(dp2 / (g * tf * lKm * z)) * math.pow(dMm, 2.667);
    case GasEquation.panhandleA: // F08-6
      return 4.5965e-3 *
          ef *
          math.pow(tb / pb, 1.0788) *
          math.pow(dp2 / (math.pow(g, 0.8539) * tf * lKm * z), 0.5394) *
          math.pow(dMm, 2.6182);
    case GasEquation.panhandleB: // F08-7
      return 1.002e-2 *
          ef *
          math.pow(tb / pb, 1.02) *
          math.pow(dp2 / (math.pow(g, 0.961) * tf * lKm * z), 0.51) *
          math.pow(dMm, 2.53);
    case GasEquation.igt: // F08-8, μ in Poise, no Z
      final muP = i.gas.viscosity * 10;
      return 1.2822e-3 *
          ef *
          (tb / pb) *
          math.pow(dp2 / (math.pow(g, 0.8) * tf * lKm * math.pow(muP, 0.2)), 0.555) *
          math.pow(dMm, 2.667);
    default:
      return double.nan;
  }
}

/// Mass flow of the General equation (F08-1 in SI): ṁ² = π²/16·(P1² − e^s·P2²)·D⁵·M/(f·L·Z·R·T).
double _generalMass(double p1, double p2, double es, double d, double m, double f, double l,
    double z, double tK) {
  final dp2 = p1 * p1 - es * p2 * p2;
  if (dp2 <= 0) return 0;
  return math.sqrt(math.pi * math.pi / 16 * dp2 * math.pow(d, 5) * m / (f * l * z * rGas * tK));
}

/// Core evaluation: mass flow carried between [p1] and [p2] (abs) for diameter [d] and length [len].
_Eval _evalFlow(GasPipeInput i, double p1, double p2, double d, double len) {
  final m = i.gas.molarMass, t = i.tK;
  final pa = averagePressure(p1, p2);
  final zr = _zAt(i, pa);
  final z = zr.z;
  final dz = i.z2 - i.z1;
  final rhoAvg = gasDensity(pa, t, m, z: z);
  final useS = i.elevation == ElevationMethod.sParameter && i.equation != GasEquation.complete;
  var p2h = p2;
  var s = 0.0;
  if (useS) {
    s = elevationS(i.gas.sg, dz, t, z);
  } else {
    p2h = p2 + rhoAvg * gAcc * dz;
  }
  final es = math.exp(s);
  final le = sEquivalentLength(len, s);
  if (p2h * math.sqrt(es) >= p1 || p2h <= 0 || d <= 0 || len < 0) {
    return _Eval(0, double.nan, 0, z, pa, rhoAvg, p2h, s, le, 0, zr.out, zr.fallback);
  }
  final area = math.pi * d * d / 4;
  final mu = i.gas.viscosity;
  double massOf(double f, double ltot) {
    switch (i.equation) {
      case GasEquation.general:
      case GasEquation.aga:
        return _generalMass(p1, p2h, es, d, m, f, ltot, z, t);
      case GasEquation.complete: // F08-3 in SI (Pa): w = A·sqrt((p1² − p2²)/(V̄1·p1·(fL/D + 2·ln(p1/p2))))
        final v1p1 = z * rGas * t / m; // V̄1·p1
        return area *
            math.sqrt((p1 * p1 - p2h * p2h) / (v1p1 * (f * ltot / d + 2 * math.log(p1 / p2h))));
      default:
        final q = _empiricalQ(i.equation, i, p1 / 1000, p2h / 1000, es, ltot / 1000, z, d * 1000);
        return q / 86400 * _rhoB(i);
    }
  }

  final empirical = _isEmpirical(i.equation);
  // initial guess: General with f = 0.02
  var mdot = _generalMass(p1, p2h, es, d, m, 0.02, math.max(le, d), z, t);
  if (!(mdot > 0)) mdot = 1e-6;
  var f = 0.02, re = 0.0, lfit = 0.0;
  if (empirical && i.kFittings <= 0) {
    mdot = massOf(double.nan, le);
    re = 4 * mdot / (math.pi * d * mu);
  } else {
    for (var it = 0; it < 300; it++) {
      re = 4 * mdot / (math.pi * d * mu);
      f = _pipeFriction(i, re, d);
      lfit = fittingEquivalentLength(i.kFittings, d, f);
      final ltot = le + lfit;
      if (ltot <= 0) {
        return _Eval(double.infinity, f, re, z, pa, rhoAvg, p2h, s, le, lfit, zr.out, zr.fallback);
      }
      var next = massOf(f, ltot);
      if (it > 50) next = 0.5 * (next + mdot); // damping for the laminar/transition corner
      final done = (next - mdot).abs() <= 1e-13 * next;
      mdot = next;
      if (done) break;
    }
    re = 4 * mdot / (math.pi * d * mu);
  }
  if (empirical) {
    // equivalent Darcy f: General equation (same lengths) with f = 1 → f_eq = (ṁ_gen,1/ṁ)²
    final ltot = le + lfit;
    final g1 = _generalMass(p1, p2h, es, d, m, 1, ltot, z, t);
    f = mdot > 0 ? math.pow(g1 / mdot, 2).toDouble() : double.nan;
  }
  return _Eval(mdot, f, re, z, pa, rhoAvg, p2h, s, le, lfit, zr.out, zr.fallback);
}

/// Monotone bisection of [fn](x) = [target] on [lo, hi]. [increasing]: fn increases with x.
double _bisect(double Function(double) fn, double lo, double hi, double target,
    {required bool increasing, bool logScale = false}) {
  for (var it = 0; it < 400; it++) {
    final mid = logScale ? math.sqrt(lo * hi) : 0.5 * (lo + hi);
    final v = fn(mid);
    if ((v < target) == increasing) {
      lo = mid;
    } else {
      hi = mid;
    }
    if ((hi - lo).abs() <= 1e-14 * hi.abs()) break;
  }
  return 0.5 * (lo + hi);
}

/// Complete equation: outlet pressure at which the flow formula peaks (isothermal choking, v2 = c_iso),
/// found by golden-section search on ln(p2). Returns (p2*, ṁ_max).
({double p2, double m}) _completePeak(GasPipeInput i, double p1, double d, double len) {
  var a = math.log(p1 * 1e-6), b = math.log(p1 * (1 - 1e-12));
  const gr = 0.6180339887498949;
  double fm(double x) => _evalFlow(i, p1, math.exp(x), d, len).m;
  var c = b - gr * (b - a), e = a + gr * (b - a);
  var fc = fm(c), fe = fm(e);
  for (var it = 0; it < 200; it++) {
    if (fc > fe) {
      b = e;
      e = c;
      fe = fc;
      c = b - gr * (b - a);
      fc = fm(c);
    } else {
      a = c;
      c = e;
      fc = fe;
      e = a + gr * (b - a);
      fe = fm(e);
    }
    if ((b - a).abs() < 1e-12) break;
  }
  final x = 0.5 * (a + b);
  return (p2: math.exp(x), m: fm(x));
}

GasPipeResult _fail(GasPipeInput i, GasError e) => GasPipeResult._(input: i, error: e);

bool _pos(double v) => v.isFinite && v > 0;

GasError? _validate(GasPipeInput i) {
  final u = i.unknown;
  if (!_pos(i.tK) || !_pos(i.gas.molarMass) || !_pos(i.gas.viscosity)) return GasError.invalidInput;
  if (u != GasUnknown.inletPressure && !_pos(i.p1)) return GasError.invalidInput;
  if (u != GasUnknown.outletPressure && !_pos(i.p2)) return GasError.invalidInput;
  if (u != GasUnknown.flow && !_pos(i.massFlow)) return GasError.invalidInput;
  if (u != GasUnknown.diameter && !_pos(i.d)) return GasError.invalidInput;
  if (u != GasUnknown.length && !_pos(i.length)) return GasError.invalidInput;
  if (!(i.roughness >= 0) || !i.roughness.isFinite) return GasError.invalidInput;
  if (!(i.kFittings >= 0)) return GasError.invalidInput;
  if (!_pos(i.efficiency) || i.efficiency > 1.5) return GasError.invalidInput;
  if (!_pos(i.dragFactor) || i.dragFactor > 1.2) return GasError.invalidInput;
  if (i.zMethod == ZMethod.fixed && (!_pos(i.zFixed) || i.zFixed > 3)) return GasError.invalidInput;
  if (i.fixedFriction != null && !_pos(i.fixedFriction!)) return GasError.invalidInput;
  if (!_pos(i.base.tK) || !_pos(i.base.pPa) || !_pos(i.pAtm)) return GasError.invalidInput;
  if (!i.z1.isFinite || !i.z2.isFinite) return GasError.invalidInput;
  final rs = i.restriction;
  if (u == GasUnknown.restrictionSize && rs == null) return GasError.invalidInput;
  if (rs != null) {
    if (u != GasUnknown.restrictionSize && !_pos(rs.size)) return GasError.invalidInput;
    if (rs.isValve && (!_pos(rs.xT) || rs.xT > 1)) return GasError.invalidInput;
    if (!rs.isValve && (!_pos(rs.cd) || rs.cd > 1.2)) return GasError.invalidInput;
    final k = i.gas.k;
    if (k == null || !k.isFinite || k <= 1) return GasError.missingK;
    if (rs.approach && u != GasUnknown.diameter && u != GasUnknown.restrictionSize && rs.d >= i.d) {
      return GasError.restrictionBore;
    }
  }
  if (u == GasUnknown.flow && i.p2 >= i.p1) return GasError.noSolution;
  if (u == GasUnknown.diameter || u == GasUnknown.length || u == GasUnknown.restrictionSize) {
    if (i.p2 >= i.p1) return GasError.noSolution;
  }
  return null;
}

/// Solves a single isothermal gas pipe for [GasPipeInput.unknown] (F08-1…F08-9, F08-11, F08-13, F08-16).
///
/// With [GasPipeInput.restriction] the valve/orifice is solved in series with the pipe (orifice: F08-12
/// isentropic nozzle; control valve: IEC 60534-2-1): choked restrictions limit the flow and are flagged.
GasPipeResult solveGasPipe(GasPipeInput i) {
  final v = _validate(i);
  if (v != null) return _fail(i, v);
  if (i.restriction != null) return _solveWithRestriction(i);
  var p1 = i.p1, p2 = i.p2, m = i.massFlow, d = i.d, len = i.length;
  final complete = i.equation == GasEquation.complete;
  double mMax = double.nan;
  switch (i.unknown) {
    case GasUnknown.flow:
      final ev = _evalFlow(i, p1, p2, d, len);
      if (!(ev.m > 0)) return _fail(i, GasError.noSolution);
      m = ev.m;
      if (complete) {
        final pk = _completePeak(i, p1, d, len);
        mMax = pk.m;
        if (p2 < pk.p2) {
          // below the critical outlet pressure the flow is choked at its maximum
          return _result(i, p1, pk.p2, pk.m, d, len, error: GasError.choked, mMax: mMax);
        }
      }
    case GasUnknown.outletPressure:
      double fn(double x) => _evalFlow(i, p1, x, d, len).m;
      var lo = p1 * 1e-6;
      if (complete) {
        final pk = _completePeak(i, p1, d, len);
        mMax = pk.m;
        if (pk.m < m) {
          return _result(i, p1, pk.p2, pk.m, d, len, error: GasError.choked, mMax: mMax);
        }
        lo = pk.p2;
      } else if (fn(lo) < m) {
        return _fail(i, GasError.noSolution);
      }
      p2 = _bisect(fn, lo, p1, m, increasing: false);
    case GasUnknown.inletPressure:
      double fn(double x) => _evalFlow(i, x, p2, d, len).m;
      var hi = math.max(p2 * 2, p2 + 1e5);
      var n = 0;
      while (fn(hi) < m && n < 80) {
        hi *= 2;
        n++;
      }
      if (fn(hi) < m) return _fail(i, GasError.noSolution);
      p1 = _bisect(fn, p2, hi, m, increasing: true);
    case GasUnknown.diameter:
      double fn(double x) => _evalFlow(i, p1, p2, x, len).m;
      var lo = 1e-5, hi = 1.0;
      var n = 0;
      while (fn(hi) < m && n < 40) {
        hi *= 2;
        n++;
      }
      if (fn(hi) < m) return _fail(i, GasError.noSolution);
      while (fn(lo) > m && lo > 1e-9) {
        lo /= 10;
      }
      d = _bisect(fn, lo, hi, m, increasing: true, logScale: true);
    case GasUnknown.length:
      double fn(double x) => _evalFlow(i, p1, p2, d, x).m;
      var lo = 1e-6, hi = 1000.0;
      if (fn(lo) < m) return _fail(i, GasError.noSolution);
      var n = 0;
      while (fn(hi) > m && n < 60) {
        hi *= 4;
        n++;
      }
      if (fn(hi) > m) return _fail(i, GasError.noSolution);
      len = _bisect(fn, lo, hi, m, increasing: false, logScale: true);
    case GasUnknown.restrictionSize: // only with a restriction (validated)
      return _fail(i, GasError.invalidInput);
  }
  if (complete && i.unknown != GasUnknown.flow && i.unknown != GasUnknown.outletPressure) {
    mMax = _completePeak(i, p1, d, len).m;
  }
  return _result(i, p1, p2, m, d, len, mMax: mMax);
}

GasPipeResult _result(GasPipeInput i, double p1, double p2, double m, double d, double len,
    {GasError? error, double mMax = double.nan}) {
  final ev = _evalFlow(i, p1, p2, d, len);
  final gas = i.gas;
  final t = i.tK, mm = gas.molarMass;
  final zi = _zAt(i, p1), zo = _zAt(i, p2);
  final rhoIn = gasDensity(p1, t, mm, z: zi.z), rhoOut = gasDensity(p2, t, mm, z: zo.z);
  final area = math.pi * d * d / 4;
  final vIn = m / (rhoIn * area), vOut = m / (rhoOut * area);
  final k = gas.k;
  final cIn = k != null ? sonicSpeed(k, zi.z, t, mm) : double.nan;
  final cOut = k != null ? sonicSpeed(k, zo.z, t, mm) : double.nan;
  final cIsoIn = sonicSpeedIsothermal(zi.z, t, mm);
  final cIsoOut = sonicSpeedIsothermal(zo.z, t, mm);
  final machIn = vIn / (k != null ? cIn : cIsoIn);
  final machOut = vOut / (k != null ? cOut : cIsoOut);
  final re = 4 * m / (math.pi * d * gas.viscosity);
  final f = ev.f;
  final dz = i.z2 - i.z1;
  final dpTotal = p1 - p2;
  double dpElev;
  if (i.elevation == ElevationMethod.sParameter && i.equation != GasEquation.complete) {
    dpElev = p2 * (math.exp(ev.s / 2) - 1);
  } else {
    dpElev = ev.rhoAvg * gAcc * dz;
  }
  final dpFric = dpTotal - dpElev;
  final ltot = ev.le + ev.lfit;
  final fitShare = ltot > 0 ? ev.lfit / ltot : 0.0;
  double lMax = double.nan;
  if (k != null && f > 0 && machIn > 0) {
    final x = isothermalFlMaxOverD(machIn, k);
    if (x.isFinite && x > 0) lMax = x * d / f;
  }

  final w = <GasWarning>[];
  var err = error;
  if (err == null && vOut >= cIsoOut) err = GasError.choked;
  if (re < 2000) {
    w.add(GasWarning.laminar);
  } else if (re < 4000) {
    w.add(GasWarning.transition);
  }
  final isoOut = vOut / cIsoOut;
  if (err == null && isoOut > 0.8) w.add(GasWarning.nearChoke);
  if (machOut > 0.3) w.add(GasWarning.highMach);
  if (i.equation != GasEquation.complete && f > 0 && p2 > 0) {
    final kin = 2 * math.log(p1 / p2);
    final fric = f * ltot / d;
    if (fric > 0 && kin / fric > 0.05) w.add(GasWarning.kineticTerm);
  }
  if (vOut > 20) w.add(GasWarning.highVelocity);
  if (p2 < i.pAtm) w.add(GasWarning.belowAtmosphere);
  final empiricalOrAga = _isEmpirical(i.equation) || i.equation == GasEquation.aga;
  if (empiricalOrAga && !gas.naturalGasLike) w.add(GasWarning.notNaturalGas);
  // a user gas with T_c and P_c but no ω has nothing better than the corresponding-states fits
  final ownCritical = gas.record != null && gas.record!.tcK != null && gas.record!.omega == null;
  final corr = i.zMethod == ZMethod.cnga ||
      ((i.zMethod == ZMethod.dak || i.zMethod == ZMethod.papay) && !ownCritical);
  if (corr && !gas.naturalGasLike) w.add(GasWarning.zCorrelationNotNaturalGas);
  if (ev.zOutOfRange || zi.out || zo.out) w.add(GasWarning.zOutOfRange);
  if (ev.fallback) w.add(GasWarning.zMethodFallback);
  if (i.equation == GasEquation.panhandleA && (re < 5e6 || re > 11e6)) {
    w.add(GasWarning.reynoldsOutsideRange);
  }
  if (i.equation == GasEquation.panhandleB && (re < 4e6 || re > 40e6)) {
    w.add(GasWarning.reynoldsOutsideRange);
  }
  if (i.equation == GasEquation.aga && re < 4000) w.add(GasWarning.agaLowReynolds);
  if (i.equation == GasEquation.complete && i.elevation == ElevationMethod.sParameter && dz != 0) {
    w.add(GasWarning.sParameterComplete);
  }

  return GasPipeResult._(
    input: i,
    error: err,
    warnings: w,
    p1: p1,
    p2: p2,
    massFlow: m,
    d: d,
    length: len,
    pAvg: ev.pa,
    zAvg: ev.z,
    zIn: zi.z,
    zOut: zo.z,
    rhoIn: rhoIn,
    rhoOut: rhoOut,
    rhoAvg: ev.rhoAvg,
    vIn: vIn,
    vOut: vOut,
    re: re,
    f: f,
    sonicIn: cIn,
    sonicOut: cOut,
    sonicIsoOut: cIsoOut,
    machIn: machIn,
    machOut: machOut,
    dpFriction: dpFric * (1 - fitShare),
    dpFittings: dpFric * fitShare,
    dpElevation: dpElev,
    leFittings: ev.lfit,
    lengthEffective: ltot,
    s: ev.s,
    qStd: massToStdFlow(m, mm, i.base),
    qIn: m / rhoIn,
    qOut: m / rhoOut,
    lMax: lMax,
    massFlowMax: mMax,
  );
}

// ───────────────────────────── line with a restriction ─────────────────────────────

double _zUp(GasPipeInput i, double pUp) => _zAt(i, pUp).z;

/// Diameter ratio used for the velocity of approach; 0 = not included (valve, option off, or the pipe
/// bore is not known yet).
double _beta(GasPipeInput i) {
  final rs = i.restriction!;
  if (rs.isValve || !rs.approach || !(i.d > 0)) return 0;
  return math.min(rs.d / i.d, 1 - 1e-12);
}

/// Pressure ratio p_down/p_up at which the restriction chokes.
double _restrCritical(GasPipeInput i) {
  final rs = i.restriction!, k = i.gas.k!;
  return rs.isValve ? 1 - valveChokedX(k, rs.xT) : criticalPressureRatioApproach(k, _beta(i));
}

({double m, bool choked}) _restrFlow(GasPipeInput i, double pUp, double pDown) {
  final rs = i.restriction!;
  if (rs.isValve) {
    final v = valveMassFlow(
        pUp: pUp,
        pDown: pDown,
        tK: i.tK,
        k: i.gas.k!,
        molarMass: i.gas.molarMass,
        kv: rs.kv,
        xT: rs.xT,
        z: _zUp(i, pUp));
    return (m: v.m, choked: v.choked);
  }
  return nozzleMassFlow(
      pUp: pUp,
      pDown: pDown,
      tK: i.tK,
      k: i.gas.k!,
      molarMass: i.gas.molarMass,
      cdArea: rs.cdArea,
      z: _zUp(i, pUp),
      beta: _beta(i));
}

double _restrChoked(GasPipeInput i, double pUp) {
  final rs = i.restriction!;
  if (rs.isValve) return _restrFlow(i, pUp, 0).m;
  return nozzleChokedMassFlow(
      pUp: pUp,
      tK: i.tK,
      k: i.gas.k!,
      molarMass: i.gas.molarMass,
      cdArea: rs.cdArea,
      z: _zUp(i, pUp),
      beta: _beta(i));
}

RestrictionResult _restrState(GasPipeInput i, double pUp, double pDown) {
  final rs = i.restriction!, k = i.gas.k!;
  final rc = _restrCritical(i);
  final x = (pUp - pDown) / pUp;
  return RestrictionResult(
    pUp: pUp,
    pDown: pDown,
    criticalRatio: rc,
    choked: pDown <= rc * pUp * (1 + 1e-9),
    massFlowChoked: _restrChoked(i, pUp),
    z: _zUp(i, pUp),
    spec: rs,
    beta: _beta(i),
    x: rs.isValve ? x : double.nan,
    xChoked: rs.isValve ? valveChokedX(k, rs.xT) : double.nan,
    y: rs.isValve ? valveExpansionFactor(x, k, rs.xT) : double.nan,
  );
}

/// Downstream pressure of the restriction for mass flow [m] from [pUp]; null when [m] exceeds the
/// critical flow (the restriction cannot pass it). Exactly critical → r*·p_up.
double? _restrDown(GasPipeInput i, double pUp, double m) {
  final mc = _restrChoked(i, pUp);
  if (m > mc * (1 + 1e-10)) return null;
  final rc = _restrCritical(i);
  if (m >= mc) return rc > 0 ? rc * pUp : null;
  // subcritical: ṁ(r) falls from ṁ* (r = r*) to 0 (r = 1)
  final r = _bisect((x) => _restrFlow(i, pUp, x * pUp).m, rc, 1, m, increasing: false);
  return r * pUp;
}

/// Upstream pressure that drives mass flow [m] through the restriction into [pDown] (always exists:
/// the flow grows without bound with the upstream pressure).
double _restrUp(GasPipeInput i, double pDown, double m) {
  double fn(double x) => _restrFlow(i, x, pDown).m;
  var hi = math.max(pDown * 2, pDown + 1e5);
  var n = 0;
  while (fn(hi) < m && n < 80) {
    hi *= 2;
    n++;
  }
  return _bisect(fn, pDown, hi, m, increasing: true);
}

/// Pipe mass flow between [pa] and [pb] (abs); the Complete equation is limited to its choked maximum.
double _pipeFlow(GasPipeInput pipe, double pa, double pb) {
  if (pb >= pa) return 0;
  if (pipe.equation == GasEquation.complete) {
    final pk = _completePeak(pipe, pa, pipe.d, pipe.length);
    if (pb <= pk.p2) return pk.m;
  }
  return _evalFlow(pipe, pa, pb, pipe.d, pipe.length).m;
}

/// Pipe end pressures where pipe and restriction carry the same flow between line pressures [p1], [p2]
/// (bisection on the intermediate pressure; pipe flow and restriction flow move in opposite directions).
({double pa, double pb}) _lineEnds(GasPipeInput i, GasPipeInput pipe, double p1, double p2) {
  final outlet = i.restriction!.position == RestrictionPosition.outlet;
  double g(double x) => outlet
      ? _pipeFlow(pipe, p1, x) - _restrFlow(i, x, p2).m
      : _restrFlow(i, p1, x).m - _pipeFlow(pipe, x, p2);
  final x = _bisect(g, p2, p1, 0, increasing: false);
  return outlet ? (pa: p1, pb: x) : (pa: x, pb: p2);
}

/// The most the line passes from [GasPipeInput.p1] (restriction choked, downstream pressure → 0), kg/s.
double _lineMaxFlow(GasPipeInput i, GasPipeInput pipe) {
  final e = _lineEnds(i, pipe, i.p1, i.p1 * 1e-6);
  return _pipeFlow(pipe, e.pa, e.pb);
}

GasPipeResult _failMax(GasPipeInput i, GasError e, double mMax) =>
    GasPipeResult._(input: i, error: e, massFlowMax: mMax);

/// Whether a line of bore [d] passes [GasPipeInput.massFlow] between p1 and p2, the restriction's β
/// following the bore.
bool _passesWithBore(GasPipeInput i, GasPipeInput pipe, double d) {
  final x = i.copyWith(d: d), p = pipe.copyWith(d: d);
  if (i.restriction!.position == RestrictionPosition.outlet) {
    final mid = _restrUp(x, i.p2, i.massFlow);
    return mid < i.p1 && _pipeFlow(p, i.p1, mid) >= i.massFlow;
  }
  final down = _restrDown(x, i.p1, i.massFlow);
  return down != null && down > i.p2 && _pipeFlow(p, down, i.p2) >= i.massFlow;
}

/// Pipe + restriction in series. With the diameter unknown and the velocity of approach included, β
/// depends on the result: the smallest bore that passes the flow is searched between the orifice bore and
/// the answer without approach velocity (which passes the flow with margin).
GasPipeResult _solveWithRestriction(GasPipeInput i) {
  final rs = i.restriction!;
  if (i.unknown != GasUnknown.diameter || rs.isValve || !rs.approach) return _solveSeries(i);
  final r0 = _solveSeries(i.copyWith(d: 0)); // β = 0
  final pipe = i.copyWith(clearRestriction: true);
  final lo = rs.d * (1 + 1e-9);
  double? hi;
  if (r0.ok) {
    if (r0.d <= lo) return _fail(i, GasError.restrictionBore);
    hi = r0.d;
  } else {
    // the approach velocity may be what lets the flow through: look for a bore that passes it
    var prev = lo;
    for (var d = rs.d * 1.05; d < rs.d * 20; d *= 1.05) {
      if (_passesWithBore(i, pipe, d)) {
        hi = d;
        break;
      }
      prev = d;
    }
    if (hi == null) return r0;
    final d = _bisect((x) => _passesWithBore(i, pipe, x) ? 1 : 0, prev, hi, 0.5, increasing: true, logScale: true);
    return _solveSeries(i.copyWith(d: d * (1 + 1e-12)));
  }
  final d = _bisect((x) => _passesWithBore(i, pipe, x) ? 1 : 0, lo, hi, 0.5, increasing: true, logScale: true);
  return _solveSeries(i.copyWith(d: d));
}

/// Bore or Kv of the restriction that passes [m] from [pUp] to [pDown]; null when no bore below the pipe
/// bore does (orifice with velocity of approach).
double? _restrSize(GasPipeInput i, double pUp, double pDown, double m) {
  final rs = i.restriction!;
  if (rs.isValve) {
    return valveRequiredKv(
        pUp: pUp,
        pDown: pDown,
        tK: i.tK,
        k: i.gas.k!,
        molarMass: i.gas.molarMass,
        massFlow: m,
        xT: rs.xT,
        z: _zUp(i, pUp));
  }
  double flow(double d) => _restrFlow(i.copyWith(restriction: rs.withSize(d)), pUp, pDown).m;
  if (!rs.approach) return math.sqrt(m / flow(1)); // ṁ ∝ d²
  final hi = i.d * (1 - 1e-9);
  if (flow(hi) < m) return null;
  return _bisect(flow, 0, hi, m, increasing: true);
}

/// Pipe + restriction in series (orifice F08-12 or valve IEC 60534-2-1, with the pipe of [solveGasPipe]).
GasPipeResult _solveSeries(GasPipeInput i) {
  final rs = i.restriction!;
  final outlet = rs.position == RestrictionPosition.outlet;
  final pipe = i.copyWith(clearRestriction: true);
  final m = i.massFlow;

  GasPipeResult line(GasPipeResult rp, double p1, double p2, RestrictionResult? r) {
    if (!rp.ok || r == null) return rp._asLine(i, p1: p1, p2: p2, restriction: r);
    return rp._asLine(i, p1: p1, p2: p2, restriction: r, extraWarnings: [
      if (r.choked) GasWarning.restrictionChoked,
      if (!rs.isValve && rp.d.isFinite && r.spec.d > 0.75 * rp.d)
        rs.approach ? GasWarning.restrictionBeta : GasWarning.restrictionLargeBore,
      if (p2 < i.pAtm) GasWarning.belowAtmosphere,
    ]);
  }

  switch (i.unknown) {
    case GasUnknown.flow:
      final e = _lineEnds(i, pipe, i.p1, i.p2);
      final rp = solveGasPipe(pipe.copyWith(p1: e.pa, p2: e.pb));
      return line(rp, i.p1, i.p2,
          outlet ? _restrState(i, e.pb, i.p2) : _restrState(i, i.p1, e.pa));
    case GasUnknown.outletPressure:
      if (outlet) {
        final rp = solveGasPipe(pipe);
        if (!rp.ok) return line(rp, rp.p1, rp.p2, null);
        final down = _restrDown(i, rp.p2, m);
        if (down == null) return _failMax(i, GasError.restrictionChoked, _lineMaxFlow(i, pipe));
        return line(rp, rp.p1, down, _restrState(i, rp.p2, down));
      }
      final down = _restrDown(i, i.p1, m);
      if (down == null) return _failMax(i, GasError.restrictionChoked, _lineMaxFlow(i, pipe));
      final rp = solveGasPipe(pipe.copyWith(p1: down));
      return line(rp, i.p1, rp.p2, _restrState(i, i.p1, down));
    case GasUnknown.inletPressure:
      if (outlet) {
        final mid = _restrUp(i, i.p2, m);
        final rp = solveGasPipe(pipe.copyWith(p2: mid));
        return line(rp, rp.p1, i.p2, _restrState(i, mid, i.p2));
      }
      final rp = solveGasPipe(pipe);
      if (!rp.ok) return line(rp, rp.p1, i.p2, null);
      final up = _restrUp(i, rp.p1, m);
      return line(rp, up, i.p2, _restrState(i, up, rp.p1));
    case GasUnknown.diameter:
    case GasUnknown.length:
      if (outlet) {
        final mid = _restrUp(i, i.p2, m);
        if (mid >= i.p1) return _fail(i, GasError.noSolution);
        final rp = solveGasPipe(pipe.copyWith(p2: mid));
        return line(rp, i.p1, i.p2, _restrState(i, mid, i.p2));
      }
      final down = _restrDown(i, i.p1, m);
      if (down == null) return _failMax(i, GasError.restrictionChoked, _restrChoked(i, i.p1));
      if (down <= i.p2) return _fail(i, GasError.noSolution);
      final rp = solveGasPipe(pipe.copyWith(p1: down));
      return line(rp, i.p1, i.p2, _restrState(i, i.p1, down));
    case GasUnknown.restrictionSize:
      // the pipe takes its own pressure drop at the given flow; the rest is left for the restriction
      final rp = solveGasPipe(
          pipe.copyWith(unknown: outlet ? GasUnknown.outletPressure : GasUnknown.inletPressure));
      if (!rp.ok) return line(rp, i.p1, i.p2, null);
      final up = outlet ? rp.p2 : i.p1, down = outlet ? i.p2 : rp.p1;
      if (down >= up) return _fail(i, GasError.noSolution);
      final size = _restrSize(i, up, down, m);
      if (size == null) return _fail(i, GasError.restrictionBore);
      return line(rp, i.p1, i.p2, _restrState(i.copyWith(restriction: rs.withSize(size)), up, down));
  }
}

/// Compare mode: solves the same problem with all seven equations (differentiator, brief Phase 2).
Map<GasEquation, GasPipeResult> compareEquations(GasPipeInput i) => {
      for (final e in GasEquation.values) e: solveGasPipe(i.copyWith(equation: e)),
    };

/// The solved value of [r] for its unknown, SI (Pa, kg/s, m; Kv for a valve).
double solvedValue(GasPipeResult r) => switch (r.input.unknown) {
      GasUnknown.outletPressure => r.p2,
      GasUnknown.inletPressure => r.p1,
      GasUnknown.flow => r.massFlow,
      GasUnknown.diameter => r.d,
      GasUnknown.length => r.length,
      GasUnknown.restrictionSize => r.restriction?.spec.size ?? double.nan,
    };

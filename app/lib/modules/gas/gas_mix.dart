/// Gas mixture builder (pure Dart, SI): mole fractions of listed pure gases → properties of one custom gas
/// (research F09-9).
///
/// Methods
/// * molar mass: M = Σ y_i·M_i
/// * pseudo-critical point: Kay's rule, T_pc = Σ y_i·T_c,i, P_pc = Σ y_i·P_c,i; acentric factor ω = Σ y_i·ω_i.
///   No binary interaction is included. Kay's rule is dependable while every component has
///   0.5 < T_c,i/T_pc < 2 and 0.5 < P_c,i/P_pc < 2 ([GasMixture.kayDoubtful] flags the rest).
/// * k: molar heat capacities are mixed, c_p = Σ y_i·c_p,i with c_p,i = R·k_i/(k_i − 1) from the 1 atm table
///   k_i, then k = c_p/(c_p − R).
/// * viscosity: Wilke's rule with the interaction factors φ_ij, from the components' Sutherland viscosities
///   at the reference temperature; a Sutherland constant of the mixture is fitted so that the same rule
///   is also met at [mixSecondK].
library;

import 'dart:math' as math;

import 'gas_core.dart';

/// Reference temperature of the mixture's viscosity and k, K (15 °C).
const double mixReferenceK = 288.15;

/// Second temperature at which the fitted Sutherland constant meets Wilke's rule, K (60 °C).
const double mixSecondK = 333.15;

/// One component: built-in gas id and mole fraction (0…1).
typedef MixPart = ({String id, double y});

/// Built-in gases that can be mixed: pure gases and air with critical data.
List<GasRecord> get mixableGases => [for (final g in gasTable) if (!g.naturalGas && hasCriticalData(g)) g];

/// Result of [mixGases].
class GasMixture {
  const GasMixture({
    required this.parts,
    required this.molarMass,
    required this.tcK,
    required this.pcPa,
    required this.omega,
    required this.k,
    required this.viscosity,
    required this.sutherlandK,
    required this.kayDoubtful,
  });

  /// Components with normalised mole fractions (Σ = 1).
  final List<MixPart> parts;

  /// kg/mol.
  final double molarMass;

  /// Kay pseudo-critical temperature (K) and pressure (Pa abs), mole-averaged acentric factor.
  final double tcK, pcPa, omega;

  /// cp/cv at [mixReferenceK], low pressure.
  final double k;

  /// Wilke viscosity at [mixReferenceK], Pa·s, and the fitted Sutherland constant (K).
  final double viscosity, sutherlandK;

  /// Component ids (≥ 1 mol %) outside the dependable range of Kay's rule.
  final List<String> kayDoubtful;
}

/// Wilke's mixture viscosity: μ = Σ y_i·μ_i / Σ_j y_j·φ_ij with
/// φ_ij = [1 + (μ_i/μ_j)^½·(M_j/M_i)^¼]² / [8·(1 + M_i/M_j)]^½. [y] mole fractions, [mu] Pa·s, [m] molar
/// masses (any common unit).
double wilkeViscosity(List<double> y, List<double> mu, List<double> m) {
  var out = 0.0;
  for (var i = 0; i < y.length; i++) {
    if (y[i] <= 0) continue;
    var den = 0.0;
    for (var j = 0; j < y.length; j++) {
      if (y[j] <= 0) continue;
      final a = 1 + math.sqrt(mu[i] / mu[j]) * math.pow(m[j] / m[i], 0.25);
      den += y[j] * a * a / math.sqrt(8 * (1 + m[i] / m[j]));
    }
    out += y[i] * mu[i] / den;
  }
  return out;
}

/// k of a mixture from the components' k: molar cp_i = R·k_i/(k_i − 1) mixed by mole fraction,
/// k = cp/(cp − R).
double mixHeatRatio(List<double> y, List<double> k) {
  var cp = 0.0; // in units of R
  for (var i = 0; i < y.length; i++) {
    cp += y[i] * k[i] / (k[i] - 1);
  }
  return cp / (cp - 1);
}

/// Mixes built-in gases by mole fraction. Fractions are normalised to Σ = 1; parts with the same id are
/// merged. Null when no usable component is given (unknown id, non-positive total, negative fraction).
GasMixture? mixGases(List<MixPart> parts) {
  final merged = <String, double>{};
  for (final p in parts) {
    if (!p.y.isFinite || p.y < 0) return null;
    if (p.y > 0) merged[p.id] = (merged[p.id] ?? 0) + p.y;
  }
  final total = merged.values.fold(0.0, (a, b) => a + b);
  if (!(total > 0)) return null;
  final recs = <GasRecord>[], y = <double>[];
  for (final e in merged.entries) {
    final g = gasById(e.key);
    if (g == null || g.naturalGas || !hasCriticalData(g)) return null;
    recs.add(g);
    y.add(e.value / total);
  }
  double sum(double Function(GasRecord) f) {
    var s = 0.0;
    for (var i = 0; i < recs.length; i++) {
      s += y[i] * f(recs[i]);
    }
    return s;
  }

  final m = [for (final g in recs) g.molarMass];
  final tpc = sum((g) => g.tcK!), ppc = sum((g) => g.pcPa!);
  double mu(double tK) => wilkeViscosity(y, [for (final g in recs) gasViscosity(g, tK)], m);
  final mu1 = mu(mixReferenceK), mu2 = mu(mixSecondK);
  // Sutherland through both points: q = (μ2/μ1)/(T2/T1)^1.5 = (T1 + S)/(T2 + S)
  final q = mu2 / mu1 / math.pow(mixSecondK / mixReferenceK, 1.5);
  final s = (q * mixSecondK - mixReferenceK) / (1 - q);
  return GasMixture(
    parts: [for (var i = 0; i < recs.length; i++) (id: recs[i].id, y: y[i])],
    molarMass: sum((g) => g.molarMass),
    tcK: tpc,
    pcPa: ppc,
    omega: sum((g) => g.omega!),
    k: mixHeatRatio(y, [for (final g in recs) gasKAtmospheric(g, mixReferenceK)]),
    viscosity: mu1,
    sutherlandK: s,
    kayDoubtful: [
      for (var i = 0; i < recs.length; i++)
        if (y[i] >= 0.01 &&
            (recs[i].tcK! / tpc < 0.5 ||
                recs[i].tcK! / tpc > 2 ||
                recs[i].pcPa! / ppc < 0.5 ||
                recs[i].pcPa! / ppc > 2))
          recs[i].id,
    ],
  );
}

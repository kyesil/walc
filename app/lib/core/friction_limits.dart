/// Friction-loss module: line role, recommended velocity bands and the
/// module's persisted view options (stored in `Project.ext['friction']`).
///
/// Pure Dart, SI units (m/s, m²/s).
library;

import 'dart:math' as math;

import 'advisor.dart' show AdvisorLimits;
import 'hydraulics.dart';
import 'model.dart';
import 'settings.dart';

/// Hydraulic role of the line; decides the recommended velocity band and
/// where the pump sits in the pressure profile.
enum LineRole { suction, discharge, gravity }

LineRole lineRoleFromId(String? id) => switch (id) {
      'suction' => LineRole.suction,
      'gravity' => LineRole.gravity,
      _ => LineRole.discharge,
    };

/// Module payload of the friction module inside `Project.ext`.
Map<String, dynamic> frictionExt(Project p) {
  final v = p.ext['friction'];
  if (v is Map<String, dynamic>) return v;
  final m = v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  p.ext['friction'] = m;
  return m;
}

/// Line role stored in the project (default: discharge).
LineRole lineRoleOf(Project p) {
  final v = p.ext['friction'];
  return lineRoleFromId(v is Map ? v['role'] as String? : null);
}

void setLineRole(Project p, LineRole r) => frictionExt(p)['role'] = r.name;

/// Recommended velocity band in m/s.
class VelocityBand {
  final double min;
  final double max;
  const VelocityBand(this.min, this.max);

  bool contains(double v) => v >= min && v <= max;
}

/// Water defaults (m/s) per line role. Source type: general pump and piping
/// design practice as given in engineering handbooks (suction lines are kept
/// slow for NPSH, discharge lines balance pipe cost against friction,
/// gravity lines must stay self-cleaning without surge).
const waterBands = <LineRole, VelocityBand>{
  LineRole.suction: VelocityBand(0.6, 1.5),
  LineRole.discharge: VelocityBand(1.0, 3.0),
  LineRole.gravity: VelocityBand(0.5, 2.0),
};

/// Recommended velocity band for [role] and a fluid of kinematic viscosity
/// [nuM2s] (m²/s).
///
/// Viscous rule (handbook practice: thicker liquids are pumped slower because
/// friction grows and suction conditions worsen): up to 2 cSt the water band
/// applies; above it both limits are multiplied by `(2 / ν[cSt])^0.3`, never
/// below 0.35 (≈ 70 cSt and thicker). Example: diesel 3.5 cSt → ×0.85.
VelocityBand velocityBand(LineRole role, double nuM2s) {
  final b = waterBands[role]!;
  final f = viscousFactor(nuM2s);
  return VelocityBand(b.min * f, b.max * f);
}

/// Water band for [role] from the user's settings (`AppSettings.friction`);
/// defaults equal [waterBands]. Units: m/s.
VelocityBand waterBandFor(LineRole role, AppSettings s) {
  final (lo, hi) = s.friction.band(role.name);
  return VelocityBand(lo, hi);
}

/// Like [velocityBand] but the water band comes from [s] (user-editable in
/// Settings). The viscous reduction ([viscousFactor]) is applied the same way.
VelocityBand velocityBandFor(LineRole role, double nuM2s, AppSettings s) {
  final b = waterBandFor(role, s);
  final f = viscousFactor(nuM2s);
  return VelocityBand(b.min * f, b.max * f);
}

/// Advisor thresholds from the user's settings (unit loss m/100 m warning /
/// strong, fitting / minor / Hm shares). [band] null = from line role and
/// fluid; pass `velocityBandFor(...)` to apply the user's velocity bands too.
/// With default settings this equals `const AdvisorLimits()` (plus [band]).
AdvisorLimits advisorLimitsFor(AppSettings s, {VelocityBand? band}) {
  final f = s.friction;
  return AdvisorLimits(
    unitWarn: f.unitWarn,
    unitStrong: f.unitStrong,
    fittingShare: f.fittingShare,
    minorShare: f.minorShare,
    hmShare: f.hmShare,
    band: band,
  );
}

/// Reduction factor of the velocity band for viscous fluids (see [velocityBand]).
double viscousFactor(double nuM2s) {
  final cSt = nuM2s * 1e6;
  if (!(cSt > 2)) return 1;
  return math.max(0.35, math.pow(2 / cSt, 0.3).toDouble());
}

/// Unit friction loss of a straight pipe row in m per 100 m (0 for other rows).
double unitLossPer100(ElRow r) =>
    r.el.type == 'pipe' && r.len > 0 ? r.hf / r.len * 100 : 0;

/// Persisted view options of the isometric drawing.
class FrictionView {
  /// Quantity used for colouring and labels: `none` | `v` | `unit` | `p`.
  final String show;

  /// Station markers (loss every [step] m) on the drawing.
  final bool stations;

  /// Station spacing in m (1, 2, 5, 10, 25, 50).
  final double step;

  /// `3d` (illustrated), `schematic` (lightweight symbols) or `technical`
  /// (single-line fabrication isometric with dimensions and item numbers).
  final String style;

  const FrictionView(
      {this.show = 'none', this.stations = false, this.step = 5, this.style = '3d'});

  static const steps = <double>[1, 2, 5, 10, 25, 50];
  static const shows = <String>['none', 'v', 'unit', 'p'];

  static const styles = <String>['3d', 'schematic', 'technical'];

  bool get schematic => style == 'schematic';
  bool get technical => style == 'technical';

  factory FrictionView.of(Project p) {
    final v = p.ext['friction'];
    if (v is! Map) return const FrictionView();
    final step = (v['step'] as num?)?.toDouble() ?? 5;
    final show = v['show'] as String? ?? 'none';
    return FrictionView(
      show: shows.contains(show) ? show : 'none',
      stations: v['stations'] as bool? ?? false,
      step: steps.contains(step) ? step : 5,
      style: styles.contains(v['style']) ? v['style'] as String : '3d',
    );
  }

  FrictionView copyWith({String? show, bool? stations, double? step, String? style}) =>
      FrictionView(
        show: show ?? this.show,
        stations: stations ?? this.stations,
        step: step ?? this.step,
        style: style ?? this.style,
      );

  void store(Project p) {
    final m = frictionExt(p);
    m['show'] = show;
    m['stations'] = stations;
    m['step'] = step;
    m['style'] = style;
  }
}

/// Velocity summary of the straight pipe rows (A-VEL): extremes, where they
/// occur and the share of pipe length outside the recommended [band].
class VelocityStats {
  final VelocityBand band;
  final double vMin;
  final double vMax;

  /// Row indices of the slowest / fastest pipe.
  final int iMin;
  final int iMax;
  final double lenTotal;
  final double lenBelow;
  final double lenAbove;
  const VelocityStats(this.band, this.vMin, this.vMax, this.iMin, this.iMax, this.lenTotal,
      this.lenBelow, this.lenAbove);

  /// Share of pipe length outside the band, 0..1.
  double get shareOut => lenTotal > 0 ? (lenBelow + lenAbove) / lenTotal : 0;
  bool get allInBand => lenBelow + lenAbove <= 1e-9;
}

/// Velocity summary over pipe rows with length; `null` without pipes.
VelocityStats? velocityStats(CalcResult r, VelocityBand band) {
  var iMin = -1, iMax = -1;
  var total = 0.0, below = 0.0, above = 0.0;
  for (var i = 0; i < r.rows.length; i++) {
    final row = r.rows[i];
    if (row.el.type != 'pipe' || row.len <= 0) continue;
    if (iMin < 0 || row.v < r.rows[iMin].v) iMin = i;
    if (iMax < 0 || row.v > r.rows[iMax].v) iMax = i;
    total += row.len;
    if (row.v < band.min) below += row.len;
    if (row.v > band.max) above += row.len;
  }
  if (iMin < 0) return null;
  return VelocityStats(
      band, r.rows[iMin].v, r.rows[iMax].v, iMin, iMax, total, below, above);
}

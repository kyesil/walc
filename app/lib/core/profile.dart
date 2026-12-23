/// Line profile of the friction module: loss stations every N metres,
/// energy / hydraulic grade lines and pressures along the line.
///
/// Pure Dart, SI units: lengths and heads in m, velocities in m/s,
/// pressures given in bar (gauge) where the name says `Bar`.
library;

import 'dart:math' as math;

import 'friction_limits.dart';
import 'hydraulics.dart';
import 'model.dart';
import 'pressure_ref.dart';
import 'settings.dart';

/// One station of the loss profile.
class Station {
  /// Pipe length from the line start, m (fittings have no length).
  final double x;

  /// Head loss booked into the interval that ends at this station, m.
  final double hInterval;

  /// Cumulative head loss from the line start, m.
  final double hCum;

  /// Cumulative elevation change from the line start, m.
  final double z;

  /// Gauge pressure at the station, bar.
  final double pBar;

  /// Pressure head relative to the start pressure `p1Bar`, m of fluid
  /// (includes the pump head when the pump sits at the line start).
  final double head;

  /// Mean velocity at the station, m/s.
  final double v;

  /// Index of the calculation row (a pipe) on which the station lies; -1 when
  /// the line has no pipe.
  final int row;

  /// Position inside that row as a fraction of its true length, (0, 1].
  final double frac;

  /// True for the line-end station.
  final bool isEnd;

  const Station(this.x, this.hInterval, this.hCum, this.z, this.pBar, this.head,
      this.v, this.row, this.frac, this.isEnd);
}

/// Head the pump adds at the line start for the given role: the required
/// head Hm (`CalcResult.hTotal`, never negative) on a discharge line, 0 on a
/// suction line (pump at the end) and on a gravity line.
double pumpHeadFor(LineRole role, CalcResult r) =>
    role == LineRole.discharge ? math.max(0.0, r.hTotal) : 0.0;

double _area(double dMm) => math.pi * math.pow(dMm / 1000, 2) / 4;

/// Loss stations every [step] m of pipe length along the line plus the line
/// end (F01 Darcy-Weisbach losses taken from [r]).
///
/// Rules: inside a pipe the friction loss grows linearly with length; a
/// fitting is booked into the interval in which it sits, and a fitting lying
/// exactly on a station belongs to the interval that ends there. Pressure
/// follows the energy equation
/// `p = p1 + ρ·g·(Hpump − ΣhL − Δz − (v² − v0²)/2g)` with [p1Bar] gauge at
/// the start and [pumpHead] m added there. The interval losses always add up
/// to `r.hLoss`.
///
/// On a branched line the profile follows the path to the end of [line]
/// (default: the critical one); [Station.row] always indexes `r.rows`.
List<Station> lossProfile(CalcResult r,
    {double step = 5, double p1Bar = 0, double pumpHead = 0, int? line}) {
  final path = r.pathOf(line ?? r.critical);
  final total = r.lines[line ?? r.critical].totalLen;
  var st = step > 0 ? step : 5.0;
  if (total / st > 5000) st = total / 5000; // runaway guard
  final eps = 1e-9 * math.max(1.0, total);
  final rg = r.rho * gravity;
  double vel(double q, double dMm) => q <= 0 ? 0 : q / _area(dMm);
  final v0 = path.isEmpty ? 0.0 : vel(r.q, path.first.$2.spec.idMm);
  double pAt(double h, double z, double v) =>
      p1Bar + rg * (pumpHead - h - z - (v * v - v0 * v0) / (2 * gravity)) / 1e5;
  double headAt(double h, double z, double v) =>
      (pAt(h, z, v) - p1Bar) * 1e5 / rg;

  final out = <Station>[];
  double x = 0, h = 0, z = 0, hPrev = 0, vCur = v0, next = st;
  (double, int)? pending; // station at a pipe end, closed lazily
  var lastPipe = -1;

  void emit(double sx, double sh, double sz, double sv, int row, double frac,
      {bool end = false}) {
    out.add(Station(sx, sh - hPrev, sh, sz, pAt(sh, sz, sv), headAt(sh, sz, sv), sv,
        row, frac, end));
    hPrev = sh;
  }

  for (final (i, row) in path) {
    if (row.el.type == 'pipe' && row.len > 0) {
      if (pending != null) {
        emit(pending.$1, h, z, vCur, pending.$2, 1);
        pending = null;
      }
      final l = row.len, x0 = x;
      final grad = row.hf / l, dzr = row.dz / l;
      vCur = row.v;
      while (next < x0 + l - eps) {
        final d = next - x0;
        emit(next, h + grad * d, z + dzr * d, vCur, i, d / l);
        next += st;
      }
      x = x0 + l;
      h += row.hf;
      z += row.dz;
      lastPipe = i;
      if (next <= x + eps) {
        pending = (x, i);
        next += st;
      }
    } else {
      h += row.hf;
      z += row.dz;
      vCur = vel(row.qOut, row.specOut.idMm);
    }
  }
  // a pending station can only be the line end (later pipes would close it)
  if (pending != null) {
    emit(pending.$1, h, z, vCur, pending.$2, 1, end: true);
  } else {
    emit(total, h, z, vCur, lastPipe, 1, end: true);
  }
  return out;
}

/// A point of the grade-line chart.
class GradePoint {
  /// Pipe length from the start, m.
  final double x;

  /// Pipe centre-line elevation relative to the start, m.
  final double z;

  /// Energy grade line, m (datum: start elevation).
  final double egl;

  /// Hydraulic grade line (EGL − v²/2g), m.
  final double hgl;

  /// Row index this point closes (-1 for the start point).
  final int row;

  const GradePoint(this.x, this.z, this.egl, this.hgl, this.row);

  /// Gauge pressure in bar for fluid density [rho] (kg/m³).
  double pBar(double rho) => rho * gravity * (hgl - z) / 1e5;
}

/// Energy and hydraulic grade lines along the line (F01 + energy equation).
///
/// EGL starts at `p1/ρg + v0²/2g + pumpHead` above the start elevation and
/// falls by every row loss; fittings make vertical steps at a constant x.
/// Follows the path to the end of [line] (default: the critical one).
List<GradePoint> gradeLines(CalcResult r, {double p1Bar = 0, double pumpHead = 0, int? line}) {
  final path = r.pathOf(line ?? r.critical);
  final rg = r.rho * gravity;
  double vel(double q, double dMm) => q <= 0 ? 0 : q / _area(dMm);
  double hv(double v) => v * v / (2 * gravity);
  if (path.isEmpty) return const [];
  var v = vel(r.q, path.first.$2.spec.idMm);
  var egl = p1Bar * 1e5 / rg + hv(v) + pumpHead;
  double x = 0, z = 0;
  final pts = <GradePoint>[GradePoint(0, 0, egl, egl - hv(v), -1)];
  for (final (i, row) in path) {
    if (row.el.type == 'pipe') {
      v = row.v;
      x += row.len;
      z += row.dz;
      egl -= row.hf;
    } else {
      egl -= row.hf;
      z += row.dz;
      v = vel(row.qOut, row.specOut.idMm);
    }
    pts.add(GradePoint(x, z, egl, egl - hv(v), i));
  }
  return pts;
}

/// Gauge pressure (bar) per calculation row: at the middle of a pipe and
/// right after any other element. Used to colour the drawing by pressure.
List<double> rowPressures(CalcResult r, {double p1Bar = 0, double pumpHead = 0}) {
  final out = List<double>.filled(r.rows.length, 0);
  for (final l in r.lines) {
    final g = gradeLines(r, p1Bar: p1Bar, pumpHead: pumpHead, line: l.index);
    final skip = g.length - 1 - l.rows.length; // satırlar yolun sonundadır
    for (var i = 0; i < l.rows.length; i++) {
      final a = g[skip + i], b = g[skip + i + 1];
      out[l.first + i] = l.rows[i].el.type == 'pipe'
          ? (a.pBar(r.rho) + b.pBar(r.rho)) / 2
          : b.pBar(r.rho);
    }
  }
  return out;
}

/// Gauge pressure (bar) at the end of every line of [r], in `r.lines` order.
List<double> endPressures(CalcResult r, {double p1Bar = 0, double pumpHead = 0}) => [
      for (final l in r.lines)
        gradeLines(r, p1Bar: p1Bar, pumpHead: pumpHead, line: l.index).lastOrNull?.pBar(r.rho) ??
            p1Bar
    ];

// ---------------------------------------------------- settings-driven view --

/// Recommended velocity band of [p] from the user's settings (water band of the
/// line role, reduced for viscous fluids). m/s.
VelocityBand projectBand(Project p, AppSettings s) =>
    velocityBandFor(lineRoleOf(p), p.nu, s);

/// Gauge pressure of the project model (`Project.p1Bar`, `Station.pBar`, ...,
/// bar, relative to the local atmosphere `s.atmPa`) as shown to the user:
/// unchanged in gauge mode, `gauge + atmosphere` in absolute mode.
/// Differences (pump head, `p2 - p1`) never get a reference.
double gaugeBarToDisplayBar(double gaugeBar, AppSettings s) =>
    s.gaugePressure ? gaugeBar : toDisplayPa(gaugeBar * 1e5 + s.atmPa, s) / 1e5;

/// Inverse of [gaugeBarToDisplayBar]: a value typed in the setting's reference
/// (bar) back to the model's gauge bar.
double displayBarToGaugeBar(double displayBar, AppSettings s) =>
    s.gaugePressure ? displayBar : (toAbsPa(displayBar * 1e5, s) - s.atmPa) / 1e5;

/// Label of the model's pressure unit in the setting's reference: `bar(g)` or
/// `bar(a)`. The screens use the unit chosen in the settings (`FrictionUnits`).
String frictionPressureUnit(AppSettings s) => pressureUnitLabel('bar', s);

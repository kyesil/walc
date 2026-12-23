/// Suggestions for lines with excessive loss.
///
/// Every suggestion is evaluated by re-running [calculate] (F01 Darcy-Weisbach
/// + Colebrook-White, K = n·fT fittings) on a modified copy of the project, so
/// the reported gain is a real recalculation, never an estimate.
/// Pure Dart, SI units (m, m/s).
library;

import 'dart:math' as math;

import 'catalog.dart';
import 'friction_limits.dart';
import 'hydraulics.dart';
import 'model.dart';
import 'settings.dart';

/// Thresholds of the advisor.
class AdvisorLimits {
  /// Unit friction loss of a pipe run, m per 100 m: warning / strong.
  final double unitWarn;
  final double unitStrong;

  /// Share of the total loss caused by a single fitting (0..1).
  final double fittingShare;

  /// Share of minor (fitting) losses in the total loss (0..1).
  final double minorShare;

  /// Share of friction loss in Hm when static head exists (0..1).
  final double hmShare;

  /// Recommended velocity band; null = from line role and fluid.
  final VelocityBand? band;

  /// At most this many suggestions are returned.
  final int maxAdvice;

  /// A suggestion must save at least this much head (m) …
  final double minGain;

  /// … and at least this share of the total loss (0..1).
  final double minGainShare;

  const AdvisorLimits({
    this.unitWarn = 4,
    this.unitStrong = 10,
    this.fittingShare = 0.15,
    this.minorShare = 0.5,
    this.hmShare = 0.3,
    this.band,
    this.maxAdvice = 6,
    this.minGain = 0.01,
    this.minGainShare = 0.01,
  });
}

enum TriggerKind { unitLoss, velocity, fitting, minorShare, hmShare }

/// A condition that made the advisor look for alternatives.
class Trigger {
  final TriggerKind kind;
  final bool strong;

  /// Measured value: m/100 m, m/s or a share 0..1 depending on [kind].
  final double value;

  /// Limit that was exceeded (same unit as [value]).
  final double limit;

  /// Elements concerned (pipe run rows or the fitting).
  final List<String> elIds;

  /// Spec label of the run (unit loss / velocity triggers).
  final String size;

  const Trigger(this.kind, this.value, this.limit,
      {this.strong = false, this.elIds = const [], this.size = ''});
}

enum AdviceKind { upsizeRun, upsizeLine, valveSwap, checkSwap, elbowKind, elbow2x45, material }

/// One concrete, recalculated suggestion.
class Advice {
  final AdviceKind kind;

  /// The trigger this suggestion answers.
  final TriggerKind trigger;

  /// Elements changed by [apply] (start spec changes have no element id).
  final List<String> elIds;

  /// What is replaced and by what: size labels, fitting ids, elbow kinds or
  /// pipe series ids depending on [kind].
  final String from;
  final String to;

  /// Size of the replacement for material changes (e.g. `Ø75`).
  final String toSize;

  /// Second-best replacement and its total loss (m), if any.
  final String alt;
  final double altLoss;

  /// Upsizing steps (1 or 2).
  final int steps;

  /// Number of elements (or runs) changed.
  final int count;

  /// Total friction loss before / after, m.
  final double hLossBefore;
  final double hLossAfter;

  /// Required head Hm before / after, m.
  final double hmBefore;
  final double hmAfter;

  /// Relevant velocity before / after (run maximum or line maximum), m/s.
  final double vBefore;
  final double vAfter;

  /// Performs the change on a project (elements are found by id).
  final void Function(Project p) apply;

  const Advice({
    required this.kind,
    required this.trigger,
    required this.elIds,
    required this.from,
    required this.to,
    this.toSize = '',
    this.alt = '',
    this.altLoss = 0,
    this.steps = 0,
    this.count = 1,
    required this.hLossBefore,
    required this.hLossAfter,
    required this.hmBefore,
    required this.hmAfter,
    required this.vBefore,
    required this.vAfter,
    required this.apply,
  });

  /// Saved head, m.
  /// Measured on Hm: a change may move the critical line to another branch.
  double get gain => hmBefore - hmAfter;

  /// Saved head as a share of the total loss, %.
  double get gainPct => hLossBefore > 0 ? gain / hLossBefore * 100 : 0;

  String get key => '${kind.name}|${elIds.join(',')}|$from|$to|$toSize';
}

/// Valve replacements by function. Isolation duty: full-bore valves with the
/// lowest loss first. A regulating valve (globe, angle) is only worth
/// replacing when it is used for isolation; the UI says so.
const valveAlternatives = <String, List<String>>{
  'globe': ['gate', 'ball'],
  'angle': ['gate', 'ball'],
  'diaphragm': ['ball', 'gate'],
  'plug': ['ball', 'gate'],
  'butterfly': ['gate', 'ball'],
  'gate': ['ball'],
};

/// Non-return replacements (same function, lower loss).
const checkAlternatives = <String, List<String>>{
  'chk_lift': ['chk_swing', 'chk_dual'],
  'chk_disc': ['chk_dual', 'chk_swing'],
  'chk_ball': ['chk_dual', 'chk_swing'],
  'chk_tilt': ['chk_dual'],
  'chk_swing': ['chk_dual'],
};

/// Pipe series that may be proposed as a replacement material (aged,
/// asbestos and concrete series are never proposed).
const _materialCandidates = [
  'steel_sch40', 'steel_en10255', 'ss_sch10s', 'hdpe_sdr11', 'hdpe_sdr17',
  'hdpe_sdr26', 'pvc_pn10', 'pvc_pn16', 'ppr_pn20', 'ppr_pn10', 'pex_sdr74',
  'copper_en1057', 'di_k9', 'grp',
];

/// Deep copy of a project's calculation data.
Project cloneProject(Project p) => Project()..applyData(p.dataJson());

class _Run {
  final String? src; // null = start spec, else id of the element that sets the spec
  final PipeSpec spec;
  final List<int> rows = [];
  _Run(this.src, this.spec);

  double len(CalcResult r) =>
      rows.fold(0.0, (a, i) => a + (r.rows[i].el.type == 'pipe' ? r.rows[i].len : 0));

  /// Highest unit loss of its pipes, m/100 m (the flow may differ after a tee).
  double unitMax(CalcResult r) =>
      rows.fold(0.0, (a, i) => math.max(a, unitLossPer100(r.rows[i])));
  double allLoss(CalcResult r) => rows.fold(0.0, (a, i) => a + r.rows[i].hf);
  double vMax(CalcResult r) => rows.fold(
      0.0,
      (a, i) => r.rows[i].el.type == 'pipe' && r.rows[i].len > 0
          ? math.max(a, r.rows[i].v)
          : a);
  bool get hasPipe => rows.isNotEmpty;
}

bool _setsSpec(El e) =>
    (e.type == 'reducer' && e.spec != null) ||
    (e.type == 'tee' && e.spec != null && (e.kind == 'branch' || e.side.isNotEmpty));

/// Pipe runs of one size. A tee branch without its own size belongs to the run it leaves.
List<_Run> _runs(Project p, CalcResult r) {
  final runs = <_Run>[_Run(null, p.startSpec)];
  final sideRun = <int, _Run>{}; // tee row -> run of its other outlet
  for (final l in r.lines) {
    var cur = l.isMain ? runs.first : sideRun[l.teeAt]!;
    for (final (k, row) in l.rows.indexed) {
      final e = row.el, i = l.first + k;
      cur.rows.add(i);
      _Run next() {
        final n = _Run(e.id, e.spec!);
        runs.add(n);
        return n;
      }

      if (e.type == 'tee') {
        final before = cur;
        final own = e.spec == null ? before : next();
        cur = e.kind == 'branch' ? own : before;
        sideRun[i] = e.kind == 'branch' ? before : own;
      } else if (_setsSpec(e)) {
        cur = next();
      }
    }
  }
  return [for (final run in runs) if (run.rows.any((i) => r.rows[i].el.type == 'pipe')) run];
}

PipeSpec? _srcSpecById(Project p, String? id) {
  if (id == null) return p.startSpec;
  return p.elById(id)?.spec;
}

String? _upsized(PipeSpec s, int steps) {
  if (s.isCustom) return null;
  final sizes = [...seriesById(s.series).sizes]..sort((a, b) => a.id.compareTo(b.id));
  final i = sizes.indexWhere((z) => z.label == s.size);
  if (i < 0 || i + steps >= sizes.length) return null;
  return sizes[i + steps].label;
}

/// Velocity band used by the advisor for [p].
VelocityBand advisorBand(Project p, AdvisorLimits limits) =>
    limits.band ?? velocityBand(lineRoleOf(p), p.nu);

/// Advisor thresholds for [p] from the user's settings: unit-loss and share
/// limits (`AppSettings.friction`) plus the user's velocity band of the line
/// role, reduced for viscous fluids. With default settings the result equals
/// `const AdvisorLimits()` for a water line.
AdvisorLimits advisorLimitsForProject(Project p, AppSettings s) =>
    advisorLimitsFor(s, band: velocityBandFor(lineRoleOf(p), p.nu, s));

/// Stable text of everything in [s] that changes advice (cache key part).
String advisorSettingsKey(AppSettings s) => s.friction.toJson().toString();

/// Conditions of excessive loss found in [r] (empty = line looks balanced).
List<Trigger> adviceTriggers(Project p, CalcResult r,
    {AdvisorLimits limits = const AdvisorLimits()}) {
  final out = <Trigger>[];
  if (p.els.isEmpty || r.hLoss <= 0) return out;
  final band = advisorBand(p, limits);
  for (final run in _runs(p, r)) {
    final len = run.len(r);
    final ids = [for (final i in run.rows) r.rows[i].el.id];
    if (len > 0) {
      final unit = run.unitMax(r);
      if (unit > limits.unitWarn) {
        out.add(Trigger(TriggerKind.unitLoss, unit, limits.unitWarn,
            strong: unit > limits.unitStrong, elIds: ids, size: run.spec.short));
      }
    }
    final v = run.vMax(r);
    if (v > band.max) {
      out.add(Trigger(TriggerKind.velocity, v, band.max,
          strong: v > band.max * 1.25, elIds: ids, size: run.spec.short));
    }
  }
  for (final (_, row) in r.path) {
    if (row.el.type == 'pipe') continue;
    final share = row.hf / r.hLoss;
    if (share > limits.fittingShare) {
      out.add(Trigger(TriggerKind.fitting, share, limits.fittingShare,
          strong: share > 2 * limits.fittingShare, elIds: [row.el.id]));
    }
  }
  final minor = r.hMinor / r.hLoss;
  if (minor > limits.minorShare) {
    out.add(Trigger(TriggerKind.minorShare, minor, limits.minorShare,
        strong: minor > 0.75));
  }
  if (r.hStatic.abs() > 0.1 && r.hTotal > 0) {
    final s = r.hLoss / r.hTotal;
    if (s > limits.hmShare) {
      out.add(Trigger(TriggerKind.hmShare, s, limits.hmShare, strong: s > 0.6));
    }
  }
  return out;
}

/// Concrete alternatives for a line with excessive loss, ranked by real gain
/// (recalculated with [calculate]), without duplicates and capped at
/// `limits.maxAdvice`. Returns an empty list when no trigger fires
/// ("line looks balanced"). Removing or re-routing elements is never proposed.
List<Advice> advise(Project p, CalcResult r, {AdvisorLimits limits = const AdvisorLimits()}) {
  final triggers = adviceTriggers(p, r, limits: limits);
  if (triggers.isEmpty) return const [];
  final fired = {for (final t in triggers) t.kind};
  TriggerKind pick(List<TriggerKind> pref) =>
      pref.firstWhere(fired.contains, orElse: () => triggers.first.kind);

  final runs = _runs(p, r);
  final flaggedIds = {
    for (final t in triggers)
      if (t.kind == TriggerKind.unitLoss || t.kind == TriggerKind.velocity) ...t.elIds
  };
  var flagged = [
    for (final run in runs)
      if (run.rows.any((i) => flaggedIds.contains(r.rows[i].el.id))) run
  ];
  // a high loss share in Hm without an offending run: look at the worst run;
  // fitting-only triggers are answered with fitting changes, not upsizing
  if (flagged.isEmpty && runs.isNotEmpty && fired.contains(TriggerKind.hmShare)) {
    flagged = [runs.reduce((a, b) => a.allLoss(r) >= b.allLoss(r) ? a : b)];
  }

  final out = <Advice>[];
  final minGain = math.max(limits.minGain, limits.minGainShare * r.hLoss);

  CalcResult eval(void Function(Project) change) {
    final c = cloneProject(p);
    change(c);
    return calculate(c);
  }

  void add(Advice a) {
    if (a.gain >= minGain && !out.any((o) => o.key == a.key)) out.add(a);
  }

  // 1) upsizing of offending runs, one and two catalogue sizes
  final runTrig = pick([TriggerKind.unitLoss, TriggerKind.velocity, TriggerKind.hmShare]);
  for (final run in flagged) {
    final spec = run.spec;
    final id = run.src;
    for (final steps in [1, 2]) {
      final to = _upsized(spec, steps);
      if (to == null) continue;
      void change(Project c) => _srcSpecById(c, id)?.size = to;
      final r2 = eval(change); // same element order, so run row indices still hold
      final vAfter = run.rows.fold(
          0.0,
          (a, i) => r2.rows[i].el.type == 'pipe' && r2.rows[i].len > 0
              ? math.max(a, r2.rows[i].v)
              : a);
      add(Advice(
        kind: AdviceKind.upsizeRun,
        trigger: runTrig,
        elIds: [for (final i in run.rows) r.rows[i].el.id],
        from: spec.short,
        to: to,
        steps: steps,
        hLossBefore: r.hLoss,
        hLossAfter: r2.hLoss,
        hmBefore: r.hTotal,
        hmAfter: r2.hTotal,
        vBefore: run.vMax(r),
        vAfter: vAfter,
        apply: change,
      ));
    }
  }

  // 2) whole line one size up (only meaningful with several runs)
  if (runs.length > 1) {
    final ups = <(String?, String)>[];
    final srcs = <String?>{null, for (final e in p.allEls) if (_setsSpec(e)) e.id};
    for (final s in srcs) {
      final to = _upsized(_srcSpecById(p, s)!, 1);
      if (to != null) ups.add((s, to));
    }
    if (ups.isNotEmpty) {
      void change(Project c) {
        for (final (id, to) in ups) {
          _srcSpecById(c, id)?.size = to;
        }
      }

      final r2 = eval(change);
      add(Advice(
        kind: AdviceKind.upsizeLine,
        trigger: runTrig,
        elIds: [for (final e in p.allEls) e.id],
        from: '',
        to: '+1',
        steps: 1,
        count: ups.length,
        hLossBefore: r.hLoss,
        hLossAfter: r2.hLoss,
        hmBefore: r.hTotal,
        hmAfter: r2.hTotal,
        vBefore: r.vMax,
        vAfter: r2.vMax,
        apply: change,
      ));
    }
  }

  // 3) smoother or larger-bore material, same nominal size (compare real IDs)
  for (final run in flagged) {
    final spec = _srcSpecById(p, run.src)!;
    if (spec.isCustom) continue;
    final id = run.src;
    final cur = seriesById(spec.series);
    final curId = spec.idMm;
    final opts = <(String, String, CalcResult)>[];
    for (final sid in _materialCandidates) {
      if (sid == spec.series) continue;
      final s = seriesById(sid);
      if (s.rough > cur.rough + 1e-12) continue;
      final sizes = [...s.sizes]..sort((a, b) => a.id.compareTo(b.id));
      final z = sizes.where((z) => z.id >= curId - 1e-9).firstOrNull;
      if (z == null || z.id > curId * 1.35) continue;
      if (z.id <= curId + 1e-9 && s.rough >= cur.rough - 1e-12) continue;
      void change(Project c) {
        final t = _srcSpecById(c, id);
        if (t == null) return;
        t.series = sid;
        t.size = z.label;
      }

      opts.add((sid, z.label, eval(change)));
    }
    if (opts.isEmpty) continue;
    opts.sort((a, b) => a.$3.hLoss.compareTo(b.$3.hLoss));
    final best = opts.first;
    void change(Project c) {
      final t = _srcSpecById(c, id);
      if (t == null) return;
      t.series = best.$1;
      t.size = best.$2;
    }

    add(Advice(
      kind: AdviceKind.material,
      trigger: runTrig,
      elIds: [for (final i in run.rows) r.rows[i].el.id],
      from: spec.series,
      to: best.$1,
      toSize: best.$2,
      alt: opts.length > 1 ? opts[1].$1 : '',
      altLoss: opts.length > 1 ? opts[1].$3.hLoss : 0,
      hLossBefore: r.hLoss,
      hLossAfter: best.$3.hLoss,
      hmBefore: r.hTotal,
      hmAfter: best.$3.hTotal,
      vBefore: run.vMax(r),
      vAfter: best.$3.vMax,
      apply: change,
    ));
  }

  // 4) valve and check-valve types, grouped by catalogue id
  final fitTrig = pick([TriggerKind.fitting, TriggerKind.minorShare, TriggerKind.hmShare]);
  final byFit = <String, List<String>>{};
  for (final e in p.allEls) {
    if (e.type == 'fit') (byFit[e.fit] ??= []).add(e.id);
  }
  for (final MapEntry(key: fit, value: ids) in byFit.entries) {
    final isCheck = checkAlternatives.containsKey(fit);
    final alts = valveAlternatives[fit] ?? checkAlternatives[fit];
    if (alts == null) continue;
    final opts = <(String, CalcResult, void Function(Project))>[];
    for (final to in alts) {
      void change(Project c) {
        for (final e in c.allEls) {
          if (ids.contains(e.id)) {
            e.fit = to;
            e.variant = '';
          }
        }
      }

      opts.add((to, eval(change), change));
    }
    opts.sort((a, b) => a.$2.hLoss.compareTo(b.$2.hLoss));
    final best = opts.first;
    add(Advice(
      kind: isCheck ? AdviceKind.checkSwap : AdviceKind.valveSwap,
      trigger: fitTrig,
      elIds: ids,
      from: fit,
      to: best.$1,
      alt: opts.length > 1 && opts[1].$2.hLoss < r.hLoss - minGain ? opts[1].$1 : '',
      altLoss: opts.length > 1 ? opts[1].$2.hLoss : 0,
      count: ids.length,
      hLossBefore: r.hLoss,
      hLossAfter: best.$2.hLoss,
      hmBefore: r.hTotal,
      hmAfter: best.$2.hTotal,
      vBefore: r.vMax,
      vAfter: best.$2.vMax,
      apply: best.$3,
    ));
  }

  // 5) elbow kind: standard / short radius / mitre -> long radius
  final byKind = <String, List<String>>{};
  for (final e in p.allEls) {
    if (e.type == 'elbow' && e.kind != 'lr') (byKind[e.kind] ??= []).add(e.id);
  }
  for (final MapEntry(key: kind, value: ids) in byKind.entries) {
    void change(Project c) {
      for (final e in c.allEls) {
        if (ids.contains(e.id)) e.kind = 'lr';
      }
    }

    final r2 = eval(change);
    add(Advice(
      kind: AdviceKind.elbowKind,
      trigger: fitTrig,
      elIds: ids,
      from: kind,
      to: 'lr',
      count: ids.length,
      hLossBefore: r.hLoss,
      hLossAfter: r2.hLoss,
      hmBefore: r.hTotal,
      hmAfter: r2.hTotal,
      vBefore: r.vMax,
      vAfter: r2.vMax,
      apply: change,
    ));
  }

  // 6) 90° -> 2 × 45° where it lowers the loss (axis-aligned elbows only)
  final split = <String>[];
  String splitKind = '';
  for (final row in r.rows) {
    final e = row.el;
    if (e.type != 'elbow' || e.angle != 90) continue;
    if (2 * elbowFt(e.kind, 45) >= elbowFt(e.kind, 90)) continue;
    final d = row.dirIn;
    if (math.max(d.x.abs(), math.max(d.y.abs(), d.z.abs())) < 0.99) continue;
    split.add(e.id);
    splitKind = e.kind;
  }
  if (split.isNotEmpty) {
    void change(Project c) {
      for (final id in split) {
        final at = c.locate(id);
        if (at == null) continue;
        final (list, i) = at;
        final e = list[i];
        e.angle = 45;
        list.insert(i + 1, El('elbow', angle: 45, kind: e.kind, to: e.to));
      }
    }

    final r2 = eval(change);
    add(Advice(
      kind: AdviceKind.elbow2x45,
      trigger: fitTrig,
      elIds: split,
      from: splitKind,
      to: splitKind,
      count: split.length,
      hLossBefore: r.hLoss,
      hLossAfter: r2.hLoss,
      hmBefore: r.hTotal,
      hmAfter: r2.hTotal,
      vBefore: r.vMax,
      vAfter: r2.vMax,
      apply: change,
    ));
  }

  out.sort((a, b) => b.gain.compareTo(a.gain));
  return out.length > limits.maxAdvice ? out.sublist(0, limits.maxAdvice) : out;
}

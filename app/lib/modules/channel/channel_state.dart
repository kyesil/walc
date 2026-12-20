/// Kanal modülü proje yükü (`p.ext['channel']`) ve hesap akışı — saf Dart, SI.
library;

import 'dart:math' as math;

import '../tank/thermal_core.dart';
import 'channel_core.dart';
import 'channel_data.dart';

double _d(Object? v, double def) => v is num && v.isFinite ? v.toDouble() : def;
String _s(Object? v, String def) => v is String && v.isNotEmpty ? v : def;
Map<String, dynamic> _m(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// Kesit sekmelerinin girdi durumu (Kanal ve Kısmi dolu boru sekmeleri ayrı ayrı tutar).
class SectionCase {
  SectionCase({
    required this.sec,
    this.d = 0.3,
    this.b = 1.0,
    this.h = 0.8,
    this.zl = 1.5,
    this.zr = 1.5,
    this.nId = 'trowelConcrete',
    this.n = 0.013,
    this.slopeMode = 'slope',
    this.slope = 0.001,
    this.len = 100,
    this.drop = 0.1,
    this.solve = 'flow',
    this.y = 0.5,
    this.q = 0.3,
    this.fill = 0.8,
    this.wall = 0.01,
    this.matId = 'concrete',
    this.rhoM = 2400,
    this.rhoF = 998,
    this.alpha = 10e-6,
    this.dT = 30,
  });

  /// rect | trap | tri | tube | circ
  String sec;
  double d, b, h, zl, zr;

  /// Manning malzeme kimliği ('' = el ile n).
  String nId;
  double n;

  /// 'slope' doğrudan eğim | 'drop' uzunluk + düşü (KT-012).
  String slopeMode;
  double slope, len, drop;

  /// Çözülen bilinmeyen: flow | depth | slope | size | n
  String solve;

  /// Derinlik ve debi girdileri (çözülen değilse kullanılır).
  double y, q;

  /// Boyut çözümünde daire boru doluluk oranı y/D.
  double fill;

  /// Hacim-ağırlık (KT-018) ve uzama (KT-019) girdileri.
  double wall;
  String matId;
  double rhoM, rhoF, alpha, dT;

  static SectionCase defaultsChannel() => SectionCase(sec: 'rect', b: 1.0, h: 0.8, y: 0.5);
  static SectionCase defaultsPipe() => SectionCase(
      sec: 'circ',
      d: 0.3,
      nId: 'concretePipe',
      n: 0.013,
      y: 0.15,
      q: 0.03,
      slope: 0.005,
      fill: 0.8,
      wall: 0.03,
      matId: 'concrete',
      rhoM: 2400,
      alpha: 10e-6);

  Map<String, dynamic> toJson() => {
        'sec': sec,
        'd': d,
        'b': b,
        'h': h,
        'zl': zl,
        'zr': zr,
        'nId': nId,
        'n': n,
        'sm': slopeMode,
        's': slope,
        'len': len,
        'drop': drop,
        'solve': solve,
        'y': y,
        'q': q,
        'fill': fill,
        'wall': wall,
        'mat': matId,
        'rhoM': rhoM,
        'rhoF': rhoF,
        'alpha': alpha,
        'dT': dT,
      };

  static SectionCase fromJson(Map<String, dynamic> j, SectionCase def) => SectionCase(
        sec: _s(j['sec'], def.sec),
        d: _d(j['d'], def.d),
        b: _d(j['b'], def.b),
        h: _d(j['h'], def.h),
        zl: _d(j['zl'], def.zl),
        zr: _d(j['zr'], def.zr),
        nId: j['nId'] is String ? j['nId'] as String : def.nId,
        n: _d(j['n'], def.n),
        slopeMode: _s(j['sm'], def.slopeMode),
        slope: _d(j['s'], def.slope),
        len: _d(j['len'], def.len),
        drop: _d(j['drop'], def.drop),
        solve: _s(j['solve'], def.solve),
        y: _d(j['y'], def.y),
        q: _d(j['q'], def.q),
        fill: _d(j['fill'], def.fill),
        wall: _d(j['wall'], def.wall),
        matId: _s(j['mat'], def.matId),
        rhoM: _d(j['rhoM'], def.rhoM),
        rhoF: _d(j['rhoF'], def.rhoF),
        alpha: _d(j['alpha'], def.alpha),
        dT: _d(j['dT'], def.dT),
      );

  /// Girilen eğim (m/m).
  double get effSlope => slopeMode == 'drop' ? slopeFromDrop(drop, len) : slope;

  /// Girdilerden kesit.
  ChannelSection get section => switch (sec) {
        'circ' => ChannelSection.circular(d),
        'tube' => ChannelSection.rectTube(b, h),
        'trap' => ChannelSection.trapezoidal(b, zl, zr, height: h),
        'tri' => ChannelSection.triangular(zl, zr, height: h),
        _ => ChannelSection.rectangular(b, height: h),
      };

  /// Bu kesitte geçerli bilinmeyenler.
  List<String> get solves => [
        'flow',
        'depth',
        'slope',
        if (sec != 'tri') 'size',
        'n',
      ];

  /// Seçili Manning kaydı (el ile girişte null).
  ManningMaterial? get material => nId.isEmpty ? null : manningById(nId);
}

/// Kanal hesap uyarıları (UI iki dile çevirir).
enum ChannelIssue {
  /// Girdi/kesit geçersiz.
  invalidInput,

  /// Debi bu eğimde kesitin taşıyabileceğinden büyük (normal derinlik yok).
  overCapacity,

  /// Derinlik kesit/kanal yüksekliğini aşıyor (taşma ya da basınçlı akış).
  overflow,

  /// Daire kesitte Q_dolu < Q < Q_maks: iki derinlik çözümü var.
  twoDepths,

  /// Hız 0.6 m/s altında: çökelme riski (kendi kendini temizleme hızı, `genel-bilgi`).
  lowVelocity,

  /// Hız 3 m/s üstünde: kaplama aşınması riski (`genel-bilgi`).
  highVelocity,

  /// 0.86 < Fr < 1.13 kararsız dalgalı akış (`genel-bilgi`).
  unstableFroude,

  /// Kısmi dolu boruda y/D > 0.8: havalandırma payı kalmaz (`genel-bilgi`, kanalizasyon tasarım pratiği).
  pipeTooFull,

  /// Kanal hava payı (serbest kenar) < %20 yükseklik veya 0.1 m (`genel-bilgi`).
  lowFreeboard,
}

/// Kanal / boru sekmesinin hesap sonucu.
class ChannelOutcome {
  ChannelOutcome({
    this.section,
    this.depth = double.nan,
    this.slope = double.nan,
    this.n = double.nan,
    this.result,
    this.secondDepth,
    this.issues = const [],
  });

  final ChannelSection? section;
  final double depth, slope, n;
  final ChannelResult? result;
  final double? secondDepth;
  final List<ChannelIssue> issues;

  bool get ok => result != null;
}

/// Girdilerden çözüm (F10-1 … F10-6).
ChannelOutcome solveCase(SectionCase c) {
  var s = c.section;
  final sl = c.effSlope;
  final n = c.n;
  bool pos(double v) => v.isFinite && v > 0;
  if (!s.isValid) return ChannelOutcome(issues: const [ChannelIssue.invalidInput]);

  double y = c.y, slope = sl, nn = n;
  double? second;
  final issues = <ChannelIssue>[];
  switch (c.solve) {
    case 'flow':
      if (!pos(y) || !pos(sl) || !pos(n)) {
        return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
      }
    case 'depth':
      if (!pos(c.q) || !pos(sl) || !pos(n)) {
        return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
      }
      final r = normalDepth(s, c.q, n, sl);
      if (r == null) return ChannelOutcome(section: s, issues: const [ChannelIssue.overCapacity]);
      y = r.depth;
      second = r.secondDepth;
      if (second != null) issues.add(ChannelIssue.twoDepths);
    case 'slope':
      if (!pos(y) || !pos(c.q) || !pos(n)) {
        return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
      }
      slope = requiredSlope(s, y, c.q, n);
    case 'size':
      if (!pos(c.q) || !pos(sl) || !pos(n)) {
        return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
      }
      if (s.kind == SectionKind.circular) {
        final f = c.fill.clamp(0.05, 1.0);
        final r = requiredSize(s, s.diameter * f, c.q, n, sl);
        if (r == null) return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
        s = r.section;
        y = r.depth;
      } else {
        if (!pos(y)) return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
        final b = requiredWidth(s, y, c.q, n, sl);
        if (b == null) return ChannelOutcome(section: s, issues: const [ChannelIssue.overCapacity]);
        s = s.withWidth(b);
      }
    case 'n':
      if (!pos(y) || !pos(c.q) || !pos(sl)) {
        return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
      }
      final g = s.at(y);
      nn = manningNFromFlow(
          flow: c.q, area: g.area, wettedPerimeter: g.wettedPerimeter, slope: sl);
  }
  if (!pos(slope) || !pos(nn) || !pos(y)) {
    return ChannelOutcome(section: s, issues: const [ChannelIssue.invalidInput]);
  }
  final lim = s.depthLimit;
  if (lim.isFinite && y > lim * (1 + 1e-9)) {
    issues.add(ChannelIssue.overflow);
    if (s.isClosed) y = lim;
  }
  final r = analyzeChannel(s, y, nn, slope);
  if (r.velocity > 0 && r.velocity < 0.6) issues.add(ChannelIssue.lowVelocity);
  if (r.velocity > 3) issues.add(ChannelIssue.highVelocity);
  if (!r.froude.isNaN && isUnstableFroude(r.froude)) issues.add(ChannelIssue.unstableFroude);
  if (s.kind == SectionKind.circular && y / s.diameter > 0.8 + 1e-9 && y < s.diameter) {
    issues.add(ChannelIssue.pipeTooFull);
  }
  if (!s.isClosed && s.height > 0 && y <= s.height) {
    final fb = s.height - y;
    if (fb < math.max(0.1, 0.2 * y)) issues.add(ChannelIssue.lowFreeboard);
  }
  return ChannelOutcome(
      section: s, depth: y, slope: slope, n: nn, result: r, secondDepth: second, issues: issues);
}

/// Savak sekmesi durumu.
class WeirCase {
  WeirCase({
    this.kind = 'rectC',
    this.len = 1.0,
    this.head = 0.2,
    this.angle = 90,
    this.cd = vNotchCdDefault,
    this.solve = 'flow',
    this.q = 0.1,
    this.side = 0,
    this.dist = 0,
    this.crest = 0,
  });

  /// rectC | rectS | cip | vn
  String kind;
  double len, head, angle, cd;

  /// flow | head
  String solve;
  double q, side, dist, crest;

  WeirKind get weirKind => switch (kind) {
        'rectS' => WeirKind.rectangularSuppressed,
        'cip' => WeirKind.cipolletti,
        'vn' => WeirKind.vNotch,
        _ => WeirKind.rectangularContracted,
      };

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'len': len,
        'head': head,
        'angle': angle,
        'cd': cd,
        'solve': solve,
        'q': q,
        'side': side,
        'dist': dist,
        'crest': crest,
      };

  static WeirCase fromJson(Map<String, dynamic> j) {
    final d = WeirCase();
    return WeirCase(
      kind: _s(j['kind'], d.kind),
      len: _d(j['len'], d.len),
      head: _d(j['head'], d.head),
      angle: _d(j['angle'], d.angle),
      cd: _d(j['cd'], d.cd),
      solve: _s(j['solve'], d.solve),
      q: _d(j['q'], d.q),
      side: _d(j['side'], d.side),
      dist: _d(j['dist'], d.dist),
      crest: _d(j['crest'], d.crest),
    );
  }
}

/// Savak sonucu.
class WeirOutcome {
  const WeirOutcome({this.flow, this.head, this.warnings = const [], this.invalid = false});
  final double? flow, head;
  final List<WeirWarning> warnings;
  final bool invalid;
}

/// Savak çözümü (F10-7, KT-020/021).
WeirOutcome solveWeir(WeirCase w) {
  final k = w.weirKind;
  final needsL = k != WeirKind.vNotch;
  if (needsL && !(w.len > 0)) return const WeirOutcome(invalid: true);
  double h;
  if (w.solve == 'head') {
    if (!(w.q > 0)) return const WeirOutcome(invalid: true);
    final r = weirHead(k, flow: w.q, crestLength: w.len, notchAngleDeg: w.angle, cd: w.cd);
    if (r == null) return const WeirOutcome(invalid: true);
    h = r;
  } else {
    h = w.head;
    if (!(h > 0)) return const WeirOutcome(invalid: true);
  }
  final q = weirFlow(k, head: h, crestLength: w.len, notchAngleDeg: w.angle, cd: w.cd);
  if (!(q > 0)) return const WeirOutcome(invalid: true);
  return WeirOutcome(
    flow: q,
    head: h,
    warnings: weirChecks(k,
        head: h,
        crestLength: w.len,
        notchAngleDeg: w.angle,
        sideContraction: w.side,
        measureDistance: w.dist,
        crestHeight: w.crest),
  );
}

/// Tüm kanal modülü yükü.
class ChannelState {
  ChannelState({String? tab, SectionCase? ch, SectionCase? pipe, WeirCase? weir})
      : tab = tab ?? 'channel',
        ch = ch ?? SectionCase.defaultsChannel(),
        pipe = pipe ?? SectionCase.defaultsPipe(),
        weir = weir ?? WeirCase();

  /// channel | pipe | weir
  String tab;
  SectionCase ch, pipe;
  WeirCase weir;

  /// Birim tercihleri (alan anahtarı → birim kimliği).
  Map<String, String> units = {};

  SectionCase get active => tab == 'pipe' ? pipe : ch;

  Map<String, dynamic> toJson() => {
        'v': 1,
        'tab': tab,
        'ch': ch.toJson(),
        'pipe': pipe.toJson(),
        'weir': weir.toJson(),
        'units': units,
      };

  static ChannelState fromJson(Object? raw) {
    final j = _m(raw);
    final s = ChannelState(
      tab: _s(j['tab'], 'channel'),
      ch: SectionCase.fromJson(_m(j['ch']), SectionCase.defaultsChannel()),
      pipe: SectionCase.fromJson(_m(j['pipe']), SectionCase.defaultsPipe()),
      weir: WeirCase.fromJson(_m(j['weir'])),
    );
    final u = _m(j['units']);
    s.units = {for (final e in u.entries) if (e.value is String) e.key: e.value as String};
    if (!const ['channel', 'pipe', 'weir'].contains(s.tab)) s.tab = 'channel';
    if (s.pipe.sec != 'circ') s.pipe.sec = 'circ';
    if (!const ['rect', 'trap', 'tri', 'tube'].contains(s.ch.sec)) s.ch.sec = 'rect';
    return s;
  }
}

/// Uzunluk genleşmesi (KT-019) kısayolu.
double caseExpansion(SectionCase c) => linearExpansion(c.alpha, c.len, c.dT);

/// EPANET INP metni → ağ modeli (içe aktarma). Saf Dart, hoşgörülü ayrıştırıcı.
///
/// Tüm birim sistemleri (US: CFS/GPM/MGD/IMGD/AFD; SI: LPS/LPM/MLD/CMH/CMD/CMS) ve
/// 2.3 `PRESSURE` seçeneği SI'ya çevrilir. Bilinmeyen ya da modelde karşılığı olmayan
/// bölümler (su kalitesi, sızıntı, arka plan…) atlanır ve uyarı olarak bildirilir.
library;

import 'dart:math' as math;

import 'inp_writer.dart' show epanetWaterNu;
import 'net_issue.dart';
import 'net_model.dart';

/// İçe aktarma sonucu.
class InpImport {
  final Network net;
  final List<NetIssue> issues;

  /// Kaynak dosyanın debi birimi (ör. `GPM`).
  final String flowUnits;
  const InpImport(this.net, this.issues, this.flowUnits);

  bool get hasErrors => issues.any((i) => i.severity == Severity.error);
}

const _flowToM3s = <String, double>{
  'CFS': 0.028316846592,
  'GPM': 6.30901964e-5,
  'MGD': 0.0438126364,
  'IMGD': 0.0526167824,
  'AFD': 0.0142764101,
  'LPS': 1e-3,
  'LPM': 1 / 60000,
  'MLD': 1e6 / 1e3 / 86400,
  'CMH': 1 / 3600,
  'CMD': 1 / 86400,
  'CMS': 1,
};

/// Bölüm başlığı → anahtar.
String _secKey(String line) => line.toUpperCase().replaceAll(RegExp(r'[\[\]\s]'), '');

/// Satırı belirteçlere böler (tırnaklı metin tek belirteç; `;` sonrası yorum).
List<String> _tokens(String line) {
  final out = <String>[];
  final b = StringBuffer();
  var inQ = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      inQ = !inQ;
      if (!inQ) {
        out.add(b.toString());
        b.clear();
      }
      continue;
    }
    if (!inQ && ch == ';') break;
    if (!inQ && (ch == ' ' || ch == '\t' || ch == '\r')) {
      if (b.isNotEmpty) {
        out.add(b.toString());
        b.clear();
      }
      continue;
    }
    b.write(ch);
  }
  if (b.isNotEmpty) out.add(b.toString());
  return out;
}

/// EPANET zaman değeri → saniye (`h:mm[:ss]`, ondalık saat, birimli, AM/PM).
int parseInpTime(List<String> t) {
  if (t.isEmpty) return 0;
  final v = t[0];
  final unit = t.length > 1 ? t[1].toUpperCase() : '';
  double sec;
  if (v.contains(':')) {
    final p = v.split(':').map((e) => double.tryParse(e) ?? 0).toList();
    sec = p[0] * 3600 + (p.length > 1 ? p[1] * 60 : 0) + (p.length > 2 ? p[2] : 0);
  } else {
    final x = double.tryParse(v) ?? 0;
    if (unit.startsWith('SEC')) {
      sec = x;
    } else if (unit.startsWith('MIN')) {
      sec = x * 60;
    } else if (unit.startsWith('DAY')) {
      sec = x * 86400;
    } else {
      sec = x * 3600; // saat (varsayılan) veya AM/PM
    }
  }
  if (unit == 'PM' && sec < 12 * 3600) sec += 12 * 3600;
  if (unit == 'AM' && sec >= 12 * 3600) sec -= 12 * 3600;
  return sec.round();
}

/// INP metnini okur ve SI ağ modeline çevirir.
InpImport readInp(String text) {
  final issues = <NetIssue>[];
  void warn(String code, String tr, String en, {String ref = '', String kind = ''}) =>
      issues.add(NetIssue(Severity.warning, code, tr, en, ref: ref, kind: kind));

  // ---- 1. geçiş: bölümlere ayır
  final secs = <String, List<List<String>>>{};
  final titleLines = <String>[];
  final curveTypeHint = <String, String>{};
  var cur = '';
  String? pendingCurveTag;
  for (final raw in text.split('\n')) {
    final line = raw.replaceAll('\r', '');
    final trimmed = line.trim();
    if (trimmed.startsWith('[')) {
      cur = _secKey(trimmed);
      secs.putIfAbsent(cur, () => []);
      continue;
    }
    if (cur == 'TITLE') {
      if (trimmed.isNotEmpty && !trimmed.startsWith(';')) titleLines.add(trimmed);
      continue;
    }
    if (cur == 'CURVES' && trimmed.startsWith(';')) {
      final m = RegExp(r'^;\s*(PUMP|EFFICIENCY|VOLUME|HEADLOSS|VALVE)\s*:', caseSensitive: false)
          .firstMatch(trimmed);
      if (m != null) pendingCurveTag = m.group(1)!.toUpperCase();
      continue;
    }
    if (cur == 'RULES') {
      secs.putIfAbsent('RULES_RAW', () => []).add([line]);
      continue;
    }
    final t = _tokens(line);
    if (t.isEmpty || cur.isEmpty) continue;
    if (cur == 'CURVES' && pendingCurveTag != null) {
      curveTypeHint.putIfAbsent(t[0], () => pendingCurveTag!);
      pendingCurveTag = null;
    }
    secs.putIfAbsent(cur, () => []).add(t);
  }

  List<List<String>> sec(String k) => secs[k] ?? const [];
  double num(String s, [double def = 0]) => double.tryParse(s) ?? def;

  // ---- seçenekler (birimler önce)
  var flowUnits = 'GPM';
  var pressUnits = '';
  var headloss = 'H-W';
  double? visc;
  var sg = 1.0;
  final opt = NetOptions(headloss: HeadlossFormula.hw, accuracy: 0.001, trials: 200);
  var defPattern = '1';
  for (final t in sec('OPTIONS')) {
    final k = t[0].toUpperCase();
    String a(int i) => t.length > i ? t[i] : '';
    if (k == 'UNITS') {
      flowUnits = a(1).toUpperCase();
    } else if (k == 'PRESSURE' && t.length > 1 && double.tryParse(a(1)) == null) {
      pressUnits = a(1).toUpperCase();
    } else if (k.startsWith('HEADL')) {
      headloss = a(1).toUpperCase();
    } else if (k.startsWith('VISC')) {
      visc = num(a(1), 1);
    } else if (k.startsWith('SPEC')) {
      sg = num(a(t.length > 2 && a(1).toUpperCase().startsWith('GRAV') ? 2 : 1), 1);
    } else if (k.startsWith('TRIAL')) {
      opt.trials = num(a(1), 200).round();
    } else if (k.startsWith('ACCU')) {
      opt.accuracy = num(a(1), 0.001);
    } else if (k.startsWith('UNBA')) {
      opt.unbalancedContinue = a(1).toUpperCase().startsWith('CONT');
      if (t.length > 2) opt.unbalancedExtra = num(a(2), 10).round();
    } else if (k == 'PATTERN') {
      defPattern = a(1);
    } else if (k == 'DEMAND' && a(1).toUpperCase().startsWith('MULT')) {
      opt.demandMult = num(a(2), 1);
    } else if (k == 'DEMAND' && a(1).toUpperCase() == 'MODEL') {
      opt.demandModel = a(2).toUpperCase() == 'PDA' ? 'PDA' : 'DDA';
    } else if (k.startsWith('EMIT') && a(1).toUpperCase().startsWith('EXP')) {
      opt.emitterExp = num(a(2), 0.5);
    } else if (k == 'QUALITY' && a(1).toUpperCase() != 'NONE') {
      warn('imp-quality', 'Su kalitesi seçenekleri atlandı (yalnız hidrolik çözülür).',
          'Water quality options were skipped (hydraulics only).');
    }
  }
  if (!_flowToM3s.containsKey(flowUnits)) {
    warn('imp-units', 'Bilinmeyen debi birimi "$flowUnits"; GPM varsayıldı.',
        'Unknown flow units "$flowUnits"; GPM assumed.');
    flowUnits = 'GPM';
  }
  final us = const {'CFS', 'GPM', 'MGD', 'IMGD', 'AFD'}.contains(flowUnits);
  final qf = _flowToM3s[flowUnits]!;
  final lf = us ? 0.3048 : 1.0; // uzunluk/kot
  final df = us ? 0.0254 : 1e-3; // boru çapı
  final rho = sg * 1000;
  final rg = rho * gStd;
  if (pressUnits.isEmpty) pressUnits = us ? 'PSI' : 'METERS';
  final double pf = switch (pressUnits) {
    'PSI' => 6894.757293168,
    'KPA' => 1000.0,
    'BAR' => 1e5,
    'FEET' => 0.3048 * rg,
    _ => rg, // METERS
  };
  // PDA basınçları (basınç biriminde)
  for (final t in sec('OPTIONS')) {
    final k = t[0].toUpperCase();
    if (k.startsWith('MINI') && t.length > 2 && t[1].toUpperCase().startsWith('PRES')) {
      opt.pdaMin = num(t[2]) * pf;
    } else if (k.startsWith('REQU') && t.length > 2) {
      opt.pdaReq = num(t[2]) * pf;
    } else if (k == 'PRESSURE' && t.length > 2 && t[1].toUpperCase().startsWith('EXP')) {
      opt.pdaExp = num(t[2], 0.5);
    }
  }
  opt.headloss = switch (headloss) {
    'D-W' => HeadlossFormula.dw,
    'C-M' => HeadlossFormula.cm,
    _ => HeadlossFormula.hw,
  };

  // viskozite (EPANET kuralı: >1e-3 çarpan, değilse gerçek değer)
  double nu;
  if (visc == null) {
    nu = epanetWaterNu;
  } else if (visc > 1e-3) {
    nu = visc * epanetWaterNu;
  } else {
    nu = us ? visc * 0.09290304 : visc;
  }
  final fluid = NetFluid(
    name: (sg - 1).abs() < 1e-9 ? 'Su' : 'Akışkan (SG ${sg.toStringAsFixed(3)})',
    ref: '',
    rho: rho,
    nu: nu,
  );

  final net = Network(options: opt, fluid: fluid);
  if (titleLines.isNotEmpty) {
    net.title = titleLines.first;
    net.notes = titleLines.skip(1).join('\n');
  }

  // ---- desenler
  final pats = <String, NetPattern>{};
  for (final t in sec('PATTERNS')) {
    final p = pats.putIfAbsent(t[0], () => NetPattern(id: t[0], mult: []));
    p.mult.addAll(t.skip(1).map((e) => num(e, 1)));
  }
  net.patterns.addAll(pats.values);
  final hasDefPat = pats.containsKey(defPattern);

  // ---- ham eğriler (tür, kullanıma göre sonra belirlenir)
  final rawCurves = <String, List<List<double>>>{};
  for (final t in sec('CURVES')) {
    if (t.length < 3) continue;
    rawCurves.putIfAbsent(t[0], () => []).add([num(t[1]), num(t[2])]);
  }
  final curveUse = <String, String>{};

  // ---- düğümler
  final nodeIndex = <String, NetNode>{};
  void addNode(NetNode n) {
    if (nodeIndex.containsKey(n.id)) {
      warn('imp-dup', 'Yinelenen düğüm kimliği ${n.id} atlandı.',
          'Duplicate node ID ${n.id} skipped.', ref: n.id, kind: 'node');
      return;
    }
    nodeIndex[n.id] = n;
    net.nodes.add(n);
  }

  for (final t in sec('JUNCTIONS')) {
    final n = NetNode(id: t[0], elev: t.length > 1 ? num(t[1]) * lf : 0);
    if (t.length > 2) {
      final q = num(t[2]) * qf;
      if (q != 0) {
        final pat = t.length > 3 ? t[3] : (hasDefPat ? defPattern : '');
        n.demands.add(NetDemand(q, pattern: pat));
      }
    }
    addNode(n);
  }
  for (final t in sec('RESERVOIRS')) {
    final n = NetNode(
      id: t[0],
      kind: NodeKind.reservoir,
      elev: t.length > 1 ? num(t[1]) * lf : 0,
      headPattern: t.length > 2 ? t[2] : '',
    );
    addNode(n);
  }
  for (final t in sec('TANKS')) {
    String a(int i) => t.length > i ? t[i] : '';
    final n = NetNode(
      id: t[0],
      kind: NodeKind.tank,
      elev: num(a(1)) * lf,
      tInit: num(a(2)) * lf,
      tMin: num(a(3)) * lf,
      tMax: num(a(4)) * lf,
      tDiam: num(a(5)) * lf,
      tMinVol: num(a(6)) * lf * lf * lf,
      tVolCurve: a(7) == '*' ? '' : a(7),
      tOverflow: a(8).toUpperCase() == 'YES',
    );
    if (n.tVolCurve.isNotEmpty) curveUse[n.tVolCurve] = CurveType.vol;
    addNode(n);
  }

  // [DEMANDS] — bir düğüm için ilk satır [JUNCTIONS] talebinin yerini alır
  final replaced = <String>{};
  for (final t in sec('DEMANDS')) {
    final n = nodeIndex[t[0]];
    if (n == null || !n.isJunction || t.length < 2) continue;
    if (replaced.add(n.id)) n.demands.clear();
    final q = num(t[1]) * qf;
    final pat = t.length > 2 ? t[2] : (hasDefPat ? defPattern : '');
    n.demands.add(NetDemand(q, pattern: pat));
  }

  // [EMITTERS]: C [akış birimi / (basınç birimi)^0.5]; SI'da basınç sütunu m, US'de psi
  for (final t in sec('EMITTERS')) {
    final n = nodeIndex[t[0]];
    if (n == null || t.length < 2) continue;
    final c = num(t[1]);
    final unitPa = us ? 6894.757293168 : rg;
    n.emitK = c * qf / math.sqrt(unitPa);
  }

  // ---- bağlantılar
  final linkIndex = <String, NetLink>{};
  void addLink(NetLink l) {
    if (linkIndex.containsKey(l.id)) {
      warn('imp-dup', 'Yinelenen bağlantı kimliği ${l.id} atlandı.',
          'Duplicate link ID ${l.id} skipped.', ref: l.id, kind: 'link');
      return;
    }
    if (!nodeIndex.containsKey(l.from) || !nodeIndex.containsKey(l.to)) {
      warn('imp-node', '${l.id} bağlantısının uç düğümü bulunamadı; atlandı.',
          'An end node of link ${l.id} was not found; skipped.', ref: l.id, kind: 'link');
      return;
    }
    linkIndex[l.id] = l;
    net.links.add(l);
  }

  for (final t in sec('PIPES')) {
    if (t.length < 6) continue;
    String a(int i) => t.length > i ? t[i] : '';
    final r = num(a(5));
    final l = NetLink(
      id: t[0],
      from: t[1],
      to: t[2],
      length: num(a(3)) * lf,
      diam: num(a(4)) * df,
      minorK: num(a(6)),
    );
    switch (opt.headloss) {
      case HeadlossFormula.dw:
        l.rough = us ? r * 0.3048e-3 : r * 1e-3;
      case HeadlossFormula.cm:
        l.manN = r;
        l.rough = 0.045e-3;
      default:
        l.hwC = r;
        l.rough = _epsFromHw(r);
    }
    final st = a(7).toUpperCase();
    l.status = st == 'CLOSED' ? PipeStatus.closed : (st == 'CV' ? PipeStatus.cv : PipeStatus.open);
    addLink(l);
  }

  for (final t in sec('PUMPS')) {
    if (t.length < 3) continue;
    final l = NetLink(id: t[0], kind: LinkKind.pump, from: t[1], to: t[2]);
    for (var i = 3; i < t.length - 1; i += 2) {
      final k = t[i].toUpperCase(), v = t[i + 1];
      if (k == 'HEAD') {
        l.pumpModel = PumpModel.curve;
        l.curve = v;
        curveUse[v] = CurveType.pump;
      } else if (k == 'POWER') {
        l.pumpModel = PumpModel.power;
        l.power = num(v) * (us ? 745.6999 : 1000);
      } else if (k == 'SPEED') {
        l.speed = num(v, 1);
      } else if (k == 'PATTERN') {
        l.speedPattern = v;
      }
    }
    addLink(l);
  }

  for (final t in sec('VALVES')) {
    if (t.length < 5) continue;
    String a(int i) => t.length > i ? t[i] : '';
    final vt = a(4).toUpperCase();
    final l = NetLink(
      id: t[0],
      kind: LinkKind.valve,
      from: t[1],
      to: t[2],
      diam: num(a(3)) * df,
      vtype: ValveType.all.contains(vt) ? vt : ValveType.tcv,
      minorK: num(a(6)),
    );
    final s = a(5);
    switch (l.vtype) {
      case ValveType.prv || ValveType.psv || ValveType.pbv:
        l.setting = num(s) * pf;
      case ValveType.fcv:
        l.setting = num(s) * qf;
      case ValveType.gpv:
        l.curve = s;
        curveUse[s] = CurveType.hloss;
      case ValveType.pcv:
        l.setting = num(s);
        if (a(7).isNotEmpty) {
          l.curve = a(7);
          curveUse[l.curve] = CurveType.valve;
        }
      default:
        l.setting = num(s);
    }
    addLink(l);
  }

  // [STATUS]
  for (final t in sec('STATUS')) {
    if (t.length < 2) continue;
    final l = linkIndex[t[0]];
    if (l == null) continue;
    final v = t[1].toUpperCase();
    if (v == 'CLOSED') {
      l.status = l.isValve ? 'closed' : PipeStatus.closed;
    } else if (v == 'OPEN') {
      l.status = l.isValve ? 'open' : PipeStatus.open;
    } else if (v == 'ACTIVE') {
      if (l.isValve) l.status = 'active';
    } else {
      final x = double.tryParse(t[1]);
      if (x == null) continue;
      if (l.isPump) {
        l.speed = x;
      } else if (l.isValve) {
        l.setting = _settingFromInp(l, x, pf, qf);
      }
    }
  }

  // [ENERGY]
  for (final t in sec('ENERGY')) {
    final k = t[0].toUpperCase();
    if (k == 'GLOBAL' && t.length > 2) {
      final what = t[1].toUpperCase();
      if (what.startsWith('PRIC')) opt.energyPrice = num(t[2]);
      if (what.startsWith('PATT')) opt.energyPattern = t[2];
      if (what.startsWith('EFFI')) opt.pumpEff = num(t[2], 75);
    } else if (k == 'DEMAND' && t.length > 2) {
      opt.demandCharge = num(t[2]);
    } else if (k == 'PUMP' && t.length > 3) {
      final l = linkIndex[t[1]];
      if (l == null) continue;
      final what = t[2].toUpperCase();
      if (what.startsWith('PRIC')) l.price = num(t[3]);
      if (what.startsWith('PATT')) l.pricePattern = t[3];
      if (what.startsWith('EFFI')) {
        l.effCurve = t[3];
        curveUse[t[3]] = CurveType.eff;
      }
    }
  }

  // ---- eğriler: türü kullanım, yoksa yorum etiketi belirler; birimler türe göre
  for (final e in rawCurves.entries) {
    final type = curveUse[e.key] ??
        switch (curveTypeHint[e.key]) {
          'EFFICIENCY' => CurveType.eff,
          'VOLUME' => CurveType.vol,
          'HEADLOSS' => CurveType.hloss,
          'VALVE' => CurveType.valve,
          _ => CurveType.pump,
        };
    final pts = [
      for (final p in e.value)
        switch (type) {
          CurveType.pump || CurveType.hloss => [p[0] * qf, p[1] * lf],
          CurveType.eff => [p[0] * qf, p[1]],
          CurveType.vol => [p[0] * lf, p[1] * lf * lf * lf],
          _ => [p[0], p[1]],
        }
    ];
    net.curves.add(NetCurve(id: e.key, type: type, pts: pts));
  }

  // ---- kontroller
  for (final t in sec('CONTROLS')) {
    final up = t.map((e) => e.toUpperCase()).toList();
    if (up.isEmpty || up[0] != 'LINK' || t.length < 6) continue;
    final l = linkIndex[t[1]];
    if (l == null) continue;
    final c = NetControl(link: l.id, enabled: !up.contains('DISABLED'));
    if (up[2] == 'OPEN') {
      c.action = 'open';
    } else if (up[2] == 'CLOSED') {
      c.action = 'closed';
    } else {
      c.action = 'set';
      c.setting = l.isValve ? _settingFromInp(l, num(t[2]), pf, qf) : num(t[2]);
    }
    final ifIdx = up.indexOf('IF');
    final atIdx = up.indexOf('AT');
    if (ifIdx >= 0 && t.length > ifIdx + 4) {
      final n = nodeIndex[t[ifIdx + 2]];
      if (n == null) continue;
      c.node = n.id;
      c.cond = up[ifIdx + 3] == 'BELOW' ? 'below' : 'above';
      final v = num(t[ifIdx + 4]);
      c.value = n.isTank ? v * lf : v * pf;
    } else if (atIdx >= 0 && t.length > atIdx + 2) {
      c.cond = up[atIdx + 1] == 'CLOCKTIME' ? 'clock' : 'time';
      final rest = t.sublist(atIdx + 2).where((e) => e.toUpperCase() != 'DISABLED').toList();
      c.value = parseInpTime(rest).toDouble();
    } else {
      continue;
    }
    net.controls.add(c);
  }

  // ---- kurallar (ham)
  final rawRules = sec('RULES_RAW').map((e) => e[0]).join('\n').trim();
  if (rawRules.isNotEmpty) {
    net.rules = rawRules;
    if (flowUnits != 'LPS' || pressUnits != 'METERS') {
      warn('imp-rules',
          'Kural tabanlı kontroller ham metin olarak alındı; içlerindeki sayısal değerler '
              '$flowUnits/$pressUnits biriminde, uygulama LPS/m yazar — değerleri gözden geçirin.',
          'Rule-based controls were kept as raw text; their values are in $flowUnits/$pressUnits '
              'while the app writes LPS/m — review the values.');
    }
  }

  // ---- zamanlar
  for (final t in sec('TIMES')) {
    final up = t.map((e) => e.toUpperCase()).toList();
    int tm(int from) => parseInpTime(t.sublist(math.min(from, t.length)));
    if (up[0].startsWith('DURA')) {
      opt.duration = tm(1);
    } else if (up[0].startsWith('HYDR')) {
      opt.hydStep = tm(2);
    } else if (up[0].startsWith('PATT') && up.length > 2 && up[1].startsWith('TIME')) {
      opt.patternStep = tm(2);
    } else if (up[0].startsWith('REPO') && up.length > 2 && up[1].startsWith('TIME')) {
      opt.reportStep = tm(2);
    } else if (up[0].startsWith('STAR')) {
      opt.startClock = tm(2);
    }
  }

  // ---- koordinatlar, ara noktalar, etiketler
  var hasCoords = false;
  for (final t in sec('COORDINATES')) {
    final n = nodeIndex[t[0]];
    if (n == null || t.length < 3) continue;
    n.x = num(t[1]);
    n.y = num(t[2]);
    hasCoords = true;
  }
  for (final t in sec('VERTICES')) {
    final l = linkIndex[t[0]];
    if (l == null || t.length < 3) continue;
    l.verts.add([num(t[1]), num(t[2])]);
  }
  for (final t in sec('LABELS')) {
    if (t.length < 3) continue;
    net.labels.add(NetLabel(
      x: num(t[0]),
      y: num(t[1]),
      text: t[2],
      anchor: t.length > 3 ? t[3] : '',
    ));
  }
  if (!hasCoords && net.nodes.isNotEmpty) {
    autoLayout(net);
    warn('imp-layout', 'Dosyada koordinat yok; düğümler otomatik yerleştirildi.',
        'No coordinates in the file; nodes were laid out automatically.');
  }

  // ---- desteklenmeyen bölümler
  const ignored = {
    'QUALITY': ('Su kalitesi başlangıç değerleri', 'Initial water quality'),
    'SOURCES': ('Kalite kaynakları', 'Quality sources'),
    'REACTIONS': ('Reaksiyon katsayıları', 'Reaction coefficients'),
    'MIXING': ('Tank karışım modelleri', 'Tank mixing models'),
    'LEAKAGE': ('Boru sızıntı (FAVAD) verisi', 'Pipe leakage (FAVAD) data'),
    'BACKDROP': ('Arka plan ayarı', 'Backdrop settings'),
    'TAGS': ('Etiketler (tags)', 'Tags'),
    'ROUGHNESS': ('[ROUGHNESS] bölümü', '[ROUGHNESS] section'),
  };
  for (final e in ignored.entries) {
    if (sec(e.key).isNotEmpty) {
      warn('imp-skip', '${e.value.$1} içe aktarılmadı (modelde karşılığı yok).',
          '${e.value.$2} not imported (no counterpart in the model).');
    }
  }
  const known = {
    'TITLE', 'JUNCTIONS', 'RESERVOIRS', 'TANKS', 'PIPES', 'PUMPS', 'VALVES', 'DEMANDS',
    'EMITTERS', 'STATUS', 'PATTERNS', 'CURVES', 'CONTROLS', 'RULES', 'RULES_RAW', 'ENERGY',
    'TIMES', 'REPORT', 'OPTIONS', 'COORDINATES', 'VERTICES', 'LABELS', 'END',
    'QUALITY', 'SOURCES', 'REACTIONS', 'MIXING', 'LEAKAGE', 'BACKDROP', 'TAGS', 'ROUGHNESS',
  };
  for (final k in secs.keys) {
    if (!known.contains(k)) {
      warn('imp-unknown', 'Bilinmeyen bölüm [$k] atlandı.', 'Unknown section [$k] skipped.');
    }
  }

  // görünüm: tüm ağı kapsa
  final bb = net.bounds();
  if (bb != null) {
    net.view.cx = (bb[0] + bb[2]) / 2;
    net.view.cy = (bb[1] + bb[3]) / 2;
    final span = math.max(bb[2] - bb[0], bb[3] - bb[1]);
    net.view.grid = span > 0 ? _niceGrid(span / 20) : 10;
    net.view.scale = span > 0 ? 600 / span : 4;
  }
  if (us) {
    issues.add(NetIssue(Severity.info, 'imp-converted',
        'ABD birimli dosya ($flowUnits, $pressUnits) SI birimlerine çevrildi.',
        'US-unit file ($flowUnits, $pressUnits) was converted to SI units.'));
  }
  return InpImport(net, issues, flowUnits);
}

double _settingFromInp(NetLink l, double x, double pf, double qf) {
  if (ValveType.isPressure(l.vtype)) return x * pf;
  if (l.vtype == ValveType.fcv) return x * qf;
  return x;
}

/// H-W C → yaklaşık ε (m) ([hwFromEps] basamaklarının ters eşlemesi, yalnız D-W
/// karşılaştırması için tahmin).
double _epsFromHw(double c) {
  if (c >= 145) return 0.0015e-3;
  if (c >= 135) return 0.007e-3;
  if (c >= 125) return 0.045e-3;
  if (c >= 115) return 0.15e-3;
  if (c >= 105) return 0.26e-3;
  if (c >= 95) return 0.5e-3;
  if (c >= 85) return 1.0e-3;
  return 2.0e-3;
}

double _niceGrid(double v) {
  if (v <= 0) return 10;
  final p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  final m = v / p;
  return (m < 2 ? 1 : (m < 5 ? 2 : 5)) * p;
}

/// Koordinatı olmayan ağlar için basit katmanlı yerleşim: sabit yüklü düğümlerden
/// başlayıp genişlik öncelikli katmanlara dizer (aralık 50 m).
void autoLayout(Network net) {
  final adj = <String, List<String>>{for (final n in net.nodes) n.id: []};
  for (final l in net.links) {
    adj[l.from]?.add(l.to);
    adj[l.to]?.add(l.from);
  }
  final layer = <String, int>{};
  final roots = [
    ...net.nodes.where((n) => n.isFixedHead).map((n) => n.id),
    ...net.nodes.map((n) => n.id),
  ];
  for (final r in roots) {
    if (layer.containsKey(r)) continue;
    final base = layer.isEmpty ? 0 : layer.values.reduce(math.max) + 1;
    layer[r] = base;
    final q = [r];
    while (q.isNotEmpty) {
      final c = q.removeAt(0);
      for (final o in adj[c]!) {
        if (!layer.containsKey(o)) {
          layer[o] = layer[c]! + 1;
          q.add(o);
        }
      }
    }
  }
  final count = <int, int>{};
  for (final n in net.nodes) {
    final ly = layer[n.id] ?? 0;
    final k = count[ly] = (count[ly] ?? 0) + 1;
    n.x = ly * 50.0;
    n.y = -(k - 1) * 50.0;
  }
}

/// Ağ modeli → EPANET 2.3 INP metni.
///
/// Her zaman `UNITS LPS` + `PRESSURE METERS` yazılır (lane E sözleşmesi): debi L/s,
/// uzunluk/kot/yük m, çap mm, D-W pürüzlülüğü mm, basınç ayarları akışkan sütunu m.
/// SI model değerleri burada dönüştürülür; sonuçlar `net_results.dart`'ta geri çevrilir.
///
/// EPANET'te doğrudan karşılığı olmayan öğeler öykünülür (README.md "Eşleme"):
/// - sabit debili pompa → KAPALI kısa boru + uç düğümlerde ±Q talebi (F06-1);
/// - sabit basma artışlı pompa → iki noktalı, neredeyse düz eğri (±%0.01, Q ≤ 1 m³/s);
/// - eğrisiz sabit verim → iki noktalı düz verim eğrisi.
library;

import 'dart:math' as math;

import 'net_model.dart';

/// EPANET'in iç su viskozitesi (1.1e-5 ft²/s) — m²/s.
const double epanetWaterNu = 1.1e-5 * 0.09290304;

/// INP üretiminin çıktısı.
class InpOutput {
  final String text;

  /// Öykünme için eklenen düğüm talepleri (düğüm → m³/s, çıkış +). Sonuç gösteriminde
  /// tüketici talebinden düşülür.
  final Map<String, double> emulatedDemand;

  /// Öykünülen sabit debili pompalar (kimlik).
  final Set<String> fixedFlowPumps;

  const InpOutput(this.text, this.emulatedDemand, this.fixedFlowPumps);
}

/// Sayıyı INP için yazar (gereksiz sıfırlar atılır, 10 anlamlı basamak).
String fmtNum(double v) {
  if (v.isNaN || v.isInfinite) return '0';
  if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
  var s = v.toStringAsPrecision(10);
  if (s.contains('e')) {
    final parts = s.split('e');
    var m = parts[0];
    if (m.contains('.')) m = m.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return '${m}e${parts[1]}';
  }
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return s;
}

/// Saniyeyi `h:mm:ss` biçimine çevirir.
String fmtTime(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
}

const _lps = 1000.0; // m³/s → L/s

/// Ağı EPANET INP metnine çevirir. [headlossOverride] verilirse ağın formülü yerine o
/// kullanılır ("yöntemleri karşılaştır" çalıştırması, öneri #24).
InpOutput writeInp(Network net, {String? headlossOverride}) {
  final b = StringBuffer();
  final rho = net.fluid.rho;
  final rg = rho * gStd;
  final hl = headlossOverride ?? net.options.headloss;
  final emulated = <String, double>{};
  final fixedFlow = <String>{};
  final extraCurves = <NetCurve>[];
  final energyLines = <String>[];

  // öykünme hazırlığı
  for (final l in net.links) {
    if (!l.isPump || l.status == PipeStatus.closed) continue;
    if (l.pumpModel == PumpModel.flow) {
      fixedFlow.add(l.id);
      final a = net.node(l.from), z = net.node(l.to);
      if (a != null && a.isJunction) emulated[a.id] = (emulated[a.id] ?? 0) + l.qFix;
      if (z != null && z.isJunction) emulated[z.id] = (emulated[z.id] ?? 0) - l.qFix;
    }
  }

  void section(String name) => b.write('\n[$name]\n');
  String id(String s) => s; // kimlikler modelde zaten geçerli tutulur

  // [TITLE]
  b.write('[TITLE]\n');
  b.write('${net.title.isEmpty ? 'Walculator network' : net.title.replaceAll('\n', ' ')}\n');
  for (final line in net.notes.split('\n')) {
    if (line.trim().isNotEmpty) b.write(';${line.trim()}\n');
  }

  // [JUNCTIONS]
  section('JUNCTIONS');
  b.write(';ID\tElev\tDemand\tPattern\n');
  for (final n in net.nodes.where((n) => n.isJunction)) {
    b.write('${id(n.id)}\t${fmtNum(n.elev)}\t0\t;\n');
  }

  // [RESERVOIRS]
  section('RESERVOIRS');
  b.write(';ID\tHead\tPattern\n');
  for (final n in net.nodes
      .where((n) => n.kind == NodeKind.reservoir || n.kind == NodeKind.pnode)) {
    b.write('${id(n.id)}\t${fmtNum(n.fixedHead(rho))}'
        '${n.headPattern.isEmpty ? '' : '\t${n.headPattern}'}\t;\n');
  }

  // [TANKS]
  section('TANKS');
  b.write(';ID\tElev\tInitLvl\tMinLvl\tMaxLvl\tDiam\tMinVol\tVolCurve\tOverflow\n');
  for (final n in net.nodes.where((n) => n.isTank)) {
    b.write('${id(n.id)}\t${fmtNum(n.elev)}\t${fmtNum(n.tInit)}\t${fmtNum(n.tMin)}\t'
        '${fmtNum(n.tMax)}\t${fmtNum(n.tDiam)}\t${fmtNum(n.tMinVol)}\t'
        '${n.tVolCurve.isEmpty ? '*' : n.tVolCurve}\t${n.tOverflow ? 'YES' : 'NO'}\t;\n');
  }

  String rough(NetLink l) => switch (hl) {
        HeadlossFormula.hw => fmtNum(l.hwCEff),
        HeadlossFormula.cm => fmtNum(l.manNEff),
        // EPANET D-W pürüzlülüğü > 0 ister (hata 202): pürüzsüz boru 1e-6 mm yazılır (etkisiz)
        _ => fmtNum(math.max(l.rough * 1000, 1e-6)),
      };

  // [PIPES]
  section('PIPES');
  b.write(';ID\tNode1\tNode2\tLength\tDiameter\tRoughness\tMinorLoss\tStatus\n');
  for (final l in net.links) {
    if (l.isPipe) {
      final st = switch (l.status) {
        PipeStatus.closed => 'Closed',
        PipeStatus.cv => 'CV',
        _ => 'Open',
      };
      b.write('${id(l.id)}\t${l.from}\t${l.to}\t${fmtNum(l.length)}\t'
          '${fmtNum(l.diam * 1000)}\t${rough(l)}\t${fmtNum(l.totalK)}\t$st\t;\n');
    } else if (fixedFlow.contains(l.id)) {
      // sabit debili pompa: kapalı kısa boru (akış talep çiftiyle verilir)
      final r = switch (hl) {
        HeadlossFormula.hw => '130',
        HeadlossFormula.cm => '0.011',
        _ => '0.1',
      };
      b.write('${id(l.id)}\t${l.from}\t${l.to}\t1\t1000\t$r\t0\tClosed\t;fixed-flow pump\n');
    }
  }

  // [PUMPS]
  section('PUMPS');
  b.write(';ID\tNode1\tNode2\tParameters\n');
  for (final l in net.links.where((l) => l.isPump && !fixedFlow.contains(l.id))) {
    final params = <String>[];
    switch (l.pumpModel) {
      case PumpModel.power:
        params.add('POWER ${fmtNum(l.power / 1000)}');
      case PumpModel.head:
        final cid = '__H_${l.id}';
        final h = l.hFix;
        extraCurves.add(NetCurve(id: cid, pts: [
          [0, h * (1 + 1e-4)],
          [100, h * (1 - 0.0099)],
        ]));
        params.add('HEAD $cid');
      default:
        if (l.curve.isNotEmpty) params.add('HEAD ${l.curve}');
    }
    if (l.speed != 1) params.add('SPEED ${fmtNum(l.speed)}');
    if (l.speedPattern.isNotEmpty) params.add('PATTERN ${l.speedPattern}');
    b.write('${id(l.id)}\t${l.from}\t${l.to}\t${params.join(' ')}\t;\n');
    if (l.effCurve.isNotEmpty) {
      energyLines.add('PUMP ${l.id} EFFIC ${l.effCurve}');
    } else if (l.effFixed > 0) {
      final cid = '__E_${l.id}';
      extraCurves.add(NetCurve(id: cid, type: CurveType.eff, pts: [
        [0, l.effFixed * 100],
        [100, l.effFixed * 100],
      ]));
      energyLines.add('PUMP ${l.id} EFFIC $cid');
    }
    if (l.price > 0) energyLines.add('PUMP ${l.id} PRICE ${fmtNum(l.price)}');
    if (l.pricePattern.isNotEmpty) energyLines.add('PUMP ${l.id} PATTERN ${l.pricePattern}');
  }

  // [VALVES]
  section('VALVES');
  b.write(';ID\tNode1\tNode2\tDiameter\tType\tSetting\tMinorLoss\n');
  for (final l in net.links.where((l) => l.isValve)) {
    final String set = switch (l.vtype) {
      ValveType.prv || ValveType.psv || ValveType.pbv => fmtNum(l.setting / rg),
      ValveType.fcv => fmtNum(l.setting * _lps),
      ValveType.gpv => l.curve,
      _ => fmtNum(l.setting),
    };
    final tail = l.vtype == ValveType.pcv && l.curve.isNotEmpty ? '\t${l.curve}' : '';
    b.write('${id(l.id)}\t${l.from}\t${l.to}\t${fmtNum(l.diam * 1000)}\t${l.vtype}\t'
        '$set\t${fmtNum(l.totalK)}$tail\t;\n');
  }

  // [DEMANDS]
  section('DEMANDS');
  b.write(';Junction\tDemand\tPattern\tCategory\n');
  for (final n in net.nodes.where((n) => n.isJunction)) {
    for (final d in n.demands) {
      if (d.q == 0) continue;
      b.write('${n.id}\t${fmtNum(d.q * _lps)}\t${d.pattern.isEmpty ? '' : d.pattern}'
          '${d.cat.isEmpty ? '' : '\t;${d.cat}'}\n');
    }
    final e = emulated[n.id];
    if (e != null && e != 0) {
      b.write('${n.id}\t${fmtNum(e * _lps)}\t\t;fixed-flow pump\n');
    }
  }

  // [STATUS]
  section('STATUS');
  b.write(';ID\tStatus/Setting\n');
  for (final l in net.links) {
    if (l.isPump && !fixedFlow.contains(l.id) && l.status == PipeStatus.closed) {
      b.write('${l.id}\tClosed\n');
    }
    if (l.isValve && l.status == 'open') b.write('${l.id}\tOpen\n');
    if (l.isValve && l.status == 'closed') b.write('${l.id}\tClosed\n');
  }

  // [PATTERNS]
  section('PATTERNS');
  b.write(';ID\tMultipliers\n');
  for (final p in net.patterns) {
    final m = p.mult.isEmpty ? [1.0] : p.mult;
    for (var i = 0; i < m.length; i += 6) {
      b.write('${p.id}\t${m.sublist(i, math.min(i + 6, m.length)).map(fmtNum).join('\t')}\n');
    }
  }

  // [CURVES]
  section('CURVES');
  b.write(';ID\tX-Value\tY-Value\n');
  for (final c in [...net.curves, ...extraCurves]) {
    if (c.type == CurveType.npshr || c.pts.isEmpty) continue; // EPANET dışı eğri
    final tag = switch (c.type) {
      CurveType.eff => 'EFFICIENCY',
      CurveType.vol => 'VOLUME',
      CurveType.hloss => 'HEADLOSS',
      CurveType.valve => 'VALVE',
      _ => 'PUMP',
    };
    b.write(';$tag:\n');
    final flowX = c.type == CurveType.pump || c.type == CurveType.eff || c.type == CurveType.hloss;
    for (final p in c.pts) {
      b.write('${c.id}\t${fmtNum(flowX ? p[0] * _lps : p[0])}\t${fmtNum(p[1])}\n');
    }
  }

  // [CONTROLS]
  section('CONTROLS');
  for (final c in net.controls) {
    final l = net.link(c.link);
    if (l == null) continue;
    final String act = switch (c.action) {
      'closed' => 'CLOSED',
      'set' => fmtNum(_settingToInp(l, c.setting, rg)),
      _ => 'OPEN',
    };
    String cond;
    switch (c.cond) {
      case 'time':
        cond = 'AT TIME ${fmtTime(c.value.round())}';
      case 'clock':
        cond = 'AT CLOCKTIME ${fmtTime(c.value.round())}';
      default:
        final n = net.node(c.node);
        if (n == null) continue;
        // tankta seviye (m), birleşimde basınç (Pa → m)
        final v = n.isTank ? c.value : c.value / rg;
        cond = 'IF NODE ${n.id} ${c.cond == 'below' ? 'BELOW' : 'ABOVE'} ${fmtNum(v)}';
    }
    b.write('LINK ${l.id} $act $cond${c.enabled ? '' : ' DISABLED'}\n');
  }

  // [RULES]
  section('RULES');
  if (net.rules.trim().isNotEmpty) b.write('${net.rules.trim()}\n');

  // [ENERGY]
  section('ENERGY');
  b.write('Global Efficiency\t${fmtNum(net.options.pumpEff)}\n');
  b.write('Global Price\t${fmtNum(net.options.energyPrice)}\n');
  if (net.options.energyPattern.isNotEmpty) {
    b.write('Global Pattern\t${net.options.energyPattern}\n');
  }
  b.write('Demand Charge\t${fmtNum(net.options.demandCharge)}\n');
  for (final e in energyLines) {
    b.write('$e\n');
  }

  // [EMITTERS]
  section('EMITTERS');
  b.write(';Junction\tCoefficient\n');
  for (final n in net.nodes.where((n) => n.isJunction && n.emitK > 0)) {
    // Q[L/s] = C·√h[m]; h = Δp/(ρg) → C = K_SI·√(ρg)·1000
    b.write('${n.id}\t${fmtNum(n.emitK * math.sqrt(rg) * _lps)}\n');
  }

  // [TIMES]
  final o = net.options;
  section('TIMES');
  b.write('Duration\t${fmtTime(o.duration)}\n');
  b.write('Hydraulic Timestep\t${fmtTime(o.hydStep)}\n');
  b.write('Pattern Timestep\t${fmtTime(o.patternStep)}\n');
  b.write('Report Timestep\t${fmtTime(o.reportStep)}\n');
  b.write('Report Start\t0:00:00\n');
  b.write('Start ClockTime\t${fmtTime(o.startClock)}\n');
  b.write('Statistic\tNONE\n');

  // [REPORT]
  section('REPORT');
  b.write('Status\tYes\nSummary\tNo\nPage\t0\n');

  // [OPTIONS]
  section('OPTIONS');
  b.write('Units\tLPS\n');
  b.write('Pressure\tMETERS\n');
  b.write('Headloss\t${HeadlossFormula.epanet(hl)}\n');
  final nu = net.fluid.nu;
  b.write('Viscosity\t${fmtNum(nu <= 1e-3 ? nu : nu / epanetWaterNu)}\n');
  b.write('Specific Gravity\t${fmtNum(rho / 1000)}\n');
  b.write('Trials\t${o.trials}\n');
  b.write('Accuracy\t${fmtNum(o.accuracy)}\n');
  b.write('Unbalanced\t${o.unbalancedContinue ? 'Continue ${o.unbalancedExtra}' : 'Stop'}\n');
  b.write('Demand Multiplier\t${fmtNum(o.demandMult)}\n');
  if (o.demandModel == 'PDA') {
    b.write('Demand Model\tPDA\n');
    b.write('Minimum Pressure\t${fmtNum(o.pdaMin / rg)}\n');
    b.write('Required Pressure\t${fmtNum(o.pdaReq / rg)}\n');
    b.write('Pressure Exponent\t${fmtNum(o.pdaExp)}\n');
  } else {
    b.write('Demand Model\tDDA\n');
  }
  b.write('Emitter Exponent\t${fmtNum(o.emitterExp)}\n');
  b.write('Quality\tNONE\n');
  // "1" adlı bir desen varsa EPANET onu desensiz taleplere uygular — engelle
  if (net.patternById('1') != null) b.write('Pattern\t__NONE__\n');

  // [COORDINATES]
  section('COORDINATES');
  b.write(';Node\tX-Coord\tY-Coord\n');
  for (final n in net.nodes) {
    b.write('${n.id}\t${fmtNum(n.x)}\t${fmtNum(n.y)}\n');
  }

  // [VERTICES]
  section('VERTICES');
  b.write(';Link\tX-Coord\tY-Coord\n');
  for (final l in net.links) {
    for (final v in l.verts) {
      b.write('${l.id}\t${fmtNum(v[0])}\t${fmtNum(v[1])}\n');
    }
  }

  // [LABELS]
  section('LABELS');
  for (final lb in net.labels) {
    final t = lb.text.replaceAll('"', "'").replaceAll('\n', ' ');
    b.write('${fmtNum(lb.x)}\t${fmtNum(lb.y)}\t"$t"${lb.anchor.isEmpty ? '' : '\t${lb.anchor}'}\n');
  }

  b.write('\n[END]\n');
  return InpOutput(b.toString(), emulated, fixedFlow);
}

/// Kontrol ayarını INP birimine çevirir (pompa: hız oranı; basınç vanaları Pa → m;
/// FCV m³/s → L/s; diğerleri olduğu gibi).
double _settingToInp(NetLink l, double s, double rg) {
  if (l.isValve) {
    if (ValveType.isPressure(l.vtype)) return s / rg;
    if (l.vtype == ValveType.fcv) return s * _lps;
  }
  return s;
}

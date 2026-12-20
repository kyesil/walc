/// Hesap öncesi ve sonrası ağ kontrolleri, model sağlık raporu (AG-140, AG-141,
/// AG-143…AG-145, AG-148, AG-219; öneri #11, #28). Saf Dart.
library;

import 'dart:math' as math;

import 'net_i18n.dart';
import 'net_issue.dart';
import 'net_model.dart';
import 'net_results.dart';

NetIssue _e(String code, String tr, String en, [String ref = '', String kind = '']) =>
    NetIssue(Severity.error, code, tr, en, ref: ref, kind: kind);
NetIssue _w(String code, String tr, String en, [String ref = '', String kind = '', int t = -1]) =>
    NetIssue(Severity.warning, code, tr, en, ref: ref, kind: kind, t: t);
NetIssue _i(String code, String tr, String en, [String ref = '', String kind = '']) =>
    NetIssue(Severity.info, code, tr, en, ref: ref, kind: kind);

/// Hesap öncesi kontroller. Hata (error) varsa motor çalıştırılmamalıdır.
List<NetIssue> preChecks(Network net) {
  final out = <NetIssue>[];
  if (net.nodes.isEmpty || net.links.isEmpty) {
    out.add(_e('empty', 'Ağ boş: en az iki düğüm ve bir boru çizin.',
        'The network is empty: draw at least two nodes and one pipe.'));
    return out;
  }

  // ---- kimlikler
  final nodeIds = <String>{};
  for (final n in net.nodes) {
    if (!isValidNetId(n.id)) {
      out.add(_e('bad-id', 'Geçersiz düğüm kimliği "${n.id}" (boşluk, ; veya " olamaz, en çok 31 karakter).',
          'Invalid node ID "${n.id}" (no spaces, ; or ", max 31 characters).', n.id, 'node'));
    }
    if (!nodeIds.add(n.id)) {
      out.add(_e('dup-node', 'Aynı kimlikli iki düğüm: ${n.id}.', 'Two nodes share the ID ${n.id}.',
          n.id, 'node'));
    }
  }
  final linkIds = <String>{};
  for (final l in net.links) {
    if (!isValidNetId(l.id)) {
      out.add(_e('bad-id', 'Geçersiz bağlantı kimliği "${l.id}".', 'Invalid link ID "${l.id}".',
          l.id, 'link'));
    }
    if (!linkIds.add(l.id)) {
      out.add(_e('dup-link', 'Aynı kimlikli iki bağlantı: ${l.id}.', 'Two links share the ID ${l.id}.',
          l.id, 'link'));
    }
    if (!nodeIds.contains(l.from) || !nodeIds.contains(l.to)) {
      out.add(_e('dangling', '${l.id}: uç düğümü bulunamadı.', '${l.id}: an end node is missing.',
          l.id, 'link'));
    } else if (l.from == l.to) {
      out.add(_e('self-loop', '${l.id}: başlangıç ve bitiş aynı düğüm.',
          '${l.id}: start and end node are the same.', l.id, 'link'));
    }
  }
  if (out.any((i) => i.severity == Severity.error)) return out;

  final rho = net.fluid.rho;
  final linkCount = <String, int>{};
  for (final l in net.links) {
    linkCount[l.from] = (linkCount[l.from] ?? 0) + 1;
    linkCount[l.to] = (linkCount[l.to] ?? 0) + 1;
  }

  // ---- akışkan
  if (!(rho > 0) || !(net.fluid.nu > 0)) {
    out.add(_e('fluid', 'Akışkan yoğunluğu ve viskozitesi sıfırdan büyük olmalı.',
        'Fluid density and viscosity must be greater than zero.'));
  }
  if (net.options.headloss == HeadlossFormula.hw &&
      ((rho - 998).abs() > 30 || net.fluid.nu > 2e-6)) {
    out.add(_w('hw-fluid',
        'Hazen-Williams yalnız olağan sıcaklıktaki su için geçerlidir; bu akışkanda Darcy-Weisbach kullanın.',
        'Hazen-Williams is only valid for water at ordinary temperatures; use Darcy-Weisbach for this fluid.'));
  }

  // ---- düğümler
  final patternIds = {for (final p in net.patterns) p.id};
  final curveIds = {for (final c in net.curves) c.id};
  for (final n in net.nodes) {
    if ((linkCount[n.id] ?? 0) == 0) {
      out.add(_e('unconnected', '${n.id} düğümü hiçbir boruya bağlı değil.',
          'Node ${n.id} is not connected to any pipe.', n.id, 'node'));
    }
    for (final d in n.demands) {
      if (d.pattern.isNotEmpty && !patternIds.contains(d.pattern)) {
        out.add(_e('no-pattern', '${n.id}: talep deseni "${d.pattern}" tanımlı değil.',
            '${n.id}: demand pattern "${d.pattern}" is not defined.', n.id, 'node'));
      }
      if (d.q.isNaN) {
        out.add(_e('nan', '${n.id}: talep değeri geçersiz.', '${n.id}: invalid demand value.', n.id, 'node'));
      }
    }
    if (n.headPattern.isNotEmpty && !patternIds.contains(n.headPattern)) {
      out.add(_e('no-pattern', '${n.id}: yük deseni "${n.headPattern}" tanımlı değil.',
          '${n.id}: head pattern "${n.headPattern}" is not defined.', n.id, 'node'));
    }
    if (n.isTank) {
      if (!(n.tMin <= n.tInit && n.tInit <= n.tMax) || n.tMin < 0) {
        out.add(_e('tank-levels', '${n.id}: tank seviyeleri min ≤ başlangıç ≤ maks olmalı.',
            '${n.id}: tank levels must satisfy min ≤ initial ≤ max.', n.id, 'node'));
      }
      if (n.tVolCurve.isEmpty && !(n.tDiam > 0)) {
        out.add(_e('tank-diam', '${n.id}: tank çapı sıfırdan büyük olmalı.',
            '${n.id}: tank diameter must be greater than zero.', n.id, 'node'));
      }
      if (n.tVolCurve.isNotEmpty && !curveIds.contains(n.tVolCurve)) {
        out.add(_e('no-curve', '${n.id}: hacim eğrisi "${n.tVolCurve}" tanımlı değil.',
            '${n.id}: volume curve "${n.tVolCurve}" is not defined.', n.id, 'node'));
      }
      if (!net.options.isEps) {
        out.add(_i('tank-steady',
            '${n.id}: kararlı hal hesabında tank seviyesi başlangıç değerinde sabit kabul edilir; seviyenin zamanla değişimi için süre girin.',
            '${n.id}: in a steady-state run the tank level stays at its initial value; set a duration to simulate level changes.',
            n.id, 'node'));
      }
    }
    if (n.kind == NodeKind.pnode && (linkCount[n.id] ?? 0) > 1) {
      out.add(_i('pnode-links',
          '${n.id}: uç basınç düğümüne birden çok boru bağlı; genellikle tek borulu uçta kullanılır.',
          '${n.id}: several pipes meet at an end-pressure node; it is normally used at a single-pipe end.',
          n.id, 'node'));
    }
    if (n.emitK < 0) {
      out.add(_e('emitter', '${n.id}: sprinkler K negatif olamaz.', '${n.id}: sprinkler K cannot be negative.',
          n.id, 'node'));
    }
  }

  // ---- bağlantılar
  for (final l in net.links) {
    final a = net.node(l.from)!, b = net.node(l.to)!;
    if (l.isPipe) {
      if (!(l.length > 0)) {
        out.add(_e('pipe-length', '${l.id}: boru uzunluğu sıfırdan büyük olmalı.',
            '${l.id}: pipe length must be greater than zero.', l.id, 'link'));
      }
      if (!(l.diam > 0)) {
        out.add(_e('pipe-diam', '${l.id}: iç çap sıfırdan büyük olmalı.',
            '${l.id}: inner diameter must be greater than zero.', l.id, 'link'));
      }
      switch (net.options.headloss) {
        case HeadlossFormula.dw:
          if (l.rough < 0 || l.rough.isNaN) {
            out.add(_e('pipe-rough', '${l.id}: pürüzlülük negatif olamaz.', '${l.id}: roughness cannot be negative.',
                l.id, 'link'));
          } else if (l.diam > 0 && l.rough / l.diam > 0.05) {
            out.add(_w('pipe-rough-high', '${l.id}: bağıl pürüzlülük çok yüksek (ε/D > 0.05).',
                '${l.id}: relative roughness is very high (ε/D > 0.05).', l.id, 'link'));
          }
        case HeadlossFormula.hw:
          if (!(l.hwCEff > 0)) {
            out.add(_e('pipe-rough', '${l.id}: Hazen-Williams C sıfırdan büyük olmalı.',
                '${l.id}: Hazen-Williams C must be greater than zero.', l.id, 'link'));
          }
        default:
          if (!(l.manNEff > 0)) {
            out.add(_e('pipe-rough', '${l.id}: Manning n sıfırdan büyük olmalı.',
                '${l.id}: Manning n must be greater than zero.', l.id, 'link'));
          }
      }
      final dz = (a.elev - b.elev).abs();
      if (l.length > 0 && l.length + 1e-6 < dz) {
        out.add(_w('pipe-short',
            '${l.id}: boru uzunluğu (${_f(l.length)} m) uç kot farkından (${_f(dz)} m) kısa; uzunluk en az ${_f(dz)} m olmalı.',
            '${l.id}: pipe length (${_f(l.length)} m) is shorter than the end elevation difference (${_f(dz)} m); it should be at least ${_f(dz)} m.',
            l.id, 'link'));
      }
      for (final f in l.fittings) {
        if (f.kind == 'orifice' && f.on) {
          final w = orificeIssueText(
              orificeIssue(f.value, l.diam, edge: f.edge, dim: f.edgeDim, psi: f.bevel, d2: f.d2));
          if (w != null) out.add(_w('orifice', '${l.id}: ${w.$1}', '${l.id}: ${w.$2}', l.id, 'link'));
        }
        if ((f.kind == 'cv' || f.kind == 'kv') && f.on && f.value <= 0) {
          out.add(_w('cvkv', '${l.id}: Cv/Kv sıfırdan büyük olmalı.', '${l.id}: Cv/Kv must be greater than zero.',
              l.id, 'link'));
        }
      }
    } else if (l.isPump) {
      _checkPump(net, l, curveIds, patternIds, out);
    } else {
      _checkValve(net, l, curveIds, out);
    }
  }

  // ---- kontroller
  for (final c in net.controls) {
    final l = net.link(c.link);
    if (l == null) {
      out.add(_e('ctl-link', 'Kontrol tanımsız bağlantıya başvuruyor: ${c.link}.',
          'A control refers to an undefined link: ${c.link}.', c.link, 'link'));
      continue;
    }
    if (l.isPipe && l.status == PipeStatus.cv) {
      out.add(_e('ctl-cv', '${l.id}: çekvalfli boru kontrol edilemez.', '${l.id}: a check-valve pipe cannot be controlled.',
          l.id, 'link'));
    }
    if (l.isValve && l.vtype == ValveType.gpv && c.action == 'set') {
      out.add(_e('ctl-gpv', '${l.id}: genel amaçlı vananın ayarı kontrolle değiştirilemez.',
          '${l.id}: a general-purpose valve setting cannot be changed by a control.', l.id, 'link'));
    }
    if ((c.cond == 'above' || c.cond == 'below') && net.node(c.node) == null) {
      out.add(_e('ctl-node', 'Kontrol tanımsız düğüme başvuruyor: ${c.node}.',
          'A control refers to an undefined node: ${c.node}.', c.node, 'node'));
    }
  }
  if (net.options.energyPattern.isNotEmpty && !patternIds.contains(net.options.energyPattern)) {
    out.add(_e('no-pattern', 'Enerji fiyat deseni "${net.options.energyPattern}" tanımlı değil.',
        'Energy price pattern "${net.options.energyPattern}" is not defined.'));
  }

  // ---- eğriler
  for (final c in net.curves) {
    for (var i = 1; i < c.pts.length; i++) {
      if (!(c.pts[i][0] > c.pts[i - 1][0])) {
        out.add(_e('curve-x', '${c.id}: eğrinin x değerleri artan sırada olmalı.',
            '${c.id}: curve x-values must be increasing.', c.id, 'curve'));
        break;
      }
    }
  }

  // ---- basınç referansı / alt ağlar (AG-217, AG-218)
  final comps = net.components();
  if (!net.nodes.any((n) => n.isFixedHead)) {
    out.add(_e('no-source',
        'Ağda basınç referansı yok: en az bir tank, rezervuar ya da uç basınç düğümü ekleyin (kapalı devrede genleşme tankı gibi).',
        'The network has no pressure reference: add at least one tank, reservoir or end-pressure node (like an expansion tank in a closed loop).'));
  } else if (comps.length > 1) {
    var k = 0;
    for (final c in comps) {
      k++;
      if (!c.any((id) => net.node(id)!.isFixedHead)) {
        final first = c.first;
        out.add(_e('sub-no-source',
            'Alt ağ $k (${c.length} düğüm, ör. $first) bir basınç referansına bağlı değil; her bağımsız alt ağın kendi tankı/rezervuarı olmalı.',
            'Sub-network $k (${c.length} nodes, e.g. $first) has no pressure reference; each independent sub-network needs its own tank/reservoir.',
            first, 'node'));
      }
    }
  }

  // ---- olanaksız kotlar: pompasız alt ağda en yüksek kaynak yükünden yüksek düğüm
  for (final c in comps) {
    final hasPump = net.links.any((l) => l.isPump && c.contains(l.from));
    if (hasPump) continue;
    final heads = [
      for (final id in c)
        if (net.node(id)!.isFixedHead) net.node(id)!.fixedHead(rho)
    ];
    if (heads.isEmpty) continue;
    final hMax = heads.reduce(math.max);
    for (final id in c) {
      final n = net.node(id)!;
      if (n.isJunction && n.elev > hMax) {
        out.add(_w('elev-above-source',
            '${n.id}: kot (${_f(n.elev)} m) en yüksek kaynak yükünün (${_f(hMax)} m) üstünde; pompa yoksa basınç negatif çıkar.',
            '${n.id}: elevation (${_f(n.elev)} m) is above the highest source head (${_f(hMax)} m); without a pump the pressure will be negative.',
            n.id, 'node'));
      }
    }
  }

  // ---- AG-219: kaynak/uç düğüme bağlı borularda giriş/çıkış kaybı yorumu
  for (final l in net.links.where((l) => l.isPipe)) {
    final a = net.node(l.from)!, b = net.node(l.to)!;
    if (l.totalK > 0) continue;
    if (a.isFixedHead && a.kind != NodeKind.pnode) {
      out.add(_i('no-entry-k',
          '${l.id}: tanktan çıkışta giriş kaybı tanımlı değil (keskin giriş K ≈ 0.5).',
          '${l.id}: no entrance loss at the tank outlet (sharp-edged entrance K ≈ 0.5).', l.id, 'link'));
    } else if (b.isFixedHead) {
      out.add(_i('no-exit-k',
          '${l.id}: tanka/uca boşalmada çıkış kaybı tanımlı değil (çıkış K = 1.0).',
          '${l.id}: no exit loss at the discharge into the tank/end (exit K = 1.0).', l.id, 'link'));
    }
  }

  if (net.options.isEps &&
      net.patterns.isEmpty &&
      net.controls.isEmpty &&
      !net.nodes.any((n) => n.isTank)) {
    out.add(_i('eps-static',
        'Süreli simülasyon seçili ama zamanla değişen öğe (desen, tank, kontrol) yok; sonuçlar her adımda aynı olacak.',
        'An extended-period run is selected but nothing varies in time (patterns, tanks, controls); results will repeat each step.'));
  }
  if (net.links.length > 5000) {
    out.add(_i('large', 'Büyük model (${net.links.length} bağlantı): hesap birkaç saniye sürebilir.',
        'Large model (${net.links.length} links): the run may take a few seconds.'));
  }
  return out;
}

void _checkPump(Network net, NetLink l, Set<String> curveIds, Set<String> patternIds,
    List<NetIssue> out) {
  switch (l.pumpModel) {
    case PumpModel.curve:
      final c = net.curveById(l.curve);
      if (l.curve.isEmpty || c == null) {
        out.add(_e('pump-curve', '${l.id}: pompa eğrisi tanımlı değil.', '${l.id}: the pump has no head curve.',
            l.id, 'link'));
      } else {
        final msg = pumpCurveProblem(c.pts);
        if (msg != null) {
          out.add(_e('pump-curve-bad', '${l.id}: ${msg.$1}', '${l.id}: ${msg.$2}', l.id, 'link'));
        }
      }
    case PumpModel.power:
      if (!(l.power > 0)) {
        out.add(_e('pump-power', '${l.id}: sabit güç sıfırdan büyük olmalı.',
            '${l.id}: constant power must be greater than zero.', l.id, 'link'));
      }
    case PumpModel.flow:
      if (!(l.qFix > 0)) {
        out.add(_e('pump-flow', '${l.id}: sabit debi sıfırdan büyük olmalı.',
            '${l.id}: fixed flow must be greater than zero.', l.id, 'link'));
      }
      if (!(net.node(l.from)?.isJunction ?? false) || !(net.node(l.to)?.isJunction ?? false)) {
        out.add(_e('pump-flow-ends',
            '${l.id}: sabit debili pompanın iki ucu da birleşim düğümü olmalı; tanka/rezervuara bağlıysa araya kısa bir boru ekleyin.',
            '${l.id}: both ends of a fixed-flow pump must be junctions; if it touches a tank/reservoir, insert a short pipe.',
            l.id, 'link'));
      }
      // AG-144: sabit debili pompanın iki tarafı da (pompa dışından) bir basınç referansına ulaşmalı
      for (final side in [l.from, l.to]) {
        if (!_reachesSource(net, side, l.id)) {
          out.add(_e('overcontrolled',
              '${l.id}: sabit debili pompanın ${side == l.from ? 'emme' : 'basma'} tarafı bir tank/rezervuara bağlı değil (aşırı kontrollü sistem).',
              '${l.id}: the ${side == l.from ? 'suction' : 'discharge'} side of the fixed-flow pump does not reach a tank/reservoir (over-controlled system).',
              l.id, 'link'));
        }
      }
    case PumpModel.head:
      if (!(l.hFix > 0)) {
        out.add(_e('pump-head', '${l.id}: sabit basma yüksekliği sıfırdan büyük olmalı.',
            '${l.id}: fixed head rise must be greater than zero.', l.id, 'link'));
      }
  }
  if (l.speedPattern.isNotEmpty && !patternIds.contains(l.speedPattern)) {
    out.add(_e('no-pattern', '${l.id}: devir deseni "${l.speedPattern}" tanımlı değil.',
        '${l.id}: speed pattern "${l.speedPattern}" is not defined.', l.id, 'link'));
  }
  for (final cid in [l.effCurve, l.npshrCurve]) {
    if (cid.isNotEmpty && !curveIds.contains(cid)) {
      out.add(_e('no-curve', '${l.id}: eğri "$cid" tanımlı değil.', '${l.id}: curve "$cid" is not defined.',
          l.id, 'link'));
    }
  }
  if (l.speed < 0) {
    out.add(_e('pump-speed', '${l.id}: devir oranı negatif olamaz.', '${l.id}: relative speed cannot be negative.',
        l.id, 'link'));
  }
}

/// Pompa eğrisi sorunları (EPANET kuralları): nokta yok; 1 nokta → Q>0, H>0;
/// 3 nokta ilki Q=0 → basma azalan; çok noktalı → x artan, basma azalan. Sorun yoksa null.
(String, String)? pumpCurveProblem(List<List<double>> pts) {
  if (pts.isEmpty) return ('eğride nokta yok.', 'the curve has no points.');
  if (pts.length == 1) {
    if (!(pts[0][0] > 0 && pts[0][1] > 0)) {
      return ('tek noktalı eğride debi ve basma sıfırdan büyük olmalı.',
          'a single-point curve needs positive flow and head.');
    }
    return null;
  }
  for (var i = 1; i < pts.length; i++) {
    if (!(pts[i][0] > pts[i - 1][0])) {
      return ('eğri debileri artan sırada olmalı.', 'curve flows must be increasing.');
    }
    if (!(pts[i][1] < pts[i - 1][1])) {
      return ('basma yüksekliği debi arttıkça azalmalı.', 'head must decrease as flow increases.');
    }
  }
  if (pts.last[1] < 0) {
    return ('eğride negatif basma yüksekliği var.', 'the curve contains a negative head.');
  }
  return null;
}

/// [start] düğümünden, [skipLink] bağlantısını kullanmadan sabit yüklü bir düğüme
/// ulaşılabiliyor mu (kapalı bağlantılar topolojide sayılır)?
bool _reachesSource(Network net, String start, String skipLink) {
  final seen = <String>{};
  final stack = [start];
  while (stack.isNotEmpty) {
    final c = stack.removeLast();
    if (!seen.add(c)) continue;
    final n = net.node(c);
    if (n != null && n.isFixedHead) return true;
    for (final l in net.links) {
      if (l.id == skipLink) continue;
      if (l.isPump && l.pumpModel == PumpModel.flow) continue;
      if (l.from == c) stack.add(l.to);
      if (l.to == c) stack.add(l.from);
    }
  }
  return false;
}

void _checkValve(Network net, NetLink l, Set<String> curveIds, List<NetIssue> out) {
  if (!(l.diam > 0)) {
    out.add(_e('valve-diam', '${l.id}: vana çapı sıfırdan büyük olmalı.',
        '${l.id}: valve diameter must be greater than zero.', l.id, 'link'));
  }
  final a = net.node(l.from)!, b = net.node(l.to)!;
  const strict = {ValveType.prv, ValveType.psv, ValveType.fcv};
  if (strict.contains(l.vtype) && (a.isFixedHead || b.isFixedHead)) {
    out.add(_e('valve-fixed',
        '${l.id}: ${l.vtype} doğrudan tank/rezervuara bağlanamaz; araya kısa bir boru ekleyin.',
        '${l.id}: a ${l.vtype} cannot connect directly to a tank/reservoir; insert a short pipe.',
        l.id, 'link'));
  }
  if (l.vtype == ValveType.gpv && (l.curve.isEmpty || !curveIds.contains(l.curve))) {
    out.add(_e('valve-curve', '${l.id}: eğri kayıplı bileşen (GPV) için debi–kayıp eğrisi gerekli.',
        '${l.id}: a curve-loss component (GPV) needs a flow–head-loss curve.', l.id, 'link'));
  }
  if (l.vtype == ValveType.pcv) {
    if (l.setting < 0 || l.setting > 100) {
      out.add(_w('valve-pcv', '${l.id}: konum ayarı %0–100 arasında olmalı.',
          '${l.id}: position setting must be between 0 and 100 %.', l.id, 'link'));
    }
    if (l.curve.isNotEmpty && !curveIds.contains(l.curve)) {
      out.add(_e('no-curve', '${l.id}: karakteristik eğri "${l.curve}" tanımlı değil.',
          '${l.id}: characteristic curve "${l.curve}" is not defined.', l.id, 'link'));
    }
  }
  if (l.vtype == ValveType.fcv && !(l.setting > 0) && l.status == 'active') {
    out.add(_w('valve-fcv', '${l.id}: debi ayarı sıfır; vana akışı keser.',
        '${l.id}: flow setting is zero; the valve will stop the flow.', l.id, 'link'));
  }
  if (ValveType.isPressure(l.vtype) && l.setting < 0) {
    out.add(_w('valve-neg', '${l.id}: negatif basınç ayarı.', '${l.id}: negative pressure setting.',
        l.id, 'link'));
  }
  // EPANET vana yerleşim kuralları (kod 220)
  for (final o in net.links) {
    if (!o.isValve || o.id == l.id) continue;
    final t1 = o.vtype, t2 = l.vtype;
    String? why;
    if (t1 == ValveType.prv && t2 == ValveType.prv &&
        (o.to == l.to || o.to == l.from || o.from == l.to)) {
      why = 'PRV–PRV';
    } else if (t1 == ValveType.psv && t2 == ValveType.psv &&
        (o.from == l.from || o.from == l.to || o.to == l.from)) {
      why = 'PSV–PSV';
    } else if (t1 == ValveType.psv && t2 == ValveType.prv && o.from == l.to) {
      why = 'PRV→PSV';
    } else if (t1 == ValveType.fcv && t2 == ValveType.psv && o.to == l.from) {
      why = 'FCV→PSV';
    } else if (t1 == ValveType.fcv && t2 == ValveType.prv && o.from == l.to) {
      why = 'PRV→FCV';
    }
    if (why != null && l.id.compareTo(o.id) > 0) {
      out.add(_e('valve-placement',
          '${l.id} ile ${o.id} aynı düğümü paylaşıyor ($why); bu vana düzeni çözülemez — araya boru ekleyin.',
          '${l.id} and ${o.id} share a node ($why); this valve arrangement cannot be solved — insert a pipe between them.',
          l.id, 'link'));
    }
  }
}

/// Hesap sonrası kontroller ([t] zaman indeksi; -1 → tüm zamanlar).
List<NetIssue> postChecks(Network net, NetResults r) {
  final out = <NetIssue>[...r.messages];
  if (!r.ok) return out;
  final lim = net.limits;
  final pv = net.fluid.pv;
  final steps = r.periods == 0 ? 1 : r.periods;
  final flagged = <String>{};
  void once(String key, NetIssue i) {
    if (flagged.add(key)) out.add(i);
  }

  for (var t = 0; t < steps; t++) {
    final at = r.isEps ? ' (${r.timeLabel(t)})' : '';
    final ts = r.times.isEmpty ? -1 : r.times[t];
    // düğüm basınçları
    for (final n in net.nodes.where((n) => n.isJunction)) {
      final p = r.nodeValue(n.id, 'pressure', t);
      if (p.isNaN) continue;
      if (p + r.pAtm < pv) {
        once('vac-${n.id}', NetIssue(Severity.error, 'vapor',
            '${n.id}: mutlak basınç buhar basıncının altında$at — çözüm fiziksel olarak geçersiz (buharlaşma/kavitasyon).',
            '${n.id}: absolute pressure is below the vapour pressure$at — the solution is physically invalid (vaporisation/cavitation).',
            ref: n.id, kind: 'node', t: ts));
      } else if (p < 0) {
        once('neg-${n.id}', _w('neg-pressure', '${n.id}: negatif basınç (${_bar(p)} bar)$at.',
            '${n.id}: negative pressure (${_bar(p)} bar)$at.', n.id, 'node', ts));
      } else if (p < lim.pMin && n.baseDemand > 0) {
        once('low-${n.id}', _w('low-pressure',
            '${n.id}: basınç düşük (${_bar(p)} bar < ${_bar(lim.pMin)} bar)$at.',
            '${n.id}: low pressure (${_bar(p)} bar < ${_bar(lim.pMin)} bar)$at.', n.id, 'node', ts));
      }
      if (p > lim.pMax) {
        once('high-${n.id}', _w('high-pressure',
            '${n.id}: basınç yüksek (${_bar(p)} bar > ${_bar(lim.pMax)} bar)$at.',
            '${n.id}: high pressure (${_bar(p)} bar > ${_bar(lim.pMax)} bar)$at.', n.id, 'node', ts));
      }
      final def = r.nodes[n.id]?.deficit;
      if (def != null && def.isNotEmpty && def[t.clamp(0, def.length - 1)] > 1e-9) {
        once('def-${n.id}', _w('deficit', '${n.id}: talebin bir kısmı karşılanamıyor (basınca bağlı talep)$at.',
            '${n.id}: part of the demand cannot be delivered (pressure-driven demand)$at.', n.id, 'node', ts));
      }
    }
    // borular
    for (final l in net.links.where((l) => l.isPipe)) {
      final v = r.linkValue(l.id, 'velocity', t);
      final q = r.linkValue(l.id, 'flow', t);
      if (v.isNaN) continue;
      if (v > lim.vMax) {
        once('v-${l.id}', _w('high-velocity', '${l.id}: hız yüksek (${_f(v)} m/s > ${_f(lim.vMax)} m/s)$at.',
            '${l.id}: high velocity (${_f(v)} m/s > ${_f(lim.vMax)} m/s)$at.', l.id, 'link', ts));
      }
      if (lim.vMin > 0 && v < lim.vMin && q.abs() > 1e-9) {
        once('vl-${l.id}', _i('low-velocity', '${l.id}: hız düşük (${_f(v)} m/s)$at.',
            '${l.id}: low velocity (${_f(v)} m/s)$at.', l.id, 'link'));
      }
      final uhl = r.linkValue(l.id, 'unitHeadloss', t);
      if (lim.hfMax > 0 && uhl > lim.hfMax) {
        once('hf-${l.id}', _w('high-headloss', '${l.id}: birim kayıp yüksek (${_f(uhl)} m/km)$at.',
            '${l.id}: high unit head loss (${_f(uhl)} m/km)$at.', l.id, 'link', ts));
      }
      if (q < -1e-9 && l.status != PipeStatus.cv) {
        once('rev-${l.id}', _i('reversed',
            '${l.id}: akış çizim yönünün tersine; boruyu ters çevirmek sonuçları değiştirmez, yalnız yönü düzeltir.',
            '${l.id}: flow runs against the drawn direction; reversing the pipe only fixes the direction, not the results.',
            l.id, 'link'));
      }
      if (l.status == PipeStatus.cv && r.links[l.id] != null) {
        final st = r.links[l.id]!.status;
        if (st.isNotEmpty && st[t.clamp(0, st.length - 1)] == 0) {
          once('cv-${l.id}', _i('cv-closed', '${l.id}: çekvalf ters akışı engelledi (boru kapalı)$at.',
              '${l.id}: the check valve prevented reverse flow (pipe closed)$at.', l.id, 'link'));
        }
      }
    }
    // pompalar
    for (final row in r.pumpRows(t)) {
      final id = row['id'] as String;
      final l = net.link(id)!;
      final state = row['state'] as String;
      if (state == 'xhead' || state == 'xflow') {
        once('px-$id', _w('pump-off-curve',
            '$id: pompa eğrisinin dışında çalışıyor (${state == 'xhead' ? 'basma yetmiyor' : 'debi sınırı aşıldı'})$at.',
            '$id: the pump operates outside its curve (${state == 'xhead' ? 'cannot deliver head' : 'flow limit exceeded'})$at.',
            id, 'link', ts));
      }
      final q = row['flow'] as double;
      final c = net.curveById(l.curve);
      if (l.pumpModel == PumpModel.curve && c != null && c.pts.length > 1 && q > c.pts.last[0] * 1.0001) {
        once('pq-$id', _w('pump-beyond', '$id: debi eğrinin son noktasının ötesinde (eğri dışı çalışma)$at.',
            '$id: flow is beyond the last curve point (off-curve operation)$at.', id, 'link', ts));
      }
      final npsha = row['npsha'] as double, npshr = row['npshr'] as double;
      if (!npsha.isNaN && !npshr.isNaN && npsha < npshr * (1 + lim.npshMargin)) {
        once('npsh-$id', _w('npsh',
            '$id: NPSHa (${_f(npsha)} m) < NPSHr (${_f(npshr)} m) + %${(lim.npshMargin * 100).round()} pay — kavitasyon riski$at.',
            '$id: NPSHa (${_f(npsha)} m) < NPSHr (${_f(npshr)} m) + ${(lim.npshMargin * 100).round()} % margin — cavitation risk$at.',
            id, 'link', ts));
      }
      if (l.pumpModel == PumpModel.flow && (row['head'] as double) < 0) {
        once('pneg-$id', _i('pump-negative-head',
            '$id: sabit debi için pompa gerekmiyor (gereken basma negatif: ${_f(row['head'] as double)} m).',
            '$id: no pump is needed for this fixed flow (required head is negative: ${_f(row['head'] as double)} m).',
            id, 'link'));
      }
    }
    // vanalar (AG-088 mod tespiti)
    for (final row in r.valveRows(t)) {
      final id = row['id'] as String;
      final l = net.link(id)!;
      if (l.status != 'active') continue;
      final state = row['state'] as String;
      if (l.vtype == ValveType.prv || l.vtype == ValveType.psv || l.vtype == ValveType.fcv) {
        if (state == 'open') {
          once('vo-$id', _w('valve-open',
              '$id: ${l.vtype} tam açık — ayar değeri sağlanamıyor (${l.vtype == ValveType.fcv ? 'mevcut yük ayar debisine yetmiyor' : 'giriş koşulu ayarın altında'})$at.',
              '$id: ${l.vtype} is fully open — the setting cannot be held (${l.vtype == ValveType.fcv ? 'available head is too low for the set flow' : 'inlet condition is below the setting'})$at.',
              id, 'link', ts));
        } else if (state == 'closed') {
          once('vc-$id', _i('valve-closed', '$id: ${l.vtype} kapalı (ters akış engellendi)$at.',
              '$id: ${l.vtype} is closed (reverse flow prevented)$at.', id, 'link'));
        }
      }
    }
    // tanklar
    for (final n in net.nodes.where((n) => n.isTank)) {
      final lv = r.nodeValue(n.id, 'level', t);
      if (lv.isNaN) continue;
      if (lv <= n.tMin + 1e-6) {
        once('te-${n.id}', _w('tank-empty', '${n.id}: tank en düşük seviyede (boşaldı)$at.',
            '${n.id}: the tank is at its minimum level (empty)$at.', n.id, 'node', ts));
      } else if (lv >= n.tMax - 1e-6 && r.isEps) {
        once('tf-${n.id}', _i('tank-full', '${n.id}: tank en yüksek seviyede (doldu)$at.',
            '${n.id}: the tank is at its maximum level (full)$at.', n.id, 'node'));
      }
    }
  }
  return out;
}

/// Ters akışlı (negatif debili) borular — "yönleri düzelt" eylemi için (AG-145).
List<String> reversedPipes(Network net, NetResults r, [int t = 0]) => [
      for (final l in net.links.where((l) => l.isPipe && l.status != PipeStatus.cv))
        if (r.linkValue(l.id, 'flow', t) < -1e-9) l.id
    ];

/// Model sağlık raporu (öneri #28): model sayıları, kontroller, son çözümün özeti.
/// Destek için panoya kopyalanabilir düz metin.
String healthReport(Network net, {NetResults? results, required bool isTr}) {
  String t(String tr, String en) => isTr ? tr : en;
  final b = StringBuffer();
  final jn = net.nodes.where((n) => n.isJunction).length;
  final rs = net.nodes.where((n) => n.kind == NodeKind.reservoir || n.kind == NodeKind.pnode).length;
  final tk = net.nodes.where((n) => n.isTank).length;
  final pp = net.links.where((l) => l.isPipe).length;
  final pu = net.links.where((l) => l.isPump).length;
  final va = net.links.where((l) => l.isValve).length;
  final totalLen = net.links.where((l) => l.isPipe).fold(0.0, (a, l) => a + l.length);
  final volume = net.links
      .where((l) => l.isPipe)
      .fold(0.0, (a, l) => a + math.pi * l.diam * l.diam / 4 * l.length);
  final demand = net.nodes.fold(0.0, (a, n) => a + n.demandOut);
  b.writeln(t('MODEL SAĞLIK RAPORU', 'MODEL HEALTH REPORT'));
  b.writeln('${t('Başlık', 'Title')}: ${net.title.isEmpty ? '-' : netText(net.title, isTr)}');
  b.writeln('${t('Düğümler', 'Nodes')}: $jn ${t('birleşim', 'junctions')}, $rs ${t('sabit yük', 'fixed-head')}, $tk ${t('tank', 'tanks')}');
  b.writeln('${t('Bağlantılar', 'Links')}: $pp ${t('boru', 'pipes')}, $pu ${t('pompa', 'pumps')}, $va ${t('vana', 'valves')}');
  b.writeln('${t('Toplam boru uzunluğu', 'Total pipe length')}: ${_f(totalLen)} m; ${t('iç hacim', 'internal volume')}: ${_f(volume)} m³');
  b.writeln('${t('Toplam çıkış talebi', 'Total outflow demand')}: ${_f(demand * 1000)} L/s');
  b.writeln('${t('Akışkan', 'Fluid')}: ${fluidLabel(net.fluid, isTr)}, ρ = ${_f(net.fluid.rho)} kg/m³, ν = ${net.fluid.nu.toStringAsExponential(3)} m²/s');
  b.writeln('${t('Yük kaybı yöntemi', 'Head-loss method')}: ${HeadlossFormula.epanet(net.options.headloss)}; '
      '${t('alt ağ sayısı', 'sub-networks')}: ${net.components().length}');
  final pre = preChecks(net);
  b.writeln();
  b.writeln(t('HESAP ÖNCESİ KONTROLLER', 'PRE-RUN CHECKS'));
  if (pre.isEmpty) b.writeln(t('  Sorun bulunmadı.', '  No problems found.'));
  for (final i in pre) {
    b.writeln('  [${_sev(i.severity, isTr)}] ${i.text(isTr)}');
  }
  if (results != null) {
    b.writeln();
    b.writeln(t('SON ÇÖZÜM', 'LAST RUN'));
    b.writeln('  EPANET ${results.version}; ${results.ok ? t('başarılı', 'succeeded') : t('başarısız', 'failed')}; '
        '${t('zaman adımı', 'periods')}: ${results.periods}');
    if (results.ok) {
      final s = results.summary(0);
      b.writeln('  ${t('Toplam talep', 'Total demand')}: ${_f(s.totalDemand * 1000)} L/s; '
          '${t('kaynaklardan', 'from sources')}: ${_f(s.totalSupply * 1000)} L/s');
      if (s.minPAt.isNotEmpty) {
        b.writeln('  ${t('Basınç aralığı', 'Pressure range')}: ${_bar(s.minP)} (${s.minPAt}) … ${_bar(s.maxP)} (${s.maxPAt}) bar');
      }
      if (s.maxVAt.isNotEmpty) {
        b.writeln('  ${t('En yüksek hız', 'Max velocity')}: ${_f(s.maxV)} m/s (${s.maxVAt})');
      }
      final bal = results.balance['ratio'];
      if (bal is num) b.writeln('  ${t('Akış dengesi oranı', 'Flow balance ratio')}: ${bal.toStringAsFixed(4)}');
    }
    final post = postChecks(net, results);
    for (final i in post) {
      b.writeln('  [${_sev(i.severity, isTr)}] ${i.text(isTr)}');
    }
  }
  return b.toString();
}

String _sev(Severity s, bool isTr) => switch (s) {
      Severity.error => isTr ? 'HATA' : 'ERROR',
      Severity.warning => isTr ? 'UYARI' : 'WARNING',
      Severity.info => isTr ? 'BİLGİ' : 'INFO',
    };

String _f(double v) {
  if (v.isNaN) return '-';
  final a = v.abs();
  if (a >= 100) return v.toStringAsFixed(1);
  if (a >= 1) return v.toStringAsFixed(2);
  return v.toStringAsFixed(3);
}

String _bar(double pa) => (pa / 1e5).toStringAsFixed(2);

/// [orificeIssue] kodunun TR/EN açıklaması (null → null).
(String, String)? orificeIssueText(String? code) => switch (code) {
      null => null,
      'bore' => (
          'orifis çapı boru iç çapından küçük ve sıfırdan büyük olmalı.',
          'orifice diameter must be positive and smaller than the pipe bore.'
        ),
      'down' => (
          'orifis çapı mansap borusunun çapından büyük olamaz.',
          'the orifice diameter cannot exceed the downstream pipe bore.'
        ),
      'dim' => (
          'orifis kenar ölçüsü (yarıçap / kalınlık) sıfırdan büyük olmalı; şu an keskin kenarlı hesaplanır.',
          'the orifice edge dimension (radius / thickness) must be positive; it is calculated as sharp-edged now.'
        ),
      'angle' => (
          'pah açısı 0° ile 90° arasında olmalı.',
          'the bevel angle must be between 0° and 90°.'
        ),
      'mouth' => (
          'yuvarlatılmış/pahlı orifis ağzı boru iç çapını aşıyor; ölçüyü küçültün.',
          'the rounded/bevelled orifice mouth is wider than the pipe bore; reduce the edge dimension.'
        ),
      'deep' => (
          'pah derinliği orifis çapından büyük; kayıp t/d₀ = 1 değeriyle hesaplanır.',
          'the bevel depth exceeds the orifice diameter; the loss is calculated at t/d₀ = 1.'
        ),
      _ => (
          'plaka kalınlığı 1,4·d₀ değerini aşıyor; kayıp t/d₀ = 1,4 değeriyle hesaplanır, delik içi sürtünme eklenmez.',
          'the plate is thicker than 1.4·d₀; the loss is calculated at t/d₀ = 1.4 and bore friction is not added.'
        ),
    };

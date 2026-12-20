// Lane pompa (v4) — saf hesap testleri: eğri ayarı, ölçülmüş çap ailesi, kırpma
// verim kaybı, ağ projesinden sistem (gerçek EPANET), yük uyumluluğu.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_run.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/pump/pump_core.dart';
import 'package:walc/modules/pump/pump_data.dart';
import 'package:walc/modules/pump/pump_doc.dart';
import 'package:walc/modules/pump/pump_extras.dart';
import 'package:walc/modules/pump/pump_family.dart';
import 'package:walc/modules/pump/pump_network.dart';

import 'n_util.dart';

PumpDoc _doc() {
  final d = PumpDoc()
    ..sysMode = 'design'
    ..hs = 20
    ..sysQ = 1650 / 60000
    ..sysH = 46;
  d.loadPump(builtinPumpById('cw2450')!);
  return d;
}

/// [c]'nin benzeşimle [d] çapına taşınmış noktaları; [k] basma, [de] verim farkı
/// (gerçek ölçümün benzeşimden sapmasını temsil eder).
List<PumpPoint> _scaled(PumpCurve c, double d, {double k = 1, double de = 0}) {
  final r = d / c.diameterM;
  return [
    for (final p in c.points)
      PumpPoint(p.q * r, p.h * r * r * k, eta: p.eta == null || p.eta == 0 ? p.eta : p.eta! - de, npshr: p.npshr)
  ];
}

void main() {
  group('V4-P-ADJ eğri ayarı', () {
    final pts = builtinPumpById('cw2450')!.curve.points;

    test('V4-P-ADJ-1 kaydırma bütün eğriyi ΔH kadar taşır; eğrilik kapama basıncını korur', () {
      final a = adjustPoints(pts, dH: 2);
      for (var i = 0; i < pts.length; i++) {
        expect(a[i].h, closeTo(pts[i].h + 2, 1e-12));
        expect(a[i].q, pts[i].q);
        expect(a[i].eta, pts[i].eta);
        expect(a[i].npshr, pts[i].npshr);
      }
      final b = adjustPoints(pts, curvature: 0.1);
      expect(b.first.h, pts.first.h);
      expect(b.last.h, closeTo(pts.last.h - 0.1 * pts.first.h, 1e-12));
      // orta noktada (Q/Q_son)² ile orantılı
      final x = pts[4].q / pts.last.q;
      expect(b[4].h, closeTo(pts[4].h - 0.1 * pts.first.h * x * x, 1e-12));
      expect(identical(adjustPoints(pts), pts), isTrue);
      expect(adjustPoints(pts, dH: -1000).every((p) => p.h == 0), isTrue);
    });

    test('V4-P-ADJ-2 hesap zinciri ayarlı eğriyi kullanır, ham noktalar değişmez, sıfırlama geri getirir', () {
      final d = _doc();
      final before = PumpCalc.run(d);
      expect(before.rawCurve, isNull);
      d
        ..adjH = 3
        ..adjK = -0.05;
      final c = PumpCalc.run(d);
      expect(c.curve!.shutoffHead, closeTo(before.curve!.shutoffHead + 3, 1e-9));
      expect(c.rawCurve!.shutoffHead, closeTo(before.curve!.shutoffHead, 1e-12));
      expect(c.duty!.q, greaterThan(before.duty!.q));
      expect(d.pts.first.h, builtinPumpById('cw2450')!.curve.points.first.h);
      // kütüphaneye görünen (ayarlı) eğri gider
      expect(d.asLibraryPump(id: 'x', nameTr: 'a', nameEn: 'a')!.curve.shutoffHead,
          closeTo(c.curve!.shutoffHead, 1e-9));
      d.adjH = d.adjK = 0;
      expect(PumpCalc.run(d).duty!.q, before.duty!.q);
    });
  });

  group('V4-P-FAM ölçülmüş çaplar', () {
    final c0 = builtinPumpById('cw2450')!.curve; // Ø233 mm

    test('V4-P-FAM-1 benzeşime uyan verilerde ara değer = benzeşim', () {
      final small = PumpCurve(_scaled(c0, 0.19), speedRpm: c0.speedRpm, diameterM: 0.19);
      final f = ImpellerFamily([c0, small]);
      expect(f.usable, isTrue);
      for (final d in [0.195, 0.21, 0.23]) {
        expect(f.methodFor(d), DiameterMethod.interpolated);
        final st = f.stateAt(d);
        final af = PumpState.ratios(c0, diameterRatio: d / c0.diameterM);
        expect(st.qEnd, closeTo(af.qEnd, 1e-9));
        expect(st.effectiveDiameter, closeTo(d, 1e-12));
        for (final k in [0.0, 0.3, 0.6, 0.95]) {
          final q = af.qEnd * k;
          expect(st.headAt(q), closeTo(af.headAt(q), 1e-3), reason: 'D=$d k=$k');
          expect(st.etaAt(q)!, closeTo(af.etaAt(q)!, 1e-3));
        }
      }
    });

    test('V4-P-FAM-2 ölçülmüş çapta ölçümün kendisi; ortada iki ölçümün arasında, benzeşimden farklı', () {
      final mid = PumpCurve(_scaled(c0, 0.21, k: 0.96, de: 0.02), speedRpm: c0.speedRpm, diameterM: 0.21);
      final small = PumpCurve(_scaled(c0, 0.19, k: 0.90, de: 0.05), speedRpm: c0.speedRpm, diameterM: 0.19);
      final f = ImpellerFamily([small, c0, mid]);
      expect(f.members.map((m) => m.diameterM), [0.19, 0.21, c0.diameterM]);
      expect(f.methodFor(0.21), DiameterMethod.measured);
      final at = f.stateAt(0.21);
      for (final p in mid.points) {
        expect(at.headAt(p.q), closeTo(p.h, 1e-9));
      }
      // 0,20 m: sapma çarpanı 0,90 ile 0,96'nın ortası (0,93), verim farkı 3,5 puan
      const d = 0.20;
      final b = f.bracket(d);
      expect((b.lo.diameterM, b.hi.diameterM), (0.19, 0.21));
      expect(b.w, closeTo(0.5, 1e-9));
      final af = PumpState.ratios(c0, diameterRatio: d / c0.diameterM);
      final st = f.stateAt(d);
      final q = af.qEnd * 0.6;
      expect(st.headAt(q), closeTo(0.93 * af.headAt(q), 2e-3));
      expect(st.etaAt(q)!, closeTo(af.etaAt(q)! - 0.035, 2e-3));
    });

    test('V4-P-FAM-3 aralık dışında en yakın ölçülmüş çaptan benzeşim ve kırpma cezası', () {
      final small = PumpCurve(_scaled(c0, 0.19, k: 0.9), speedRpm: c0.speedRpm, diameterM: 0.19);
      final f = ImpellerFamily([c0, small]);
      expect(f.methodFor(0.171), DiameterMethod.affinityNearest);
      final st = f.stateAt(0.171, etaTrimPer10: 0.01);
      expect(st.diameterRatio, closeTo(0.9, 1e-12));
      final q = small.qMax * 0.9 * 0.5;
      expect(st.headAt(q), closeTo(0.81 * small.headAt(q / 0.9), 1e-9));
      expect(st.etaAt(q)!, closeTo(small.etaAt(q / 0.9)! - 0.01, 1e-9));
      expect(f.stateAt(0.25).diameterRatio, closeTo(0.25 / c0.diameterM, 1e-12));
    });

    test('V4-P-FAM-4 gereken çap: bulunan çapta eğri noktadan geçer; olanaksız nokta null', () {
      final small = PumpCurve(_scaled(c0, 0.19, k: 0.9), speedRpm: c0.speedRpm, diameterM: 0.19);
      final f = ImpellerFamily([c0, small]);
      const q = 1200 / 60000, h = 40.0;
      final r = diameterForDuty(f, q, h)!;
      expect(r.method, DiameterMethod.interpolated);
      expect(f.stateAt(r.diameterM).headAt(q), closeTo(h, 2e-3));
      // ölçüm benzeşimden düşük: gereken çap benzeşimin verdiğinden büyük
      expect(r.diameterM, greaterThan(ratioForDuty(c0, q, h)!.diameterM!));
      expect(diameterForDuty(f, q, 500), isNull);
      expect(diameterForDuty(f, c0.qMax * 3, 5), isNull);
    });

    test('V4-P-FAM-5 hesap zinciri: yöntem, komşu çaplar, eş-verim ölçülen çaplardan', () {
      final d = _doc()
        ..meas = [MeasuredCurve(dia: 0.19, pts: _scaled(c0, 0.19, k: 0.9, de: 0.04))]
        ..diaRatio = 0.21 / 0.233;
      final c = PumpCalc.run(d);
      expect(c.diaMethod, DiameterMethod.interpolated);
      expect(c.diaBracket, (0.19, 0.233));
      expect(c.isoBasis, 'measured');
      expect(c.isoLines, isNotEmpty);
      // her eş-verim noktası ailede gerçekten o verimi verir
      final f = c.family!;
      for (final l in c.isoLines) {
        for (final (q, h) in l.points) {
          final hit = diameterForDuty(f, q, h);
          if (hit == null || hit.diameterM < f.dMin * 1.001 || hit.diameterM > f.dMax * 0.999) continue;
          expect(f.etaAt(hit.diameterM, q)!, closeTo(l.eta, 3e-3));
        }
      }
      // referans çapta girilen eğri
      d.diaRatio = 1;
      final r = PumpCalc.run(d);
      expect(r.diaMethod, DiameterMethod.reference);
      expect(identical(r.state!.curve, r.curve), isTrue);
      // referans çap bilinmiyorsa aile kurulamaz
      d
        ..dia = 0
        ..diaRatio = 0.9;
      final n = PumpCalc.run(d);
      expect(n.family, isNull);
      expect(n.diaMethod, DiameterMethod.affinity);
    });

    test('V4-P-FAM-6 tek eğride kırpma verim kaybı: %10 kırpmada k puan; devirde yok; 0 eski davranış', () {
      final d = _doc()..diaRatio = 0.9;
      final base = PumpCalc.run(d);
      d.etaTrim = 0.015;
      final c = PumpCalc.run(d);
      final q = base.state!.bepQ!;
      expect(c.state!.etaAt(q)!, closeTo(base.state!.etaAt(q)! - 0.015, 1e-12));
      expect(c.state!.headAt(q), base.state!.headAt(q));
      expect(c.diaMethod, DiameterMethod.affinity);
      d
        ..diaRatio = 1
        ..speedRatio = 0.8;
      expect(PumpCalc.run(d).state!.etaAt(q * 0.8), PumpCalc.run(d..etaTrim = 0).state!.etaAt(q * 0.8));
    });

    test('V4-P-FAM-7 kütüphane kaydı ve dosyası aileyi korur; arama ölçülmüş çapları kullanır', () {
      final d = _doc()..meas = [MeasuredCurve(dia: 0.19, pts: _scaled(c0, 0.19, k: 0.9)), MeasuredCurve()];
      final lp = d.asLibraryPump(id: 'my-a', nameTr: 'A', nameEn: 'A')!;
      expect(lp.family.length, 1);
      final back = decodePumpFile(encodePumpFile(lp));
      expect(back.family.single.diameterM, 0.19);
      expect(samePump(back, lp), isTrue);
      final d2 = PumpDoc()..loadPump(back);
      expect(d2.meas.single.dia, 0.19);
      const q = 1200 / 60000, h = 40.0;
      final hit = searchPumps([back], const PumpSearch(q: q, h: h, allowAsIs: false, allowSpeed: false)).single;
      expect(hit.mode, SearchMode.trim);
      expect(hit.headAtQ, closeTo(h, 2e-3));
      expect(hit.diameterM,
          closeTo(diameterForDuty(ImpellerFamily([back.curve, ...back.family]), q, h)!.diameterM, 1e-9));
      // ailesiz pompada kayıt biçimi değişmedi
      expect(builtinPumpById('cw2450')!.toJson().containsKey('f'), isFalse);
    });
  });

  group('V4-P-NET ağ projesinden sistem', () {
    test('V4-P-NET-1 pompalı aktarma: debi, basma ve basınçlar ağ çözümüyle aynı; eğri noktası ağla tutarlı', () async {
      final net = pumpedTransfer();
      final before = jsonEncode(net.toJson());
      final run = await mustRun(await runNetwork(net.copy()..options.duration = 0, pAtm: 95000));
      final r = await readNetworkPump(net, 'PU1', pAtm: 95000, hash: networkHash(net.toJson()));
      expect(r.error, isNull);
      expect(jsonEncode(net.toJson()), before, reason: 'ağ salt okunur');
      final s = r.snapshot!, l = run.results!.links['PU1']!;
      expect(s.q, l.flow.first);
      expect(s.h, closeTo(-l.headloss.first, 1e-12));
      expect(s.suctionPa, closeTo(run.results!.nodes['J1']!.pressure.first, 50));
      expect(s.dischargePa, closeTo(run.results!.nodes['J2']!.pressure.first, 50));
      expect(s.hasCurve, isTrue);
      for (var i = 1; i < s.pts.length; i++) {
        expect(s.pts[i].$1, greaterThan(s.pts[i - 1].$1));
        expect(s.pts[i].$2, greaterThanOrEqualTo(s.pts[i - 1].$2));
        expect(s.pts[i].$3, lessThanOrEqualTo(s.pts[i - 1].$3 + 1)); // debi artınca emme basıncı düşer
      }
      // ağın kendi pompa eğrisiyle çalışma noktası ağ çözümünü verir
      final d = PumpDoc()
        ..sysMode = 'network'
        ..net = s
        ..rho = net.fluid.rho
        ..fit = FitMethod.auto
        ..pts = [for (final p in net.curveById('C1')!.pts) PumpPoint(p[0], p[1])];
      final c = PumpCalc.run(d);
      expect(c.system, isNotNull);
      expect(c.system!.headAt(s.q), closeTo(s.h, 1e-9));
      // EPANET üç noktalı eğriyi H = A − B·Q^C ile kurar; biz parabolle: küçük fark
      expect(c.duty!.q, closeTo(s.q, 0.02 * s.q));
      // emme basıncı ağdan, gösterge değeri ağın atmosferine göre
      expect(c.ports!.suctionGaugePa, closeTo(s.suctionAt(c.duty!.q), 1e-6));
      expect(c.localAtmPa, 95000);
      expect(c.ports!.dischargeAbsPa - c.ports!.suctionAbsPa, closeTo(d.rho * g0 * (c.duty!.h - s.riseM), 1e-6));
      expect(c.npsh!.npsha, closeTo((c.ports!.suctionAbsPa - c.vapourPa) / (d.rho * g0), 1e-9));
      // ağdan almayı kapatınca pompa projesinin emme girdileri
      d.netSuction = false;
      expect(PumpCalc.run(d).npsh!.staticHead, d.zS);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('V4-P-NET-2 pompa yok / ağ hatalı / kapalı pompa hataları', () async {
      final net = pumpedTransfer();
      expect((await readNetworkPump(net, 'P1')).error, NetPumpError.pumpMissing);
      final off = net.copy();
      off.link('PU1')!.status = PipeStatus.closed;
      expect((await readNetworkPump(off, 'PU1')).error, anyOf(NetPumpError.noFlow, NetPumpError.failed));
      final bad = net.copy();
      bad.link('PU1')!.curve = '';
      final r = await readNetworkPump(bad, 'PU1');
      expect(r.error, NetPumpError.blocked);
      expect(r.detail, isNotNull);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('V4-P-NET-3 debiyi talep belirliyorsa eğri çıkarılmaz; statik yük + ağ noktası kullanılır', () {
      const s = NetPumpSnapshot(
          linkId: 'PU1', q: 0.01, h: 30, suctionPa: 20000, dischargePa: 313000, atmPa: 101325, hash: 1);
      expect(s.hasCurve, isFalse);
      final c = PumpCalc.run(PumpDoc()
        ..sysMode = 'network'
        ..hs = 12
        ..net = s);
      expect(c.system!.headAt(0), 12);
      expect(c.system!.headAt(0.01), closeTo(30, 1e-12));
      expect(s.suctionAt(0.02), 20000);
    });

    test('V4-P-NET-5 örnek ağlar: kapalı devre ve paralel pompada eğri çıkar; talep belirleyen hidroforda çıkmaz', () async {
      final ch = (await readNetworkPump(chilledLoop(), 'PU1')).snapshot!;
      expect(ch.hasCurve, isTrue);
      // kapalı devre: statik yük yok, H ≈ k·Qⁿ (n 1,8–2)
      final a = ch.pts.first, b = ch.pts.last;
      expect(math.log(b.$2 / a.$2) / math.log(b.$1 / a.$1), inInclusiveRange(1.8, 2.0));
      for (final id in ['PU1', 'PU2']) {
        expect((await readNetworkPump(parallelPumps(), id)).snapshot!.hasCurve, isTrue);
      }
      final bo = (await readNetworkPump(boosterStation(), 'PU1')).snapshot!;
      expect(bo.q, closeTo(0.013, 1e-6));
      expect(bo.hasCurve, isFalse);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('V4-P-NET-6 süreli simülasyon: başlangıç anı okunur ve işaretlenir', () async {
      final net = pumpedTransfer()..options.duration = 6 * 3600;
      final s = (await readNetworkPump(net, 'PU1')).snapshot!;
      expect(s.eps, isTrue);
      expect(s.q, (await readNetworkPump(pumpedTransfer(), 'PU1')).snapshot!.q);
      expect(net.options.duration, 6 * 3600);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('V4-P-NET-4 özet: görünüm değişince aynı, model değişince farklı; JSON gidiş-dönüş', () {
      final net = pumpedTransfer();
      final h = networkHash(net.toJson());
      net.view.scale *= 2;
      expect(networkHash(net.toJson()), h);
      expect(networkHash(jsonDecode(jsonEncode(net.toJson()))), h);
      // eşitleme sunucusu 1.0 yerine 1 yazabilir, anahtar sırası değişebilir
      expect(networkHash({'b': 1, 'a': [2.5, 3]}), networkHash({'a': [2.5, 3.0], 'b': 1.0}));
      net.links.first.length += 1;
      expect(networkHash(net.toJson()), isNot(h));
      const s = NetPumpSnapshot(
          linkId: 'PU1', linkName: 'Ana', q: 0.01, h: 30, suctionPa: 1, dischargePa: 2, atmPa: 3, hash: 4,
          riseM: 0.5, eps: true, pts: [(0.005, 20, 9), (0.01, 30, 8), (0.015, 45, 7)]);
      expect(jsonEncode(NetPumpSnapshot.fromJson(jsonDecode(jsonEncode(s.toJson())))!.toJson()),
          jsonEncode(s.toJson()));
      expect(s.suctionAt(0.0125), closeTo(7.5, 1e-12));
      expect(NetPumpSnapshot.fromJson({'q': 'x'}), isNull);
    });
  });

  group('V4-P-DOC yük', () {
    test('V4-P-DOC-1 eski yük (v4 alanları yok) aynı sonucu verir ve yeni alanlar yazılmaz', () {
      final d = _doc();
      final j = d.toJson();
      expect(j.containsKey('img'), isFalse);
      for (final k in ['ah', 'ak', 'meas']) {
        expect((j['pump'] as Map).containsKey(k), isFalse);
      }
      expect((j['op'] as Map).containsKey('et'), isFalse);
      expect((j['sys'] as Map).containsKey('net'), isFalse);
      final r = PumpDoc.fromJson(jsonDecode(jsonEncode(j)));
      expect(r.hasAdjust, isFalse);
      expect(r.meas, isEmpty);
      expect(r.netSuction, isTrue);
      expect(PumpCalc.run(r).duty!.q, PumpCalc.run(d).duty!.q);
    });

    test('V4-P-DOC-2 yeni alanlar gidiş-dönüş; bozuk değerler atlanır', () {
      final d = _doc()
        ..adjH = 1.5
        ..adjK = -0.02
        ..etaTrim = 0.01
        ..netProjId = 'n1'
        ..netProjName = 'Ağ'
        ..netSuction = false
        ..picture = const PumpPicture('AAAA', 10, 5, edges: (0, 1, 60, 0))
        ..meas = [MeasuredCurve(dia: 0.2, pts: const [PumpPoint(0, 10), PumpPoint(0.01, 5)]), MeasuredCurve()];
      final j = jsonDecode(jsonEncode(d.toJson())) as Map;
      expect(jsonEncode(PumpDoc.fromJson(j).toJson()), jsonEncode(d.toJson()));
      expect(PumpDoc.fromJson(j).meas.length, 2, reason: 'yarım girilmiş çap kaybolmaz');
      (j['pump'] as Map)['meas'] = ['x', {'d': 'y', 'pts': 3}];
      (j['sys'] as Map)['net'] = 5;
      j['img'] = {'b': 'A' * (maxPumpPictureBytes * 2), 'w': 1, 'h': 1};
      final r = PumpDoc.fromJson(j);
      expect(r.meas.single.valid, isFalse);
      expect(r.net, isNull);
      expect(r.picture, isNull, reason: 'sınırı aşan görsel alınmaz');
    });

    test('V4-P-DOC-3 kütüphaneden yükleme ayarı ve görseli siler; elle girilmiş eğride öteki çaplar korunur', () {
      final m = [MeasuredCurve(dia: 0.2, pts: const [PumpPoint(0, 10), PumpPoint(0.01, 5)])];
      final d = _doc()
        ..adjH = 1
        ..meas = [...m]
        ..picture = const PumpPicture('AAAA', 1, 1);
      d.loadPump(builtinPumpById('es4')!);
      expect((d.hasAdjust, d.meas.length, d.picture), (false, 0, null));
      d
        ..libId = null
        ..adjK = 0.1
        ..meas = [...m];
      d.loadDigitised(const [PumpPoint(0, 12), PumpPoint(0.01, 6)]);
      expect((d.hasAdjust, d.meas.length), (false, 1));
    });
  });
}

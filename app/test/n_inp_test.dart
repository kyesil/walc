// INP yazıcı/okuyucu: bölümler, birimler, gidiş-dönüş, örnek EPANET ağları (motor yok).
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/network/inp_reader.dart';
import 'package:walc/modules/network/inp_writer.dart';
import 'package:walc/modules/network/net_issue.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_samples.dart';

/// Vendored EPANET örnek ağları (lane E deposu).
String exampleNet(String name) {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    final f = File('${dir.path}/engine/third_party/epanet/example-networks/$name');
    if (f.existsSync()) return f.readAsStringSync();
    final g = File('${dir.path}/walc/engine/third_party/epanet/example-networks/$name');
    if (g.existsSync()) return g.readAsStringSync();
    dir = dir.parent;
  }
  throw StateError('$name not found');
}

void main() {
  test('N-INP-01 writer emits every section in LPS + METERS', () {
    final t = writeInp(pumpedTransfer()).text;
    for (final s in [
      'TITLE', 'JUNCTIONS', 'RESERVOIRS', 'TANKS', 'PIPES', 'PUMPS', 'VALVES', 'DEMANDS',
      'STATUS', 'PATTERNS', 'CURVES', 'CONTROLS', 'RULES', 'ENERGY', 'EMITTERS', 'TIMES',
      'REPORT', 'OPTIONS', 'COORDINATES', 'VERTICES', 'LABELS', 'END',
    ]) {
      expect(t, contains('[$s]'), reason: s);
    }
    expect(t, contains('Units\tLPS'));
    expect(t, contains('Pressure\tMETERS'));
    expect(t, contains('Headloss\tD-W'));
    expect(t, contains('PU1\tJ1\tJ2\tHEAD C1'));
    expect(t, contains('PUMP PU1 EFFIC E1'));
    expect(t, isNot(contains('NP1'))); // NPSHr eğrisi EPANET'e yazılmaz
  });

  test('N-INP-02 unit conversions: PRV Pa→m, FCV m³/s→L/s, D-W ε m→mm, emitter K', () {
    final n = prvZone();
    final rg = n.fluid.rho * gStd;
    final t = writeInp(n).text;
    final line = t.split('\n').firstWhere((l) => l.startsWith('V1\t'));
    expect(double.parse(line.split('\t')[5]), closeTo(3.5e5 / rg, 1e-6));
    expect(t.split('\n').firstWhere((l) => l.startsWith('P1\t')).split('\t')[5], '0.1');
    final s = sprinklerBranch();
    final e = writeInp(s).text.split('\n').firstWhere((l) => l.startsWith('S1\t') && !l.contains(';'));
    // C [L/s/√m] = K_SI·√(ρg)·1000
    final c = sprinklerKToSi(80) * math.sqrt(s.fluid.rho * gStd) * 1000;
    expect(double.parse(e.split('\t')[1]), closeTo(c, c * 1e-8));
    // elle: K80 → 80/60000/√1e5 = 4.216e-6 m³/s/√Pa; √(998.2·9.80665) = 98.94 → 0.4172 L/s/√m
    expect(c, closeTo(0.4172, 0.0005));
  });

  test('N-INP-03 fixed-flow pump emulation: closed pipe + ±Q demands', () {
    final o = writeInp(requiredPumpHead());
    expect(o.fixedFlowPumps, {'PU1'});
    expect(o.emulatedDemand['J1'], closeTo(0.02, 1e-12));
    expect(o.emulatedDemand['J2'], closeTo(-0.02, 1e-12));
    expect(o.text, contains('PU1\tJ1\tJ2\t1\t1000\t0.1\t0\tClosed'));
    expect(o.text, contains('J1\t20\t\t;fixed-flow pump'));
    expect(o.text, contains('J2\t-20\t\t;fixed-flow pump'));
  });

  test('N-INP-04 default pattern "1" is neutralised', () {
    final n = threeReservoirs()..patterns.add(NetPattern(id: '1', mult: [2]));
    expect(writeInp(n).text, contains('Pattern\t__NONE__'));
    expect(writeInp(threeReservoirs()).text, isNot(contains('__NONE__')));
  });

  test('N-INP-05 round trip write → read keeps the model (all samples)', () {
    for (final s in netSamples) {
      final a = s.build();
      final imp = readInp(writeInp(a).text);
      expect(imp.hasErrors, isFalse, reason: s.id);
      final b = imp.net;
      expect(b.fluid.rho, closeTo(a.fluid.rho, 1e-6), reason: s.id);
      expect(b.fluid.nu, closeTo(a.fluid.nu, 1e-12), reason: s.id);
      expect(b.options.headloss, a.options.headloss, reason: s.id);
      expect(b.options.duration, a.options.duration, reason: s.id);
      for (final n in a.nodes) {
        final m = b.node(n.id)!;
        expect(m.x, closeTo(n.x, 1e-6), reason: '${s.id}/${n.id}');
        expect(m.y, closeTo(n.y, 1e-6));
        if (n.isFixedHead && !n.isTank) {
          // rezervuar/uç basınç: yük korunur (seviye/basınç ayrımı INP'de yoktur)
          expect(m.elev, closeTo(n.fixedHead(a.fluid.rho), 1e-6), reason: '${s.id}/${n.id}');
        } else {
          expect(m.kind, n.kind);
          expect(m.elev, closeTo(n.elev, 1e-9));
        }
        if (n.isJunction) {
          final emu = writeInp(a).emulatedDemand[n.id] ?? 0;
          expect(m.baseDemand, closeTo(n.baseDemand + emu, 1e-9), reason: '${s.id}/${n.id}');
          expect(m.emitK, closeTo(n.emitK, n.emitK * 1e-6 + 1e-15));
        }
        if (n.isTank) {
          expect([m.tInit, m.tMin, m.tMax, m.tDiam], [n.tInit, n.tMin, n.tMax, n.tDiam]);
        }
      }
      for (final l in a.links) {
        final m = b.link(l.id)!;
        expect(m.from, l.from);
        expect(m.to, l.to);
        if (l.isPipe) {
          expect(m.length, closeTo(l.length, 1e-9));
          expect(m.diam, closeTo(l.diam, 1e-12));
          expect(m.minorK, closeTo(l.totalK, 1e-6));
          expect(m.status, l.status);
          if (a.options.headloss == HeadlossFormula.dw) expect(m.rough, closeTo(l.rough, 1e-12));
          if (a.options.headloss == HeadlossFormula.hw) expect(m.hwC, closeTo(l.hwCEff, 1e-9));
        } else if (l.isValve) {
          expect(m.vtype, l.vtype);
          expect(m.setting, closeTo(l.setting, l.setting.abs() * 1e-8 + 1e-12));
        } else if (l.pumpModel == PumpModel.curve) {
          expect(m.isPump, isTrue);
          expect(m.curve, l.curve);
          final ca = a.curveById(l.curve)!, cb = b.curveById(m.curve)!;
          for (var i = 0; i < ca.pts.length; i++) {
            expect(cb.pts[i][0], closeTo(ca.pts[i][0], 1e-12));
            expect(cb.pts[i][1], closeTo(ca.pts[i][1], 1e-9));
          }
        }
      }
      for (final p in a.patterns) {
        expect(b.patternById(p.id)!.mult, p.mult);
      }
    }
  });

  test('N-INP-06 Net1 (US units) is converted to SI', () {
    final imp = readInp(exampleNet('Net1.inp'));
    final n = imp.net;
    expect(imp.flowUnits, 'GPM');
    expect(n.nodes.where((x) => x.isJunction).length, 9);
    expect(n.nodes.where((x) => x.isTank).length, 1);
    expect(n.links.where((l) => l.isPipe).length, 12);
    expect(n.links.where((l) => l.isPump).length, 1);
    expect(n.node('10')!.elev, closeTo(710 * 0.3048, 1e-9));
    final p10 = n.link('10')!;
    expect(p10.length, closeTo(10530 * 0.3048, 1e-6));
    expect(p10.diam, closeTo(18 * 0.0254, 1e-9));
    expect(p10.hwC, 100);
    expect(n.options.headloss, HeadlossFormula.hw);
    // talep 150 gpm, desen "1" (varsayılan desen)
    final d = n.node('11')!.demands.single;
    expect(d.q, closeTo(150 * 6.30901964e-5, 1e-12));
    expect(d.pattern, '1');
    // pompa eğrisi 1500 gpm / 250 ft
    final c = n.curveById('1')!;
    expect(c.type, CurveType.pump);
    expect(c.pts.single[0], closeTo(1500 * 6.30901964e-5, 1e-12));
    expect(c.pts.single[1], closeTo(250 * 0.3048, 1e-9));
    // kontrol: tank seviyesi 110 ft
    final ctl = n.controls.first;
    expect(ctl.cond, 'below');
    expect(ctl.value, closeTo(110 * 0.3048, 1e-9));
    expect(n.options.duration, 24 * 3600);
    expect(n.options.patternStep, 2 * 3600);
    expect(n.fluid.nu, closeTo(epanetWaterNu, 1e-15));
    // su kalitesi atlandı uyarısı
    expect(imp.issues.any((i) => i.code == 'imp-quality'), isTrue);
  });

  test('N-INP-07 Net2 and Net3 import without errors', () {
    final n2 = readInp(exampleNet('Net2.inp'));
    expect(n2.hasErrors, isFalse);
    expect(n2.net.nodes.length, greaterThan(30));
    expect(n2.net.options.duration, 55 * 3600);
    expect(n2.net.options.startClock, 8 * 3600);
    final n3 = readInp(exampleNet('Net3.inp'));
    expect(n3.hasErrors, isFalse);
    expect(n3.net.links.where((l) => l.isPump).length, 2);
    expect(n3.net.link('10')!.status, PipeStatus.closed);
    final t = n3.net.controls.where((c) => c.link == '10').toList();
    expect(t.map((c) => c.value), [3600, 15 * 3600]);
  });

  test('N-INP-08 tolerant reader: unknown sections, junk, no coordinates', () {
    const text = '''
[TITLE]
Hoşgörü testi
[JUNCTIONS]
J1 10 5
J2 abc
[RESERVOIRS]
R1 50
[PIPES]
P1 R1 J1 100 150 0.1
P2 J1 J9 100 150 0.1
[FOOBAR]
whatever here
[OPTIONS]
Units LPS
Headloss D-W
[END]
''';
    final imp = readInp(text);
    expect(imp.net.title, 'Hoşgörü testi');
    expect(imp.net.node('J1')!.demands.single.q, closeTo(0.005, 1e-12));
    expect(imp.net.link('P2'), isNull);
    expect(imp.issues.map((i) => i.code), containsAll(['imp-unknown', 'imp-node', 'imp-layout']));
    expect(imp.issues.every((i) => i.severity != Severity.error), isTrue);
    expect(imp.net.node('R1')!.x != imp.net.node('J1')!.x, isTrue);
  });

  test('N-INP-09 time parsing', () {
    expect(parseInpTime(['1:30']), 5400);
    expect(parseInpTime(['2.5']), 9000);
    expect(parseInpTime(['90', 'MIN']), 5400);
    expect(parseInpTime(['12', 'AM']), 0);
    expect(parseInpTime(['3', 'PM']), 15 * 3600);
    expect(parseInpTime(['1', 'DAYS']), 86400);
    expect(fmtTime(3725), '1:02:05');
    expect(fmtNum(0.1), '0.1');
    expect(fmtNum(3), '3');
    expect(fmtNum(1.234567890123), '1.23456789');
  });
}

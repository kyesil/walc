// Lane E — EPANET 2.3 engine: Dart binding tests.
//
// Group 1 runs REAL EPANET simulations through `Epanet.instance()` (on a desktop test
// machine this is the Node runner executing the shipped WebAssembly). Case ids refer to
// walc/scripts/epanet-test.mjs (C1, C5, C7, C11) and to EPANET's reference run of Net1.
// Group 2 tests the pure JSON → EpanetResult mapping.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/engine/epanet.dart';

const _g = 32.2 * 0.3048; // EPANET's gravity in m/s²
const _nu = 1.1e-5 * 0.3048 * 0.3048; // EPANET's water viscosity in m²/s

/// Darcy–Weisbach head loss with the Swamee–Jain friction factor (EPANET's D-W form), SI.
double _hfDW(double q, double l, double d, double eps) {
  final a = math.pi * d * d / 4;
  final v = q / a;
  final re = v * d / _nu;
  final x = eps / d / 3.7 + 5.74 / math.pow(re, 0.9);
  final f = 0.25 / math.pow(math.log(x) / math.ln10, 2);
  return f * l / d * v * v / (2 * _g);
}

String _inp(String body, {String duration = '0', String headloss = 'D-W'}) => '''
[TITLE]
walc test
[OPTIONS]
 UNITS LPS
 HEADLOSS $headloss
[TIMES]
 DURATION $duration
 HYDRAULIC TIMESTEP 1:00
 REPORT TIMESTEP 1:00
$body
[END]
''';

File _repoFile(String rel) {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 8; i++) {
    final f = File('${dir.path}/$rel');
    if (f.existsSync()) return f;
    dir = dir.parent;
  }
  throw StateError('$rel not found');
}

void main() {
  group('E engine (real EPANET runs via Epanet.instance)', () {
    late Epanet engine;

    setUpAll(() async {
      Epanet.debugOverride = null;
      engine = await Epanet.instance();
    });

    test('version reports EPANET 2.3', () async {
      final v = await engine.version();
      expect(v, inInclusiveRange(20300, 20399));
      expect(Epanet.isAvailable, isTrue);
    });

    test('C1 single pipe D-W: head loss = Swamee–Jain hand calc', () async {
      final r = await engine.run(_inp('''
[RESERVOIRS]
 R1 100
[JUNCTIONS]
 J1 0 30
[PIPES]
 P1 R1 J1 1000 200 0.1 0 OPEN
'''));
      expect(r.ok, isTrue, reason: '${r.errors}');
      expect(r.flowUnits, 'LPS');
      expect(r.headlossFormula, 'D-W');
      expect(r.units.flow, 'L/s');
      expect(r.periods, 1);
      final hf = _hfDW(0.030, 1000, 0.2, 0.1e-3);
      final p1 = r.links['P1']!;
      expect(p1.type, EpanetLinkType.pipe);
      expect(p1.flow.single, closeTo(30, 1e-6));
      expect(p1.headloss.single, closeTo(hf, 1e-3));
      expect(r.nodes['J1']!.pressure.single, closeTo(100 - hf, 1e-3));
      expect(p1.velocity.single, closeTo(0.030 / (math.pi * 0.01), 1e-4));
    });

    test('C5 PRV holds its 30 m setting and reports status active', () async {
      final r = await engine.run(_inp('''
[RESERVOIRS]
 R1 100
[JUNCTIONS]
 J1 0 0
 J2 0 0
 J3 0 20
[PIPES]
 P1 R1 J1 200 200 0.1 0 OPEN
 P2 J2 J3 200 150 0.1 0 OPEN
[VALVES]
 V1 J1 J2 200 PRV 30 0
'''));
      expect(r.ok, isTrue);
      final v1 = r.links['V1']!;
      expect(v1.type, EpanetLinkType.prv);
      expect(v1.isValve, isTrue);
      expect(v1.status.single, 2);
      expect(r.nodes['J2']!.pressure.single, closeTo(30, 0.01));
      expect(r.nodes['J3']!.pressure.single, closeTo(30 - _hfDW(0.020, 200, 0.15, 0.1e-3), 0.01));
    });

    test('C7 tank filling EPS: volume balance per step and level series', () async {
      final r = await engine.run(_inp('''
[RESERVOIRS]
 R1 30
[TANKS]
 T1 0 2 0 25 8 0
[PIPES]
 P1 R1 T1 500 150 0.1 0 OPEN
''', duration: '6:00'));
      expect(r.ok, isTrue);
      expect(r.times, [0, 3600, 7200, 10800, 14400, 18000, 21600]);
      final t1 = r.nodes['T1']!;
      final p1 = r.links['P1']!;
      expect(t1.type, EpanetNodeType.tank);
      expect(t1.tankLevel.first, closeTo(2, 1e-6));
      for (var k = 0; k + 1 < r.periods; k++) {
        final dv = t1.tankVolume[k + 1] - t1.tankVolume[k];
        expect(dv, closeTo(p1.flow[k] * 1e-3 * 3600, 1e-3 * dv.abs()), reason: 'step $k');
        expect(t1.tankVolume[k], closeTo(t1.tankLevel[k] * math.pi * 16, 1e-3));
      }
      expect(t1.tankLevel.last, greaterThan(t1.tankLevel.first));
    });

    test('C11 unconnected node: ok == false with EPANET error 233/234', () async {
      final r = await engine.run(_inp('''
[RESERVOIRS]
 R1 50
[JUNCTIONS]
 J1 0 10
 J2 0 5
[PIPES]
 P1 R1 J1 100 150 0.1 0 OPEN
'''));
      expect(r.ok, isFalse);
      expect(r.errorCode, 233);
      expect(r.errors.any((e) => e.code == 234 && e.msg.contains('J2')), isTrue, reason: '${r.errors}');
      // The INP parsed (233 is raised when the solver opens), so IDs are listed with no periods.
      expect(r.periods, 0);
      expect(r.nodes['J2']!.head, isEmpty);
    });

    test('C13 negative pressure: ok == true with warning 6', () async {
      final r = await engine.run(_inp('''
[RESERVOIRS]
 R1 10
[JUNCTIONS]
 J1 5 5
[PIPES]
 P1 R1 J1 1000 50 0.1 0 OPEN
'''));
      expect(r.ok, isTrue);
      expect(r.hasWarning(6), isTrue);
      expect(r.nodes['J1']!.pressure.single, lessThan(0));
    });

    test('Net1 reference: pressure node 11 and flow pipe 11 = EPANET reference output', () async {
      // Literal values from EPANET's tests/outfile/test_output.cpp (reference output file).
      final inp = _repoFile('walc/engine/testdata/reference/net1.inp').readAsStringSync();
      final r = await engine.run(inp, quality: true);
      expect(r.ok, isTrue);
      expect(r.flowUnits, 'GPM');
      expect(r.units.isUS, isTrue);
      expect(r.periods, 25);
      const press11 = [119.25731, 120.45029, 121.19854, 122.00622, 122.37414];
      const flow11 = [1234.2072, 1220.4274, 1164.4, 1154.8175, 1100.0635];
      for (var k = 0; k < press11.length; k++) {
        expect(r.nodes['11']!.pressure[k], closeTo(press11[k], 0.01));
        expect(r.links['11']!.flow[k], closeTo(flow11[k], 0.05));
      }
      expect(r.qualityRan, isTrue);
      expect(r.qualityType, 'chem');
      expect(r.nodes['10']!.quality[1], closeTo(1.0, 1e-6));
      final pump = r.energy.pumps.single;
      expect(pump.id, '9');
      expect(pump.utilization, closeTo(57.712959, 1e-3));
      expect(pump.peakKw, closeTo(96.707115, 1e-3));
      expect(r.links['9']!.isPump, isTrue);
      expect(r.balance.ratio, closeTo(1, 0.01));
    });
  });

  group('E JSON → EpanetResult mapping (pure)', () {
    test('full document maps every field', () {
      const json = '''
{"ok":true,"version":20305,"errorCode":0,"errors":[],
 "warnings":[{"code":6,"msg":"negative pressures","t":3600},{"code":900,"msg":"cap","t":-1}],
 "flowUnits":"LPS","headloss":"D-W","pressureUnits":"m",
 "units":{"flow":"L/s","head":"m","pressure":"m","length":"m","diameter":"mm","velocity":"m/s",
          "unitHeadloss":"m/km","power":"kW","volume":"m3","quality":"mg/L"},
 "quality":{"type":"chem","units":"mg/L","chem":"Chlorine","ran":true},
 "startTime":0,"duration":3600,"reportStep":3600,"reportStart":0,"times":[0,3600],
 "nodes":[{"id":"J1","type":"junction","elev":5,"head":[20,19.5],"pressure":[15,14.5],"demand":[1,1],
           "deficit":[0,0],"emitterFlow":[0.5,0.4],"quality":[0.2,null]},
          {"id":"T1","type":"tank","elev":10,"head":[12,13],"pressure":[2,3],"demand":[-1,-1],"deficit":[0,0],
           "tankLevel":[2,3],"tankVolume":[100,150]}],
 "links":[{"id":"PU1","type":"pump","from":"T1","to":"J1","length":0,"diameter":0,
           "flow":[3,3.1],"velocity":[0,0],"headloss":[-30,-29],"unitHeadloss":[-30,-29],"status":[1,1],
           "setting":[1,1],"energy":[1.2,1.3],"pumpEfficiency":[70,71],"pumpState":[3,3]},
          {"id":"V1","type":"fcv","from":"J1","to":"T1","length":0,"diameter":100,
           "flow":[-2,-2],"velocity":[0.25,0.25],"headloss":[1,1],"unitHeadloss":[1,1],"status":[2,2],"setting":[2,2]}],
 "energy":{"pumps":[{"id":"PU1","utilization":100,"avgEfficiency":70.5,"kwhPerFlow":0.11,"avgKw":1.25,
           "peakKw":1.3,"costPerDay":2.5}],"demandCharge":0.5,"totalCostPerDay":3},
 "balance":{"totalInflow":3,"totalOutflow":3,"consumerDemand":1,"emitterDemand":0.45,"leakageDemand":0,
            "deficitDemand":0,"storageDemand":1.55,"ratio":1,"iterations":4,"relativeError":0.0001,
            "deficientNodes":0,"demandReduction":0,"leakageLoss":0,"massBalance":0.999},
 "report":"Hydraulic Status"}''';
      final r = Epanet.parse(json);
      expect(r.ok, isTrue);
      expect(r.version, 20305);
      expect(r.warnings.map((w) => w.code), [6, 900]);
      expect(r.warnings.first.t, 3600);
      expect(r.hasWarning(6), isTrue);
      expect(r.pressureUnits, 'm');
      expect(r.units.unitHeadloss, 'm/km');
      expect(r.units.isUS, isFalse);
      expect(r.qualityRan, isTrue);
      expect(r.qualityUnits, 'mg/L');
      expect(r.times, [0, 3600]);
      expect(r.nodes.keys, ['J1', 'T1']);
      final j1 = r.nodes['J1']!;
      expect(j1.type, EpanetNodeType.junction);
      expect(j1.elev, 5);
      expect(j1.emitterFlow, [0.5, 0.4]);
      expect(j1.quality[0], 0.2);
      expect(j1.quality[1].isNaN, isTrue, reason: 'null (non-finite in C) maps to NaN');
      expect(j1.tankLevel, isEmpty);
      final t1 = r.nodes['T1']!;
      expect(t1.type, EpanetNodeType.tank);
      expect(t1.tankVolume, [100, 150]);
      final pu = r.links['PU1']!;
      expect(pu.type, EpanetLinkType.pump);
      expect(pu.isPump, isTrue);
      expect(pu.pumpEfficiency, [70, 71]);
      expect(pu.frictionFactor, isEmpty);
      final v1 = r.links['V1']!;
      expect(v1.type, EpanetLinkType.fcv);
      expect(v1.isValve, isTrue);
      expect(v1.isPipe, isFalse);
      expect(v1.flow, [-2, -2]);
      expect(v1.quality, isEmpty);
      expect(r.energy.pumps.single.costPerDay, 2.5);
      expect(r.energy.totalCostPerDay, 3);
      expect(r.balance.iterations, 4);
      expect(r.balance.storageDemand, 1.55);
      expect(r.balance.massBalance, 0.999);
      expect(r.report, 'Hydraulic Status');
      expect(r.raw['duration'], 3600);
    });

    test('error document (ok:false, no elements) parses without throwing', () {
      final r = Epanet.parse('{"ok":false,"version":20305,"errorCode":200,'
          '"errors":[{"code":200,"msg":"one or more errors in input file"},'
          '{"code":202,"msg":"Error 202: illegal numeric value"}],"warnings":[],'
          '"flowUnits":"LPS","headloss":"D-W","pressureUnits":"m","units":{},"quality":{},'
          '"times":[],"nodes":[],"links":[],"energy":{"pumps":[]},"balance":{},"report":""}');
      expect(r.ok, isFalse);
      expect(r.errorCode, 200);
      expect(r.errors.map((e) => e.code), [200, 202]);
      expect(r.errors[1].t, -1);
      expect(r.nodes, isEmpty);
      expect(r.periods, 0);
      expect(r.qualityType, 'none');
    });

    test('unknown/missing fields fall back to safe defaults', () {
      final r = Epanet.parse('{"ok":true,"nodes":[{"id":"X","type":"weird"}],'
          '"links":[{"id":"L","type":"nonsense"}]}');
      expect(r.nodes['X']!.type, EpanetNodeType.junction);
      expect(r.nodes['X']!.head, isEmpty);
      expect(r.links['L']!.type, EpanetLinkType.pipe);
      expect(r.version, 0);
      expect(r.energy.pumps, isEmpty);
    });

    test('debugOverride injects a fake engine', () async {
      final fake = _FakeEpanet();
      Epanet.debugOverride = fake;
      addTearDown(() => Epanet.debugOverride = null);
      expect(Epanet.isAvailable, isTrue);
      final e = await Epanet.instance();
      expect(identical(e, fake), isTrue);
      final r = await e.run('[END]');
      expect(r.ok, isTrue);
      expect(await e.version(), 20305);
    });
  });
}

class _FakeEpanet implements Epanet {
  @override
  Future<EpanetResult> run(String inp, {bool quality = false}) async =>
      Epanet.parse('{"ok":true,"version":20305,"times":[0],"nodes":[],"links":[]}');

  @override
  Future<int> version() async => 20305;
}

// Hesap öncesi/sonrası kontroller ve sonuç eşlemesi (motor yok; sahte sonuç JSON'u).
import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/network/net_checks.dart';
import 'package:walc/modules/network/net_issue.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_results.dart';
import 'package:walc/modules/network/net_samples.dart';

Set<String> _codes(List<NetIssue> l, [Severity? s]) =>
    {for (final i in l) if (s == null || i.severity == s) i.code};

void main() {
  test('N-CHK-01 every sample passes pre-run checks without errors', () {
    for (final s in netSamples) {
      final e = preChecks(s.build()).where((i) => i.severity == Severity.error).toList();
      expect(e, isEmpty, reason: '${s.id}: $e');
    }
  });

  test('N-CHK-02 (AG-140) messages name the offending element', () {
    final n = threeReservoirs();
    n.nodes.add(NetNode(id: 'LONE', x: 5, y: 5));
    n.link('P1')!.length = 0;
    n.link('P2')!.diam = 0;
    final out = preChecks(n);
    final un = out.firstWhere((i) => i.code == 'unconnected');
    expect(un.ref, 'LONE');
    expect(un.kind, 'node');
    expect(un.tr, contains('LONE'));
    expect(un.en, contains('LONE'));
    expect(out.firstWhere((i) => i.code == 'pipe-length').ref, 'P1');
    expect(out.firstWhere((i) => i.code == 'pipe-diam').ref, 'P2');
  });

  test('N-CHK-03 (AG-217/218) sub-network without a pressure reference', () {
    final n = threeReservoirs();
    n.nodes.addAll([NetNode(id: 'A', x: 0, y: 0), NetNode(id: 'B', x: 10, y: 0)]);
    n.links.add(NetLink(id: 'PX', from: 'A', to: 'B'));
    expect(_codes(preChecks(n), Severity.error), contains('sub-no-source'));
    final closed = Network(nodes: [NetNode(id: 'A'), NetNode(id: 'B', x: 5)], links: [
      NetLink(id: 'P1', from: 'A', to: 'B'),
    ]);
    expect(_codes(preChecks(closed), Severity.error), contains('no-source'));
  });

  test('N-CHK-04 (AG-141) pipe shorter than elevation difference', () {
    final n = gravityMain();
    n.link('P2')!.length = 10; // J1 190 m → J2 170 m
    final w = preChecks(n).firstWhere((i) => i.code == 'pipe-short');
    expect(w.ref, 'P2');
    expect(w.severity, Severity.warning);
  });

  test('N-CHK-05 valve placement rules (EPANET 219/220)', () {
    final n = prvZone();
    // PRV doğrudan rezervuara
    n.links.add(NetLink(id: 'V9', kind: LinkKind.valve, from: 'R1', to: 'J1', diam: 0.1, vtype: ValveType.prv, setting: 1e5));
    expect(preChecks(n).any((i) => i.code == 'valve-fixed' && i.ref == 'V9'), isTrue);
    // seri PRV: V1 J2→J3, V2 J3→J4
    final m = prvZone();
    m.links.add(NetLink(id: 'V2', kind: LinkKind.valve, from: 'J3', to: 'J4', diam: 0.1, vtype: ValveType.prv, setting: 2e5));
    expect(_codes(preChecks(m), Severity.error), contains('valve-placement'));
  });

  test('N-CHK-06 pump checks: missing/invalid curve, fixed-flow ends and over-control (AG-144)', () {
    final n = pumpedTransfer();
    n.curveById('C1')!.pts = [
      [0, 30],
      [0.04, 50],
    ];
    expect(_codes(preChecks(n), Severity.error), contains('pump-curve-bad'));
    expect(pumpCurveProblem([
      [0.05, 40]
    ]), isNull);
    expect(pumpCurveProblem([
      [0, 60],
      [0.04, 50],
      [0.07, 30]
    ]), isNull);
    final f = requiredPumpHead();
    f.link('P3')!.status = PipeStatus.closed; // basınç referansı hâlâ bağlı (topoloji)
    expect(_codes(preChecks(f), Severity.error), isNot(contains('overcontrolled')));
    final g = requiredPumpHead();
    g.removeLink('P3'); // basma tarafı kaynaktan kopar
    g.removeNode('E1');
    final codes = _codes(preChecks(g), Severity.error);
    expect(codes, contains('overcontrolled'));
  });

  test('N-CHK-07 AG-219 entrance/exit loss hints are info only', () {
    final n = threeReservoirs();
    final out = preChecks(n);
    expect(out.where((i) => i.code == 'no-entry-k').map((i) => i.ref), containsAll(['P1', 'P2']));
    expect(out.where((i) => i.code == 'no-exit-k').map((i) => i.ref), contains('P3'));
    expect(out.where((i) => i.code.startsWith('no-e')).every((i) => i.severity == Severity.info), isTrue);
  });

  test('N-CHK-08 Hazen-Williams with a non-water fluid warns', () {
    final n = sprinklerBranch()..fluid = NetFluid(name: 'Yağ', rho: 870, nu: 5e-5);
    expect(_codes(preChecks(n), Severity.warning), contains('hw-fluid'));
  });

  // ---- sonuç eşlemesi ve hesap sonrası kontroller (elle kurulmuş motor JSON'u)

  Map<String, dynamic> fakeRaw() => {
        'ok': true,
        'version': 20305,
        'errorCode': 0,
        'errors': [],
        'warnings': [
          {'code': 6, 'msg': 'WARNING: Negative pressures at 1 node', 't': 0}
        ],
        'flowUnits': 'LPS',
        'headloss': 'D-W',
        'pressureUnits': 'm',
        'times': [0],
        'nodes': [
          {'id': 'R1', 'type': 'reservoir', 'elev': 110, 'head': [110], 'pressure': [0], 'demand': [-20]},
          {'id': 'J1', 'type': 'junction', 'elev': 100, 'head': [98], 'pressure': [-2], 'demand': [5]},
          {'id': 'J2', 'type': 'junction', 'elev': 0, 'head': [130], 'pressure': [130], 'demand': [15]},
        ],
        'links': [
          {
            'id': 'P1', 'type': 'pipe', 'from': 'R1', 'to': 'J1', 'length': 100, 'diameter': 100,
            'flow': [20], 'velocity': [2.546], 'status': [1], 'frictionFactor': [0.02]
          },
          {
            'id': 'P2', 'type': 'pipe', 'from': 'J1', 'to': 'J2', 'length': 50, 'diameter': 100,
            'flow': [-15], 'velocity': [1.9], 'status': [1], 'frictionFactor': [0.02]
          },
        ],
        'balance': {'ratio': 1.0},
        'energy': {},
      };

  Network fakeNet() => Network(nodes: [
        NetNode(id: 'R1', kind: NodeKind.reservoir, elev: 110),
        NetNode(id: 'J1', elev: 100, demands: [NetDemand(0.005)]),
        NetNode(id: 'J2', elev: 0, demands: [NetDemand(0.015)]),
      ], links: [
        NetLink(id: 'P1', from: 'R1', to: 'J1', length: 100, diam: 0.1),
        NetLink(id: 'P2', from: 'J1', to: 'J2', length: 50, diam: 0.1),
      ]);

  test('N-RES-01 raw JSON is converted to SI with signed head loss', () {
    final net = fakeNet();
    final r = NetResults.fromRaw(fakeRaw(), net);
    final rg = net.fluid.rho * gStd;
    expect(r.ok, isTrue);
    expect(r.nodeValue('J1', 'pressure', 0), closeTo(-2 * rg, 1e-6));
    expect(r.linkValue('P1', 'flow', 0), closeTo(0.02, 1e-12));
    expect(r.links['P1']!.headloss.first, closeTo(12, 1e-9)); // 110 − 98
    expect(r.links['P2']!.headloss.first, closeTo(-32, 1e-9)); // 98 − 130 (akış J2→J1)
    final s = r.summary(0);
    expect(s.totalDemand, closeTo(0.02, 1e-12));
    expect(s.supplyBy['R1'], closeTo(0.02, 1e-12));
    expect(s.minPAt, 'J1');
    expect(s.maxPAt, 'J2');
    final row = r.pipeRows(0).firstWhere((x) => x['id'] == 'P1');
    expect(row['re'] as double, closeTo(2.546 * 0.1 / net.fluid.nu, 1));
    expect(row['regime'], 'turbulent');
    expect(row['uhl'] as double, closeTo(120, 1e-9));
    final nodes = r.nodeRows(0);
    final j1 = nodes.firstWhere((x) => x['id'] == 'J1');
    expect(j1['inflow'] as double, closeTo(0.035, 1e-12)); // P1 + P2 (ters yönlü)
  });

  test('N-RES-02 post-run checks: negative/high pressure, reversed flow, velocity, engine warning', () {
    final net = fakeNet()..limits.vMax = 2.5;
    final r = NetResults.fromRaw(fakeRaw(), net);
    final out = postChecks(net, r);
    final c = _codes(out);
    expect(c, containsAll(['epanet-6', 'neg-pressure', 'high-pressure', 'reversed', 'high-velocity']));
    expect(out.firstWhere((i) => i.code == 'neg-pressure').ref, 'J1');
    expect(out.firstWhere((i) => i.code == 'reversed').ref, 'P2');
    expect(reversedPipes(net, r), ['P2']);
    final w = out.firstWhere((i) => i.code == 'epanet-6');
    expect(w.tr, contains('Negatif basınç'));
    expect(w.en, contains('Negative pressures'));
  });

  test('N-RES-03 engine error codes map to TR/EN with element id', () {
    final e = engineMessage(233, 'Error 233: Node J7 not connected', error: true);
    expect(e.severity, Severity.error);
    expect(e.ref, 'J7');
    expect(e.tr, contains('Bağlantısız düğüm'));
    final p = engineMessage(3, 'WARNING: Pump 9 open but exceeds maximum flow at 0:00 hrs');
    expect(p.ref, '9');
    expect(engineMessage(999, '').en, contains('999'));
  });

  test('N-RES-04 health report (#28) lists counts and checks in both languages', () {
    final n = pumpedTransfer();
    final tr = healthReport(n, isTr: true);
    final en = healthReport(n, isTr: false);
    expect(tr, contains('MODEL SAĞLIK RAPORU'));
    expect(tr, contains('1 pompa'));
    expect(en, contains('2 pipes'));
    expect(en, contains('PRE-RUN CHECKS'));
  });

  test('N-RES-05 NPSHa F06-7', () {
    final f = NetFluid(rho: 998.2, pv: 2339);
    // emme basıncı 0 → (101325 − 2339)/(ρg) = 10.11 m
    expect(npshAvailable(0, f), closeTo((101325 - 2339) / (998.2 * gStd), 1e-9));
    expect(npshAvailable(double.nan, f).isNaN, isTrue);
  });
}

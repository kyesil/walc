// Gerçek EPANET 2.3 simülasyonları (flutter test → Node çalıştırıcı → aynı wasm motoru).
//
// (a) her örnek yakınsar, akış dengesi kapanır, kontrol hatası yok;
// (b) yeniden kurulan doğrulama vakaları (ag-sivi-*, tb-sivi-*) — toleranslar gerekçeli;
// (c) tek boru modülü `calculate()` ile çapraz kontrol;
// (d) INP gidiş-dönüş: aynı ağ iki kez çözülünce aynı sonuç (örnekler + Net1/2/3).
//
// Tolerans gerekçeleri (genel):
//  * EPANET türbülanslı akışta Colebrook yerine Swamee-Jain yaklaşımını kullanır
//    (|Δf| ≲ %1 → |Δh| ≲ %1, |ΔQ| ≲ %0.5); iç g = 32.2 ft/s² (9.80665'e göre %0.08).
//  * Yayımlanan değerler 3–4 anlamlı basamak; "sw" değerleri başka bir çözücünün çıktısı.
//  * Bu yüzden türbülanslı vakalarda %2, laminer (64/Re tam) vakalarda %1 kullanılır.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/engine/epanet.dart';
import 'package:walc/modules/network/inp_reader.dart';
import 'package:walc/modules/network/inp_writer.dart';
import 'package:walc/modules/network/net_issue.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_results.dart';
import 'package:walc/modules/network/net_run.dart';
import 'package:walc/modules/network/net_samples.dart';

import 'n_util.dart';

// ---- birim çarpanları (tam tanımlar)
const ft = 0.3048, inch = 0.0254, psi = 6894.757293168, cfs = 0.028316846592;
const gpm = 6.30901964e-5, bbl = 0.158987294928, lbft3 = 16.01846337;

Future<NetResults> solve(Network n) async {
  final r = await mustRun(await runNetwork(n));
  final res = r.results!;
  expect(res.ok, isTrue, reason: res.messages.join('; '));
  return res;
}

/// Rezervuar (kot [h0]) → boru → talepli birleşim. Boru kaybı = H_R − H_J.
Network singlePipe({
  required double d,
  required double len,
  required double eps,
  required double q,
  required NetFluid fluid,
  double k = 0,
  double h0 = 1000,
}) =>
    Network(fluid: fluid, nodes: [
      NetNode(id: 'R1', kind: NodeKind.reservoir, elev: h0),
      NetNode(id: 'J1', x: 100, elev: 0, demands: [NetDemand(q)]),
    ], links: [
      NetLink(id: 'P1', from: 'R1', to: 'J1', length: len, diam: d, rough: eps, minorK: k),
    ]);

double hl0(NetResults r, String id) => r.links[id]!.headloss.first;
double q0(NetResults r, String id) => r.links[id]!.flow.first;

void expectRel(double got, double want, double tol, String what) {
  // ignore: avoid_print
  print('  $what: got ${got.toStringAsPrecision(6)} want ${want.toStringAsPrecision(6)} '
      'dev ${(rel(got, want) * 100).toStringAsFixed(3)} %');
  expect(rel(got, want), lessThanOrEqualTo(tol), reason: '$what: $got vs $want');
}

String exampleNet(String name) {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    for (final rel in ['engine', 'walc/engine']) {
      final f = File('${dir.path}/$rel/third_party/epanet/example-networks/$name');
      if (f.existsSync()) return f.readAsStringSync();
    }
    dir = dir.parent;
  }
  throw StateError('$name not found');
}

void main() {
  const long = Timeout(Duration(minutes: 5));

  test('N-SIM-00 engine is EPANET 2.3', () async {
    final e = await Epanet.instance();
    expect(await e.version(), greaterThanOrEqualTo(20300));
  });

  // ------------------------------------------------------------------ (a)
  group('N-SIM-A samples', () {
    for (final s in netSamples) {
      test('${s.id} converges, balances, no check errors', () async {
        final net = s.build();
        final run = await mustRun(await runNetwork(net));
        final r = run.results!;
        expect(r.ok, isTrue, reason: r.messages.join('; '));
        expect(r.messages.where((m) => m.severity == Severity.error), isEmpty);
        expect(r.messages.where((m) => m.code == 'epanet-1'), isEmpty, reason: 'unbalanced');
        final errs = run.post.where((i) => i.severity == Severity.error).toList();
        expect(errs, isEmpty, reason: errs.join('; '));
        // akış dengesi: motorun oranı ve düğüm başına süreklilik
        // kapalı devrede (net giriş yok) oran tanımsızdır (motor 0 yazar) → yalnız düğüm sürekliliği
        final ratio = (r.balance['ratio'] as num?)?.toDouble();
        final inflow = (r.balance['totalInflow'] as num?)?.toDouble() ?? 1;
        if (ratio != null && inflow > 1e-9) expect(ratio, closeTo(1, 1e-3));
        for (var t = 0; t < r.periods; t++) {
          var net0 = 0.0;
          for (final n in r.nodes.values) {
            // EPANET düğüm "demand" değeri emitter debisini içerir; tank/rezervuar: net akış
            net0 += n.demand[t.clamp(0, n.demand.length - 1)];
          }
          expect(net0.abs(), lessThan(1e-6), reason: '${s.id} t=$t Σdemand = $net0');
        }
      }, timeout: long);
    }

    test('net-req-head: fixed-flow pump delivers the set flow and a positive head', () async {
      final r = await solve(requiredPumpHead());
      final row = r.pumpRows(0).single;
      expect(row['flow'], closeTo(0.02, 1e-12));
      final h = row['head'] as double;
      // elle: 25 + 2e5/(ρg) − 2 = 43.42 m statik + kayıplar
      expect(h, greaterThan(25 + 2e5 / (998.2 * gStd) - 2));
      expect(row['pshaft'] as double, closeTo((row['phyd'] as double) / 0.7, 1e-6));
    }, timeout: long);

    test('net-tank-eps: tank level changes over 24 h', () async {
      final r = await solve(tankFilling());
      expect(r.periods, 25);
      final lv = r.nodes['T1']!.level;
      expect(lv.first, closeTo(1, 1e-6));
      expect(lv.reduce(math.max) - lv.reduce(math.min), greaterThan(0.5));
    }, timeout: long);

    test('net-prv: PRV holds 3.5 bar downstream', () async {
      final r = await solve(prvZone());
      expect(r.nodeValue('J3', 'pressure', 0), closeTo(3.5e5, 3.5e5 * 1e-3));
      expect(r.valveRows(0).single['state'], 'active');
    }, timeout: long);

    test('net-sprinkler: emitter flow Q = K·√Δp at every head', () async {
      final net = sprinklerBranch();
      final r = await solve(net);
      for (final id in ['S1', 'S2', 'S3', 'S4']) {
        final p = r.nodeValue(id, 'pressure', 0);
        final q = r.nodeValue(id, 'demand', 0);
        expect(q, closeTo(net.node(id)!.emitK * math.sqrt(p), 1e-7), reason: id);
      }
    }, timeout: long);

    test('net-parallel: identical pumps share the flow equally', () async {
      final r = await solve(parallelPumps());
      expect(q0(r, 'PU1'), closeTo(q0(r, 'PU2'), 1e-6));
      expect(q0(r, 'P4'), closeTo(q0(r, 'PU1') * 2, 1e-6));
    }, timeout: long);
  });

  // ------------------------------------------------------------------ (b)
  group('N-SIM-B validation', () {
    test('ag-sivi-01 crude oil line: head loss, Re, V, f', () async {
      final q = 4000 * bbl / 3600;
      final r = await solve(singlePipe(
          d: 15.5 * inch, len: 5280 * ft, eps: 0.0018 * inch, q: q,
          fluid: NetFluid(name: 'Petrol', rho: 850, nu: 1e-5)));
      expectRel(hl0(r, 'P1') / ft, 29.930, 0.02, 'hl ft (sw 29.930, pub 29.908)');
      final row = r.pipeRows(0).single;
      expectRel(row['re'] as double, 57130, 0.005, 'Re');
      expectRel(row['velocity'] as double, 4.761 * ft, 0.005, 'V');
      expectRel(row['f'] as double, 0.02078, 0.02, 'f');
    }, timeout: long);

    test('ag-sivi-02 gasoline 15 km, +200 m: required inlet pressure', () async {
      final net = Network(fluid: NetFluid(name: 'Benzin', rho: 736, nu: 0.6e-6), nodes: [
        NetNode(id: 'J0', elev: 0, demands: [NetDemand(-990 / 3600)]),
        NetNode(id: 'E1', kind: NodeKind.pnode, x: 15000, elev: 200, pSurf: 4000),
      ], links: [
        NetLink(id: 'P1', from: 'J0', to: 'E1', length: 15000, diam: 0.488, rough: 0.045e-3),
      ]);
      final r = await solve(net);
      expectRel(r.nodeValue('J0', 'pressure', 0) / 1000, 1800.493, 0.02, 'p kPa (sw 1800.493, pub 1792)');
      expectRel(r.pipeRows(0).single['f'] as double, 0.01329, 0.02, 'f');
    }, timeout: long);

    test('ag-sivi-04 three reservoirs', () async {
      final r = await solve(threeReservoirs());
      expectRel(q0(r, 'P1'), 0.1022, 0.02, 'Q high (sw 0.1022)');
      // küçük kol debisi iki büyük debinin farkıdır: f'deki %1 sapma bu debiyi ~%3 kaydırır
      expectRel(q0(r, 'P2'), 0.0200, 0.03, 'Q middle (sw 0.0200)');
      expectRel(q0(r, 'P3'), 0.0622, 0.02, 'Q low (sw 0.0622)');
    }, timeout: long);

    test('ag-sivi-05 40 psi outlet, 0.5 cfs draw', () async {
      final net = Network(
          fluid: NetFluid(name: 'Su 62 °F', rho: 999.0, nu: 1.17e-5 * ft * ft),
          nodes: [
            NetNode(id: 'R1', kind: NodeKind.reservoir, elev: 165 * ft),
            NetNode(id: 'J1', x: 900, elev: 0, demands: [NetDemand(0.5 * cfs)]),
            NetNode(id: 'E1', kind: NodeKind.pnode, x: 2000, elev: 0, pSurf: 40 * psi),
          ],
          links: [
            NetLink(id: 'P1', from: 'R1', to: 'J1', length: 3000 * ft, diam: 8 * inch, rough: 0.0004 * ft),
            NetLink(id: 'P2', from: 'J1', to: 'E1', length: 3500 * ft, diam: 6 * inch, rough: 0.0004 * ft),
          ]);
      final r = await solve(net);
      expectRel(q0(r, 'P1') / cfs, 1.4372, 0.02, 'Q 8 in cfs (sw 1.4372)');
      expectRel(q0(r, 'P2') / cfs, 0.9372, 0.02, 'Q 6 in cfs (sw 0.9372)');
    }, timeout: long);

    /// NPSH vakaları: kaynak → emme borusu (2.92 ft kayıp, yerel K ile) → sabit debili
    /// pompa → basma borusu → uç basınç. NPSHa pompa satırından okunur.
    Future<double> npshCase({required double srcElevFt, required NetFluid fluid, double pSurf = 0}) async {
      const q = 0.05, d = 0.2;
      final v = q / (math.pi * d * d / 4);
      final k = 2.92 * ft * 2 * gStd / (v * v);
      final net = Network(fluid: fluid, nodes: [
        NetNode(id: 'R1', kind: NodeKind.reservoir, elev: srcElevFt * ft, pSurf: pSurf),
        NetNode(id: 'J1', x: 10, elev: 10 * ft),
        NetNode(id: 'J2', x: 12, elev: 10 * ft),
        NetNode(id: 'E1', kind: NodeKind.pnode, x: 50, elev: 20 * ft, pSurf: 2e5),
      ], links: [
        NetLink(id: 'P1', from: 'R1', to: 'J1', length: 0.01, diam: d, rough: 0, minorK: k),
        NetLink(id: 'PU1', kind: LinkKind.pump, from: 'J1', to: 'J2', pumpModel: PumpModel.flow, qFix: q),
        NetLink(id: 'P2', from: 'J2', to: 'E1', length: 20, diam: d, rough: 0.045e-3),
      ]);
      final r = await solve(net);
      return (r.pumpRows(0).single['npsha'] as double) / ft;
    }

    test('ag-sivi-13 NPSHa, source 10 ft below / above (68 °F)', () async {
      final w = NetFluid(name: 'Su 68 °F', rho: 998.2, nu: 1.004e-6, pv: 0.339 * psi);
      expectRel(await npshCase(srcElevFt: 0, fluid: w), 20.26, 0.0025, 'NPSHa ex.1 ft');
      expectRel(await npshCase(srcElevFt: 20, fluid: w), 40.26, 0.0025, 'NPSHa ex.2 ft');
    }, timeout: long);

    test('ag-sivi-14 NPSHa, boiling water', () async {
      final w = NetFluid(name: 'Su 212 °F', rho: 958.4, nu: 0.294e-6, pv: 101325);
      expectRel(await npshCase(srcElevFt: 20, fluid: w), 7.08, 0.003, 'NPSHa ft');
    }, timeout: long);

    test('ag-sivi-15 NPSHa, pressurised vessel 350 °F', () async {
      final w = NetFluid(name: 'Su 350 °F', rho: 890.4, nu: 0.17e-6, pv: 134.60 * psi);
      expectRel(await npshCase(srcElevFt: 20, fluid: w, pSurf: 119.90 * psi), 7.07, 0.003, 'NPSHa ft (sw 7.07)');
    }, timeout: long);

    test('ag-sivi-17 96 in cast iron at 1.5 ft/1000 ft', () async {
      // ε = 0.26 mm: yeni dökme demir tablo değeri (vaka metninde malzeme adıyla verilmiş)
      final net = Network(fluid: NetFluid(name: 'Su 60 °F', rho: 999.0, nu: 1.21e-5 * ft * ft), nodes: [
        NetNode(id: 'R1', kind: NodeKind.reservoir, elev: 100),
        NetNode(id: 'J1', x: 150, elev: 0),
        NetNode(id: 'R2', kind: NodeKind.reservoir, x: 300, elev: 100 - 1.5 * ft),
      ], links: [
        NetLink(id: 'P1', from: 'R1', to: 'J1', length: 500 * ft, diam: 96 * inch, rough: 0.26e-3),
        NetLink(id: 'P2', from: 'J1', to: 'R2', length: 500 * ft, diam: 96 * inch, rough: 0.26e-3),
      ]);
      final r = await solve(net);
      expectRel(q0(r, 'P1') / cfs, 395.58, 0.02, 'Q cfs (sw 395.58, pub 397)');
      expectRel(r.pipeRows(0).first['f'] as double, 0.01247, 0.02, 'f');
    }, timeout: long);

    test('ag-sivi-21 three reservoirs 2', () async {
      final net = Network(fluid: NetFluid(name: 'Su 10 °C', rho: 999.7, nu: 1.306e-6), nodes: [
        NetNode(id: 'R1', kind: NodeKind.reservoir, elev: 15),
        NetNode(id: 'R2', kind: NodeKind.reservoir, x: 600, elev: 25),
        NetNode(id: 'R3', kind: NodeKind.reservoir, x: 300, y: 600, elev: 28),
        NetNode(id: 'J1', x: 300, y: 200, elev: 0),
      ], links: [
        NetLink(id: 'P1', from: 'J1', to: 'R1', length: 600, diam: 0.3, rough: 3e-3),
        NetLink(id: 'P2', from: 'R2', to: 'J1', length: 300, diam: 0.2, rough: 1e-3),
        NetLink(id: 'P3', from: 'R3', to: 'J1', length: 1000, diam: 0.2, rough: 1e-3),
      ]);
      final r = await solve(net);
      expectRel(q0(r, 'P1') * 1000, 78.671, 0.02, 'Q1 L/s (sw 78.671, pub 77.8)');
      expectRel(q0(r, 'P2') * 1000, 46.662, 0.02, 'Q2 L/s (sw 46.662)');
      expectRel(q0(r, 'P3') * 1000, 32.009, 0.02, 'Q3 L/s (sw 32.009)');
      expectRel(r.nodeValue('J1', 'head', 0), 19.811, 0.005, 'HGL m (sw 19.811, pub 19.7)');
    }, timeout: long);

    test('ag-sivi-22 inclined pipe, flow direction depends on density', () async {
      for (final (dens, want) in [(30.0, -23.0), (100.0, 10.6)]) {
        final net = Network(fluid: NetFluid(name: 'Özel', rho: dens * lbft3, nu: 1e-6), nodes: [
          NetNode(id: 'E1', kind: NodeKind.pnode, elev: 25 * ft, pSurf: 20 * psi),
          NetNode(id: 'J1', x: 50, elev: 12.5 * ft),
          NetNode(id: 'E2', kind: NodeKind.pnode, x: 100, elev: 0, pSurf: 30 * psi),
        ], links: [
          NetLink(id: 'P1', from: 'E1', to: 'J1', length: 50, diam: 0.1),
          NetLink(id: 'P2', from: 'J1', to: 'E2', length: 50, diam: 0.1),
        ]);
        final r = await solve(net);
        final h = (hl0(r, 'P1') + hl0(r, 'P2')) / ft;
        // yayımlanan değer 0.1 ft'e yuvarlı
        expect(h, closeTo(want, 0.05), reason: 'ρ = $dens lb/ft³');
        expect(q0(r, 'P1').sign, want.sign, reason: 'flow direction, ρ = $dens');
      }
    }, timeout: long);

    test('ag-sivi-26 asbestos cement DN200, 360 m³/h', () async {
      // ε = 0.05 mm: uygulama kataloğundaki asbestli çimento değeri (lib/core/catalog.dart)
      final r = await solve(singlePipe(
          d: 0.2, len: 400, eps: 0.05e-3, q: 0.1,
          fluid: NetFluid(name: 'Su 10 °C', rho: 999.7, nu: 1.306e-6)));
      expectRel(hl0(r, 'P1'), 16.425, 0.02, 'hl m (sw 16.425, pub 16.4)');
      final row = r.pipeRows(0).single;
      expectRel(row['velocity'] as double, 3.183, 0.002, 'V');
      expectRel(row['re'] as double, 487458, 0.005, 'Re');
    }, timeout: long);

    test('ag-sivi-27 lube oil 450 cP, laminar (flow from the published Re)', () async {
      const nu = 0.45 / 897, d = 6.065 * inch;
      const v = 824 * nu / d; // Re = 824 (sw)
      final r = await solve(singlePipe(
          d: d, len: 100, eps: 0.045e-3, q: v * math.pi * d * d / 4,
          fluid: NetFluid(name: 'Yağ', rho: 897, nu: nu)));
      final dpBar = hl0(r, 'P1') * 897 * gStd / 1e5;
      expectRel(dpBar, 1.6277, 0.01, 'Δp bar per 100 m (sw 1.6277)');
    }, timeout: long);

    test('ag-sivi-28 SAE 10, 3 in sch 40, 115 gpm, laminar', () async {
      const rho = 54.64 * lbft3;
      final r = await solve(singlePipe(
          d: 3.068 * inch, len: 100 * ft, eps: 0.045e-3, q: 115 * gpm,
          fluid: NetFluid(name: 'SAE 10', rho: rho, nu: 0.095 / rho)));
      final dpPsi = hl0(r, 'P1') * rho * gStd / psi;
      expectRel(dpPsi, 3.3665, 0.01, 'Δp psi/100 ft (sw 3.3665, pub 3.40)');
      expectRel(r.pipeRows(0).single['re'] as double, 1092, 0.005, 'Re');
    }, timeout: long);

    test('tb-sivi-basinc-09 water, 12 in, e/D 0.0008, 5 ft/s', () async {
      const d = 12 * inch;
      final r = await solve(singlePipe(
          d: d, len: 1000 * ft, eps: 0.0008 * d, q: 5 * ft * math.pi * d * d / 4,
          fluid: NetFluid(name: 'Su', rho: 999, nu: 1.217e-5 * ft * ft)));
      expectRel(hl0(r, 'P1') / ft, 7.552, 0.02, 'hl ft');
    }, timeout: long);

    test('tb-sivi-basinc-12 viscous oil, 300 mm, 3000 m, laminar', () async {
      final r = await solve(singlePipe(
          d: 0.3, len: 3000, eps: 0.045e-3, q: 0.0444,
          fluid: NetFluid(name: 'Yağ', rho: 850, nu: 0.101 / 850)));
      expectRel(hl0(r, 'P1'), 8.118, 0.01, 'hl m');
    }, timeout: long);
  });

  // ------------------------------------------------------------------ (c)
  test('N-SIM-C single-pipe calculate() agrees with EPANET within 2 %', () async {
    var worst = 0.0;
    for (final dMm in [52.5, 102.3, 303.2]) {
      for (final eps in [0.0015, 0.045, 0.5]) {
        for (final v in [0.5, 1.5, 3.0]) {
          final q = v * math.pi * dMm * dMm / 4e6;
          final p = Project(
            fluid: 'custom',
            customRho: 998.2,
            customNu: 1.004e-6,
            flow: q * 1000,
            flowUnit: 'L/s',
            startSpec: PipeSpec('custom', '', customId: dMm, customRough: eps),
            els: [El('pipe', len: 100), El('custom', k: 2.5)],
          );
          final c = calculate(p);
          final r = await solve(singlePipe(
              d: dMm / 1000, len: 100, eps: eps / 1000, q: q, k: 2.5,
              fluid: NetFluid(rho: 998.2, nu: 1.004e-6)));
          final d = rel(hl0(r, 'P1'), c.hMajor + c.hMinor);
          worst = math.max(worst, d);
          expect(d, lessThan(0.02), reason: 'D $dMm ε $eps v $v: ${hl0(r, 'P1')} vs ${c.hMajor + c.hMinor}');
        }
      }
    }
    // laminer: 64/Re her iki tarafta tam
    final p = Project(
        fluid: 'custom', customRho: 870, customNu: 1e-4, flow: 1, flowUnit: 'L/s',
        startSpec: PipeSpec('custom', '', customId: 50, customRough: 0.045), els: [El('pipe', len: 100)]);
    final c = calculate(p);
    final r = await solve(singlePipe(
        d: 0.05, len: 100, eps: 0.045e-3, q: 0.001, fluid: NetFluid(rho: 870, nu: 1e-4)));
    expect(rel(hl0(r, 'P1'), c.hMajor), lessThan(0.002));
    // ignore: avoid_print
    print('  calculate() vs EPANET worst turbulent deviation: ${(worst * 100).toStringAsFixed(3)} %');
  }, timeout: const Timeout(Duration(minutes: 10)));

  // ------------------------------------------------------------------ (d)
  test('N-SIM-D samples: write → read → write solves identically', () async {
    for (final s in netSamples) {
      final a = s.build();
      final b = readInp(writeInp(a).text).net;
      final ra = await solve(a), rb = await solve(b);
      for (final n in a.nodes) {
        for (var t = 0; t < ra.periods; t++) {
          expect(rb.nodeValue(n.id, 'head', t), closeTo(ra.nodeValue(n.id, 'head', t), 1e-5),
              reason: '${s.id}/${n.id}/t$t');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  for (final name in ['Net1.inp', 'Net2.inp', 'Net3.inp']) {
    test('N-SIM-D $name: original vs imported (SI) model give the same heads and flows', () async {
      final text = exampleNet(name);
      final imp = readInp(text);
      final e = await Epanet.instance();
      final orig = NetResults.fromRaw((await e.run(text)).raw, imp.net);
      expect(orig.ok, isTrue);
      final mine = await solve(imp.net);
      expect(mine.periods, orig.periods);
      var worstH = 0.0, worstQ = 0.0;
      for (var t = 0; t < orig.periods; t++) {
        for (final n in imp.net.nodes) {
          worstH = math.max(worstH, (mine.nodeValue(n.id, 'head', t) - orig.nodeValue(n.id, 'head', t)).abs());
        }
        for (final l in imp.net.links) {
          final qa = orig.linkValue(l.id, 'flow', t), qb = mine.linkValue(l.id, 'flow', t);
          worstQ = math.max(worstQ, (qa - qb).abs() / math.max(qa.abs(), 1e-3));
        }
      }
      // ignore: avoid_print
      print('  $name worst |ΔH| = ${worstH.toStringAsExponential(2)} m, worst ΔQ = ${(worstQ * 100).toStringAsFixed(4)} %');
      // birim çevrimi 10 anlamlı basamakla yazılır; EPANET yakınsama toleransı (ACCURACY 0.001)
      // aynı yinelemeye düşmeyebilir → 1 cm yük, %0.5 debi
      expect(worstH, lessThan(0.01));
      expect(worstQ, lessThan(0.005));
    }, timeout: long);
  }
}

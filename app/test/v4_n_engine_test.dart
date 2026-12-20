// v4 ağ modülü, gerçek motorla: yerel kayıp toplamının çözücüye tek katsayı olarak gitmesi ve
// orifis türlerinin (F04-18…21) bağıntı, kayıt ve boyutlandırma testleri.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/network/inp_writer.dart';
import 'package:walc/modules/network/net_checks.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_orifice.dart';
import 'package:walc/modules/network/net_results.dart';
import 'package:walc/modules/network/net_run.dart';

import 'n_util.dart';

const long = Timeout(Duration(minutes: 3));

/// Motorun yerel kayıp sabiti: h[ft] = 0.02517·K·Q²/d⁴ (8/(π²·32.2) yuvarlanmış). Standart g
/// ile elle hesaba oranı ≈ 0,99906: motorun kaybı elle hesaptan %0,094 küçüktür.
final engineG = 0.02517 * math.pi * math.pi * (gStd / 0.3048) / 8;

Future<NetResults> solve(Network n) async {
  final r = await mustRun(await runNetwork(n));
  expect(r.results!.ok, isTrue, reason: r.results!.messages.join('; '));
  return r.results!;
}

void main() {
  test('V4-N-K start + end K and fittings reach the solver as one coefficient; loss = ΣK·v²/2g', () async {
    const d = 0.1, q = 0.02, bore = 0.06;
    const cv = 200.0;
    NetLink pipe(String id, {double k = 0, double ke = 0, List<NetFitting>? f}) =>
        NetLink(id: id, from: 'R', to: 'J$id', length: 50, diam: d, rough: 0.05e-3, minorK: k, minorKEnd: ke, fittings: f);
    final split = pipe('A', k: 1.5, ke: 0.7, f: [
      NetFitting(value: 0.9, n: 3), // 2.7, boru başı
      NetFitting(value: 2.0, n: 2, pos: 'e'), // 4.0, boru sonu
      NetFitting(value: 50, on: false), // kapalı: sayılmaz
      NetFitting(kind: 'cv', value: cv, pos: 'e'),
      NetFitting(kind: 'orifice', value: bore),
    ]);
    // elle: Cv → K = 2·Δp/(ρv²), Δp = (Q[US gpm]/Cv)² psi (su, SG = 1)
    const gpm = 3.785411784e-3 / 60, psi = 6894.757293168;
    final area = math.pi * d * d / 4;
    final kCv = psi / math.pow(cv * gpm, 2) * 2 * area * area / 999.0;
    const beta = bore / d;
    final lam = 1 + 0.622 * (1 - 0.215 * beta * beta - 0.785 * math.pow(beta, 5));
    final kOr = (0.0696 * (1 - math.pow(beta, 5)) * lam * lam + math.pow(lam - beta * beta, 2)) / math.pow(beta, 4);
    final hand = 1.5 + 0.7 + 2.7 + 4.0 + kCv + kOr;
    expect(split.kStart + split.kEnd, closeTo(split.totalK, 1e-12));
    expect(rel(split.totalK, hand), lessThan(1e-3)); // Cv su yoğunluğu 998,2…999,1 arası kabul farkı

    final net = Network(nodes: [
      NetNode(id: 'R', kind: NodeKind.reservoir, elev: 200),
      for (final id in ['A', 'B', 'C']) NetNode(id: 'J$id', x: 100, demands: [NetDemand(q)]),
    ], links: [split, pipe('B', k: split.totalK), pipe('C')]);

    // INP: [PIPES] satırında tek toplam katsayı
    final inp = writeInp(net).text;
    final row = inp.split('\n').firstWhere((l) => l.startsWith('A\tR\tJA\t')).split('\t');
    expect(double.parse(row[6]), closeTo(split.totalK, 1e-6 * split.totalK));

    final r = await solve(net);
    double hl(String id) => r.links[id]!.headloss.first;
    // aynı toplam tek uçta verilince sonuç birebir aynı
    expect(hl('A'), hl('B'));
    final v = q / area;
    final byHand = split.totalK * v * v / (2 * gStd);
    final got = hl('A') - hl('C');
    // ignore: avoid_print
    print('  ΣK = ${split.totalK.toStringAsFixed(4)}: motor $got m, elle $byHand m, fark '
        '${((got - byHand) / byHand * 100).toStringAsFixed(4)} %');
    // sonuç tablosundaki f yalnız boru sürtünmesidir (motor çıktısı yerel kaybı da içerir)
    double f(String id) => r.links[id]!.friction.first;
    expect(rel(f('A'), f('C')), lessThan(1e-4));
    expect(rel(got, byHand), lessThan(1e-3));
    expect(rel(got, byHand * engineG), lessThan(2e-5)); // farkın tamamı motorun sabitinden
  }, timeout: long);

  group('V4-N-ORIFICE', () {
    test('published worked values and limits of the four edge types', () {
      expect(orificeK0(0.5), closeTo(1.9180, 5e-5));
      expect(orificeK0(0.5, edge: OrificeEdge.round, e: 0.1), closeTo(1.1461, 5e-5));
      expect(orificeK0(0.5, edge: OrificeEdge.bevel, e: 0.1, psi: 45), closeTo(1.5690, 5e-5));
      expect(orificeK0(0.5, edge: OrificeEdge.thick, e: 1), closeTo(1.1458, 5e-5));
      // kenar ölçüsü → 0: keskin kenar
      for (final e in [OrificeEdge.round, OrificeEdge.bevel, OrificeEdge.thick]) {
        expect(orificeK0(0.5, edge: e, e: 0), orificeK0(0.5), reason: e);
        expect(orificeK0(0.5, edge: e, e: 1e-9), closeTo(orificeK0(0.5), 1e-3), reason: e);
      }
      // r/d0 = 1'de iki kol sürekli; t/d0 > 1,4'te sabit
      expect(orificeK0(0.4, edge: OrificeEdge.round, e: 1 - 1e-9),
          closeTo(orificeK0(0.4, edge: OrificeEdge.round, e: 1), 2e-4));
      expect(orificeK0(0.4, edge: OrificeEdge.thick, e: 3), orificeK0(0.4, edge: OrificeEdge.thick, e: 1.4));
      // K = K0/β⁴ ve eski ad
      expect(orificeK(0.05, 0.1), closeTo(orificeK0(0.5) * 16, 1e-9));
      expect(orificeSharpK(0.05, 0.1), orificeK(0.05, 0.1));
      expect(orificeK(0.1, 0.1), 0);
    });

    test('old fittings load as sharp and are written back unchanged; new fields round-trip', () {
      final old = <String, dynamic>{'k': 'orifice', 'name': 'Orifis', 'v': 0.05};
      final f = NetFitting.fromJson(old);
      expect((f.edge, f.edgeDim, f.d2), (OrificeEdge.sharp, 0.0, 0.0));
      expect(f.kFor(0.1), orificeSharpK(0.05, 0.1));
      final j = f.toJson();
      for (final k in ['eg', 'ed', 'psi', 'd2']) {
        expect(j.containsKey(k), isFalse, reason: k);
      }
      final g = NetFitting(
          kind: 'orifice', value: 0.05, edge: OrificeEdge.bevel, edgeDim: 0.005, bevel: 30, d2: orificeDischarge);
      final b = NetFitting.fromJson(g.toJson());
      expect((b.edge, b.edgeDim, b.bevel, b.d2), (OrificeEdge.bevel, 0.005, 30.0, orificeDischarge));
      expect(b.kFor(0.1), g.kFor(0.1));
      expect(NetFitting.fromJson({...old, 'eg': 'bilinmeyen'}).edge, OrificeEdge.sharp);
    });

    test('geometry issues are reported', () {
      expect(orificeIssue(0.05, 0.1), isNull);
      expect(orificeIssue(0.1, 0.1), 'bore');
      expect(orificeIssue(0.05, 0.1, d2: 0.04), 'down');
      expect(orificeIssue(0.05, 0.1, edge: OrificeEdge.round), 'dim');
      expect(orificeIssue(0.05, 0.1, edge: OrificeEdge.round, dim: 0.025), isNull);
      expect(orificeIssue(0.05, 0.1, edge: OrificeEdge.round, dim: 0.026), 'mouth');
      expect(orificeIssue(0.05, 0.1, edge: OrificeEdge.bevel, dim: 0.01, psi: 90), 'angle');
      expect(orificeIssue(0.05, 0.1, edge: OrificeEdge.bevel, dim: 0.026, psi: 45), 'mouth');
      expect(orificeIssue(0.05, 0.1, edge: OrificeEdge.bevel, dim: 0.06, psi: 5), 'deep');
      expect(orificeIssue(0.05, 0.1, edge: OrificeEdge.thick, dim: 0.071), 'long');
      for (final c in ['bore', 'down', 'dim', 'angle', 'mouth', 'deep', 'long']) {
        expect(orificeIssueText(c), isNotNull);
      }
    });

    test('sizing works for every edge type and the solver confirms the drop', () async {
      const diam = 0.1, q = 0.01, dp = 0.5e5;
      final net = Network(nodes: [
        NetNode(id: 'R', kind: NodeKind.reservoir, elev: 60),
        NetNode(id: 'J', x: 100, demands: [NetDemand(q)]),
      ], links: [
        NetLink(id: 'P', from: 'R', to: 'J', length: 100, diam: diam, rough: 0.05e-3),
      ]);
      final sizes = <String, double>{};
      for (final (edge, dim) in [
        (OrificeEdge.sharp, 0.0),
        (OrificeEdge.round, 0.004),
        (OrificeEdge.bevel, 0.004),
        (OrificeEdge.thick, 0.03),
      ]) {
        final s = sizeOrifice(diam: diam, q: q, dp: dp, rho: net.fluid.rho, edge: edge, dim: dim)!;
        sizes[edge] = s.d0;
        expect(orificeK(s.d0, diam, edge: edge, dim: dim), closeTo(s.kReq, 1e-9 * s.kReq), reason: edge);
        final c = await verifyOrifice(net, 'P', s.d0, q, edge: edge, dim: dim);
        expect(c.error, isNull, reason: c.error);
        expect(rel(c.dpAfter, dp), lessThan(1e-6), reason: edge);
        expect(net.links.single.fittings, isEmpty); // model değişmez
        // motorun gerçekten kaybettiği: orifisli − orifissiz boru
        final w = net.copy();
        w.links.single.fittings = [NetFitting(kind: 'orifice', value: s.d0, edge: edge, edgeDim: dim)];
        final a = (await solve(w)).links['P']!.headloss.first, b = (await solve(net)).links['P']!.headloss.first;
        expect(rel((a - b) * net.fluid.rho * gStd, dp * engineG), lessThan(1e-4), reason: edge);
      }
      // aynı kayıp için kaybı az olan kenar daha küçük delik ister
      expect(sizes[OrificeEdge.round]!, lessThan(sizes[OrificeEdge.bevel]!));
      expect(sizes[OrificeEdge.bevel]!, lessThan(sizes[OrificeEdge.sharp]!));
      expect(sizes[OrificeEdge.thick]!, lessThan(sizes[OrificeEdge.sharp]!));
      // sığmayan kenar ya da eksik ölçü: sonuç yok
      expect(sizeOrifice(diam: diam, q: q, dp: dp, rho: 1000, edge: OrificeEdge.round, dim: 0.05), isNull);
      expect(sizeOrifice(diam: diam, q: q, dp: dp, rho: 1000, edge: OrificeEdge.thick), isNull);
    }, timeout: long);
  });
}

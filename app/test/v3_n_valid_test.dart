// v3: yeniden kurulan doğrulama vakaları (ag-sivi-37, -38, -51), gerçek motorla
// (flutter test → Node çalıştırıcı; n_sim_test ile aynı yol).
//
// Toleranslar vakalar çalıştırılmadan önce, n_sim_test'teki ilkeyle sabitlendi:
//  * türbülanslı boru kaybı: %2 (motorun Swamee-Jain yaklaşımı |Δf| ≲ %1, iç g = 32.2 ft/s²,
//    yayımlanan değerler 3-4 anlamlı basamak). Karşılaştırma "sw" sütunuyla; yayımlanan
//    değerden sapma ayrıca yazdırılır (bilgi).
//  * orifis k0: |Δ| ≤ 0.005 (yayımlanan 2 ondalık yuvarlama) + %0.5 (motorun g'si %0.08,
//    iki çalıştırmanın farkı). k0 iki çalıştırmanın düğüm yükü farkından bulunur; boru
//    sürtünmesi aynı debide aynı olduğundan farkta yok olur.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_results.dart';
import 'package:walc/modules/network/net_run.dart';

import 'n_util.dart';

const ft = 0.3048, inch = 0.0254, psi = 6894.757293168, lbft3 = 16.01846337, cfs = 0.028316846592;
const long = Timeout(Duration(minutes: 3));

Future<NetResults> solve(Network n) async {
  final r = await mustRun(await runNetwork(n));
  expect(r.results!.ok, isTrue, reason: r.results!.messages.join('; '));
  return r.results!;
}

Network line({required double d, required double len, required double eps, required double q, required NetFluid fluid,
        List<NetFitting>? fittings, double h0 = 1000}) =>
    Network(fluid: fluid, nodes: [
      NetNode(id: 'R1', kind: NodeKind.reservoir, elev: h0),
      NetNode(id: 'J1', x: 100, elev: 0, demands: [NetDemand(q)]),
    ], links: [
      NetLink(id: 'P1', from: 'R1', to: 'J1', length: len, diam: d, rough: eps, fittings: fittings),
    ]);

void report(String what, double got, double sw, double pub) {
  // ignore: avoid_print
  print('  $what: got ${got.toStringAsPrecision(5)}  sw $sw (dev ${(rel(got, sw) * 100).toStringAsFixed(2)} %)'
      '  pub $pub (dev ${(rel(got, pub) * 100).toStringAsFixed(2)} %)');
}

void main() {
  test('ag-sivi-37 compressed air 7 bar g, 15 °C, Sch 40 steel, 100 m (incompressible solver)', () async {
    // ρ, μ: 7 bar g / 15 °C hava (ag-gaz-25 ile aynı koşul); ε = 0.046 mm (çelik)
    const rho = 9.685785, mu = 0.018069e-3;
    final fluid = NetFluid(name: 'Air', rho: rho, nu: mu / rho);
    // (anma, iç çap mm, sıkıştırılmış debi m³/dk, sw bar, yayımlanan bar)
    const cases = [
      ('1"', 26.64, 0.101, 0.0436, 0.044),
      ('1 1/2"', 40.89, 1.264, 0.6391, 0.640),
      ('2"', 52.50, 2.528, 0.6854, 0.685),
      ('2 1/2"', 62.71, 4.046, 0.6900, 0.682),
      ('3"', 77.93, 3.793, 0.1979, 0.197),
    ];
    for (final (nom, id, qm, sw, pub) in cases) {
      final r = await solve(line(d: id / 1000, len: 100, eps: 0.046e-3, q: qm / 60, fluid: fluid));
      final dpBar = r.links['P1']!.headloss.first * rho * gStd / 1e5;
      report('Δp $nom bar', dpBar, sw, pub);
      expect(rel(dpBar, sw), lessThanOrEqualTo(0.02), reason: '$nom: $dpBar vs $sw');
    }
  }, timeout: long);

  test('ag-sivi-38 compressed air 100 psig, 60 °F, Sch 40 steel, 100 ft (incompressible solver)', () async {
    const rho = 0.595574 * lbft3, mu = 0.018095e-3;
    final fluid = NetFluid(name: 'Air', rho: rho, nu: mu / rho);
    const eps = 0.001811 * inch;
    // (anma, iç çap in, sıkıştırılmış debi ft³/dk, sw psi, yayımlanan psi)
    const cases = [
      ('4"', 4.026, 83.3, 0.0857, 0.086),
      ('6"', 6.065, 1794.0, 4.2741, 4.21),
      ('8"', 7.981, 2051.0, 1.3460, 1.33),
      ('10"', 10.02, 3076.0, 0.9276, 0.918),
      ('12"', 11.938, 3588.0, 0.5099, 0.505),
    ];
    for (final (nom, id, qcfm, sw, pub) in cases) {
      final r = await solve(line(d: id * inch, len: 100 * ft, eps: eps, q: qcfm * cfs / 60, fluid: fluid));
      final dpPsi = r.links['P1']!.headloss.first * rho * gStd / psi;
      report('Δp $nom psi', dpPsi, sw, pub);
      expect(rel(dpPsi, sw), lessThanOrEqualTo(0.02), reason: '$nom: $dpPsi vs $sw');
    }
  }, timeout: long);

  test('ag-sivi-51 sharp-edged orifice k0 (orifice velocity) from two solver runs', () async {
    const d = 4.026 * inch, eps = 1881e-6 * inch, q = 0.4 * cfs;
    final fluid = NetFluid(name: 'Water 68 °F', rho: 998.2, nu: 1.004e-6);
    final base = await solve(line(d: d, len: 10, eps: eps, q: q, fluid: fluid, h0: 1e4));
    final h0 = base.nodeValue('J1', 'head', 0);
    // (β, yayımlanan k0)
    const cases = [
      (0.1, 2.77), (0.2, 2.67), (0.3, 2.49), (0.4, 2.24), (0.5, 1.92),
      (0.6, 1.53), (0.7, 1.09), (0.8, 0.63), (0.9, 0.22),
    ];
    for (final (b, pub) in cases) {
      final d0 = b * d;
      final r = await solve(line(
          d: d, len: 10, eps: eps, q: q, fluid: fluid, h0: 1e4, fittings: [NetFitting(kind: 'orifice', value: d0)]));
      final dh = h0 - r.nodeValue('J1', 'head', 0);
      final v0 = q / (math.pi * d0 * d0 / 4);
      final k0 = dh * 2 * gStd / (v0 * v0);
      // ignore: avoid_print
      print('  k0 β=$b: got ${k0.toStringAsFixed(4)} pub $pub dev ${(k0 - pub).toStringAsFixed(4)} '
          '(${(rel(k0, pub) * 100).toStringAsFixed(2)} %)');
      expect((k0 - pub).abs(), lessThanOrEqualTo(0.005 + 0.005 * pub), reason: 'β=$b: $k0 vs $pub');
    }
  }, timeout: long);
}

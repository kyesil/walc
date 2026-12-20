// Ağ modeli: JSON, düzenleme işlemleri, eşdeğer K dönüşümleri (saf Dart, motor yok).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_samples.dart';

Network _line() => Network(nodes: [
      NetNode(id: 'R1', kind: NodeKind.reservoir, x: 0, y: 0, elev: 50, level: 2),
      NetNode(id: 'J1', x: 100, y: 0, elev: 10),
      NetNode(id: 'J2', x: 200, y: 0, elev: 20, demands: [NetDemand(0.01)]),
    ], links: [
      NetLink(id: 'P1', from: 'R1', to: 'J1', length: 120, diam: 0.15, fittings: [NetFitting(value: 0.5)]),
      NetLink(id: 'P2', from: 'J1', to: 'J2', length: 100, diam: 0.1),
    ]);

void main() {
  test('N-MODEL-01 JSON round trip of every sample is lossless', () {
    for (final s in netSamples) {
      final a = s.build();
      final b = Network.fromJson(a.toJson());
      expect(b.toJson(), a.toJson(), reason: s.id);
    }
  });

  test('N-MODEL-02 Project.ext storage', () {
    final ext = <String, dynamic>{};
    _line().writeExt(ext);
    final n = Network.fromExt(ext);
    expect(n.nodes.length, 3);
    expect(n.link('P1')!.fittings.single.value, 0.5);
    expect(Network.fromExt({}).nodes, isEmpty);
  });

  test('N-MODEL-03 fixed head F05-4: H = z + level + p/(ρg)', () {
    final r = NetNode(id: 'R', kind: NodeKind.reservoir, elev: 10, level: 2, pSurf: 1e5);
    expect(r.fixedHead(1000), closeTo(12 + 1e5 / (1000 * gStd), 1e-9));
    final e = NetNode(id: 'E', kind: NodeKind.pnode, elev: 5, pSurf: 2e5);
    expect(e.fixedHead(998.2), closeTo(5 + 2e5 / (998.2 * gStd), 1e-9));
  });

  test('N-MODEL-04 split pipe (AG-210) keeps total length and fittings on first piece', () {
    final n = _line();
    final m = n.splitPipe('P1', 30, 5)!;
    expect(m.isJunction, isTrue);
    final p1 = n.link('P1')!;
    final p3 = n.links.firstWhere((l) => l.from == m.id);
    expect(p1.to, m.id);
    expect(p3.to, 'J1');
    expect(p1.length + p3.length, closeTo(120, 1e-9));
    expect(p1.length, closeTo(36, 1e-9)); // 30 % of 120
    expect(p1.fittings, hasLength(1));
    expect(p3.fittings, isEmpty);
    expect(p3.diam, 0.15);
  });

  test('N-MODEL-05 insert pump/valve on a pipe, merge nodes, rename', () {
    final n = _line();
    final pu = n.insertOnPipe('P2', LinkKind.pump)!;
    expect(pu.isPump, isTrue);
    expect(pu.from, 'J1');
    expect(n.link('P2')!.from, pu.to);
    final v = n.insertOnPipe('P2', LinkKind.valve, atStart: false, vtype: ValveType.prv)!;
    expect(v.to, 'J2');
    expect(v.vtype, 'PRV');
    expect(v.status, 'active');
    expect(n.renameNode('J2', 'END'), isTrue);
    expect(v.to, 'END');
    expect(n.renameNode('END', 'J1'), isFalse); // çakışma
    expect(n.renameNode('END', 'a b'), isFalse); // geçersiz
    final before = n.links.length;
    n.mergeNodes('J1', pu.to); // pompa J1–ara düğüm arasında: silinir
    expect(n.links.length, before - 1);
    expect(n.link('P2')!.from, 'J1');
  });

  test('N-MODEL-06 duplicate and mirror', () {
    final n = _line();
    final map = n.duplicate({'J1', 'J2'}, 0, -50);
    expect(map.length, 2);
    expect(n.nodes.length, 5);
    expect(n.links.length, 3); // yalnız J1–J2 borusu kopyalanır
    n.mirror({'J1', 'J2'});
    expect(n.node('J1')!.x, 200);
    expect(n.node('J2')!.x, 100);
    expect(n.components().length, 2);
  });

  test('N-MODEL-07 F04-14 Kv↔K and Cv; F04-18 orifice; F04-16 sprinkler K', () {
    const d = 0.1;
    final k = kFromKv(100, d);
    expect(kvFromK(k, d), closeTo(100, 1e-9));
    // ΔP = (Q/Kv)² bar ile K·ρv²/2 aynı kaybı vermeli (ρ = 1000)
    const q = 20 / 3600; // m³/s
    final a = math.pi * d * d / 4, v = q / a;
    final dpK = k * 1000 * v * v / 2;
    final dpKv = math.pow(20 / 100, 2) * 1e5;
    expect(dpK / dpKv, closeTo(1, 1e-3));
    expect(NetFitting(kind: 'cv', value: 100 / 0.86497767).kFor(d), closeTo(k, 1e-6));
    // orifis β = 0.5: elle hesap K₀ = 1.918 → K = K₀/β⁴ ≈ 30.69
    expect(orificeSharpK(0.05, 0.1), closeTo(30.69, 0.05));
    expect(orificeSharpK(0.1, 0.1), 0);
    // K80 (L/dk/√bar) 1 bar'da 80 L/dk
    expect(sprinklerKToSi(80) * math.sqrt(1e5), closeTo(80 / 60000, 1e-12));
    expect(sprinklerKFromSi(sprinklerKToSi(115)), closeTo(115, 1e-9));
  });

  test('N-MODEL-08 total K sums enabled fittings × count', () {
    final l = NetLink(id: 'P', from: 'a', to: 'b', diam: 0.1, minorK: 1, fittings: [
      NetFitting(value: 0.3, n: 4),
      NetFitting(value: 5, on: false),
    ]);
    expect(l.totalK, closeTo(2.2, 1e-12));
  });

  test('N-MODEL-09 id helpers and roughness estimates', () {
    final n = _line();
    expect(n.nextId('J'), 'J3');
    expect(n.nextId('P'), 'P3');
    expect(isValidNetId('J 1'), isFalse);
    expect(isValidNetId('J;1'), isFalse);
    expect(isValidNetId('x' * 32), isFalse);
    expect(sanitizeNetId('a b;c').contains(' '), isFalse);
    expect(hwFromEps(0.0015e-3), greaterThanOrEqualTo(140));
    expect(hwFromEps(1e-3), lessThan(110));
    expect(manningFromEps(0.045e-3), greaterThanOrEqualTo(0.009));
  });
}

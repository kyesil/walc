// v3 ağ modülü, gerçek motorla (flutter test → Node çalıştırıcı, n_* testleriyle aynı):
// ters akış çevirme, EGL profili, yerel atmosfer / basınç referansı, orifis doğrulaması,
// sonuçlu xlsx sayfaları.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/modules/network/net_editor.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_orifice.dart';
import 'package:walc/modules/network/net_profile.dart';
import 'package:walc/modules/network/net_report.dart';
import 'package:walc/modules/network/net_results.dart';
import 'package:walc/modules/network/net_run.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/network/net_xlsx.dart';
import 'package:walc/ui/common.dart';

import 'n_util.dart';

const long = Timeout(Duration(minutes: 3));

Future<NetResults> solve(Network n, {double pAtm = pAtmStd}) async {
  final r = await mustRun(await runNetwork(n, pAtm: pAtm));
  expect(r.results!.ok, isTrue, reason: r.results!.messages.join('; '));
  return r.results!;
}

/// R1 (100 m) ─P1→ J1 ←P2─ R2 (120 m); P1 çizim yönünün tersine akar.
Network backflow() => Network(nodes: [
      NetNode(id: 'R1', kind: NodeKind.reservoir, elev: 100),
      NetNode(id: 'J1', x: 100, elev: 50, demands: [NetDemand(0.002)]),
      NetNode(id: 'R2', kind: NodeKind.reservoir, x: 200, elev: 120),
    ], links: [
      NetLink(id: 'P1', from: 'R1', to: 'J1', length: 300, diam: 0.1, rough: 0.05e-3, minorK: 1, minorKEnd: 3),
      NetLink(id: 'P2', from: 'R2', to: 'J1', length: 200, diam: 0.1, rough: 0.05e-3),
    ]);

void main() {
  test('V3-N-FLIP flip reversed pipes keeps the run valid and matches a fresh run', () async {
    final ed = NetEditor(backflow());
    await ed.solve();
    expect(ed.run?.results?.ok, isTrue);
    expect(ed.reversedPipes, ['P1']);
    expect(ed.issues.any((i) => i.code == 'reversed' && i.ref == 'P1'), isTrue);
    final q = ed.run!.results!.linkValue('P1', 'flow', 0);
    final pJ = ed.run!.results!.nodeValue('J1', 'pressure', 0);
    expect(q, lessThan(0));

    ed.flipLinks(['P1']);
    final l = ed.net.link('P1')!;
    expect((l.from, l.to), ('J1', 'R1'));
    expect((l.minorK, l.minorKEnd), (3.0, 1.0)); // kayıplar aynı fiziksel uçta
    expect(ed.stale, isFalse);
    expect(ed.reversedPipes, isEmpty);
    expect(ed.issues.any((i) => i.code == 'reversed' && i.ref == 'P1'), isFalse);
    final patched = ed.run!.results!.linkValue('P1', 'flow', 0);
    expect(patched, closeTo(-q, 1e-12));

    // aynı model sıfırdan çözülünce aynı sonuç (yön hidrolik çözümü değiştirmez)
    final fresh = await solve(ed.net.copy());
    // ignore: avoid_print
    print('  flip: patched Q ${patched.toStringAsPrecision(6)} fresh ${fresh.linkValue('P1', 'flow', 0).toStringAsPrecision(6)}');
    expect(rel(fresh.linkValue('P1', 'flow', 0), patched), lessThan(1e-6));
    expect(rel(fresh.nodeValue('J1', 'pressure', 0), pJ), lessThan(1e-6));

    ed.undo();
    expect(ed.net.link('P1')!.from, 'R1');
    expect(ed.stale, isTrue);
    ed.dispose();
  }, timeout: long);

  test('V3-N-EGL energy line = HGL + v²/2g on every pipe of the path', () async {
    final net = backflow();
    final r = await solve(net);
    final p = profileSeries(r, net, ['R1', 'J1', 'R2'], ['P1', 'P2'], 0);
    expect(p.hgl, hasLength(3));
    expect(p.egl, hasLength(4)); // her boru için iki nokta
    expect(p.ground.map((e) => e[1]), [100, 50, 120]);
    expect(p.hgl.map((e) => e[0]), [0, 300, 500]);
    for (final (i, id) in ['P1', 'P2'].indexed) {
      final v = r.linkValue(id, 'flow', 0).abs() / (math.pi * 0.01 / 4);
      final hv = v * v / (2 * gStd);
      expect(p.egl[2 * i][1] - p.hgl[i][1], closeTo(hv, 1e-9));
      expect(p.egl[2 * i + 1][1] - p.hgl[i + 1][1], closeTo(hv, 1e-9));
      expect(rel(v, r.linkValue(id, 'velocity', 0)), lessThan(1e-3)); // motorun hızıyla tutarlı
    }
  }, timeout: long);

  test('V3-N-PATM local atmosphere shifts NPSHa; displayed pressure follows the reference', () async {
    final std = await solve(pumpedTransfer());
    final low = await solve(pumpedTransfer(), pAtm: 90000);
    expect(low.pAtm, 90000);
    final a = std.pumpRows(0).first['npsha'] as double, b = low.pumpRows(0).first['npsha'] as double;
    final rho = pumpedTransfer().fluid.rho;
    expect(a - b, closeTo((pAtmStd - 90000) / (rho * gStd), 1e-6));

    final node = std.nodeRows(0).firstWhere((x) => (x['pressure'] as double) > 1000);
    final p = node['pressure'] as double;
    final gauge = AppSettings(units: {'pressure': 'Pa'});
    final absS = AppSettings(units: {'pressure': 'Pa'}, gaugePressure: false, atmPa: 90000);
    final col = NetTables.nodes.firstWhere((c) => c.key == 'pressure');
    const t = T(false);
    expect(columnHeader(t, gauge, col), contains('(g)'));
    expect(columnHeader(t, absS, col), contains('(a)'));
    String num(String s) => s.replaceAll(RegExp(r'[^0-9.\-]'), '');
    expect(double.parse(num(cellText(t, gauge, col, p))), closeTo(p, 1));
    expect(double.parse(num(cellText(t, absS, col, p))), closeTo(p + 90000, 1));
    // fark sütunu referanssız
    final dp = NetTables.pipes.firstWhere((c) => c.key == 'dp');
    expect(columnHeader(t, absS, dp), isNot(contains('(a)')));
  }, timeout: long);

  test('V3-N-ORIFICE one verification run: the solver sees the sized orifice drop', () async {
    const q = 0.01, d = 0.1;
    Network line() => Network(nodes: [
          NetNode(id: 'R1', kind: NodeKind.reservoir, elev: 100),
          NetNode(id: 'J1', x: 100, elev: 0, demands: [NetDemand(q)]),
        ], links: [
          NetLink(id: 'P1', from: 'R1', to: 'J1', length: 100, diam: d, rough: 0.05e-3),
        ]);
    final net = line();
    final base = await solve(net);
    const target = 0.4e5;
    final s = sizeOrifice(diam: d, q: base.linkValue('P1', 'flow', 0), dp: target, rho: net.fluid.rho)!;
    final ch = await verifyOrifice(net, 'P1', s.d0, q);
    expect(ch.error, isNull);
    expect(ch.qAfter, closeTo(q, 1e-9)); // sabit talep: debi değişmez
    expect(rel(ch.dpAfter, target), lessThan(1e-9));
    // motorun düğüm yükündeki ek düşüş = hedef / (ρg); motorun iç g = 32.2 ft/s² (%0.08)
    final withOrifice = net.copy();
    withOrifice.link('P1')!.fittings = [NetFitting(kind: 'orifice', value: s.d0)];
    final r2 = await solve(withOrifice);
    final dh = base.nodeValue('J1', 'head', 0) - r2.nodeValue('J1', 'head', 0);
    final want = target / (net.fluid.rho * gStd);
    // ignore: avoid_print
    print('  orifice: d0 ${(s.d0 * 1000).toStringAsFixed(2)} mm β ${s.beta.toStringAsFixed(4)} '
        'Δh ${dh.toStringAsPrecision(6)} m want ${want.toStringAsPrecision(6)} dev ${(rel(dh, want) * 100).toStringAsFixed(3)} %');
    expect(rel(dh, want), lessThan(0.002));
  }, timeout: long);

  test('V3-N-XLSX with results: result sheets first, numeric cells in display units', () async {
    final net = threeReservoirs();
    final r = await solve(net);
    final sheets = networkXlsxSheets(const T(false), AppSettings(units: {'pressure': 'kPa'}), net, r, 0);
    final names = sheets.map((s) => s.name).toList();
    expect(names.take(2), ['Pipes', 'Nodes']);
    expect(names, containsAll(['Input - Nodes', 'Input - Pipes']));
    final nodes = sheets[1];
    final pi = nodes.rows.first.indexWhere((h) => '$h'.startsWith('Pressure'));
    expect('${nodes.rows.first[pi]}', contains('kPa'));
    final j = nodes.rows.indexWhere((row) => row.first == 'J1');
    expect(nodes.rows[j][pi], isA<num>());
    expect(nodes.rows[j][pi] as num, closeTo(r.nodeValue('J1', 'pressure', 0) / 1000, 1e-6));
  }, timeout: long);
}

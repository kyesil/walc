// Te'nin iki kolundan devam eden hatlar: elle hesap, EPANET karşılaştırması, kritik hat,
// kayıt, danışman, rapor, çizim ve düzenleme.
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/advisor.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/profile.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_run.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/friction_units.dart';
import 'package:walc/ui/iso_view.dart';
import 'package:walc/ui/report_page.dart';

import 'n_util.dart';

PipeSpec _d(double mm) => PipeSpec('custom', '', customId: mm, customRough: 0.1);

/// 36 m³/h; te'den sonra ana hat düz (24 m³/h), kol yukarı (12 m³/h).
Project _y({double up = 0, double branch = 20, double side = 12 / 3600}) => Project(
      flow: 36,
      startSpec: _d(100),
      p2Bar: 1,
      els: [
        El('pipe', len: 30),
        El('tee', kind: 'run', to: '+y', spec: _d(60), draw: side, side: [
          El('pipe', len: branch),
          if (up > 0) El('elbow', kind: 'lr', to: '+z'),
          if (up > 0) El('pipe', len: up),
        ]),
        El('pipe', len: 40),
      ],
    );

/// Darcy-Weisbach, el ile.
double _dw(double q, double dMm, double len) {
  final d = dMm / 1000, v = q / (math.pi * d * d / 4);
  final re = v * d / 1.0e-6;
  var f = 0.02;
  for (var i = 0; i < 60; i++) {
    f = 1 / math.pow(-2 * math.log(0.1 / dMm / 3.7 + 2.51 / (re * math.sqrt(f))) / math.ln10, 2);
  }
  return f * len / d * v * v / (2 * 9.80665);
}

Project _custom(Project p) => p
  ..fluid = 'custom'
  ..customRho = 1000
  ..customNu = 1e-6;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('kol debileri ve kayıplar elle hesapla aynı', () {
    final r = calculate(_custom(_y()));
    expect(r.lines, hasLength(2));
    final main = r.lines[0], br = r.lines[1];
    expect(main.qOut * 3600, closeTo(24, 1e-9));
    expect(br.qOut * 3600, closeTo(12, 1e-9));
    expect(br.qIn + main.qOut, closeTo(r.q, 1e-15));
    expect(main.rows[0].hf, closeTo(_dw(0.01, 100, 30), 1e-9));
    expect(main.rows[2].hf, closeTo(_dw(24 / 3600, 100, 40), 1e-9));
    expect(br.rows.single.hf, closeTo(_dw(12 / 3600, 60, 20), 1e-9));
    // te kaybı: düz 20·fT, branş 60·fT + ani daralma
    final hv = math.pow(r.rows[0].v, 2) / (2 * gravity);
    expect(main.rows[1].hf, closeTo(20 * fT(100) * hv, 1e-12));
    final v60 = (0.01) / (math.pi * 0.06 * 0.06 / 4);
    expect(br.teeRow!.hf,
        closeTo(60 * fT(100) * hv + reducerK(100, 60, theta: 180) * v60 * v60 / (2 * gravity), 1e-9));
    expect(br.hLoss, closeTo(main.rows[0].hf + br.teeRow!.hf + br.rows.single.hf, 1e-12));
  });

  test('kritik hat: en çok basma yüksekliği isteyen uç; uç basınçları enerji denklemine uyar', () {
    final p = _y(up: 15);
    final r = calculate(p);
    expect(r.critical, 1);
    expect(r.hStatic, closeTo(15, 1e-9));
    expect(r.hLoss, closeTo(r.lines[1].hLoss, 1e-12));
    expect(lossProfile(r).fold(0.0, (a, s) => a + s.hInterval), closeTo(r.hLoss, 1e-9));
    final ends = endPressures(r, pumpHead: r.hTotal);
    double v2(LineRun l) => l.vOut * l.vOut / (2 * gravity);
    final v0 = math.pow(r.rows.first.v, 2) / (2 * gravity);
    // kritik uçta istenen basınç (hız yüksekliği farkı kadar oynar), diğer uçta fazlası var
    expect(ends[1], closeTo(1 - r.rho * gravity * (v2(r.lines[1]) - v0) / 1e5, 1e-9));
    expect(ends[0], greaterThan(ends[1]));
    // debi sıfırken de aynı uç: sistem eğrisi statik yükseklikten başlar
    expect(systemCurve(p).first.$2, closeTo(15 + r.hPressure, 1e-9));
    // rowPressures bütün satırlar için
    expect(rowPressures(r, pumpHead: r.hTotal), hasLength(r.rows.length));
  });

  test('akışı olmayan kol kritik olamaz, uyarı verir', () {
    final p = _y(up: 50, side: 0);
    final r = calculate(p);
    expect(r.critical, 0);
    expect(r.lines[1].ownLoss, 0);
    expect(warnings(const T(true), p, r).join(), contains('Kol 1: uç debisi girilmedi'));
  });

  test('iç içe te: debi toplanır, kayıt ve kopya korunur', () {
    final p = _y();
    p.els[1].side.addAll([
      El('tee', kind: 'branch', to: '+z', draw: 4 / 3600, side: [El('pipe', len: 5)]),
      El('pipe', len: 3),
    ]);
    final r = calculate(p);
    expect(r.lines, hasLength(3));
    expect(r.lines[1].qIn * 3600, closeTo(16, 1e-9)); // 12 uçta + 4 alt kol
    expect(r.lines[1].qOut * 3600, closeTo(12, 1e-9));
    expect(r.lines[2].qOut * 3600, closeTo(4, 1e-9));
    expect(r.lines.fold(0.0, (a, l) => a + l.qOut), closeTo(r.q, 1e-15));
    expect(r.pathOf(2).map((e) => e.$1), [0, 1, 3, 4, 6]);
    final q = Project()..applyData(p.dataJson());
    expect(calculate(q).lines[2].hLoss, closeTo(r.lines[2].hLoss, 1e-12));
    final ids = p.allEls.map((e) => e.id).toSet();
    expect(ids, hasLength(7));
    expect(walkEls([p.els[1].copy()]).any((e) => ids.contains(e.id)), isFalse);
    expect(p.locate(p.els[1].side.last.id)!.$2, 2);
    expect(rowNo(const T(true), r, 6), 'K2.1');
  });

  test('kollara verilen debi hattı aşarsa uyarı ve sıfırın altına inmez', () {
    final p = _y(side: 50 / 3600);
    final r = calculate(p);
    expect(r.lines[0].qOut, 0);
    expect(r.lines[1].qOut, closeTo(r.q, 1e-15));
    expect(warnings(const T(true), p, r).join(), contains('hattaki debiden büyük'));
  });

  test('EPANET ile aynı: kollu hattın uç basma yükseklikleri', () async {
    final p = _custom(_y());
    final r = calculate(p);
    NetLink pipe(String id, String a, String b, double len, double d, double q, double hm) {
      final v = q / (math.pi * d * d / 4);
      return NetLink(id: id, from: a, to: b, length: len, diam: d, rough: 1e-4, minorK: hm * 2 * gravity / (v * v));
    }

    final n = Network(fluid: NetFluid(rho: 1000, nu: 1e-6), nodes: [
      NetNode(id: 'R', kind: NodeKind.reservoir, elev: 100),
      NetNode(id: 'T', x: 1, elev: 0),
      NetNode(id: 'M', x: 2, elev: 0, demands: [NetDemand(24 / 3600)]),
      NetNode(id: 'B', x: 1, y: 1, elev: 0, demands: [NetDemand(12 / 3600)]),
    ], links: [
      pipe('P1', 'R', 'T', 30, 0.1, 0.01, 0),
      pipe('P2', 'T', 'M', 40, 0.1, 24 / 3600, r.rows[1].hf),
      pipe('P3', 'T', 'B', 20, 0.06, 12 / 3600, r.lines[1].teeRow!.hf),
    ]);
    final res = (await mustRun(await runNetwork(n))).results!;
    for (final (id, l) in [('M', r.lines[0]), ('B', r.lines[1])]) {
      final loss = 100 - res.nodeValue(id, 'head', 0);
      expect((loss - l.hLoss).abs() / l.hLoss, lessThan(0.02), reason: '$id: $loss / ${l.hLoss}');
    }
  });

  test('danışman kol içindeki elemanı bulur ve değiştirir', () {
    final p = _y(branch: 60, side: 14 / 3600)
      ..els[1].spec = PipeSpec('steel_sch40', 'DN40');
    p.els[1].side.addAll([El('fit', fit: 'globe'), El('elbow', kind: 'std', to: '+z'), El('pipe', len: 2)]);
    final r = calculate(p);
    expect(r.critical, 1);
    final list = advise(p, r);
    expect(list, isNotEmpty);
    for (final a in list) {
      final c = cloneProject(p);
      a.apply(c);
      expect(calculate(c).hTotal, closeTo(a.hmAfter, 1e-9), reason: a.key);
      expect(a.gain, greaterThan(0));
    }
    expect(list.any((a) => a.kind == AdviceKind.upsizeRun && a.from == 'DN40'), isTrue);
  });

  test('rapor tabloları kolları içerir; pdf ve xlsx üretilir', () async {
    final p = _y(up: 15)..name = 'Kollu';
    final r = calculate(p);
    const t = T(true);
    final s = AppSettings();
    final rows = breakdownRows(t, r, FrictionUnits.of(s, p));
    expect(rows.map((e) => e.no), ['1', '2', '3', 'K1.0', 'K1.1', 'K1.2', 'K1.3']);
    expect(rows.where((e) => e.onPath).fold(0.0, (a, e) => a + e.row.hf), closeTo(r.hLoss, 1e-12));
    final sheets = buildReportSheets(t, s, p, r, lossProfile(r));
    expect(sheets.map((e) => e.name), contains('Kollar'));
    expect((await buildPdf(t, p, r, null)).length, greaterThan(1000));
  });

  test('çizim: kol te merkezinden başlar, boş ağza dokunma kolu seçer', () {
    final p = _y();
    const t = T(true);
    final l = layoutIso(calculate(p), const Size(600, 400), t);
    expect(l.segs[3].a, l.segs[1].a);
    expect(l.segs[3].prev, 1);
    expect(l.segs[1].stub, isNull);
    expect(l.ends, hasLength(2));
    p.els[1].side.clear();
    final l2 = layoutIso(calculate(p), const Size(600, 400), t);
    expect(l2.hit(l2.segs[1].stub!), (id: p.els[1].id, side: true));
    expect(l2.hit(l2.segs[1].a), (id: p.els[1].id, side: false));
  });
}

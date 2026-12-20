// v4: kalan ag-sivi-* doğrulama vakaları (iç liste, depoda yok), gerçek motorla.
//
// KURAL (v3_s_validation_test ile aynı):
//  * "Geçti" yalnız sonuç, referansın yazıldığı son basamağın yarım birimi içindeyse (ya da 32'de
//    yazılı girdilerin yuvarlama zarfındaysa) söylenir. Tolerans vakayı geçirmek için seçilmez.
//  * Bandın dışında kalan her karşılaştırma BİLİNEN SAPMA'dır: test değerin bandın DIŞINDA olduğunu ve
//    ölçülen işaretli sapmayı (±0,001 puan) kilitler; geçti sayılmaz.
//  * Kurulamayan vakalar `skip` ile ve nedeniyle listelenir.
// Sapmaların ortak nedeni: motor Colebrook yerine Swamee-Jain (|Δf| ≲ %1) ve yerel kayıpta yuvarlanmış
// 0.02517 sabitini (standart g'ye göre %-0,094) kullanır.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_results.dart';
import 'package:walc/modules/network/net_run.dart';

import 'n_util.dart';
import 'v4_n_orifice_data.dart';

const ft = 0.3048, inch = 0.0254, psi = 6894.757293168, lbft3 = 16.01846337, cfs = 0.028316846592;
const gpm = 3.785411784e-3 / 60, bbl = 0.158987294928, lb = 0.45359237, hp = 745.6998715822702;
const long = Timeout(Duration(minutes: 5));

Future<NetResults> solve(Network n) async {
  final r = await mustRun(await runNetwork(n));
  expect(r.results!.ok, isTrue, reason: r.results!.messages.join('; '));
  return r.results!;
}

/// Bir vakanın karşılaştırmaları; hepsi yazdırılır, uyuşmayanlar sonda topluca raporlanır.
class Case {
  Case(this.id);
  final String id;
  final _bad = <String>[];

  /// [ref] (yarım birim [half]) ile karşılaştırma. [dev] null: bandın içinde olmalı; sayı: bilinen
  /// sapma (%), bandın dışında olmalı.
  void check(String what, double v, double ref, double half, [double? dev]) {
    final d = (v - ref) / ref * 100;
    final inside = (v - ref).abs() <= half * (1 + 1e-9);
    // ignore: avoid_print
    print('  $id $what: ${v.toStringAsPrecision(7)} ref $ref sapma ${d.toStringAsFixed(4)} % '
        '${inside ? 'GEÇTİ' : 'BİLİNEN SAPMA'}');
    final ok = dev == null ? inside : !inside && (d - dev).abs() <= 0.001;
    if (!ok) _bad.add('$what: $v ~ $ref, sapma ${d.toStringAsFixed(4)} %, kayıt ${dev ?? 'geçti'}');
  }

  void done() => expect(_bad, isEmpty, reason: _bad.join('\n'));
}

NetFluid fluid(double rho, double mu) => NetFluid(name: 'f', ref: '', rho: rho, nu: mu / rho);

NetFluid water(double c) {
  final w = Db.water.at(c);
  return fluid(w.rho, w.mu);
}

double fC(double f) => (f - 32) / 1.8;

/// Debisi verilen tek boru.
Future<Map<String, Object?>> flowPipe(
    {required double d,
    required double len,
    required double eps,
    required double q,
    required NetFluid f,
    double k = 0}) async {
  final r = await solve(Network(fluid: f, nodes: [
    NetNode(id: 'R', kind: NodeKind.reservoir, elev: 1000),
    NetNode(id: 'J', x: 100, demands: [NetDemand(q)]),
  ], links: [
    NetLink(id: 'P', from: 'R', to: 'J', length: len, diam: d, rough: eps, minorK: k),
  ]));
  return r.pipeRows(0).single;
}

/// İki sabit yük arasında [head] (m) ile akan tek boru.
Future<Map<String, Object?>> headPipe(
    {required double d,
    required double len,
    required double eps,
    required double head,
    required NetFluid f,
    double k = 0,
    double ke = 0}) async {
  final r = await solve(Network(fluid: f, nodes: [
    NetNode(id: 'R1', kind: NodeKind.reservoir, elev: head),
    NetNode(id: 'R2', kind: NodeKind.reservoir, x: 100),
  ], links: [
    NetLink(id: 'P', from: 'R1', to: 'R2', length: len, diam: d, rough: eps, minorK: k, minorKEnd: ke),
  ]));
  return r.pipeRows(0).single;
}

double n(Map<String, Object?> r, String k) => r[k]! as double;

void main() {
  group('tam kurulan vakalar', () {
    test('ag-sivi-30 water 80 °F, smooth 2 in, 50 gpm', () async {
      // ν kayıtta yok → uygulamanın su verisi; ε kayıtta yok → 0,0015 mm (plastik) varsayımı.
      final r = await flowPipe(d: 2 * inch, len: 70 * ft, eps: 0.0015e-3, q: 50 * gpm, f: water(fC(80)));
      Case('30')
        ..check('Re yazılım', n(r, 're'), 89702, 0.5, 2.4344)
        ..check('Re yayımlanan', n(r, 're'), 89600, 50, 2.5510)
        ..check('f yazılım', n(r, 'f'), 0.0189, 5e-5, -2.8895)
        ..check('f yayımlanan', n(r, 'f'), 0.0182, 5e-5, 0.8456)
        ..done();
    });

    test('ag-sivi-31 water 60 °F, 3 in Sch 40, 22 ft head, ΣK 5.26', () async {
      // ρ, μ kayıtta yok: 999,1 kg/m³ ve 1,12 cP (60 °F su) varsayıldı.
      final r = await headPipe(
          d: 3.068 * inch,
          len: 200 * ft,
          eps: 0.001811 * inch,
          head: 22 * ft,
          f: fluid(999.1, 1.12e-3),
          k: 4.26,
          ke: 1);
      Case('31')
        ..check('hız yazılım', n(r, 'velocity') / ft, 8.306, 5e-4, -0.1534)
        ..check('hız yayımlanan', n(r, 'velocity') / ft, 8.5, 0.05, -2.4322)
        ..check('debi yazılım', n(r, 'flow') / gpm, 191.40, 5e-3, -0.1595)
        ..check('debi yayımlanan', n(r, 'flow') / gpm, 196, 0.5, -2.5027)
        ..check('Re yazılım', n(r, 're'), 173200, 50, 1.4547)
        ..check('f yazılım', n(r, 'f'), 0.0195, 5e-5, 0.5630)
        ..check('f yayımlanan', n(r, 'f'), 0.018, 5e-4, 8.9433)
        ..done();
    });

    test('ag-sivi-32 light oil, laminar, same line (ν from the recorded Re and velocity)', () async {
      // Yağın ν'sü kayıtta yok: yazılımın v = 5,271 ft/s ve Re = 1096 çıktılarından; bu iki değerin
      // yuvarlama belirsizliği u ile ν·(1 ± u) çözülür ve referans zarfla karşılaştırılır.
      const d = 3.068 * inch, u = 0.5 / 1096 + 0.0005 / 5.271;
      const nu = 5.271 * ft * d / 1096;
      final env = [
        for (final s in [1 - u, 1.0, 1 + u])
          await headPipe(
              d: d,
              len: 200 * ft,
              eps: 0.001811 * inch,
              head: 22 * ft,
              f: fluid(880, 880 * nu * s),
              k: 4.26,
              ke: 1)
      ];
      void inEnv(String what, String k, double unit, double ref, double half, {required bool inside}) {
        final v = [for (final r in env) n(r, k) / unit];
        // ignore: avoid_print
        print('  32 $what zarf: ${v.reduce(math.min)} … ${v.reduce(math.max)} ref $ref '
            'sapma ${((v[1] - ref) / ref * 100).toStringAsFixed(4)} %');
        final ok = ref >= v.reduce(math.min) - half && ref <= v.reduce(math.max) + half;
        expect(ok, inside, reason: what);
      }

      // hız ve debi zarfın DIŞINDA (bilinen sapma, aşağıda kilitli); Re zarfın içinde: geçti
      inEnv('hız', 'velocity', ft, 5.271, 5e-4, inside: false);
      inEnv('debi', 'flow', gpm, 121.46, 5e-3, inside: false);
      inEnv('Re', 're', 1, 1096, 0.5, inside: true);
      final r = env[1];
      Case('32')
        ..check('hız yazılım', n(r, 'velocity') / ft, 5.271, 5e-4, 0.0980)
        ..check('debi yazılım', n(r, 'flow') / gpm, 121.46, 5e-3, 0.0942)
        ..check('f yazılım', n(r, 'f'), 0.0584, 5e-5, -0.1083)
        ..check('hız yayımlanan', n(r, 'velocity') / ft, 5.13, 5e-3, 2.8493)
        ..check('debi yayımlanan', n(r, 'flow') / gpm, 118, 0.5, 3.0291)
        ..check('Re yayımlanan', n(r, 're'), 1040, 5, 5.4879)
        ..check('f yayımlanan', n(r, 'f'), 0.062, 5e-4, -5.9085)
        ..done();
    });

    test('ag-sivi-33 heavy oil, laminar, 8 in, globe valve K 4.80', () async {
      final r = await flowPipe(
          d: 7.981 * inch,
          len: 200 * ft,
          eps: 0.001811 * inch,
          q: 600 * bbl / 3600,
          f: fluid(56.1 * lbft3, 0.47),
          k: 4.8);
      final dp = n(r, 'hl') * 56.1 * lbft3 * gStd / psi;
      Case('33')
        ..check('Δp yazılım', dp, 2.8675, 5e-5, -0.0831)
        ..check('Δp yayımlanan', dp, 2.85, 5e-3, 0.5305)
        ..check('Re', n(r, 're'), 318, 0.5)
        ..check('f yazılım', n(r, 'f'), 0.20112, 5e-6)
        ..check('f yayımlanan', n(r, 'f'), 0.20, 5e-3)
        ..done();
    });

    test('ag-sivi-39 air, isothermal, density at the mean pressure', () async {
      const mu = 0.0181e-3;
      final rho = 73.5 * psi / (287.05 * (fC(65) + 273.15)); // ideal gaz, ortalama basınç
      final r = await headPipe(
          d: 6 * inch, len: 550 * ft, eps: 1e-6 * inch, head: (82 - 65) * psi / (rho * gStd), f: fluid(rho, mu));
      Case('39')
        ..check('debi yazılım', n(r, 'flow') * rho / lb, 14.6701, 5e-5, 0.0563)
        ..check('debi yayımlanan', n(r, 'flow') * rho / lb, 14.5, 0.05, 1.2301)
        ..check('Re yazılım', n(r, 're'), 3071471, 0.5, 0.0556)
        ..check('Re yayımlanan', n(r, 're'), 3030000, 5000, 1.4250)
        ..check('f', n(r, 'f'), 0.0097, 5e-5)
        ..done();
    });

    test('ag-sivi-40 air, pressure drop at 0.6265 lb/s (density iterated at the mean pressure)', () async {
      // ε = 0,001853 in ve μ = 0,0185 cP aynı problemin gaz kaydından (ag-gaz-21).
      const mu = 0.0185e-3, p1 = 114.696 * psi;
      var dp = 0.0, rho = 0.0;
      late Map<String, Object?> r;
      for (var i = 0; i < 12; i++) {
        rho = (p1 - dp / 2) / (287.05 * (fC(80) + 273.15));
        r = await flowPipe(d: 2 * inch, len: 1000 * ft, eps: 0.001853 * inch, q: 0.6265 * lb / rho, f: fluid(rho, mu));
        final x = n(r, 'hl') * rho * gStd;
        final stop = (x - dp).abs() < 1e-6 * x;
        dp = x;
        if (stop) break;
      }
      Case('40')
        ..check('Δp yazılım', dp / psi, 20.3626, 5e-5, 1.4815)
        ..check('Δp yayımlanan', dp / psi, 20.52, 5e-3, 0.7031)
        ..check('f yazılım', n(r, 'f'), 0.01998, 5e-6, 1.1795)
        ..check('f yayımlanan', n(r, 'f'), 0.020, 5e-4)
        ..done();
    }, timeout: long);

    test('ag-sivi-41 carbon dioxide, rough 6 in pipe, 10 psi', () async {
      // ρ = 1,244 lb/ft³ ve μ = 0,0155 cP aynı problemin gaz kaydından (ag-gaz-27).
      const rho = 1.244 * lbft3;
      final r = await headPipe(
          d: 6 * inch, len: 120 * ft, eps: 0.024 * inch, head: 10 * psi / (rho * gStd), f: fluid(rho, 0.0155e-3));
      Case('41')
        ..check('debi yazılım', n(r, 'flow') * rho / lb, 25.5343, 5e-5, -0.0459)
        ..check('debi yayımlanan', n(r, 'flow') * rho / lb, 25.3, 0.05, 0.8798)
        ..check('Re yazılım', n(r, 're'), 6242864, 0.5, -0.0466)
        ..check('Re yayımlanan', n(r, 're'), 5e6, 5e5, 24.7991)
        ..check('f yazılım', n(r, 'f'), 0.0284, 5e-5)
        ..check('f yayımlanan', n(r, 'f'), 0.0285, 5e-5, -0.1780)
        ..done();
    });
  });

  group('kısmen kurulan vakalar', () {
    test('ag-sivi-03 system head at the recorded flow (pump curves missing)', () async {
      const q = 6685.23 * gpm;
      final r = await flowPipe(d: 18 * inch, len: 6000 * ft, eps: 0.015 * inch, q: q, f: water(15));
      final h = (1425 - 1350) + n(r, 'hl') / ft;
      Case('03')
        ..check('yük yazılım', h, 159.423, 5e-4, 0.2422)
        ..check('yük yayımlanan', h, 159.4, 0.05, 0.2566)
        ..check('f yazılım', n(r, 'f'), 0.01912, 5e-6, 0.5221)
        ..check('f yayımlanan', n(r, 'f'), 0.01917, 5e-6, 0.2599)
        ..done();
    });

    test('ag-sivi-29 velocities only (pipe lengths missing)', () async {
      final a = await flowPipe(d: 102.26e-3, len: 10, eps: 0.046e-3, q: 1.5 / 60, f: water(15));
      final b = await flowPipe(d: 128.19e-3, len: 10, eps: 0.046e-3, q: 1.5 / 60, f: water(15));
      Case('29')
        ..check('4 in hız yazılım', n(a, 'velocity'), 3.044, 5e-4)
        ..check('4 in hız yayımlanan', n(a, 'velocity'), 3.04, 5e-3)
        ..check('5 in hız yazılım', n(b, 'velocity'), 1.937, 5e-4)
        ..check('5 in hız yayımlanan', n(b, 'velocity'), 1.94, 5e-3)
        ..done();
    });

    test('ag-sivi-34 velocity, Re, f only (length and level difference missing)', () async {
      final r = await flowPipe(
          d: 5.047 * inch, len: 100 * ft, eps: 0.001811 * inch, q: 600 * gpm, f: fluid(56.1 * lbft3, 0.47));
      Case('34')
        ..check('hız yazılım', n(r, 'velocity') / ft, 9.622, 5e-4)
        ..check('hız yayımlanan', n(r, 'velocity') / ft, 9.60, 5e-3, 0.2307)
        ..check('Re yazılım', n(r, 're'), 719, 0.5)
        ..check('Re yayımlanan', n(r, 're'), 718, 0.5, 0.1187)
        ..check('f yazılım', n(r, 'f'), 0.08903, 5e-6)
        ..check('f yayımlanan', n(r, 'f'), 0.089, 5e-4)
        ..done();
    });

    test('ag-sivi-35 Re and f only (coil length missing)', () async {
      final r = await flowPipe(d: 26.64e-3, len: 1, eps: 0.046e-3, q: 1e-3, f: water(80));
      Case('35')
        ..check('Re yazılım', n(r, 're'), 131072, 0.5, 0.9502)
        ..check('Re yayımlanan', n(r, 're'), 133000, 500, -0.5132)
        ..check('f yazılım', n(r, 'f'), 0.02396, 5e-6, 0.8665)
        ..check('f yayımlanan', n(r, 'f'), 0.024, 5e-4)
        ..done();
    });

    test('ag-sivi-36 pump power at the recorded head (pipe lengths missing)', () async {
      // Basma yüksekliği 420,458 ft kayıttan alınır (statik kot); kısa, geniş boruda kayıp ihmal edilir.
      final net = Network(fluid: water(fC(70)), nodes: [
        NetNode(id: 'R1', kind: NodeKind.reservoir),
        NetNode(id: 'J1', x: 30),
        NetNode(id: 'J', x: 50),
        NetNode(id: 'R2', kind: NodeKind.reservoir, x: 100, elev: 420.458 * ft),
      ], links: [
        NetLink(
            id: 'PU',
            from: 'J1',
            to: 'J',
            kind: LinkKind.pump,
            pumpModel: PumpModel.flow,
            qFix: 100 * gpm,
            effFixed: 0.7),
        NetLink(id: 'S', from: 'R1', to: 'J1', length: 0.1, diam: 1),
        NetLink(id: 'P', from: 'J', to: 'R2', length: 0.1, diam: 1),
      ]);
      final r = (await solve(net)).pumpRows(0).single;
      Case('36')
        ..check('basma yüksekliği (girdi)', n(r, 'head') / ft, 420.458, 5e-4)
        ..check('güç yazılım', n(r, 'pshaft') / hp, 15.233, 5e-4, -0.4819)
        ..check('güç yayımlanan', n(r, 'pshaft') / hp, 15.2, 0.05)
        ..done();
    });
  });

  group('orifis kayıp katsayıları (52…57)', () {
    const names = {
      'ag-sivi-52': OrificeEdge.round,
      'ag-sivi-53': OrificeEdge.thick,
      'ag-sivi-54': OrificeEdge.sharp,
      'ag-sivi-55': OrificeEdge.bevel,
      'ag-sivi-56': OrificeEdge.bevel,
      'ag-sivi-57': OrificeEdge.round,
    };
    for (final MapEntry(key: id, value: edge) in names.entries) {
      test('$id k0, ${orificeRows[id]!.length} points, one solver run', () async {
        final rows = orificeRows[id]!;
        // 54: mansap çapı 3 in, memba çapı d0/β. Diğerleri: 4,026 in (55…57'de boru çapı kayıtta yok; k0
        // yalnız oranlara bağlıdır).
        final q = (id.compareTo('ag-sivi-55') < 0 ? 0.4 : 0.01) * cfs;
        final psiDeg = id == 'ag-sivi-55' ? 5.0 : 45.0;
        double d0Of(OrificeRow r) => id == 'ag-sivi-54' ? r.$2 * 3 * inch : r.$1 * 4.026 * inch;
        final net = Network(fluid: NetFluid(), nodes: [NetNode(id: 'R', kind: NodeKind.reservoir)]);
        for (final (i, r) in rows.indexed) {
          final d0 = d0Of(r), d = d0 / r.$1;
          for (final o in [true, false]) {
            final s = '${o ? 'A' : 'B'}$i';
            // motor çıktısı tek duyarlıklı: yük 0 düzleminde tutulur, düğümler basınç negatif olmasın diye alçakta
            net.nodes.add(NetNode(id: 'J$s', x: 100, elev: -1e5, demands: [NetDemand(q)]));
            net.links.add(NetLink(id: s, from: 'R', to: 'J$s', length: 1, diam: d, rough: 1881e-6 * inch, fittings: [
              if (o)
                NetFitting(
                    kind: 'orifice',
                    value: d0,
                    edge: edge,
                    edgeDim: edge == OrificeEdge.sharp ? 0 : r.$2 * d0,
                    bevel: psiDeg,
                    d2: id == 'ag-sivi-57' ? orificeDischarge : (id == 'ag-sivi-54' ? 3 * inch : 0)),
            ]));
          }
        }
        final res = await solve(net);
        var pass = 0, known = 0, enginePass = 0;
        var lo = 0.0, hi = 0.0, eng = 0.0;
        final bad = <String>[];
        for (final (i, r) in rows.indexed) {
          final d0 = d0Of(r);
          final v0 = q / (math.pi * d0 * d0 / 4);
          final kEng = (res.links['A$i']!.headloss.first - res.links['B$i']!.headloss.first) * 2 * gStd / (v0 * v0);
          final k0 = net.link('A$i')!.totalK * math.pow(r.$1, 4);
          // motor = bağıntı × 0,99906 (motorun yuvarlanmış yerel kayıp sabiti)
          if ((kEng / k0 / 0.99906 - 1).abs() > 1e-4) bad.add('$r: motor $kEng, bağıntı $k0');
          eng = math.max(eng, (kEng / k0 - 1).abs() * 100);
          for (final (s, dev) in [(r.$3, r.$5), (r.$4, r.$6)]) {
            if (s.isEmpty) continue;
            final ref = double.parse(s);
            final half = 0.5 * math.pow(10, -(s.contains('.') ? s.split('.')[1].length : 0));
            final d = (k0 - ref) / ref * 100;
            final inside = (k0 - ref).abs() <= half * (1 + 1e-9);
            if ((kEng - ref).abs() <= half) enginePass++;
            if (dev == null ? !inside : inside || (d - dev).abs() > 0.0005) {
              bad.add('$r: $k0 ~ $s (${d.toStringAsFixed(4)} %)');
            }
            inside ? pass++ : known++;
            if (!inside) {
              lo = math.min(lo, d);
              hi = math.max(hi, d);
            }
          }
        }
        // ignore: avoid_print
        print('  $id: bağıntı ${pass + known} karşılaştırma, $pass geçti, $known bilinen sapma '
            '(${lo.toStringAsFixed(3)} … ${hi.toStringAsFixed(3)} %); motor çıktısı $enginePass tanesinde bant içinde, '
            'motor-bağıntı farkı en çok ${eng.toStringAsFixed(3)} %');
        expect(bad, isEmpty, reason: bad.take(20).join('\n'));
      }, timeout: long);
    }
  });

  group('kurulamayan vakalar', () {
    const why = {
      '06, 07, 08, 09, 10, 11, 12': 'boru boy/çap/pürüzlülük, şebeke bağlantısı ya da pompa eğrisi kayıtta yok',
      '16': 'basma borusunun çapı ve K değerleri kayıtta yok',
      '18': 'debi, ρ ve μ kayıtta yok (f(Re) kısmı tek boru testinde karşılaştırılıyor)',
      '19': 'boru verileri ve düğüm çekişleri kayıtta yok',
      '20': 'boru boyu ve çapı kayıtta yok',
      '23': 'halkanın debisi, basıncı ve çapları kayıtta yok',
      '24': 'çap, boy ve pürüzlülük kayıtta yok',
      '25': 'tanklar arası seviye farkı kayıtta yok',
      '42, 43, 44, 45, 46, 47, 48, 49, 50': 'boru boy/çap/pürüzlülük ya da şebeke bağlantısı kayıtta yok',
    };
    why.forEach((ids, reason) => test('ag-sivi-$ids', () {}, skip: 'Kurulamadı: $reason.'));
  });
}

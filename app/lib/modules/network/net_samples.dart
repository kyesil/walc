/// Ağ modülü örnek modelleri (özgün; TR/EN adlı). Her örnek EPANET 2.3 ile yakınsar,
/// hesap öncesi kontrollerden hatasız geçer (`test/n_sim_test.dart`).
/// Değerler SI: m, m³/s, Pa.
library;

import 'dart:math' as math;

import 'net_i18n.dart';
import 'net_model.dart';

/// Örnek tanımı.
class NetSample {
  final String id;
  final String tr;
  final String en;
  final String descTr;
  final String descEn;
  final Network Function() build;
  const NetSample(this.id, this.tr, this.en, this.descTr, this.descEn, this.build);

  /// Örneği kurar ve hazır metinlerini (başlık, notlar, akışkan adı) [isTr] diline çevirir.
  Network buildFor(bool isTr) {
    final n = build();
    localizeNetwork(n, isTr);
    return n;
  }
}

// ---- kısa kurucular

NetNode _j(String id, double x, double y, double z, [double qLps = 0, String pat = '']) =>
    NetNode(id: id, x: x, y: y, elev: z, demands: qLps == 0 ? null : [NetDemand(qLps / 1000, pattern: pat)]);

NetNode _r(String id, double x, double y, double z, {double level = 0, double p = 0}) =>
    NetNode(id: id, kind: NodeKind.reservoir, x: x, y: y, elev: z, level: level, pSurf: p);

NetLink _p(String id, String a, String b, double len, double dMm,
        {double epsMm = 0.045, double k = 0, String st = PipeStatus.open, String size = ''}) =>
    NetLink(
        id: id,
        from: a,
        to: b,
        length: len,
        diam: dMm / 1000,
        rough: epsMm / 1000,
        minorK: k,
        status: st,
        size: size);

NetLink _pump(String id, String a, String b, String curve, {String eff = '', String npshr = ''}) =>
    NetLink(id: id, kind: LinkKind.pump, from: a, to: b, curve: curve, effCurve: eff, npshrCurve: npshr);

NetCurve _c(String id, List<List<double>> pts, [String type = CurveType.pump]) =>
    NetCurve(id: id, type: type, pts: pts);

/// Görünümü tüm ağı kapsayacak biçimde ayarlar.
void fitView(Network net, {double viewport = 600}) {
  final bb = net.bounds();
  if (bb == null) return;
  net.view.cx = (bb[0] + bb[2]) / 2;
  net.view.cy = (bb[1] + bb[3]) / 2;
  final span = math.max(bb[2] - bb[0], bb[3] - bb[1]);
  net.view.scale = span > 0 ? viewport / (span * 1.2) : 4;
  if (span > 0) {
    final g = span / 20;
    final p = math.pow(10, (math.log(g) / math.ln10).floor()).toDouble();
    final m = g / p;
    net.view.grid = (m < 2 ? 1 : (m < 5 ? 2 : 5)) * p;
  }
}

Network _done(Network n) {
  fitView(n);
  return n;
}

// ---- örnekler

/// 1. Üç rezervuar problemi (doğrulama vakası ag-sivi-04 ile aynı veri).
Network threeReservoirs() => _done(Network(
      title: 'Üç rezervuar',
      notes: 'Rezervuar kotları 100 / 85 / 60 m, birleşimde 60 L/s çekiş, ε = 0.5 mm, su 10 °C.',
      fluid: NetFluid(name: 'Su 10 °C', rho: 999.7, nu: 1.306e-6, pv: 1228, tempC: 10),
      nodes: [
        _r('R1', 0, 1000, 100),
        _r('R2', 3000, 1000, 85),
        _r('R3', 1500, -2000, 60),
        _j('J1', 1500, 0, 40, 60),
      ],
      links: [
        _p('P1', 'R1', 'J1', 2000, 300, epsMm: 0.5),
        _p('P2', 'R2', 'J1', 1500, 250, epsMm: 0.5),
        _p('P3', 'J1', 'R3', 3000, 250, epsMm: 0.5),
      ],
    ));

/// 2. Pompalı aktarma: alt depodan üst depoya, verim ve NPSHr eğrili.
Network pumpedTransfer() => _done(Network(
      title: 'Pompalı aktarma',
      notes: 'Statik yükseklik 36 m; pompa çalışma noktası eğri ile sistem eğrisinin kesişimi.',
      nodes: [
        _r('R1', 0, 0, 100, level: 3),
        _j('J1', 40, 0, 98),
        _j('J2', 60, 0, 98),
        _r('R2', 1500, 200, 135, level: 4),
      ],
      links: [
        _p('P1', 'R1', 'J1', 20, 254.5, k: 0.5 + 0.3, size: 'DN250'),
        _pump('PU1', 'J1', 'J2', 'C1', eff: 'E1', npshr: 'NP1'),
        _p('P2', 'J2', 'R2', 1500, 206.5, epsMm: 0.05, k: 2 + 1, size: 'DN200'),
      ],
      curves: [
        _c('C1', [
          [0, 60],
          [0.04, 50],
          [0.07, 30],
        ]),
        _c('E1', [
          [0.01, 45],
          [0.03, 70],
          [0.045, 76],
          [0.06, 70],
          [0.075, 58],
        ], CurveType.eff),
        _c('NP1', [
          [0, 2],
          [0.04, 3],
          [0.07, 5.5],
        ], CurveType.npshr),
      ],
    ));

/// 3. Halkalı şebeke (3×3 ızgara).
Network loopedGrid() {
  final nodes = <NetNode>[_r('R1', -300, 400, 55, level: 5)];
  final links = <NetLink>[];
  const dem = [3.0, 4.0, 2.5, 3.5, 5.0, 3.0, 2.0, 4.0, 3.0];
  const elev = [12.0, 14.0, 16.0, 11.0, 13.0, 15.0, 10.0, 12.0, 14.0];
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      final i = r * 3 + c;
      nodes.add(_j('J${i + 1}', c * 200.0, (2 - r) * 200.0, elev[i], dem[i]));
    }
  }
  links.add(_p('P1', 'R1', 'J1', 450, 250, epsMm: 0.1, k: 0.5));
  var n = 2;
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 2; c++) {
      final a = r * 3 + c + 1;
      links.add(_p('P${n++}', 'J$a', 'J${a + 1}', 200, r == 0 ? 200 : 150, epsMm: 0.1));
    }
  }
  for (var r = 0; r < 2; r++) {
    for (var c = 0; c < 3; c++) {
      final a = r * 3 + c + 1;
      links.add(_p('P${n++}', 'J$a', 'J${a + 3}', 200, c == 0 ? 150 : 100, epsMm: 0.1));
    }
  }
  return _done(Network(
    title: 'Halkalı şebeke',
    notes: 'Dokuz birleşimli ızgara; debiler halkalar arasında kendiliğinden dağılır.',
    nodes: nodes,
    links: links,
  ));
}

/// 4. Basınç düşürücü vanalı (PRV) alçak bölge.
Network prvZone() => _done(Network(
      title: 'PRV bölgesi',
      notes: 'Yüksek bölgeden beslenen alçak bölge; PRV çıkış basıncını 3.5 bar ile sınırlar.',
      nodes: [
        _r('R1', 0, 0, 110, level: 5),
        _j('J1', 1000, 0, 60, 5),
        _j('J2', 1200, 0, 55),
        _j('J3', 1260, 0, 30),
        _j('J4', 1600, 200, 25, 4),
        _j('J5', 1600, -200, 35, 3),
        _j('J6', 2000, 0, 28, 4),
      ],
      links: [
        _p('P1', 'R1', 'J1', 1000, 200, epsMm: 0.1, k: 0.5),
        _p('P2', 'J1', 'J2', 200, 150, epsMm: 0.1),
        NetLink(id: 'V1', kind: LinkKind.valve, from: 'J2', to: 'J3', diam: 0.15, vtype: ValveType.prv, setting: 3.5e5),
        _p('P3', 'J3', 'J4', 400, 150, epsMm: 0.1),
        _p('P4', 'J3', 'J5', 400, 100, epsMm: 0.1),
        _p('P5', 'J4', 'J6', 450, 100, epsMm: 0.1),
        _p('P6', 'J5', 'J6', 450, 100, epsMm: 0.1),
      ],
    ));

/// 5. Sprinkler kolu (emitter düğümleri, Hazen-Williams C = 120).
Network sprinklerBranch() {
  final k = sprinklerKToSi(80); // K80 L/dk/√bar
  NetNode s(String id, double x) => NetNode(id: id, x: x, y: 4, elev: 4, emitK: k);
  NetLink pipe(String id, String a, String b, double len, double d) =>
      _p(id, a, b, len, d)..hwC = 120;
  return _done(Network(
    title: 'Sprinkler kolu',
    notes: 'Dört K80 sprinkler; besleme noktasında 3 bar. Debiler basınca göre emitter denklemiyle bulunur.',
    options: NetOptions(headloss: HeadlossFormula.hw),
    limits: NetLimits(vMax: 6, pMin: 0.5e5),
    nodes: [
      NetNode(id: 'E1', kind: NodeKind.pnode, x: 0, y: 0, elev: 0, pSurf: 3e5),
      _j('J1', 0, 4, 4),
      s('S1', 3),
      s('S2', 6.6),
      s('S3', 10.2),
      s('S4', 13.8),
    ],
    links: [
      pipe('P1', 'E1', 'J1', 4.5, 68.8)..minorK = 1.5,
      pipe('P2', 'J1', 'S1', 3, 42.7)..minorK = 1.8,
      pipe('P3', 'S1', 'S2', 3.6, 35.1)..minorK = 0.9,
      pipe('P4', 'S2', 'S3', 3.6, 35.1)..minorK = 0.9,
      pipe('P5', 'S3', 'S4', 3.6, 26.6)..minorK = 0.9,
    ],
  ));
}

/// 6. Kapalı soğutma suyu devresi: genleşme tankı, sirkülasyon pompası, iki serpantin,
/// dengeleme vanası (TCV).
Network chilledLoop() => _done(Network(
      title: 'Kapalı soğuk su devresi',
      notes: 'Genleşme tankı basınç referansıdır (devredeki tek sabit yük); serpantin kayıpları K ile, '
          'dengeleme vanası kısma vanası (TCV) ile modellenmiştir.',
      fluid: NetFluid(name: 'Su 7 °C', rho: 999.9, nu: 1.43e-6, pv: 1002, tempC: 7),
      nodes: [
        _r('X1', -10, 30, 20),
        _j('J1', 0, 0, 0),
        _j('J2', 10, 0, 0),
        _j('J3', 50, 0, 10),
        _j('J4', 60, 20, 10),
        _j('J5', 60, -20, 10),
        _j('J7', 80, -20, 10),
        _j('J6', 90, 0, 10),
      ],
      links: [
        _p('P0', 'X1', 'J1', 25, 26.6, k: 0.5),
        _pump('PU1', 'J1', 'J2', 'C1'),
        _p('P1', 'J2', 'J3', 40, 80.9),
        _p('P2', 'J3', 'J4', 10, 70.3, k: 30)..note = 'Serpantin A',
        _p('P3', 'J4', 'J6', 30, 70.3, k: 1),
        _p('P4', 'J3', 'J5', 10, 70.3, k: 30)..note = 'Serpantin B',
        NetLink(id: 'V1', kind: LinkKind.valve, from: 'J5', to: 'J7', diam: 0.065, vtype: ValveType.tcv, setting: 15)
          ..note = 'Dengeleme vanası',
        _p('P5', 'J7', 'J6', 10, 70.3, k: 1),
        _p('P6', 'J6', 'J1', 100, 80.9, k: 3),
      ],
      curves: [
        _c('C1', [
          [0, 25],
          [0.01, 22],
          [0.018, 15],
        ]),
      ],
    ));

const _dayPattern = [
  0.5, 0.45, 0.4, 0.4, 0.45, 0.6, 0.9, 1.3, 1.4, 1.3, 1.2, 1.15, //
  1.2, 1.15, 1.1, 1.05, 1.1, 1.25, 1.45, 1.5, 1.3, 1.0, 0.8, 0.6,
];

/// 7. 24 saatlik tank dolumu (genişletilmiş süreli simülasyon).
Network tankFilling() => _done(Network(
      title: 'Tank dolumu (24 saat)',
      notes: 'Kaynaktan beslenen depo; günlük tüketim deseniyle seviye zamanla değişir.',
      options: NetOptions(duration: 24 * 3600, hydStep: 3600, reportStep: 3600, patternStep: 3600),
      nodes: [
        _r('R1', 0, 0, 60),
        NetNode(id: 'T1', kind: NodeKind.tank, x: 2000, y: 0, elev: 30, tInit: 1, tMin: 0.5, tMax: 6, tDiam: 15),
        _j('J1', 2500, 0, 10, 8, 'DAY'),
        _j('J2', 2800, -200, 12, 4, 'DAY'),
      ],
      links: [
        _p('P1', 'R1', 'T1', 2000, 150, epsMm: 0.1, k: 1.5),
        _p('P2', 'T1', 'J1', 500, 150, epsMm: 0.1, k: 0.5),
        _p('P3', 'J1', 'J2', 360, 100, epsMm: 0.1),
      ],
      patterns: [NetPattern(id: 'DAY', mult: [..._dayPattern], note: 'Günlük tüketim')],
    ));

/// 8. Paralel pompalar.
Network parallelPumps() => _done(Network(
      title: 'Paralel pompalar',
      notes: 'İki özdeş pompa ortak emme ve basma kollektörü ile paralel çalışır.',
      nodes: [
        _r('R1', 0, 0, 0, level: 2),
        _j('J1', 20, 0, 0),
        _j('J2', 40, 15, 0),
        _j('J3', 40, -15, 0),
        _j('J4', 60, 0, 0),
        _r('R2', 2000, 0, 40, level: 3),
      ],
      links: [
        _p('P1', 'R1', 'J1', 10, 300, k: 0.5),
        _pump('PU1', 'J1', 'J2', 'C1'),
        _pump('PU2', 'J1', 'J3', 'C1'),
        _p('P2', 'J2', 'J4', 5, 200, k: 2.5),
        _p('P3', 'J3', 'J4', 5, 200, k: 2.5),
        _p('P4', 'J4', 'R2', 2000, 300, epsMm: 0.05, k: 1),
      ],
      curves: [
        _c('C1', [
          [0, 60],
          [0.05, 52],
          [0.09, 35],
        ]),
      ],
    ));

/// 9. Hat üstü hidrofor (booster) istasyonu ile yüksek bölge.
Network boosterStation() => _done(Network(
      title: 'Hidrofor istasyonu',
      notes: 'Uzun iletim hattının sonunda basınç artırma pompası yüksek bölgeyi besler.',
      nodes: [
        _r('R1', 0, 0, 50, level: 4),
        _j('J1', 3000, 0, 45),
        _j('J2', 3020, 0, 45),
        _j('J3', 3500, 0, 70, 5),
        _j('J4', 3900, 0, 75, 4),
        _j('J5', 3700, -300, 72, 4),
      ],
      links: [
        _p('P1', 'R1', 'J1', 3000, 250, epsMm: 0.1, k: 0.5),
        _pump('PU1', 'J1', 'J2', 'C1'),
        _p('P2', 'J2', 'J3', 500, 200, epsMm: 0.1),
        _p('P3', 'J3', 'J4', 400, 150, epsMm: 0.1),
        _p('P4', 'J3', 'J5', 360, 100, epsMm: 0.1),
        _p('P5', 'J4', 'J5', 360, 100, epsMm: 0.1),
      ],
      curves: [
        _c('C1', [
          [0, 55],
          [0.02, 50],
          [0.035, 40],
        ]),
      ],
    ));

/// 10. Cazibeli iletim hattı (yükselti profilli).
Network gravityMain() => _done(Network(
      title: 'Cazibeli iletim',
      notes: 'Pompasız iletim: tepe noktasında basınç en düşük, hidrolik eğim çizgisi profilin üstünde kalmalı.',
      nodes: [
        _r('R1', 0, 0, 210, level: 3),
        _j('J1', 2000, 0, 190),
        _j('J2', 4500, 0, 170),
        _j('J3', 6000, 0, 160),
        _j('J4', 8000, 0, 140, 20),
        _r('R2', 8500, 0, 150, level: 2),
      ],
      links: [
        _p('P1', 'R1', 'J1', 2000, 400, epsMm: 0.1, k: 0.5, size: 'DN400'),
        _p('P2', 'J1', 'J2', 2500, 400, epsMm: 0.1, size: 'DN400'),
        _p('P3', 'J2', 'J3', 1500, 400, epsMm: 0.1, size: 'DN400'),
        _p('P4', 'J3', 'J4', 2000, 400, epsMm: 0.1, size: 'DN400'),
        _p('P5', 'J4', 'R2', 500, 400, epsMm: 0.1, k: 1, size: 'DN400'),
      ],
    ));

/// 11. Sabit debide gereken pompa basma yüksekliği (F06-1 sabit debi modeli).
Network requiredPumpHead() => _done(Network(
      title: 'Gereken pompa basması',
      notes: 'Pompa debisi 20 L/s olarak verilir; gereken basma yüksekliği çözümden bulunur.',
      nodes: [
        _r('R1', 0, 0, 0, level: 2),
        _j('J1', 10, 0, 0),
        _j('J2', 20, 0, 0),
        _j('J3', 320, 100, 25),
        NetNode(id: 'E1', kind: NodeKind.pnode, x: 340, y: 100, elev: 25, pSurf: 2e5),
      ],
      links: [
        _p('P1', 'R1', 'J1', 5, 150, k: 0.5),
        NetLink(id: 'PU1', kind: LinkKind.pump, from: 'J1', to: 'J2', pumpModel: PumpModel.flow, qFix: 0.02, effFixed: 0.7),
        _p('P2', 'J2', 'J3', 300, 125, k: 3),
        _p('P3', 'J3', 'E1', 20, 100, k: 1),
      ],
    ));

/// Tüm örnekler (galeri sırası).
final List<NetSample> netSamples = [
  NetSample('net-three-res', 'Üç rezervuar', 'Three reservoirs',
      'Klasik üç rezervuar problemi: debiler ve birleşim yükü.',
      'Classic three-reservoir problem: flows and junction head.', threeReservoirs),
  NetSample('net-pumped', 'Pompalı aktarma', 'Pumped transfer',
      'Alt depodan üst depoya pompalama; çalışma noktası, verim, NPSH.',
      'Pumping from a low to a high reservoir; duty point, efficiency, NPSH.', pumpedTransfer),
  NetSample('net-grid', 'Halkalı şebeke', 'Looped grid',
      'Dokuz düğümlü halkalı dağıtım şebekesi.', 'Nine-node looped distribution grid.', loopedGrid),
  NetSample('net-prv', 'PRV bölgesi', 'PRV zone',
      'Basınç düşürücü vana ile beslenen alçak basınç bölgesi.',
      'Low-pressure zone fed through a pressure-reducing valve.', prvZone),
  NetSample('net-sprinkler', 'Sprinkler kolu', 'Sprinkler branch',
      'Dört sprinklerli kol; emitter debileri basınca bağlı.',
      'Four-sprinkler branch line; emitter flows depend on pressure.', sprinklerBranch),
  NetSample('net-chilled', 'Kapalı soğuk su devresi', 'Closed chilled-water loop',
      'Genleşme tankı, sirkülasyon pompası, iki serpantin ve dengeleme vanası.',
      'Expansion tank, circulation pump, two coils and a balancing valve.', chilledLoop),
  NetSample('net-tank-eps', 'Tank dolumu (24 saat)', 'Tank filling (24 h)',
      'Günlük tüketim deseniyle tank seviyesinin zamanla değişimi.',
      'Tank level over a day with a daily demand pattern.', tankFilling),
  NetSample('net-parallel', 'Paralel pompalar', 'Parallel pumps',
      'İki özdeş pompanın paralel çalışması.', 'Two identical pumps running in parallel.', parallelPumps),
  NetSample('net-booster', 'Hidrofor istasyonu', 'Booster station',
      'İletim hattı sonunda basınç artırma pompası.', 'Booster pump at the end of a transmission main.',
      boosterStation),
  NetSample('net-gravity', 'Cazibeli iletim', 'Gravity main',
      'Yükselti profilli pompasız iletim hattı.', 'Pumpless transmission main over a terrain profile.',
      gravityMain),
  NetSample('net-req-head', 'Gereken pompa basması', 'Required pump head',
      'Sabit debide pompanın sağlaması gereken basma yüksekliği.',
      'Head a pump must deliver at a fixed flow.', requiredPumpHead),
];

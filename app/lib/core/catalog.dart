/// Boru, ekipman ve akışkan kataloğu.
/// Ölçüler mm. Pürüzlülük (rough) mm, yeni/temiz boru için tipik değerler.
library;

import 'dart:math' as math;

class PipeSize {
  final String label;
  final int dn; // eşleştirme için anma ölçüsü
  final double od; // dış çap
  final double id; // iç çap
  const PipeSize(this.label, this.dn, this.od, this.id);
}

class PipeSeries {
  final String id;
  final String group; // steel | plastic | copper | other
  final String tr;
  final String en;
  final String std; // standart
  final double rough;
  final List<PipeSize> sizes;
  const PipeSeries(this.id, this.group, this.tr, this.en, this.std, this.rough, this.sizes);

  String name(bool isTr) => isTr ? tr : en;

  PipeSize sizeByLabel(String label) =>
      sizes.firstWhere((s) => s.label == label, orElse: () => sizes.first);

  /// İç çapa en yakın ölçü (seri değiştirirken kullanılır).
  PipeSize nearest(double idMm) {
    var best = sizes.first;
    for (final s in sizes) {
      if ((s.id - idMm).abs() < (best.id - idMm).abs()) best = s;
    }
    return best;
  }
}

List<PipeSize> _walled(List<List<num>> rows) => [
      for (final r in rows)
        PipeSize('DN${r[0]}', r[0].toInt(), r[1].toDouble(), r[1] - 2.0 * r[2]),
    ];

const _plasticOd = <int>[
  20, 25, 32, 40, 50, 63, 75, 90, 110, 125, 140, 160, 180, 200, 225, 250, 280,
  315, 355, 400, 450, 500, 560, 630
];

List<PipeSize> _sdr(double sdr, {int min = 20, int max = 630}) => [
      for (final od in _plasticOd)
        if (od >= min && od <= max)
          PipeSize('Ø$od', od, od.toDouble(), od - 2.0 * _wall(od, sdr)),
    ];

double _wall(int od, double sdr) => ((od / sdr) * 10).ceil() / 10.0;

List<PipeSize> _nominal(List<int> dns) =>
    [for (final d in dns) PipeSize('DN$d', d, d * 1.04, d.toDouble())];

List<PipeSize> _copper(List<List<num>> rows) => [
      for (final r in rows)
        PipeSize('${_fmt(r[0])}x${_fmt(r[1])}', r[0].round(), r[0].toDouble(),
            r[0] - 2.0 * r[1]),
    ];

String _fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

// ASME B36.10M: [DN, OD, SCH40 et, SCH80 et]
const _asme = <List<num>>[
  [15, 21.3, 2.77, 3.73],
  [20, 26.7, 2.87, 3.91],
  [25, 33.4, 3.38, 4.55],
  [32, 42.2, 3.56, 4.85],
  [40, 48.3, 3.68, 5.08],
  [50, 60.3, 3.91, 5.54],
  [65, 73.0, 5.16, 7.01],
  [80, 88.9, 5.49, 7.62],
  [100, 114.3, 6.02, 8.56],
  [125, 141.3, 6.55, 9.53],
  [150, 168.3, 7.11, 10.97],
  [200, 219.1, 8.18, 12.70],
  [250, 273.0, 9.27, 15.09],
  [300, 323.8, 10.31, 17.48],
  [350, 355.6, 11.13, 19.05],
  [400, 406.4, 12.70, 21.44],
  [450, 457.0, 14.27, 23.83],
  [500, 508.0, 15.09, 26.19],
  [600, 610.0, 17.48, 30.96],
];

// ASME B36.19M SCH10S: [DN, OD, et]
const _sch10s = <List<num>>[
  [15, 21.3, 2.11],
  [20, 26.7, 2.11],
  [25, 33.4, 2.77],
  [32, 42.2, 2.77],
  [40, 48.3, 2.77],
  [50, 60.3, 2.77],
  [65, 73.0, 3.05],
  [80, 88.9, 3.05],
  [100, 114.3, 3.05],
  [125, 141.3, 3.40],
  [150, 168.3, 3.40],
  [200, 219.1, 3.76],
  [250, 273.0, 4.19],
  [300, 323.8, 4.57],
];

// EN 10255 orta seri: [DN, OD, et]
const _en10255 = <List<num>>[
  [15, 21.3, 2.6],
  [20, 26.9, 2.6],
  [25, 33.7, 3.2],
  [32, 42.4, 3.2],
  [40, 48.3, 3.2],
  [50, 60.3, 3.6],
  [65, 76.1, 3.6],
  [80, 88.9, 4.0],
  [100, 114.3, 4.5],
  [125, 139.7, 5.0],
  [150, 165.1, 5.0],
];

// EN 1057 bakır: [OD, et]
const _en1057 = <List<num>>[
  [12, 1], [15, 1], [18, 1], [22, 1], [28, 1.2], [35, 1.5], [42, 1.5],
  [54, 2], [64, 2], [76.1, 2], [88.9, 2], [108, 2.5],
];

const _dnLarge = [80, 100, 125, 150, 200, 250, 300, 350, 400, 450, 500, 600];

final List<PipeSeries> pipeCatalog = [
  PipeSeries('steel_sch40', 'steel', 'Çelik boru SCH40', 'Steel pipe SCH40',
      'ASME B36.10M', 0.045, _walled([for (final r in _asme) [r[0], r[1], r[2]]])),
  PipeSeries('steel_sch80', 'steel', 'Çelik boru SCH80', 'Steel pipe SCH80',
      'ASME B36.10M', 0.045, _walled([for (final r in _asme) [r[0], r[1], r[3]]])),
  PipeSeries('steel_en10255', 'steel', 'Siyah çelik boru (orta seri)',
      'Black steel pipe (medium)', 'EN 10255', 0.045, _walled(_en10255)),
  PipeSeries('galv_en10255', 'steel', 'Galvanizli çelik boru', 'Galvanized steel pipe',
      'EN 10255', 0.15, _walled(_en10255)),
  PipeSeries('ss_sch10s', 'steel', 'Paslanmaz çelik SCH10S', 'Stainless steel SCH10S',
      'ASME B36.19M', 0.015, _walled(_sch10s)),
  PipeSeries('hdpe_sdr11', 'plastic', 'HDPE PE100 SDR11 (PN16)', 'HDPE PE100 SDR11 (PN16)',
      'EN 12201', 0.007, _sdr(11)),
  PipeSeries('hdpe_sdr17', 'plastic', 'HDPE PE100 SDR17 (PN10)', 'HDPE PE100 SDR17 (PN10)',
      'EN 12201', 0.007, _sdr(17, min: 32)),
  PipeSeries('hdpe_sdr26', 'plastic', 'HDPE PE100 SDR26 (PN6)', 'HDPE PE100 SDR26 (PN6)',
      'EN 12201', 0.007, _sdr(26, min: 50)),
  PipeSeries('pvc_pn10', 'plastic', 'PVC-U PN10', 'PVC-U PN10',
      'EN ISO 1452', 0.0015, _sdr(21, max: 400)),
  PipeSeries('pvc_pn16', 'plastic', 'PVC-U PN16', 'PVC-U PN16',
      'EN ISO 1452', 0.0015, _sdr(13.6, max: 400)),
  PipeSeries('ppr_pn20', 'plastic', 'PPR PN20 (SDR6)', 'PP-R PN20 (SDR6)',
      'EN ISO 15874', 0.007, _sdr(6, max: 125)),
  PipeSeries('ppr_pn10', 'plastic', 'PPR PN10 (SDR11)', 'PP-R PN10 (SDR11)',
      'EN ISO 15874', 0.007, _sdr(11, max: 125)),
  PipeSeries('pex_sdr74', 'plastic', 'PEX boru (SDR7.4)', 'PEX pipe (SDR7.4)',
      'EN ISO 15875', 0.007, _sdr(7.4, max: 110)),
  PipeSeries('copper_en1057', 'copper', 'Bakır boru', 'Copper tube', 'EN 1057',
      0.0015, _copper(_en1057)),
  PipeSeries('di_k9', 'other', 'Düktil font boru (çimento kaplı)',
      'Ductile iron pipe (cement lined)', 'EN 545', 0.1, _nominal(_dnLarge)),
  PipeSeries('ci', 'other', 'Pik döküm boru (eski hat)', 'Cast iron pipe (aged)',
      '-', 0.8, _nominal(_dnLarge)),
  PipeSeries('ac', 'other', 'Asbestli çimento (AÇB) boru', 'Asbestos cement pipe',
      'EN 512', 0.05, _nominal(_dnLarge)),
  PipeSeries('grp', 'other', 'CTP (GRP) boru', 'GRP pipe', 'EN 14364', 0.03,
      _nominal([200, 250, 300, 350, 400, 450, 500, 600, 700, 800, 900, 1000])),
  PipeSeries('concrete', 'other', 'Beton / betonarme boru', 'Concrete pipe',
      'EN 1916', 1.0, _nominal([300, 400, 500, 600, 800, 1000, 1200])),
];

PipeSeries seriesById(String id) =>
    pipeCatalog.firstWhere((s) => s.id == id, orElse: () => pipeCatalog.first);

/// Ekipman tanımı. Kayıp katsayısı K = ft * fT (Crane TP-410) veya sabit k.
class FitDef {
  final String id;
  final String group; // valve | check | other
  final String tr;
  final String en;
  final double? ft;
  final double? k;
  final String sym; // çizim sembolü
  final List<String> specs;
  const FitDef(this.id, this.group, this.tr, this.en, this.sym,
      {this.ft, this.k, this.specs = const []});

  String name(bool isTr) => isTr ? tr : en;
}

const pressureClasses = ['PN6', 'PN10', 'PN16', 'PN25', 'PN40', 'Class 150', 'Class 300'];

const fitCatalog = <FitDef>[
  // Vanalar (tam açık)
  FitDef('gate', 'valve', 'Sürgülü vana', 'Gate valve', 'valve', ft: 8, specs: [
    'F4 · EN 558-14', 'F5 · EN 558-15', 'OS&Y', 'Dişli / Threaded'
  ]),
  FitDef('butterfly', 'valve', 'Kelebek vana', 'Butterfly valve', 'butterfly',
      ft: 45, specs: ['Wafer', 'Lug', 'Çift flanşlı / Double flanged']),
  FitDef('ball', 'valve', 'Küresel vana', 'Ball valve', 'ball', ft: 3, specs: [
    'Tam geçişli / Full bore', 'Dişli / Threaded', 'Flanşlı / Flanged'
  ]),
  FitDef('globe', 'valve', 'Glob vana', 'Globe valve', 'globe', ft: 340, specs: [
    'Düz / Straight', 'Körüklü / Bellows'
  ]),
  FitDef('angle', 'valve', 'Köşe vana', 'Angle valve', 'globe', ft: 55),
  FitDef('knife', 'valve', 'Bıçaklı sürgü vana', 'Knife gate valve', 'valve', k: 0.2),
  FitDef('diaphragm', 'valve', 'Diyaframlı vana', 'Diaphragm valve', 'globe', k: 2.3),
  FitDef('plug', 'valve', 'Tapalı (plug) vana', 'Plug valve', 'ball', ft: 18),
  // Çekvalfler
  FitDef('chk_swing', 'check', 'Çalpara çekvalf', 'Swing check valve', 'check',
      ft: 100, specs: ['Flanşlı / Flanged', 'Dişli / Threaded']),
  FitDef('chk_dual', 'check', 'Çift klapeli çekvalf', 'Dual-plate check valve',
      'check', k: 1.7, specs: ['Wafer']),
  FitDef('chk_disc', 'check', 'Yaylı disko çekvalf', 'Spring disc check valve',
      'check', k: 4.0, specs: ['Wafer', 'Dişli / Threaded']),
  FitDef('chk_lift', 'check', 'Lift (pistonlu) çekvalf', 'Lift check valve',
      'check', ft: 600),
  FitDef('chk_tilt', 'check', 'Eğik diskli çekvalf', 'Tilting disc check valve',
      'check', ft: 40),
  FitDef('chk_ball', 'check', 'Toplu çekvalf', 'Ball check valve', 'check', k: 2.0),
  FitDef('foot', 'check', 'Dip klapesi (süzgeçli)', 'Foot valve with strainer',
      'check', ft: 420),
  // Diğer
  FitDef('strainer', 'other', 'Pislik tutucu (Y tip)', 'Y-strainer', 'strainer', k: 2.0),
  FitDef('expjoint', 'other', 'Kompansatör', 'Expansion joint', 'joint', k: 0.3),
  FitDef('flex', 'other', 'Esnek bağlantı (titreşim emici)', 'Flexible connector',
      'joint', k: 0.3),
  FitDef('meter', 'other', 'Su sayacı (Woltman)', 'Water meter (Woltman)', 'meter', k: 5.0),
  FitDef('flowmeter', 'other', 'Elektromanyetik debimetre', 'Electromagnetic flowmeter',
      'meter', k: 0.05),
  FitDef('union', 'other', 'Rakor / kaplin', 'Union / coupling', 'joint', k: 0.08),
  FitDef('return180', 'other', '180° dönüş (U)', '180° return bend', 'joint', ft: 50),
  FitDef('entrance', 'other', 'Depo çıkışı - keskin kenar', 'Tank outlet - sharp edged',
      'entrance', k: 0.5),
  FitDef('entrance_round', 'other', 'Depo çıkışı - yuvarlatılmış',
      'Tank outlet - rounded', 'entrance', k: 0.04),
  FitDef('entrance_proj', 'other', 'Depo çıkışı - içe girmiş boru',
      'Tank outlet - projecting', 'entrance', k: 0.78),
  FitDef('exit', 'other', 'Boru çıkışı (depoya / serbest)', 'Pipe exit (to tank / free)',
      'exit', k: 1.0),
];

FitDef fitById(String id) =>
    fitCatalog.firstWhere((f) => f.id == id, orElse: () => fitCatalog.first);

/// Dirsek tipleri: K = n · fT
const elbowKinds = ['lr', 'sr', 'std', 'mitre'];

double elbowFt(String kind, int angle) {
  if (angle == 45) {
    return switch (kind) { 'lr' => 10, 'sr' => 12, 'mitre' => 15, _ => 16 };
  }
  return switch (kind) { 'lr' => 14, 'sr' => 20, 'mitre' => 60, _ => 30 };
}

String defaultElbowKind(String seriesId) =>
    seriesById(seriesId).group == 'steel' ? 'lr' : 'std';

double fitK(FitDef d, double dMm, double fT) {
  if (d.id == 'butterfly') {
    final n = dMm <= 210 ? 45 : (dMm <= 360 ? 35 : 25);
    return n * fT;
  }
  if (d.k != null) return d.k!;
  return (d.ft ?? 0) * fT;
}

/// Kısılabilir mi: yalnızca vanalar (çekvalf ve diğerleri hep tam açık hesaplanır).
bool isThrottleable(FitDef d) => d.group == 'valve';

/// Açıklık oranına göre direnç tabloları: (açıklık 0–1, K). Idelchik, "Handbook of
/// Hydraulic Resistance" — sürgülü vana h/D, küresel/tapalı ve kelebek vana kapanma
/// açısı (açıklık = (90° − θ) / 90°).
const _gateOpenK = [
  (1.0, 0.0), (0.875, 0.07), (0.75, 0.26), (0.625, 0.81), (0.5, 2.06),
  (0.375, 5.52), (0.25, 17.0), (0.125, 97.8),
];
const _ballOpenK = [
  (1.0, 0.05), (8 / 9, 0.29), (7 / 9, 1.56), (6 / 9, 5.47), (5 / 9, 17.3),
  (4 / 9, 52.6), (3 / 9, 206.0), (2 / 9, 485.0),
];
const _butterflyOpenK = [
  (1.0, 0.24), (8 / 9, 0.52), (7 / 9, 1.54), (6 / 9, 3.91), (5 / 9, 10.8),
  (4 / 9, 32.6), (3 / 9, 118.0), (2 / 9, 751.0),
];

/// Tablo değeri; ara noktalar log(K) üzerinden doğrusal, tablo altı son eğimle uzatılır.
double _tableK(List<(double, double)> tab, double x) {
  if (x >= tab.first.$1) return tab.first.$2;
  for (var i = 1; i < tab.length; i++) {
    final (x0, k0) = tab[i - 1];
    final (x1, k1) = tab[i];
    if (x >= x1 || i == tab.length - 1) {
      final l0 = math.log(math.max(k0, 1e-3)), l1 = math.log(math.max(k1, 1e-3));
      return math.exp(l0 + (l1 - l0) * (x - x0) / (x1 - x0));
    }
  }
  return tab.last.$2;
}

/// Kısılmış vananın K değeri. [kOpen] tam açık K, [openPct] açıklık (%, 100 = tam açık).
/// Tablolu vanalarda tablodaki artış tam açık K'ya eklenir (tam açıkta katalog değeri
/// korunur); glob, köşe ve diyaframlı vanada doğrusal karakteristik varsayılır: K / x².
double throttledK(FitDef d, double kOpen, double openPct) {
  if (!isThrottleable(d) || openPct >= 100) return kOpen;
  final x = (openPct.clamp(5, 100)) / 100;
  final tab = switch (d.id) {
    'gate' || 'knife' => _gateOpenK,
    'ball' || 'plug' => _ballOpenK,
    'butterfly' => _butterflyOpenK,
    _ => null,
  };
  if (tab == null) return kOpen / (x * x);
  return kOpen + math.max(0.0, _tableK(tab, x) - tab.first.$2);
}

/// Akışkanlar
class FluidDef {
  final String id;
  final String tr;
  final String en;
  final double rho; // kg/m3
  final double nu; // m2/s
  const FluidDef(this.id, this.tr, this.en, this.rho, this.nu);
  String name(bool isTr) => isTr ? tr : en;
}

const fluidCatalog = <FluidDef>[
  FluidDef('water', 'Su', 'Water', 998.2, 1.004e-6),
  FluidDef('seawater', 'Deniz suyu (20°C)', 'Seawater (20°C)', 1025, 1.05e-6),
  FluidDef('eg30', 'Etilen glikol %30 (20°C)', 'Ethylene glycol 30% (20°C)', 1040, 2.1e-6),
  FluidDef('pg30', 'Propilen glikol %30 (20°C)', 'Propylene glycol 30% (20°C)', 1026, 2.9e-6),
  FluidDef('diesel', 'Motorin (20°C)', 'Diesel fuel (20°C)', 850, 3.5e-6),
  FluidDef('custom', 'Özel akışkan', 'Custom fluid', 1000, 1e-6),
];

FluidDef fluidById(String id) =>
    fluidCatalog.firstWhere((f) => f.id == id, orElse: () => fluidCatalog.first);

/// Suyun yoğunluğu (kg/m3), T °C (0-100).
double waterDensity(double t) =>
    1000 * (1 - (t + 288.9414) / (508929.2 * (t + 68.12963)) * math.pow(t - 3.9863, 2));

/// Suyun dinamik viskozitesi (Pa·s), T °C.
double waterViscosity(double t) =>
    2.414e-5 * math.pow(10, 247.8 / (t + 133.15)).toDouble();

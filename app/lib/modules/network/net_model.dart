/// Boru ağı (şebeke) veri modeli — EPANET 2.3 ile çözülen çok borulu ağ.
///
/// Saf Dart, yalnız SI birimleri:
/// uzunluk/kot/yük m, çap m, debi m³/s, basınç Pa (manometrik), yoğunluk kg/m³,
/// kinematik viskozite m²/s, güç W, süre s, pürüzlülük ε m (Darcy-Weisbach).
///
/// Model `Project.ext['network']` içinde JSON olarak saklanır ([Network.toJson]).
/// Kimlikler (`id`) aynı zamanda EPANET kimlikleridir (≤31 karakter, boşluksuz);
/// kullanıcıya gösterilen serbest ad [NetNode.name] / [NetLink.name] alanındadır.
library;

import 'dart:math' as math;

import 'orifice_loss.dart';

export 'orifice_loss.dart';

/// Standart yerçekimi ivmesi (m/s²).
const double gStd = 9.80665;

/// Standart atmosfer basıncı (Pa, mutlak).
const double pAtmStd = 101325;

// ---------------------------------------------------------------- yardımcılar

double _d(Object? v, [double def = 0]) => (v as num?)?.toDouble() ?? def;
double? _dn(Object? v) => (v as num?)?.toDouble();
String _s(Object? v, [String def = '']) => v as String? ?? def;
List<Map<String, dynamic>> _maps(Object? v) => [
      for (final e in (v as List?) ?? const [])
        if (e is Map) Map<String, dynamic>.from(e)
    ];
List<double> _nums(Object? v) =>
    [for (final e in (v as List?) ?? const []) (e as num).toDouble()];

/// EPANET kimliği olarak geçerli mi? (boş değil, ≤31 karakter, boşluk/`;`/`"` yok)
bool isValidNetId(String id) =>
    id.isNotEmpty && id.length <= 31 && !RegExp(r'[\s;"]').hasMatch(id);

/// Serbest metni EPANET kimliğine çevirir (geçersiz karakterler `_`).
String sanitizeNetId(String s) {
  var r = s.trim().replaceAll(RegExp(r'[\s;"]+'), '_');
  if (r.isEmpty) r = 'X';
  return r.length > 31 ? r.substring(0, 31) : r;
}

// ---------------------------------------------------------------- akışkan

/// Ağın tek akışkanı (EPANET ağ başına tek sıvı destekler; akışkan bölgesi yok).
class NetFluid {
  String name;
  String ref; // veritabanı kaydı kimliği (lane D) — boş: elle girilmiş
  double rho; // kg/m³
  double nu; // m²/s
  double pv; // buhar basıncı, Pa (mutlak) — NPSHa için
  double tempC; // °C (yalnız bilgi)

  NetFluid({
    this.name = 'Su 20 °C',
    this.ref = 'water',
    this.rho = 998.2,
    this.nu = 1.004e-6,
    this.pv = 2339,
    this.tempC = 20,
  });

  Map<String, dynamic> toJson() =>
      {'name': name, 'ref': ref, 'rho': rho, 'nu': nu, 'pv': pv, 't': tempC};

  factory NetFluid.fromJson(Map<String, dynamic> j) => NetFluid(
        name: _s(j['name'], 'Su 20 °C'),
        ref: _s(j['ref']),
        rho: _d(j['rho'], 998.2),
        nu: _d(j['nu'], 1.004e-6),
        pv: _d(j['pv'], 2339),
        tempC: _d(j['t'], 20),
      );
}

// ---------------------------------------------------------------- düğümler

/// Düğüm türleri.
abstract final class NodeKind {
  /// Birleşim noktası (talep, kot).
  static const junction = 'junction';

  /// Sabit seviyeli tank / rezervuar (sonsuz hacim): kot + sıvı seviyesi + yüzey basıncı.
  static const reservoir = 'reservoir';

  /// Uç basınç düğümü: kot + sabit basınç (EPANET'te rezervuar olarak yazılır).
  static const pnode = 'pnode';

  /// Seviyesi zamanla değişen tank (genişletilmiş süreli simülasyon).
  static const tank = 'tank';

  static const all = [junction, reservoir, pnode, tank];

  /// Sabit yüklü (basınç referansı veren) tür mü?
  static bool isFixedHead(String k) => k == reservoir || k == pnode || k == tank;
}

/// Düğüm talebi. [q] > 0: ağdan çıkış (tüketim), [q] < 0: ağa giriş (dış besleme).
class NetDemand {
  double q; // m³/s
  String pattern; // '' = sabit
  String cat; // kategori / açıklama

  NetDemand(this.q, {this.pattern = '', this.cat = ''});

  Map<String, dynamic> toJson() => {
        'q': q,
        if (pattern.isNotEmpty) 'pat': pattern,
        if (cat.isNotEmpty) 'cat': cat,
      };

  factory NetDemand.fromJson(Map<String, dynamic> j) =>
      NetDemand(_d(j['q']), pattern: _s(j['pat']), cat: _s(j['cat']));
}

class NetNode {
  String id;
  String kind;
  double x, y; // çizim koordinatı (m, y yukarı — EPANET düzeni)
  double elev; // m
  String name;
  String note;

  // birleşim
  List<NetDemand> demands;

  /// Sprinkler/emitter katsayısı K (SI): Q[m³/s] = K·√Δp[Pa]. 0 = yok.
  double emitK;

  // rezervuar
  double level; // m (yüzey kotu = elev + level)
  double pSurf; // Pa manometrik yüzey basıncı (rezervuar) / uç basınç (pnode)
  String headPattern; // rezervuar yük deseni

  // tank (EPS)
  double tInit, tMin, tMax; // m seviye
  double tDiam; // m
  double tMinVol; // m³
  String tVolCurve;
  bool tOverflow;

  // etiket konumu (düğüme göre, m)
  double lx, ly;

  NetNode({
    required this.id,
    this.kind = NodeKind.junction,
    this.x = 0,
    this.y = 0,
    this.elev = 0,
    this.name = '',
    this.note = '',
    List<NetDemand>? demands,
    this.emitK = 0,
    this.level = 0,
    this.pSurf = 0,
    this.headPattern = '',
    this.tInit = 2,
    this.tMin = 0.5,
    this.tMax = 4,
    this.tDiam = 5,
    this.tMinVol = 0,
    this.tVolCurve = '',
    this.tOverflow = false,
    this.lx = 0,
    this.ly = 0,
  }) : demands = demands ?? [];

  bool get isJunction => kind == NodeKind.junction;
  bool get isTank => kind == NodeKind.tank;
  bool get isFixedHead => NodeKind.isFixedHead(kind);

  /// Toplam taban talebi (m³/s, çıkış +).
  double get baseDemand => demands.fold(0.0, (a, d) => a + d.q);

  /// Çıkış talepleri toplamı (m³/s).
  double get demandOut =>
      demands.fold(0.0, (a, d) => d.q > 0 ? a + d.q : a);

  /// Giriş (dış besleme) talepleri toplamı (m³/s, pozitif büyüklük).
  double get demandIn =>
      demands.fold(0.0, (a, d) => d.q < 0 ? a - d.q : a);

  /// Sabit yüklü düğümün hidrolik yükü (m) — F05-4: H = z + seviye + p/(ρg).
  double fixedHead(double rho) => switch (kind) {
        NodeKind.reservoir => elev + level + pSurf / (rho * gStd),
        NodeKind.pnode => elev + pSurf / (rho * gStd),
        NodeKind.tank => elev + tInit,
        _ => elev,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': kind,
        'x': x,
        'y': y,
        'z': elev,
        if (name.isNotEmpty) 'name': name,
        if (note.isNotEmpty) 'note': note,
        if (demands.isNotEmpty) 'dem': [for (final d in demands) d.toJson()],
        if (emitK != 0) 'emit': emitK,
        if (kind == NodeKind.reservoir) 'lvl': level,
        if (kind == NodeKind.reservoir || kind == NodeKind.pnode) 'ps': pSurf,
        if (headPattern.isNotEmpty) 'hpat': headPattern,
        if (kind == NodeKind.tank) ...{
          'ti': tInit,
          'tmin': tMin,
          'tmax': tMax,
          'td': tDiam,
          'tmv': tMinVol,
          if (tVolCurve.isNotEmpty) 'tvc': tVolCurve,
          if (tOverflow) 'tof': true,
        },
        if (lx != 0 || ly != 0) 'lx': lx,
        if (lx != 0 || ly != 0) 'ly': ly,
      };

  factory NetNode.fromJson(Map<String, dynamic> j) => NetNode(
        id: _s(j['id'], 'J?'),
        kind: _s(j['k'], NodeKind.junction),
        x: _d(j['x']),
        y: _d(j['y']),
        elev: _d(j['z']),
        name: _s(j['name']),
        note: _s(j['note']),
        demands: [for (final m in _maps(j['dem'])) NetDemand.fromJson(m)],
        emitK: _d(j['emit']),
        level: _d(j['lvl']),
        pSurf: _d(j['ps']),
        headPattern: _s(j['hpat']),
        tInit: _d(j['ti'], 2),
        tMin: _d(j['tmin'], 0.5),
        tMax: _d(j['tmax'], 4),
        tDiam: _d(j['td'], 5),
        tMinVol: _d(j['tmv']),
        tVolCurve: _s(j['tvc']),
        tOverflow: j['tof'] == true,
        lx: _d(j['lx']),
        ly: _d(j['ly']),
      );
}

// ---------------------------------------------------------------- bağlantılar

abstract final class LinkKind {
  static const pipe = 'pipe';
  static const pump = 'pump';
  static const valve = 'valve';
  static const all = [pipe, pump, valve];
}

/// Boru durumu.
abstract final class PipeStatus {
  static const open = 'open';
  static const closed = 'closed';

  /// Çekvalf (ters akışı engelle, AG-059).
  static const cv = 'cv';
}

/// Pompa modeli (F06-1).
abstract final class PumpModel {
  /// Debi–basma eğrisi (1, 3 veya çok noktalı).
  static const curve = 'curve';

  /// Sabit güç (W).
  static const power = 'power';

  /// Sabit debi: gereken basma yüksekliği çözülür (talep çiftiyle öykünülür).
  static const flow = 'flow';

  /// Sabit basma artışı: debi çözülür (neredeyse düz iki noktalı eğriyle öykünülür).
  static const head = 'head';
  static const all = [curve, power, flow, head];
}

/// Kontrol vanası türleri (EPANET 2.3).
abstract final class ValveType {
  /// Basınç düşürücü (çıkış basıncını sınırlar).
  static const prv = 'PRV';

  /// Basınç sürdürücü / geri basınç vanası (giriş basıncını korur).
  static const psv = 'PSV';

  /// Sabit basınç kırıcı (sabit kayıp bileşeni).
  static const pbv = 'PBV';

  /// Debi kontrol vanası.
  static const fcv = 'FCV';

  /// Kısma vanası (K ayarı).
  static const tcv = 'TCV';

  /// Genel amaçlı vana: debi–kayıp eğrisi (eğri kayıplı bileşen).
  static const gpv = 'GPV';

  /// Konum kontrollü vana (% açıklık + karakteristik eğri, 2.3).
  static const pcv = 'PCV';
  static const all = [prv, psv, pbv, fcv, tcv, gpv, pcv];

  /// Ayar basınç mı (Pa)?
  static bool isPressure(String t) => t == prv || t == psv || t == pbv;
}

/// Borudaki yerel kayıp kalemi (bağlantı elemanı veya K eşdeğerli bileşen).
///
/// kind: `k` (standart K, value = K), `cv` (value = Cv, US gpm/√psi),
/// `kv` (value = Kv, m³/h/√bar), `orifice` (value = d₀ m; kenar biçimi [edge], kenar ölçüsü
/// [edgeDim], pah açısı [bevel], mansap çapı [d2]; varsayılan keskin kenarlı, düz boru).
class NetFitting {
  String kind;
  String name;
  String ref; // katalog kimliği (lane D) — boş: elle
  double value;
  int n;
  bool on; // hesaba dahil (AG-060)
  String pos; // 's' boru başı / 'e' boru sonu (yalnız gösterim; EPANET tek K kullanır)

  // orifis
  String edge; // [OrificeEdge]
  double edgeDim; // m — yuvarlatma yarıçapı r / pah derinliği t / plaka kalınlığı t
  double bevel; // derece — pah açısı ψ
  double d2; // m — mansap çapı (0: boruyla aynı, [orificeDischarge]: tanka/atmosfere boşaltma)

  NetFitting({
    this.kind = 'k',
    this.name = '',
    this.ref = '',
    this.value = 0,
    this.n = 1,
    this.on = true,
    this.pos = 's',
    this.edge = OrificeEdge.sharp,
    this.edgeDim = 0,
    this.bevel = 45,
    this.d2 = 0,
  });

  /// Boru hızına göre eşdeğer K (çap [dPipe] m). F04-1, F04-13, F04-14, F04-17…21.
  double kFor(double dPipe) {
    if (!on || n <= 0) return 0;
    final double k1 = switch (kind) {
      'cv' => kFromKv(value * 0.86497767, dPipe),
      'kv' => kFromKv(value, dPipe),
      'orifice' => orificeK(value, dPipe, edge: edge, dim: edgeDim, psi: bevel, d2: d2),
      _ => value,
    };
    return k1 * n;
  }

  Map<String, dynamic> toJson() => {
        'k': kind,
        if (name.isNotEmpty) 'name': name,
        if (ref.isNotEmpty) 'ref': ref,
        'v': value,
        if (n != 1) 'n': n,
        if (!on) 'on': false,
        if (pos != 's') 'pos': pos,
        if (kind == 'orifice') ...{
          if (edge != OrificeEdge.sharp) 'eg': edge,
          if (edge != OrificeEdge.sharp) 'ed': edgeDim,
          if (edge == OrificeEdge.bevel) 'psi': bevel,
          if (d2 != 0) 'd2': d2,
        },
      };

  factory NetFitting.fromJson(Map<String, dynamic> j) => NetFitting(
        kind: _s(j['k'], 'k'),
        name: _s(j['name']),
        ref: _s(j['ref']),
        value: _d(j['v']),
        n: (j['n'] as num?)?.toInt() ?? 1,
        on: j['on'] != false,
        pos: _s(j['pos'], 's'),
        edge: OrificeEdge.all.contains(j['eg']) ? j['eg'] as String : OrificeEdge.sharp,
        edgeDim: _d(j['ed']),
        bevel: _d(j['psi'], 45),
        d2: _d(j['d2']),
      );
}

/// F04-14: Kv'den (m³/h/√bar) boru hızına göre eşdeğer K = 2.592e9·A²/Kv².
/// [d] boru iç çapı (m). Kv ≤ 0 → 0.
double kFromKv(double kv, double d) {
  if (kv <= 0 || d <= 0) return 0;
  final a = math.pi * d * d / 4;
  return 2.592e9 * a * a / (kv * kv);
}

/// F04-14 tersi: boru hızına göre K'dan Kv (m³/h/√bar).
double kvFromK(double k, double d) {
  if (k <= 0 || d <= 0) return 0;
  final a = math.pi * d * d / 4;
  return math.sqrt(2.592e9 * a * a / k);
}

/// F04-18 (düz boru, d₂ = d₁): keskin kenarlı orifis, boru hızına göre K = K₀/β⁴.
/// [d0] orifis çapı, [d] boru iç çapı (m). Geçersiz oran → 0.
double orificeSharpK(double d0, double d) => orificeK(d0, d);

/// F04-16: sprinkler K (L/dk/√bar) → SI emitter K (m³/s/√Pa).
double sprinklerKToSi(double kMetric) => kMetric / 60000 / math.sqrt(1e5);

/// SI emitter K (m³/s/√Pa) → sprinkler K (L/dk/√bar).
double sprinklerKFromSi(double kSi) => kSi * 60000 * math.sqrt(1e5);

class NetLink {
  String id;
  String kind;
  String from, to;
  List<List<double>> verts; // ara noktalar [x, y]
  String name;
  String note;

  // boru
  double length; // m
  double diam; // m (boru ve vana)
  double rough; // ε m (D-W)
  double? hwC; // Hazen-Williams C (boş: ε'dan tahmin)
  double? manN; // Manning n (boş: ε'dan tahmin)
  double minorK; // boru başındaki ek yerel kayıp katsayısı (bağlantı listesi dışında; pompa/vanada tek K)
  double minorKEnd; // boru sonundaki ek yerel kayıp katsayısı (yalnız boru)
  List<NetFitting> fittings;
  String status; // boru: open/closed/cv; pompa: open/closed; vana: active/open/closed
  String material; // gösterim (lane D kaydı)
  String size; // nominal ölçü etiketi
  String matRef; // veritabanı malzeme kimliği (et kalınlığı / ağırlık türetmek için; boş: bilinmiyor)

  // pompa
  String pumpModel;
  String curve; // pompa eğrisi (pompa) / kayıp eğrisi (GPV) / karakteristik (PCV)
  double power; // W
  double qFix; // m³/s
  double hFix; // m
  double speed;
  String speedPattern;
  String effCurve;
  double effFixed; // eğri yoksa sabit verim (0..1), 0 = bilinmiyor
  String npshrCurve;
  double price; // birim enerji fiyatı (para/kWh), 0 = genel fiyat
  String pricePattern;

  // vana
  String vtype;
  double setting; // PRV/PSV/PBV: Pa; FCV: m³/s; TCV: K; PCV: % açık

  // görünüm
  int? color; // ARGB
  double width; // çizgi kalınlık çarpanı

  NetLink({
    required this.id,
    this.kind = LinkKind.pipe,
    required this.from,
    required this.to,
    List<List<double>>? verts,
    this.name = '',
    this.note = '',
    this.length = 100,
    this.diam = 0.1,
    this.rough = 0.045e-3,
    this.hwC,
    this.manN,
    this.minorK = 0,
    this.minorKEnd = 0,
    List<NetFitting>? fittings,
    String? status,
    this.material = '',
    this.size = '',
    this.matRef = '',
    this.pumpModel = PumpModel.curve,
    this.curve = '',
    this.power = 0,
    this.qFix = 0,
    this.hFix = 0,
    this.speed = 1,
    this.speedPattern = '',
    this.effCurve = '',
    this.effFixed = 0,
    this.npshrCurve = '',
    this.price = 0,
    this.pricePattern = '',
    this.vtype = ValveType.prv,
    this.setting = 0,
    this.color,
    this.width = 1,
  })  : verts = verts ?? [],
        fittings = fittings ?? [],
        status = status ??
            (kind == LinkKind.valve ? 'active' : PipeStatus.open);

  bool get isPipe => kind == LinkKind.pipe;
  bool get isPump => kind == LinkKind.pump;
  bool get isValve => kind == LinkKind.valve;

  /// EPANET'e yazılacak toplam yerel kayıp katsayısı: baş + son (EPANET tek K kullanır).
  double get totalK => kStart + kEnd;

  /// Boru başındaki yerel kayıp K'sı: [minorK] + başa konmuş (`pos` ≠ 'e') elemanlar.
  double get kStart =>
      minorK + fittings.fold(0.0, (a, f) => f.pos == 'e' ? a : a + f.kFor(diam));

  /// Boru sonundaki yerel kayıp K'sı: [minorKEnd] + sona konmuş (`pos` = 'e') elemanlar.
  double get kEnd =>
      minorKEnd + fittings.fold(0.0, (a, f) => f.pos == 'e' ? a + f.kFor(diam) : a);

  /// Hazen-Williams C: verilmişse o, yoksa ε'dan yaklaşık ([hwFromEps]).
  double get hwCEff => hwC ?? hwFromEps(rough);

  /// Manning n: verilmişse o, yoksa ε'dan yaklaşık ([manningFromEps]).
  double get manNEff => manN ?? manningFromEps(rough);

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': kind,
        'a': from,
        'b': to,
        if (verts.isNotEmpty) 'v': verts,
        if (name.isNotEmpty) 'name': name,
        if (note.isNotEmpty) 'note': note,
        if (kind == LinkKind.pipe) ...{
          'L': length,
          'e': rough,
          if (hwC != null) 'C': hwC,
          if (manN != null) 'n': manN,
          if (fittings.isNotEmpty) 'fit': [for (final f in fittings) f.toJson()],
          if (material.isNotEmpty) 'mat': material,
          if (size.isNotEmpty) 'size': size,
          if (matRef.isNotEmpty) 'mref': matRef,
          if (minorKEnd != 0) 'Ke': minorKEnd,
        },
        if (kind != LinkKind.pump) 'D': diam,
        if (kind != LinkKind.pump && minorK != 0) 'K': minorK,
        'st': status,
        if (kind == LinkKind.pump) ...{
          'pm': pumpModel,
          if (curve.isNotEmpty) 'crv': curve,
          if (power != 0) 'pw': power,
          if (qFix != 0) 'qf': qFix,
          if (hFix != 0) 'hf': hFix,
          if (speed != 1) 'spd': speed,
          if (speedPattern.isNotEmpty) 'spat': speedPattern,
          if (effCurve.isNotEmpty) 'eff': effCurve,
          if (effFixed != 0) 'effx': effFixed,
          if (npshrCurve.isNotEmpty) 'npshr': npshrCurve,
          if (price != 0) 'pr': price,
          if (pricePattern.isNotEmpty) 'prp': pricePattern,
        },
        if (kind == LinkKind.valve) ...{
          'vt': vtype,
          'set': setting,
          if (curve.isNotEmpty) 'crv': curve,
        },
        if (color != null) 'col': color,
        if (width != 1) 'w': width,
      };

  factory NetLink.fromJson(Map<String, dynamic> j) {
    final kind = _s(j['k'], LinkKind.pipe);
    return NetLink(
      id: _s(j['id'], 'P?'),
      kind: kind,
      from: _s(j['a']),
      to: _s(j['b']),
      verts: [
        for (final v in (j['v'] as List?) ?? const [])
          [for (final c in v as List) (c as num).toDouble()]
      ],
      name: _s(j['name']),
      note: _s(j['note']),
      length: _d(j['L'], 100),
      diam: _d(j['D'], 0.1),
      rough: _d(j['e'], 0.045e-3),
      hwC: _dn(j['C']),
      manN: _dn(j['n']),
      minorK: _d(j['K']),
      minorKEnd: _d(j['Ke']),
      fittings: [for (final m in _maps(j['fit'])) NetFitting.fromJson(m)],
      status: j['st'] as String?,
      material: _s(j['mat']),
      size: _s(j['size']),
      matRef: _s(j['mref']),
      pumpModel: _s(j['pm'], PumpModel.curve),
      curve: _s(j['crv']),
      power: _d(j['pw']),
      qFix: _d(j['qf']),
      hFix: _d(j['hf']),
      speed: _d(j['spd'], 1),
      speedPattern: _s(j['spat']),
      effCurve: _s(j['eff']),
      effFixed: _d(j['effx']),
      npshrCurve: _s(j['npshr']),
      price: _d(j['pr']),
      pricePattern: _s(j['prp']),
      vtype: _s(j['vt'], ValveType.prv),
      setting: _d(j['set']),
      color: (j['col'] as num?)?.toInt(),
      width: _d(j['w'], 1),
    );
  }
}

/// ε (m) → yaklaşık Hazen-Williams C. Yaygın malzeme eşleşmelerine dayanan basamaklı
/// tahmin (genel bilgi): plastik/çok düzgün 150, bakır/paslanmaz 140, yeni çelik 130,
/// galvaniz 120, dökme demir 110–100, eski/beton 90–80. Hassas karşılaştırmada C'yi girin.
double hwFromEps(double eps) {
  final mm = eps * 1000;
  if (mm <= 0.003) return 150;
  if (mm <= 0.01) return 140;
  if (mm <= 0.06) return 130;
  if (mm <= 0.16) return 120;
  if (mm <= 0.3) return 110;
  if (mm <= 0.6) return 100;
  if (mm <= 1.5) return 90;
  return 80;
}

/// ε (m) → yaklaşık Manning n (Strickler: n ≈ ε^(1/6)/21.1, ε m; alt sınır 0.009).
double manningFromEps(double eps) {
  if (eps <= 0) return 0.009;
  return math.max(0.009, math.pow(eps, 1 / 6) / 21.1);
}

// ---------------------------------------------------------------- eğri, desen, kontrol

abstract final class CurveType {
  static const pump = 'pump'; // x: Q m³/s, y: H m
  static const eff = 'eff'; // x: Q m³/s, y: verim %
  static const vol = 'vol'; // x: seviye m, y: hacim m³
  static const hloss = 'hloss'; // x: Q m³/s, y: kayıp m
  static const valve = 'valve'; // x: % açık, y: % (PCV)
  static const npshr = 'npshr'; // x: Q m³/s, y: NPSHr m (yalnız sonuç kontrolü)
  static const all = [pump, eff, vol, hloss, valve, npshr];
}

class NetCurve {
  String id;
  String type;
  List<List<double>> pts; // [[x, y], ...]
  String note;

  NetCurve({required this.id, this.type = CurveType.pump, List<List<double>>? pts, this.note = ''})
      : pts = pts ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        't': type,
        'p': pts,
        if (note.isNotEmpty) 'note': note,
      };

  factory NetCurve.fromJson(Map<String, dynamic> j) => NetCurve(
        id: _s(j['id'], 'C?'),
        type: _s(j['t'], CurveType.pump),
        pts: [
          for (final v in (j['p'] as List?) ?? const [])
            [for (final c in v as List) (c as num).toDouble()]
        ],
        note: _s(j['note']),
      );

  /// Doğrusal ara değer (uçlarda sabit). Nokta yoksa null.
  double? at(double x) {
    if (pts.isEmpty) return null;
    if (x <= pts.first[0]) return pts.first[1];
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      if (x <= b[0]) {
        final dx = b[0] - a[0];
        return dx == 0 ? b[1] : a[1] + (b[1] - a[1]) * (x - a[0]) / dx;
      }
    }
    return pts.last[1];
  }
}

class NetPattern {
  String id;
  List<double> mult;
  String note;

  NetPattern({required this.id, List<double>? mult, this.note = ''}) : mult = mult ?? [1];

  Map<String, dynamic> toJson() =>
      {'id': id, 'm': mult, if (note.isNotEmpty) 'note': note};

  factory NetPattern.fromJson(Map<String, dynamic> j) => NetPattern(
      id: _s(j['id'], '1'), mult: _nums(j['m']), note: _s(j['note']));
}

/// Basit kontrol (EPANET [CONTROLS]).
///
/// action: `open` | `closed` | `set` ([setting] SI: pompa hızı oranı, vana ayarı birimi
/// vana türüne göre). cond: `above` | `below` (düğüm [node]: tankta seviye m, birleşimde
/// basınç Pa), `time` (simülasyon başından s), `clock` (günün saati s).
class NetControl {
  String link;
  String action;
  double setting;
  String cond;
  String node;
  double value;
  bool enabled;

  NetControl({
    required this.link,
    this.action = 'open',
    this.setting = 0,
    this.cond = 'above',
    this.node = '',
    this.value = 0,
    this.enabled = true,
  });

  Map<String, dynamic> toJson() => {
        'l': link,
        'a': action,
        if (action == 'set') 's': setting,
        'c': cond,
        if (node.isNotEmpty) 'n': node,
        'v': value,
        if (!enabled) 'en': false,
      };

  factory NetControl.fromJson(Map<String, dynamic> j) => NetControl(
        link: _s(j['l']),
        action: _s(j['a'], 'open'),
        setting: _d(j['s']),
        cond: _s(j['c'], 'above'),
        node: _s(j['n']),
        value: _d(j['v']),
        enabled: j['en'] != false,
      );
}

/// Çizim üzerindeki serbest metin (AG-043).
class NetLabel {
  double x, y;
  String text;
  double size; // yazı boyutu çarpanı
  String anchor; // bağlı düğüm (boş: serbest)

  NetLabel({this.x = 0, this.y = 0, this.text = '', this.size = 1, this.anchor = ''});

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        't': text,
        if (size != 1) 's': size,
        if (anchor.isNotEmpty) 'an': anchor,
      };

  factory NetLabel.fromJson(Map<String, dynamic> j) => NetLabel(
        x: _d(j['x']),
        y: _d(j['y']),
        text: _s(j['t']),
        size: _d(j['s'], 1),
        anchor: _s(j['an']),
      );
}

// ---------------------------------------------------------------- seçenekler

abstract final class HeadlossFormula {
  static const dw = 'DW';
  static const hw = 'HW';
  static const cm = 'CM';
  static const all = [dw, hw, cm];

  /// EPANET anahtar sözcüğü.
  static String epanet(String f) => switch (f) {
        hw => 'H-W',
        cm => 'C-M',
        _ => 'D-W',
      };
}

class NetOptions {
  String headloss;
  int trials;
  double accuracy;
  bool unbalancedContinue;
  int unbalancedExtra;
  String demandModel; // DDA | PDA
  double pdaMin; // Pa
  double pdaReq; // Pa
  double pdaExp;
  double emitterExp;
  double demandMult;
  int duration; // s (0 = kararlı hal)
  int hydStep; // s
  int reportStep; // s
  int patternStep; // s
  int startClock; // s (günün saati)
  double energyPrice; // para/kWh
  String energyPattern;
  double demandCharge;
  double pumpEff; // genel pompa verimi (%)

  NetOptions({
    this.headloss = HeadlossFormula.dw,
    this.trials = 200,
    this.accuracy = 0.0001,
    this.unbalancedContinue = true,
    this.unbalancedExtra = 10,
    this.demandModel = 'DDA',
    this.pdaMin = 0,
    this.pdaReq = 1e5,
    this.pdaExp = 0.5,
    this.emitterExp = 0.5,
    this.demandMult = 1,
    this.duration = 0,
    this.hydStep = 3600,
    this.reportStep = 3600,
    this.patternStep = 3600,
    this.startClock = 0,
    this.energyPrice = 0,
    this.energyPattern = '',
    this.demandCharge = 0,
    this.pumpEff = 75,
  });

  bool get isEps => duration > 0;

  Map<String, dynamic> toJson() => {
        'hl': headloss,
        'tr': trials,
        'acc': accuracy,
        'ubc': unbalancedContinue,
        'ubn': unbalancedExtra,
        'dm': demandModel,
        'pmin': pdaMin,
        'preq': pdaReq,
        'pexp': pdaExp,
        'eexp': emitterExp,
        'dmul': demandMult,
        'dur': duration,
        'hs': hydStep,
        'rs': reportStep,
        'ps': patternStep,
        'sc': startClock,
        'ep': energyPrice,
        if (energyPattern.isNotEmpty) 'epp': energyPattern,
        'dc': demandCharge,
        'peff': pumpEff,
      };

  factory NetOptions.fromJson(Map<String, dynamic> j) => NetOptions(
        headloss: _s(j['hl'], HeadlossFormula.dw),
        trials: (j['tr'] as num?)?.toInt() ?? 200,
        accuracy: _d(j['acc'], 0.0001),
        unbalancedContinue: j['ubc'] != false,
        unbalancedExtra: (j['ubn'] as num?)?.toInt() ?? 10,
        demandModel: _s(j['dm'], 'DDA'),
        pdaMin: _d(j['pmin']),
        pdaReq: _d(j['preq'], 1e5),
        pdaExp: _d(j['pexp'], 0.5),
        emitterExp: _d(j['eexp'], 0.5),
        demandMult: _d(j['dmul'], 1),
        duration: (j['dur'] as num?)?.toInt() ?? 0,
        hydStep: (j['hs'] as num?)?.toInt() ?? 3600,
        reportStep: (j['rs'] as num?)?.toInt() ?? 3600,
        patternStep: (j['ps'] as num?)?.toInt() ?? 3600,
        startClock: (j['sc'] as num?)?.toInt() ?? 0,
        energyPrice: _d(j['ep']),
        energyPattern: _s(j['epp']),
        demandCharge: _d(j['dc']),
        pumpEff: _d(j['peff'], 75),
      );
}

/// Sonuç sonrası kontrol eşikleri (AG-143, AG-148). Varsayılanlar ayarlardan gelebilir.
class NetLimits {
  double pMin; // Pa — altı uyarı (düşük basınç)
  double pMax; // Pa — üstü uyarı
  double vMax; // m/s
  double vMin; // m/s (çökelme / durgunluk, 0 = kapalı)
  double hfMax; // m/km birim kayıp üst sınırı (0 = kapalı)
  double npshMargin; // NPSHa < NPSHr·(1+marj) uyarısı (oran, 0.2 = %20)

  NetLimits({
    this.pMin = 1.0e5,
    this.pMax = 10e5,
    this.vMax = 3.0,
    this.vMin = 0,
    this.hfMax = 0,
    this.npshMargin = 0.2,
  });

  Map<String, dynamic> toJson() => {
        'pmin': pMin,
        'pmax': pMax,
        'vmax': vMax,
        'vmin': vMin,
        'hfmax': hfMax,
        'npsh': npshMargin,
      };

  factory NetLimits.fromJson(Map<String, dynamic> j) => NetLimits(
        pMin: _d(j['pmin'], 1.0e5),
        pMax: _d(j['pmax'], 10e5),
        vMax: _d(j['vmax'], 3.0),
        vMin: _d(j['vmin']),
        hfMax: _d(j['hfmax']),
        npshMargin: _d(j['npsh'], 0.2),
      );
}

/// Çizim görünümü (kalıcı tercihler).
class NetView {
  double cx, cy; // görünüm merkezi (model m)
  double scale; // px / m
  double grid; // ızgara aralığı (m)
  bool snap;
  bool iso; // izometrik ızgara (AG-024)
  String colorBy; // sonuç renk ölçütü
  bool showIds;
  bool showValues;
  bool showArrows;
  String bgImage; // data URI (arka plan izleme görseli, AG-044)
  double bgX, bgY, bgW, bgOpacity;

  NetView({
    this.cx = 0,
    this.cy = 0,
    this.scale = 4,
    this.grid = 10,
    this.snap = true,
    this.iso = false,
    this.colorBy = 'velocity',
    this.showIds = true,
    this.showValues = true,
    this.showArrows = true,
    this.bgImage = '',
    this.bgX = 0,
    this.bgY = 0,
    this.bgW = 100,
    this.bgOpacity = 0.5,
  });

  Map<String, dynamic> toJson() => {
        'cx': cx,
        'cy': cy,
        'sc': scale,
        'g': grid,
        'snap': snap,
        'iso': iso,
        'cb': colorBy,
        'ids': showIds,
        'val': showValues,
        'arr': showArrows,
        if (bgImage.isNotEmpty) ...{
          'bg': bgImage,
          'bgx': bgX,
          'bgy': bgY,
          'bgw': bgW,
          'bgo': bgOpacity,
        },
      };

  factory NetView.fromJson(Map<String, dynamic> j) => NetView(
        cx: _d(j['cx']),
        cy: _d(j['cy']),
        scale: _d(j['sc'], 4),
        grid: _d(j['g'], 10),
        snap: j['snap'] != false,
        iso: j['iso'] == true,
        colorBy: _s(j['cb'], 'velocity'),
        showIds: j['ids'] != false,
        showValues: j['val'] != false,
        showArrows: j['arr'] != false,
        bgImage: _s(j['bg']),
        bgX: _d(j['bgx']),
        bgY: _d(j['bgy']),
        bgW: _d(j['bgw'], 100),
        bgOpacity: _d(j['bgo'], 0.5),
      );
}

/// Yeni öğeler için varsayılanlar (AG-056, AG-057, AG-128).
class NetDefaults {
  double pipeLength; // m (0 = çizimden)
  double pipeDiam;
  double pipeRough;
  String material;
  String size;
  double elev;

  NetDefaults({
    this.pipeLength = 0,
    this.pipeDiam = 0.1023,
    this.pipeRough = 0.045e-3,
    this.material = '',
    this.size = '',
    this.elev = 0,
  });

  Map<String, dynamic> toJson() => {
        'L': pipeLength,
        'D': pipeDiam,
        'e': pipeRough,
        if (material.isNotEmpty) 'mat': material,
        if (size.isNotEmpty) 'size': size,
        'z': elev,
      };

  factory NetDefaults.fromJson(Map<String, dynamic> j) => NetDefaults(
        pipeLength: _d(j['L']),
        pipeDiam: _d(j['D'], 0.1023),
        pipeRough: _d(j['e'], 0.045e-3),
        material: _s(j['mat']),
        size: _s(j['size']),
        elev: _d(j['z']),
      );
}

// ---------------------------------------------------------------- ağ

class Network {
  static const schema = 1;

  String title;
  String notes;
  List<NetNode> nodes;
  List<NetLink> links;
  List<NetCurve> curves;
  List<NetPattern> patterns;
  List<NetControl> controls;
  String rules; // ham EPANET [RULES] metni (ileri düzey)
  List<NetLabel> labels;
  NetOptions options;
  NetLimits limits;
  NetFluid fluid;
  NetView view;
  NetDefaults defaults;

  Network({
    this.title = '',
    this.notes = '',
    List<NetNode>? nodes,
    List<NetLink>? links,
    List<NetCurve>? curves,
    List<NetPattern>? patterns,
    List<NetControl>? controls,
    this.rules = '',
    List<NetLabel>? labels,
    NetOptions? options,
    NetLimits? limits,
    NetFluid? fluid,
    NetView? view,
    NetDefaults? defaults,
  })  : nodes = nodes ?? [],
        links = links ?? [],
        curves = curves ?? [],
        patterns = patterns ?? [],
        controls = controls ?? [],
        labels = labels ?? [],
        options = options ?? NetOptions(),
        limits = limits ?? NetLimits(),
        fluid = fluid ?? NetFluid(),
        view = view ?? NetView(),
        defaults = defaults ?? NetDefaults();

  // ---- JSON

  Map<String, dynamic> toJson() => {
        'v': schema,
        if (title.isNotEmpty) 'title': title,
        if (notes.isNotEmpty) 'notes': notes,
        'nodes': [for (final n in nodes) n.toJson()],
        'links': [for (final l in links) l.toJson()],
        if (curves.isNotEmpty) 'curves': [for (final c in curves) c.toJson()],
        if (patterns.isNotEmpty) 'pats': [for (final p in patterns) p.toJson()],
        if (controls.isNotEmpty) 'ctl': [for (final c in controls) c.toJson()],
        if (rules.isNotEmpty) 'rules': rules,
        if (labels.isNotEmpty) 'labels': [for (final l in labels) l.toJson()],
        'opt': options.toJson(),
        'lim': limits.toJson(),
        'fluid': fluid.toJson(),
        'view': view.toJson(),
        'def': defaults.toJson(),
      };

  factory Network.fromJson(Map<String, dynamic> j) => Network(
        title: _s(j['title']),
        notes: _s(j['notes']),
        nodes: [for (final m in _maps(j['nodes'])) NetNode.fromJson(m)],
        links: [for (final m in _maps(j['links'])) NetLink.fromJson(m)],
        curves: [for (final m in _maps(j['curves'])) NetCurve.fromJson(m)],
        patterns: [for (final m in _maps(j['pats'])) NetPattern.fromJson(m)],
        controls: [for (final m in _maps(j['ctl'])) NetControl.fromJson(m)],
        rules: _s(j['rules']),
        labels: [for (final m in _maps(j['labels'])) NetLabel.fromJson(m)],
        options: NetOptions.fromJson(Map<String, dynamic>.from(j['opt'] as Map? ?? const {})),
        limits: NetLimits.fromJson(Map<String, dynamic>.from(j['lim'] as Map? ?? const {})),
        fluid: NetFluid.fromJson(Map<String, dynamic>.from(j['fluid'] as Map? ?? const {})),
        view: NetView.fromJson(Map<String, dynamic>.from(j['view'] as Map? ?? const {})),
        defaults:
            NetDefaults.fromJson(Map<String, dynamic>.from(j['def'] as Map? ?? const {})),
      );

  /// `Project.ext` içinden okur (yoksa boş ağ).
  static Network fromExt(Map<String, dynamic> ext) {
    final m = ext['network'];
    if (m is Map) return Network.fromJson(Map<String, dynamic>.from(m));
    return Network();
  }

  /// `Project.ext` içine yazar.
  void writeExt(Map<String, dynamic> ext) => ext['network'] = toJson();

  /// Derin kopya.
  Network copy() => Network.fromJson(toJson());

  // ---- arama

  NetNode? node(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  NetLink? link(String id) {
    for (final l in links) {
      if (l.id == id) return l;
    }
    return null;
  }

  NetCurve? curveById(String id) {
    for (final c in curves) {
      if (c.id == id) return c;
    }
    return null;
  }

  NetPattern? patternById(String id) {
    for (final p in patterns) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Düğüme bağlı bağlantılar.
  List<NetLink> linksAt(String nodeId) =>
      [for (final l in links) if (l.from == nodeId || l.to == nodeId) l];

  /// Bağlantının diğer ucu.
  String otherEnd(NetLink l, String nodeId) => l.from == nodeId ? l.to : l.from;

  int get pipeCount => links.where((l) => l.isPipe).length;

  // ---- kimlik üretimi

  /// [prefix] ile başlayan kimliklerden sonraki boş numara (J1, J2 …).
  String nextId(String prefix) {
    final used = <String>{for (final n in nodes) n.id, for (final l in links) l.id};
    var maxN = 0;
    final re = RegExp('^${RegExp.escape(prefix)}(\\d+)\$');
    for (final id in used) {
      final m = re.firstMatch(id);
      if (m != null) maxN = math.max(maxN, int.parse(m.group(1)!));
    }
    var n = maxN + 1;
    while (used.contains('$prefix$n')) {
      n++;
    }
    return '$prefix$n';
  }

  /// Düğüm türüne göre kimlik öneki.
  static String nodePrefix(String kind) => switch (kind) {
        NodeKind.reservoir => 'R',
        NodeKind.pnode => 'E',
        NodeKind.tank => 'T',
        _ => 'J',
      };

  /// Bağlantı türüne göre kimlik öneki.
  static String linkPrefix(String kind) => switch (kind) {
        LinkKind.pump => 'PU',
        LinkKind.valve => 'V',
        _ => 'P',
      };

  String nextCurveId(String type) {
    final prefix = switch (type) {
      CurveType.eff => 'E',
      CurveType.vol => 'VC',
      CurveType.hloss => 'HL',
      CurveType.valve => 'VK',
      CurveType.npshr => 'NP',
      _ => 'C',
    };
    var n = 1;
    while (curveById('$prefix$n') != null) {
      n++;
    }
    return '$prefix$n';
  }

  // ---- düzenleme işlemleri (saf; geri al/yinele editörde JSON anlık görüntüsüyle)

  /// Yeni düğüm ekler ve döndürür.
  NetNode addNode(String kind, double x, double y, {double? elev}) {
    final n = NetNode(
      id: nextId(nodePrefix(kind)),
      kind: kind,
      x: x,
      y: y,
      elev: elev ?? defaults.elev,
    );
    if (kind == NodeKind.reservoir) n.level = 0;
    nodes.add(n);
    return n;
  }

  /// İki düğüm arasına boru ekler. [length] verilmezse varsayılan ya da çizim uzunluğu.
  NetLink addPipe(String from, String to, {double? length}) {
    final a = node(from)!, b = node(to)!;
    final plan = math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
    final l = NetLink(
      id: nextId('P'),
      from: from,
      to: to,
      length: length ??
          (defaults.pipeLength > 0 ? defaults.pipeLength : math.max(plan, 0.1)),
      diam: defaults.pipeDiam,
      rough: defaults.pipeRough,
      material: defaults.material,
      size: defaults.size,
    );
    links.add(l);
    return l;
  }

  /// Düğümü ve bağlı bağlantıları siler (AG-039).
  void removeNode(String id) {
    links.removeWhere((l) => l.from == id || l.to == id);
    nodes.removeWhere((n) => n.id == id);
    controls.removeWhere((c) => c.node == id);
  }

  void removeLink(String id) {
    links.removeWhere((l) => l.id == id);
    controls.removeWhere((c) => c.link == id);
  }

  /// Bağlantının yönünü çevirir (çizim yönü = pozitif akış yönü, AG-030/AG-145).
  void reverseLink(String id) {
    final l = link(id);
    if (l == null) return;
    final t = l.from;
    l.from = l.to;
    l.to = t;
    l.verts = l.verts.reversed.toList();
    if (l.isPipe) {
      // baş/son yerel kayıpları da yer değiştirir (borunun fiziksel ucu aynı kalır)
      final k = l.minorK;
      l.minorK = l.minorKEnd;
      l.minorKEnd = k;
      for (final f in l.fittings) {
        f.pos = f.pos == 'e' ? 's' : 'e';
      }
    }
  }

  /// Bağlantının bir ucunu ([atStart]: başlangıç ucu) başka bir düğüme taşır (sil + yeniden
  /// çiz yerine). Uç zaten o düğümdeyse ya da taşıma bağlantıyı tek düğüme bağlayacaksa
  /// (`from == to`) ya da düğüm yoksa false döner ve hiçbir şey değişmez.
  ///
  /// Boru uzunluğu çizimden geliyorsa (eski plan uzunluğuyla %1 içinde) yeni plan
  /// uzunluğuna güncellenir; elle girilmiş uzunluk korunur. Ara noktalar korunur.
  bool reconnectLink(String linkId, {required bool atStart, required String nodeId}) {
    final l = link(linkId);
    final n = node(nodeId);
    if (l == null || n == null) return false;
    final other = atStart ? l.to : l.from;
    final cur = atStart ? l.from : l.to;
    if (nodeId == other || nodeId == cur) return false;
    double plan(String a, String b) {
      final na = node(a), nb = node(b);
      if (na == null || nb == null) return 0;
      final pts = [
        [na.x, na.y],
        ...l.verts,
        [nb.x, nb.y]
      ];
      var s = 0.0;
      for (var i = 0; i < pts.length - 1; i++) {
        s += math.sqrt(math.pow(pts[i + 1][0] - pts[i][0], 2) + math.pow(pts[i + 1][1] - pts[i][1], 2));
      }
      return s;
    }

    final before = plan(l.from, l.to);
    if (atStart) {
      l.from = nodeId;
    } else {
      l.to = nodeId;
    }
    if (l.isPipe && before > 0 && (l.length - before).abs() <= 0.01 * before) {
      final after = plan(l.from, l.to);
      if (after > 0) l.length = after;
    }
    return true;
  }

  /// Boruyu [x],[y] noktasına yakın bir yeni birleşim düğümüyle ikiye böler (AG-210).
  /// Uzunluk, bölme noktasının izdüşüm oranıyla paylaştırılır; çap, pürüzlülük ve
  /// durum korunur; baştaki yerel kayıplar ilk parçada, sondakiler (`pos` = 'e',
  /// [NetLink.minorKEnd]) ikinci parçada kalır. Yeni düğümü döndürür.
  NetNode? splitPipe(String linkId, double x, double y) {
    final l = link(linkId);
    if (l == null || !l.isPipe) return null;
    final a = node(l.from)!, b = node(l.to)!;
    final pts = [
      [a.x, a.y],
      ...l.verts,
      [b.x, b.y]
    ];
    // en yakın parça ve izdüşüm
    var best = double.infinity, bestSeg = 0, bestT = 0.5;
    var total = 0.0;
    final segLen = <double>[];
    for (var i = 0; i < pts.length - 1; i++) {
      final p = pts[i], q = pts[i + 1];
      final dx = q[0] - p[0], dy = q[1] - p[1];
      final len2 = dx * dx + dy * dy;
      segLen.add(math.sqrt(len2));
      total += segLen.last;
      final t = len2 == 0 ? 0.0 : (((x - p[0]) * dx + (y - p[1]) * dy) / len2).clamp(0.0, 1.0);
      final px = p[0] + t * dx, py = p[1] + t * dy;
      final d2 = (px - x) * (px - x) + (py - y) * (py - y);
      if (d2 < best) {
        best = d2;
        bestSeg = i;
        bestT = t.toDouble();
      }
    }
    var along = 0.0;
    for (var i = 0; i < bestSeg; i++) {
      along += segLen[i];
    }
    along += segLen[bestSeg] * bestT;
    final frac = total > 0 ? (along / total).clamp(0.05, 0.95) : 0.5;
    final p = pts[bestSeg], q = pts[bestSeg + 1];
    final nx = p[0] + (q[0] - p[0]) * bestT, ny = p[1] + (q[1] - p[1]) * bestT;
    final n = NetNode(
      id: nextId('J'),
      x: nx,
      y: ny,
      elev: a.elev + (b.elev - a.elev) * frac,
    );
    nodes.add(n);
    final second = NetLink.fromJson(l.toJson())
      ..id = nextId('P')
      ..from = n.id
      ..length = l.length * (1 - frac)
      ..fittings = [for (final f in l.fittings) if (f.pos == 'e') NetFitting.fromJson(f.toJson())]
      ..minorK = 0
      ..verts = [for (final v in pts.sublist(bestSeg + 1, pts.length - 1)) [...v]];
    l
      ..to = n.id
      ..minorKEnd = 0
      ..fittings = [for (final f in l.fittings) if (f.pos != 'e') f]
      ..length = l.length * frac
      ..verts = [for (final v in pts.sublist(1, bestSeg + 1)) [...v]];
    links.insert(links.indexOf(l) + 1, second);
    return n;
  }

  /// [removeId] düğümünü [keepId] düğümüne birleştirir (AG-033). Aradaki doğrudan
  /// bağlantılar silinir; diğer bağlantılar [keepId]'e taşınır.
  void mergeNodes(String keepId, String removeId) {
    if (keepId == removeId) return;
    links.removeWhere((l) =>
        (l.from == keepId && l.to == removeId) || (l.from == removeId && l.to == keepId));
    for (final l in links) {
      if (l.from == removeId) l.from = keepId;
      if (l.to == removeId) l.to = keepId;
    }
    final keep = node(keepId), rem = node(removeId);
    if (keep != null && rem != null && keep.isJunction) {
      keep.demands.addAll(rem.demands);
    }
    for (final c in controls) {
      if (c.node == removeId) c.node = keepId;
    }
    nodes.removeWhere((n) => n.id == removeId);
  }

  /// Boruya pompa ya da vana yerleştirir: boru [atStart] ise başında, değilse sonunda
  /// kısa bir bağlantı olarak (yeni ara düğümle). Yeni bileşeni döndürür.
  ///
  /// Pompa kotu başlangıç düğümünden (AG-090), PRV kotu bitiş düğümünden alınır.
  NetLink? insertOnPipe(String linkId, String kind, {bool atStart = true, String vtype = ValveType.prv}) {
    final l = link(linkId);
    if (l == null || !l.isPipe || kind == LinkKind.pipe) return null;
    final a = node(l.from)!, b = node(l.to)!;
    final tx = (l.verts.isNotEmpty ? (atStart ? l.verts.first[0] : l.verts.last[0]) : (atStart ? b.x : a.x));
    final ty = (l.verts.isNotEmpty ? (atStart ? l.verts.first[1] : l.verts.last[1]) : (atStart ? b.y : a.y));
    final base = atStart ? a : b;
    final dx = tx - base.x, dy = ty - base.y;
    final dl = math.sqrt(dx * dx + dy * dy);
    final off = dl > 0 ? math.min(dl * 0.25, math.max(view.grid, 1.0)) : 1.0;
    final ux = dl > 0 ? dx / dl : 1.0, uy = dl > 0 ? dy / dl : 0.0;
    final m = NetNode(
      id: nextId('J'),
      x: base.x + ux * off,
      y: base.y + uy * off,
      elev: base.elev,
    );
    nodes.add(m);
    final comp = NetLink(
      id: nextId(linkPrefix(kind)),
      kind: kind,
      from: atStart ? a.id : m.id,
      to: atStart ? m.id : b.id,
      diam: l.diam,
      vtype: vtype,
    );
    if (atStart) {
      l.from = m.id;
    } else {
      l.to = m.id;
    }
    links.insert(links.indexOf(l) + (atStart ? 0 : 1), comp);
    return comp;
  }

  /// Seçili düğümleri ve aralarındaki bağlantıları kopyalar, kimlikleri yenileyerek
  /// [dx],[dy] kaydırmayla ekler (AG-036). Eski→yeni düğüm kimlik eşlemesini döndürür.
  Map<String, String> duplicate(Set<String> nodeIds, double dx, double dy) {
    final map = <String, String>{};
    for (final id in nodeIds) {
      final n = node(id);
      if (n == null) continue;
      final c = NetNode.fromJson(n.toJson())
        ..id = nextId(nodePrefix(n.kind))
        ..x = n.x + dx
        ..y = n.y + dy;
      nodes.add(c);
      map[id] = c.id;
    }
    for (final l in [...links]) {
      if (map.containsKey(l.from) && map.containsKey(l.to)) {
        final c = NetLink.fromJson(l.toJson())
          ..id = nextId(linkPrefix(l.kind))
          ..from = map[l.from]!
          ..to = map[l.to]!
          ..verts = [
            for (final v in l.verts) [v[0] + dx, v[1] + dy]
          ];
        links.add(c);
      }
    }
    return map;
  }

  /// Düğüm kümesini merkez etrafında aynalar (AG-037). [horizontal]: sol-sağ.
  void mirror(Set<String> nodeIds, {bool horizontal = true}) {
    final sel = [for (final n in nodes) if (nodeIds.contains(n.id)) n];
    if (sel.isEmpty) return;
    final cx = sel.fold(0.0, (a, n) => a + n.x) / sel.length;
    final cy = sel.fold(0.0, (a, n) => a + n.y) / sel.length;
    for (final n in sel) {
      if (horizontal) {
        n.x = 2 * cx - n.x;
      } else {
        n.y = 2 * cy - n.y;
      }
    }
    for (final l in links) {
      if (nodeIds.contains(l.from) && nodeIds.contains(l.to)) {
        for (final v in l.verts) {
          if (horizontal) {
            v[0] = 2 * cx - v[0];
          } else {
            v[1] = 2 * cy - v[1];
          }
        }
      }
    }
  }

  /// Kimliği değiştirir ve tüm başvuruları günceller. Çakışma/geçersizse false.
  bool renameNode(String oldId, String newId) {
    if (oldId == newId) return true;
    if (!isValidNetId(newId) || node(newId) != null || link(newId) != null) return false;
    final n = node(oldId);
    if (n == null) return false;
    n.id = newId;
    for (final l in links) {
      if (l.from == oldId) l.from = newId;
      if (l.to == oldId) l.to = newId;
    }
    for (final c in controls) {
      if (c.node == oldId) c.node = newId;
    }
    return true;
  }

  bool renameLink(String oldId, String newId) {
    if (oldId == newId) return true;
    if (!isValidNetId(newId) || node(newId) != null || link(newId) != null) return false;
    final l = link(oldId);
    if (l == null) return false;
    l.id = newId;
    for (final c in controls) {
      if (c.link == oldId) c.link = newId;
    }
    return true;
  }

  /// Çizim sınırları [minX, minY, maxX, maxY]; boşsa null.
  List<double>? bounds() {
    if (nodes.isEmpty) return null;
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    void add(double x, double y) {
      x0 = math.min(x0, x);
      y0 = math.min(y0, y);
      x1 = math.max(x1, x);
      y1 = math.max(y1, y);
    }

    for (final n in nodes) {
      add(n.x, n.y);
    }
    for (final l in links) {
      for (final v in l.verts) {
        add(v[0], v[1]);
      }
    }
    return [x0, y0, x1, y1];
  }

  /// Bağlantı bileşenleri (alt ağlar): her biri düğüm kimlikleri kümesi (AG-217).
  /// Kapalı bağlantılar da bağlantı sayılır (topoloji).
  List<Set<String>> components() {
    final adj = <String, List<String>>{for (final n in nodes) n.id: []};
    for (final l in links) {
      adj[l.from]?.add(l.to);
      adj[l.to]?.add(l.from);
    }
    final seen = <String>{};
    final out = <Set<String>>[];
    for (final n in nodes) {
      if (seen.contains(n.id)) continue;
      final comp = <String>{};
      final stack = [n.id];
      while (stack.isNotEmpty) {
        final c = stack.removeLast();
        if (!seen.add(c)) continue;
        comp.add(c);
        for (final o in adj[c] ?? const <String>[]) {
          if (!seen.contains(o)) stack.add(o);
        }
      }
      out.add(comp);
    }
    return out;
  }
}

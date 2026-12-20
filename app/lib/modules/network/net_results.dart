/// EPANET sonuç JSON'u (lane E sözleşmesi, `EpanetResult.raw`) → SI sonuç modeli,
/// eleman satırları, özet ve tablo sütun tanımları.
///
/// Girdi değerleri INP'nin birimindedir (`flowUnits`, `pressureUnits`); burada SI'ya
/// çevrilir: debi m³/s, yük/kot m, basınç Pa (manometrik, ρg ile), hız m/s, güç W.
/// Saf Dart; `lib/engine/epanet.dart`'a bağımlı değildir (raw harita alır).
library;

import 'dart:math' as math;

import 'net_issue.dart';
import 'net_model.dart';

const _flowToM3s = <String, double>{
  'CFS': 0.028316846592,
  'GPM': 6.30901964e-5,
  'MGD': 0.0438126364,
  'IMGD': 0.0526167824,
  'AFD': 0.0142764101,
  'LPS': 1e-3,
  'LPM': 1 / 60000,
  'MLD': 1e6 / 1e3 / 86400,
  'CMH': 1 / 3600,
  'CMD': 1 / 86400,
  'CMS': 1,
};

List<double> _arr(Object? v, [double f = 1]) =>
    [for (final e in (v as List?) ?? const []) ((e as num?)?.toDouble() ?? double.nan) * f];

double _at(List<double> a, int t) =>
    a.isEmpty ? double.nan : a[t.clamp(0, a.length - 1)];

/// Düğüm sonucu (zaman serileri, SI).
class NodeRes {
  final String id;
  final String kind; // modeldeki tür (junction/reservoir/pnode/tank)
  final double elev; // m
  final List<double> head; // m
  final List<double> pressure; // Pa manometrik
  final List<double> demand; // m³/s, tüketici + emitter (öykünme talepleri düşülmüş)
  final List<double> deficit; // m³/s (PDA)
  final List<double> level; // m (tank)
  final List<double> volume; // m³ (tank)
  final List<double> emitter; // m³/s

  NodeRes(this.id, this.kind, this.elev, this.head, this.pressure, this.demand,
      this.deficit, this.level, this.volume, this.emitter);
}

/// Bağlantı sonucu (zaman serileri, SI).
class LinkRes {
  final String id;
  final String kind; // pipe/pump/valve
  final String vtype; // vana türü
  final String from, to;
  final double length, diam;
  final List<double> flow; // m³/s işaretli (+ from→to)
  final List<double> velocity; // m/s
  final List<double> headloss; // m, H(from) − H(to) (pompada negatif = basma artışı)
  final List<double> status; // 0 kapalı, 1 açık, 2 aktif (ayar tutuluyor)
  final List<double> setting;
  final List<double> friction; // Darcy f
  final List<double> power; // W (pompa, EPANET enerji)
  final List<double> efficiency; // % (pompa)
  final List<double> pumpState;

  LinkRes(this.id, this.kind, this.vtype, this.from, this.to, this.length, this.diam,
      this.flow, this.velocity, this.headloss, this.status, this.setting, this.friction,
      this.power, this.efficiency, this.pumpState);
}

/// Bir zaman adımı için ağ özeti.
class NetSummary {
  final double totalDemand; // m³/s (birleşim tüketimi)
  final double totalSupply; // m³/s (sabit yüklü düğümlerden ağa giren)
  final Map<String, double> supplyBy; // kaynak → m³/s (+ ağa veriyor)
  final double pumpPower; // W (hidrolik/verimle mil gücü)
  final double minP, maxP; // Pa
  final String minPAt, maxPAt;
  final double maxV;
  final String maxVAt;
  final int pipes, nodes;

  const NetSummary(this.totalDemand, this.totalSupply, this.supplyBy, this.pumpPower,
      this.minP, this.minPAt, this.maxP, this.maxPAt, this.maxV, this.maxVAt, this.pipes,
      this.nodes);
}

/// Tablo sütunu. [q]: birim kategorisi (arayüz F'nin birim sistemiyle çevirir):
/// `flow`, `pressure`, `head`, `length`, `diameter`, `velocity`, `unitHeadloss`,
/// `power`, `energy`, `volume`, `percent`, `none`, `text`.
class NetColumn {
  final String key;
  final String tr;
  final String en;
  final String q;
  final int digits;
  const NetColumn(this.key, this.tr, this.en, this.q, [this.digits = 3]);
  String title(bool isTr) => isTr ? tr : en;
}

/// Sonuç tablosu sekmeleri ve sütunları (sonuc-sutunlari.csv'deki boru/düğüm/pompa/
/// vana/tank/enerji/bağlantı sekmelerinden uyarlanmıştır; özgün adlandırma).
abstract final class NetTables {
  static const pipes = [
    NetColumn('id', 'Kimlik', 'ID', 'text'),
    NetColumn('name', 'Ad', 'Name', 'text'),
    NetColumn('from', 'Başlangıç', 'From', 'text'),
    NetColumn('to', 'Bitiş', 'To', 'text'),
    NetColumn('length', 'Uzunluk', 'Length', 'length', 2),
    NetColumn('diam', 'İç çap', 'Inner diameter', 'diameter', 1),
    NetColumn('flow', 'Debi', 'Flow', 'flow', 3),
    NetColumn('velocity', 'Hız', 'Velocity', 'velocity', 2),
    NetColumn('re', 'Reynolds', 'Reynolds', 'none', 0),
    NetColumn('regime', 'Akış rejimi', 'Flow regime', 'text'),
    NetColumn('f', 'Sürtünme katsayısı', 'Friction factor', 'none', 4),
    NetColumn('hf', 'Sürtünme kaybı', 'Friction loss', 'head', 3),
    NetColumn('hm', 'Yerel kayıp', 'Minor loss', 'head', 3),
    NetColumn('hl', 'Toplam kayıp', 'Total head loss', 'head', 3),
    NetColumn('dp', 'Basınç farkı', 'Pressure difference', 'pressure', 3),
    NetColumn('uhl', 'Birim kayıp', 'Unit head loss', 'unitHeadloss', 2),
    NetColumn('ks', 'Baş K', 'Start K', 'none', 2),
    NetColumn('ke', 'Son K', 'End K', 'none', 2),
    NetColumn('k', 'Toplam K', 'Total K', 'none', 2),
    NetColumn('status', 'Durum', 'Status', 'text'),
    NetColumn('note', 'Not', 'Note', 'text'),
  ];
  static const nodes = [
    NetColumn('id', 'Kimlik', 'ID', 'text'),
    NetColumn('kind', 'Tür', 'Type', 'text'),
    NetColumn('name', 'Ad', 'Name', 'text'),
    NetColumn('elev', 'Kot', 'Elevation', 'length', 2),
    NetColumn('head', 'Hidrolik yük (HGL)', 'Hydraulic grade (HGL)', 'head', 3),
    NetColumn('pressure', 'Basınç', 'Pressure', 'pressure', 3),
    NetColumn('demand', 'Talep', 'Demand', 'flow', 3),
    NetColumn('deficit', 'Karşılanamayan', 'Deficit', 'flow', 3),
    NetColumn('inflow', 'Toplam giriş', 'Total inflow', 'flow', 3),
    NetColumn('outflow', 'Toplam çıkış', 'Total outflow', 'flow', 3),
    NetColumn('pmin', 'En düşük basınç', 'Min pressure', 'pressure', 3),
    NetColumn('pmax', 'En yüksek basınç', 'Max pressure', 'pressure', 3),
    NetColumn('note', 'Not', 'Note', 'text'),
  ];
  static const pumps = [
    NetColumn('id', 'Kimlik', 'ID', 'text'),
    NetColumn('model', 'Model', 'Model', 'text'),
    NetColumn('flow', 'Debi', 'Flow', 'flow', 3),
    NetColumn('head', 'Basma yüksekliği', 'Pump head', 'head', 3),
    NetColumn('ps', 'Emme basıncı', 'Suction pressure', 'pressure', 3),
    NetColumn('pd', 'Basma basıncı', 'Discharge pressure', 'pressure', 3),
    NetColumn('speed', 'Devir oranı', 'Relative speed', 'none', 3),
    NetColumn('eff', 'Verim', 'Efficiency', 'percent', 1),
    NetColumn('phyd', 'Hidrolik güç', 'Hydraulic power', 'power', 3),
    NetColumn('pshaft', 'Mil gücü', 'Shaft power', 'power', 3),
    NetColumn('npsha', 'NPSHa', 'NPSHa', 'head', 2),
    NetColumn('npshr', 'NPSHr', 'NPSHr', 'head', 2),
    NetColumn('state', 'Durum', 'State', 'text'),
  ];
  static const valves = [
    NetColumn('id', 'Kimlik', 'ID', 'text'),
    NetColumn('type', 'Tür', 'Type', 'text'),
    NetColumn('setting', 'Ayar', 'Setting', 'text'),
    NetColumn('flow', 'Debi', 'Flow', 'flow', 3),
    NetColumn('hl', 'Vana kaybı', 'Valve head loss', 'head', 3),
    NetColumn('pin', 'Giriş basıncı', 'Inlet pressure', 'pressure', 3),
    NetColumn('pout', 'Çıkış basıncı', 'Outlet pressure', 'pressure', 3),
    NetColumn('kv', 'Gereken Kv', 'Required Kv', 'none', 2),
    NetColumn('cv', 'Gereken Cv', 'Required Cv', 'none', 2),
    NetColumn('state', 'Durum', 'State', 'text'),
  ];
  static const tanks = [
    NetColumn('id', 'Kimlik', 'ID', 'text'),
    NetColumn('kind', 'Tür', 'Type', 'text'),
    NetColumn('level', 'Seviye', 'Level', 'length', 3),
    NetColumn('volume', 'Hacim', 'Volume', 'volume', 3),
    NetColumn('net', 'Net debi (+ dolma)', 'Net flow (+ filling)', 'flow', 3),
    NetColumn('head', 'Yüzey kotu', 'Surface elevation', 'head', 3),
    NetColumn('lmin', 'En düşük seviye', 'Min level', 'length', 3),
    NetColumn('lmax', 'En yüksek seviye', 'Max level', 'length', 3),
  ];
  static const energy = [
    NetColumn('id', 'Kimlik', 'ID', 'text'),
    NetColumn('kind', 'Kalem', 'Item', 'text'),
    NetColumn('flow', 'Debi', 'Flow', 'flow', 3),
    NetColumn('dh', 'Yük', 'Head', 'head', 3),
    NetColumn('power', 'Güç', 'Power', 'power', 3),
    NetColumn('share', 'Pay', 'Share', 'percent', 1),
  ];
}

/// Motorun "friction factor" çıktısı boru kaybının tamamından (sürtünme + ΣK·v²/2g) geri
/// hesaplanır. Yerel kaybın payı f_K = ΣK·D/L düşülerek Darcy f bulunur (motor sabitleri:
/// 39.725 · 0.02517 = 0.99988).
double _pipeFriction(double f, NetLink? l) {
  if (l == null || !l.isPipe || f.isNaN || f <= 0 || l.length <= 0) return f;
  return math.max(0.0, f - 39.725 * 0.02517 * l.totalK * l.diam / l.length);
}

/// Sonuçlar.
class NetResults {
  final bool ok;
  final int version;
  final int errorCode;
  final List<int> times; // s
  final Map<String, NodeRes> nodes;
  final Map<String, LinkRes> links;
  final List<NetIssue> messages; // motor hataları/uyarıları (TR/EN)
  final Map<String, dynamic> energy; // ham enerji raporu
  final Map<String, dynamic> balance; // ham akış dengesi
  final String report;
  final String headloss; // D-W / H-W / C-M
  final Network net; // çözülen model (kopya)
  final Map<String, double> emulatedDemand;

  /// Yerel atmosfer basıncı (Pa, mutlak) — NPSHa ve buhar basıncı kontrolünde kullanılır
  /// (ayarlardaki atmosfer; varsayılan standart atmosfer).
  final double pAtm;

  NetResults._(this.ok, this.version, this.errorCode, this.times, this.nodes, this.links,
      this.messages, this.energy, this.balance, this.report, this.headloss, this.net,
      this.emulatedDemand, this.pAtm);

  int get periods => times.length;
  bool get isEps => times.length > 1;

  /// Lane E sonuç JSON'undan (decoded map) üretir. [net] INP'si çözülen modeldir;
  /// [emulatedDemand] `writeInp` çıktısından gelir.
  factory NetResults.fromRaw(Map<String, dynamic> raw, Network net,
      {Map<String, double> emulatedDemand = const {}, double pAtm = pAtmStd}) {
    final ok = raw['ok'] == true;
    final fu = (raw['flowUnits'] as String? ?? 'LPS').toUpperCase();
    final us = const {'CFS', 'GPM', 'MGD', 'IMGD', 'AFD'}.contains(fu);
    final qf = _flowToM3s[fu] ?? 1e-3;
    final lf = us ? 0.3048 : 1.0;
    final df = us ? 0.0254 : 1e-3;
    final rg = net.fluid.rho * gStd;
    final pu = (raw['pressureUnits'] as String? ?? (us ? 'psi' : 'm')).toLowerCase();
    final double pf = switch (pu) {
      'psi' => 6894.757293168,
      'kpa' => 1000.0,
      'bar' => 1e5,
      'ft' => 0.3048 * rg,
      _ => rg,
    };
    final times = [for (final t in (raw['times'] as List?) ?? const []) (t as num).toInt()];

    final nodes = <String, NodeRes>{};
    for (final m in (raw['nodes'] as List?) ?? const []) {
      final j = Map<String, dynamic>.from(m as Map);
      final id = j['id'] as String;
      final mn = net.node(id);
      final type = j['type'] as String? ?? 'junction';
      final kind = mn?.kind ?? (type == 'tank' ? NodeKind.tank : (type == 'reservoir' ? NodeKind.reservoir : NodeKind.junction));
      var demand = _arr(j['demand'], qf);
      final emu = emulatedDemand[id];
      if (emu != null) demand = [for (final d in demand) d - emu];
      nodes[id] = NodeRes(
        id,
        kind,
        ((j['elev'] as num?)?.toDouble() ?? 0) * lf,
        _arr(j['head'], lf),
        _arr(j['pressure'], pf),
        demand,
        _arr(j['deficit'], qf),
        _arr(j['tankLevel'], lf),
        _arr(j['tankVolume'], lf * lf * lf),
        _arr(j['emitterFlow'], qf),
      );
    }

    final links = <String, LinkRes>{};
    for (final m in (raw['links'] as List?) ?? const []) {
      final j = Map<String, dynamic>.from(m as Map);
      final id = j['id'] as String;
      final ml = net.link(id);
      final type = (j['type'] as String? ?? 'pipe').toLowerCase();
      final kind = ml?.kind ??
          (type == 'pump' ? LinkKind.pump : (type == 'pipe' || type == 'cvpipe' ? LinkKind.pipe : LinkKind.valve));
      final from = j['from'] as String? ?? '';
      final to = j['to'] as String? ?? '';
      final hf = nodes[from]?.head ?? const <double>[];
      final ht = nodes[to]?.head ?? const <double>[];
      final n = math.max(times.length, 1);
      // kayıp, düğüm yüklerinden işaretli hesaplanır (H_from − H_to)
      final hl = [
        for (var t = 0; t < n; t++) _at(hf, t) - _at(ht, t),
      ];
      var flow = _arr(j['flow'], qf);
      var status = _arr(j['status']);
      if (ml != null && ml.isPump && ml.pumpModel == PumpModel.flow && ml.status != PipeStatus.closed) {
        flow = List.filled(n, ml.qFix);
        status = List.filled(n, 1);
      }
      final vtype = (type == 'pipe' || type == 'cvpipe' || type == 'pump') ? '' : type.toUpperCase();
      final setRaw = _arr(j['setting']);
      final setting = switch (vtype) {
        'PRV' || 'PSV' || 'PBV' => [for (final s in setRaw) s * pf],
        'FCV' => [for (final s in setRaw) s * qf],
        _ => setRaw,
      };
      links[id] = LinkRes(
        id,
        kind,
        ml?.isValve == true ? ml!.vtype : vtype,
        from,
        to,
        ((j['length'] as num?)?.toDouble() ?? 0) * lf,
        ((j['diameter'] as num?)?.toDouble() ?? 0) * df,
        flow,
        _arr(j['velocity'], lf),
        hl,
        status,
        setting,
        [for (final f in _arr(j['frictionFactor'])) _pipeFriction(f, ml)],
        _arr(j['energy'], 1000),
        _arr(j['pumpEfficiency']),
        _arr(j['pumpState']),
      );
    }

    final msgs = <NetIssue>[];
    for (final e in (raw['errors'] as List?) ?? const []) {
      final j = Map<String, dynamic>.from(e as Map);
      msgs.add(engineMessage((j['code'] as num?)?.toInt() ?? 0, j['msg'] as String? ?? '',
          error: true));
    }
    for (final e in (raw['warnings'] as List?) ?? const []) {
      final j = Map<String, dynamic>.from(e as Map);
      msgs.add(engineMessage((j['code'] as num?)?.toInt() ?? 0, j['msg'] as String? ?? '',
          t: (j['t'] as num?)?.toInt() ?? -1));
    }
    if (!ok && msgs.isEmpty) {
      msgs.add(engineMessage((raw['errorCode'] as num?)?.toInt() ?? 0, '', error: true));
    }

    return NetResults._(
      ok,
      (raw['version'] as num?)?.toInt() ?? 0,
      (raw['errorCode'] as num?)?.toInt() ?? 0,
      times.isEmpty && ok ? [0] : times,
      nodes,
      links,
      msgs,
      Map<String, dynamic>.from(raw['energy'] as Map? ?? const {}),
      Map<String, dynamic>.from(raw['balance'] as Map? ?? const {}),
      raw['report'] as String? ?? '',
      raw['headloss'] as String? ?? 'D-W',
      net,
      emulatedDemand,
      pAtm,
    );
  }

  /// Bağlantı yönü modelde çevrildiğinde sonucu da çevirir (debi ve kayıp işareti, uçlar);
  /// hidrolik çözüm değişmez, yalnız işaret kuralı değişir. Çözülen model kopyasında da
  /// bağlantı çevrilir.
  void flipLink(String id) {
    final l = links[id];
    if (l == null) return;
    links[id] = LinkRes(l.id, l.kind, l.vtype, l.to, l.from, l.length, l.diam,
        [for (final q in l.flow) -q], l.velocity, [for (final h in l.headloss) -h], l.status, l.setting,
        l.friction, l.power, l.efficiency, l.pumpState);
    net.reverseLink(id);
  }

  /// Zaman adımı [t]'de akışı çizim yönünün tersine olan borular (çekvalfli borular hariç).
  List<String> reversedPipes(int t) => [
        for (final l in net.links)
          if (l.isPipe && l.status != PipeStatus.cv && linkValue(l.id, 'flow', t) < -1e-9) l.id
      ];

  /// Zaman adımı indeksi için okunabilir saat (h:mm).
  String timeLabel(int t) {
    if (times.isEmpty) return '0:00';
    final s = times[t.clamp(0, times.length - 1)];
    return '${s ~/ 3600}:${((s % 3600) ~/ 60).toString().padLeft(2, '0')}';
  }

  // ---- tek değer erişimi

  double nodeValue(String id, String q, int t) {
    final n = nodes[id];
    if (n == null) return double.nan;
    return switch (q) {
      'pressure' => _at(n.pressure, t),
      'head' => _at(n.head, t),
      'demand' => _at(n.demand, t),
      'elev' => n.elev,
      'level' => _at(n.level, t),
      _ => double.nan,
    };
  }

  double linkValue(String id, String q, int t) {
    final l = links[id];
    if (l == null) return double.nan;
    return switch (q) {
      'flow' => _at(l.flow, t),
      'absflow' => _at(l.flow, t).abs(),
      'velocity' => _at(l.velocity, t),
      'headloss' => _at(l.headloss, t).abs(),
      'unitHeadloss' => l.length > 0 ? _at(l.headloss, t).abs() / l.length * 1000 : double.nan,
      'friction' => _at(l.friction, t),
      _ => double.nan,
    };
  }

  /// Bir büyüklüğün tüm zamanlar üzerindeki [min, max] değeri.
  (double, double) nodeRange(String id, String q) {
    var lo = double.infinity, hi = -double.infinity;
    for (var t = 0; t < math.max(periods, 1); t++) {
      final v = nodeValue(id, q, t);
      if (v.isNaN) continue;
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    return (lo, hi);
  }

  // ---- özet

  NetSummary summary(int t) {
    var demand = 0.0, supply = 0.0;
    final by = <String, double>{};
    var minP = double.infinity, maxP = -double.infinity, maxV = 0.0;
    var minAt = '', maxAt = '', vAt = '';
    for (final n in nodes.values) {
      final d = _at(n.demand, t);
      if (n.kind == NodeKind.junction) {
        if (!d.isNaN) demand += d;
        final p = _at(n.pressure, t);
        if (!p.isNaN && p < minP) {
          minP = p;
          minAt = n.id;
        }
        if (!p.isNaN && p > maxP) {
          maxP = p;
          maxAt = n.id;
        }
      } else if (!d.isNaN) {
        by[n.id] = -d;
        supply += -d;
      }
    }
    for (final l in links.values) {
      final v = _at(l.velocity, t);
      if (!v.isNaN && v > maxV) {
        maxV = v;
        vAt = l.id;
      }
    }
    var power = 0.0;
    for (final r in pumpRows(t)) {
      final p = r['pshaft'] as double? ?? r['phyd'] as double? ?? 0;
      if (!p.isNaN) power += p;
    }
    return NetSummary(demand, supply, by, power, minP, minAt, maxP, maxAt, maxV, vAt,
        net.pipeCount, net.nodes.length);
  }

  // ---- satırlar (SI değerler; metin sütunları String)

  List<Map<String, Object?>> pipeRows(int t) {
    final out = <Map<String, Object?>>[];
    final nu = net.fluid.nu;
    for (final ml in net.links.where((l) => l.isPipe)) {
      final r = links[ml.id];
      if (r == null) continue;
      final q = _at(r.flow, t);
      final v = _at(r.velocity, t);
      final hl = _at(r.headloss, t);
      final re = nu > 0 ? v * ml.diam / nu : double.nan;
      final k = ml.totalK;
      final hm = k * v * v / (2 * gStd);
      final hlAbs = hl.abs();
      final st = _at(r.status, t);
      out.add({
        'id': ml.id,
        'name': ml.name,
        'from': ml.from,
        'to': ml.to,
        'length': ml.length,
        'diam': ml.diam,
        'flow': q,
        'velocity': v,
        're': re,
        'regime': flowRegime(re),
        'f': _at(r.friction, t),
        'hf': math.max(0.0, hlAbs - hm),
        'hm': math.min(hm, hlAbs),
        'hl': hlAbs,
        'dp': nodeValue(ml.from, 'pressure', t) - nodeValue(ml.to, 'pressure', t),
        'uhl': ml.length > 0 ? hlAbs / ml.length * 1000 : double.nan,
        'ks': ml.kStart,
        'ke': ml.kEnd,
        'k': k,
        'status': st == 0 ? 'closed' : (ml.status == PipeStatus.cv ? 'cv' : 'open'),
        'note': ml.note,
      });
    }
    return out;
  }

  List<Map<String, Object?>> nodeRows(int t) {
    final out = <Map<String, Object?>>[];
    for (final mn in net.nodes) {
      final r = nodes[mn.id];
      if (r == null) continue;
      var inflow = 0.0, outflow = 0.0;
      for (final l in net.linksAt(mn.id)) {
        final q = linkValue(l.id, 'flow', t);
        if (q.isNaN) continue;
        final into = (l.to == mn.id) == (q >= 0);
        if (into) {
          inflow += q.abs();
        } else {
          outflow += q.abs();
        }
      }
      final (pmin, pmax) = nodeRange(mn.id, 'pressure');
      out.add({
        'id': mn.id,
        'kind': mn.kind,
        'name': mn.name,
        'elev': mn.elev,
        'head': _at(r.head, t),
        'pressure': _at(r.pressure, t),
        'demand': _at(r.demand, t),
        'deficit': r.deficit.isEmpty ? 0.0 : _at(r.deficit, t),
        'inflow': inflow,
        'outflow': outflow,
        'pmin': pmin,
        'pmax': pmax,
        'note': mn.note,
      });
    }
    return out;
  }

  List<Map<String, Object?>> pumpRows(int t) {
    final out = <Map<String, Object?>>[];
    final rho = net.fluid.rho;
    for (final ml in net.links.where((l) => l.isPump)) {
      final r = links[ml.id];
      if (r == null) continue;
      final q = _at(r.flow, t);
      final h = -_at(r.headloss, t); // basma artışı
      final on = _at(r.status, t) != 0;
      final phyd = on ? rho * gStd * q * h : 0.0;
      double eff = r.efficiency.isEmpty ? double.nan : _at(r.efficiency, t);
      if (ml.effCurve.isNotEmpty) {
        eff = net.curveById(ml.effCurve)?.at(q) ?? eff;
      } else if (ml.effFixed > 0) {
        eff = ml.effFixed * 100;
      } else if (ml.pumpModel == PumpModel.flow || ml.pumpModel == PumpModel.head) {
        eff = double.nan; // verim bilinmiyor (F06-1)
      }
      final pshaft = (eff.isNaN || eff <= 0) ? double.nan : phyd / (eff / 100);
      final ps = nodeValue(ml.from, 'pressure', t);
      final npshr = ml.npshrCurve.isEmpty ? double.nan : (net.curveById(ml.npshrCurve)?.at(q) ?? double.nan);
      out.add({
        'id': ml.id,
        'model': ml.pumpModel,
        'flow': q,
        'head': h,
        'ps': ps,
        'pd': nodeValue(ml.to, 'pressure', t),
        'speed': ml.speed,
        'eff': eff,
        'phyd': phyd,
        'pshaft': pshaft,
        'npsha': npshAvailable(ps, net.fluid, pAtm: pAtm),
        'npshr': npshr,
        'state': pumpStateName(_at(r.pumpState, t), on),
      });
    }
    return out;
  }

  List<Map<String, Object?>> valveRows(int t) {
    final out = <Map<String, Object?>>[];
    final rho = net.fluid.rho;
    for (final ml in net.links.where((l) => l.isValve)) {
      final r = links[ml.id];
      if (r == null) continue;
      final q = _at(r.flow, t);
      final hl = _at(r.headloss, t).abs();
      final dpBar = rho * gStd * hl / 1e5;
      final qh = q.abs() * 3600;
      // F04-12: Kv = Q·√(ρ/(1000·Δp)); F04-13: Cv = 1.156·Kv
      final kv = dpBar > 1e-9 ? qh * math.sqrt(rho / (1000 * dpBar)) : double.nan;
      final st = _at(r.status, t);
      out.add({
        'id': ml.id,
        'type': ml.vtype,
        'setting': ml.setting,
        'flow': q,
        'hl': hl,
        'pin': nodeValue(ml.from, 'pressure', t),
        'pout': nodeValue(ml.to, 'pressure', t),
        'kv': kv,
        'cv': kv.isNaN ? double.nan : kv / 0.86497767,
        'state': st == 2 ? 'active' : (st == 0 ? 'closed' : 'open'),
      });
    }
    return out;
  }

  List<Map<String, Object?>> tankRows(int t) {
    final out = <Map<String, Object?>>[];
    for (final mn in net.nodes.where((n) => n.isFixedHead)) {
      final r = nodes[mn.id];
      if (r == null) continue;
      final (lmin, lmax) = mn.isTank ? nodeRange(mn.id, 'level') : (double.nan, double.nan);
      out.add({
        'id': mn.id,
        'kind': mn.kind,
        'level': mn.isTank ? _at(r.level, t) : mn.level,
        'volume': mn.isTank ? _at(r.volume, t) : double.nan,
        'net': _at(r.demand, t), // EPANET: tankta + = dolma (ağdan çıkış)
        'head': _at(r.head, t),
        'lmin': lmin,
        'lmax': lmax,
      });
    }
    return out;
  }

  /// Enerji dağılımı (AG-157): pompaların verdiği güç, boru sürtünme + yerel kayıp,
  /// vana kayıpları. Güç = ρ·g·Q·Δh (W).
  List<Map<String, Object?>> energyRows(int t) {
    final rho = net.fluid.rho;
    final rows = <Map<String, Object?>>[];
    var total = 0.0;
    for (final ml in net.links) {
      final r = links[ml.id];
      if (r == null) continue;
      final q = _at(r.flow, t).abs();
      final dh = _at(r.headloss, t).abs();
      final p = rho * gStd * q * dh;
      if (p.isNaN || p == 0) continue;
      rows.add({
        'id': ml.id,
        'kind': ml.kind,
        'flow': q,
        'dh': dh,
        'power': ml.isPump ? -p : p,
      });
      if (!ml.isPump) total += p;
    }
    for (final r in rows) {
      final p = (r['power'] as double).abs();
      r['share'] = total > 0 && r['kind'] != LinkKind.pump ? p / total * 100 : double.nan;
    }
    rows.sort((a, b) => (b['power'] as double).abs().compareTo((a['power'] as double).abs()));
    return rows;
  }
}

/// Reynolds sayısına göre akış rejimi (laminer < 2000 ≤ geçiş < 4000 ≤ türbülanslı).
String flowRegime(double re) {
  if (re.isNaN || re <= 0) return '-';
  if (re < 2000) return 'laminar';
  if (re < 4000) return 'transition';
  return 'turbulent';
}

/// F06-7 NPSHa = (p_atm + p_emme)/(ρg) − p_v/(ρg). [pSuction] emme düğümünün
/// manometrik basıncı (Pa). EPANET düğüm yükü enerji yüküdür (hız yükü ayrıca
/// tutulmaz), bu yüzden v²/2g ayrıca eklenmez. NaN girişte NaN.
double npshAvailable(double pSuction, NetFluid fluid, {double pAtm = pAtmStd}) {
  if (pSuction.isNaN) return double.nan;
  return (pAtm + pSuction - fluid.pv) / (fluid.rho * gStd);
}

/// Pompa durumu (lane E `pumpState`): 0 → yük veremiyor, 2 → kapalı, 3 → açık,
/// 5 → debi veremiyor.
String pumpStateName(double s, bool on) {
  if (s.isNaN) return on ? 'open' : 'closed';
  return switch (s.round()) {
    0 => 'xhead',
    2 => 'closed',
    5 => 'xflow',
    _ => on ? 'open' : 'closed',
  };
}

/// EPANET hata/uyarı kodlarını TR/EN iletiye çevirir (kod tablosu EPANET 2.3).
NetIssue engineMessage(int code, String msg, {bool error = false, int t = -1}) {
  final ref = _refFromMsg(msg);
  final (String tr, String en) = switch (code) {
    1 => ('Sistem dengelenemedi (yakınsama yok); sonuçlar yaklaşık olabilir.',
        'System hydraulically unbalanced (no convergence); results may be approximate.'),
    2 => ('Sistem kopuk olabilir: bazı düğümler bir kaynağa bağlı değil.',
        'System may be disconnected: some nodes are not connected to a source.'),
    3 => ('Pompa istenen basma yüksekliğini ya da debiyi veremiyor (eğri dışında).',
        'A pump cannot deliver the required head or flow (outside its curve).'),
    4 => ('Vana ayarlanan debiyi sağlayamıyor (yetersiz yük).',
        'A valve cannot deliver the set flow (insufficient head).'),
    5 => ('Vana ayar basıncını sağlayamıyor (giriş basıncı yetersiz).',
        'A valve cannot deliver the set pressure (inlet pressure too low).'),
    6 => ('Negatif basınçlar var (ağın bir kısmı atmosfer basıncının altında).',
        'Negative pressures occur (part of the network is below atmospheric).'),
    101 => ('Bellek yetersiz.', 'Insufficient memory.'),
    110 => ('Hidrolik denklemler çözülemedi (ağ kopuk ya da tutarsız).',
        'Hydraulic equations could not be solved (network disconnected or inconsistent).'),
    200 => ('Girdi verisinde hata var.', 'The input data contains errors.'),
    201 => ('Girdi satırında sözdizimi hatası.', 'Syntax error in an input line.'),
    202 => ('Geçersiz sayısal değer.', 'Illegal numeric value.'),
    203 => ('Tanımsız düğüme başvuru.', 'Reference to an undefined node.'),
    204 => ('Tanımsız bağlantıya başvuru.', 'Reference to an undefined link.'),
    205 => ('Tanımsız desene başvuru.', 'Reference to an undefined time pattern.'),
    206 => ('Tanımsız eğriye başvuru.', 'Reference to an undefined curve.'),
    207 => ('Çekvalf ya da genel amaçlı vana kontrol edilmeye çalışıldı.',
        'Attempt to control a check valve or general purpose valve.'),
    209 => ('Geçersiz düğüm özelliği.', 'Illegal node property value.'),
    211 => ('Geçersiz bağlantı özelliği.', 'Illegal link property value.'),
    213 => ('Geçersiz seçenek değeri.', 'Invalid option value.'),
    215 => ('Yinelenen kimlik.', 'Duplicate ID.'),
    219 => ('Kontrol vanası tanka/rezervuara doğrudan bağlanamaz.',
        'A control valve cannot be connected directly to a tank or reservoir.'),
    220 => ('Geçersiz vana bağlantısı (ör. seri PRV ya da ortak düğümlü vanalar).',
        'Illegal valve connection (e.g. PRVs in series or valves sharing a node).'),
    222 => ('Bağlantının başı ve sonu aynı düğüm.', 'Link has the same start and end node.'),
    223 => ('Ağda yeterli düğüm yok.', 'Not enough nodes in the network.'),
    224 => ('Ağda hiç tank ya da rezervuar (basınç referansı) yok.',
        'The network has no tank or reservoir (pressure reference).'),
    225 => ('Tank seviyeleri geçersiz (min ≤ başlangıç ≤ maks olmalı).',
        'Invalid tank levels (min ≤ initial ≤ max required).'),
    226 => ('Pompanın eğrisi ya da gücü tanımlı değil.', 'Pump has no head curve or power defined.'),
    227 => ('Pompa eğrisi geçersiz (basma debiyle azalmalı).',
        'Invalid pump head curve (head must decrease with flow).'),
    230 => ('Eğrinin x değerleri artan sırada değil.', 'Curve x-values are not increasing.'),
    233 => ('Bağlantısız düğüm var.', 'A node is not connected to any link.'),
    900 => ('Uzun simülasyon: sonuçlar seyreltilerek saklandı.',
        'Long simulation: results were decimated to fit memory.'),
    901 => ('Durum raporu kısaltıldı.', 'The status report was truncated.'),
    _ => (error ? 'Motor hatası $code.' : 'Motor uyarısı $code.',
        error ? 'Engine error $code.' : 'Engine warning $code.'),
  };
  final detail = msg.trim().isEmpty ? '' : ' — ${msg.trim()}';
  return NetIssue(error ? Severity.error : Severity.warning, 'epanet-$code', '$tr$detail', '$en$detail',
      ref: ref, kind: ref.isEmpty ? '' : 'element', t: t);
}

/// EPANET iletisinden öğe kimliğini çıkarır ("Pump 9", "Link P1", "Node J2", "Valve V1").
String _refFromMsg(String msg) {
  final m = RegExp(r'\b(?:Pump|Link|Node|Valve|Junction|Tank|Pipe)\s+([^\s,.:;]+)').firstMatch(msg);
  return m?.group(1) ?? '';
}

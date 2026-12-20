/// Veritabanı kayıt tipleri (akışkan, boru, bağlantı elemanı, vana).
///
/// Pure Dart — Flutter içe aktarmaz. Tüm sayısal alanlar SI-dostu birimlerdedir:
/// çaplar/et/pürüzlülük mm, yoğunluk kg/m³, viskozite Pa·s, buhar basıncı Pa (abs),
/// sıcaklık °C. Diğer şeritler bu dosyayı doğrudan değil `db.dart` üzerinden alır.
library;

import 'dart:math' as math;

import '../../core/catalog.dart' as cat;

/// Bir sıcaklıktaki akışkan özellik noktası.
class FluidPoint {
  /// Sıcaklık [°C].
  final double tempC;

  /// Yoğunluk [kg/m³].
  final double rho;

  /// Dinamik viskozite [Pa·s].
  final double mu;

  /// Doygun buhar basıncı [Pa, mutlak]; bilinmiyorsa null.
  final double? pvPa;
  const FluidPoint(this.tempC, this.rho, this.mu, [this.pvPa]);

  Map<String, dynamic> toJson() =>
      {'t': tempC, 'rho': rho, 'mu': mu, if (pvPa != null) 'pv': pvPa};

  static FluidPoint? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = (j['t'] as num?)?.toDouble();
    final rho = (j['rho'] as num?)?.toDouble();
    final mu = (j['mu'] as num?)?.toDouble();
    if (t == null || rho == null || mu == null || rho <= 0 || mu <= 0) return null;
    return FluidPoint(t, rho, mu, (j['pv'] as num?)?.toDouble());
  }
}

/// Akışkan kaydı: [tempC] sıcaklığındaki yoğunluk/viskozite. Birden çok sıcaklık
/// noktası varsa [at] ile istenen sıcaklığa çevrilir (yoğunlukta doğrusal,
/// viskozite ve buhar basıncında log-doğrusal enterpolasyon; aralık dışı değerler
/// uca sabitlenir). Su (`id == 'water'`) için `lib/core/catalog.dart`
/// formülleri kullanılır.
class FluidRec {
  final String id;
  final String tr;
  final String en;

  /// water | glycol | alcohol | hydrocarbon | oil | refrigerant | chemical | user
  final String group;
  final double tempC;
  final double rho;
  final double mu;
  final double? pvPa;
  final bool user;
  final String? formula;

  /// `null` = normal; `'low'` = doğrulanmamış veri.
  final String? confidence;

  /// Sıcaklığa göre sıralı noktalar (en az bir tane).
  final List<FluidPoint> points;

  const FluidRec({
    required this.id,
    required this.tr,
    required this.en,
    required this.group,
    required this.tempC,
    required this.rho,
    required this.mu,
    this.pvPa,
    this.user = false,
    this.formula,
    this.confidence,
    this.points = const [],
  });

  /// Kinematik viskozite [m²/s].
  double get nu => mu / rho;

  String name(bool isTr) => isTr ? tr : en;

  bool get isWater => id == 'water' && !user;

  /// Birden çok sıcaklık noktası var mı?
  bool get hasSeries => isWater || points.length > 1;

  /// Geçerli sıcaklık aralığı [°C].
  double get tMinC => isWater ? 0 : (points.isEmpty ? tempC : points.first.tempC);
  double get tMaxC => isWater ? 100 : (points.isEmpty ? tempC : points.last.tempC);

  /// [t] °C için özellikler (aralık dışında uca sabitlenir; dönen kaydın
  /// `tempC` değeri gerçekte kullanılan sıcaklıktır).
  FluidRec at(double t) {
    final tc = t.clamp(tMinC, tMaxC).toDouble();
    if (isWater) {
      final pv = _interpPv(tc);
      return _copy(tc, cat.waterDensity(tc), cat.waterViscosity(tc), pv);
    }
    if (points.length < 2) return this;
    final p = points;
    if (tc <= p.first.tempC) return _fromPoint(p.first);
    if (tc >= p.last.tempC) return _fromPoint(p.last);
    var i = 0;
    while (i + 1 < p.length && p[i + 1].tempC < tc) {
      i++;
    }
    final a = p[i], b = p[i + 1];
    final w = (tc - a.tempC) / (b.tempC - a.tempC);
    final rho = a.rho + (b.rho - a.rho) * w;
    final mu = math.exp(math.log(a.mu) + (math.log(b.mu) - math.log(a.mu)) * w);
    return _copy(tc, rho, mu, _interpPv(tc));
  }

  double? _interpPv(double tc) {
    final p = points;
    if (p.isEmpty) return pvPa;
    if (tc <= p.first.tempC) return p.first.pvPa;
    if (tc >= p.last.tempC) return p.last.pvPa;
    var i = 0;
    while (i + 1 < p.length && p[i + 1].tempC < tc) {
      i++;
    }
    final a = p[i], b = p[i + 1];
    final pa = a.pvPa, pb = b.pvPa;
    if (pa == null || pb == null) return null;
    final w = (tc - a.tempC) / (b.tempC - a.tempC);
    if (pa > 0 && pb > 0) {
      return math.exp(math.log(pa) + (math.log(pb) - math.log(pa)) * w);
    }
    return pa + (pb - pa) * w;
  }

  FluidRec _fromPoint(FluidPoint q) => _copy(q.tempC, q.rho, q.mu, q.pvPa);

  FluidRec _copy(double t, double rho, double mu, double? pv) => FluidRec(
        id: id,
        tr: tr,
        en: en,
        group: group,
        tempC: t,
        rho: rho,
        mu: mu,
        pvPa: pv,
        user: user,
        formula: formula,
        confidence: confidence,
        points: points,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'tr': tr,
        'en': en,
        'group': group,
        if (formula != null) 'formula': formula,
        'points': [
          for (final q in (points.isEmpty ? [FluidPoint(tempC, rho, mu, pvPa)] : points))
            q.toJson()
        ],
      };

  /// JSON'dan kullanıcı kaydı. Geçersizse null.
  static FluidRec? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final tr = j['tr'];
    if (id is! String || id.isEmpty || tr is! String || tr.trim().isEmpty) return null;
    final pts = <FluidPoint>[
      for (final x in (j['points'] as List? ?? const [])) ?FluidPoint.fromJson(x)
    ]..sort((a, b) => a.tempC.compareTo(b.tempC));
    if (pts.isEmpty) return null;
    // referans noktası: 20 °C'ye en yakın
    var base = pts.first;
    for (final q in pts) {
      if ((q.tempC - 20).abs() < (base.tempC - 20).abs()) base = q;
    }
    final en = (j['en'] as String?)?.trim();
    return FluidRec(
      id: id,
      tr: tr.trim(),
      en: (en == null || en.isEmpty) ? tr.trim() : en,
      group: (j['group'] as String?) ?? 'user',
      tempC: base.tempC,
      rho: base.rho,
      mu: base.mu,
      pvPa: base.pvPa,
      user: true,
      formula: j['formula'] as String?,
      points: pts,
    );
  }
}

/// Boru malzemesi / çizelge (seri) kaydı.
class PipeMaterial {
  final String id;
  final String tr;
  final String en;

  /// steel | stainless | plastic | copper | iron | concrete | other
  final String group;

  /// Çizelge / sınıf / SDR (örn. `Sch. 40`, `SDR17 PN10`); yoksa boş.
  final String schedule;

  /// Mutlak iç pürüzlülük [mm].
  final double roughMm;
  final String? standard;
  final bool user;

  /// `null` normal; `'low'` doğrulanmamış değer (pürüzlülük ya da ölçüler).
  final String? confidence;

  /// `db` | `catalog` | `user`
  final String source;

  /// Boyut satırı sayısı (0 ise seçicilerde gizlenir).
  final int sizeCount;

  const PipeMaterial({
    required this.id,
    required this.tr,
    required this.en,
    required this.group,
    this.schedule = '',
    required this.roughMm,
    this.standard,
    this.user = false,
    this.confidence,
    this.source = 'db',
    this.sizeCount = 0,
  });

  String name(bool isTr) => isTr ? tr : en;
  bool get hasSizes => sizeCount > 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'tr': tr,
        'en': en,
        'group': group,
        'schedule': schedule,
        'roughMm': roughMm,
        if (standard != null) 'standard': standard,
      };

  static PipeMaterial? fromJson(Object? j, {int sizeCount = 0}) {
    if (j is! Map) return null;
    final id = j['id'];
    final tr = j['tr'];
    final r = (j['roughMm'] as num?)?.toDouble();
    if (id is! String || id.isEmpty || tr is! String || tr.trim().isEmpty) return null;
    if (r == null || r < 0) return null;
    final en = (j['en'] as String?)?.trim();
    return PipeMaterial(
      id: id,
      tr: tr.trim(),
      en: (en == null || en.isEmpty) ? tr.trim() : en,
      group: (j['group'] as String?) ?? 'other',
      schedule: (j['schedule'] as String?) ?? '',
      roughMm: r,
      standard: j['standard'] as String?,
      user: true,
      source: 'user',
      sizeCount: sizeCount,
    );
  }

  PipeMaterial withSizeCount(int n) => PipeMaterial(
        id: id,
        tr: tr,
        en: en,
        group: group,
        schedule: schedule,
        roughMm: roughMm,
        standard: standard,
        user: user,
        confidence: confidence,
        source: source,
        sizeCount: n,
      );
}

/// Bir boru malzemesinin ölçü satırı.
class PipeSize {
  final String materialId;

  /// Anma ölçüsü etiketi (`2"`, `1 1/4"`, `110 mm`, `DN50` …).
  final String nominal;

  /// Metrik karşılığı (DN, mm) — varsa.
  final int? dnMm;

  /// İç çap [mm] (her zaman > 0).
  final double idMm;
  final double? odMm;
  final double? wallMm;

  /// Birim boy ağırlığı [kg/m].
  final double? weightKgM;

  const PipeSize({
    required this.materialId,
    required this.nominal,
    this.dnMm,
    required this.idMm,
    this.odMm,
    this.wallMm,
    this.weightKgM,
  });

  /// Seçicide gösterilen etiket: inç ölçülerinde `2" · DN50`.
  String get label =>
      (dnMm != null && nominal.endsWith('"')) ? '$nominal · DN$dnMm' : nominal;

  Map<String, dynamic> toJson() => {
        'nominal': nominal,
        if (dnMm != null) 'dn': dnMm,
        'idMm': idMm,
        if (odMm != null) 'odMm': odMm,
        if (wallMm != null) 'wallMm': wallMm,
        if (weightKgM != null) 'kgm': weightKgM,
      };

  static PipeSize? fromJson(String materialId, Object? j) {
    if (j is! Map) return null;
    final nominal = j['nominal'];
    var id = (j['idMm'] as num?)?.toDouble();
    final od = (j['odMm'] as num?)?.toDouble();
    final wall = (j['wallMm'] as num?)?.toDouble();
    if (id == null && od != null && wall != null) id = od - 2 * wall;
    if (nominal is! String || nominal.trim().isEmpty || id == null || id <= 0) return null;
    return PipeSize(
      materialId: materialId,
      nominal: nominal.trim(),
      dnMm: (j['dn'] as num?)?.toInt(),
      idMm: id,
      odMm: od,
      wallMm: wall,
      weightKgM: (j['kgm'] as num?)?.toDouble(),
    );
  }
}

/// Bağlantı elemanı (yerel kayıp) kaydı.
///
/// [method]:
/// * `K`    — sabit K ([k]).
/// * `fT`   — K = n·fT(d); boyut tablosu `params['d']`/`params['ks']` (mm / K), `params['n']` isteğe bağlı.
/// * `Ktab` — boyuta göre K tablosu (n sabit değil).
/// * `2K`   — Hooper: K = K1/Re + K∞·(1 + 1/D_in); `params['k1']`, `['kinf']`, `['dia']`.
/// * `3K`   — Darby: K = K1/Re + Ki·(1 + Kd/Dn^0.3); `params['k1']`, `['ki']`, `['kd']`.
/// * `exp` / `con` — kademeli genişleme / daralma (açı `params['theta']` °), K çaplardan hesaplanır.
class FittingRec {
  final String id;
  final String tr;
  final String en;

  /// valve | check | elbow | tee | reducer | entrance | exit | other
  final String group;

  /// Kaynaktaki kısa tür kodu (SB, Gate, E90-FS …); kullanıcı kaydında boş.
  final String code;

  /// [k] değerinin geçerli olduğu anma ölçüsü (örn. `4"`); yoksa null.
  final String? sizeLabel;

  /// Gösterim/varsayılan K: `K` için sabit; `fT`/`Ktab` için 4" değeri; `2K`/`3K` için
  /// 4" boruda tam türbülans (Re→∞) değeri; `exp`/`con` için 0.
  final double k;
  final String method;
  final Map<String, Object?> params;
  final bool user;
  final String? confidence;

  /// Çizim sembolü: `fitCatalog` kimliği, `box` (genel kutu) ya da null (gruba göre).
  final String? symbol;

  const FittingRec({
    required this.id,
    required this.tr,
    required this.en,
    required this.group,
    this.code = '',
    this.sizeLabel,
    required this.k,
    this.method = 'K',
    this.params = const {},
    this.user = false,
    this.confidence,
    this.symbol,
  });

  String name(bool isTr) => isTr ? tr : en;

  /// K'nın hesaplanması için Reynolds sayısı gerekir mi (2K / 3K)?
  bool get needsReynolds => method == '2K' || method == '3K';

  /// K'nın hesaplanması için mansap çapı gerekir mi (genişleme / daralma)?
  bool get needsD2 => method == 'exp' || method == 'con';

  /// Çapa göre değişir mi?
  bool get sizeDependent => method != 'K';

  /// Kısa yöntem etiketi.
  String get methodLabel => switch (method) {
        '2K' => 'Hooper 2K',
        '3K' => 'Darby 3K',
        'fT' || 'Ktab' => 'K(d)',
        'exp' || 'con' => 'K(θ, D₁/D₂)',
        _ => 'K',
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'tr': tr,
        'en': en,
        'group': group,
        'method': method,
        'k': k,
        if (sizeLabel != null) 'sizeLabel': sizeLabel,
        if (params.isNotEmpty) 'params': params,
        if (symbol != null) 'sym': symbol,
      };

  static FittingRec? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final tr = j['tr'];
    if (id is! String || id.isEmpty || tr is! String || tr.trim().isEmpty) return null;
    final method = (j['method'] as String?) ?? 'K';
    if (!const ['K', '2K', '3K'].contains(method)) return null;
    final p = <String, Object?>{};
    final raw = j['params'];
    if (raw is Map) {
      for (final e in raw.entries) {
        if (e.key is String && (e.value is num || e.value is bool)) {
          p[e.key as String] = e.value;
        }
      }
    }
    final k = (j['k'] as num?)?.toDouble() ?? 0.0;
    if (method == '2K' && (p['k1'] is! num || p['kinf'] is! num)) return null;
    if (method == '3K' && (p['k1'] is! num || p['ki'] is! num || p['kd'] is! num)) {
      return null;
    }
    if (method == 'K' && k < 0) return null;
    final en = (j['en'] as String?)?.trim();
    return FittingRec(
      id: id,
      tr: tr.trim(),
      en: (en == null || en.isEmpty) ? tr.trim() : en,
      group: (j['group'] as String?) ?? 'other',
      sizeLabel: j['sizeLabel'] as String?,
      k: k,
      method: method,
      params: p,
      user: true,
      symbol: j['sym'] is String && (j['sym'] as String).isNotEmpty ? j['sym'] as String : null,
    );
  }
}

/// Vana akış katsayısı satırı (tam açık). Değerler katalog değil, K = n·fT'den
/// türetilen temsilî varsayılanlardır.
class ValveCv {
  /// Vana türü kimliği: gate | globe | angle | plug | ball | butterfly.
  final String type;
  final String tr;
  final String en;
  final String nominal;
  final int? dnMm;

  /// Sch 40 iç çapı [mm].
  final double dMm;

  /// Cv [US gpm / psi^0.5].
  final double cv;

  /// Kv [m³/h / bar^0.5].
  final double kv;
  final double openPct;
  const ValveCv({
    required this.type,
    required this.tr,
    required this.en,
    required this.nominal,
    this.dnMm,
    required this.dMm,
    required this.cv,
    required this.kv,
    this.openPct = 100,
  });
  String name(bool isTr) => isTr ? tr : en;
}

/// Genel pürüzlülük başvuru kaydı (aralık olabilir).
class RoughnessRec {
  final String id;
  final String tr;
  final String en;
  final double minMm;
  final double maxMm;
  const RoughnessRec(this.id, this.tr, this.en, this.minMm, this.maxMm);
  String name(bool isTr) => isTr ? tr : en;

  /// Tasarımda kullanılacak tipik değer (aralığın geometrik ortası).
  double get typicalMm =>
      (minMm > 0 && maxMm > 0) ? math.sqrt(minMm * maxMm) : (minMm + maxMm) / 2;
}

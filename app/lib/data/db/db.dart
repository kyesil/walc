/// Walculator veritabanı: akışkanlar, boru malzemeleri/ölçüleri, bağlantı elemanı K
/// değerleri, vana Cv/Kv, pürüzlülük referansı. Çevrimdışı, sabit (const) veri;
/// kullanıcı kayıtları `user_db.dart` üzerinden birleştirilir.
///
/// Not: `lib/core/catalog.dart` da bir `PipeSize` sınıfı tanımlar. İkisini birlikte
/// içe aktaran dosyalar `import '.../core/catalog.dart' hide PipeSize;` yazmalıdır.
///
/// Birimler: mm (çap, et, pürüzlülük), kg/m³, Pa·s, Pa (abs), °C.
library;

import 'dart:math' as math;

import '../../core/catalog.dart' as cat;
import '../../core/fitting_snapshot.dart' show formulaK;
import 'fittings_data.dart';
import 'fluids_data.dart';
import 'models.dart';
import 'pipes_data.dart';
import 'user_db.dart';
import 'valves_data.dart';

export 'models.dart';
export 'user_db.dart';

/// Türkçe harfleri katlayan, küçük harfe çeviren arama normalizasyonu.
String dbFold(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    b.write(switch (c) {
      'İ' || 'I' || 'ı' || 'i' => 'i',
      'Ş' || 'ş' => 's',
      'Ğ' || 'ğ' => 'g',
      'Ü' || 'ü' => 'u',
      'Ö' || 'ö' => 'o',
      'Ç' || 'ç' => 'c',
      _ => c.toLowerCase(),
    });
  }
  return b.toString();
}

bool _matches(String query, Iterable<String?> haystacks) {
  final q = dbFold(query).trim();
  if (q.isEmpty) return true;
  final h = haystacks.whereType<String>().map(dbFold).join(' | ');
  return q.split(RegExp(r'\s+')).every(h.contains);
}

/// Veritabanı sorguları ve K hesapları.
abstract final class Db {
  // ------------------------------------------------------------------ fluids
  static List<FluidRec>? _fluidCache;

  static List<FluidRec> get _builtinFluids => _fluidCache ??= [
        for (final r in kFluidsData) _fluidFromRow(r),
      ];

  static FluidRec _fluidFromRow(FluidRow r) {
    final pts = [for (final p in r.pts) FluidPoint(p.$1, p.$2, p.$3, p.$4)];
    var base = pts.first;
    for (final p in pts) {
      if ((p.tempC - 20).abs() < (base.tempC - 20).abs()) base = p;
    }
    final rec = FluidRec(
      id: r.id,
      tr: r.tr,
      en: r.en,
      group: r.group,
      tempC: base.tempC,
      rho: base.rho,
      mu: base.mu,
      pvPa: base.pvPa,
      formula: r.formula,
      confidence: r.conf,
      points: pts,
    );
    return r.id == 'water' ? rec.at(20) : rec;
  }

  /// Akışkanlar: yerleşik + kullanıcı. Her akışkan referans sıcaklığında (20 °C'ye en
  /// yakın nokta) bir kayıttır; başka sıcaklık için `rec.at(tempC)`.
  static List<FluidRec> fluids({String? query, String? group}) {
    final all = [..._builtinFluids, ...UserDb.instance.fluids];
    return [
      for (final f in all)
        if ((group == null || f.group == group) &&
            _matches(query ?? '', [f.tr, f.en, f.id, f.formula]))
          f
    ];
  }

  static FluidRec? fluidById(String id) {
    for (final f in UserDb.instance.fluids) {
      if (f.id == id) return f;
    }
    for (final f in _builtinFluids) {
      if (f.id == id) return f;
    }
    return null;
  }

  /// 20 °C'de su.
  static FluidRec get water => fluidById('water')!;

  static const fluidGroups = [
    'water', 'glycol', 'alcohol', 'hydrocarbon', 'oil', 'refrigerant', 'chemical'
  ];

  // --------------------------------------------------------------- materials
  static List<PipeMaterial>? _matCache;
  static Map<String, List<PipeSize>>? _sizeCache;

  /// Katalogdaki (`pipeCatalog`) serilerden yerleşik tabloda karşılığı olanlar.
  static const _catalogCovered = {
    'steel_sch40', 'steel_sch80', 'steel_en10255', 'ss_sch10s', 'hdpe_sdr11',
    'hdpe_sdr17', 'hdpe_sdr26',
  };

  /// Katalog adlarındaki rakamsız parantez eklerini (üretici/marka notları) atar.
  static String _noBrand(String s) =>
      s.replaceAll(RegExp(r'\s*\([^)\d]*\)'), '').replaceAll(RegExp(r'\s{2,}'), ' ').trim();

  static void _buildPipes() {
    final mats = <PipeMaterial>[];
    final sizes = <String, List<PipeSize>>{};
    for (final m in kPipeMaterialsData) {
      final rows = kPipeSizesData[m.id] ?? const <PipeSizeRow>[];
      sizes[m.id] = [
        for (final r in rows)
          PipeSize(
              materialId: m.id,
              nominal: r.$1,
              dnMm: r.$2,
              idMm: r.$3,
              odMm: r.$4,
              wallMm: r.$5,
              weightKgM: r.$6)
      ];
      mats.add(PipeMaterial(
        id: m.id,
        tr: m.tr,
        en: m.en,
        group: m.group,
        schedule: m.schedule,
        roughMm: m.roughMm,
        standard: m.standard,
        confidence: m.conf,
        sizeCount: rows.length,
      ));
    }
    // Eski sürtünme kataloğundan (Türkiye pazarı serileri) tekrarsız ekle.
    for (final s in cat.pipeCatalog) {
      if (_catalogCovered.contains(s.id)) continue;
      final id = 'cat-${s.id}';
      final group = switch (s.id) {
        'di_k9' || 'ci' => 'iron',
        'concrete' => 'concrete',
        _ => s.group,
      };
      sizes[id] = [
        for (final z in s.sizes)
          PipeSize(
              materialId: id,
              nominal: z.label,
              dnMm: z.dn,
              idMm: z.id,
              odMm: z.od,
              wallMm: (z.od - z.id) / 2)
      ];
      mats.add(PipeMaterial(
        id: id,
        tr: _noBrand(s.tr),
        en: _noBrand(s.en),
        group: group,
        roughMm: s.rough,
        standard: s.std == '-' ? null : s.std,
        source: 'catalog',
        sizeCount: s.sizes.length,
      ));
    }
    _matCache = mats;
    _sizeCache = sizes;
  }

  static List<PipeMaterial> get _builtinMaterials {
    if (_matCache == null) _buildPipes();
    return _matCache!;
  }

  static const materialGroups = [
    'steel', 'stainless', 'plastic', 'copper', 'iron', 'concrete', 'other'
  ];

  /// Boru malzemeleri/serileri: yerleşik + katalog + kullanıcı. [sizedOnly] true ise
  /// ölçü satırı olmayanlar (yalnız pürüzlülük kaydı) listelenmez.
  static List<PipeMaterial> materials({String? query, String? group, bool sizedOnly = false}) {
    final all = [..._builtinMaterials, ...UserDb.instance.materials];
    return [
      for (final m in all)
        if ((group == null || m.group == group) &&
            (!sizedOnly || m.hasSizes) &&
            _matches(query ?? '', [m.tr, m.en, m.id, m.standard, m.schedule]))
          m
    ];
  }

  static PipeMaterial? materialById(String id) {
    for (final m in UserDb.instance.materials) {
      if (m.id == id) return m;
    }
    for (final m in _builtinMaterials) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Malzemenin ölçü satırları (anma ölçüsü sırasında).
  static List<PipeSize> sizes(String materialId) {
    if (_sizeCache == null) _buildPipes();
    return _sizeCache![materialId] ?? UserDb.instance.sizesOf(materialId);
  }

  /// Etikete göre ölçü (`2"`, `110 mm`).
  static PipeSize? sizeByNominal(String materialId, String nominal) {
    for (final s in sizes(materialId)) {
      if (s.nominal == nominal) return s;
    }
    return null;
  }

  /// İç çapı [idMm]'e en yakın ölçü.
  static PipeSize? nearestSize(String materialId, double idMm) {
    PipeSize? best;
    for (final s in sizes(materialId)) {
      if (best == null || (s.idMm - idMm).abs() < (best.idMm - idMm).abs()) best = s;
    }
    return best;
  }

  /// [s]'den bir büyük iç çaplı ölçü (yoksa null).
  static PipeSize? nextSizeUp(String materialId, PipeSize s) {
    PipeSize? best;
    for (final z in sizes(materialId)) {
      if (z.idMm > s.idMm + 1e-6 && (best == null || z.idMm < best.idMm)) best = z;
    }
    return best;
  }

  /// [s]'den bir küçük iç çaplı ölçü (yoksa null).
  static PipeSize? nextSizeDown(String materialId, PipeSize s) {
    PipeSize? best;
    for (final z in sizes(materialId)) {
      if (z.idMm < s.idMm - 1e-6 && (best == null || z.idMm > best.idMm)) best = z;
    }
    return best;
  }

  /// Genel pürüzlülük başvuru tablosu (mm aralıkları).
  static List<RoughnessRec> roughness() => [
        for (final r in kRoughnessData) RoughnessRec(r.id, r.tr, r.en, r.minMm, r.maxMm)
      ];

  // ---------------------------------------------------------------- fittings
  static List<FittingRec>? _fitCache;

  static List<FittingRec> get _builtinFittings => _fitCache ??= [
        for (final r in kFittingsData) _fittingFromRow(r),
      ];

  static FittingRec _fittingFromRow(FittingRow r) => FittingRec(
        id: r.id,
        tr: r.tr,
        en: r.en,
        group: r.group,
        code: r.code,
        sizeLabel: r.refSize,
        k: r.k,
        method: r.method,
        confidence: r.conf,
        params: {
          if (r.n != null) 'n': r.n,
          if (r.d != null) 'd': r.d,
          if (r.ks != null) 'ks': r.ks,
          if (r.k1 != null) 'k1': r.k1,
          if (r.kinf != null) 'kinf': r.kinf,
          if (r.ki != null) 'ki': r.ki,
          if (r.kd != null) 'kd': r.kd,
          if (r.method == '2K') 'dia': r.dia,
          if (r.theta != null) 'theta': r.theta,
        },
      );

  static const fittingGroups = [
    'valve', 'check', 'elbow', 'tee', 'reducer', 'entrance', 'exit', 'other'
  ];

  /// Bağlantı elemanları: yerleşik + kullanıcı. [method] ile `K`/`fT`/`Ktab`/`2K`/`3K`/`exp`/`con`
  /// süzülebilir.
  static List<FittingRec> fittings({String? group, String? query, String? method}) {
    final all = [..._builtinFittings, ...UserDb.instance.fittings];
    return [
      for (final f in all)
        if ((group == null || f.group == group) &&
            (method == null || f.method == method) &&
            _matches(query ?? '', [f.tr, f.en, f.id, f.code]))
          f
    ];
  }

  static FittingRec? fittingById(String id) {
    for (final f in UserDb.instance.fittings) {
      if (f.id == id) return f;
    }
    for (final f in _builtinFittings) {
      if (f.id == id) return f;
    }
    return null;
  }

  /// Tam türbülans sürtünme faktörü fT (Darcy) — boru iç çapı [dMm] için tablo
  /// enterpolasyonu (ln d üzerinde doğrusal; uçlarda sabit).
  static double fT(double dMm) {
    final t = kFtTable;
    if (dMm <= t.first.$1) return t.first.$2;
    if (dMm >= t.last.$1) return t.last.$2;
    for (var i = 0; i + 1 < t.length; i++) {
      if (dMm <= t[i + 1].$1) {
        final w = (math.log(dMm) - math.log(t[i].$1)) /
            (math.log(t[i + 1].$1) - math.log(t[i].$1));
        return t[i].$2 + (t[i + 1].$2 - t[i].$2) * w;
      }
    }
    return t.last.$2;
  }

  /// F04-3: anma çapına göre K ölçekleme  K = K_ref · fT(d_req) / fT(d_ref),
  /// fT = [2·log10(3.7·D/ε)]⁻², ε = 0.046 mm. Çaplar mm.
  static double interpK(double kRef, double dRefMm, double dReqMm) {
    double ft(double d) {
      final l = 2 * math.log(3.7 * d / 0.046) / math.ln10;
      return 1 / (l * l);
    }

    return kRef * ft(dReqMm) / ft(dRefMm);
  }

  static const _refDmm = 102.26; // 4" Sch 40: kaynak tablo ekranlarının referans borusu

  /// Bağlantı elemanının K değeri (aşağı akış/yukarı akış tanımı: kaynak boru hızına göre).
  ///
  /// * [dMm]: boru iç çapı [mm]; verilmezse 4" (102.26 mm).
  /// * [re]: Reynolds sayısı (2K/3K ve genişleme/daralma için); null/≤0 = tam türbülans.
  /// * [d2Mm]: mansap (aşağı akış) iç çapı — yalnız `exp`/`con`; yoksa NaN döner
  ///   (`needsD2` ile denetleyin). `exp`/`con` K'sı memba (D1 = [dMm]) hızına göredir.
  /// * [f1]: memba borusu Darcy sürtünme faktörü (genişleme/daralma); yoksa Swamee–Jain
  ///   (ε = 0.046 mm, Re verilmişse) ya da 0.02.
  /// * [nominalMm]: 3K için anma çapı (verilmezse [dMm]).
  static double fittingK(FittingRec f,
      {double? dMm, double? re, double? d2Mm, double? f1, double? nominalMm}) {
    final d = (dMm != null && dMm > 0) ? dMm : _refDmm;
    switch (f.method) {
      case 'K':
        return f.k;
      case 'fT':
      case 'Ktab':
        if (dMm == null || dMm <= 0) return f.k;
        return _tableK(f, d);
      case '2K':
      case '3K':
        return formulaK(f.method, f.k, f.params, dMm: d, re: re, nominalMm: nominalMm);
      case 'exp':
      case 'con':
        if (d2Mm == null || d2Mm <= 0) return double.nan;
        final theta = (f.params['theta'] as num?)?.toDouble() ?? 180;
        return f.method == 'exp'
            ? expansionK(d1Mm: d, d2Mm: d2Mm, thetaDeg: theta, re: re, f1: f1)
            : contractionK(d1Mm: d, d2Mm: d2Mm, thetaDeg: theta, re: re, f1: f1);
    }
    return f.k;
  }

  /// K(d) tablosu: n_eff = K/fT tabloda ln d üzerinde enterpole edilir, K = n_eff·fT(d)
  /// (tablo noktalarında tablo değerini birebir verir).
  static double _tableK(FittingRec f, double d) {
    final ds = (f.params['d'] as List?)?.cast<double>();
    final ks = (f.params['ks'] as List?)?.cast<double>();
    if (ds == null || ks == null || ds.isEmpty) return f.k;
    double nEff(int i) => ks[i] / fT(ds[i]);
    double n;
    if (d <= ds.first) {
      n = nEff(0);
    } else if (d >= ds.last) {
      n = nEff(ds.length - 1);
    } else {
      var i = 0;
      while (i + 1 < ds.length && ds[i + 1] < d) {
        i++;
      }
      final w = (math.log(d) - math.log(ds[i])) / (math.log(ds[i + 1]) - math.log(ds[i]));
      n = nEff(i) + (nEff(i + 1) - nEff(i)) * w;
    }
    return n * fT(d);
  }

  static double _darcyF(double? re, double dMm, double? f1) {
    if (f1 != null && f1 > 0) return f1;
    if (re == null || re <= 0) return 0.02;
    if (re < 2300) return 64 / re;
    final a = 0.046 / (3.7 * dMm) + 5.74 / math.pow(re, 0.9);
    final l = math.log(a) / math.ln10;
    return 0.25 / (l * l);
  }

  /// F04-6/F04-7: ani/kademeli genişleme K'sı (memba = küçük boru D1 hızına göre).
  /// [thetaDeg]: koninin toplam tepe açısı; ≥ 45° için ani genişleme ifadesi.
  static double expansionK(
      {required double d1Mm,
      required double d2Mm,
      double thetaDeg = 180,
      double? re,
      double? f1}) {
    if (d2Mm <= d1Mm) return 0;
    final b = d1Mm / d2Mm;
    final lam = re != null && re > 0 && re <= 4000;
    final f = _darcyF(re, d1Mm, f1);
    final b2 = b * b;
    if (thetaDeg < 45) {
      final s = math.sin(thetaDeg * math.pi / 360);
      return lam
          ? 5.2 * (1 - b2 * b2) * s
          : 2.6 * (1 + 0.8 * f) * math.pow(1 - b2, 2) * s;
    }
    return lam ? 2 * (1 - b2 * b2) : (1 + 0.8 * f) * math.pow(1 - b2, 2).toDouble();
  }

  /// F04-8/F04-9: ani/kademeli daralma K'sı. D1 = büyük (memba) boru; K **memba
  /// (büyük boru) hızına** göredir; küçük boru hızına çevirmek için `K·(d2/d1)⁴`.
  static double contractionK(
      {required double d1Mm,
      required double d2Mm,
      double thetaDeg = 180,
      double? re,
      double? f1}) {
    if (d2Mm >= d1Mm) return 0;
    final r = d1Mm / d2Mm;
    final lam = re != null && re > 0 && re <= 2500;
    final f = _darcyF(re, d1Mm, f1);
    final r2 = r * r;
    final sudden = lam
        ? (1.2 + 160 / re) * (r2 * r2 - 1)
        : (0.6 + 0.48 * f) * r2 * (r2 - 1);
    if (thetaDeg < 45) return 1.6 * sudden * math.sin(thetaDeg * math.pi / 360);
    return sudden * math.sqrt(math.sin(thetaDeg * math.pi / 360));
  }

  // ------------------------------------------------------------------ valves
  static List<ValveCv>? _valveCache;

  static List<ValveCv> get _builtinValves => _valveCache ??= [
        for (final r in kValveCvData)
          ValveCv(
              type: r.type,
              tr: r.tr,
              en: r.en,
              nominal: r.nominal,
              dnMm: r.dn,
              dMm: r.dMm,
              cv: r.cv,
              kv: r.kv,
              openPct: r.openPct)
      ];

  /// Vana Cv/Kv satırları (temsilî varsayılanlar; katalog değeri değildir).
  static List<ValveCv> valves({String? type}) =>
      [for (final v in _builtinValves) if (type == null || v.type == type) v];

  /// Vana türleri (kimlik + adlar).
  static List<({String id, String tr, String en})> valveTypes() {
    final seen = <String>{};
    return [
      for (final v in _builtinValves)
        if (seen.add(v.type)) (id: v.type, tr: v.tr, en: v.en)
    ];
  }

  /// [type] vanasının [dMm] iç çaplı boruda Cv/Kv'si (tablo noktaları arasında
  /// log-log, uçların dışında Cv ∝ d² ile ölçeklenir).
  static ({double cv, double kv})? valveCv(String type, double dMm) {
    final rows = valves(type: type)..sort((a, b) => a.dMm.compareTo(b.dMm));
    if (rows.isEmpty || dMm <= 0) return null;
    double pick(double Function(ValveCv) g) {
      if (dMm <= rows.first.dMm) return g(rows.first) * math.pow(dMm / rows.first.dMm, 2);
      if (dMm >= rows.last.dMm) return g(rows.last) * math.pow(dMm / rows.last.dMm, 2);
      for (var i = 0; i + 1 < rows.length; i++) {
        if (dMm <= rows[i + 1].dMm) {
          final w = (math.log(dMm) - math.log(rows[i].dMm)) /
              (math.log(rows[i + 1].dMm) - math.log(rows[i].dMm));
          return math.exp(math.log(g(rows[i])) +
              (math.log(g(rows[i + 1])) - math.log(g(rows[i]))) * w);
        }
      }
      return g(rows.last);
    }

    return (cv: pick((v) => v.cv), kv: pick((v) => v.kv));
  }

  /// F04-13: Kv = 0.86497767·Cv.
  static double kvFromCv(double cv) => 0.86497767 * cv;

  /// F04-13: Cv = Kv / 0.86497767.
  static double cvFromKv(double kv) => kv / 0.86497767;

  /// F04-14: Kv'den eşdeğer bağlantı K'sı (boru hızına göre), K = 2.592e9·A²/Kv²,
  /// A = π/4·D² [m²]; [dMm] boru iç çapı [mm].
  static double kFromKv(double kv, double dMm) {
    final a = math.pi / 4 * math.pow(dMm / 1000, 2);
    return 2.592e9 * a * a / (kv * kv);
  }

  /// F04-14: Cv'den eşdeğer K (Cv → Kv ∘ F04-13).
  static double kFromCv(double cv, double dMm) => kFromKv(kvFromCv(cv), dMm);

  /// F04-22 literatür tablosundan keskin kenarlı orifis K'sı (boru hızına göre);
  /// [beta] = d0/d1 (0.14 … 1). Tablonun altında K ∝ β⁻⁴ ile genişletilir.
  static double orificeKPipe(double beta) {
    final t = kOrificeKData;
    if (beta >= t.last.$1) return 0;
    if (beta <= t.first.$1) {
      return t.first.$2 * math.pow(t.first.$1 / beta, 4);
    }
    for (var i = 0; i + 1 < t.length; i++) {
      if (beta <= t[i + 1].$1) {
        final (b0, k0) = t[i];
        final (b1, k1) = t[i + 1];
        final w = (beta - b0) / (b1 - b0);
        if (k0 > 0 && k1 > 0) {
          return math.exp(math.log(k0) + (math.log(k1) - math.log(k0)) * w);
        }
        return k0 + (k1 - k0) * w;
      }
    }
    return 0;
  }
}

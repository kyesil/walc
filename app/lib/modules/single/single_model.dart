/// Tek boru modülü — proje yükü (`p.ext['single']`) ve hesap köprüsü.
///
/// Yük JSON-güvenlidir; tüm sayılar SI (m, m³/s, Pa mutlak, kg/m³, Pa·s, °C).
/// Hesap: [computeSingle] bağlantı elemanı K'larını (çapa/Re'ye bağlı olabilir) borunun
/// geçerli çapı ve Re'si ile birkaç kez yeniden hesaplayıp [solveSingle] çağırır.
library;

import '../../core/fitting_snapshot.dart';
import '../../data/db/db.dart';
import '../../data/db/fitting_library.dart';
import 'single_core.dart';

/// °C → K. Yükte sıcaklık °C saklanır; `'temperature'` büyüklüğünün SI birimi K'dir,
/// bu yüzden UnitField / fmtQ / fmtSi'ye her zaman bununla verilir.
double celsiusToK(double c) => c + 273.15;

/// K → °C (UnitField'den gelen SI değeri yüke yazarken).
double kToCelsius(double k) => k - 273.15;

/// Yük şeması sürümü.
const int singleSchema = 1;

/// Yükteki mod kimlikleri.
const Map<SingleUnknown, String> modeIds = {
  SingleUnknown.pressureDrop: 'dp',
  SingleUnknown.flow: 'q',
  SingleUnknown.diameter: 'd',
  SingleUnknown.length: 'l',
};

SingleUnknown modeFromId(Object? id) =>
    modeIds.entries.firstWhere((e) => e.value == id, orElse: () => modeIds.entries.first).key;

double? _d(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

/// Boruya atanmış bir bağlantı elemanı satırı.
class FitEntry {
  FitEntry({this.id, this.name = '', this.k = 0, this.qty = 1, this.outlet = false, this.snap});

  /// Veritabanı bağlantı elemanı kimliği (null = kullanıcının elle girdiği K).
  String? id;

  /// Görünen ad (kullanıcı K'sı için kullanıcının yazdığı ad).
  String name;

  /// Elle girilen K (id null ise) ya da son hesaplanan K (id doluysa, gösterim için).
  double k;
  int qty;

  /// Çıkış tarafında mı (false = giriş tarafı).
  bool outlet;

  /// Kullanıcı elemanının projede saklanan tanımı (bkz. `fitting_library.dart`); hesap
  /// kütüphane yerine bunu kullanır. Yerleşik ve elle girilen elemanlarda null.
  Map<String, dynamic>? snap;

  /// Tanımı kütüphane kaydının kopyasıyla değiştirir (ad ve yedek K dahil).
  void setSnapshot(Map<String, dynamic> s, {double? dM}) {
    snap = s;
    name = snapshotName(s, false);
    final v = snapshotK(s, dMm: (dM ?? 0.05) * 1000);
    if (v.isFinite && v >= 0) k = v;
  }

  /// Gösterilecek ad: önce projedeki tanım, sonra kütüphane, yoksa saklanan ad.
  String label(bool isTr) {
    if (id == null) return name;
    return resolveFitting(id!, snap)?.name(isTr) ?? name;
  }

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'n': name,
        'k': k,
        'q': qty,
        if (outlet) 'o': true,
        if (snap != null) 's': snap,
      };

  static FitEntry fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return FitEntry(
      id: m['id'] as String?,
      name: (m['n'] as String?) ?? '',
      k: _d(m['k']) ?? 0,
      qty: (m['q'] as num?)?.toInt() ?? 1,
      outlet: m['o'] == true,
      snap: m['id'] == null ? null : cleanSnapshot(m['s']),
    );
  }

  FitEntry copy() => FitEntry(
      id: id, name: name, k: k, qty: qty, outlet: outlet, snap: cleanSnapshot(snap));
}

/// Tek boru hesabının kalıcı durumu.
class SingleState {
  SingleState();

  SingleUnknown mode = SingleUnknown.pressureDrop;
  FrictionMethod method = FrictionMethod.darcyWeisbach;
  double hwC = 140;

  // akışkan
  String? fluidId = 'water';
  String fluidTr = 'Su', fluidEn = 'Water';
  double tempC = 20;
  double? rho = 998.2;
  double? mu = 1.002e-3;

  /// true: ρ/μ kullanıcı tarafından bu hesap için değiştirildi (TB-044).
  bool fluidOverride = false;

  // boru
  String? materialId = 'steel-ansi-sch-40';
  String materialTr = 'Çelik (ANSI) Sch. 40', materialEn = 'Steel (ANSI) Sch. 40';
  String? nominal = '2"';
  double? d = 0.052502; // iç çap m
  double? e = 0.046e-3; // pürüzlülük m
  double? wall = 0.003912; // et kalınlığı m (su darbesi için)
  String pipeGroup = 'steel';

  double? length = 100;
  double? dz = 0;

  List<FitEntry> fittings = [];

  /// Giriş: none | sharp | projecting | rounded
  String entrance = 'none';
  double roundRd = 0.1;

  /// Çıkışta hız yükü kaybı (depoya/atmosfere boşalma, K = 1).
  bool exitLoss = false;

  /// Debi girişi: vol | mass | vel
  String flowKind = 'vol';
  double? q = 10 / 3600;

  /// Basınç girişi: dp (doğrudan fark) | p12 (giriş + çıkış basıncı)
  String pMode = 'dp';
  double? dp = 1e5;

  /// Mutlak giriş / çıkış basıncı, Pa.
  double? p1Abs;
  double? p2Abs;

  /// Hız-darbe tahmini için kapanma hızı değişimi (null = tam kapanma, Δv = v).
  double? hammerDv;

  /// Çap önerisi için azami eğim, m / 100 m.
  double gradMax = 3.0;

  /// Geçerli modun alan başına birim tercihi (alan anahtarı → birim kimliği, TB-017).
  Map<String, String> units = {};

  /// Diğer modların birim tercihleri (mod kimliği → [units]); [switchMode] değiştirir.
  /// Henüz açılmamış mod burada yoktur ve ilk geçişte o anki birimleri devralır.
  Map<String, Map<String, String>> modeUnits = {};

  /// Kopyası olmayan kullanıcı elemanlarına (eski projeler) kütüphanedeki tanımı gömer;
  /// değişiklik olduysa true.
  bool captureSnapshots() {
    var any = false;
    for (final f in fittings) {
      if (f.id == null || f.snap != null) continue;
      final s = librarySnapshot(f.id!);
      if (s == null) continue;
      f.snap = s;
      any = true;
    }
    return any;
  }

  /// Modların son çözülen değerleri (mod değişince girdi varsayılanı olur): dp Pa, q m³/s, d m, l m.
  Map<String, double> last = {};

  String fluidName(bool tr) => tr ? fluidTr : fluidEn;
  String materialName(bool tr) => tr ? materialTr : materialEn;

  Map<String, dynamic> toJson() => {
        'v': singleSchema,
        'mode': modeIds[mode],
        'method': method == FrictionMethod.hazenWilliams ? 'hw' : 'dw',
        'hwC': hwC,
        'fluid': {
          if (fluidId != null) 'id': fluidId,
          'tr': fluidTr,
          'en': fluidEn,
          't': tempC,
          'rho': rho,
          'mu': mu,
          if (fluidOverride) 'ovr': true,
        },
        'pipe': {
          if (materialId != null) 'mat': materialId,
          'tr': materialTr,
          'en': materialEn,
          if (nominal != null) 'nom': nominal,
          'd': d,
          'e': e,
          'wall': wall,
          'grp': pipeGroup,
        },
        'L': length,
        'dz': dz,
        'fit': [for (final f in fittings) f.toJson()],
        'ent': entrance,
        'rd': roundRd,
        'exit': exitLoss,
        'fk': flowKind,
        'q': q,
        'pm': pMode,
        'dp': dp,
        'p1': p1Abs,
        'p2': p2Abs,
        'dv': hammerDv,
        'gmax': gradMax,
        'u': units,
        if (modeUnits.isNotEmpty) 'um': modeUnits,
        'last': last,
      };

  static SingleState fromJson(Object? j) {
    final s = SingleState();
    if (j is! Map) return s;
    s.mode = modeFromId(j['mode']);
    s.method = j['method'] == 'hw' ? FrictionMethod.hazenWilliams : FrictionMethod.darcyWeisbach;
    s.hwC = _d(j['hwC']) ?? 140;
    final f = j['fluid'];
    if (f is Map) {
      s.fluidId = f['id'] as String?;
      s.fluidTr = (f['tr'] as String?) ?? s.fluidTr;
      s.fluidEn = (f['en'] as String?) ?? s.fluidEn;
      s.tempC = _d(f['t']) ?? 20;
      s.rho = _d(f['rho']);
      s.mu = _d(f['mu']);
      s.fluidOverride = f['ovr'] == true;
    }
    final p = j['pipe'];
    if (p is Map) {
      s.materialId = p['mat'] as String?;
      s.materialTr = (p['tr'] as String?) ?? '';
      s.materialEn = (p['en'] as String?) ?? '';
      s.nominal = p['nom'] as String?;
      s.d = _d(p['d']);
      s.e = _d(p['e']);
      s.wall = _d(p['wall']);
      s.pipeGroup = (p['grp'] as String?) ?? 'steel';
    }
    s.length = _d(j['L']);
    s.dz = _d(j['dz']);
    s.fittings = [for (final x in (j['fit'] as List? ?? const [])) FitEntry.fromJson(x)];
    s.entrance = (j['ent'] as String?) ?? 'none';
    s.roundRd = _d(j['rd']) ?? 0.1;
    s.exitLoss = j['exit'] == true;
    s.flowKind = (j['fk'] as String?) ?? 'vol';
    s.q = _d(j['q']);
    s.pMode = (j['pm'] as String?) ?? 'dp';
    s.dp = _d(j['dp']);
    s.p1Abs = _d(j['p1']);
    s.p2Abs = _d(j['p2']);
    s.hammerDv = _d(j['dv']);
    s.gradMax = _d(j['gmax']) ?? 3.0;
    Map<String, String> unitMap(Object? m) =>
        {if (m is Map) for (final e in m.entries) '${e.key}': '${e.value}'};
    s.units = unitMap(j['u']);
    final um = j['um'];
    s.modeUnits = {
      if (um is Map)
        for (final id in modeIds.values)
          if (id != modeIds[s.mode] && um[id] is Map) id: unitMap(um[id]),
    };
    s.last = {
      for (final e in (j['last'] as Map? ?? const {}).entries)
        if (e.value is num) '${e.key}': (e.value as num).toDouble(),
    };
    return s;
  }

  SingleState copy() => SingleState.fromJson(toJson());

  /// Mod değiştir: girdiler korunur (TB-040); eski bilinmeyenin son sonucu, yeni modda
  /// girdi olarak boşsa onun varsayılanı olur. Her mod kendi birim tercihlerini hatırlar.
  void switchMode(SingleUnknown to) {
    if (to == mode) return;
    final prev = mode;
    final v = last[modeIds[prev]!];
    if (v != null && v.isFinite && v > 0) {
      switch (prev) {
        case SingleUnknown.pressureDrop:
          dp = v;
          if (pMode == 'p12' && p1Abs != null) p2Abs = p1Abs! - v;
        case SingleUnknown.flow:
          q = v;
        case SingleUnknown.diameter:
          d = v;
          nominal = null; // tam değer; katalog ölçüsü değil
        case SingleUnknown.length:
          length = v;
      }
    }
    modeUnits[modeIds[prev]!] = units;
    units = modeUnits.remove(modeIds[to]!) ?? Map.of(units);
    mode = to;
  }

  /// Etkin toplam basınç farkı p1 − p2, Pa.
  double? get effectiveDp {
    if (pMode == 'p12') {
      if (p1Abs == null || p2Abs == null) return null;
      return p1Abs! - p2Abs!;
    }
    return dp;
  }

  /// Giriş K'sı.
  double get kEntrance => switch (entrance) {
        'sharp' => entranceK(),
        'projecting' => entranceK(projecting: true),
        'rounded' => entranceK(rOverD: roundRd),
        _ => 0,
      };
}

/// Hesabı engelleyen eksik girdi anahtarları.
enum SingleField { rho, mu, d, e, length, dz, q, dp, p1, p2, hwC }

/// Hesap sonucu + bağlam.
class SingleOutcome {
  SingleOutcome({
    required this.missing,
    this.solution,
    this.pipe,
    this.fittingK = const [],
    this.suggested,
    this.suggestedResult,
    this.vapourPressure,
  });

  /// Eksik / geçersiz girdiler (boşsa hesap yapıldı).
  final List<SingleField> missing;
  final SingleSolution? solution;

  /// Çözümde kullanılan boru tanımı (K'lar çözülmüş).
  final SinglePipe? pipe;

  /// Her bağlantı satırı için kullanılan K (adet hariç), [SingleState.fittings] sırasıyla.
  final List<double> fittingK;

  /// Çap modunda bir üst katalog ölçüsü ve o ölçüdeki basınç kaybı.
  final PipeSize? suggested;
  final SingleResult? suggestedResult;

  /// Akışkanın buhar basıncı (Pa, mutlak), biliniyorsa.
  final double? vapourPressure;

  SingleResult? get main => solution?.main;
  bool get ok => missing.isEmpty && (solution?.main.ok ?? false);
}

/// Elemanın K'sı (çapa / Re'ye bağlı olabilir): projedeki tanım kopyası, yoksa
/// veritabanı kaydı; o da yoksa saklanan / elle girilmiş K.
double resolveK(FitEntry f, {required double dM, double? re}) {
  if (f.id == null) return f.k;
  final rec = resolveFitting(f.id!, f.snap);
  if (rec == null) return f.k;
  final k = Db.fittingK(rec, dMm: dM * 1000, re: re);
  return k.isFinite && k >= 0 ? k : f.k;
}

/// Basınç dalgası hızı tahmini (m/s): et kalınlığı biliniyorsa Korteweg, değilse
/// malzeme grubuna göre tipik değer (öneri #32 — "tahmin").
double estimateWaveSpeed(SingleState s, double rho, double d) {
  final water = s.fluidId == 'water';
  final kBulk = water ? 2.2e9 : 1.5e9;
  final id = (s.materialId ?? '').toLowerCase();
  final double? young = switch (s.pipeGroup) {
    'steel' => 200e9,
    'stainless' => 193e9,
    'copper' => 117e9,
    'iron' => id.contains('ductile') || id.contains('sfero') ? 170e9 : 100e9,
    'concrete' => 30e9,
    'plastic' => id.contains('pvc')
        ? 3.0e9
        : (id.contains('pp') ? 1.3e9 : (id.contains('pe') ? 1.0e9 : 2.0e9)),
    _ => null,
  };
  final w = s.wall;
  if (young != null && w != null && w > 0) {
    return waveSpeed(bulkModulus: kBulk, rho: rho, d: d, wall: w, youngModulus: young);
  }
  final key = switch (s.pipeGroup) {
    'steel' || 'stainless' => 'steel',
    'iron' => 'cast_iron',
    'copper' => 'copper',
    'concrete' => 'concrete',
    'plastic' => id.contains('pvc') ? 'pvc' : 'pe',
    _ => 'steel',
  };
  return typicalWaveSpeed[key]!;
}

/// Durumdan tam hesap. [vMin]/[vMax] hız uyarı sınırları (m/s, ayarlardan).
SingleOutcome computeSingle(SingleState s, {double vMin = 0.5, double vMax = 3.0}) {
  final miss = <SingleField>[];
  bool bad(double? v, {bool allowZero = false, bool allowNeg = false}) =>
      v == null || !v.isFinite || (!allowNeg && (allowZero ? v < 0 : v <= 0));
  if (bad(s.rho)) miss.add(SingleField.rho);
  if (bad(s.mu)) miss.add(SingleField.mu);
  if (s.mode != SingleUnknown.diameter && bad(s.d)) miss.add(SingleField.d);
  if (bad(s.e, allowZero: true)) miss.add(SingleField.e);
  if (s.mode != SingleUnknown.length && bad(s.length)) miss.add(SingleField.length);
  if (bad(s.dz, allowNeg: true)) miss.add(SingleField.dz);
  if (s.mode != SingleUnknown.flow && bad(s.q)) miss.add(SingleField.q);
  if (s.method == FrictionMethod.hazenWilliams && bad(s.hwC)) miss.add(SingleField.hwC);
  if (s.mode != SingleUnknown.pressureDrop) {
    if (s.pMode == 'p12') {
      if (bad(s.p1Abs, allowNeg: true)) miss.add(SingleField.p1);
      if (bad(s.p2Abs, allowNeg: true)) miss.add(SingleField.p2);
    } else if (bad(s.dp, allowNeg: true)) {
      miss.add(SingleField.dp);
    }
  }
  if (miss.isNotEmpty) return SingleOutcome(missing: miss);

  final rho = s.rho!, mu = s.mu!;
  final dpIn = s.effectiveDp ?? 0;
  // Basınç kaybı modunda giriş basıncı isteğe bağlıdır (çıkış basıncı için).
  final inlet = (s.pMode == 'p12' || s.mode == SingleUnknown.pressureDrop) ? s.p1Abs : null;
  var dGuess = s.mode == SingleUnknown.diameter ? (s.last['d'] ?? s.d ?? 0.05) : s.d!;
  double? reGuess;
  late SinglePipe pipe;
  late SingleSolution sol;
  var ks = <double>[];
  for (var pass = 0; pass < 4; pass++) {
    final newKs = [for (final f in s.fittings) resolveK(f, dM: dGuess, re: reGuess)];
    final same = ks.length == newKs.length &&
        Iterable<int>.generate(ks.length).every((i) => (ks[i] - newKs[i]).abs() <= 1e-9 * (1 + ks[i]));
    if (pass > 0 && same) break;
    ks = newKs;
    pipe = SinglePipe(
      rho: rho,
      mu: mu,
      diameter: s.d ?? dGuess,
      roughness: s.e!,
      length: s.length ?? 0,
      dz: s.dz!,
      fittings: [
        for (var i = 0; i < s.fittings.length; i++)
          PipeFitting(k: ks[i], qty: s.fittings[i].qty, label: s.fittings[i].name, atOutlet: s.fittings[i].outlet),
      ],
      kEntrance: s.kEntrance,
      kExit: s.exitLoss ? exitK : 0,
      inletPressure: inlet,
      method: s.method,
      hwC: s.hwC,
      vMin: vMin,
      vMax: vMax,
    );
    sol = solveSingle(pipe, s.mode, flow: s.q ?? 0, pressureDrop: dpIn);
    if (!sol.main.ok) break;
    dGuess = sol.main.diameter;
    reGuess = sol.main.re;
    if (s.fittings.every((f) => f.id == null)) break;
  }

  PipeSize? sug;
  SingleResult? sugRes;
  if (s.mode == SingleUnknown.diameter && sol.main.ok && s.materialId != null) {
    final sizes = Db.sizes(s.materialId!);
    PipeSize? best;
    for (final z in sizes) {
      if (z.idMm / 1000 >= sol.main.diameter * (1 - 1e-9) && (best == null || z.idMm < best.idMm)) best = z;
    }
    if (best != null) {
      sug = best;
      final dS = best.idMm / 1000;
      final pS = SinglePipe(
        rho: rho,
        mu: mu,
        diameter: dS,
        roughness: pipe.roughness,
        length: pipe.length,
        dz: pipe.dz,
        fittings: [
          for (var i = 0; i < s.fittings.length; i++)
            PipeFitting(k: resolveK(s.fittings[i], dM: dS), qty: s.fittings[i].qty, atOutlet: s.fittings[i].outlet),
        ],
        kEntrance: pipe.kEntrance,
        kExit: pipe.kExit,
        inletPressure: inlet,
        method: s.method,
        hwC: s.hwC,
        vMin: vMin,
        vMax: vMax,
      );
      sugRes = solvePressureDrop(pS, flow: s.q!);
    }
  }

  double? pv;
  if (s.fluidId != null && !s.fluidOverride) {
    final f = Db.fluidById(s.fluidId!);
    pv = f?.at(s.tempC).pvPa;
  }

  return SingleOutcome(
    missing: const [],
    solution: sol,
    pipe: pipe,
    fittingK: ks,
    suggested: sug,
    suggestedResult: sugRes,
    vapourPressure: pv,
  );
}

/// Ana sayfa özeti için kısa SI değerleri (biçimlendirme UI'da).
({SingleUnknown mode, double? value}) summaryValue(SingleState s) {
  final o = computeSingle(s);
  final r = o.main;
  if (!o.ok || r == null) return (mode: s.mode, value: null);
  return (mode: s.mode, value: solvedValue(r));
}

/// Pompa modülünün proje yükü (`Project.ext['pump']`) ve hesap zinciri.
/// Saf Dart (Flutter yok) — sayfa, özet, rapor ve testler aynı hesabı kullanır.
library;

import 'dart:math' as math;

import 'pump_core.dart';
import 'pump_data.dart';
import 'pump_extras.dart';
import 'pump_family.dart';
import 'pump_network.dart';

/// Yük şema sürümü.
const int pumpDocVersion = 1;

double _n(Object? v, double def) => v is num && v.isFinite ? v.toDouble() : def;
double? _nn(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
String _s(Object? v, String def) => v is String ? v : def;

/// Pompa modülü belgesi (tüm girişler SI).
class PumpDoc {
  PumpDoc();

  // ---- sistem ----
  /// 'design' (statik yük + tasarım noktası) | 'project' (sürtünme projesi) |
  /// 'network' (çözülmüş ağdaki pompa) | 'points'.
  String sysMode = 'design';

  /// Statik yük Hs [m].
  double hs = 10;

  /// Tasarım debisi [m³/s].
  double sysQ = 0.01;

  /// Tasarım debisindeki toplam basma [m].
  double sysH = 25;

  /// Kayıp üssü n.
  double sysN = 2;

  /// Seçili sürtünme projesi kimliği.
  String? projId;

  /// Örnek noktalar (Q m³/s, H m) — 'points' modunda kullanıcı, 'project'
  /// modunda son okunan sistem eğrisinin anlık kopyası (özet/rapor için).
  List<(double, double)> sysPts = [];

  /// Anlık kopyanın alındığı proje adı.
  String projName = '';

  /// Seçili ağ projesi ve okunan pompa ('network' modu).
  String? netProjId;
  String netProjName = '';
  NetPumpSnapshot? net;

  /// 'network' modunda emme basıncı ve NPSHa ağ çözümünden alınır.
  bool netSuction = true;

  /// Emme tarafı gerçekten ağdan mı geliyor.
  bool get suctionFromNet => sysMode == 'network' && net != null && netSuction;

  // ---- pompa ----
  /// 'curve' | 'flow' (sabit debi) | 'head' (sabit basma artışı).
  String kind = 'curve';
  double fixQ = 0.01, fixH = 20;
  double? fixEta;

  /// Sabit debi tabanı: 'vol' (hacimsel, [fixQ]) | 'mass' (kütlesel, [fixM]).
  String fixBasis = 'vol';

  /// Sabit kütlesel debi [kg/s] ('mass' tabanında; Q = ṁ/ρ).
  double fixM = 10;

  /// Sabit debili pompanın hacimsel debisi [m³/s] (kütlesel tabanda akışkan
  /// yoğunluğu ile çevrilir, F01-1).
  double get fixFlowQ => fixBasis == 'mass' ? volumeFlowFromMass(fixM, rho) : fixQ;

  /// Eğri noktaları (referans devir/çapta).
  List<PumpPoint> pts = [];
  double speed = 0; // rpm
  double dia = 0; // m
  FitMethod fit = FitMethod.auto;
  String name = '';
  String? libId;

  /// Eğri ayarı: basma kaydırma [m] ve eğrilik κ ([adjustPoints]); 0 = ayarsız.
  double adjH = 0, adjK = 0;
  bool get hasAdjust => adjH != 0 || adjK != 0;

  /// Ayar uygulanmış eğri noktaları (ham noktalar [pts] değişmez).
  List<PumpPoint> get adjustedPts => adjustPoints(pts, dH: adjH, curvature: adjK);

  /// Aynı devirde başka çaplarda ölçülmüş eğriler ([pts] hariç).
  List<MeasuredCurve> meas = [];

  /// Projede saklanan katalog görseli.
  PumpPicture? picture;

  // ---- akışkan ----
  String fluidName = '';
  double rho = rhoWater20;
  double tC = 20;

  /// Buhar basıncı [Pa]; null → su (F09-6) sıcaklıktan.
  double? pv;

  // ---- işletme ----
  double speedRatio = 1, diaRatio = 1;
  double etaDrop = 0;

  /// Çark kırpmada verim kaybı (%10 çap küçülmesi başına kesir; yalnız benzeşimde).
  double etaTrim = 0;
  double porLo = 0.7, porHi = 1.2, minF = 0.2;
  double motorEff = 0.92;

  /// Çark zarfı: en küçük / en büyük çap oranı D/D₀ (null = zarf yok).
  double? envLo, envHi;

  /// Zarf tanımlı mı (0 < alt < üst).
  bool get hasEnvelope => envLo != null && envHi != null && envLo! > 0 && envHi! > envLo!;

  // ---- NPSH ----
  /// 'open' (açık tank) | 'closed' (basınçlı kap).
  String npshMode = 'open';
  double alt = 0; // m
  double pTank = 0; // Pa gösterge
  double zS = 2; // m, yüzey pompa ekseni üstünde +
  double hfS = 0.5; // m, emme kaybı
  double vIn = 1.0; // m/s
  bool incV = false;
  double margin = 0.2;

  // ---- seri / paralel ----
  /// 'single' | 'parallel' | 'series'.
  String combo = 'single';
  int count = 2;

  /// Farklı ikinci pompa (null = özdeş).
  LibraryPump? other;

  // ---- enerji ----
  double hours = 4000;
  double tariff = 3.0;
  String currency = '₺';
  double vfdEff = 0.97;

  /// Yük profili: (debi kesri, saat).
  List<(double, double)> profile = [(1.0, 1500), (0.8, 1500), (0.6, 1000)];

  // ---- kütüphane ----
  List<LibraryPump> my = [];

  // ---- grafik ----
  Set<String> show = {'eta', 'por', 'bep', 'npshr', 'power', 'env', 'iso', 'img'};

  /// Alan birimleri (alan kimliği → birim kimliği).
  Map<String, String> units = {};

  /// Proje yükünden okur (bozuk alanlar varsayılana döner).
  static PumpDoc fromJson(Object? raw) {
    final d = PumpDoc();
    if (raw is! Map) return d;
    final j = raw.cast<String, dynamic>();
    final s = j['sys'];
    if (s is Map) {
      d.sysMode = _s(s['mode'], 'design');
      d.hs = _n(s['hs'], d.hs);
      d.sysQ = _n(s['q'], d.sysQ);
      d.sysH = _n(s['h'], d.sysH);
      d.sysN = _n(s['n'], 2);
      d.projId = s['pid'] as String?;
      d.projName = _s(s['pname'], '');
      final pts = s['pts'];
      if (pts is List) {
        d.sysPts = [
          for (final p in pts)
            if (p is List && p.length >= 2 && _nn(p[0]) != null && _nn(p[1]) != null)
              (_nn(p[0])!, _nn(p[1])!)
        ];
      }
      d.netProjId = s['npid'] is String ? s['npid'] as String : null;
      d.netProjName = _s(s['npname'], '');
      d.net = NetPumpSnapshot.fromJson(s['net']);
    }
    d.picture = PumpPicture.fromJson(j['img']);
    final p = j['pump'];
    if (p is Map) {
      d.kind = _s(p['kind'], 'curve');
      d.fixQ = _n(p['fq'], d.fixQ);
      d.fixH = _n(p['fh'], d.fixH);
      d.fixEta = _nn(p['fe']);
      final pts = p['pts'];
      if (pts is List) {
        d.pts = [
          for (final x in pts)
            if (x is Map) PumpPoint.fromJson(x.cast<String, dynamic>())
        ];
      }
      d.speed = _n(p['n'], 0);
      d.dia = _n(p['d'], 0);
      d.fit = FitMethod.values.firstWhere((e) => e.name == p['fit'], orElse: () => FitMethod.auto);
      d.name = _s(p['name'], '');
      d.libId = p['lib'] as String?;
      d.fixBasis = p['fb'] == 'mass' ? 'mass' : 'vol';
      d.fixM = _n(p['fm'], d.fixM);
      d.adjH = _n(p['ah'], 0);
      d.adjK = _n(p['ak'], 0);
      final ms = p['meas'];
      if (ms is List) {
        d.meas = [
          for (final x in ms)
            if (x is Map) MeasuredCurve.fromJson(x.cast<String, dynamic>())
        ];
      }
    }
    final f = j['fluid'];
    if (f is Map) {
      d.fluidName = _s(f['name'], '');
      d.rho = _n(f['rho'], rhoWater20);
      d.tC = _n(f['t'], 20);
      d.pv = _nn(f['pv']);
    }
    final o = j['op'];
    if (o is Map) {
      d.speedRatio = _n(o['sr'], 1);
      d.diaRatio = _n(o['dr'], 1);
      d.etaDrop = _n(o['ed'], 0);
      d.etaTrim = _n(o['et'], 0);
      d.porLo = _n(o['pl'], 0.7);
      d.porHi = _n(o['ph'], 1.2);
      d.minF = _n(o['mf'], 0.2);
      d.motorEff = _n(o['me'], 0.92);
    }
    final n = j['npsh'];
    if (n is Map) {
      d.npshMode = _s(n['mode'], 'open');
      d.alt = _n(n['alt'], 0);
      d.pTank = _n(n['pt'], 0);
      d.zS = _n(n['z'], 2);
      d.hfS = _n(n['hf'], 0.5);
      d.vIn = _n(n['v'], 1);
      d.incV = n['iv'] == true;
      d.margin = _n(n['m'], 0.2);
      d.netSuction = n['net'] != false;
    }
    final c = j['combo'];
    if (c is Map) {
      d.combo = _s(c['type'], 'single');
      d.count = _n(c['n'], 2).round().clamp(2, 6);
      final ot = c['other'];
      d.other = ot is Map ? LibraryPump.fromJson(ot.cast<String, dynamic>()) : null;
    }
    final e = j['energy'];
    if (e is Map) {
      d.hours = _n(e['h'], 4000);
      d.tariff = _n(e['tar'], 3);
      d.currency = _s(e['cur'], '₺');
      d.vfdEff = _n(e['vfd'], 0.97);
      final pr = e['prof'];
      if (pr is List) {
        d.profile = [
          for (final x in pr)
            if (x is List && x.length >= 2 && _nn(x[0]) != null && _nn(x[1]) != null)
              (_nn(x[0])!, _nn(x[1])!)
        ];
      }
    }
    final my = j['my'];
    if (my is List) {
      d.my = [
        for (final x in my)
          if (x is Map) LibraryPump.fromJson(x.cast<String, dynamic>())
      ].whereType<LibraryPump>().toList();
    }
    final sh = j['show'];
    if (sh is List) d.show = sh.whereType<String>().toSet();
    final env = j['env'];
    if (env is Map) {
      d.envLo = _nn(env['lo']);
      d.envHi = _nn(env['hi']);
    } else {
      // v3 öncesi yük: yeni grafik katmanları varsayılan açık
      d.show.addAll(const ['env', 'iso', 'img']);
    }
    final u = j['units'];
    if (u is Map) {
      d.units = {
        for (final e in u.entries)
          if (e.value is String) '${e.key}': e.value as String
      };
    }
    return d;
  }

  /// JSON-güvenli yük.
  Map<String, dynamic> toJson() => {
        'v': pumpDocVersion,
        'sys': {
          'mode': sysMode,
          'hs': hs,
          'q': sysQ,
          'h': sysH,
          'n': sysN,
          if (projId != null) 'pid': projId,
          if (projName.isNotEmpty) 'pname': projName,
          'pts': [for (final p in sysPts) [p.$1, p.$2]],
          if (netProjId != null) 'npid': netProjId,
          if (netProjName.isNotEmpty) 'npname': netProjName,
          if (net != null) 'net': net!.toJson(),
        },
        'pump': {
          'kind': kind,
          'fq': fixQ,
          'fh': fixH,
          if (fixEta != null) 'fe': fixEta,
          'pts': [for (final p in pts) p.toJson()],
          'n': speed,
          'd': dia,
          'fit': fit.name,
          'name': name,
          if (libId != null) 'lib': libId,
          'fb': fixBasis,
          'fm': fixM,
          if (adjH != 0) 'ah': adjH,
          if (adjK != 0) 'ak': adjK,
          if (meas.isNotEmpty) 'meas': [for (final m in meas) m.toJson()],
        },
        'fluid': {'name': fluidName, 'rho': rho, 't': tC, if (pv != null) 'pv': pv},
        'op': {
          'sr': speedRatio,
          'dr': diaRatio,
          'ed': etaDrop,
          if (etaTrim != 0) 'et': etaTrim,
          'pl': porLo,
          'ph': porHi,
          'mf': minF,
          'me': motorEff,
        },
        'npsh': {
          'mode': npshMode,
          'alt': alt,
          'pt': pTank,
          'z': zS,
          'hf': hfS,
          'v': vIn,
          'iv': incV,
          'm': margin,
          if (!netSuction) 'net': false,
        },
        'combo': {'type': combo, 'n': count, if (other != null) 'other': other!.toJson()},
        'energy': {
          'h': hours,
          'tar': tariff,
          'cur': currency,
          'vfd': vfdEff,
          'prof': [for (final p in profile) [p.$1, p.$2]],
        },
        'my': [for (final p in my) p.toJson()],
        'show': show.toList()..sort(),
        'env': {if (envLo != null) 'lo': envLo, if (envHi != null) 'hi': envHi},
        'units': units,
        if (picture != null) 'img': picture!.toJson(),
      };

  /// Bir kütüphane pompasını belgeye yükler (eğri, devir, çap, ad).
  void loadPump(LibraryPump lp, {double speedRatio = 1, double diaRatio = 1}) {
    kind = 'curve';
    pts = [...lp.curve.points];
    speed = lp.curve.speedRpm;
    dia = lp.curve.diameterM;
    fit = lp.curve.method;
    name = lp.nameTr;
    libId = lp.id;
    adjH = adjK = 0;
    picture = null;
    meas = [for (final c in lp.family) MeasuredCurve(dia: c.diameterM, pts: [...c.points])];
    this.speedRatio = speedRatio;
    this.diaRatio = diaRatio;
    final d0 = lp.curve.diameterM;
    if (d0 > 0 && (lp.minDiameterM != null || lp.maxDiameterM != null)) {
      envLo = (lp.minDiameterM ?? d0) / d0;
      envHi = (lp.maxDiameterM ?? d0) / d0;
      if (!hasEnvelope) envLo = envHi = null;
    } else {
      envLo = envHi = null;
    }
  }

  /// Sayısallaştırılmış (görüntüden okunan) eğriyi yükler. Eğri artık
  /// kütüphane pompası değildir: devir/çap oranları 1'e döner, önceki pompanın
  /// çark zarfı silinir. Önceki eğri bir kütüphane pompasıysa onun adı,
  /// referans devri ve çapı da silinir (yeni eğriye ait değiller); elle girilmiş
  /// bir eğrinin devir/çap/adı ve öteki ölçülmüş çapları korunur. Eğri ayarı
  /// sıfırlanır.
  void loadDigitised(List<PumpPoint> points) {
    if (libId != null) {
      name = '';
      speed = 0;
      dia = 0;
      meas = [];
    }
    adjH = adjK = 0;
    kind = 'curve';
    pts = [...points];
    libId = null;
    speedRatio = 1;
    diaRatio = 1;
    envLo = envHi = null;
  }

  /// Geçerli ölçülmüş eğriler ([pts] hariç), referans devir ve uydurma yöntemiyle.
  List<PumpCurve> measuredCurves({required double refDensity}) => [
        for (final m in meas)
          if (m.valid) PumpCurve(m.pts, speedRpm: speed, diameterM: m.dia, method: fit, refDensity: refDensity)
      ];

  /// Geçerli eğriyi kütüphane kaydı olarak döndürür (null = eğri yok).
  LibraryPump? asLibraryPump({required String id, required String nameTr, required String nameEn}) {
    if (pts.length < 2) return null;
    try {
      return LibraryPump(
        id: id,
        nameTr: nameTr,
        nameEn: nameEn,
        curve: PumpCurve(adjustedPts, speedRpm: speed, diameterM: dia, method: fit),
        family: measuredCurves(refDensity: rhoWater20),
        series: 'Pompalarım',
        minDiameterM: hasEnvelope && dia > 0 ? envLo! * dia : null,
        maxDiameterM: hasEnvelope && dia > 0 ? envHi! * dia : null,
        user: true,
      );
    } on ArgumentError {
      return null;
    }
  }

  /// Arama için kütüphane: yerleşik + kullanıcı pompaları.
  List<LibraryPump> get library => [...my, ...builtinPumps];
}

/// Hesap sonucu sorunları (sayfa TR/EN metne çevirir).
enum PumpIssue {
  /// Eğri için en az 2 farklı debili nokta gerekir.
  noCurve,

  /// Sistem tanımı geçersiz (ör. tasarım debisi 0 veya nokta yok).
  noSystem,

  /// Seçili sürtünme projesi bulunamadı (anlık kopya kullanıldı/yok).
  projectMissing,

  /// Sistem tasarım basması statik yükten küçük.
  designBelowStatic,
}

/// Belgenin bütün hesap zinciri.
class PumpCalc {
  PumpCalc._();

  PumpDoc doc = PumpDoc();
  final List<PumpIssue> issues = [];
  SystemCurve? system;
  PumpCurve? curve;
  List<CurveIssue> curveIssues = const [];
  PumpState? state;
  CombinedCurve? combined;
  DutyPoint? duty;
  List<PumpShare> shares = const [];

  /// Tek pompa (birleşik durumda: grup içindeki bir pompanın kendi) eğrisiyle
  /// aynı sistemdeki çalışma noktası — karşılaştırma için.
  DutyPoint? singleDuty;
  NpshResult? npsh;

  /// Emme / basma ağzı statik basınçları (mutlak), çalışma noktası varsa.
  PortPressures? ports;

  /// Çark zarfı (tek pompa, eğri + zarf tanımlı).
  ImpellerEnvelope? envelope;

  /// Eş-verim çizgileri (verimli eğri; zarf ya da devir aralığı boyunca).
  List<IsoEtaLine> isoLines = const [];

  /// Ölçülmüş çap ailesi (referans eğri dahil); en az iki geçerli çap yoksa null.
  ImpellerFamily? family;

  /// Çalışılan çaptaki eğrinin nasıl bulunduğu (eğri modunda).
  DiameterMethod diaMethod = DiameterMethod.reference;

  /// Ara değerde kullanılan komşu çaplar; aralık dışında ikisi de en yakın çap [m].
  (double, double)? diaBracket;

  /// Ayarsız (ham noktalardan) eğri; ayar yoksa null.
  PumpCurve? rawCurve;

  /// Eş-verim çizgilerinin üyeleri hangi büyüklükte değişiyor:
  /// 'measured' (ölçülmüş çaplar) | 'diameter' | 'speed' | null.
  String? isoBasis;
  EnergyResult? energy;
  ControlComparison? control;
  double vapourPa = 0, surfacePa = 101325;

  /// Pompa yerindeki atmosfer basıncı [Pa, mutlak] (rakımdan);
  /// tank basıncı (gösterge) ve ağız basınçlarının gösterge değeri buna göre.
  double localAtmPa = 101325;

  /// Basma kaynağı (tek pompa veya birleşik).
  HeadSource? get source => combined ?? state;

  /// Grafikte kullanılacak en büyük debi [m³/s].
  double get qAxisMax {
    var q = 0.0;
    final s = source;
    if (s != null) q = math.max(q, s.qLimit);
    if (duty != null && duty!.ok) q = math.max(q, duty!.q * 1.15);
    if (doc.kind != 'curve') q = math.max(q, (duty?.q ?? doc.sysQ) * 1.6);
    if (q <= 0) q = math.max(doc.sysQ * 1.6, 1e-3);
    return q;
  }

  /// Seçenekler.
  DutyOptions get options => DutyOptions(
        rho: doc.rho,
        porLow: doc.porLo,
        porHigh: doc.porHi,
        minFlowFraction: doc.minF,
        motorEff: doc.motorEff > 0 ? doc.motorEff : null,
        fixedEta: doc.fixEta,
      );

  /// [ratio] = D/D₀ çapındaki pompa: aile varsa ondan, yoksa benzeşimle.
  PumpState stateAtRatio(double ratio, {double? speedRatio}) {
    final f = family;
    final sr = speedRatio ?? doc.speedRatio;
    return f != null
        ? f.stateAt(doc.dia * ratio, speedRatio: sr, etaDropPer50: doc.etaDrop, etaTrimPer10: doc.etaTrim)
        : PumpState.ratios(curve!,
            speedRatio: sr, diameterRatio: ratio, etaDropPer50: doc.etaDrop, etaTrimPer10: doc.etaTrim);
  }

  /// Belgeyi hesaplar. [projectPoints]: 'project' modunda canlı sistem eğrisi
  /// noktaları (null → belgedeki anlık kopya).
  static PumpCalc run(PumpDoc doc, {List<(double, double)>? projectPoints}) {
    final c = PumpCalc._()..doc = doc;
    // sistem
    try {
      switch (doc.sysMode) {
        case 'project':
          final pts = projectPoints ?? doc.sysPts;
          if (projectPoints == null) c.issues.add(PumpIssue.projectMissing);
          if (pts.length >= 2) {
            c.system = SystemCurve.fromPoints(pts);
          } else {
            c.issues.add(PumpIssue.noSystem);
          }
        case 'network':
          final n = doc.net;
          if (n == null) {
            c.issues.add(PumpIssue.noSystem);
          } else if (n.hasCurve) {
            c.system = SystemCurve.fromPoints([for (final p in n.pts) (p.$1, p.$2)]);
          } else {
            if (n.h < doc.hs) c.issues.add(PumpIssue.designBelowStatic);
            c.system = SystemCurve.fromDesignPoint(staticHead: doc.hs, q: n.q, h: n.h, exponent: doc.sysN);
          }
        case 'points':
          if (doc.sysPts.length >= 2) {
            c.system = SystemCurve.fromPoints(doc.sysPts);
          } else {
            c.issues.add(PumpIssue.noSystem);
          }
        default:
          if (doc.sysQ > 0) {
            if (doc.sysH < doc.hs) c.issues.add(PumpIssue.designBelowStatic);
            c.system = SystemCurve.fromDesignPoint(
                staticHead: doc.hs, q: doc.sysQ, h: doc.sysH, exponent: doc.sysN);
          } else {
            c.issues.add(PumpIssue.noSystem);
          }
      }
    } on ArgumentError {
      c.issues.add(PumpIssue.noSystem);
    }
    // pompa
    if (doc.kind == 'curve') {
      c.curveIssues = PumpCurve.validate(doc.pts);
      if (!c.curveIssues.contains(CurveIssue.tooFewPoints)) {
        try {
          c.curve = PumpCurve(doc.adjustedPts,
              speedRpm: doc.speed, diameterM: doc.dia, method: doc.fit, refDensity: doc.rho);
          if (doc.hasAdjust) {
            c.rawCurve = PumpCurve(doc.pts,
                speedRpm: doc.speed, diameterM: doc.dia, method: doc.fit, refDensity: doc.rho);
          }
          if (doc.dia > 0 && doc.diaRatio > 0 && doc.meas.isNotEmpty) {
            final f = ImpellerFamily([c.curve!, ...doc.measuredCurves(refDensity: doc.rho)]);
            if (f.usable) c.family = f;
          }
          c.state = c.stateAtRatio(doc.diaRatio);
          final f = c.family;
          if (f != null) {
            final d = doc.dia * doc.diaRatio;
            final b = f.bracket(d);
            c.diaMethod = (doc.diaRatio - 1).abs() <= 1e-9 ? DiameterMethod.reference : f.methodFor(d);
            c.diaBracket = (b.lo.diameterM, b.hi.diameterM);
          } else if ((doc.diaRatio - 1).abs() > 1e-9) {
            c.diaMethod = DiameterMethod.affinity;
          }
        } on ArgumentError {
          c.curve = null;
        }
      }
      if (c.state == null) c.issues.add(PumpIssue.noCurve);
    }
    final sys = c.system;
    final o = c.options;
    if (sys != null) {
      if (doc.kind == 'flow') {
        final q = doc.fixFlowQ;
        c.duty = solveFixedFlow(q.isFinite ? q : 0, sys, options: o);
      } else if (doc.kind == 'head') {
        c.duty = solveFixedHead(doc.fixH, sys, options: o);
      } else if (c.state != null) {
        final st = c.state!;
        if (doc.combo == 'single') {
          c.duty = solveDuty(st, sys, options: o);
        } else {
          final second = doc.other == null
              ? st
              : PumpState(doc.other!.curve, etaDropPer50: doc.etaDrop);
          final list = doc.other == null
              ? List<PumpState>.filled(doc.count, st)
              : [st, second];
          c.combined = doc.combo == 'series'
              ? CombinedCurve.series(list)
              : CombinedCurve.parallel(list);
          final cd = solveCombined(c.combined!, sys, options: o);
          c.duty = cd.duty;
          c.shares = cd.shares;
          c.singleDuty = solveDuty(st, sys, options: o);
        }
      }
    }
    // NPSH
    final d = c.duty;
    c.localAtmPa = atmosphericPressureAtAltitude(doc.alt);
    c.surfacePa = c.localAtmPa + (doc.npshMode == 'closed' ? doc.pTank : 0);
    c.vapourPa = doc.pv ?? waterVapourPressure(doc.tC);
    double? npshr = d?.npshr;
    if (c.shares.isNotEmpty) {
      final rs = c.shares.where((s) => !s.idle && s.npshr != null).map((s) => s.npshr!);
      npshr = rs.isEmpty ? null : rs.reduce(math.max);
    }
    // ağ modunda emme ağzı basıncı çözümden gelir (enerji yükü: hız yükü eklenmez)
    final fromNet = doc.suctionFromNet;
    if (fromNet) {
      final n = doc.net!;
      c.localAtmPa = n.atmPa;
      c.surfacePa = n.atmPa + n.suctionAt(d != null && d.ok ? d.q : n.q);
    }
    c.npsh = npshAvailable(
      surfacePressureAbsPa: c.surfacePa,
      staticHeadM: fromNet ? 0 : doc.zS,
      suctionLossM: fromNet ? 0 : doc.hfS,
      vapourPressurePa: c.vapourPa,
      rho: doc.rho,
      inletVelocity: doc.vIn,
      includeVelocityHead: !fromNet && doc.incV,
      npshr: npshr,
      marginFraction: doc.margin,
    );
    // ağız basınçları (emme tarafı girdileri + çalışma noktası basması)
    if (d != null && d.ok && fromNet) {
      c.ports = PortPressures(
        suctionAbsPa: c.surfacePa,
        dischargeAbsPa: c.surfacePa + doc.rho * g0 * (d.h - doc.net!.riseM),
        vapourPa: c.vapourPa,
        localAtmPa: c.localAtmPa,
      );
    } else if (d != null && d.ok) {
      c.ports = portPressures(
        surfaceAbsPa: c.surfacePa,
        suctionStaticM: doc.zS,
        suctionLossM: doc.hfS,
        headM: d.h,
        rho: doc.rho,
        inletVelocity: doc.vIn,
        vapourPa: c.vapourPa,
        localAtmPa: c.localAtmPa,
      );
    }
    // çark zarfı + eş-verim çizgileri (tek pompa)
    final cv = c.curve;
    if (cv != null && doc.kind == 'curve' && doc.combo == 'single') {
      final fam = c.family;
      if (doc.hasEnvelope) {
        c.envelope = fam == null
            ? impellerEnvelope(cv, loRatio: doc.envLo!, hiRatio: doc.envHi!, speedRatio: doc.speedRatio)
            : ImpellerEnvelope(
                loRatio: doc.envLo!,
                hiRatio: doc.envHi!,
                upper: _sample(c.stateAtRatio(doc.envHi!)),
                lower: _sample(c.stateAtRatio(doc.envLo!)));
      }
      List<PumpState>? members;
      if (fam != null) {
        // yalnız ölçülmüş aralıkta; ölçülmüş çapların kendisi de üyedir
        c.isoBasis = 'measured';
        final ds = {...ratioSteps(fam.dMin, fam.dMax, count: 7), for (final m in fam.members) m.diameterM}.toList()
          ..sort();
        members = [
          for (var i = 0; i < ds.length; i++)
            if (i == 0 || ds[i] - ds[i - 1] > 1e-6 * fam.dMax)
              fam.stateAt(ds[i], speedRatio: doc.speedRatio, etaDropPer50: doc.etaDrop)
        ];
      } else if (doc.hasEnvelope) {
        c.isoBasis = 'diameter';
        members = [for (final r in ratioSteps(doc.envLo!, doc.envHi!, count: 9)) c.stateAtRatio(r)];
      } else if ((doc.speedRatio - 1).abs() > 0.02) {
        c.isoBasis = 'speed';
        final lo = math.min(doc.speedRatio, 1.0), hi = math.max(doc.speedRatio, 1.0);
        members = [for (final r in ratioSteps(lo, hi, count: 7)) c.stateAtRatio(doc.diaRatio, speedRatio: r)];
      }
      if (members != null) {
        var etaMax = 0.0;
        for (final m in members) {
          final b = m.bepQ;
          final e = b == null ? null : m.etaAt(b);
          if (e != null && e > etaMax) etaMax = e;
        }
        c.isoLines = isoEfficiencyLines(members, isoEtaLevels(etaMax));
      }
      if (c.isoLines.isEmpty) c.isoBasis = null;
    }
    // enerji
    if (d != null && d.ok && d.shaftPowerW != null) {
      c.energy = annualEnergy(
          shaftPowerW: d.shaftPowerW!,
          q: d.q,
          hoursPerYear: doc.hours,
          tariffPerKWh: doc.tariff,
          motorEff: doc.motorEff);
      if (c.state != null && sys != null && doc.combo == 'single' && doc.profile.isNotEmpty) {
        c.control = compareThrottleVsVfd(
          pump: c.state!,
          system: sys,
          profile: [for (final p in doc.profile) LoadStep(d.q * p.$1, p.$2)],
          rho: doc.rho,
          motorEff: doc.motorEff,
          vfdEff: doc.vfdEff,
          tariffPerKWh: doc.tariff,
        );
      }
    }
    return c;
  }

  static List<(double, double)> _sample(PumpState s, {int n = 60}) =>
      [for (var i = 0; i <= n; i++) (s.qEnd * i / n, s.headAt(s.qEnd * i / n))];
}

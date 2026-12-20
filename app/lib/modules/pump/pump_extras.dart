/// Pompa modülü v3 eklemeleri — saf Dart (Flutter yok), SI birimleri:
/// kütlesel debi, emme/basma ağzı basınçları, çark zarfı (min/maks çap),
/// eş-verim çizgileri ve tek pompa dosya biçimi (JSON).
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'pump_core.dart';

// ---------------------------------------------------------------------------
// Kütlesel debi
// ---------------------------------------------------------------------------

/// Kütlesel debiden hacimsel debi (süreklilik, F01-1): Q = ṁ/ρ.
/// [massKgS] kg/s, [rho] kg/m³ → m³/s. ρ ≤ 0 veya sonsuzsa NaN.
double volumeFlowFromMass(double massKgS, double rho) =>
    rho > 0 && rho.isFinite ? massKgS / rho : double.nan;

/// Hacimsel debiden kütlesel debi (F01-1): ṁ = ρ·Q. [q] m³/s → kg/s.
double massFlowFromVolume(double q, double rho) => q * rho;

// ---------------------------------------------------------------------------
// Emme / basma ağzı basınçları
// ---------------------------------------------------------------------------

/// Pompa ağızlarındaki statik basınçlar (mutlak Pa).
class PortPressures {
  const PortPressures({
    required this.suctionAbsPa,
    required this.dischargeAbsPa,
    required this.vapourPa,
    this.localAtmPa = 101325,
  });

  /// Pompa yerindeki atmosfer basıncı [Pa, mutlak] (rakımdan). Gösterge
  /// değerleri buna göre alınır: manometre yerel atmosfere göre okur.
  final double localAtmPa;

  /// Emme ağzı statik basıncı [Pa, mutlak].
  final double suctionAbsPa;

  /// Basma ağzı statik basıncı [Pa, mutlak].
  final double dischargeAbsPa;

  /// Akışkanın buhar basıncı [Pa, mutlak] (karşılaştırma için).
  final double vapourPa;

  /// Basınç artışı p_d − p_s [Pa] (= ρ·g·H, ağız hızları eşit kabulüyle).
  double get risePa => dischargeAbsPa - suctionAbsPa;

  /// Emme basıncı buhar basıncının altında mı (fiziksel olarak sıvı kalamaz).
  bool get suctionBelowVapour => suctionAbsPa < vapourPa;

  /// Emme ağzı gösterge basıncı [Pa] (yerel atmosfere göre).
  double get suctionGaugePa => suctionAbsPa - localAtmPa;

  /// Basma ağzı gösterge basıncı [Pa] (yerel atmosfere göre).
  double get dischargeGaugePa => dischargeAbsPa - localAtmPa;

  /// [absPa]'yı seçili referansta verir [Pa]: [gauge] → `absPa − localAtmPa`,
  /// değilse mutlak.
  double shownPa(double absPa, {required bool gauge}) => gauge ? absPa - localAtmPa : absPa;

  /// Gösterim katmanı gösterge değerini ayardaki atmosferle ([settingsAtmPa])
  /// `p − settingsAtmPa` diye hesaplıyorsa, ona verilecek SI değer: sonuç
  /// yerel atmosfere göre gösterge (`absPa − localAtmPa`) çıkar. Mutlak
  /// referansta değişmez.
  double forSettingsRef(double absPa, {required bool gauge, required double settingsAtmPa}) =>
      gauge ? absPa - localAtmPa + settingsAtmPa : absPa;
}

/// Emme tarafı enerji dengesinden (F06-7 ile aynı terimler) ağız basınçları:
///
/// p_s = p_yüzey + ρ·g·(z_s − h_f,s) − ρ·v_s²/2
/// p_d = p_s + ρ·g·H
///
/// [surfaceAbsPa] emme deposu yüzeyindeki mutlak basınç [Pa]; [suctionStaticM]
/// sıvı yüzeyinin pompa ekseni üstündeki yüksekliği [m] (altındaysa negatif);
/// [suctionLossM] emme hattı kaybı [m]; [headM] pompanın (grubun) çalışma
/// noktasındaki basma yüksekliği [m]; [inletVelocity] emme ağzı hızı [m/s]
/// (statik basınçtan dinamik basınç düşülür); [rho] kg/m³. Basma ve emme ağzı
/// hızları eşit kabul edilir (hız yükü farkı ihmal). Sonuç mutlak Pa.
/// [localAtmPa] pompa yerindeki atmosfer [Pa, mutlak]; gösterge değerleri
/// buna göre alınır (yüzey basıncıyla aynı rakımdan hesaplanmalı).
/// Girdiler sonlu değilse ya da ρ ≤ 0 ise null.
PortPressures? portPressures({
  required double surfaceAbsPa,
  required double suctionStaticM,
  required double suctionLossM,
  required double headM,
  required double rho,
  double inletVelocity = 0,
  double vapourPa = 0,
  double localAtmPa = 101325,
}) {
  final all = [surfaceAbsPa, suctionStaticM, suctionLossM, headM, rho, inletVelocity, vapourPa, localAtmPa];
  if (all.any((v) => !v.isFinite) || rho <= 0) return null;
  final ps = surfaceAbsPa + rho * g0 * (suctionStaticM - suctionLossM) - rho * inletVelocity * inletVelocity / 2;
  final pd = ps + rho * g0 * headM;
  return PortPressures(suctionAbsPa: ps, dischargeAbsPa: pd, vapourPa: vapourPa, localAtmPa: localAtmPa);
}

// ---------------------------------------------------------------------------
// Çark zarfı (min / maks çap)
// ---------------------------------------------------------------------------

/// İzinli en küçük ve en büyük çark çapındaki H–Q eğrileri (benzeşim, F06-4).
class ImpellerEnvelope {
  const ImpellerEnvelope({
    required this.loRatio,
    required this.hiRatio,
    required this.upper,
    required this.lower,
  });

  /// D_min/D₀ ve D_maks/D₀.
  final double loRatio, hiRatio;

  /// En büyük çap eğrisi (Q artan) [(m³/s, m)].
  final List<(double, double)> upper;

  /// En küçük çap eğrisi (Q artan) [(m³/s, m)].
  final List<(double, double)> lower;

  /// Kapalı çokgen: büyük çap eğrisi ileri, küçük çap eğrisi geri.
  List<(double, double)> get polygon => [...upper, ...lower.reversed];

  /// (q, h) noktası zarfın içinde mi: H_min(q) ≤ h ≤ H_maks(q), q ≤ Q_son(maks).
  bool contains(double q, double h, PumpCurve curve, {double speedRatio = 1}) {
    final hi = PumpState.ratios(curve, speedRatio: speedRatio, diameterRatio: hiRatio);
    final lo = PumpState.ratios(curve, speedRatio: speedRatio, diameterRatio: loRatio);
    if (q < 0 || q > hi.qEnd * (1 + 1e-9)) return false;
    final hMax = hi.headAt(q);
    final hMin = q <= lo.qEnd ? lo.headAt(q) : 0.0;
    return h <= hMax + 1e-9 && h >= hMin - 1e-9;
  }
}

/// Çark zarfı (F06-4 benzeşim: H = r²·H₀(Q/r), r = (n/n₀)(D/D₀)).
/// [loRatio] < [hiRatio] (ikisi de > 0) değilse null. [speedRatio] çalışma devri
/// oranı; her eğri kendi veri aralığı sonuna kadar [n] parçada örneklenir.
ImpellerEnvelope? impellerEnvelope(PumpCurve curve,
    {required double loRatio, required double hiRatio, double speedRatio = 1, int n = 60}) {
  if (!(loRatio > 0) || !(hiRatio > loRatio) || !(speedRatio > 0) || !loRatio.isFinite || !hiRatio.isFinite) {
    return null;
  }
  List<(double, double)> sample(double dr) {
    final s = PumpState.ratios(curve, speedRatio: speedRatio, diameterRatio: dr);
    final to = s.qEnd;
    return [for (var i = 0; i <= n; i++) (to * i / n, s.headAt(to * i / n))];
  }

  return ImpellerEnvelope(loRatio: loRatio, hiRatio: hiRatio, upper: sample(hiRatio), lower: sample(loRatio));
}

/// [lo]..[hi] arasında [count] eşit aralıklı oran (uçlar dahil, count ≥ 2).
List<double> ratioSteps(double lo, double hi, {int count = 7}) {
  final c = math.max(2, count);
  return [for (var i = 0; i < c; i++) lo + (hi - lo) * i / (c - 1)];
}

// ---------------------------------------------------------------------------
// Eş-verim çizgileri
// ---------------------------------------------------------------------------

/// Bir eş-verim çizgisi (ya da kolu): aynı verimdeki (Q, H) noktaları.
class IsoEtaLine {
  const IsoEtaLine(this.eta, this.points, {required this.right});

  /// Verim düzeyi [0–1].
  final double eta;

  /// Noktalar [(m³/s, m)], üye sırasıyla (küçük çaptan/devirden büyüğe).
  final List<(double, double)> points;

  /// true: BEP'in sağındaki kol, false: solundaki kol.
  final bool right;
}

/// Eş-verim düzeyleri: [etaMax]'ın altındaki en yakın [step] katından başlayıp
/// aşağı doğru en çok [count] düzey (0,05'in altı alınmaz). [etaMax] 0–1.
List<double> isoEtaLevels(double etaMax, {int count = 5, double step = 0.05}) {
  if (!(etaMax > 0) || !(step > 0)) return const [];
  final out = <double>[];
  var k = ((etaMax - 1e-6) / step).floor();
  while (out.length < count && k >= 1) {
    final e = k * step;
    if (e >= 0.05 - 1e-12) out.add(double.parse(e.toStringAsFixed(4)));
    k--;
  }
  return out;
}

/// Farklı çap/devirdeki pompa eğrilerinden ([members], küçükten büyüğe sıralı)
/// eş-verim çizgileri (F06-4: benzeşim noktalarında verim sabit kabulü; üyeler
/// gerçek ölçüm eğrileri de olabilir). Her [levels] düzeyi için her üyede
/// η(Q) = düzey kökleri bulunur: BEP'in solundaki ilk kök sol kola, sağındaki son
/// kök sağ kola eklenir. Bir üyede kök yoksa kol orada bölünür; en az iki
/// noktalı parçalar döner. Verimi olmayan üyeler atlanır.
List<IsoEtaLine> isoEfficiencyLines(List<PumpState> members, List<double> levels, {int samples = 240}) {
  final usable = [
    for (final m in members)
      if (m.qEnd > 0 && m.etaAt(m.qEnd * 0.5) != null) m
  ];
  if (usable.length < 2) return const [];
  final beps = [
    for (final m in usable) argMax((q) => m.etaAt(q) ?? 0, 0, m.qEnd),
  ];
  final out = <IsoEtaLine>[];
  for (final e in levels) {
    final left = <(double, double)?>[], right = <(double, double)?>[];
    for (var i = 0; i < usable.length; i++) {
      final m = usable[i];
      final bq = beps[i];
      final roots = findRoots((q) => (m.etaAt(q) ?? 0) - e, m.qEnd * 1e-4, m.qEnd, samples: samples);
      final l = roots.where((r) => r <= bq).toList();
      final r = roots.where((x) => x > bq).toList();
      left.add(l.isEmpty ? null : (l.first, m.headAt(l.first)));
      right.add(r.isEmpty ? null : (r.last, m.headAt(r.last)));
    }
    for (final (pts, isRight) in [(left, false), (right, true)]) {
      var run = <(double, double)>[];
      for (final p in [...pts, null]) {
        if (p != null) {
          run.add(p);
        } else {
          if (run.length >= 2) out.add(IsoEtaLine(e, run, right: isRight));
          run = <(double, double)>[];
        }
      }
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Tek pompa dosyası (JSON)
// ---------------------------------------------------------------------------

/// Dosya biçimi kimliği ve sürümü.
const String pumpFileFormat = 'walc-pump';
const int pumpFileVersion = 1;

/// Pompa dosyası okuma hatası türleri (arayüz iki dile çevirir).
enum PumpFileError {
  /// Metin JSON değil.
  notJson,

  /// JSON bir pompa kaydı değil.
  notPump,

  /// Daha yeni bir sürümle yazılmış.
  newerVersion,

  /// Eğri geçersiz (iki farklı debili nokta yok ya da negatif değer).
  badCurve,
}

/// Pompa dosyası okunamadı.
class PumpFileException implements Exception {
  const PumpFileException(this.error);
  final PumpFileError error;
  @override
  String toString() => 'PumpFileException(${error.name})';
}

/// Tek pompayı dosya metnine yazar (girintili JSON, SI birimleri).
String encodePumpFile(LibraryPump p) => const JsonEncoder.withIndent('  ').convert({
      'format': pumpFileFormat,
      'v': pumpFileVersion,
      'units': 'SI (m3/s, m, W, rpm, m)',
      'pump': p.toJson(),
    });

/// Pompa dosyası metnini okur. Kabul edilen biçimler: bu modülün dosyası
/// (`format: walc-pump`), çıplak kütüphane kaydı (`{id, tr, en, c: {...}}`) ve
/// kullanıcı veritabanı dışa aktarımındaki tek kayıt. Dönen pompa kullanıcı
/// kaydıdır (`user: true`). Hatalarda [PumpFileException].
LibraryPump decodePumpFile(String text) {
  Object? j;
  try {
    j = jsonDecode(text.startsWith('﻿') ? text.substring(1) : text);
  } on FormatException {
    throw const PumpFileException(PumpFileError.notJson);
  }
  if (j is! Map) throw const PumpFileException(PumpFileError.notPump);
  var m = j.cast<String, dynamic>();
  if (m['format'] != null) {
    if (m['format'] != pumpFileFormat) throw const PumpFileException(PumpFileError.notPump);
    final v = m['v'];
    if (v is num && v > pumpFileVersion) throw const PumpFileException(PumpFileError.newerVersion);
    final p = m['pump'];
    if (p is! Map) throw const PumpFileException(PumpFileError.notPump);
    m = p.cast<String, dynamic>();
  }
  final c = m['c'];
  if (c is! Map) throw const PumpFileException(PumpFileError.notPump);
  final pts = [
    for (final x in (c['pts'] is List ? c['pts'] as List : const []))
      if (x is Map) PumpPoint.fromJson(x.cast<String, dynamic>())
  ];
  final issues = PumpCurve.validate(pts);
  if (issues.contains(CurveIssue.tooFewPoints) || issues.contains(CurveIssue.negativeValue)) {
    throw const PumpFileException(PumpFileError.badCurve);
  }
  final lp = LibraryPump.fromJson(m);
  if (lp == null) throw const PumpFileException(PumpFileError.badCurve);
  return withUser(lp);
}

/// [p]'nin kullanıcı kaydı kopyası; [id]/[nameTr]/[nameEn] verilirse değiştirilir.
LibraryPump withUser(LibraryPump p, {String? id, String? nameTr, String? nameEn}) => LibraryPump(
      id: id ?? p.id,
      nameTr: nameTr ?? p.nameTr,
      nameEn: nameEn ?? p.nameEn,
      curve: p.curve,
      series: p.series,
      source: p.source,
      hz: p.hz,
      minSpeedRpm: p.minSpeedRpm,
      maxSpeedRpm: p.maxSpeedRpm,
      minDiameterM: p.minDiameterM,
      maxDiameterM: p.maxDiameterM,
      user: true,
      family: p.family,
    );

/// İki pompa kaydı aynı içerikte mi (ad + eğri + sınırlar; kimlik hariç).
bool samePump(LibraryPump a, LibraryPump b) {
  Map<String, dynamic> k(LibraryPump p) => p.toJson()
    ..remove('id')
    ..remove('u');
  return jsonEncode(k(a)) == jsonEncode(k(b));
}

// ---------------------------------------------------------------------------
// Projede saklanan katalog görseli
// ---------------------------------------------------------------------------

/// Projede saklanan görselin üst sınırı [bayt]. Eşitleme sunucusu 1 MB'ı aşan
/// projeyi almaz ve web'de yerel depo küçüktür; base64 ile ≈ 200 KB olur.
const int maxPumpPictureBytes = 150 * 1024;

/// Projede saklanan (küçültülmüş) katalog görseli ve grafikteki yeri.
class PumpPicture {
  const PumpPicture(this.b64, this.width, this.height, {this.edges});

  factory PumpPicture.fromBytes(Uint8List bytes, int width, int height,
          {(double, double, double, double)? edges}) =>
      PumpPicture(base64Encode(bytes), width, height, edges: edges);

  /// PNG/JPEG baytları (base64).
  final String b64;

  /// Piksel boyutu.
  final int width, height;

  /// Görsel kenarlarının SI karşılığı (sol debi, sağ debi, üst basma, alt basma);
  /// logaritmik eksende grafiğe bindirilemez → null.
  final (double, double, double, double)? edges;

  /// Çözülmüş baytlar (bozuksa null).
  Uint8List? get bytes {
    try {
      return base64Decode(b64);
    } on FormatException {
      return null;
    }
  }

  /// Yaklaşık dosya boyu [bayt].
  int get byteLength => b64.length * 3 ~/ 4;

  Map<String, dynamic> toJson() => {
        'b': b64,
        'w': width,
        'h': height,
        if (edges != null) 'e': [edges!.$1, edges!.$2, edges!.$3, edges!.$4],
      };

  /// Yükten okur; bozuksa ya da [maxPumpPictureBytes] sınırını aşıyorsa null.
  static PumpPicture? fromJson(Object? j) {
    if (j is! Map) return null;
    final b = j['b'], w = j['w'], h = j['h'], e = j['e'];
    if (b is! String || b.isEmpty || b.length > (maxPumpPictureBytes + 2) ~/ 3 * 4) return null;
    if (w is! num || h is! num || !(w > 0) || !(h > 0)) return null;
    (double, double, double, double)? edges;
    if (e is List && e.length == 4 && e.every((v) => v is num && v.isFinite)) {
      final v = [for (final x in e) (x as num).toDouble()];
      if (v[0] != v[1] && v[2] != v[3]) edges = (v[0], v[1], v[2], v[3]);
    }
    return PumpPicture(b, w.round(), h.round(), edges: edges);
  }
}

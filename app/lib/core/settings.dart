/// Uygulama ayarları (saf Dart). [Store] kalıcı olarak saklar (`shared_preferences`, anahtar `settings`);
/// henüz senkronlanmaz. Değiştirdikten sonra `Store.saveSettings()` (veya `Store.updateSettings`) çağrılır.
library;

import 'units.dart';

/// PDF rapor seçenekleri.
class ReportOptions {
  /// Firma adı (başlıkta).
  String company;

  /// Hazırlayan.
  String author;

  /// İsteğe bağlı logo: PNG/JPEG baytlarının base64 metni ('' = yok).
  String logoB64;

  /// Kapatılmış rapor bölümü kimlikleri (varsayılan: hepsi açık).
  List<String> hidden;

  /// Kağıt: `A4` | `Letter` (TB-076, MB-037).
  String paper;

  /// Rapor yazı ölçeği (0.8 … 1.3; TB-076, MB-037).
  double fontScale;

  ReportOptions(
      {this.company = '',
      this.author = '',
      this.logoB64 = '',
      List<String>? hidden,
      this.paper = 'A4',
      this.fontScale = 1.0})
      : hidden = hidden ?? [];

  bool shows(String sectionId) => !hidden.contains(sectionId);

  Map<String, dynamic> toJson() => {
        'company': company,
        'author': author,
        'logo': logoB64,
        'hidden': hidden,
        'paper': paper,
        'fontScale': fontScale,
      };

  factory ReportOptions.fromJson(Map<String, dynamic> j) => ReportOptions(
        company: j['company'] as String? ?? '',
        author: j['author'] as String? ?? '',
        logoB64: j['logo'] as String? ?? '',
        hidden: [for (final s in (j['hidden'] as List? ?? const [])) '$s'],
        paper: j['paper'] == 'Letter' ? 'Letter' : 'A4',
        fontScale: ((j['fontScale'] as num?)?.toDouble() ?? 1.0).clamp(0.8, 1.3),
      );
}

/// Sürtünme kaybı modülünün ayarlardan değiştirilebilen sınırları: hat rolüne göre su için
/// önerilen hız bantları (m/s) ve kayıp danışmanı eşikleri. Varsayılanlar
/// `friction_limits.dart` (`waterBands`) ve `advisor.dart` (`AdvisorLimits`) sabitleriyle aynıdır.
class FrictionPrefs {
  /// Emme hattı bandı, m/s (varsayılan 0,6 … 1,5).
  double suctionMin, suctionMax;

  /// Basma hattı bandı, m/s (varsayılan 1,0 … 3,0).
  double dischargeMin, dischargeMax;

  /// Cazibeli (yerçekimli) hat bandı, m/s (varsayılan 0,5 … 2,0).
  double gravityMin, gravityMax;

  /// Boru birim kaybı eşikleri, m / 100 m: uyarı / güçlü (varsayılan 4 / 10).
  double unitWarn, unitStrong;

  /// Tek bir bağlantı elemanının toplam kayıptaki payı, 0..1 (varsayılan 0,15).
  double fittingShare;

  /// Yerel kayıpların toplam kayıptaki payı, 0..1 (varsayılan 0,5).
  double minorShare;

  /// Statik yük varken sürtünme kaybının Hm içindeki payı, 0..1 (varsayılan 0,3).
  double hmShare;

  static const dSuction = (0.6, 1.5), dDischarge = (1.0, 3.0), dGravity = (0.5, 2.0);
  static const dUnitWarn = 4.0, dUnitStrong = 10.0;
  static const dFittingShare = 0.15, dMinorShare = 0.5, dHmShare = 0.3;

  FrictionPrefs({
    this.suctionMin = 0.6,
    this.suctionMax = 1.5,
    this.dischargeMin = 1.0,
    this.dischargeMax = 3.0,
    this.gravityMin = 0.5,
    this.gravityMax = 2.0,
    this.unitWarn = dUnitWarn,
    this.unitStrong = dUnitStrong,
    this.fittingShare = dFittingShare,
    this.minorShare = dMinorShare,
    this.hmShare = dHmShare,
  });

  /// Rol kimliğine göre bant (`suction` | `discharge` | `gravity`; bilinmeyen → basma).
  (double, double) band(String role) => switch (role) {
        'suction' => (suctionMin, suctionMax),
        'gravity' => (gravityMin, gravityMax),
        _ => (dischargeMin, dischargeMax),
      };

  /// Rol kimliğine göre bandı yazar (min < max değilse yok sayılır).
  void setBand(String role, double min, double max) {
    if (!(min >= 0 && max > min && max.isFinite)) return;
    switch (role) {
      case 'suction':
        suctionMin = min;
        suctionMax = max;
      case 'gravity':
        gravityMin = min;
        gravityMax = max;
      default:
        dischargeMin = min;
        dischargeMax = max;
    }
  }

  /// Hepsi varsayılan mı.
  bool get isDefault => toJson().toString() == FrictionPrefs().toJson().toString();

  Map<String, dynamic> toJson() => {
        'sMin': suctionMin,
        'sMax': suctionMax,
        'dMin': dischargeMin,
        'dMax': dischargeMax,
        'gMin': gravityMin,
        'gMax': gravityMax,
        'unitWarn': unitWarn,
        'unitStrong': unitStrong,
        'fitShare': fittingShare,
        'minorShare': minorShare,
        'hmShare': hmShare,
      };

  /// Bozuk/eksik değerler varsayılana döner (bant: 0 ≤ min < max; pay: 0 < x ≤ 1).
  factory FrictionPrefs.fromJson(Map<String, dynamic> j) {
    double? n(String k) {
      final v = (j[k] as num?)?.toDouble();
      return v != null && v.isFinite ? v : null;
    }

    (double, double) pair(String a, String b, (double, double) d) {
      final lo = n(a), hi = n(b);
      if (lo == null || hi == null || lo < 0 || hi <= lo) return d;
      return (lo, hi);
    }

    double share(String k, double d) {
      final v = n(k);
      return v != null && v > 0 && v <= 1 ? v : d;
    }

    final s = pair('sMin', 'sMax', dSuction);
    final d = pair('dMin', 'dMax', dDischarge);
    final g = pair('gMin', 'gMax', dGravity);
    var uw = n('unitWarn') ?? dUnitWarn, us = n('unitStrong') ?? dUnitStrong;
    if (!(uw > 0 && us >= uw)) {
      uw = dUnitWarn;
      us = dUnitStrong;
    }
    return FrictionPrefs(
      suctionMin: s.$1,
      suctionMax: s.$2,
      dischargeMin: d.$1,
      dischargeMax: d.$2,
      gravityMin: g.$1,
      gravityMax: g.$2,
      unitWarn: uw,
      unitStrong: us,
      fittingShare: share('fitShare', dFittingShare),
      minorShare: share('minorShare', dMinorShare),
      hmShare: share('hmShare', dHmShare),
    );
  }
}

class AppSettings {
  /// `metric` | `imperial` — toplu birim sistemi.
  String system;

  /// Büyüklük başına birim tercihi (quantity id → unit id). Sistem varsayılanını ezer.
  Map<String, String> units;

  /// Tüm büyüklükler için ondalık basamak (null = büyüklüğün kendi varsayılanı).
  int? globalDecimals;

  /// Büyüklük başına ondalık basamak (quantity id → basamak). [globalDecimals]'ı ezer.
  Map<String, int> decimals;

  /// true: basınçlar gösterge (efektif, bar g) olarak girilir/gösterilir; false: mutlak.
  bool gaugePressure;

  /// Yerel atmosfer basıncı, Pa (gösterge ↔ mutlak dönüşümünde).
  double atmPa;

  /// Hız uyarı sınırları, m/s.
  double vMin, vMax;

  /// Sonuç yazı ölçeği (1 = normal; 0.8 … 1.6).
  double resultScale;

  /// Gaz standart koşulu kimliği (ör. `15C_101325`, `0C_101325`, `60F_14.696psi`). Gaz modülü yorumlar.
  String stdCondition;

  ReportOptions report;

  /// Sürtünme kaybı modülü hız bantları ve danışman eşikleri.
  FrictionPrefs friction;

  /// Varsayılan yerel atmosfer basıncı, Pa (deniz seviyesi standart atmosfer).
  static const defaultAtmPa = 101325.0;

  AppSettings({
    this.system = 'metric',
    Map<String, String>? units,
    this.globalDecimals,
    Map<String, int>? decimals,
    this.gaugePressure = true,
    this.atmPa = 101325,
    this.vMin = 0.5,
    this.vMax = 3.0,
    this.resultScale = 1.0,
    this.stdCondition = '15C_101325',
    ReportOptions? report,
    FrictionPrefs? friction,
  })  : units = units ?? {},
        decimals = decimals ?? {},
        report = report ?? ReportOptions(),
        friction = friction ?? FrictionPrefs();

  bool get imperial => system == 'imperial';

  /// Büyüklük için geçerli birim kimliği: kullanıcı tercihi, yoksa sistem varsayılanı.
  /// Bilinmeyen büyüklükte ''.
  String unitFor(String quantity) {
    final q = quantities[quantity];
    if (q == null) return '';
    final o = units[quantity];
    if (o != null && q.find(o) != null) return q.find(o)!.id;
    return q.defaultFor(system);
  }

  /// Büyüklük için ondalık basamak.
  int digitsFor(String quantity) =>
      decimals[quantity] ?? globalDecimals ?? quantities[quantity]?.digits ?? 2;

  /// Toplu sistem değişimi: birim tercihlerini temizler (AG-123, TB-069).
  void setSystem(String s) {
    system = s == 'imperial' ? 'imperial' : 'metric';
    units.clear();
  }

  Map<String, dynamic> toJson() => {
        'system': system,
        'units': units,
        'globalDecimals': globalDecimals,
        'decimals': decimals,
        'gauge': gaugePressure,
        'atmPa': atmPa,
        'vMin': vMin,
        'vMax': vMax,
        'resultScale': resultScale,
        'stdCondition': stdCondition,
        'report': report.toJson(),
        'friction': friction.toJson(),
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    double n(String k, double d) => (j[k] as num?)?.toDouble() ?? d;
    return AppSettings(
      system: j['system'] == 'imperial' ? 'imperial' : 'metric',
      units: {
        for (final e in (j['units'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'
      },
      globalDecimals: (j['globalDecimals'] as num?)?.toInt(),
      decimals: {
        for (final e in (j['decimals'] as Map? ?? const {}).entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt()
      },
      gaugePressure: j['gauge'] as bool? ?? true,
      atmPa: n('atmPa', 101325),
      vMin: n('vMin', 0.5),
      vMax: n('vMax', 3.0),
      resultScale: n('resultScale', 1.0).clamp(0.6, 2.0),
      stdCondition: j['stdCondition'] as String? ?? '15C_101325',
      report: ReportOptions.fromJson(Map<String, dynamic>.from(j['report'] as Map? ?? const {})),
      friction: FrictionPrefs.fromJson(Map<String, dynamic>.from(j['friction'] as Map? ?? const {})),
    );
  }

  AppSettings copy() => AppSettings.fromJson(toJson());

  /// Tüm ayarları varsayılana döndürür (yerinde; `Store.updateSettings` içinde çağrılır).
  /// [keepReportIdentity] true ise rapor firma adı, hazırlayan ve logo korunur.
  void resetToDefaults({bool keepReportIdentity = true}) {
    final d = AppSettings();
    if (keepReportIdentity) {
      d.report
        ..company = report.company
        ..author = report.author
        ..logoB64 = report.logoB64;
    }
    system = d.system;
    units = d.units;
    globalDecimals = d.globalDecimals;
    decimals = d.decimals;
    gaugePressure = d.gaugePressure;
    atmPa = d.atmPa;
    vMin = d.vMin;
    vMax = d.vMax;
    resultScale = d.resultScale;
    stdCondition = d.stdCondition;
    report = d.report;
    friction = d.friction;
  }
}

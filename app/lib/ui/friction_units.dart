/// Sürtünme kaybı modülünün birim katmanı: model birimleri ↔ Ayarlar'daki birimler.
///
/// Proje değerleri değişmeden model biriminde kalır (uzunluk / yük / kot m, çap ve
/// pürüzlülük mm, hız m/s, basınç gösterge bar, sıcaklık °C, yoğunluk kg/m³, kinematik
/// viskozite cSt, güç kW, debi `Project.flowUnit`). Yalnız gösterim ve giriş çevrilir.
///
/// Kullanıcı bir büyüklüğün birimini seçmediyse (ve sistem metrikse) modülün alışılmış
/// birimi aynen kullanılır; debi de projenin kendi biriminde kalır.
library;

import 'dart:math' as math;

import '../core/model.dart';
import '../core/pressure_ref.dart';
import '../core/profile.dart';
import '../core/settings.dart';
import '../core/units.dart';
import 'common.dart';

/// Model birimi (kimlik) — büyüklük başına.
const _base = <String, String>{
  'length': 'm',
  'head': 'm',
  'elevation': 'm',
  'diameter': 'mm',
  'roughness': 'mm',
  'velocity': 'm/s',
  'pressure': 'bar',
  'power': 'kW',
  'temperature': 'degC',
  'density': 'kg/m3',
  'kinvisc': 'cSt',
};

class FrictionUnits {
  /// null → modülün varsayılan metrik birimleri.
  final AppSettings? settings;

  /// Projenin kendi debi birimi (`Project.flowUnit`).
  final String projectFlowUnit;

  const FrictionUnits(this.settings, {this.projectFlowUnit = 'm³/h'});

  FrictionUnits.of(this.settings, Project p) : projectFlowUnit = p.flowUnit;

  bool _chosen(String q) {
    final s = settings;
    return s != null && (s.imperial || s.units.containsKey(q));
  }

  UnitDef _u(String q) =>
      quantities[q]!.unit(_chosen(q) ? settings!.unitFor(q) : _base[q]!);

  bool _same(String q) => _u(q).id == _base[q];

  /// Model değeri → gösterilen değer. `pressure` burada **fark** (referanssız) çevrilir.
  double v(String q, double base) =>
      _same(q) ? base : _u(q).fromSi(quantities[q]!.unit(_base[q]!).toSi(base));

  /// Gösterilen değer → model değeri.
  double back(String q, double shown) =>
      _same(q) ? shown : quantities[q]!.unit(_base[q]!).fromSi(_u(q).toSi(shown));

  /// Birim simgesi.
  String sym(String q) => _u(q).symbol;

  /// Basınç yüksekliği birimi: metrede TR `mSS` yazılır.
  String headSym(T t) => _same('head') ? t('mSS', 'm') : sym('head');

  /// Birim kayıp birimi (sayı boyutsuzdur: m/100 m = ft/100 ft).
  String get unitLoss =>
      sym('head') == 'ft' && sym('length') == 'ft' ? 'ft/100 ft' : 'm/100 m';

  /// Model biriminde [d] ondalığa karşılık gelen ondalık.
  int digits(String q, int d) {
    if (_same(q)) return d;
    final f = quantities[q]!.unit(_base[q]!).factor / _u(q).factor;
    return (d - (math.log(f) / math.ln10).floor()).clamp(0, 6);
  }

  /// Sabit ondalıklı sayı (birimsiz).
  String n(T t, String q, double base, [int d = 2]) => t.n(v(q, base), digits(q, d));

  /// Gereksiz sıfırsız sayı (birimsiz).
  String trim(T t, String q, double base, [int d = 3]) =>
      t.trim(v(q, base), _same(q) ? d : math.max(digits(q, d), 1));

  /// Sayı + birim.
  String nu(T t, String q, double base, [int d = 2]) => '${n(t, q, base, d)} ${sym(q)}';
  String trimU(T t, String q, double base, [int d = 3]) => '${trim(t, q, base, d)} ${sym(q)}';

  /// Düzenleme kutusu metni (gidiş-dönüşte 1e-6'dan iyi).
  String edit(String q, double base) => plain(v(q, base), _same(q));

  /// Sayıyı düzenleme metnine çevirir; [exact] false ise 6 anlamlı ondalığa yuvarlar.
  static String plain(double x, [bool exact = false]) {
    final y = exact ? x : double.parse(x.toStringAsFixed(6));
    return y == y.roundToDouble() && y.abs() < 1e15 ? y.toInt().toString() : y.toString();
  }

  // ---- basınç (gösterge bar ↔ ayardaki birim + gösterge/mutlak referansı)

  /// Modelin gösterge bar değeri → ayardaki birim ve referans.
  double pressure(double gaugeBar) =>
      v('pressure', settings == null ? gaugeBar : gaugeBarToDisplayBar(gaugeBar, settings!));

  /// [pressure]'ın tersi.
  double pressureBack(double shown) {
    final bar = back('pressure', shown);
    return settings == null ? bar : displayBarToGaugeBar(bar, settings!);
  }

  /// Referans ekli basınç birimi: `bar(g)`, `kPa(a)`, `psig` …
  String get pressureSym =>
      settings == null ? sym('pressure') : pressureUnitLabel(sym('pressure'), settings!);

  // ---- debi

  /// Debi Ayarlar'daki birimde mi gösteriliyor? (false: projenin biriminde)
  bool get flowFromSettings => _chosen('flow');

  UnitDef get _flow => quantities['flow']!.unit(settings!.unitFor('flow'));

  String get flowSym => flowFromSettings ? _flow.symbol : projectFlowUnit;

  /// Projenin biriminde saklanan debi → gösterilen debi.
  double flow(double stored) =>
      flowFromSettings ? flowSi(flowToM3s(stored, projectFlowUnit)) : stored;

  /// Gösterilen debi → projenin biriminde saklanacak değer.
  double flowBack(double shown) => flowFromSettings
      ? _flow.toSi(shown) / flowToM3s(1, projectFlowUnit)
      : shown;

  /// m³/s → gösterilen debi.
  double flowSi(double q) =>
      flowFromSettings ? _flow.fromSi(q) : q / flowToM3s(1, projectFlowUnit);

  /// Debi sayısı + birim.
  String flowText(T t, double stored) => '${t.trim(flow(stored))} $flowSym';

  /// m³/s debiyi gösterim biriminde yazar.
  String trimFlow(T t, double q) => '${t.trim(flowSi(q))} $flowSym';
}

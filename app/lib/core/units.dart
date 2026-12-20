/// Birim sistemi (saf Dart, Flutter içermez).
///
/// Her büyüklüğün bir SI temel birimi vardır; dönüşüm doğrusal:
/// `si = v * factor + offset` (sıcaklık ofsetlidir). Ters orantılı birimler
/// (ör. yakıt tüketiminde km/L) için `inverse: true`: `si = factor / v`.
///
/// Sabitler SI / NIST SP 811 tanımlarıdır.
library;

/// Standart yerçekimi ivmesi, m/s² (tanım).
const double g0 = 9.80665;

/// Standart atmosfer basıncı, Pa (tanım).
const double atmPa = 101325.0;

// ---- temel sabitler (tanım) ----
const double _in = 0.0254; // m
const double _ft = 0.3048; // m
const double _yd = 0.9144; // m
const double _mi = 1609.344; // m
const double _lb = 0.45359237; // kg
const double _lbf = _lb * g0; // N = 4.4482216152605
const double _galUs = 3.785411784e-3; // m³
const double _galUk = 4.54609e-3; // m³
const double _bbl = 42 * _galUs; // m³ (petrol varili)
const double _psi = _lbf / (_in * _in); // Pa = 6894.757293168
const double _mmHg = 133.322387415; // Pa (konvansiyonel)
const double _inHg = 3386.389; // Pa (0 °C)
const double _mmH2O = g0; // Pa (konvansiyonel, 1000 kg/m³)
const double _inH2O = 249.08891; // Pa (4 °C)
const double _btu = 1055.05585262; // J (IT)
const double _calTh = 4.184; // J
const double _hp = 550 * _ft * _lbf; // W = 745.69987158
const double _ps = 75 * g0; // W = 735.49875 (metrik beygir)
const double _day = 86400.0; // s

/// Tek bir birim. `si = v * factor + offset` (veya [inverse] ise `si = factor / v`).
class UnitDef {
  /// Kalıcı ASCII kimlik (ör. `m3/h`, `degC`, `Pa.s`). Kayıtlarda bu tutulur.
  final String id;

  /// Ekranda görünen sembol (ör. `m³/h`, `°C`, `Pa·s`).
  final String symbol;
  final double factor;
  final double offset;

  /// true: ters orantılı birim (`si = factor / v`), ör. km/L.
  final bool inverse;

  /// İsteğe bağlı uzun ad (birim seçicide yardımcı satır).
  final String? tr, en;

  const UnitDef(this.id, this.symbol, this.factor,
      {this.offset = 0, this.inverse = false, this.tr, this.en});

  /// Bu birimdeki [v] değerini SI'ye çevirir.
  double toSi(double v) => inverse ? factor / v : v * factor + offset;

  /// SI değerini bu birime çevirir.
  double fromSi(double si) => inverse ? factor / si : (si - offset) / factor;

  String name(bool isTr) => (isTr ? tr : en) ?? symbol;
}

/// Fiziksel büyüklük ve birimleri.
class Quantity {
  /// Kimlik (ör. `flow`, `pressure`).
  final String id;
  final String tr, en;

  /// SI temel birim kimliği (factor 1, offset 0 olan birim).
  final String si;
  final List<UnitDef> units;

  /// Metrik ve İngiliz (imperial) sistemde varsayılan birim kimlikleri.
  final String metric, imperial;

  /// Varsayılan ondalık basamak (ayarlarla değiştirilebilir).
  final int digits;

  const Quantity(this.id, this.tr, this.en,
      {required this.si,
      required this.units,
      required this.metric,
      required this.imperial,
      this.digits = 2});

  String name(bool isTr) => isTr ? tr : en;

  /// Kimlik **veya** sembolle birim bulur (ör. `m3/h` ya da `m³/h`); yoksa null.
  UnitDef? find(String idOrSymbol) {
    for (final u in units) {
      if (u.id == idOrSymbol) return u;
    }
    for (final u in units) {
      if (u.symbol == idOrSymbol) return u;
    }
    return null;
  }

  /// Birim; bilinmiyorsa [ArgumentError].
  UnitDef unit(String idOrSymbol) =>
      find(idOrSymbol) ??
      (throw ArgumentError('Unknown unit "$idOrSymbol" for quantity "$id"'));

  /// Sistem için varsayılan birim kimliği.
  String defaultFor(String system) => system == 'imperial' ? imperial : metric;
}

/// Birim çevirici aracındaki 24 kategori (sıralı).
const List<String> converterCategories = [
  'acceleration', 'angle', 'area', 'circular', 'density', 'energy', 'flow',
  'massflow', 'force', 'frequency', 'fuel', 'length', 'lighting', 'liquid',
  'mass', 'power', 'pressure', 'torque', 'temperature', 'time', 'velocity',
  'dynvisc', 'kinvisc', 'volume',
];

// ---- birim listeleri (birden çok büyüklükte ortak) ----

const _lengthUnits = <UnitDef>[
  UnitDef('m', 'm', 1, tr: 'metre', en: 'metre'),
  UnitDef('mm', 'mm', 1e-3, tr: 'milimetre', en: 'millimetre'),
  UnitDef('cm', 'cm', 1e-2, tr: 'santimetre', en: 'centimetre'),
  UnitDef('dm', 'dm', 0.1, tr: 'desimetre', en: 'decimetre'),
  UnitDef('km', 'km', 1e3, tr: 'kilometre', en: 'kilometre'),
  UnitDef('um', 'µm', 1e-6, tr: 'mikrometre', en: 'micrometre'),
  UnitDef('nm', 'nm', 1e-9, tr: 'nanometre', en: 'nanometre'),
  UnitDef('in', 'in', _in, tr: 'inç', en: 'inch'),
  UnitDef('ft', 'ft', _ft, tr: 'fit', en: 'foot'),
  UnitDef('yd', 'yd', _yd, tr: 'yarda', en: 'yard'),
  UnitDef('mi', 'mi', _mi, tr: 'mil (kara)', en: 'mile (statute)'),
  UnitDef('nmi', 'nmi', 1852, tr: 'deniz mili', en: 'nautical mile'),
  UnitDef('mil', 'mil', 1e-3 * _in, tr: 'mil (0,001 in)', en: 'mil (0.001 in)'),
];

const _pressureUnits = <UnitDef>[
  UnitDef('Pa', 'Pa', 1, tr: 'paskal', en: 'pascal'),
  UnitDef('kPa', 'kPa', 1e3, tr: 'kilopaskal', en: 'kilopascal'),
  UnitDef('MPa', 'MPa', 1e6, tr: 'megapaskal', en: 'megapascal'),
  UnitDef('GPa', 'GPa', 1e9, tr: 'gigapaskal', en: 'gigapascal'),
  UnitDef('hPa', 'hPa', 100, tr: 'hektopaskal', en: 'hectopascal'),
  UnitDef('bar', 'bar', 1e5),
  UnitDef('mbar', 'mbar', 100, tr: 'milibar', en: 'millibar'),
  UnitDef('ubar', 'µbar', 0.1, tr: 'mikrobar', en: 'microbar'),
  UnitDef('N/m2', 'N/m²', 1),
  UnitDef('kN/m2', 'kN/m²', 1e3),
  UnitDef('kgf/cm2', 'kgf/cm²', g0 * 1e4, tr: 'kgf/cm² (teknik atmosfer)', en: 'kgf/cm² (technical atm)'),
  UnitDef('atm', 'atm', atmPa, tr: 'standart atmosfer', en: 'standard atmosphere'),
  UnitDef('mmHg', 'mmHg', _mmHg, tr: 'mmHg (≈ Torr)', en: 'mmHg (≈ Torr)'),
  UnitDef('cmHg', 'cmHg', 10 * _mmHg),
  UnitDef('inHg', 'inHg', _inHg),
  UnitDef('mmH2O', 'mmH₂O', _mmH2O, tr: 'mm su sütunu', en: 'mm water column'),
  UnitDef('cmH2O', 'cmH₂O', 10 * _mmH2O, tr: 'cm su sütunu', en: 'cm water column'),
  UnitDef('mH2O', 'mH₂O', 1000 * _mmH2O, tr: 'metre su sütunu (mSS)', en: 'metre water column'),
  UnitDef('inH2O', 'inH₂O', _inH2O, tr: 'inç su sütunu (4 °C)', en: 'inch water (4 °C)'),
  UnitDef('ftH2O', 'ftH₂O', _ft * 1000 * g0, tr: 'fit su sütunu', en: 'foot water column'),
  UnitDef('psi', 'psi', _psi, tr: 'lbf/in² (psi)', en: 'lbf/in² (psi)'),
  UnitDef('ksi', 'ksi', 1000 * _psi),
  UnitDef('lbf/ft2', 'lbf/ft²', _lbf / (_ft * _ft)),
  UnitDef('tonf/in2', 'tonf/in²', 2000 * _psi, tr: 'kısa ton-kuvvet/in²', en: 'short ton-force/in²'),
  UnitDef('ba', 'dyn/cm²', 0.1, tr: 'barye (dyn/cm²)', en: 'barye (dyn/cm²)'),
];

const _volumeFlowUnits = <UnitDef>[
  UnitDef('m3/s', 'm³/s', 1),
  UnitDef('m3/min', 'm³/min', 1 / 60),
  UnitDef('m3/h', 'm³/h', 1 / 3600),
  UnitDef('m3/d', 'm³/d', 1 / _day, tr: 'm³/gün', en: 'm³/day'),
  UnitDef('L/s', 'L/s', 1e-3),
  UnitDef('L/min', 'L/min', 1e-3 / 60),
  UnitDef('L/h', 'L/h', 1e-3 / 3600),
  UnitDef('mL/s', 'mL/s', 1e-6),
  UnitDef('gpm', 'US gpm', _galUs / 60, tr: 'ABD galon/dk', en: 'US gallon/min'),
  UnitDef('ukgpm', 'UK gpm', _galUk / 60, tr: 'İng. galon/dk', en: 'UK gallon/min'),
  UnitDef('galUS/h', 'US gal/h', _galUs / 3600),
  UnitDef('galUK/h', 'UK gal/h', _galUk / 3600),
  UnitDef('ft3/s', 'ft³/s', _ft * _ft * _ft, tr: 'ft³/s (cfs)', en: 'ft³/s (cfs)'),
  UnitDef('ft3/min', 'ft³/min', _ft * _ft * _ft / 60, tr: 'ft³/dk (cfm)', en: 'ft³/min (cfm)'),
  UnitDef('ft3/h', 'ft³/h', _ft * _ft * _ft / 3600),
  UnitDef('MGD', 'MGD', 1e6 * _galUs / _day, tr: 'milyon ABD galon/gün', en: 'million US gal/day'),
  UnitDef('MLD', 'ML/d', 1e3 / _day, tr: 'milyon litre/gün', en: 'megalitre/day'),
  UnitDef('bbl/d', 'bbl/d', _bbl / _day, tr: 'varil/gün', en: 'barrel/day'),
];

const _massUnits = <UnitDef>[
  UnitDef('kg', 'kg', 1, tr: 'kilogram', en: 'kilogram'),
  UnitDef('g', 'g', 1e-3, tr: 'gram', en: 'gram'),
  UnitDef('mg', 'mg', 1e-6, tr: 'miligram', en: 'milligram'),
  UnitDef('ug', 'µg', 1e-9, tr: 'mikrogram', en: 'microgram'),
  UnitDef('t', 't', 1e3, tr: 'ton (metrik)', en: 'tonne'),
  UnitDef('oz', 'oz', _lb / 16, tr: 'ons', en: 'ounce'),
  UnitDef('lb', 'lb', _lb, tr: 'libre', en: 'pound'),
  UnitDef('st', 'stone', 14 * _lb),
  UnitDef('ton_s', 'short ton', 2000 * _lb, tr: 'kısa ton (ABD)', en: 'short ton (US)'),
  UnitDef('ton_l', 'long ton', 2240 * _lb, tr: 'uzun ton (İng.)', en: 'long ton (UK)'),
  UnitDef('slug', 'slug', _lbf / _ft),
];

const _angleUnits = <UnitDef>[
  UnitDef('rad', 'rad', 1, tr: 'radyan', en: 'radian'),
  UnitDef('deg', '°', 3.141592653589793 / 180, tr: 'derece', en: 'degree'),
  UnitDef('mrad', 'mrad', 1e-3, tr: 'miliradyan', en: 'milliradian'),
  UnitDef('urad', 'µrad', 1e-6, tr: 'mikroradyan', en: 'microradian'),
  UnitDef('arcmin', '′', 3.141592653589793 / 10800, tr: 'açı dakikası', en: 'arcminute'),
  UnitDef('arcsec', '″', 3.141592653589793 / 648000, tr: 'açı saniyesi', en: 'arcsecond'),
  UnitDef('gon', 'gon', 3.141592653589793 / 200, tr: 'grad (gon)', en: 'gradian (gon)'),
  UnitDef('turn', 'rev', 2 * 3.141592653589793, tr: 'tam tur', en: 'turn'),
];

/// Tüm büyüklükler. Anahtar = [Quantity.id].
const Map<String, Quantity> quantities = {
  // ---------------- uzunluk ailesi ----------------
  'length': Quantity('length', 'Uzunluk', 'Length',
      si: 'm', units: _lengthUnits, metric: 'm', imperial: 'ft', digits: 2),
  'diameter': Quantity('diameter', 'Çap', 'Diameter',
      si: 'm',
      units: [
        UnitDef('mm', 'mm', 1e-3),
        UnitDef('cm', 'cm', 1e-2),
        UnitDef('m', 'm', 1),
        UnitDef('in', 'in', _in),
        UnitDef('ft', 'ft', _ft),
      ],
      metric: 'mm',
      imperial: 'in',
      digits: 1),
  'roughness': Quantity('roughness', 'Pürüzlülük', 'Roughness',
      si: 'm',
      units: [
        UnitDef('mm', 'mm', 1e-3),
        UnitDef('um', 'µm', 1e-6),
        UnitDef('m', 'm', 1),
        UnitDef('in', 'in', _in),
        UnitDef('mil', 'mil', 1e-3 * _in),
        UnitDef('ft', 'ft', _ft),
      ],
      metric: 'mm',
      imperial: 'in',
      digits: 4),
  'thickness': Quantity('thickness', 'Et kalınlığı', 'Wall thickness',
      si: 'm',
      units: [
        UnitDef('mm', 'mm', 1e-3),
        UnitDef('um', 'µm', 1e-6),
        UnitDef('cm', 'cm', 1e-2),
        UnitDef('m', 'm', 1),
        UnitDef('in', 'in', _in),
      ],
      metric: 'mm',
      imperial: 'in',
      digits: 2),
  'elevation': Quantity('elevation', 'Kot', 'Elevation',
      si: 'm',
      units: [
        UnitDef('m', 'm', 1),
        UnitDef('mm', 'mm', 1e-3),
        UnitDef('cm', 'cm', 1e-2),
        UnitDef('ft', 'ft', _ft),
        UnitDef('in', 'in', _in),
        UnitDef('yd', 'yd', _yd),
      ],
      metric: 'm',
      imperial: 'ft',
      digits: 2),
  'level': Quantity('level', 'Sıvı seviyesi', 'Liquid level',
      si: 'm',
      units: [
        UnitDef('m', 'm', 1),
        UnitDef('cm', 'cm', 1e-2),
        UnitDef('mm', 'mm', 1e-3),
        UnitDef('ft', 'ft', _ft),
        UnitDef('in', 'in', _in),
      ],
      metric: 'm',
      imperial: 'ft',
      digits: 2),
  'head': Quantity('head', 'Basma yüksekliği / kayıp (akışkan sütunu)', 'Head / loss (fluid column)',
      si: 'm',
      units: [
        UnitDef('m', 'm', 1, tr: 'metre akışkan sütunu', en: 'metre of fluid'),
        UnitDef('cm', 'cm', 1e-2),
        UnitDef('mm', 'mm', 1e-3),
        UnitDef('ft', 'ft', _ft, tr: 'fit akışkan sütunu', en: 'foot of fluid'),
        UnitDef('in', 'in', _in),
      ],
      metric: 'm',
      imperial: 'ft',
      digits: 2),
  'area': Quantity('area', 'Alan', 'Area',
      si: 'm2',
      units: [
        UnitDef('m2', 'm²', 1),
        UnitDef('mm2', 'mm²', 1e-6),
        UnitDef('cm2', 'cm²', 1e-4),
        UnitDef('ha', 'ha', 1e4, tr: 'hektar', en: 'hectare'),
        UnitDef('km2', 'km²', 1e6),
        UnitDef('in2', 'in²', _in * _in),
        UnitDef('ft2', 'ft²', _ft * _ft),
        UnitDef('yd2', 'yd²', _yd * _yd),
        UnitDef('acre', 'acre', 4046.8564224, tr: 'akre', en: 'acre'),
        UnitDef('mi2', 'mi²', _mi * _mi),
        UnitDef('sqmil', 'mil²', 1e-6 * _in * _in, tr: 'kare mil (0,001 in)²', en: 'square mil'),
        UnitDef('cmil', 'cmil', 3.141592653589793 / 4 * 1e-6 * _in * _in, tr: 'dairesel mil', en: 'circular mil'),
      ],
      metric: 'm2',
      imperial: 'ft2',
      digits: 3),
  'volume': Quantity('volume', 'Hacim / kapasite', 'Volume / capacity',
      si: 'm3',
      units: [
        UnitDef('m3', 'm³', 1),
        UnitDef('L', 'L', 1e-3, tr: 'litre', en: 'litre'),
        UnitDef('mL', 'mL', 1e-6),
        UnitDef('mm3', 'mm³', 1e-9),
        UnitDef('cm3', 'cm³', 1e-6),
        UnitDef('dm3', 'dm³', 1e-3),
        UnitDef('hL', 'hL', 0.1),
        UnitDef('in3', 'in³', _in * _in * _in),
        UnitDef('ft3', 'ft³', _ft * _ft * _ft),
        UnitDef('yd3', 'yd³', _yd * _yd * _yd),
        UnitDef('galUS', 'US gal', _galUs, tr: 'ABD galonu', en: 'US gallon'),
        UnitDef('galUK', 'UK gal', _galUk, tr: 'İngiliz galonu', en: 'UK gallon'),
        UnitDef('bbl', 'bbl', _bbl, tr: 'varil (petrol)', en: 'barrel (oil)'),
        UnitDef('acreft', 'acre·ft', 4046.8564224 * _ft),
      ],
      metric: 'm3',
      imperial: 'ft3',
      digits: 3),
  'liquid': Quantity('liquid', 'Sıvı ölçüsü', 'Liquid measure',
      si: 'm3',
      units: [
        UnitDef('L', 'L', 1e-3),
        UnitDef('mL', 'mL', 1e-6),
        UnitDef('m3', 'm³', 1),
        UnitDef('galUS', 'US gal', _galUs),
        UnitDef('qtUS', 'US qt', _galUs / 4),
        UnitDef('ptUS', 'US pt', _galUs / 8),
        UnitDef('cupUS', 'US cup', _galUs / 16),
        UnitDef('flozUS', 'US fl oz', _galUs / 128),
        UnitDef('tbspUS', 'US tbsp', _galUs / 256),
        UnitDef('tspUS', 'US tsp', _galUs / 768),
        UnitDef('galUK', 'UK gal', _galUk),
        UnitDef('qtUK', 'UK qt', _galUk / 4),
        UnitDef('ptUK', 'UK pt', _galUk / 8),
        UnitDef('flozUK', 'UK fl oz', _galUk / 160),
      ],
      metric: 'L',
      imperial: 'galUS',
      digits: 3),
  // ---------------- debi ----------------
  'flow': Quantity('flow', 'Debi (hacimsel)', 'Flow rate (volume)',
      si: 'm3/s', units: _volumeFlowUnits, metric: 'm3/h', imperial: 'gpm', digits: 3),
  'massflow': Quantity('massflow', 'Kütlesel debi', 'Mass flow rate',
      si: 'kg/s',
      units: [
        UnitDef('kg/s', 'kg/s', 1),
        UnitDef('kg/min', 'kg/min', 1 / 60),
        UnitDef('kg/h', 'kg/h', 1 / 3600),
        UnitDef('g/s', 'g/s', 1e-3),
        UnitDef('g/min', 'g/min', 1e-3 / 60),
        UnitDef('t/h', 't/h', 1e3 / 3600),
        UnitDef('lb/s', 'lb/s', _lb),
        UnitDef('lb/min', 'lb/min', _lb / 60),
        UnitDef('lb/h', 'lb/h', _lb / 3600),
        UnitDef('ton_s/h', 'short ton/h', 2000 * _lb / 3600),
      ],
      metric: 'kg/h',
      imperial: 'lb/h',
      digits: 3),
  'stdflow': Quantity('stdflow', 'Gaz debisi (standart hacim)', 'Gas flow (standard volume)',
      si: 'Sm3/s',
      units: [
        UnitDef('Sm3/s', 'Sm³/s', 1),
        UnitDef('Sm3/h', 'Sm³/h', 1 / 3600, tr: 'standart m³/h (SCMH)', en: 'standard m³/h (SCMH)'),
        UnitDef('Sm3/d', 'Sm³/d', 1 / _day),
        UnitDef('Nm3/h', 'Nm³/h', 1 / 3600, tr: 'normal m³/h', en: 'normal m³/h'),
        UnitDef('SLM', 'SLM', 1e-3 / 60, tr: 'standart L/dk', en: 'standard L/min'),
        UnitDef('SCCM', 'SCCM', 1e-6 / 60, tr: 'standart cm³/dk', en: 'standard cm³/min'),
        UnitDef('MMSCMH', 'MMSCMH', 1e6 / 3600),
        UnitDef('MMSCMD', 'MMSCMD', 1e6 / _day),
        UnitDef('SCFM', 'SCFM', _ft * _ft * _ft / 60),
        UnitDef('SCFH', 'SCFH', _ft * _ft * _ft / 3600),
        UnitDef('SCFD', 'SCFD', _ft * _ft * _ft / _day),
        UnitDef('MMSCFH', 'MMSCFH', 1e6 * _ft * _ft * _ft / 3600),
        UnitDef('MMSCFD', 'MMSCFD', 1e6 * _ft * _ft * _ft / _day),
      ],
      metric: 'Sm3/h',
      imperial: 'SCFM',
      digits: 2),
  'velocity': Quantity('velocity', 'Hız', 'Velocity',
      si: 'm/s',
      units: [
        UnitDef('m/s', 'm/s', 1),
        UnitDef('m/min', 'm/min', 1 / 60),
        UnitDef('cm/s', 'cm/s', 1e-2),
        UnitDef('km/h', 'km/h', 1 / 3.6),
        UnitDef('ft/s', 'ft/s', _ft),
        UnitDef('ft/min', 'ft/min', _ft / 60),
        UnitDef('mph', 'mi/h', _mi / 3600),
        UnitDef('kn', 'knot', 1852 / 3600, tr: 'knot (deniz mili/saat)', en: 'knot'),
      ],
      metric: 'm/s',
      imperial: 'ft/s',
      digits: 2),
  // ---------------- basınç ----------------
  'pressure': Quantity('pressure', 'Basınç', 'Pressure',
      si: 'Pa', units: _pressureUnits, metric: 'bar', imperial: 'psi', digits: 3),
  'dp': Quantity('dp', 'Basınç kaybı / farkı', 'Pressure drop / difference',
      si: 'Pa', units: _pressureUnits, metric: 'kPa', imperial: 'psi', digits: 3),
  // ---------------- akışkan özellikleri ----------------
  'density': Quantity('density', 'Yoğunluk', 'Density',
      si: 'kg/m3',
      units: [
        UnitDef('kg/m3', 'kg/m³', 1),
        UnitDef('g/cm3', 'g/cm³', 1000),
        UnitDef('kg/L', 'kg/L', 1000),
        UnitDef('g/L', 'g/L', 1),
        UnitDef('lb/ft3', 'lb/ft³', _lb / (_ft * _ft * _ft)),
        UnitDef('lb/in3', 'lb/in³', _lb / (_in * _in * _in)),
        UnitDef('lb/galUS', 'lb/US gal', _lb / _galUs),
        UnitDef('lb/galUK', 'lb/UK gal', _lb / _galUk),
        UnitDef('slug/ft3', 'slug/ft³', _lbf / _ft / (_ft * _ft * _ft)),
      ],
      metric: 'kg/m3',
      imperial: 'lb/ft3',
      digits: 2),
  'dynvisc': Quantity('dynvisc', 'Dinamik viskozite', 'Dynamic viscosity',
      si: 'Pa.s',
      units: [
        UnitDef('Pa.s', 'Pa·s', 1),
        UnitDef('mPa.s', 'mPa·s', 1e-3),
        UnitDef('uPa.s', 'µPa·s', 1e-6),
        UnitDef('P', 'P', 0.1, tr: 'poise', en: 'poise'),
        UnitDef('cP', 'cP', 1e-3, tr: 'santipoise', en: 'centipoise'),
        UnitDef('lb/ft.s', 'lb/(ft·s)', _lb / _ft),
        UnitDef('lb/ft.h', 'lb/(ft·h)', _lb / _ft / 3600),
        UnitDef('lbf.s/ft2', 'lbf·s/ft²', _lbf / (_ft * _ft)),
      ],
      metric: 'cP',
      imperial: 'cP',
      digits: 4),
  'kinvisc': Quantity('kinvisc', 'Kinematik viskozite', 'Kinematic viscosity',
      si: 'm2/s',
      units: [
        UnitDef('m2/s', 'm²/s', 1),
        UnitDef('cm2/s', 'cm²/s', 1e-4),
        UnitDef('mm2/s', 'mm²/s', 1e-6),
        UnitDef('St', 'St', 1e-4, tr: 'stokes', en: 'stokes'),
        UnitDef('cSt', 'cSt', 1e-6, tr: 'santistokes', en: 'centistokes'),
        UnitDef('ft2/s', 'ft²/s', _ft * _ft),
        UnitDef('in2/s', 'in²/s', _in * _in),
      ],
      metric: 'cSt',
      imperial: 'cSt',
      digits: 4),
  'temperature': Quantity('temperature', 'Sıcaklık', 'Temperature',
      si: 'K',
      units: [
        UnitDef('degC', '°C', 1, offset: 273.15, tr: 'santigrat', en: 'Celsius'),
        UnitDef('K', 'K', 1, tr: 'kelvin', en: 'kelvin'),
        UnitDef('degF', '°F', 5 / 9, offset: 273.15 - 32 * 5 / 9, tr: 'fahrenhayt', en: 'Fahrenheit'),
        UnitDef('degR', '°R', 5 / 9, tr: 'rankin', en: 'Rankine'),
      ],
      metric: 'degC',
      imperial: 'degF',
      digits: 1),
  'dtemp': Quantity('dtemp', 'Sıcaklık farkı', 'Temperature difference',
      si: 'K',
      units: [
        UnitDef('K', 'K', 1),
        UnitDef('degC', '°C', 1),
        UnitDef('degF', '°F', 5 / 9),
        UnitDef('degR', '°R', 5 / 9),
      ],
      metric: 'K',
      imperial: 'degF',
      digits: 1),
  // ---------------- mekanik ----------------
  'power': Quantity('power', 'Güç', 'Power',
      si: 'W',
      units: [
        UnitDef('W', 'W', 1, tr: 'vat', en: 'watt'),
        UnitDef('kW', 'kW', 1e3),
        UnitDef('MW', 'MW', 1e6),
        UnitDef('GW', 'GW', 1e9),
        UnitDef('hp', 'hp', _hp, tr: 'beygir gücü (mekanik, hp)', en: 'horsepower (mechanical)'),
        UnitDef('PS', 'PS', _ps, tr: 'metrik beygir (BG, PS)', en: 'metric horsepower (PS)'),
        UnitDef('Btu/h', 'Btu/h', _btu / 3600),
        UnitDef('kcal/h', 'kcal/h', 1000 * _calTh / 3600),
        UnitDef('ftlbf/s', 'ft·lbf/s', _ft * _lbf),
        UnitDef('erg/s', 'erg/s', 1e-7),
        UnitDef('TR', 'TR', 12000 * _btu / 3600, tr: 'soğutma tonu', en: 'ton of refrigeration'),
      ],
      metric: 'kW',
      imperial: 'hp',
      digits: 2),
  'energy': Quantity('energy', 'Enerji', 'Energy',
      si: 'J',
      units: [
        UnitDef('J', 'J', 1, tr: 'jul', en: 'joule'),
        UnitDef('kJ', 'kJ', 1e3),
        UnitDef('MJ', 'MJ', 1e6),
        UnitDef('GJ', 'GJ', 1e9),
        UnitDef('Wh', 'Wh', 3600),
        UnitDef('kWh', 'kWh', 3.6e6),
        UnitDef('MWh', 'MWh', 3.6e9),
        UnitDef('cal', 'cal', _calTh, tr: 'kalori (termokimyasal)', en: 'calorie (thermochemical)'),
        UnitDef('kcal', 'kcal', 1000 * _calTh),
        UnitDef('Btu', 'Btu', _btu, tr: 'Btu (IT)', en: 'Btu (IT)'),
        UnitDef('ftlbf', 'ft·lbf', _ft * _lbf),
        UnitDef('eV', 'eV', 1.602176634e-19, tr: 'elektronvolt', en: 'electronvolt'),
      ],
      metric: 'kWh',
      imperial: 'Btu',
      digits: 3),
  'force': Quantity('force', 'Kuvvet', 'Force',
      si: 'N',
      units: [
        UnitDef('N', 'N', 1, tr: 'newton', en: 'newton'),
        UnitDef('kN', 'kN', 1e3),
        UnitDef('MN', 'MN', 1e6),
        UnitDef('dyn', 'dyn', 1e-5),
        UnitDef('kgf', 'kgf', g0),
        UnitDef('gf', 'gf', g0 * 1e-3),
        UnitDef('lbf', 'lbf', _lbf),
        UnitDef('ozf', 'ozf', _lbf / 16),
        UnitDef('pdl', 'pdl', _lb * _ft, tr: 'poundal', en: 'poundal'),
        UnitDef('kip', 'kip', 1000 * _lbf),
      ],
      metric: 'N',
      imperial: 'lbf',
      digits: 2),
  'torque': Quantity('torque', 'Tork', 'Torque',
      si: 'N.m',
      units: [
        UnitDef('N.m', 'N·m', 1),
        UnitDef('N.cm', 'N·cm', 1e-2),
        UnitDef('kN.m', 'kN·m', 1e3),
        UnitDef('dyn.cm', 'dyn·cm', 1e-7),
        UnitDef('kgf.m', 'kgf·m', g0),
        UnitDef('lbf.ft', 'lbf·ft', _lbf * _ft),
        UnitDef('lbf.in', 'lbf·in', _lbf * _in),
        UnitDef('ozf.in', 'ozf·in', _lbf / 16 * _in),
      ],
      metric: 'N.m',
      imperial: 'lbf.ft',
      digits: 2),
  'mass': Quantity('mass', 'Kütle / ağırlık', 'Mass / weight',
      si: 'kg', units: _massUnits, metric: 'kg', imperial: 'lb', digits: 2),
  'masslen': Quantity('masslen', 'Birim boy ağırlığı', 'Mass per length',
      si: 'kg/m',
      units: [
        UnitDef('kg/m', 'kg/m', 1),
        UnitDef('lb/ft', 'lb/ft', _lb / _ft),
      ],
      metric: 'kg/m',
      imperial: 'lb/ft',
      digits: 2),
  'acceleration': Quantity('acceleration', 'İvme', 'Acceleration',
      si: 'm/s2',
      units: [
        UnitDef('m/s2', 'm/s²', 1),
        UnitDef('cm/s2', 'cm/s²', 1e-2),
        UnitDef('mm/s2', 'mm/s²', 1e-3),
        UnitDef('ft/s2', 'ft/s²', _ft),
        UnitDef('in/s2', 'in/s²', _in),
        UnitDef('Gal', 'Gal', 1e-2, tr: 'gal (cm/s²)', en: 'gal (cm/s²)'),
        UnitDef('g0', 'g₀', g0, tr: 'standart yerçekimi', en: 'standard gravity'),
      ],
      metric: 'm/s2',
      imperial: 'ft/s2',
      digits: 3),
  'time': Quantity('time', 'Zaman', 'Time',
      si: 's',
      units: [
        UnitDef('s', 's', 1, tr: 'saniye', en: 'second'),
        UnitDef('ns', 'ns', 1e-9),
        UnitDef('us', 'µs', 1e-6),
        UnitDef('ms', 'ms', 1e-3),
        UnitDef('min', 'min', 60, tr: 'dakika', en: 'minute'),
        UnitDef('h', 'h', 3600, tr: 'saat', en: 'hour'),
        UnitDef('d', 'd', _day, tr: 'gün', en: 'day'),
        UnitDef('wk', 'wk', 7 * _day, tr: 'hafta', en: 'week'),
      ],
      metric: 's',
      imperial: 's',
      digits: 2),
  'frequency': Quantity('frequency', 'Frekans / devir', 'Frequency / speed',
      si: 'Hz',
      units: [
        UnitDef('Hz', 'Hz', 1),
        UnitDef('kHz', 'kHz', 1e3),
        UnitDef('MHz', 'MHz', 1e6),
        UnitDef('GHz', 'GHz', 1e9),
        UnitDef('THz', 'THz', 1e12),
        UnitDef('rps', 'rev/s', 1, tr: 'devir/saniye', en: 'rev/s'),
        UnitDef('rpm', 'rpm', 1 / 60, tr: 'devir/dakika', en: 'rpm'),
      ],
      metric: 'Hz',
      imperial: 'Hz',
      digits: 2),
  'angle': Quantity('angle', 'Açı', 'Angle',
      si: 'rad', units: _angleUnits, metric: 'deg', imperial: 'deg', digits: 2),
  'circular': Quantity('circular', 'Dairesel ölçü', 'Circular measure',
      si: 'rad',
      units: [
        UnitDef('turn', 'rev', 2 * 3.141592653589793, tr: 'tam tur', en: 'turn'),
        UnitDef('rad', 'rad', 1),
        UnitDef('mrad', 'mrad', 1e-3),
        UnitDef('urad', 'µrad', 1e-6),
        UnitDef('deg', '°', 3.141592653589793 / 180),
        UnitDef('gon', 'gon', 3.141592653589793 / 200),
      ],
      metric: 'rad',
      imperial: 'rad',
      digits: 4),
  'slope': Quantity('slope', 'Eğim', 'Slope',
      si: 'm/m',
      units: [
        UnitDef('m/m', 'm/m', 1),
        UnitDef('pct', '%', 1e-2),
        UnitDef('permil', '‰', 1e-3),
        UnitDef('mm/m', 'mm/m', 1e-3),
        UnitDef('cm/m', 'cm/m', 1e-2),
        UnitDef('in/ft', 'in/ft', 1 / 12),
      ],
      metric: 'pct',
      imperial: 'pct',
      digits: 3),
  'fraction': Quantity('fraction', 'Oran / verim', 'Ratio / efficiency',
      si: '1',
      units: [
        UnitDef('pct', '%', 1e-2),
        UnitDef('1', '–', 1),
      ],
      metric: 'pct',
      imperial: 'pct',
      digits: 1),
  'fuel': Quantity('fuel', 'Yakıt tüketimi', 'Fuel consumption',
      si: 'm3/m',
      units: [
        UnitDef('L/100km', 'L/100 km', 1e-8),
        UnitDef('km/L', 'km/L', 1e-6, inverse: true),
        UnitDef('mpgUS', 'mpg (US)', _galUs / _mi, inverse: true),
        UnitDef('mpgUK', 'mpg (UK)', _galUk / _mi, inverse: true),
        UnitDef('galUS/100mi', 'US gal/100 mi', _galUs / (100 * _mi)),
        UnitDef('galUK/100mi', 'UK gal/100 mi', _galUk / (100 * _mi)),
        UnitDef('m3/m', 'm³/m', 1),
      ],
      metric: 'L/100km',
      imperial: 'mpgUS',
      digits: 2),
  'lighting': Quantity('lighting', 'Aydınlatma', 'Lighting (illuminance)',
      si: 'lx',
      units: [
        UnitDef('lx', 'lx', 1, tr: 'lüks', en: 'lux'),
        UnitDef('fc', 'fc', 1 / (_ft * _ft), tr: 'foot-candle', en: 'foot-candle'),
        UnitDef('ph', 'ph', 1e4, tr: 'fot', en: 'phot'),
      ],
      metric: 'lx',
      imperial: 'fc',
      digits: 2),
  // ---------------- hidrolik katsayılar ----------------
  'flowcoef': Quantity('flowcoef', 'Akış katsayısı (Kv / Cv)', 'Flow coefficient (Kv / Cv)',
      si: 'Kv',
      units: [
        UnitDef('Kv', 'Kv', 1, tr: 'Kv (m³/h, 1 bar)', en: 'Kv (m³/h at 1 bar)'),
        UnitDef('Cv', 'Cv', 0.86497767, tr: 'Cv (US gpm, 1 psi)', en: 'Cv (US gpm at 1 psi)'),
      ],
      metric: 'Kv',
      imperial: 'Cv',
      digits: 2),
  'kfactor': Quantity('kfactor', 'Sprinkler K faktörü', 'Sprinkler K-factor',
      si: 'm3/s/Pa^0.5',
      units: [
        UnitDef('Lmin/bar', 'L/min/bar½', 1e-3 / 60 / 316.22776601683796),
        UnitDef('gpm/psi', 'gpm/psi½', _galUs / 60 / 83.03467524575293),
        UnitDef('m3/s/Pa^0.5', 'm³/s/Pa½', 1),
      ],
      metric: 'Lmin/bar',
      imperial: 'gpm/psi',
      digits: 1),
};

/// Büyüklük; bilinmiyorsa [ArgumentError].
Quantity quantity(String id) =>
    quantities[id] ?? (throw ArgumentError('Unknown quantity "$id"'));

/// [quantity] büyüklüğünde [unitId] (kimlik veya sembol) birimindeki [v] değerini SI'ye çevirir.
double toSi(String quantity, String unitId, double v) =>
    quantities[quantity]!.unit(unitId).toSi(v);

/// SI değerini [unitId] birimine çevirir.
double fromSi(String quantity, String unitId, double si) =>
    quantities[quantity]!.unit(unitId).fromSi(si);

/// Aynı büyüklükte iki birim arası dönüşüm.
double convert(String quantity, String from, String to, double v) =>
    fromSi(quantity, to, toSi(quantity, from, v));

/// Birim sembolü (bilinmeyen kimlikte kimliğin kendisi).
String unitSymbol(String quantity, String unitId) =>
    quantities[quantity]?.find(unitId)?.symbol ?? unitId;

/// Gösterge (efektif) basıncı mutlak basınca çevirir: P_a = P_g + P_atm (F11). Pa.
double gaugeToAbs(double pa, {double atm = atmPa}) => pa + atm;

/// Mutlak basıncı gösterge basıncına çevirir: P_g = P_a − P_atm (F11). Pa.
double absToGauge(double pa, {double atm = atmPa}) => pa - atm;

/// Akışkan sütunu yüksekliğini basınca çevirir: p = ρ·g·h (F05-3). [h] m, [rho] kg/m³ → Pa.
double headToPa(double h, double rho, {double g = g0}) => rho * g * h;

/// Basıncı akışkan sütunu yüksekliğine çevirir: h = p / (ρ·g) (F05-3). Pa → m.
double paToHead(double pa, double rho, {double g = g0}) => pa / (rho * g);

/// °C → K.
double cToK(double c) => c + 273.15;

/// K → °C.
double kToC(double k) => k - 273.15;

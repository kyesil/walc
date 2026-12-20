/// Gas line page state: the `p.ext['gas']` payload (JSON-safe), its conversion to a [GasPipeInput],
/// and the bilingual texts of equations, Z methods, warnings and errors. Pure Dart (no Flutter).
///
/// Payload keys (all SI, pressures **absolute** Pa, temperature K):
/// `v` version, `eq` equation, `unk` unknown, `gas` gas id or 'custom', `cName`/`cM`/`cMu`/`cK` custom gas,
/// optional custom-gas data `cTc` K, `cPc` Pa abs, `cW` ω, `cMuT` K, `cS` K, `cMix` [{id, y}] (absent = not given),
/// `tK`, `p1`, `p2`, `basis` 'std'|'mass', `q` std m³/s, `m` kg/s, `d`, `L`, `e`, `z1`, `z2`,
/// `kx` extra K, `fit` [{id, qty, s: own copy of a user fitting}], `eff`, `df`, `zm`, `zFix`, `fFix` (null = Colebrook), `base`,
/// `elev` 'avg'|'s', `mat`/`nom` picked pipe, `units` {field: unit id}, `cmp` compare mode, `gauge` pressure display (null = app setting),
/// `uid` user gas id of a custom gas taken from "My gases" (absent for older per-project custom gases),
/// `rs` restriction {`on`, `kind` 'orifice'|'valve' (absent = orifice), `d` bore m, `cd`, `va` velocity of
/// approach, `kv` m³/h at 1 bar, `xt`, `pos` 'in'|'out'} (absent in older payloads = no restriction). An older
/// payload with an active orifice and no `va` keeps its result: approach velocity off.
library;

import '../../core/fitting_snapshot.dart';
import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../ui/common.dart' show T;
import 'gas_core.dart';
import 'gas_mix.dart' show MixPart;
import 'gas_user.dart';

/// Editable state of one gas line project.
class GasDoc {
  GasDoc();

  GasEquation equation = GasEquation.general;
  GasUnknown unknown = GasUnknown.outletPressure;

  /// Built-in gas id ([gasTable]) or 'custom'.
  String gasId = 'ng60';
  String customName = '';
  double customM = 0.6 * mAir;
  double customMu = 1.1e-5;
  double? customK = 1.3;

  /// Optional custom-gas data (see [UserGas]).
  double? customTc, customPc, customOmega, customMuT, customS;
  List<MixPart>? customMix;

  double tK = 288.15;
  double p1 = 4e5 + pStdAtm;
  double p2 = 3.5e5 + pStdAtm;

  /// 'std' (standard volume flow entered) or 'mass'.
  String basis = 'std';

  /// Standard volume flow, std m³/s at [baseId] (or 0 °C when the unit is Nm³/h).
  double q = 500 / 3600;

  /// Mass flow, kg/s.
  double m = 0.1;
  double d = 0.1023;
  double length = 1000;
  double rough = 0.045e-3;
  double z1 = 0, z2 = 0;

  /// Extra loss coefficient entered by hand (in addition to [fittings]).
  double kExtra = 0;
  List<({String id, int qty})> fittings = [];

  /// Project copies of user-library fittings (id -> definition), so that editing or deleting
  /// the library record does not change this project's result.
  Map<String, Map<String, dynamic>> fitSnaps = {};
  double efficiency = 1.0;
  double dragFactor = 0.96;
  ZMethod zMethod = ZMethod.cnga;
  double zFixed = 0.9;

  /// Fixed Darcy friction factor; null = Colebrook-White.
  double? fixedFriction;

  /// Standard condition id of [stdConditions]; null = app setting.
  String? baseId;
  ElevationMethod elevation = ElevationMethod.averageDensity;
  String? materialId, nominal;

  /// Field unit choices (field key → unit id).
  Map<String, String> units = {};
  bool compare = false;

  /// Gauge (true) / absolute (false) pressure display; null = app setting.
  bool? gauge;

  /// Id of the "My gases" entry the custom gas came from (null = per-project custom gas).
  String? userGasId;

  /// Restriction (orifice or control valve) on the line.
  bool rsOn = false;
  RestrictionKind rsKind = RestrictionKind.orifice;
  double rsD = 0.02;
  double rsCd = 0.61;

  /// Orifice: include the velocity of approach (β = bore / pipe bore).
  bool rsApproach = true;

  /// Valve: Kv (m³/h at 1 bar) and pressure-drop ratio factor x_T.
  double rsKv = 10;
  double rsXt = 0.7;
  RestrictionPosition rsPos = RestrictionPosition.outlet;

  bool get rsValve => rsKind == RestrictionKind.valve;

  GasRestriction? get restriction => !rsOn
      ? null
      : (rsValve
          ? GasRestriction.valve(kv: rsKv, xT: rsXt, position: rsPos)
          : GasRestriction(d: rsD, cd: rsCd, position: rsPos, approach: rsApproach));

  /// Switches the restriction on or off; without one its size cannot be the unknown.
  void setRestriction(bool on) {
    rsOn = on;
    if (!on && unknown == GasUnknown.restrictionSize) unknown = GasUnknown.outletPressure;
  }

  /// Sets the unknown; solving for the restriction's size switches the restriction on (as a valve when
  /// there was none).
  void solveFor(GasUnknown u) {
    unknown = u;
    if (u == GasUnknown.restrictionSize && !rsOn) {
      rsOn = true;
      rsKind = RestrictionKind.valve;
    }
  }

  /// Uses a "My gases" entry (copies its values into the project).
  void useUserGas(UserGas g) {
    gasId = 'custom';
    userGasId = g.id.isEmpty ? null : g.id;
    customName = g.name;
    customM = g.molarMass;
    customMu = g.viscosity;
    customK = g.k;
    customTc = g.tcK;
    customPc = g.pcPa;
    customOmega = g.omega;
    customMuT = g.muRefK;
    customS = g.sutherlandK;
    customMix = g.mix;
  }

  /// The project's custom gas as a [UserGas] (id = [userGasId] or '').
  UserGas get customAsUserGas => UserGas(
      id: userGasId ?? '',
      name: customName,
      molarMass: customM,
      viscosity: customMu,
      k: customK,
      tcK: customTc,
      pcPa: customPc,
      omega: customOmega,
      muRefK: customMuT,
      sutherlandK: customS,
      mix: customMix);

  /// Z is taken as 1 only because the custom gas has no critical point.
  bool get zIdealForMissingData => isCustom && zMethod == ZMethod.ideal && !customAsUserGas.hasCritical;

  /// Z method suggested for the current gas.
  ZMethod get suggestedZMethod {
    final r = record;
    if (r != null) return r.naturalGas ? ZMethod.cnga : defaultZMethod(r);
    final g = customAsUserGas;
    if (g.hasCritical) return defaultZMethod(g.toRecord());
    return g.sg >= 0.55 && g.sg <= 0.9 ? ZMethod.cnga : ZMethod.ideal;
  }

  /// Refreshes the project's copy from the stored user gas [g] (same id). Returns true when it changed.
  bool syncUserGas(UserGas? g) {
    if (!isCustom || userGasId == null || g == null || g.id != userGasId) return false;
    if (customAsUserGas.sameAs(g)) return false;
    useUserGas(g);
    return true;
  }

  bool get isCustom => gasId == 'custom';
  GasRecord? get record => isCustom ? null : gasById(gasId);

  /// The std-flow field's unit is Nm³/h → its values are at 0 °C regardless of [baseId].
  bool get normalFlowUnit => units['q'] == 'Nm3/h';

  static E _enum<E extends Enum>(List<E> values, Object? name, E fallback) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  static double _d(Object? v, double fallback) =>
      v is num && v.isFinite ? v.toDouble() : fallback;

  factory GasDoc.fromJson(Object? raw) {
    final g = GasDoc();
    if (raw is! Map) return g;
    final j = raw;
    g.equation = _enum(GasEquation.values, j['eq'], g.equation);
    g.unknown = _enum(GasUnknown.values, j['unk'], g.unknown);
    final id = j['gas'];
    if (id is String && (id == 'custom' || gasById(id) != null)) g.gasId = id;
    g.customName = j['cName'] is String ? j['cName'] as String : '';
    g.customM = _d(j['cM'], g.customM);
    g.customMu = _d(j['cMu'], g.customMu);
    g.customK = j['cK'] is num ? (j['cK'] as num).toDouble() : (j.containsKey('cK') ? null : 1.3);
    if (g.isCustom) {
      // unusable optional data is dropped by the same rules as for a stored "My gases" item
      final u = UserGas.fromJson({
        'molarMass': 0.02,
        'viscosity': 1e-5,
        'tc': j['cTc'],
        'pc': j['cPc'],
        'omega': j['cW'],
        'muT': j['cMuT'],
        'suth': j['cS'],
        'mix': j['cMix'],
      });
      g.customTc = u?.tcK;
      g.customPc = u?.pcPa;
      g.customOmega = u?.omega;
      g.customMuT = u?.muRefK;
      g.customS = u?.sutherlandK;
      g.customMix = u?.mix;
    }
    g.tK = _d(j['tK'], g.tK);
    g.p1 = _d(j['p1'], g.p1);
    g.p2 = _d(j['p2'], g.p2);
    g.basis = j['basis'] == 'mass' ? 'mass' : 'std';
    g.q = _d(j['q'], g.q);
    g.m = _d(j['m'], g.m);
    g.d = _d(j['d'], g.d);
    g.length = _d(j['L'], g.length);
    g.rough = _d(j['e'], g.rough);
    g.z1 = _d(j['z1'], 0);
    g.z2 = _d(j['z2'], 0);
    g.kExtra = _d(j['kx'], 0);
    g.fittings = [
      for (final f in (j['fit'] is List ? j['fit'] as List : const []))
        if (f is Map && f['id'] is String && f['qty'] is num && (f['qty'] as num) > 0)
          (id: f['id'] as String, qty: (f['qty'] as num).toInt()),
    ];
    g.fitSnaps = {
      for (final f in (j['fit'] is List ? j['fit'] as List : const []))
        if (f is Map && f['id'] is String) f['id'] as String: ?cleanSnapshot(f['s']),
    };
    g.efficiency = _d(j['eff'], 1.0);
    g.dragFactor = _d(j['df'], 0.96);
    g.zMethod = _enum(ZMethod.values, j['zm'], g.zMethod);
    g.zFixed = _d(j['zFix'], 0.9);
    g.fixedFriction = j['fFix'] is num ? (j['fFix'] as num).toDouble() : null;
    g.baseId = j['base'] is String ? j['base'] as String : null;
    g.elevation = j['elev'] == 's' ? ElevationMethod.sParameter : ElevationMethod.averageDensity;
    g.materialId = j['mat'] is String ? j['mat'] as String : null;
    g.nominal = j['nom'] is String ? j['nom'] as String : null;
    g.units = {
      if (j['units'] is Map)
        for (final e in (j['units'] as Map).entries)
          if (e.key is String && e.value is String) e.key as String: e.value as String,
    };
    g.compare = j['cmp'] == true;
    g.gauge = j['gauge'] is bool ? j['gauge'] as bool : null;
    g.userGasId = g.isCustom && j['uid'] is String && (j['uid'] as String).isNotEmpty ? j['uid'] as String : null;
    final rs = j['rs'];
    if (rs is Map) {
      g.rsOn = rs['on'] == true;
      g.rsD = _d(rs['d'], g.rsD);
      g.rsCd = _d(rs['cd'], g.rsCd);
      g.rsPos = rs['pos'] == 'in' ? RestrictionPosition.inlet : RestrictionPosition.outlet;
      g.rsKind = rs['kind'] == 'valve' ? RestrictionKind.valve : RestrictionKind.orifice;
      g.rsKv = _d(rs['kv'], g.rsKv);
      g.rsXt = _d(rs['xt'], g.rsXt);
      g.rsApproach = rs['va'] is bool ? rs['va'] as bool : !g.rsOn;
    }
    if (g.unknown == GasUnknown.restrictionSize && !g.rsOn) g.unknown = GasUnknown.outletPressure;
    return g;
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'eq': equation.name,
        'unk': unknown.name,
        'gas': gasId,
        if (isCustom) ...{'cName': customName, 'cM': customM, 'cMu': customMu, 'cK': customK},
        if (isCustom) ...{
          if (customTc != null) 'cTc': customTc,
          if (customPc != null) 'cPc': customPc,
          if (customOmega != null) 'cW': customOmega,
          if (customMuT != null) 'cMuT': customMuT,
          if (customS != null) 'cS': customS,
          if (customMix != null) 'cMix': UserGas.mixToJson(customMix!),
        },
        if (isCustom && userGasId != null) 'uid': userGasId,
        'tK': tK,
        'p1': p1,
        'p2': p2,
        'basis': basis,
        'q': q,
        'm': m,
        'd': d,
        'L': length,
        'e': rough,
        'z1': z1,
        'z2': z2,
        'kx': kExtra,
        'fit': [for (final f in fittings) {'id': f.id, 'qty': f.qty, 's': ?fitSnaps[f.id]}],
        'eff': efficiency,
        'df': dragFactor,
        'zm': zMethod.name,
        'zFix': zFixed,
        'fFix': fixedFriction,
        'base': baseId,
        'elev': elevation == ElevationMethod.sParameter ? 's' : 'avg',
        'mat': materialId,
        'nom': nominal,
        'units': units,
        'cmp': compare,
        'gauge': gauge,
        'rs': {
          'on': rsOn,
          'kind': rsKind.name,
          'd': rsD,
          'cd': rsCd,
          'va': rsApproach,
          'kv': rsKv,
          'xt': rsXt,
          'pos': rsPos == RestrictionPosition.inlet ? 'in' : 'out',
        },
      };

  /// Standard condition: the project's choice, else the app setting id (e.g. '15C_101325', '60F_14.696psi').
  StdCondition base(String settingId) => stdConditionById(baseId ?? stdIdFromSetting(settingId));

  /// The gas at the flow temperature (built-in: viscosity and k from the property calculator at P1).
  GasFluid fluid() {
    final r = record;
    if (r != null) return GasFluid.fromRecord(r, tK, pPa: p1 > 0 ? p1 : pStdAtm);
    return customAsUserGas.toFluid(tK, pPa: p1 > 0 ? p1 : pStdAtm);
  }

  /// Mass flow implied by the entered flow (the flow field is ignored when flow is the unknown).
  double massFlow(GasFluid g, StdCondition b) {
    if (basis == 'mass') return m;
    final eff = normalFlowUnit ? stdConditionById('0C') : b;
    return stdFlowToMass(q, g.molarMass, eff);
  }

  /// Solver input; the unknown's own field is passed as 0 (the solver ignores it).
  GasPipeInput input(String settingStdId, double pAtm) {
    final g = fluid();
    final b = base(settingStdId);
    final kFit = kExtra + fittingK;
    return GasPipeInput(
      equation: equation,
      unknown: unknown,
      gas: g,
      tK: tK,
      p1: unknown == GasUnknown.inletPressure ? 0 : p1,
      p2: unknown == GasUnknown.outletPressure ? 0 : p2,
      massFlow: unknown == GasUnknown.flow ? 0 : massFlow(g, b),
      d: unknown == GasUnknown.diameter ? 0 : d,
      length: unknown == GasUnknown.length ? 0 : length,
      roughness: rough,
      z1: z1,
      z2: z2,
      kFittings: kFit,
      efficiency: efficiency,
      dragFactor: dragFactor,
      zMethod: zMethod,
      zFixed: zFixed,
      fixedFriction: fixedFriction,
      pAtm: pAtm,
      base: b,
      elevation: elevation,
      restriction: restriction,
    );
  }

  /// Sum of the picked fittings' K (filled by the page from the database for the current diameter).
  double fittingK = 0;

  String gasName(T t) {
    final r = record;
    if (r != null) return r.name(t.isTr);
    return customName.trim().isEmpty ? t('Özel gaz', 'Custom gas') : customName.trim();
  }
}

/// Settings with the document's gauge/absolute choice applied ([gauge] null = app setting). The local
/// atmosphere is always the app setting. All equations stay in absolute pressure; this only drives
/// what is shown and typed.
AppSettings gasPressureSettings(AppSettings s, bool? gauge) =>
    gauge == null || gauge == s.gaugePressure ? s : (s.copy()..gaugePressure = gauge);

/// Absolute Pa → displayed value (gauge: minus the local atmosphere).
double gasDisplayPa(double absPa, AppSettings s, bool? gauge) => toDisplayPa(absPa, gasPressureSettings(s, gauge));

/// Displayed value → absolute Pa.
double gasAbsPa(double displayPa, AppSettings s, bool? gauge) => toAbsPa(displayPa, gasPressureSettings(s, gauge));

/// App setting standard-condition id ('15C_101325', '0C_101325', '60F_14.696psi', …) → core id.
String stdIdFromSetting(String s) {
  final head = s.split('_').first;
  if (head == '0C' && s.contains('_100000')) return '0C_100';
  for (final c in stdConditions) {
    if (c.id == head) return c.id;
  }
  return defaultStdConditionId;
}

// ---------------------------------------------------------------------------------------------
// Texts
// ---------------------------------------------------------------------------------------------

String equationName(T t, GasEquation e) => switch (e) {
      GasEquation.general => t('Genel akış denklemi', 'General flow equation'),
      GasEquation.complete => t('Tam izotermal', 'Complete isothermal'),
      GasEquation.aga => 'AGA',
      GasEquation.weymouth => 'Weymouth',
      GasEquation.panhandleA => 'Panhandle A',
      GasEquation.panhandleB => 'Panhandle B',
      GasEquation.igt => 'IGT',
    };

String equationShort(T t, GasEquation e) => switch (e) {
      GasEquation.general => t('Genel', 'General'),
      GasEquation.complete => t('Tam izot.', 'Complete'),
      GasEquation.aga => 'AGA',
      GasEquation.weymouth => 'Weymouth',
      GasEquation.panhandleA => 'Panh. A',
      GasEquation.panhandleB => 'Panh. B',
      GasEquation.igt => 'IGT',
    };

/// "When to use" hint of an equation (own wording, based on research 08).
String equationHint(T t, GasEquation e) => switch (e) {
      GasEquation.general => t(
          'Her basınç ve çapta kullanılabilir; sürtünme Colebrook-White ile hesaplanır. Kararsızsanız bununla başlayın.',
          'Works at any pressure and size; friction from Colebrook-White. Start here when unsure.'),
      GasEquation.complete => t(
          'Kısa ve hızlı akışlı hatlar (basınçlı hava, tesis içi): ivmelenme terimini ve ses hızı sınırını hesaba katar.',
          'Short, fast lines (compressed air, in-plant piping): includes the acceleration term and the sonic limit.'),
      GasEquation.aga => t(
          'Uzun iletim hatları: tam türbülanslı ve kısmi türbülanslı bölgeyi ayrı ele alır (sürükleme katsayısı Df).',
          'Long transmission lines: treats fully and partially turbulent flow separately (drag factor Df).'),
      GasEquation.weymouth => t(
          'Yüksek basınçlı, büyük debili toplama hatları. En temkinli sonucu verir (düşük debi, büyük çap).',
          'High-pressure, high-flow gathering lines. Gives the most conservative answer (lower flow, larger size).'),
      GasEquation.panhandleA => t(
          'Büyük çaplı uzun doğal gaz hatları; Reynolds 5–11 milyon aralığı için türetilmiştir.',
          'Large, long natural gas lines; derived for Reynolds 5 to 11 million.'),
      GasEquation.panhandleB => t(
          'Büyük çaplı, yüksek basınçlı iletim hatları; Reynolds 4–40 milyon aralığında.',
          'Large, high-pressure transmission lines; Reynolds 4 to 40 million.'),
      GasEquation.igt => t(
          'Orta basınçlı dağıtım hatları; viskoziteyi doğrudan kullanır, Z içermez.',
          'Medium-pressure distribution lines; uses viscosity directly and has no Z term.'),
    };

bool equationEmpirical(GasEquation e) =>
    e == GasEquation.weymouth ||
    e == GasEquation.panhandleA ||
    e == GasEquation.panhandleB ||
    e == GasEquation.igt;

/// Name of an unknown. [valve]: which size [GasUnknown.restrictionSize] means.
String unknownName(T t, GasUnknown u, {bool valve = true}) => switch (u) {
      GasUnknown.outletPressure => t('Çıkış basıncı', 'Outlet pressure'),
      GasUnknown.inletPressure => t('Giriş basıncı', 'Inlet pressure'),
      GasUnknown.flow => t('Debi', 'Flow'),
      GasUnknown.diameter => t('İç çap', 'Inside diameter'),
      GasUnknown.length => t('Uzunluk', 'Length'),
      GasUnknown.restrictionSize =>
        valve ? t('Gerekli vana katsayısı', 'Required valve coefficient') : t('Gerekli orifis çapı', 'Required orifice bore'),
    };

/// Method and assumptions of the restriction model (on screen and in the report).
String restrictionMethodText(T t, GasRestriction r) => r.isValve
    ? t(
        'Kontrol vanası IEC 60534-2-1 gaz bağıntılarıyla hesaplanır: W = Kv·31,6·Y·√(x·P1·ρ1), '
            'Y = 1 − x/(3·Fk·xT), Fk = k/1,4; x = Δp/P1 değeri Fk·xT’ye ulaşınca akış boğulur. '
            'Vana boru çapında kabul edilir (FP = 1; redüksiyon etkisi yok), akış türbülanslıdır.',
        'The control valve uses the gas equations of IEC 60534-2-1: W = Kv·31.6·Y·√(x·P1·ρ1), '
            'Y = 1 − x/(3·Fk·xT), Fk = k/1.4; the flow chokes when x = Δp/P1 reaches Fk·xT. '
            'The valve is taken as line size (FP = 1, no reducer effect) and the flow as turbulent.')
    : (r.approach
        ? t(
            'Orifis, izantropik lüle ve Cd ile hesaplanır. Yaklaşma hızı β = d/D ile hesaba katılır '
                '(küçük basınç farkında 1/√(1−β⁴)); P1 borudaki statik basınçtır.',
            'The orifice is an isentropic nozzle with Cd. The velocity of approach is included through β = d/D '
                '(1/√(1−β⁴) at small pressure drops); P1 is the static pressure in the pipe.')
        : t(
            'Orifis, izantropik lüle ve Cd ile hesaplanır. Yaklaşma hızı ihmal edilir (β = 0): '
                'depo ya da büyük kolektör çıkışına uygundur.',
            'The orifice is an isentropic nozzle with Cd. The velocity of approach is neglected (β = 0): '
                'suits an outlet from a vessel or a large header.'));

String zMethodName(T t, ZMethod z) => switch (z) {
      ZMethod.ideal => t('İdeal gaz (Z = 1)', 'Ideal gas (Z = 1)'),
      ZMethod.fixed => t('Sabit Z', 'Fixed Z'),
      ZMethod.cnga => 'CNGA',
      ZMethod.dak => 'Dranchuk–Abou-Kassem',
      ZMethod.papay => 'Papay',
      ZMethod.pengRobinson => 'Peng-Robinson',
    };

String zMethodHint(T t, ZMethod z) => switch (z) {
      ZMethod.ideal => t('Düşük basınçta yeterli.', 'Adequate at low pressure.'),
      ZMethod.fixed => t('Bilinen bir Z değeri girin.', 'Enter a known Z value.'),
      ZMethod.cnga => t('Doğal gaz, 0–1500 psig (yaklaşık 0–100 bar g).',
          'Natural gas, 0–1500 psig (about 0–100 bar g).'),
      ZMethod.dak => t('Doğal gaz; geniş basınç aralığı (Standing-Katz grafiği uyumu).',
          'Natural gas; wide pressure range (fit of the Standing-Katz chart).'),
      ZMethod.papay => t('Doğal gaz; hızlı, orta basınçlar için.', 'Natural gas; quick, for moderate pressures.'),
      ZMethod.pengRobinson => t(
          'Hal denklemi: kritik verisi (Tc, Pc, ω) olan saf gazlar ve sözde kritik noktalı karışımlar.',
          'Equation of state: pure gases with critical data (Tc, Pc, ω) and mixtures with a pseudo-critical point.'),
    };

String warningText(T t, GasWarning w) => switch (w) {
      GasWarning.laminar => t('Akış laminer (Re < 2000): gaz hatlarında olağan dışı; girdileri kontrol edin.',
          'Laminar flow (Re < 2000): unusual for a gas line; check the inputs.'),
      GasWarning.transition => t('Geçiş bölgesi (Re 2000–4000): sürtünme katsayısı belirsiz.',
          'Transition zone (Re 2000–4000): friction factor is uncertain.'),
      GasWarning.highMach => t('Mach sayısı 0,3’ün üzerinde: sıkıştırılabilirlik etkisi büyük, Tam izotermal denklemi tercih edin.',
          'Mach number above 0.3: strong compressibility effects, prefer the Complete isothermal equation.'),
      GasWarning.nearChoke => t('Çıkış hızı ses hızına yakın (%80 üzeri): küçük değişiklikler sonucu çok etkiler.',
          'Outlet velocity is close to sonic (above 80 %): small changes move the result a lot.'),
      GasWarning.kineticTerm => t('İvmelenme terimi sürtünmenin %5’inden büyük: Tam izotermal denklem daha doğru.',
          'Acceleration term exceeds 5 % of friction: the Complete isothermal equation is more accurate.'),
      GasWarning.highVelocity => t('Hız 20 m/s’nin üzerinde: gürültü ve aşınma riski.',
          'Velocity above 20 m/s: noise and erosion risk.'),
      GasWarning.belowAtmosphere => t('Bir noktada basınç atmosferin altında.', 'Pressure falls below atmospheric somewhere.'),
      GasWarning.notNaturalGas => t('Seçilen denklem doğal gaz için türetildi; bu gazda Genel denklemi kullanın.',
          'The selected equation was derived for natural gas; use the General equation for this gas.'),
      GasWarning.zCorrelationNotNaturalGas => t('Z yöntemi doğal gaz korelasyonu; bu gaz için Peng-Robinson daha uygun.',
          'The Z method is a natural-gas correlation; Peng-Robinson suits this gas better.'),
      GasWarning.zOutOfRange => t('Z korelasyonu geçerlilik aralığının dışında.', 'Z correlation is outside its valid range.'),
      GasWarning.zMethodFallback => t(
          'Bu gazın kritik verisi (Tc, Pc, ω) eksik: Z, Dranchuk–Abou-Kassem ile hesaplandı.',
          'Critical data (Tc, Pc, ω) of this gas is incomplete: Z was computed with Dranchuk–Abou-Kassem.'),
      GasWarning.reynoldsOutsideRange => t('Reynolds sayısı denklemin türetildiği aralığın dışında.',
          'Reynolds number is outside the range the equation was derived for.'),
      GasWarning.agaLowReynolds => t('AGA: Reynolds düşük, kısmi türbülans dalı geçerliliğini yitiriyor.',
          'AGA: low Reynolds number, the partially turbulent branch loses validity.'),
      GasWarning.sParameterComplete => t('Tam izotermal denklemde kot farkı ortalama yoğunluk yöntemiyle alındı.',
          'For the Complete isothermal equation elevation uses the average-density method.'),
      GasWarning.restrictionChoked => t(
          'Kısılmada kritik (boğulmuş) akış: debi sınırlandı; kısılma sonrası basınç debiyi artık etkilemiyor.',
          'Critical (choked) flow at the restriction: the flow is limited and no longer depends on the pressure after it.'),
      GasWarning.restrictionLargeBore => t(
          'Kısılma ağzı boru çapının %75’inden büyük: yaklaşma hızı ihmal edildiği için sonuç yaklaşıktır.',
          'Restriction bore exceeds 75 % of the pipe diameter: the approach velocity is neglected, so the result is approximate.'),
      GasWarning.restrictionBeta => t(
          'Orifis çap oranı β = d/D 0,75’in üzerinde: yayımlanmış Cd değerleri bu aralıkta geçerli değildir, sonuç yaklaşıktır.',
          'Orifice diameter ratio β = d/D is above 0.75: published Cd values do not hold there, so the result is approximate.'),
    };

String errorText(T t, GasError e) => switch (e) {
      GasError.invalidInput => t('Eksik veya geçersiz giriş. Kırmızı alanları düzeltin.',
          'Missing or invalid input. Fix the fields marked in red.'),
      GasError.noSolution => t('Bu girdilerle çözüm yok: debi bu basınçlarla taşınamıyor ya da giriş basıncı yetersiz.',
          'No solution for these inputs: the flow cannot be carried with these pressures, or the inlet pressure is too low.'),
      GasError.choked => t('Akış boğuluyor: çıkış hızı izotermal ses hızına ulaşıyor. Çapı büyütün veya debiyi düşürün.',
          'The flow chokes: outlet velocity reaches the isothermal speed of sound. Increase the diameter or reduce the flow.'),
      GasError.notConverged => t('Hesap yakınsamadı. Girdileri kontrol edin.', 'The calculation did not converge. Check the inputs.'),
      GasError.restrictionChoked => t(
          'Kısılma (vana/orifis) bu debiyi geçiremiyor: akış kritik debide boğuluyor. Kv’yi ya da ağız çapını büyütün veya debiyi düşürün.',
          'The restriction (valve/orifice) cannot pass this flow: it chokes at its critical flow. Increase the Kv or the bore, or reduce the flow.'),
      GasError.missingK => t(
          'Kısılma hesabı için gazın özgül ısı oranı k gerekli. Gaz tanımına k girin.',
          'The restriction needs the specific heat ratio k of the gas. Enter k in the gas definition.'),
      GasError.restrictionBore => t(
          'Orifis ağzı boru iç çapından küçük olmalı (yaklaşma hızı hesaba katılıyor). Ağzı küçültün ya da boruyu büyütün.',
          'The orifice bore must be smaller than the pipe bore (velocity of approach is included). Use a smaller bore or a larger pipe.'),
    };

/// Why Z is 1 for a custom gas without critical data.
String zMissingDataText(T t) => t(
    'Z = 1 (ideal gaz) alındı: bu gazın kritik verisi yok. Gaz tanımına kritik sıcaklık ve basınç girerseniz '
        'gerçek gaz sıkıştırılabilirliği hesaplanır.',
    'Z = 1 (ideal gas) is used because this gas has no critical data. Enter the critical temperature and '
        'pressure in the gas definition to compute real-gas compressibility.');

/// Z method with the reason when it is ideal only for lack of data.
String docZMethodText(T t, GasDoc d) => d.zIdealForMissingData
    ? '${zMethodName(t, d.zMethod)} · ${t('kritik veri yok', 'no critical data')}'
    : zMethodName(t, d.zMethod);

/// Composition text, e.g. 'Metan %60 + Karbondioksit %40'.
String mixText(T t, List<MixPart> mix) => [
      for (final p in mix)
        '${gasById(p.id)?.name(t.isTr) ?? p.id} ${t('%${t.trim(p.y * 100, 2)}', '${t.trim(p.y * 100, 2)} %')}',
    ].join(' + ');

/// Mixing methods (on screen and in the report).
String mixMethodText(T t) => t(
    'Molar kütle: mol kesri ortalaması. Tc, Pc, ω: Kay kuralı (sözde kritik nokta, ikili etkileşim yok). '
        'k: molar cp karışımından. Viskozite: Wilke kuralı, sıcaklıkla değişim için uydurulmuş Sutherland sabiti.',
    'Molar mass: mole-fraction average. Tc, Pc, ω: Kay’s rule (pseudo-critical point, no binary interaction). '
        'k: from the mixed molar cp. Viscosity: Wilke’s rule, with a fitted Sutherland constant for temperature.');

/// Equations whose results the UI marks as outside their intended use for the given input.
bool equationOutOfScope(GasPipeResult r) =>
    r.warnings.contains(GasWarning.notNaturalGas) || r.warnings.contains(GasWarning.reynoldsOutsideRange);

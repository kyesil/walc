// Lane G — gas line report: rows shared by copy / CSV / xlsx / PDF, and the PDF builder (F's pdf_kit).
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' show quantities;
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/pdf_kit.dart';
import '../../ui/unit_field.dart' show fmtSi;
import '../../ui/xlsx_kit.dart';
import 'gas_core.dart';
import 'gas_state.dart';

/// Everything the report needs, computed once by the page.
class GasReportData {
  GasReportData({
    required this.doc,
    required this.input,
    required this.result,
    required this.settings,
    required this.project,
    this.compare,
  });

  final GasDoc doc;
  final GasPipeInput input;
  final GasPipeResult result;
  final AppSettings settings;
  final String project;
  final Map<GasEquation, GasPipeResult>? compare;

  bool get gauge => doc.gauge ?? settings.gaugePressure;
  double get atm => settings.atmPa;

  /// App settings with the document's gauge/absolute choice (pressures shown in that reference).
  AppSettings get pSettings => gasPressureSettings(settings, doc.gauge);
}

class GasFmt {
  GasFmt(this.t, this.d);
  final T t;
  final GasReportData d;

  String q(String quantity, double si, {String? key, int? digits}) =>
      si.isFinite ? fmtSi(t, d.settings, quantity, si, unit: key == null ? null : d.doc.units[key], digits: digits) : '–';

  /// Absolute Pa shown in the document's reference with a (g)/(a) unit, e.g. '4,00 bar(g)'.
  String pressure(double abs, {String? key}) => abs.isFinite
      ? fmtSi(t, d.pSettings, 'pressure', abs, unit: key == null ? null : d.doc.units[key], pressureRef: true)
      : '–';

  String num(double v, int digits) => v.isFinite ? t.n(v, digits) : '–';

  /// Standard flow at the report's base (or 0 °C for an Nm³/h field).
  String stdFlow(double massFlow) {
    final b = d.doc.normalFlowUnit ? stdConditionById('0C') : d.input.base;
    return q('stdflow', massToStdFlow(massFlow, d.input.gas.molarMass, b), key: 'q');
  }

  String solved(GasPipeResult r) => switch (r.input.unknown) {
        GasUnknown.outletPressure => pressure(r.p2, key: 'p2'),
        GasUnknown.inletPressure => pressure(r.p1, key: 'p1'),
        GasUnknown.flow =>
          d.doc.basis == 'mass' ? q('massflow', r.massFlow, key: 'm') : stdFlow(r.massFlow),
        GasUnknown.diameter => q('diameter', r.d, key: 'd'),
        GasUnknown.length => q('length', r.length, key: 'L'),
        GasUnknown.restrictionSize => restrictionSize(r.restriction?.spec),
      };

  /// Kv/Cv of a valve or bore of an orifice.
  String restrictionSize(GasRestriction? s) => s == null
      ? '–'
      : (s.isValve ? q('flowcoef', s.kv, key: 'rsKv') : q('diameter', s.d, key: 'rsD'));
}

String _baseText(T t, StdCondition b) => t(
    '${t.trim(b.tK - 273.15, 2)} °C · ${t.trim(b.pPa / 1000, 3)} kPa a',
    '${t.trim(b.tK - 273.15, 2)} °C · ${t.trim(b.pPa / 1000, 3)} kPa a');

List<(String, String)> gasInputRows(T t, GasReportData d) {
  final f = GasFmt(t, d);
  final doc = d.doc;
  final i = d.input;
  final g = i.gas;
  final u = doc.unknown;
  return [
    (t('Hesaplanan', 'Solved for'), unknownName(t, u, valve: doc.rsValve)),
    (t('Denklem', 'Equation'), equationName(t, doc.equation)),
    (t('Gaz', 'Gas'), doc.gasName(t)),
    (t('Molar kütle / G', 'Molar mass / G'),
        '${f.num(g.molarMass * 1000, 3)} g/mol · G = ${f.num(g.sg, 4)}'),
    (t('Dinamik viskozite', 'Dynamic viscosity'), f.q('dynvisc', g.viscosity)),
    if (g.k != null) (t('Özgül ısı oranı k', 'Specific heat ratio k'), f.num(g.k!, 4)),
    if (doc.isCustom && doc.customMix != null) (t('Karışım (mol)', 'Mixture (mole)'), mixText(t, doc.customMix!)),
    if (doc.isCustom && doc.customAsUserGas.hasCritical)
      (t('Kritik nokta Tc / Pc / ω', 'Critical point Tc / Pc / ω'),
          '${f.q('temperature', doc.customTc!)} / ${f.q('pressure', doc.customPc!)} (a) / '
              '${doc.customOmega == null ? '–' : f.num(doc.customOmega!, 4)}'),
    if (doc.isCustom && doc.customAsUserGas.hasSutherland)
      (t('Sutherland sabiti', 'Sutherland constant'),
          '${f.num(doc.customS!, 1)} K · μ ${f.q('dynvisc', doc.customMu)} @ ${f.q('temperature', doc.customMuT!)}'),
    (t('Akış sıcaklığı', 'Flow temperature'), f.q('temperature', i.tK, key: 'tK')),
    if (u != GasUnknown.inletPressure) (t('Giriş basıncı P1', 'Inlet pressure P1'), f.pressure(doc.p1, key: 'p1')),
    if (u != GasUnknown.outletPressure) (t('Çıkış basıncı P2', 'Outlet pressure P2'), f.pressure(doc.p2, key: 'p2')),
    if (u != GasUnknown.flow)
      (t('Debi', 'Flow'),
          doc.basis == 'mass' ? f.q('massflow', doc.m, key: 'm') : f.q('stdflow', doc.q, key: 'q')),
    (t('Standart koşul', 'Standard condition'), _baseText(t, i.base)),
    if (u != GasUnknown.diameter) (t('İç çap', 'Inside diameter'), f.q('diameter', doc.d, key: 'd')),
    if (u != GasUnknown.length) (t('Uzunluk', 'Length'), f.q('length', doc.length, key: 'L')),
    (t('Pürüzlülük', 'Roughness'), f.q('roughness', i.roughness, key: 'e')),
    if (i.z1 != 0 || i.z2 != 0)
      (t('Kot giriş / çıkış', 'Elevation in / out'),
          '${f.q('elevation', i.z1, key: 'z1')} / ${f.q('elevation', i.z2, key: 'z2')}'),
    if (i.kFittings > 0) (t('Bağlantı elemanları ΣK', 'Fittings ΣK'), f.num(i.kFittings, 3)),
    if (equationEmpirical(doc.equation)) (t('Verim E', 'Efficiency E'), f.num(i.efficiency, 3)),
    if (doc.equation == GasEquation.aga) (t('Sürükleme katsayısı Df', 'Drag factor Df'), f.num(i.dragFactor, 3)),
    if (i.fixedFriction != null) (t('Sabit sürtünme katsayısı f', 'Fixed friction factor f'), f.num(i.fixedFriction!, 5)),
    (t('Z yöntemi', 'Z method'),
        i.zMethod == ZMethod.fixed ? 'Z = ${f.num(i.zFixed, 4)}' : docZMethodText(t, doc)),
    if (i.restriction case final rs?) ...[
      (t('Kısılma türü', 'Restriction type'), restrictionKindName(t, rs.kind)),
      (t('Kısılma konumu', 'Restriction position'), restrictionPositionName(t, rs.position)),
      if (u != GasUnknown.restrictionSize)
        (rs.isValve ? t('Vana katsayısı', 'Valve coefficient') : t('Kısılma ağız çapı', 'Restriction bore'),
            f.restrictionSize(rs)),
      if (rs.isValve) ('xT', f.num(rs.xT, 3)) else (t('Akış katsayısı Cd', 'Discharge coefficient Cd'), f.num(rs.cd, 3)),
      if (!rs.isValve)
        (t('Yaklaşma hızı', 'Velocity of approach'), rs.approach ? t('hesaba katıldı', 'included') : t('ihmal edildi', 'neglected')),
    ],
    (t('Basınç referansı', 'Pressure reference'), pressureRefNote(d.pSettings, isTr: t.isTr)),
  ];
}

String restrictionPositionName(T t, RestrictionPosition p) =>
    p == RestrictionPosition.inlet ? t('Hat başında', 'At the line inlet') : t('Hat sonunda', 'At the line outlet');

String restrictionKindName(T t, RestrictionKind k) => k == RestrictionKind.valve
    ? t('Kontrol vanası (Kv/Cv)', 'Control valve (Kv/Cv)')
    : t('Orifis / lüle (çap, Cd)', 'Orifice / nozzle (bore, Cd)');

List<(String, String)> gasResultRows(T t, GasReportData d) {
  final f = GasFmt(t, d);
  final r = d.result;
  if (!r.ok) return [(t('Durum', 'Status'), errorText(t, r.error!))];
  return [
    (unknownName(t, r.input.unknown, valve: d.doc.rsValve), f.solved(r)),
    (t('Toplam basınç kaybı Δp', 'Total pressure drop Δp'), f.q('dp', r.dp)),
    if (r.dpFittings != 0) (t('  sürtünme / bağlantı', '  friction / fittings'),
        '${f.q('dp', r.dpFriction)} / ${f.q('dp', r.dpFittings)}'),
    if (r.dpElevation != 0) (t('  kot farkı', '  elevation'), f.q('dp', r.dpElevation)),
    (t('Giriş / çıkış basıncı', 'Inlet / outlet pressure'), '${f.pressure(r.p1)} / ${f.pressure(r.p2)}'),
    (t('Ortalama basınç', 'Average pressure'), f.pressure(r.pAvg)),
    (t('Z (ortalama)', 'Z (average)'), f.num(r.zAvg, 4)),
    (t('Kütlesel debi', 'Mass flow'), f.q('massflow', r.massFlow, key: 'm')),
    (t('Standart debi', 'Standard flow'), f.stdFlow(r.massFlow)),
    (t('Gerçek debi giriş / çıkış', 'Actual flow in / out'), '${f.q('flow', r.qIn)} / ${f.q('flow', r.qOut)}'),
    (t('Yoğunluk giriş / çıkış', 'Density in / out'), '${f.q('density', r.rhoIn)} / ${f.q('density', r.rhoOut)}'),
    (t('Hız giriş / çıkış', 'Velocity in / out'), '${f.q('velocity', r.vIn)} / ${f.q('velocity', r.vOut)}'),
    if (r.machOut.isFinite) (t('Mach giriş / çıkış', 'Mach in / out'), '${f.num(r.machIn, 3)} / ${f.num(r.machOut, 3)}'),
    if (r.sonicOut.isFinite) (t('Ses hızı (çıkış)', 'Speed of sound (outlet)'), f.q('velocity', r.sonicOut)),
    (t('İzotermal ses hızı (çıkış)', 'Isothermal speed of sound (outlet)'), f.q('velocity', r.sonicIsoOut)),
    (t('Reynolds sayısı', 'Reynolds number'), f.num(r.re, 0)),
    (equationEmpirical(r.input.equation) ? t('Eşdeğer sürtünme katsayısı f', 'Equivalent friction factor f') : t('Sürtünme katsayısı f (Darcy)', 'Friction factor f (Darcy)'),
        f.num(r.f, 5)),
    (t('İletim faktörü F', 'Transmission factor F'), f.num(r.transmission, 3)),
    if (r.leFittings > 0) (t('Bağlantı eşdeğer uzunluğu', 'Fittings equivalent length'), f.q('length', r.leFittings)),
    if (r.s != 0) (t('Kot parametresi s / etkin uzunluk', 'Elevation parameter s / effective length'),
        '${f.num(r.s, 5)} / ${f.q('length', r.lengthEffective)}'),
    if (r.lMax.isFinite && r.lMax > 0) (t('Boğulmaya kadar en büyük uzunluk', 'Maximum length before choking'), f.q('length', r.lMax)),
    if (r.massFlowMax.isFinite && r.massFlowMax > 0) (t('Boğulma debisi', 'Choked mass flow'), f.q('massflow', r.massFlowMax)),
    if (r.restriction != null) ...[
      (t('Kısılma', 'Restriction'),
          r.restriction!.choked ? t('boğulmuş (kritik akış)', 'choked (critical flow)') : t('kritik altı', 'subcritical')),
      (t('Boru uçları basıncı P1 / P2', 'Pipe end pressures P1 / P2'),
          '${f.pressure(r.pipeP1)} / ${f.pressure(r.pipeP2)}'),
      (t('Kısılma basınç kaybı', 'Restriction pressure drop'), f.q('dp', r.dpRestriction)),
      (t('Basınç oranı / kritik oran', 'Pressure ratio / critical ratio'),
          '${f.num(r.restriction!.ratio, 4)} / ${f.num(r.restriction!.criticalRatio, 4)}'),
      (t('Kısılma kritik debisi', 'Restriction critical flow'), f.q('massflow', r.restriction!.massFlowChoked)),
      if (r.restriction!.beta > 0) (t('Çap oranı β = d/D', 'Diameter ratio β = d/D'), f.num(r.restriction!.beta, 4)),
      if (r.restriction!.spec.isValve) ...[
        (t('x = Δp/P1 / boğulma sınırı Fk·xT', 'x = Δp/P1 / choked limit Fk·xT'),
            '${f.num(r.restriction!.x, 4)} / ${f.num(r.restriction!.xChoked, 4)}'),
        (t('Genleşme katsayısı Y', 'Expansion factor Y'), f.num(r.restriction!.y, 4)),
      ],
    ],
  ];
}

List<String> gasWarningLines(T t, GasPipeResult r) => [for (final w in r.warnings) warningText(t, w)];

/// Compare table: equation, solved value, difference to the selected equation, outlet velocity, status.
({List<String> headers, List<List<String>> rows}) gasCompareTable(T t, GasReportData d) {
  final f = GasFmt(t, d);
  final cmp = d.compare ?? const {};
  final selV = d.result.ok ? solvedValue(d.result) : double.nan;
  return (
    headers: [
      t('Denklem', 'Equation'),
      unknownName(t, d.input.unknown, valve: d.doc.rsValve),
      t('Fark', 'Diff.'),
      t('Çıkış hızı', 'Outlet velocity'),
      'Re',
      t('Durum', 'Status'),
    ],
    rows: [
      for (final e in GasEquation.values)
        if (cmp[e] != null)
          () {
            final r = cmp[e]!;
            if (!r.ok) return [equationName(t, e), '–', '–', '–', '–', errorText(t, r.error!).split(':').first];
            final v = solvedValue(r);
            final diff = selV.isFinite && selV != 0 ? (v / selV - 1) * 100 : double.nan;
            return [
              equationName(t, e),
              f.solved(r),
              diff.isFinite ? '${diff >= 0 ? '+' : ''}${t.n(diff, 1)} %' : '–',
              f.q('velocity', r.vOut),
              f.num(r.re, 0),
              equationOutOfScope(r) ? t('kapsam dışı', 'out of scope') : (r.warnings.isEmpty ? t('uygun', 'ok') : t('uyarı', 'warning')),
            ];
          }(),
    ],
  );
}

String gasSummaryText(T t, GasReportData d) {
  final b = StringBuffer()
    ..writeln('${d.project} — ${t('Gaz hattı', 'Gas line')}')
    ..writeln();
  for (final (k, v) in gasInputRows(t, d)) {
    b.writeln('$k: $v');
  }
  b.writeln();
  for (final (k, v) in gasResultRows(t, d)) {
    b.writeln('${k.trim()}: $v');
  }
  final w = gasWarningLines(t, d.result);
  if (w.isNotEmpty) {
    b.writeln();
    for (final l in w) {
      b.writeln('! $l');
    }
  }
  return b.toString().trimRight();
}

String gasCsv(T t, GasReportData d) {
  final rows = <List<Object?>>[
    [t('Bölüm', 'Section'), t('Büyüklük', 'Item'), t('Değer', 'Value')],
    for (final (k, v) in gasInputRows(t, d)) [t('Girdi', 'Input'), k, v],
    for (final (k, v) in gasResultRows(t, d)) [t('Sonuç', 'Result'), k.trim(), v],
    for (final l in gasWarningLines(t, d.result)) [t('Uyarı', 'Warning'), '', l],
    if (!d.result.ok && d.result.massFlowMax.isFinite && d.result.massFlowMax > 0)
      [t('Sonuç', 'Result'), t('En büyük debi', 'Maximum flow'), GasFmt(t, d).q('massflow', d.result.massFlowMax)],
  ];
  if (d.compare != null) {
    final c = gasCompareTable(t, d);
    rows
      ..add([])
      ..add(c.headers)
      ..addAll(c.rows);
  }
  return toCsv(rows, sep: csvSeparator(t));
}

List<ReportSection> gasReportSections(T t, GasReportData d) => [
      ReportSection(
        id: 'gas.inputs',
        title: t('Girdiler', 'Inputs'),
        build: (k) => [k.kvTable(gasInputRows(t, d))],
      ),
      ReportSection(
        id: 'gas.results',
        title: t('Sonuçlar', 'Results'),
        build: (k) => [k.kvTable(gasResultRows(t, d))],
      ),
      ReportSection(
        id: 'gas.warnings',
        title: t('Uyarılar', 'Warnings'),
        build: (k) {
          final w = gasWarningLines(t, d.result);
          return [w.isEmpty ? k.note(t('Uyarı yok.', 'No warnings.')) : k.warningBox(w)];
        },
      ),
      ReportSection(
        id: 'gas.compare',
        title: t('Denklem karşılaştırması', 'Equation comparison'),
        defaultOn: d.compare != null,
        build: (k) {
          if (d.compare == null) return [k.note(t('Karşılaştırma kapalı.', 'Comparison is off.'))];
          final c = gasCompareTable(t, d);
          return [k.dataTable(headers: c.headers, rows: c.rows, numeric: {1, 2, 3, 4})];
        },
      ),
      ReportSection(
        id: 'gas.method',
        title: t('Yöntem ve varsayımlar', 'Method and assumptions'),
        build: (k) => [
          k.note(t(
              'İzotermal, tek boru, sürekli akış. ${equationName(t, d.input.equation)}: ${equationHint(t, d.input.equation)} '
                  'Z ortalama basınçta hesaplanır. Bağlantı elemanları borunun sürtünme katsayısıyla eşdeğer uzunluğa çevrilir. '
                  'Ses hızı sınırı izotermal ses hızıdır. Tüm denklemler mutlak basınçla çözülür. Gaz şebekeleri bu modülün kapsamında değildir.',
              'Isothermal, single pipe, steady flow. ${equationName(t, d.input.equation)}: ${equationHint(t, d.input.equation)} '
                  'Z is evaluated at the average pressure. Fittings are converted to equivalent length with the pipe friction factor. '
                  'The sonic limit is the isothermal speed of sound. All equations are solved in absolute pressure. Gas networks are outside the scope of this module.')),
          if (d.input.restriction case final rs?) k.note(restrictionMethodText(t, rs)),
          if (d.doc.zIdealForMissingData) k.note(zMissingDataText(t)),
          if (d.doc.isCustom && d.doc.customMix != null) k.note(mixMethodText(t)),
          k.note(pressureRefNote(d.pSettings, isTr: t.isTr)),
        ],
      ),
    ];

// ---------------------------------------------------------------------------------------------
// xlsx (numbers as numbers, unit in its own column)
// ---------------------------------------------------------------------------------------------

/// Display number and unit symbol of an SI value in the report's units (field unit [key] when set).
/// [pressureRef]: absolute Pa shown in the document's gauge/absolute reference ('bar(g)').
(double, String) gasXlsxValue(GasReportData d, String quantity, double si,
    {String? key, bool pressureRef = false}) {
  final q = quantities[quantity];
  if (q == null) return (si, '');
  final u = q.find(key == null ? '' : d.doc.units[key] ?? '') ?? q.unit(d.settings.unitFor(quantity));
  final ps = d.pSettings;
  final ref = pressureRef && quantity == 'pressure';
  return (u.fromSi(ref ? toDisplayPa(si, ps) : si), ref ? pressureUnitLabel(u.symbol, ps) : u.symbol);
}

/// Workbook of the gas line: inputs, results, warnings and (when on) the equation comparison.
List<XlsxSheet> gasXlsxSheets(T t, GasReportData d) {
  final doc = d.doc, i = d.input, r = d.result, g = i.gas;
  final u = doc.unknown;
  List<Object?> v(String label, String quantity, double si, {String? key, bool p = false}) {
    if (!si.isFinite) return [label, null, ''];
    final (x, sym) = gasXlsxValue(d, quantity, si, key: key, pressureRef: p);
    return [label, x, sym];
  }

  List<Object?> n(String label, double x, [String unit = '']) => [label, x.isFinite ? x : null, unit];
  List<Object?> txt(String label, String x) => [label, x, ''];
  final head = [t('Büyüklük', 'Item'), t('Değer', 'Value'), t('Birim', 'Unit')];
  final std = doc.normalFlowUnit ? stdConditionById('0C') : i.base;

  final inputs = <List<Object?>>[
    head,
    txt(t('Proje', 'Project'), d.project),
    txt(t('Hesaplanan', 'Solved for'), unknownName(t, u, valve: doc.rsValve)),
    txt(t('Denklem', 'Equation'), equationName(t, doc.equation)),
    txt(t('Gaz', 'Gas'), doc.gasName(t)),
    n(t('Molar kütle', 'Molar mass'), g.molarMass * 1000, 'g/mol'),
    n(t('Özgül ağırlık G', 'Specific gravity G'), g.sg),
    v(t('Dinamik viskozite', 'Dynamic viscosity'), 'dynvisc', g.viscosity),
    if (g.k != null) n(t('Özgül ısı oranı k', 'Specific heat ratio k'), g.k!),
    if (doc.isCustom && doc.customMix != null) txt(t('Karışım (mol)', 'Mixture (mole)'), mixText(t, doc.customMix!)),
    if (doc.isCustom && doc.customAsUserGas.hasCritical) ...[
      v(t('Kritik sıcaklık Tc', 'Critical temperature Tc'), 'temperature', doc.customTc!),
      () {
        final (x, sym) = gasXlsxValue(d, 'pressure', doc.customPc!);
        return <Object?>[t('Kritik basınç Pc', 'Critical pressure Pc'), x, '$sym (a)'];
      }(),
      if (doc.customOmega != null) n(t('Asentrik faktör ω', 'Acentric factor ω'), doc.customOmega!),
    ],
    if (doc.isCustom && doc.customAsUserGas.hasSutherland) ...[
      v(t('Viskozite referans sıcaklığı', 'Viscosity reference temperature'), 'temperature', doc.customMuT!),
      n(t('Sutherland sabiti', 'Sutherland constant'), doc.customS!, 'K'),
    ],
    v(t('Akış sıcaklığı', 'Flow temperature'), 'temperature', i.tK, key: 'tK'),
    if (u != GasUnknown.inletPressure) v(t('Giriş basıncı P1', 'Inlet pressure P1'), 'pressure', doc.p1, key: 'p1', p: true),
    if (u != GasUnknown.outletPressure) v(t('Çıkış basıncı P2', 'Outlet pressure P2'), 'pressure', doc.p2, key: 'p2', p: true),
    if (u != GasUnknown.flow)
      doc.basis == 'mass'
          ? v(t('Kütlesel debi', 'Mass flow'), 'massflow', doc.m, key: 'm')
          : v(t('Standart debi', 'Standard flow'), 'stdflow', doc.q, key: 'q'),
    txt(t('Standart koşul', 'Standard condition'), std.label),
    if (u != GasUnknown.diameter) v(t('İç çap', 'Inside diameter'), 'diameter', doc.d, key: 'd'),
    if (u != GasUnknown.length) v(t('Uzunluk', 'Length'), 'length', doc.length, key: 'L'),
    v(t('Pürüzlülük', 'Roughness'), 'roughness', i.roughness, key: 'e'),
    v(t('Giriş kotu', 'Inlet elevation'), 'elevation', i.z1, key: 'z1'),
    v(t('Çıkış kotu', 'Outlet elevation'), 'elevation', i.z2, key: 'z2'),
    n(t('Bağlantı elemanları ΣK', 'Fittings ΣK'), i.kFittings),
    if (equationEmpirical(doc.equation)) n(t('Verim E', 'Efficiency E'), i.efficiency),
    if (doc.equation == GasEquation.aga) n(t('Sürükleme katsayısı Df', 'Drag factor Df'), i.dragFactor),
    if (i.fixedFriction != null) n(t('Sabit sürtünme katsayısı f', 'Fixed friction factor f'), i.fixedFriction!),
    txt(t('Z yöntemi', 'Z method'), docZMethodText(t, doc)),
    if (i.zMethod == ZMethod.fixed) n('Z', i.zFixed),
    if (i.restriction case final rs?) ...[
      txt(t('Kısılma türü', 'Restriction type'), restrictionKindName(t, rs.kind)),
      txt(t('Kısılma konumu', 'Restriction position'), restrictionPositionName(t, rs.position)),
      if (rs.isValve) ...[
        if (u != GasUnknown.restrictionSize) v(t('Vana katsayısı', 'Valve coefficient'), 'flowcoef', rs.kv, key: 'rsKv'),
        n('xT', rs.xT),
      ] else ...[
        if (u != GasUnknown.restrictionSize) v(t('Kısılma ağız çapı', 'Restriction bore'), 'diameter', rs.d, key: 'rsD'),
        n(t('Kısılma akış katsayısı Cd', 'Restriction discharge coefficient Cd'), rs.cd),
        txt(t('Yaklaşma hızı', 'Velocity of approach'), rs.approach ? t('hesaba katıldı', 'included') : t('ihmal edildi', 'neglected')),
      ],
    ],
    txt(t('Basınç referansı', 'Pressure reference'), pressureRefNote(d.pSettings, isTr: t.isTr)),
  ];

  final rs = r.restriction;
  final results = <List<Object?>>[
    head,
    if (!r.ok) ...[
      txt(t('Durum', 'Status'), errorText(t, r.error!)),
      if (r.massFlowMax.isFinite && r.massFlowMax > 0) v(t('En büyük debi', 'Maximum flow'), 'massflow', r.massFlowMax, key: 'm'),
    ] else ...[
      switch (u) {
        GasUnknown.outletPressure => v(unknownName(t, u), 'pressure', r.p2, key: 'p2', p: true),
        GasUnknown.inletPressure => v(unknownName(t, u), 'pressure', r.p1, key: 'p1', p: true),
        GasUnknown.flow => doc.basis == 'mass'
            ? v(unknownName(t, u), 'massflow', r.massFlow, key: 'm')
            : v(unknownName(t, u), 'stdflow', massToStdFlow(r.massFlow, g.molarMass, std), key: 'q'),
        GasUnknown.diameter => v(unknownName(t, u), 'diameter', r.d, key: 'd'),
        GasUnknown.length => v(unknownName(t, u), 'length', r.length, key: 'L'),
        GasUnknown.restrictionSize => doc.rsValve
            ? v(unknownName(t, u), 'flowcoef', solvedValue(r), key: 'rsKv')
            : v(unknownName(t, u, valve: false), 'diameter', solvedValue(r), key: 'rsD'),
      },
      v(t('Toplam basınç kaybı', 'Total pressure drop'), 'dp', r.dp),
      v(t('Sürtünme kaybı', 'Friction loss'), 'dp', r.dpFriction),
      v(t('Bağlantı kaybı', 'Fittings loss'), 'dp', r.dpFittings),
      v(t('Kot farkı etkisi', 'Elevation effect'), 'dp', r.dpElevation),
      v(t('Giriş basıncı', 'Inlet pressure'), 'pressure', r.p1, p: true),
      v(t('Çıkış basıncı', 'Outlet pressure'), 'pressure', r.p2, p: true),
      v(t('Ortalama basınç', 'Average pressure'), 'pressure', r.pAvg, p: true),
      n(t('Z (ortalama)', 'Z (average)'), r.zAvg),
      v(t('Kütlesel debi', 'Mass flow'), 'massflow', r.massFlow, key: 'm'),
      v(t('Standart debi', 'Standard flow'), 'stdflow', massToStdFlow(r.massFlow, g.molarMass, std), key: 'q'),
      v(t('Gerçek debi (giriş)', 'Actual flow (inlet)'), 'flow', r.qIn),
      v(t('Gerçek debi (çıkış)', 'Actual flow (outlet)'), 'flow', r.qOut),
      v(t('Giriş yoğunluğu', 'Inlet density'), 'density', r.rhoIn),
      v(t('Çıkış yoğunluğu', 'Outlet density'), 'density', r.rhoOut),
      v(t('Giriş hızı', 'Inlet velocity'), 'velocity', r.vIn),
      v(t('Çıkış hızı', 'Outlet velocity'), 'velocity', r.vOut),
      if (r.machOut.isFinite) n(t('Mach (giriş)', 'Mach (inlet)'), r.machIn),
      if (r.machOut.isFinite) n(t('Mach (çıkış)', 'Mach (outlet)'), r.machOut),
      if (r.sonicOut.isFinite) v(t('Ses hızı (çıkış)', 'Speed of sound (outlet)'), 'velocity', r.sonicOut),
      v(t('İzotermal ses hızı (çıkış)', 'Isothermal speed of sound (outlet)'), 'velocity', r.sonicIsoOut),
      n(t('Reynolds sayısı', 'Reynolds number'), r.re),
      n(t('Sürtünme katsayısı f (Darcy)', 'Friction factor f (Darcy)'), r.f),
      n(t('İletim faktörü F', 'Transmission factor F'), r.transmission),
      if (r.leFittings > 0) v(t('Bağlantı eşdeğer uzunluğu', 'Fittings equivalent length'), 'length', r.leFittings),
      if (r.lMax.isFinite && r.lMax > 0) v(t('Boğulmaya kadar en büyük uzunluk', 'Maximum length before choking'), 'length', r.lMax),
      if (r.massFlowMax.isFinite && r.massFlowMax > 0) v(t('Boğulma debisi', 'Choked mass flow'), 'massflow', r.massFlowMax),
      if (rs != null) ...[
        txt(t('Kısılma', 'Restriction'),
            rs.choked ? t('boğulmuş (kritik akış)', 'choked (critical flow)') : t('kritik altı', 'subcritical')),
        v(t('Boru girişi basıncı', 'Pipe inlet pressure'), 'pressure', r.pipeP1, p: true),
        v(t('Boru çıkışı basıncı', 'Pipe outlet pressure'), 'pressure', r.pipeP2, p: true),
        v(t('Kısılma basınç kaybı', 'Restriction pressure drop'), 'dp', r.dpRestriction),
        n(t('Kısılma basınç oranı', 'Restriction pressure ratio'), rs.ratio),
        n(t('Kritik basınç oranı', 'Critical pressure ratio'), rs.criticalRatio),
        v(t('Kısılma kritik debisi', 'Restriction critical flow'), 'massflow', rs.massFlowChoked, key: 'm'),
        if (rs.beta > 0) n(t('Çap oranı β = d/D', 'Diameter ratio β = d/D'), rs.beta),
        if (rs.spec.isValve) ...[
          n('x = Δp/P1', rs.x),
          n(t('Boğulma sınırı Fk·xT', 'Choked limit Fk·xT'), rs.xChoked),
          n(t('Genleşme katsayısı Y', 'Expansion factor Y'), rs.y),
        ],
      ],
    ],
  ];

  final warnings = gasWarningLines(t, r);
  final sheets = <XlsxSheet>[
    XlsxSheet(t('Girdiler', 'Inputs'), rows: inputs),
    XlsxSheet(t('Sonuçlar', 'Results'), rows: results),
    if (warnings.isNotEmpty)
      XlsxSheet(t('Uyarılar', 'Warnings'), rows: [
        [t('Uyarı', 'Warning')],
        for (final w in warnings) [w],
      ]),
  ];
  final cmp = d.compare;
  if (cmp != null) {
    final unitOf = switch (u) {
      GasUnknown.outletPressure || GasUnknown.inletPressure => gasXlsxValue(d, 'pressure', 1e5, key: u == GasUnknown.outletPressure ? 'p2' : 'p1', pressureRef: true).$2,
      GasUnknown.flow => doc.basis == 'mass' ? gasXlsxValue(d, 'massflow', 1, key: 'm').$2 : gasXlsxValue(d, 'stdflow', 1, key: 'q').$2,
      GasUnknown.diameter => gasXlsxValue(d, 'diameter', 1, key: 'd').$2,
      GasUnknown.length => gasXlsxValue(d, 'length', 1, key: 'L').$2,
      GasUnknown.restrictionSize =>
        doc.rsValve ? gasXlsxValue(d, 'flowcoef', 1, key: 'rsKv').$2 : gasXlsxValue(d, 'diameter', 1, key: 'rsD').$2,
    };
    double solvedDisplay(GasPipeResult x) => switch (u) {
          GasUnknown.outletPressure => gasXlsxValue(d, 'pressure', x.p2, key: 'p2', pressureRef: true).$1,
          GasUnknown.inletPressure => gasXlsxValue(d, 'pressure', x.p1, key: 'p1', pressureRef: true).$1,
          GasUnknown.flow => doc.basis == 'mass'
              ? gasXlsxValue(d, 'massflow', x.massFlow, key: 'm').$1
              : gasXlsxValue(d, 'stdflow', massToStdFlow(x.massFlow, g.molarMass, std), key: 'q').$1,
          GasUnknown.diameter => gasXlsxValue(d, 'diameter', x.d, key: 'd').$1,
          GasUnknown.length => gasXlsxValue(d, 'length', x.length, key: 'L').$1,
          GasUnknown.restrictionSize => doc.rsValve
              ? gasXlsxValue(d, 'flowcoef', solvedValue(x), key: 'rsKv').$1
              : gasXlsxValue(d, 'diameter', solvedValue(x), key: 'rsD').$1,
        };
    final selV = r.ok ? solvedValue(r) : double.nan;
    final vUnit = gasXlsxValue(d, 'velocity', 1).$2;
    sheets.add(XlsxSheet(t('Karşılaştırma', 'Comparison'), rows: [
      [
        t('Denklem', 'Equation'),
        '${unknownName(t, u, valve: doc.rsValve)} ($unitOf)',
        t('Fark (%)', 'Difference (%)'),
        '${t('Çıkış hızı', 'Outlet velocity')} ($vUnit)',
        'Re',
        t('Durum', 'Status'),
      ],
      for (final e in GasEquation.values)
        if (cmp[e] case final x?)
          x.ok
              ? [
                  equationName(t, e),
                  solvedDisplay(x),
                  selV.isFinite && selV != 0 ? (solvedValue(x) / selV - 1) * 100 : null,
                  gasXlsxValue(d, 'velocity', x.vOut).$1,
                  x.re,
                  equationOutOfScope(x)
                      ? t('kapsam dışı', 'out of scope')
                      : (x.warnings.isEmpty ? t('uygun', 'ok') : t('uyarı', 'warning')),
                ]
              : [equationName(t, e), null, null, null, null, errorText(t, x.error!).split(':').first],
    ]));
  }
  return sheets;
}

/// Asks for sections, builds the PDF and saves/shares it.
Future<void> exportGasPdf(BuildContext context, GasReportData d) async {
  final t = T.of(context);
  final sections = gasReportSections(t, d);
  final ids = await showReportOptions(context, sections);
  if (ids == null || !context.mounted) return;
  final kit = await PdfKit.load(t, settings: d.settings);
  final f = GasFmt(t, d);
  final r = d.result;
  final summary = <pw.Widget>[
    if (r.ok)
      kit.summaryBand([
        (unknownName(t, r.input.unknown, valve: d.doc.rsValve), f.solved(r)),
        ('Δp', f.q('dp', r.dp)),
        (t('Çıkış hızı', 'Outlet velocity'), f.q('velocity', r.vOut)),
      ]),
  ];
  final bytes = await kit.build(
    title: '${t('Gaz hattı', 'Gas line')} — ${equationName(t, d.input.equation)}',
    project: d.project,
    sections: sections,
    include: ids,
    summary: summary,
  );
  if (!context.mounted) return;
  await saveBytes(context, '${safeFileName(d.project, fallback: 'gas')}.pdf', bytes, 'application/pdf');
}

/// Tek boru modülü — iki dilli metinler ve dışa aktarma (PDF / CSV / pano).
///
/// Tüm metinler bağlamsız üretilir ([T] + [AppSettings]); UI ve rapor aynı metni kullanır.
library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/model.dart';
import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' show fromSi, unitSymbol;
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/pdf_kit.dart';
import '../../ui/unit_field.dart';
import '../../ui/xlsx_kit.dart';
import 'single_core.dart';
import 'single_model.dart';

/// Eksik alan adı.
String fieldName(T t, SingleField f) => switch (f) {
      SingleField.rho => t('yoğunluk', 'density'),
      SingleField.mu => t('viskozite', 'viscosity'),
      SingleField.d => t('iç çap', 'inner diameter'),
      SingleField.e => t('pürüzlülük', 'roughness'),
      SingleField.length => t('boru uzunluğu', 'pipe length'),
      SingleField.dz => t('kot farkı', 'elevation change'),
      SingleField.q => t('debi', 'flow rate'),
      SingleField.dp => t('basınç farkı', 'pressure difference'),
      SingleField.p1 => t('giriş basıncı', 'inlet pressure'),
      SingleField.p2 => t('çıkış basıncı', 'outlet pressure'),
      SingleField.hwC => t('Hazen-Williams C katsayısı', 'Hazen-Williams C factor'),
    };

String missingText(T t, List<SingleField> m) {
  final names = m.map((f) => fieldName(t, f)).join(', ');
  return t('Hesap için geçerli değer girin: $names.', 'Enter a valid value for: $names.');
}

String failureText(T t, SingleFailure f, SingleUnknown mode) => switch (f) {
      SingleFailure.invalidInput => t('Girdiler geçersiz (sıfır veya negatif değer var).',
          'Inputs are invalid (zero or negative values).'),
      SingleFailure.elevationExceedsDrop => t(
          'Kot farkı mevcut basınç farkının tamamını tüketiyor; bu yönde akış olmaz. Basınç farkını artırın ya da kot farkını azaltın.',
          'The elevation change uses up the whole pressure difference, so there is no flow in this direction. Increase the pressure difference or reduce the elevation change.'),
      SingleFailure.fixedLossesExceedDrop => t(
          'Kot farkı ve bağlantı elemanı kayıpları izin verilen kaybı aşıyor; boru için pay kalmıyor.',
          'Elevation and fitting losses already exceed the allowed drop; nothing is left for the pipe itself.'),
      SingleFailure.noSolution => mode == SingleUnknown.diameter
          ? t('0,01 mm – 100 m aralığında bu koşulları sağlayan çap yok.',
              'No diameter between 0.01 mm and 100 m meets these conditions.')
          : t('Makul aralıkta çözüm bulunamadı. Girdileri kontrol edin.',
              'No solution in a reasonable range. Check the inputs.'),
    };

String warningText(T t, AppSettings s, SingleWarning w, SingleResult r) {
  String v(double x) => fmtSi(t, s, 'velocity', x);
  return switch (w) {
    SingleWarning.transitionRegime => t(
        'Geçiş bölgesi (Re ${t.n(r.re, 0)}): sürtünme katsayısı laminer ve türbülanslı değerler arasında enterpolasyonla bulundu; sonuç belirsizdir.',
        'Transition zone (Re ${t.n(r.re, 0)}): the friction factor is interpolated between laminar and turbulent values, so the result is uncertain.'),
    SingleWarning.highVelocity => t(
        'Hız ${v(r.velocity)}, üst sınırın (${v(s.vMax)}) üstünde: aşınma, gürültü ve su darbesi riski.',
        'Velocity ${v(r.velocity)} is above the limit (${v(s.vMax)}): erosion, noise and water-hammer risk.'),
    SingleWarning.lowVelocity => t(
        'Hız ${v(r.velocity)}, alt sınırın (${v(s.vMin)}) altında: çökelme ve hava cebi riski.',
        'Velocity ${v(r.velocity)} is below the limit (${v(s.vMin)}): settling and air-pocket risk.'),
    SingleWarning.hwFluidNotWater => t(
        'Hazen-Williams yalnız suya yakın akışkanlar (yaklaşık 1 cSt) için geçerlidir; Darcy-Weisbach kullanın.',
        'Hazen-Williams is only valid for water-like fluids (about 1 cSt); use Darcy-Weisbach.'),
    SingleWarning.hwSmallDiameter => t('Hazen-Williams 50 mm altındaki çaplarda güvenilir değildir.',
        'Hazen-Williams is unreliable below 50 mm diameter.'),
    SingleWarning.hwHighVelocity => t('Hazen-Williams 3 m/s üstündeki hızlarda güvenilir değildir.',
        'Hazen-Williams is unreliable above 3 m/s.'),
    SingleWarning.hwNotTurbulent => t('Hazen-Williams laminer ve geçiş akışında geçersizdir.',
        'Hazen-Williams is not valid for laminar or transitional flow.'),
    SingleWarning.negativeOutletPressure => t(
        'Çıkış basıncı mutlak sıfırın altına düşüyor: bu debi bu giriş basıncıyla taşınamaz.',
        'Outlet pressure falls below absolute zero: this flow cannot be carried with this inlet pressure.'),
  };
}

/// Buhar basıncı kontrolü (UI düzeyi uyarı): çıkış mutlak basıncı buhar basıncının altındaysa.
String? cavitationText(T t, AppSettings s, SingleOutcome o) {
  final r = o.main, pv = o.vapourPressure;
  final p2 = r?.outletPressure;
  if (r == null || pv == null || p2 == null || p2 <= 0 || p2 >= pv) return null;
  return t(
      'Çıkış basıncı (${fmtPressure(t, s, p2)}) akışkanın buhar basıncının altında: buharlaşma / kavitasyon olur.',
      'Outlet pressure (${fmtPressure(t, s, p2)}) is below the vapour pressure: the liquid will flash / cavitate.');
}

/// Mutlak basıncı ayara göre (gösterge/mutlak) biçimler: `2,50 bar(g)`.
/// Çekirdek mutlak Pa taşır; yalnız gösterim referansı ayara bağlıdır (`pressure_ref.dart`).
String fmtPressure(T t, AppSettings s, double pAbs) => fmtSi(t, s, 'pressure', pAbs, pressureRef: true);

/// Kinematik viskozite ν = μ/ρ, m²/s (ρ ya da μ yok/geçersizse null).
double? kinematicViscosity(SingleState st) {
  final rho = st.rho, mu = st.mu;
  if (rho == null || mu == null || rho <= 0 || mu <= 0) return null;
  return mu / rho;
}

/// cSt = cP / ρ açıklama notu (viskozite girişinin yanında ve raporda).
String cStNote(T t) => t(
    'cSt = cP ÷ ρ: kinematik viskozite (cSt) = dinamik viskozite (cP) ÷ yoğunluk (g/cm³). '
        'Örnek: 50 cP ve 0,9 g/cm³ → 55,6 cSt. Hesap SI birimlerle yapılır: ν = μ/ρ (m²/s).',
    'cSt = cP ÷ ρ: kinematic viscosity (cSt) = dynamic viscosity (cP) ÷ density (g/cm³). '
        'Example: 50 cP and 0.9 g/cm³ → 55.6 cSt. The calculation runs in SI: ν = μ/ρ (m²/s).');

/// Girdi ya da sonuçta bir basınç gösteriliyor mu (gösterge/mutlak notu için).
bool pressureShown(SingleState st, SingleOutcome o) {
  if (o.ok && o.main?.outletPressure != null) return true;
  if (st.mode == SingleUnknown.pressureDrop) return st.p1Abs != null;
  return st.pMode == 'p12';
}

String methodName(T t, FrictionMethod m) =>
    m == FrictionMethod.darcyWeisbach ? 'Darcy-Weisbach' : 'Hazen-Williams';

String entranceName(T t, String id) => switch (id) {
      'sharp' => t('Keskin kenarlı giriş', 'Sharp-edged entrance'),
      'projecting' => t('İçeri taşan giriş', 'Projecting entrance'),
      'rounded' => t('Yuvarlatılmış giriş', 'Rounded entrance'),
      _ => t('Giriş kaybı yok', 'No entrance loss'),
    };

String modeLabel(T t, SingleUnknown m) => switch (m) {
      SingleUnknown.pressureDrop => t('Basınç kaybı', 'Pressure drop'),
      SingleUnknown.flow => t('Debi', 'Flow rate'),
      SingleUnknown.diameter => t('Asgari iç çap', 'Minimum inner diameter'),
      SingleUnknown.length => t('Azami uzunluk', 'Maximum length'),
    };

String _q(SingleUnknown m) => switch (m) {
      SingleUnknown.pressureDrop => 'dp',
      SingleUnknown.flow => 'flow',
      SingleUnknown.diameter => 'diameter',
      SingleUnknown.length => 'length',
    };

/// Çözülen değerin biçimli metni.
String solvedText(T t, AppSettings s, SingleResult r, {String? unit}) =>
    fmtSi(t, s, _q(r.unknown), solvedValue(r), unit: unit);

/// Girdi satırları (etiket, değer).
List<(String, String)> inputRows(T t, AppSettings s, SingleState st) {
  String f(String q, double? v) => v == null ? '–' : fmtSi(t, s, q, v);
  final m = st.mode;
  return [
    (t('Bilinmeyen', 'Unknown'), modeLabel(t, m)),
    (t('Yöntem', 'Method'), methodName(t, st.method)),
    if (st.method == FrictionMethod.hazenWilliams) ('C', t.n(st.hwC, 0)),
    (t('Akışkan', 'Fluid'),
        '${st.fluidName(t.isTr)}${st.fluidOverride ? t(' (elle)', ' (manual)') : ''} · ${f('temperature', celsiusToK(st.tempC))}'),
    (t('Yoğunluk', 'Density'), f('density', st.rho)),
    (t('Dinamik viskozite', 'Dynamic viscosity'), f('dynvisc', st.mu)),
    if (kinematicViscosity(st) != null)
      (t('Kinematik viskozite (μ/ρ)', 'Kinematic viscosity (μ/ρ)'), f('kinvisc', kinematicViscosity(st))),
    (t('Boru', 'Pipe'),
        st.materialId == null ? t('Özel', 'Custom') : '${st.materialName(t.isTr)} ${st.nominal ?? t('(özel çap)', '(custom bore)')}'),
    if (m != SingleUnknown.diameter) (t('İç çap', 'Inner diameter'), f('diameter', st.d)),
    (t('Pürüzlülük', 'Roughness'), f('roughness', st.e)),
    if (m != SingleUnknown.length) (t('Uzunluk', 'Length'), f('length', st.length)),
    (t('Kot farkı (çıkış − giriş)', 'Elevation change (outlet − inlet)'), f('elevation', st.dz)),
    if (m != SingleUnknown.flow) (t('Debi', 'Flow rate'), f('flow', st.q)),
    if (m != SingleUnknown.pressureDrop && st.pMode == 'dp') (t('Basınç farkı', 'Pressure difference'), f('dp', st.dp)),
    if ((m != SingleUnknown.pressureDrop && st.pMode == 'p12') || (m == SingleUnknown.pressureDrop && st.p1Abs != null))
      (t('Giriş basıncı', 'Inlet pressure'), st.p1Abs == null ? '–' : fmtPressure(t, s, st.p1Abs!)),
    if (m != SingleUnknown.pressureDrop && st.pMode == 'p12')
      (t('Çıkış basıncı', 'Outlet pressure'), st.p2Abs == null ? '–' : fmtPressure(t, s, st.p2Abs!)),
    (t('Giriş', 'Entrance'), entranceName(t, st.entrance)),
    (t('Çıkış kaybı', 'Exit loss'), st.exitLoss ? 'K = 1' : t('yok', 'none')),
  ];
}

/// Sonuç satırları (etiket, değer).
List<(String, String)> resultRows(T t, AppSettings s, SingleOutcome o) {
  final r = o.main!;
  return [
    (modeLabel(t, r.unknown), solvedText(t, s, r)),
    (t('Toplam basınç farkı', 'Total pressure difference'), fmtSi(t, s, 'dp', r.dpTotal)),
    (t('Toplam yük', 'Total head'), fmtSi(t, s, 'head', r.hTotal)),
    (t('Debi', 'Flow rate'), fmtSi(t, s, 'flow', r.flow)),
    (t('Kütlesel debi', 'Mass flow'), fmtSi(t, s, 'massflow', r.massFlow)),
    (t('İç çap', 'Inner diameter'), fmtSi(t, s, 'diameter', r.diameter)),
    (t('Uzunluk', 'Length'), fmtSi(t, s, 'length', r.length)),
    (t('Hız', 'Velocity'), fmtSi(t, s, 'velocity', r.velocity)),
    ('Reynolds', '${t.n(r.re, 0)} · ${regimeName(t, r.regime)}'),
    (t('Sürtünme katsayısı f (Darcy)', 'Friction factor f (Darcy)'), r.f.toStringAsFixed(5)),
    (t('Bağıl pürüzlülük ε/D', 'Relative roughness ε/D'), r.relRoughness.toStringAsExponential(3)),
    (t('Sürtünme eğimi', 'Friction gradient'), '${fmtNum(t, r.gradient, 3)} m/100 m'),
    ('ΣK', t.n(r.sumK, 3)),
    (t('Eşdeğer uzunluk (ΣK·D/f)', 'Equivalent length (ΣK·D/f)'), fmtSi(t, s, 'length', r.equivalentLength)),
    if (r.outletPressure != null) (t('Çıkış basıncı', 'Outlet pressure'), fmtPressure(t, s, r.outletPressure!)),
    (t('Borudaki akışkan hacmi', 'Fluid volume in pipe'), fmtSi(t, s, 'volume', r.volume)),
    (t('Borudaki akışkan kütlesi', 'Fluid mass in pipe'), fmtSi(t, s, 'mass', r.fluidMass)),
  ];
}

String regimeName(T t, FlowRegime r) => switch (r) {
      FlowRegime.none => t('akış yok', 'no flow'),
      FlowRegime.laminar => t('laminer', 'laminar'),
      FlowRegime.transition => t('geçiş', 'transition'),
      FlowRegime.turbulent => t('türbülanslı', 'turbulent'),
    };

/// Kayıp kırılımı satırları: (ad, Pa, m, %).
List<(String, double, double, double)> breakdownRows(T t, SingleResult r) {
  final tot = r.hFriction + r.hFittings + (r.dz > 0 ? r.dz : 0);
  double pc(double h) => tot > 0 ? h / tot * 100 : 0;
  return [
    (t('Boru sürtünmesi', 'Pipe friction'), r.dpFriction, r.hFriction, pc(r.hFriction)),
    (t('Bağlantı elemanları', 'Fittings'), r.dpFittings, r.hFittings, pc(r.hFittings)),
    (t('Kot farkı', 'Elevation'), r.dpElevation, r.dz, pc(r.dz > 0 ? r.dz : 0)),
  ];
}

/// Su darbesi tahmini (tam ani kapanma, Δv = v).
WaterHammer hammerOf(SingleState st, SingleResult r) {
  final a = estimateWaveSpeed(st, r.rho, r.diameter);
  return joukowsky(rho: r.rho, deltaV: st.hammerDv ?? r.velocity, a: a, length: r.length);
}

/// Tüm uyarı metinleri (çekirdek + kavitasyon).
List<String> allWarnings(T t, AppSettings s, SingleOutcome o) {
  final r = o.main;
  if (r == null) return const [];
  return [
    for (final w in r.warnings) warningText(t, s, w, r),
    ?cavitationText(t, s, o),
  ];
}

/// Panoya kopyalanacak düz metin özeti.
String plainSummary(T t, AppSettings s, Project p, SingleState st, SingleOutcome o) {
  final b = StringBuffer()
    ..writeln('${p.name} — ${t('Tek boru (sıvı)', 'Single pipe (liquid)')}')
    ..writeln();
  for (final (k, v) in inputRows(t, s, st)) {
    b.writeln('$k: $v');
  }
  b.writeln();
  if (o.ok) {
    for (final (k, v) in resultRows(t, s, o)) {
      b.writeln('$k: $v');
    }
    for (final w in allWarnings(t, s, o)) {
      b.writeln('! $w');
    }
  } else {
    b.writeln(o.missing.isNotEmpty
        ? missingText(t, o.missing)
        : failureText(t, o.main?.failure ?? SingleFailure.noSolution, st.mode));
  }
  if (pressureShown(st, o)) {
    b
      ..writeln()
      ..writeln(pressureRefNote(s, isTr: t.isTr));
  }
  return b.toString().trimRight();
}

/// CSV satırları (Bölüm, Büyüklük, Değer).
String csvOf(T t, AppSettings s, Project p, SingleState st, SingleOutcome o) {
  final rows = <List<Object?>>[
    [t('Bölüm', 'Section'), t('Büyüklük', 'Item'), t('Değer', 'Value')],
    for (final (k, v) in inputRows(t, s, st)) [t('Girdi', 'Input'), k, v],
    if (o.ok) ...[
      for (final (k, v) in resultRows(t, s, o)) [t('Sonuç', 'Result'), k, v],
      for (final (n, pa, h, pc) in breakdownRows(t, o.main!))
        [t('Kırılım', 'Breakdown'), n, '${fmtSi(t, s, 'dp', pa)} · ${fmtSi(t, s, 'head', h)} · %${t.n(pc, 1)}'],
      for (var i = 0; i < st.fittings.length; i++)
        [
          t('Bağlantı', 'Fitting'),
          st.fittings[i].label(t.isTr),
          '${st.fittings[i].qty} × K ${t.n(i < o.fittingK.length ? o.fittingK[i] : st.fittings[i].k, 3)}'
        ],
      for (final w in allWarnings(t, s, o)) [t('Uyarı', 'Warning'), '', w],
    ],
    if (pressureShown(st, o)) [t('Not', 'Note'), t('Basınç referansı', 'Pressure reference'), pressureRefNote(s, isTr: t.isTr)],
    [t('Not', 'Note'), t('Viskozite', 'Viscosity'), cStNote(t)],
  ];
  return toCsv(rows, sep: csvSeparator(t));
}

/// CSV indir.
Future<void> exportCsv(BuildContext context, Project p, SingleState st, SingleOutcome o) {
  final t = T.of(context);
  final s = settingsOf(context);
  return saveText(context, '${safeFileName(p.name)}.csv', csvOf(t, s, p, st, o));
}

/// PDF rapor bölümleri (bölüm seçim sayfası ve [buildSinglePdf] ortak kullanır).
List<ReportSection> singleReportSections(T t, AppSettings s, SingleState st, SingleOutcome o) {
  final r = o.main;
  final ok = o.ok && r != null;
  return <ReportSection>[
    ReportSection(
      id: 'single.inputs',
      title: t('Girdiler', 'Inputs'),
      build: (k) => [
        k.kvTable(inputRows(t, s, st)),
        if (pressureShown(st, o)) k.note(pressureRefNote(s, isTr: t.isTr)),
        k.note(cStNote(t)),
      ],
    ),
    if (ok)
      ReportSection(
        id: 'single.results',
        title: t('Sonuçlar', 'Results'),
        build: (k) => [k.kvTable(resultRows(t, s, o))],
      ),
    if (ok)
      ReportSection(
        id: 'single.breakdown',
        title: t('Kayıp kırılımı', 'Loss breakdown'),
        build: (k) => [
          k.dataTable(
            headers: [t('Kalem', 'Item'), 'Δp', t('Yük', 'Head'), '%'],
            numeric: {1, 2, 3},
            rows: [
              for (final (n, pa, h, pc) in breakdownRows(t, r))
                [n, fmtSi(t, s, 'dp', pa), fmtSi(t, s, 'head', h), t.n(pc, 1)],
            ],
          ),
        ],
      ),
    if (st.fittings.isNotEmpty || st.entrance != 'none' || st.exitLoss)
      ReportSection(
        id: 'single.fittings',
        title: t('Bağlantı elemanları', 'Fittings'),
        build: (k) => [
          k.dataTable(
            headers: [t('Eleman', 'Item'), t('Adet', 'Qty'), 'K', 'K × n'],
            numeric: {1, 2, 3},
            flex: {0: 5, 1: 1, 2: 1.5, 3: 1.5},
            rows: [
              for (var i = 0; i < st.fittings.length; i++)
                () {
                  final kk = i < o.fittingK.length ? o.fittingK[i] : st.fittings[i].k;
                  return [st.fittings[i].label(t.isTr), '${st.fittings[i].qty}', t.n(kk, 3), t.n(kk * st.fittings[i].qty, 3)];
                }(),
              if (st.entrance != 'none') [entranceName(t, st.entrance), '1', t.n(st.kEntrance, 3), t.n(st.kEntrance, 3)],
              if (st.exitLoss) [t('Çıkış kaybı', 'Exit loss'), '1', t.n(exitK, 3), t.n(exitK, 3)],
            ],
          ),
        ],
      ),
    if (ok && o.solution?.alt != null && o.solution!.alt!.ok)
      ReportSection(
        id: 'single.compare',
        title: t('Yöntem karşılaştırması', 'Method comparison'),
        build: (k) {
          final a = o.solution!.alt!;
          return [
            k.kvTable([
              (methodName(t, r.method), solvedText(t, s, r)),
              (methodName(t, a.method), solvedText(t, s, a)),
              (t('Fark', 'Difference'), '%${t.n(o.solution!.altDiffPercent ?? 0, 1)}'),
            ]),
          ];
        },
      ),
    if (ok && o.suggested != null)
      ReportSection(
        id: 'single.size',
        title: t('Önerilen katalog ölçüsü', 'Suggested catalogue size'),
        build: (k) => [
          k.kvTable([
            (t('Hesaplanan asgari iç çap', 'Calculated minimum bore'), fmtSi(t, s, 'diameter', r.diameter)),
            (t('Önerilen ölçü', 'Suggested size'),
                '${st.materialName(t.isTr)} ${o.suggested!.label} (${fmtSi(t, s, 'diameter', o.suggested!.idMm / 1000)})'),
            if (o.suggestedResult?.ok ?? false)
              (t('Bu ölçüde basınç farkı', 'Pressure difference at this size'),
                  fmtSi(t, s, 'dp', o.suggestedResult!.dpTotal)),
          ]),
        ],
      ),
    if (ok && r.velocity > 0)
      ReportSection(
        id: 'single.hammer',
        title: t('Su darbesi tahmini', 'Water-hammer estimate'),
        defaultOn: false,
        build: (k) {
          final h = hammerOf(st, r);
          return [
            k.kvTable([
              (t('Dalga hızı a', 'Wave speed a'), fmtSi(t, s, 'velocity', h.waveSpeed)),
              (t('Ani kapanmada basınç artışı', 'Pressure rise, sudden closure'), fmtSi(t, s, 'dp', h.dp)),
              (t('Kritik kapanma süresi 2L/a', 'Critical closure time 2L/a'), fmtSi(t, s, 'time', h.tCritical)),
            ]),
            k.note(t('Joukowsky (Δp = ρ·a·Δv), tam ve ani kapanma varsayımı. Tahmindir; ayrıntılı geçici rejim analizinin yerine geçmez.',
                'Joukowsky (Δp = ρ·a·Δv), assuming full, sudden closure. An estimate only; not a substitute for a transient analysis.')),
          ];
        },
      ),
    if (ok)
      ReportSection(
        id: 'single.warnings',
        title: t('Uyarılar', 'Warnings'),
        showTitle: false,
        build: (k) => [k.warningBox(allWarnings(t, s, o))],
      ),
    ReportSection(
      id: 'single.method',
      title: t('Yöntem', 'Method'),
      build: (k) => [
        k.note(t(
            'Darcy-Weisbach: hf = f·(L/D)·v²/2g; f laminer akışta 64/Re, Re ≥ 4000 için Colebrook, arada doğrusal geçiş. '
                'Hazen-Williams (SI): hf = 10,67·L·Q^1,852 / (C^1,852·D^4,8704). Yerel kayıplar hm = ΣK·v²/2g. '
                'Enerji denklemi: p1 − p2 = ρ·g·(hf + hm + z2 − z1).',
            'Darcy-Weisbach: hf = f·(L/D)·v²/2g; f = 64/Re for laminar flow, Colebrook for Re ≥ 4000, linear in between. '
                'Hazen-Williams (SI): hf = 10.67·L·Q^1.852 / (C^1.852·D^4.8704). Minor losses hm = ΣK·v²/2g. '
                'Energy equation: p1 − p2 = ρ·g·(hf + hm + z2 − z1).')),
        k.note(cStNote(t)),
        if (pressureShown(st, o)) k.note(pressureRefNote(s, isTr: t.isTr)),
      ],
    ),
  ];
}

/// Raporun PDF baytları. Kâğıt boyu (A4 / Letter), yazı ölçeği, firma, hazırlayan ve logo
/// `PdfKit` üzerinden ayarlardan ([s]) uygulanır; [include] null ise ayarın varsayılan bölümleri.
Future<Uint8List> buildSinglePdf(T t, AppSettings s, Project p, SingleState st, SingleOutcome o,
    {Set<String>? include}) async {
  final r = o.main;
  final ok = o.ok && r != null;
  final sections = singleReportSections(t, s, st, o);
  final kit = await PdfKit.load(t, settings: s);
  final summary = <pw.Widget>[
    if (ok)
      kit.summaryBand([
        (modeLabel(t, r.unknown), solvedText(t, s, r)),
        (t('Hız', 'Velocity'), fmtSi(t, s, 'velocity', r.velocity)),
        ('Re', t.n(r.re, 0)),
      ])
    else
      kit.warningBox([
        o.missing.isNotEmpty
            ? missingText(t, o.missing)
            : failureText(t, r?.failure ?? SingleFailure.noSolution, st.mode)
      ], title: t('Hesap yapılamadı', 'Not calculated')),
  ];
  return kit.build(
    title: t('Tek boru hesabı', 'Single pipe calculation'),
    project: p.name,
    sections: sections,
    include: include,
    summary: summary,
  );
}

/// PDF raporu (bölüm seçimli).
Future<void> exportPdf(BuildContext context, Project p, SingleState st, SingleOutcome o) async {
  final t = T.of(context);
  final s = settingsOf(context);
  final chosen = await showReportOptions(context, singleReportSections(t, s, st, o));
  if (chosen == null || !context.mounted) return;
  final bytes = await buildSinglePdf(t, s, p, st, o, include: chosen);
  if (!context.mounted) return;
  await saveBytes(context, '${safeFileName(p.name)}.pdf', bytes, 'application/pdf');
}

// ---------------------------------------------------------------------------- xlsx

/// xlsx sayfaları: girdi, sonuç, kırılım, bağlantı elemanları, uyarılar, notlar.
/// Sayılar **sayı hücresidir** (kullanıcının birim ayarında), birim ayrı sütundadır;
/// basınçlar gösterge/mutlak ayarına göre verilir ve birimi `bar(g)` / `bar(a)` gibi yazılır.
List<XlsxSheet> singleXlsxSheets(T t, AppSettings s, Project p, SingleState st, SingleOutcome o) {
  String sym(String q, {bool pRef = false}) {
    final u = unitSymbol(q, s.unitFor(q));
    return pRef && q == 'pressure' ? pressureUnitLabel(u, s) : u;
  }

  /// [etiket, sayı, birim] satırı; SI [si] kullanıcının birimine çevrilir.
  List<Object?> qrow(String label, String q, double? si, {bool pRef = false}) {
    if (si == null || !si.isFinite) return [label, null, sym(q, pRef: pRef)];
    final shown = pRef && q == 'pressure' ? toDisplayPa(si, s) : si;
    return [label, fromSi(q, s.unitFor(q), shown), sym(q, pRef: pRef)];
  }

  List<Object?> txt(String label, String v) => [label, v, ''];

  final m = st.mode;
  final nu = kinematicViscosity(st);
  final head = [t('Büyüklük', 'Item'), t('Değer', 'Value'), t('Birim', 'Unit')];
  final inputs = <List<Object?>>[
    head,
    txt(t('Bilinmeyen', 'Unknown'), modeLabel(t, m)),
    txt(t('Yöntem', 'Method'), methodName(t, st.method)),
    if (st.method == FrictionMethod.hazenWilliams) ['C', st.hwC, ''],
    txt(t('Akışkan', 'Fluid'), '${st.fluidName(t.isTr)}${st.fluidOverride ? t(' (elle)', ' (manual)') : ''}'),
    qrow(t('Sıcaklık', 'Temperature'), 'temperature', celsiusToK(st.tempC)),
    qrow(t('Yoğunluk', 'Density'), 'density', st.rho),
    qrow(t('Dinamik viskozite', 'Dynamic viscosity'), 'dynvisc', st.mu),
    if (nu != null) qrow(t('Kinematik viskozite (μ/ρ)', 'Kinematic viscosity (μ/ρ)'), 'kinvisc', nu),
    txt(
        t('Boru', 'Pipe'),
        st.materialId == null
            ? t('Özel', 'Custom')
            : '${st.materialName(t.isTr)} ${st.nominal ?? t('(özel çap)', '(custom bore)')}'),
    if (m != SingleUnknown.diameter) qrow(t('İç çap', 'Inner diameter'), 'diameter', st.d),
    qrow(t('Pürüzlülük', 'Roughness'), 'roughness', st.e),
    if (m != SingleUnknown.length) qrow(t('Uzunluk', 'Length'), 'length', st.length),
    qrow(t('Kot farkı (çıkış − giriş)', 'Elevation change (outlet − inlet)'), 'elevation', st.dz),
    if (m != SingleUnknown.flow) qrow(t('Debi', 'Flow rate'), 'flow', st.q),
    if (m != SingleUnknown.pressureDrop && st.pMode == 'dp') qrow(t('Basınç farkı', 'Pressure difference'), 'dp', st.dp),
    if ((m != SingleUnknown.pressureDrop && st.pMode == 'p12') || (m == SingleUnknown.pressureDrop && st.p1Abs != null))
      qrow(t('Giriş basıncı', 'Inlet pressure'), 'pressure', st.p1Abs, pRef: true),
    if (m != SingleUnknown.pressureDrop && st.pMode == 'p12')
      qrow(t('Çıkış basıncı', 'Outlet pressure'), 'pressure', st.p2Abs, pRef: true),
    txt(t('Giriş', 'Entrance'), entranceName(t, st.entrance)),
    txt(t('Çıkış kaybı', 'Exit loss'), st.exitLoss ? 'K = 1' : t('yok', 'none')),
  ];

  final sheets = <XlsxSheet>[XlsxSheet(t('Girdiler', 'Inputs'), rows: inputs)];
  final r = o.main;
  if (o.ok && r != null) {
    sheets.add(XlsxSheet(t('Sonuçlar', 'Results'), rows: [
      head,
      qrow(modeLabel(t, r.unknown), _q(r.unknown), solvedValue(r)),
      qrow(t('Toplam basınç farkı', 'Total pressure difference'), 'dp', r.dpTotal),
      qrow(t('Toplam yük', 'Total head'), 'head', r.hTotal),
      qrow(t('Debi', 'Flow rate'), 'flow', r.flow),
      qrow(t('Kütlesel debi', 'Mass flow'), 'massflow', r.massFlow),
      qrow(t('İç çap', 'Inner diameter'), 'diameter', r.diameter),
      qrow(t('Uzunluk', 'Length'), 'length', r.length),
      qrow(t('Hız', 'Velocity'), 'velocity', r.velocity),
      ['Reynolds', r.re, ''],
      txt(t('Akış rejimi', 'Flow regime'), regimeName(t, r.regime)),
      [t('Sürtünme katsayısı f (Darcy)', 'Friction factor f (Darcy)'), r.f, ''],
      [t('Bağıl pürüzlülük ε/D', 'Relative roughness ε/D'), r.relRoughness, ''],
      [t('Sürtünme eğimi', 'Friction gradient'), r.gradient, 'm/100 m'],
      ['ΣK', r.sumK, ''],
      qrow(t('Eşdeğer uzunluk (ΣK·D/f)', 'Equivalent length (ΣK·D/f)'), 'length', r.equivalentLength),
      if (r.outletPressure != null)
        qrow(t('Çıkış basıncı', 'Outlet pressure'), 'pressure', r.outletPressure, pRef: true),
      qrow(t('Borudaki akışkan hacmi', 'Fluid volume in pipe'), 'volume', r.volume),
      qrow(t('Borudaki akışkan kütlesi', 'Fluid mass in pipe'), 'mass', r.fluidMass),
    ]));
    sheets.add(XlsxSheet(t('Kırılım', 'Breakdown'), rows: [
      [
        t('Kalem', 'Item'),
        'Δp (${sym('dp')})',
        '${t('Yük', 'Head')} (${sym('head')})',
        '%',
      ],
      for (final (n, pa, h, pc) in breakdownRows(t, r))
        [n, fromSi('dp', s.unitFor('dp'), pa), fromSi('head', s.unitFor('head'), h), pc],
    ]));
    final fitRows = <List<Object?>>[
      for (var i = 0; i < st.fittings.length; i++)
        () {
          final kk = i < o.fittingK.length ? o.fittingK[i] : st.fittings[i].k;
          return <Object?>[st.fittings[i].label(t.isTr), st.fittings[i].qty, kk, kk * st.fittings[i].qty];
        }(),
      if (st.entrance != 'none') [entranceName(t, st.entrance), 1, st.kEntrance, st.kEntrance],
      if (st.exitLoss) [t('Çıkış kaybı', 'Exit loss'), 1, exitK, exitK],
    ];
    if (fitRows.isNotEmpty) {
      sheets.add(XlsxSheet(t('Elemanlar', 'Fittings'), rows: [
        [t('Eleman', 'Item'), t('Adet', 'Qty'), 'K', 'K × n'],
        ...fitRows,
      ]));
    }
    final warns = allWarnings(t, s, o);
    if (warns.isNotEmpty) {
      sheets.add(XlsxSheet(t('Uyarılar', 'Warnings'), rows: [
        [t('Uyarı', 'Warning')],
        for (final w in warns) [w],
      ]));
    }
  } else {
    sheets.add(XlsxSheet(t('Sonuçlar', 'Results'), rows: [
      [t('Durum', 'Status')],
      [
        o.missing.isNotEmpty
            ? missingText(t, o.missing)
            : failureText(t, o.main?.failure ?? SingleFailure.noSolution, st.mode)
      ],
    ]));
  }
  sheets.add(XlsxSheet(t('Notlar', 'Notes'), header: false, rows: [
    [p.name],
    if (pressureShown(st, o)) [pressureRefNote(s, isTr: t.isTr)],
    [cStNote(t)],
  ]));
  return sheets;
}

/// xlsx indir.
Future<void> exportXlsx(BuildContext context, Project p, SingleState st, SingleOutcome o) {
  final t = T.of(context);
  final s = settingsOf(context);
  return saveXlsx(context, safeFileName(p.name), singleXlsxSheets(t, s, p, st, o));
}

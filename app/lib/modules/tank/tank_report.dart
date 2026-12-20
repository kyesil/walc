import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/model.dart';
import '../../core/settings.dart';
import '../../core/units.dart' as units;
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/pdf_kit.dart';
import '../../ui/unit_field.dart';
import '../../ui/xlsx_kit.dart';
import '../channel/channel_report.dart' show KRow, paintToPng;
import '../channel/k_widgets.dart' show fmtDuration;
import '../channel/plot_painter.dart';
import 'tank_core.dart';
import 'tank_data.dart';
import 'tank_painters.dart';
import 'tank_state.dart';

String shapeName(T t, String id) => switch (id) {
  'rect' => t('Dikdörtgen', 'Rectangular'),
  'vcyl' => t('Dik silindir', 'Vertical cylinder'),
  'hcyl' => t('Yatay silindir', 'Horizontal cylinder'),
  'sphere' => t('Küre', 'Sphere'),
  'frustum' => t('Kesik koni', 'Frustum'),
  'cone' => t('Koni', 'Cone'),
  'hopper' => t('Hazne', 'Hopper'),
  _ => t('Piramit', 'Pyramid'),
};

String drainWarningText(
  T t,
  DrainWarning w, {
  double? eq,
  AppSettings? st,
}) => switch (w) {
  DrainWarning.lowLevelVortex => t(
    'Son seviye çıkış ölçüsünün 2 katından az: girdap ve hava emme başlar, son bölümün süresi yaklaşıktır.',
    'Final level is below 2 × outlet size: vortex and air entrainment start; the last part is approximate.',
  ),
  DrainWarning.largeOutlet => t(
    'Çıkış, sıvı yüzeyine göre büyük (> %5): Torricelli varsayımı zayıflar, süre kısa tahmin edilebilir.',
    'Outlet is large relative to the liquid surface (> 5 %): Torricelli assumption weakens.',
  ),
  DrainWarning.cannotReachEnd => t(
    'Giriş ve çıkış debileri ${eq == null ? '' : '${st == null ? t.n(eq, 3) : fmtSi(t, st, 'level', eq)} '}seviyesinde dengeleniyor: son seviyeye ulaşılamaz.',
    'Inflow and outflow balance at ${eq == null ? 'an intermediate level' : (st == null ? t.n(eq, 3) : fmtSi(t, st, 'level', eq))}: the final level is never reached.',
  ),
  DrainWarning.noDrain => t(
    'Giriş debisi çıkış debisinden büyük/eşit: seviye bu yönde değişmez.',
    'Inflow is not compatible with this direction: the level does not move that way.',
  ),
};

String tankIssueText(T t, TankIssue i) => switch (i) {
  TankIssue.invalidTank => t(
    'Tank ölçülerini pozitif girin.',
    'Enter positive tank dimensions.',
  ),
  TankIssue.invalidOutlet => t(
    'Çıkış ölçüsü ve Cd (0–1) girin.',
    'Enter outlet size and Cd (0–1).',
  ),
  TankIssue.badLevels => t(
    'Boşaltmada son seviye başlangıçtan düşük; doldurmada yüksek ve giriş debisi pozitif olmalı.',
    'For draining the final level must be below the start; for filling above it with a positive inflow.',
  ),
  TankIssue.levelAboveTop => t(
    'Sıvı seviyesi tank yüksekliğini aşıyor.',
    'Liquid level exceeds the tank height.',
  ),
};

/// Tank ölçü girdileri metni.
List<(String, String)> tankInputs(T t, AppSettings st, TankState s) {
  String q(String qty, double v) => fmtSi(t, st, qty, v);
  final g = s.geometry;
  return [
    (t('Şekil', 'Shape'), shapeName(t, s.shape)),
    for (final (k, v) in switch (g.shape) {
      TankShape.rectangular => [
        (t('Uzunluk', 'Length'), g.length),
        (t('Genişlik', 'Width'), g.width),
        (t('Yükseklik', 'Height'), g.height),
      ],
      TankShape.verticalCylinder => [
        (t('Çap', 'Diameter'), g.diameter),
        (t('Yükseklik', 'Height'), g.height),
      ],
      TankShape.horizontalCylinder => [
        (t('Çap', 'Diameter'), g.diameter),
        (t('Uzunluk', 'Length'), g.length),
      ],
      TankShape.sphere => [(t('Çap', 'Diameter'), g.diameter)],
      TankShape.frustum => [
        (t('Üst çap', 'Top diameter'), g.diameter),
        (t('Alt çap', 'Bottom diameter'), g.bottomDiameter),
        (t('Yükseklik', 'Height'), g.height),
      ],
      TankShape.cone => [
        (t('Üst çap', 'Top diameter'), g.diameter),
        (t('Yükseklik', 'Height'), g.height),
      ],
      TankShape.hopper => [
        (t('Üst uzunluk', 'Top length'), g.length),
        (t('Üst genişlik', 'Top width'), g.width),
        (t('Alt uzunluk', 'Bottom length'), g.bottomLength),
        (t('Alt genişlik', 'Bottom width'), g.bottomWidth),
        (t('Yükseklik', 'Height'), g.height),
      ],
      TankShape.pyramid => [
        (t('Üst uzunluk', 'Top length'), g.length),
        (t('Üst genişlik', 'Top width'), g.width),
        (t('Yükseklik', 'Height'), g.height),
      ],
    })
      (k, q('length', v)),
    (t('Sıvı seviyesi', 'Liquid level'), q('level', s.levelClamped)),
  ];
}

List<KRow> volumeRows(T t, TankVolumeResult r) => [
  KRow('vl', t('Sıvı hacmi', 'Liquid volume'), 'volume', r.liquidVolume),
  KRow(
    'fill',
    t('Doluluk (hacimce)', 'Fill (by volume)'),
    'fraction',
    r.fillRatio,
  ),
  KRow(
    'cap',
    t('İç hacim (kapasite)', 'Internal volume (capacity)'),
    'volume',
    r.capacity,
  ),
  KRow(
    'ukgal',
    t('Sıvı hacmi (UK galon)', 'Liquid volume (UK gal)'),
    '',
    r.liquidUkGallons,
    unitText: 'gal UK',
    digits: 1,
  ),
  KRow(
    'usgal',
    t('Sıvı hacmi (US galon)', 'Liquid volume (US gal)'),
    '',
    r.liquidUsGallons,
    unitText: 'gal US',
    digits: 1,
  ),
  KRow('ml', t('Sıvı ağırlığı', 'Liquid weight'), 'mass', r.liquidMass),
  KRow(
    'vs',
    t('Tank malzeme hacmi', 'Shell material volume'),
    'volume',
    r.shellVolume,
  ),
  KRow('ms', t('Tank ağırlığı', 'Tank weight'), 'mass', r.shellMass),
  KRow('mt', t('Toplam ağırlık', 'Total weight'), 'mass', r.totalMass),
  KRow('as', t('İç yüzey alanı', 'Inner surface area'), 'area', r.innerSurface),
];

List<KRow> thermalRows(T t, TankState s, ThermalResult r) => [
  KRow(
    'dvl',
    t('Sıvı hacim artışı', 'Liquid volume increase'),
    'volume',
    r.liquidExpansion,
  ),
  KRow(
    'dvs',
    t('Tank iç hacim artışı (3αVΔT)', 'Tank volume increase (3αVΔT)'),
    'volume',
    r.shellGrowth,
  ),
  KRow(
    'net',
    t('Net genleşme (taşan hacim)', 'Net expansion (displaced volume)'),
    'volume',
    r.net,
  ),
  KRow(
    'free',
    t('Sıvı üstündeki boş hacim', 'Free space above liquid'),
    'volume',
    r.freeSpace,
  ),
  KRow(
    'dh',
    t('Yükseklik uzaması', 'Height growth'),
    'thickness',
    r.heightGrowth,
  ),
  KRow(
    'dd',
    t('Çap / uzunluk uzaması', 'Diameter / length growth'),
    'thickness',
    r.sizeGrowth,
  ),
  if (s.isWater)
    KRow('r1', t('Su yoğunluğu T1', 'Water density T1'), 'density', r.rho1),
  if (s.isWater)
    KRow('r2', t('Su yoğunluğu T2', 'Water density T2'), 'density', r.rho2),
];

/// Rapor verisi.
class TankReport {
  TankReport({
    required this.title,
    required this.inputs,
    required this.results,
    this.warnings = const [],
    this.tableTitle = '',
    this.tableHeader = const [],
    this.table = const [],
    this.notes = const [],
    this.curve = const [],
    this.resultRows = const [],
    this.xlsxTableHeader = const [],
    this.xlsxTable = const [],
    required this.state,
  });

  final String title, tableTitle;
  final List<(String, String)> inputs, results;
  final List<String> warnings, notes, tableHeader;
  final List<List<String>> table;
  final List<({double time, double level})> curve;
  final TankState state;

  /// Sayısal sonuç satırları (xlsx için); [results] metin karşılığıdır.
  final List<KRow> resultRows;

  /// xlsx tablosu: başlık (birimli) ve sayı hücreli satırlar (gösterim biriminde, yuvarlanmamış).
  final List<String> xlsxTableHeader;
  final List<List<Object?>> xlsxTable;

  String toText() {
    final b = StringBuffer('$title\n');
    for (final (k, v) in inputs) {
      b.writeln('$k: $v');
    }
    b.writeln('—');
    for (final (k, v) in results) {
      b.writeln('$k: $v');
    }
    for (final w in warnings) {
      b.writeln('! $w');
    }
    return b.toString().trim();
  }

  String toCsvText(T t) => toCsv([
    [title],
    for (final (k, v) in inputs) [k, v],
    [],
    for (final (k, v) in results) [k, v],
    for (final w in warnings) [t('Uyarı', 'Warning'), w],
    if (table.isNotEmpty) ...[
      [],
      [tableTitle],
      tableHeader,
      ...table,
    ],
  ], sep: csvSeparator(t));

  /// xlsx sayfaları: "Sonuçlar" (girdi, sonuç, uyarı; sayılar gösterim biriminde sayı hücresi)
  /// ve varsa tablo sayfası (kalibrasyon / seviye adımları).
  List<XlsxSheet> toXlsxSheets(T t, AppSettings st) {
    final rows = <List<Object?>>[
      [t('Parametre', 'Parameter'), t('Değer', 'Value'), t('Birim', 'Unit')],
      [t('Rapor', 'Report'), title, ''],
      [],
      [t('Girdiler', 'Inputs')],
      for (final (k, v) in inputs) [k, v, ''],
      [],
      [t('Sonuçlar', 'Results')],
      if (resultRows.isEmpty)
        for (final (k, v) in results) [k, v, '']
      else
        for (final x in resultRows) x.xlsxRow(st),
      if (warnings.isNotEmpty) ...[
        [],
        for (final w in warnings) [t('Uyarı', 'Warning'), w, ''],
      ],
      if (notes.isNotEmpty) ...[
        [],
        for (final n in notes) [t('Yöntem', 'Method'), n, ''],
      ],
    ];
    final sheets = [XlsxSheet(t('Sonuçlar', 'Results'), rows: rows)];
    if (xlsxTable.isNotEmpty) {
      sheets.add(
        XlsxSheet(
          tableTitle.isEmpty ? t('Tablo', 'Table') : tableTitle,
          rows: [xlsxTableHeader, ...xlsxTable],
        ),
      );
    }
    return sheets;
  }
}

double _disp(AppSettings st, String quantity, double si) {
  try {
    return units.fromSi(quantity, st.unitFor(quantity), si);
  } catch (_) {
    return si;
  }
}

/// Kalibrasyon (seviye–hacim) tablosu satırları, %10 adım.
(List<String>, List<List<String>>) strapTable(
  T t,
  AppSettings st,
  TankState s,
) {
  final g = s.geometry;
  final rows = strappingTable(g);
  return (
    [
      t('Yükseklik %', 'Height %'),
      '${t('Seviye', 'Level')} [${units.unitSymbol('level', st.unitFor('level'))}]',
      '${t('Hacim', 'Volume')} [${units.unitSymbol('volume', st.unitFor('volume'))}]',
      t('Hacim %', 'Volume %'),
    ],
    [
      for (final r in rows)
        [
          t.n(r.percent, 0),
          fmtSi(t, st, 'level', r.level, withUnit: false),
          fmtSi(t, st, 'volume', r.volume, withUnit: false),
          t.n(g.capacity > 0 ? r.volume / g.capacity * 100 : 0, 1),
        ],
    ],
  );
}

/// Kalibrasyon tablosunun sayı hücreli hâli ([strapTable] ile aynı sütunlar).
List<List<Object?>> strapTableNums(AppSettings st, TankState s) {
  final g = s.geometry;
  return [
    for (final r in strappingTable(g))
      [
        r.percent,
        _disp(st, 'level', r.level),
        _disp(st, 'volume', r.volume),
        g.capacity > 0 ? r.volume / g.capacity * 100 : 0.0,
      ],
  ];
}

TankReport buildTankReport(T t, AppSettings st, TankState s) {
  final inputs = tankInputs(t, st, s);
  final title = '${t('Tank', 'Tank')} · ${shapeName(t, s.shape)}';
  switch (s.tab) {
    case 'drain':
      final o = tankDrainOf(s);
      final fill = s.mode == 'fill';
      final ot = outletTypeById(s.outType);
      final inp = [
        ...inputs,
        (
          t('İşlem', 'Operation'),
          fill ? t('Doldurma', 'Filling') : t('Boşaltma', 'Draining'),
        ),
        (t('Son seviye', 'Final level'), fmtSi(t, st, 'level', s.h2)),
        (
          t('Çıkış', 'Outlet'),
          '${s.outShape == 'sq' ? t('kare', 'square') : t('daire', 'circular')} ${fmtSi(t, st, 'diameter', s.outSize)} · ${t.isTr ? ot.tr : ot.en} · Cd ${t.trim(s.cd)}',
        ),
        if (s.inflow > 0)
          (t('Giriş debisi', 'Inflow'), fmtSi(t, st, 'flow', s.inflow)),
        if (s.pipeDrop > 0)
          (
            t('Çıkış borusu düşüsü', 'Outlet pipe drop'),
            fmtSi(t, st, 'length', s.pipeDrop),
          ),
        if (s.pipeLen > 0)
          (
            t('Çıkış borusu uzunluğu', 'Outlet pipe length'),
            fmtSi(t, st, 'length', s.pipeLen),
          ),
      ];
      final r = o.result;
      if (r == null) {
        return TankReport(
          title: title,
          inputs: inp,
          results: const [],
          warnings: [tankIssueText(t, o.issue!)],
          state: s,
        );
      }
      final moved = r.steps.isEmpty ? 0.0 : r.steps.last.discharged;
      return TankReport(
        title: title,
        inputs: inp,
        results: [
          (
            fill
                ? t('Doldurma süresi', 'Filling time')
                : t('Boşalma süresi', 'Draining time'),
            fmtDuration(t, r.totalTime),
          ),
          (
            t('Başlangıç çıkış debisi', 'Initial outflow'),
            fmtSi(t, st, 'flow', r.initialFlow),
          ),
          (
            t('Son çıkış debisi', 'Final outflow'),
            fmtSi(t, st, 'flow', r.finalFlow),
          ),
          (
            fill
                ? t('Eklenen hacim', 'Volume added')
                : t('Boşalan hacim', 'Volume drained'),
            fmtSi(t, st, 'volume', moved),
          ),
        ],
        warnings: [
          for (final w in r.warnings)
            drainWarningText(t, w, eq: r.equilibriumLevel, st: st),
        ],
        tableTitle: t('Seviye adımları', 'Level steps'),
        tableHeader: [
          '${t('Yeni seviye', 'New level')} [${units.unitSymbol('level', st.unitFor('level'))}]',
          '${fill ? t('Eklenen', 'Added') : t('Boşalan', 'Drained')} [${units.unitSymbol('volume', st.unitFor('volume'))}]',
          t('Geçen süre', 'Elapsed time'),
        ],
        table: [
          for (final x in r.steps)
            [
              fmtSi(t, st, 'level', x.level, withUnit: false),
              fmtSi(t, st, 'volume', x.discharged, withUnit: false),
              fmtDuration(t, x.time),
            ],
        ],
        curve: r.curve,
        xlsxTableHeader: [
          '${t('Yeni seviye', 'New level')} [${units.unitSymbol('level', st.unitFor('level'))}]',
          '${fill ? t('Eklenen', 'Added') : t('Boşalan', 'Drained')} [${units.unitSymbol('volume', st.unitFor('volume'))}]',
          '${t('Geçen süre', 'Elapsed time')} [s]',
        ],
        xlsxTable: [
          for (final x in r.steps)
            [
              _disp(st, 'level', x.level),
              _disp(st, 'volume', x.discharged),
              x.time,
            ],
        ],
        notes: [
          t(
            'Yöntem: Q = Cd·a·√(2gH); süre t = ∫ A(h)/(Q_çıkış − Q_giriş) dh, sayısal integral. Yalnız su ve suya benzer akışkanlar için geçerlidir.',
            'Method: Q = Cd·a·√(2gH); time t = ∫ A(h)/(Q_out − Q_in) dh, numerical integration. Valid for water and water-like liquids only.',
          ),
        ],
        state: s,
      );
    case 'thermal':
      final r = tankThermalOf(s);
      final inp = [
        ...inputs,
        (
          t('Sıvı', 'Liquid'),
          s.isWater
              ? t('Su (Kell yoğunluğu)', 'Water (Kell density)')
              : 'β ${t.n(s.beta * 1e6, 0)}×10⁻⁶ 1/K',
        ),
        ('T1 → T2', '${t.trim(s.t1)} → ${t.trim(s.t2)} °C'),
        ('α', '${t.n(s.alpha * 1e6, 1)}×10⁻⁶ 1/K'),
      ];
      if (r == null) {
        return TankReport(
          title: title,
          inputs: inp,
          results: const [],
          warnings: [tankIssueText(t, TankIssue.invalidTank)],
          state: s,
        );
      }
      return TankReport(
        title: title,
        inputs: inp,
        results: [
          for (final x in thermalRows(t, s, r)) (x.label, x.value(t, st)),
        ],
        resultRows: thermalRows(t, s, r),
        warnings: [
          if (r.overflows)
            t(
              'Net genleşme sıvı üstündeki boş hacimden büyük: tank taşar, genleşme payı/kabı gerekir.',
              'Net expansion exceeds the free space: the tank overflows; provide expansion space or a vessel.',
            ),
        ],
        notes: [
          t(
            'ΔL = α·L·ΔT; tank hacmi ≈ 3α·V·ΔT; su genleşmesi yoğunluk oranından (Kell).',
            'ΔL = α·L·ΔT; tank volume ≈ 3α·V·ΔT; water expansion from the density ratio (Kell).',
          ),
        ],
        state: s,
      );
    default:
      final r = tankVolumeOf(s);
      final mat = shellMaterialById(s.matId);
      final inp = [
        ...inputs,
        (
          t('Cidar', 'Wall'),
          '${fmtSi(t, st, 'thickness', s.wall)} · ${t.isTr ? mat.tr : mat.en} · ${fmtSi(t, st, 'density', s.rhoM)}',
        ),
        (
          t('Sıvı yoğunluğu', 'Liquid density'),
          fmtSi(t, st, 'density', s.rhoL),
        ),
      ];
      if (r == null) {
        return TankReport(
          title: title,
          inputs: inp,
          results: const [],
          warnings: [tankIssueText(t, TankIssue.invalidTank)],
          state: s,
        );
      }
      final (h, rows) = strapTable(t, st, s);
      return TankReport(
        title: title,
        inputs: inp,
        results: [for (final x in volumeRows(t, r)) (x.label, x.value(t, st))],
        resultRows: volumeRows(t, r),
        xlsxTableHeader: h,
        xlsxTable: strapTableNums(st, s),
        warnings: [
          if (s.level > s.geometry.totalHeight * (1 + 1e-9))
            tankIssueText(t, TankIssue.levelAboveTop),
        ],
        tableTitle: t(
          'Kalibrasyon tablosu (%10 adım)',
          'Strapping table (10 % steps)',
        ),
        tableHeader: h,
        table: rows,
        notes: [
          t(
            'Cidar dışa doğru ölçülür; eğik yüzlerde kalınlık yatay alınır. Hacimler geometrik bağıntılarla hesaplanır.',
            'Wall thickness is applied outwards; on sloped faces it is taken horizontally. Volumes from exact geometry.',
          ),
        ],
        state: s,
      );
  }
}

Future<void> exportTankPdf(
  BuildContext context,
  TankReport r, {
  required String projectName,
}) async {
  final t = T.of(context);
  final st = settingsOf(context);
  final cs = buildTheme(Brightness.light).colorScheme;
  final s = r.state;
  Uint8List? drawing, chart;
  if (s.geometry.isValid) {
    drawing = await paintToPng(
      TankViewPainter(
        geometry: s.geometry,
        level: s.levelClamped,
        cs: cs,
        roof: s.roof,
        levelLabel: fmtSi(t, st, 'level', s.levelClamped),
        endLevel: s.tab == 'drain' ? s.h2 : null,
        showOutlet: s.tab == 'drain',
      ),
      const Size(420, 260),
    );
  }
  if (r.curve.length > 2) {
    final lu = st.unitFor('level');
    chart = await paintToPng(
      PlotPainter(
        points: [
          for (final p in r.curve)
            Offset(p.time / 60, units.fromSi('level', lu, p.level)),
        ],
        xLabel: t('Süre [dk]', 'Time [min]'),
        yLabel: '${t('Seviye', 'Level')} [${units.unitSymbol('level', lu)}]',
        cs: cs,
        fmtX: (v) => fmtNum(t, v, 1),
        fmtY: (v) => fmtNum(t, v, 2),
      ),
      const Size(520, 240),
    );
  }
  final sections = <ReportSection>[
    ReportSection(
      id: 't.inputs',
      title: t('Girdiler', 'Inputs'),
      build: (k) => [k.kvTable(r.inputs)],
    ),
    ReportSection(
      id: 't.results',
      title: t('Sonuçlar', 'Results'),
      build: (k) => [k.kvTable(r.results), k.warningBox(r.warnings)],
    ),
    if (drawing != null)
      ReportSection(
        id: 't.drawing',
        title: t('Çizim', 'Drawing'),
        build: (k) => [k.imageBlock(drawing!, height: 200)],
      ),
    if (chart != null)
      ReportSection(
        id: 't.chart',
        title: t('Seviye – zaman', 'Level – time'),
        build: (k) => [k.imageBlock(chart!, height: 200)],
      ),
    if (r.table.isNotEmpty)
      ReportSection(
        id: 't.table',
        title: r.tableTitle,
        build: (k) => [
          k.dataTable(
            headers: r.tableHeader,
            rows: r.table,
            numeric: {for (var i = 0; i < r.tableHeader.length; i++) i},
          ),
          pw.SizedBox(height: 4),
        ],
      ),
    ReportSection(
      id: 't.notes',
      title: t('Yöntem', 'Method'),
      build: (k) => [for (final n in r.notes) k.note(n)],
    ),
  ];
  if (!context.mounted) return;
  final chosen = await showReportOptions(context, sections);
  if (chosen == null || !context.mounted) return;
  final kit = await PdfKit.load(t, settings: st);
  final bytes = await kit.build(
    title: r.title,
    project: projectName.isEmpty ? t('Tank', 'Tank') : projectName,
    sections: sections,
    include: chosen,
    summary: [
      if (r.results.isNotEmpty) kit.summaryBand(r.results.take(3).toList()),
    ],
  );
  if (!context.mounted) return;
  await saveBytes(
    context,
    '${safeFileName(projectName, fallback: 'tank')}.pdf',
    bytes,
    'application/pdf',
  );
}

/// Ana sayfa kartı özeti.
String tankSummaryText(T t, Project p) {
  final raw = p.ext['tank'];
  if (raw == null) return '';
  final s = TankState.fromJson(raw);
  final r = tankVolumeOf(s);
  if (r == null) return shapeName(t, s.shape);
  return '${shapeName(t, s.shape)} · ${t.n(r.liquidVolume, 2)} / ${t.n(r.capacity, 2)} m³ · ${t('%${t.n(r.fillRatio * 100, 0)}', '${t.n(r.fillRatio * 100, 0)} %')}';
}

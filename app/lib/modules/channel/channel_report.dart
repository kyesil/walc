import 'dart:typed_data';
import 'dart:ui' as ui;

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
import 'channel_core.dart';
import 'channel_painters.dart';
import 'channel_state.dart';
import 'plot_painter.dart';

/// Sonuç satırı: ekran kutusu, kopyalama, CSV ve PDF için ortak.
class KRow {
  const KRow(
    this.key,
    this.label,
    this.quantity,
    this.si, {
    this.unitText,
    this.digits,
    this.helper,
  });
  final String key, label, quantity;
  final double? si;
  final String? unitText, helper;
  final int? digits;

  String value(T t, AppSettings s) {
    final v = si;
    if (v == null || !v.isFinite) return '–';
    if (quantity.isEmpty) {
      return '${fmtNum(t, v, digits ?? 3)}${unitText == null ? '' : ' $unitText'}';
    }
    return fmtSi(t, s, quantity, v, digits: digits);
  }

  /// xlsx satırı `[etiket, sayı, birim]`: sayı, ayarlardaki gösterim biriminde ve yuvarlanmamış
  /// (tablo hesaplayabilsin); değer yoksa hücre boş.
  List<Object?> xlsxRow(AppSettings s) {
    final v = si;
    if (v == null || !v.isFinite) return [label, null, ''];
    if (quantity.isEmpty) return [label, v, unitText ?? ''];
    try {
      final id = s.unitFor(quantity);
      return [
        label,
        units.fromSi(quantity, id, v),
        units.unitSymbol(quantity, id),
      ];
    } catch (_) {
      return [label, v, ''];
    }
  }
}

String regimeName(T t, FlowRegime r) => switch (r) {
  FlowRegime.subcritical => t(
    'Kritik altı (sakin akış)',
    'Subcritical (tranquil)',
  ),
  FlowRegime.critical => t('Kritik akış', 'Critical flow'),
  FlowRegime.supercritical => t(
    'Kritik üstü (hızlı akış)',
    'Supercritical (rapid)',
  ),
  FlowRegime.pressurized => t('Basınçlı (tam dolu)', 'Pressurised (full)'),
  FlowRegime.none => t('Akış yok', 'No flow'),
};

String sectionName(T t, String s) => switch (s) {
  'rect' => t('Dikdörtgen açık kanal', 'Rectangular open channel'),
  'trap' => t('Trapez kanal', 'Trapezoidal channel'),
  'tri' => t('V (üçgen) kanal', 'V (triangular) channel'),
  'tube' => t('Kapalı dikdörtgen kesit', 'Closed rectangular box'),
  _ => t('Kısmi dolu daire boru', 'Part-full circular pipe'),
};

String issueText(T t, ChannelIssue i, ChannelOutcome o) => switch (i) {
  ChannelIssue.invalidInput => t(
    'Girdiler eksik veya geçersiz.',
    'Inputs are missing or invalid.',
  ),
  ChannelIssue.overCapacity => t(
    'Debi bu kesitin kapasitesini aşıyor.',
    'Flow exceeds the section capacity.',
  ),
  ChannelIssue.overflow =>
    o.section?.isClosed ?? false
        ? t(
            'Derinlik iç yüksekliğe ulaştı: kesit tam dolu, akış basınçlı olabilir.',
            'Depth reaches the internal height: section runs full, flow may be pressurised.',
          )
        : t(
            'Su derinliği kanal derinliğini aşıyor: taşma.',
            'Water depth exceeds the channel depth: overflow.',
          ),
  ChannelIssue.twoDepths => t(
    'Bu debi tam dolu kapasite ile azami debi arasında: ikinci bir derinlik çözümü de var '
        '(${o.secondDepth == null ? '' : t.n(o.secondDepth! * 1000, 0)} mm). Alt çözüm gösteriliyor.',
    'This flow lies between full-pipe and maximum capacity: a second depth also satisfies it '
        '(${o.secondDepth == null ? '' : t.n(o.secondDepth! * 1000, 0)} mm). The lower one is shown.',
  ),
  ChannelIssue.lowVelocity => t(
    'Hız 0,6 m/s altında: çökelme ve tıkanma riski.',
    'Velocity below 0.6 m/s: risk of sedimentation and blockage.',
  ),
  ChannelIssue.highVelocity => t(
    'Hız 3 m/s üstünde: kaplama/boru aşınması riski.',
    'Velocity above 3 m/s: risk of lining/pipe erosion.',
  ),
  ChannelIssue.unstableFroude => t(
    'Froude sayısı kritik yakınında (0,86–1,13): dalgalı, kararsız su yüzeyi.',
    'Froude number near critical (0.86–1.13): wavy, unstable water surface.',
  ),
  ChannelIssue.pipeTooFull => t(
    'Boru %80 üstünde dolu: havalandırma payı kalmıyor; daha büyük çap düşünün.',
    'Pipe more than 80 % full: no air space left; consider a larger size.',
  ),
  ChannelIssue.lowFreeboard => t(
    'Hava payı (serbest kenar) az: derinliğin %20\'si veya 0,1 m\'den küçük.',
    'Low freeboard: less than 20 % of depth or 0.1 m.',
  ),
};

String weirWarningText(T t, WeirWarning w) => switch (w) {
  WeirWarning.sideContractionShort => t(
    'Yan daralma boyu 3H\'den kısa.',
    'End contraction is shorter than 3H.',
  ),
  WeirWarning.measurementTooClose => t(
    'Yük ölçüm noktası savağa çok yakın (2 m ve 4H\'den az).',
    'Head gauge is too close to the weir (less than 2 m and 4H).',
  ),
  WeirWarning.crestTooShort => t(
    'Savak ağzı 4H\'den dar: formül geçerliliği zayıf.',
    'Crest narrower than 4H: formula validity is poor.',
  ),
  WeirWarning.crestBelowPreferred => t(
    'Savak ağzı 8H\'den dar (tercih edilen ≥ 8H).',
    'Crest narrower than 8H (≥ 8H preferred).',
  ),
  WeirWarning.headTooLow => t(
    'Yük 6 cm\'den az: su savağa yapışabilir, ölçüm güvenilmez.',
    'Head below 6 cm: nappe may cling to the plate, unreliable measurement.',
  ),
  WeirWarning.vNotchHeadRange => t(
    'V-çentikte yük 5–60 cm dışında.',
    'V-notch head outside 5–60 cm.',
  ),
  WeirWarning.vNotchAngleRange => t(
    'Çentik açısı 20°–100° dışında: Cd belirsiz.',
    'Notch angle outside 20°–100°: Cd uncertain.',
  ),
  WeirWarning.crestHeightLow => t(
    'Savak tepesi tabandan 2H\'den alçak: yaklaşım hızı etkisi.',
    'Crest less than 2H above the bed: approach velocity effect.',
  ),
};

String weirFormulaText(T t, WeirKind k) => switch (k) {
  WeirKind.rectangularContracted => t(
    'Q = 1,838·(L − 0,2H)·H^1,5 (iki uç daralmalı ince kenarlı savak)',
    'Q = 1.838·(L − 0.2H)·H^1.5 (sharp-crested, two end contractions)',
  ),
  WeirKind.rectangularSuppressed => t(
    'Q = 1,838·L·H^1,5 (daralmasız, kanal genişliğinde)',
    'Q = 1.838·L·H^1.5 (suppressed, full channel width)',
  ),
  WeirKind.cipolletti => t(
    'Q = 1,859·L·H^1,5 (yan eğim 1:4)',
    'Q = 1.859·L·H^1.5 (side slope 1:4)',
  ),
  WeirKind.vNotch => t(
    'Q = (8/15)·Cd·√(2g)·tan(θ/2)·H^2,5',
    'Q = (8/15)·Cd·√(2g)·tan(θ/2)·H^2.5',
  ),
};

/// Kanal/boru sonuç satırları.
List<KRow> caseRows(T t, SectionCase c, ChannelOutcome o) {
  final r = o.result!;
  final g = r.geometry;
  final s = o.section!;
  final rows = <KRow>[
    KRow('q', t('Debi Q', 'Flow Q'), 'flow', r.flow),
    KRow('v', t('Ortalama hız v', 'Mean velocity v'), 'velocity', r.velocity),
    KRow('y', t('Su derinliği y', 'Water depth y'), 'level', o.depth),
    if (s.kind == SectionKind.circular)
      KRow('d', t('İç çap D', 'Internal diameter D'), 'diameter', s.diameter),
    if (s.kind != SectionKind.circular && s.kind != SectionKind.triangular)
      KRow('b', t('Genişlik b', 'Width b'), 'length', s.width),
    KRow(
      's',
      t('Eğim S', 'Slope S'),
      'slope',
      o.slope,
      helper: '${t.n(slopeAngleDeg(o.slope), 3)}°',
    ),
    KRow('n', 'Manning n', '', o.n, digits: 4),
    KRow('fr', t('Froude sayısı', 'Froude number'), '', r.froude, digits: 3),
    KRow('a', t('Islak alan A', 'Flow area A'), 'area', g.area),
    KRow(
      'p',
      t('Islak çevre P', 'Wetted perimeter P'),
      'diameter',
      g.wettedPerimeter,
    ),
    KRow(
      'rh',
      t('Hidrolik yarıçap R', 'Hydraulic radius R'),
      'diameter',
      g.hydraulicRadius,
    ),
    KRow(
      't',
      t('Serbest yüzey genişliği T', 'Top width T'),
      'diameter',
      g.topWidth,
    ),
    if (g.topWidth > 0)
      KRow(
        'dh',
        t('Hidrolik derinlik A/T', 'Hydraulic depth A/T'),
        'diameter',
        g.hydraulicDepth,
      ),
    KRow(
      'e',
      t('Özgül enerji E', 'Specific energy E'),
      'head',
      r.specificEnergy,
    ),
    KRow(
      'yc',
      t('Kritik derinlik y꜀', 'Critical depth y꜀'),
      'level',
      r.criticalDepth,
    ),
    KRow(
      'sc',
      t('Kritik eğim S꜀', 'Critical slope S꜀'),
      'slope',
      r.criticalSlope,
    ),
    if (r.fillRatio != null)
      KRow('fill', t('Doluluk y/h', 'Fill y/h'), 'fraction', r.fillRatio),
    if (r.fullFlow != null)
      KRow('qf', t('Tam dolu debi', 'Full-bore flow'), 'flow', r.fullFlow),
    if (r.fullVelocity != null)
      KRow(
        'vf',
        t('Tam dolu hız', 'Full-bore velocity'),
        'velocity',
        r.fullVelocity,
      ),
    if (r.fullFlow != null && r.fullFlow! > 0)
      KRow(
        'qq',
        t('Q / Q dolu', 'Q / Q full'),
        'fraction',
        r.flow / r.fullFlow!,
      ),
    if (r.maxFlow != null) ...[
      KRow(
        'qmax',
        t('Azami debi (≈ 0,938 D)', 'Maximum flow (≈ 0.938 D)'),
        'flow',
        r.maxFlow!.maxFlow,
      ),
      KRow(
        'ymax',
        t('Azami debi derinliği', 'Depth at maximum flow'),
        'level',
        r.maxFlow!.depth,
      ),
    ],
  ];
  return rows;
}

/// KT-018 hacim / ağırlık (uzunluk 0 ise null).
ChannelVolume? caseVolume(SectionCase c, ChannelOutcome o) {
  if (!o.ok || !(c.len > 0)) return null;
  return channelVolume(
    o.section!,
    length: c.len,
    depth: o.depth,
    wallThickness: c.wall,
    materialDensity: c.rhoM,
    fluidDensity: c.rhoF,
  );
}

List<KRow> volumeRows(T t, SectionCase c, ChannelOutcome o) {
  final v = caseVolume(c, o);
  if (v == null) return const [];
  return [
    KRow('vi', t('İç hacim', 'Internal volume'), 'volume', v.internalVolume),
    KRow('vf', t('Akışkan hacmi', 'Fluid volume'), 'volume', v.fluidVolume),
    KRow('mf', t('Akışkan ağırlığı', 'Fluid weight'), 'mass', v.fluidMass),
    KRow(
      'vm',
      t('Cidar malzeme hacmi', 'Wall material volume'),
      'volume',
      v.materialVolume,
    ),
    KRow('mm', t('Cidar ağırlığı', 'Wall weight'), 'mass', v.materialMass),
    KRow('mt', t('Toplam ağırlık', 'Total weight'), 'mass', v.totalMass),
    KRow(
      'dl',
      t('Isıl uzama ΔL', 'Thermal expansion ΔL'),
      'thickness',
      caseExpansion(c),
    ),
  ];
}

List<KRow> weirRows(T t, WeirCase w, WeirOutcome o) => [
  KRow('wq', t('Debi Q', 'Flow Q'), 'flow', o.flow),
  KRow('wh', t('Su yükü H', 'Head H'), 'level', o.head),
  if (w.kind != 'vn')
    KRow('wl', t('Savak ağzı L', 'Crest length L'), 'length', w.len),
  if (w.kind == 'vn')
    KRow(
      'wa',
      t('Çentik açısı', 'Notch angle'),
      '',
      w.angle,
      unitText: '°',
      digits: 1,
    ),
  if (w.kind == 'vn') KRow('wcd', 'Cd', '', w.cd, digits: 3),
  if (o.head != null)
    KRow(
      'w4h',
      t('Önerilen ölçüm uzaklığı ≥ 4H, 2 m', 'Gauge distance ≥ 4H, 2 m'),
      'length',
      o.head! * 4 > 2 ? o.head! * 4 : 2.0,
    ),
];

/// Rapor verisi (kopyalama, CSV, PDF).
class ChannelReport {
  ChannelReport({
    required this.title,
    required this.inputs,
    required this.results,
    this.extra = const [],
    this.warnings = const [],
    this.curveHeader = const [],
    this.curve = const [],
    this.rating = const [],
    this.notes = const [],
    this.section,
    this.depth,
    this.critical,
    this.weir,
    this.weirHead,
    this.resultRows = const [],
    this.extraRows = const [],
  });

  final String title;
  final List<(String, String)> inputs, results, extra;

  /// Sayısal sonuç satırları (xlsx için); [results] / [extra] metin karşılıklarıdır.
  final List<KRow> resultRows, extraRows;
  final List<String> warnings, notes;
  final List<String> curveHeader;
  final List<List<String>> curve;
  final List<RatingPoint> rating;
  final ChannelSection? section;
  final double? depth, critical;
  final WeirCase? weir;
  final double? weirHead;

  String toText() {
    final b = StringBuffer('$title\n');
    for (final (k, v) in inputs) {
      b.writeln('$k: $v');
    }
    b.writeln('—');
    for (final (k, v) in [...results, ...extra]) {
      b.writeln('$k: $v');
    }
    for (final w in warnings) {
      b.writeln('! $w');
    }
    return b.toString().trim();
  }

  String toCsvText(T t) {
    final rows = <List<Object?>>[
      [title],
      [t('Girdi', 'Input'), t('Değer', 'Value')],
      for (final (k, v) in inputs) [k, v],
      [],
      [t('Sonuç', 'Result'), t('Değer', 'Value')],
      for (final (k, v) in [...results, ...extra]) [k, v],
      for (final w in warnings) [t('Uyarı', 'Warning'), w],
      if (curve.isNotEmpty) ...[[], curveHeader, ...curve],
    ];
    return toCsv(rows, sep: csvSeparator(t));
  }

  /// xlsx çalışma sayfaları: "Sonuçlar" (girdi, sonuç, uyarı; sayılar gösterim biriminde sayı hücresi)
  /// ve varsa "Anahtar eğrisi".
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
      else ...[
        for (final x in resultRows) x.xlsxRow(st),
        for (final (k, v) in results)
          if (!resultRows.any((x) => x.label == k)) [k, v, ''],
      ],
      if (extraRows.isNotEmpty || extra.isNotEmpty) ...[
        [],
        [t('Hacim, ağırlık ve uzama', 'Volume, weight and expansion')],
        if (extraRows.isEmpty)
          for (final (k, v) in extra) [k, v, '']
        else
          for (final x in extraRows) x.xlsxRow(st),
      ],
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
    if (rating.isNotEmpty) {
      final qu = st.unitFor('flow'),
          yu = st.unitFor('level'),
          vu = st.unitFor('velocity');
      sheets.add(
        XlsxSheet(
          t('Anahtar eğrisi', 'Rating curve'),
          rows: [
            curveHeader,
            for (final p in rating)
              [
                units.fromSi('level', yu, p.depth),
                units.fromSi('flow', qu, p.flow),
                units.fromSi('velocity', vu, p.velocity),
              ],
          ],
        ),
      );
    }
    return sheets;
  }
}

ChannelReport caseReport(
  T t,
  AppSettings st,
  SectionCase c,
  ChannelOutcome o, {
  required bool pipe,
}) {
  String q(String qty, double v) => fmtSi(t, st, qty, v);
  final s = o.section ?? c.section;
  final inputs = <(String, String)>[
    (t('Kesit', 'Section'), sectionName(t, c.sec)),
    (
      t('Hesaplanan', 'Solved for'),
      switch (c.solve) {
        'flow' => t('Debi', 'Flow'),
        'depth' => t('Su derinliği', 'Water depth'),
        'slope' => t('Eğim', 'Slope'),
        'size' => t('Boyut', 'Size'),
        _ => 'Manning n',
      },
    ),
    if (s.kind == SectionKind.circular)
      (t('İç çap', 'Internal diameter'), q('diameter', s.diameter)),
    if (s.kind != SectionKind.circular && s.kind != SectionKind.triangular)
      (t('Genişlik', 'Width'), q('length', s.width)),
    if (s.height > 0)
      (
        t('Yükseklik / kanal derinliği', 'Height / channel depth'),
        q('length', s.height),
      ),
    if (s.kind == SectionKind.trapezoidal || s.kind == SectionKind.triangular)
      (
        t('Şevler (Y:D)', 'Side slopes (H:V)'),
        '${t.trim(s.zLeft)} / ${t.trim(s.zRight)}',
      ),
    if (c.solve != 'n')
      (
        'Manning n',
        '${t.n(c.n, 4)}${c.material == null ? '' : ' (${t.isTr ? c.material!.tr : c.material!.en})'}',
      ),
    if (c.solve != 'slope') (t('Eğim', 'Slope'), q('slope', c.effSlope)),
    if (c.solve != 'depth' && c.solve != 'size' && !(c.solve == 'size' && pipe))
      (t('Su derinliği', 'Water depth'), q('level', c.y)),
    if (c.solve == 'size' && pipe)
      (t('Doluluk y/D', 'Fill y/D'), q('fraction', c.fill)),
    if (c.solve != 'flow') (t('Debi', 'Flow'), q('flow', c.q)),
  ];
  if (!o.ok) {
    return ChannelReport(
      title: '${t('Açık kanal', 'Open channel')} · ${sectionName(t, c.sec)}',
      inputs: inputs,
      results: const [],
      warnings: [for (final i in o.issues) issueText(t, i, o)],
    );
  }
  final r = o.result!;
  final rows = caseRows(t, c, o);
  final curve = ratingCurve(
    s,
    o.n,
    o.slope,
    maxDepth: s.isClosed
        ? s.depthLimit
        : (s.height > 0 ? s.height : o.depth * 1.5),
    points: 21,
  );
  return ChannelReport(
    title: '${t('Açık kanal', 'Open channel')} · ${sectionName(t, c.sec)}',
    inputs: inputs,
    results: [
      for (final x in rows) (x.label, x.value(t, st)),
      (t('Akış rejimi', 'Flow regime'), regimeName(t, r.regime)),
    ],
    extra: [for (final x in volumeRows(t, c, o)) (x.label, x.value(t, st))],
    resultRows: rows,
    extraRows: volumeRows(t, c, o),
    warnings: [for (final i in o.issues) issueText(t, i, o)],
    curveHeader: [
      '${t('Derinlik', 'Depth')} [${unitLabel(st, 'level')}]',
      '${t('Debi', 'Flow')} [${unitLabel(st, 'flow')}]',
      '${t('Hız', 'Velocity')} [${unitLabel(st, 'velocity')}]',
    ],
    curve: [
      for (final p in curve)
        [
          fmtSi(t, st, 'level', p.depth, withUnit: false),
          fmtSi(t, st, 'flow', p.flow, withUnit: false),
          fmtSi(t, st, 'velocity', p.velocity, withUnit: false),
        ],
    ],
    notes: [
      t(
        'Yöntem: Manning Q = (1/n)·A·R^(2/3)·S^(1/2); düzgün akış; su veya suya benzer akışkan. Froude: Fr = v/√(g·A/T).',
        'Method: Manning Q = (1/n)·A·R^(2/3)·S^(1/2); uniform flow; water or water-like liquids. Froude: Fr = v/√(g·A/T).',
      ),
    ],
    rating: curve,
    section: s,
    depth: o.depth,
    critical: r.criticalDepth,
  );
}

ChannelReport weirReport(T t, AppSettings st, WeirCase w, WeirOutcome o) {
  final name = switch (w.kind) {
    'rectS' => t('Daralmasız dikdörtgen savak', 'Suppressed rectangular weir'),
    'cip' => t('Trapez (1:4) savak', 'Trapezoidal (1:4) weir'),
    'vn' => t('Üçgen V-çentik savak', 'Triangular V-notch weir'),
    _ => t('Uç daralmalı dikdörtgen savak', 'Contracted rectangular weir'),
  };
  return ChannelReport(
    title: '${t('Savak', 'Weir')} · $name',
    inputs: [
      (t('Savak tipi', 'Weir type'), name),
      if (w.kind != 'vn')
        (t('Savak ağzı L', 'Crest length L'), fmtSi(t, st, 'length', w.len)),
      if (w.kind == 'vn')
        (t('Çentik açısı', 'Notch angle'), '${t.trim(w.angle)}°'),
      if (w.kind == 'vn') ('Cd', t.trim(w.cd)),
      if (w.solve == 'flow')
        (t('Su yükü H', 'Head H'), fmtSi(t, st, 'level', w.head)),
      if (w.solve == 'head') (t('Debi Q', 'Flow Q'), fmtSi(t, st, 'flow', w.q)),
    ],
    results: o.invalid
        ? const []
        : [for (final x in weirRows(t, w, o)) (x.label, x.value(t, st))],
    resultRows: o.invalid ? const [] : weirRows(t, w, o),
    warnings: [for (final x in o.warnings) weirWarningText(t, x)],
    notes: [weirFormulaText(t, w.weirKind)],
    weir: w,
    weirHead: o.head,
  );
}

String unitLabel(AppSettings st, String quantity) {
  final id = st.unitFor(quantity);
  try {
    return units.unitSymbol(quantity, id);
  } catch (_) {
    return id;
  }
}

/// Bir CustomPainter'ı PNG baytlarına çizer (PDF için).
Future<Uint8List?> paintToPng(
  CustomPainter painter,
  Size size, {
  double pixelRatio = 2,
}) async {
  try {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.scale(pixelRatio);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    painter.paint(canvas, size);
    final img = await rec.endRecording().toImage(
      (size.width * pixelRatio).round(),
      (size.height * pixelRatio).round(),
    );
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Kanal/savak PDF raporu (KT-039: araştırılan üründe yok; burada var).
Future<void> exportChannelPdf(
  BuildContext context,
  ChannelReport r, {
  required String projectName,
}) async {
  final t = T.of(context);
  final st = settingsOf(context);
  final cs = buildTheme(Brightness.light).colorScheme;
  Uint8List? drawing;
  Uint8List? chart;
  if (r.section != null && r.depth != null) {
    drawing = await paintToPng(
      CrossSectionPainter(
        section: r.section!,
        depth: r.depth!,
        criticalDepth: r.critical,
        cs: cs,
        depthLabel: 'y ${fmtSi(t, st, 'level', r.depth!)}',
        critLabel: r.critical == null
            ? ''
            : 'yc ${fmtSi(t, st, 'level', r.critical!)}',
      ),
      const Size(520, 240),
    );
  }
  if (r.weir != null && r.weirHead != null) {
    drawing = await paintToPng(
      WeirPainter(
        kind: r.weir!.weirKind,
        cs: cs,
        crestLength: r.weir!.len,
        head: r.weirHead!,
        angleDeg: r.weir!.angle,
        headLabel: 'H ${fmtSi(t, st, 'level', r.weirHead!)}',
      ),
      const Size(520, 220),
    );
  }
  if (r.rating.length > 2) {
    final qu = st.unitFor('flow'), yu = st.unitFor('level');
    chart = await paintToPng(
      PlotPainter(
        points: [
          for (final x in r.rating)
            Offset(
              units.fromSi('flow', qu, x.flow),
              units.fromSi('level', yu, x.depth),
            ),
        ],
        xLabel: r.curveHeader.length > 1 ? r.curveHeader[1] : '',
        yLabel: r.curveHeader.isNotEmpty ? r.curveHeader[0] : '',
        cs: cs,
        fmtX: (v) => fmtNum(t, v, 2),
        fmtY: (v) => fmtNum(t, v, 2),
      ),
      const Size(520, 240),
    );
  }
  final sections = <ReportSection>[
    ReportSection(
      id: 'k.inputs',
      title: t('Girdiler', 'Inputs'),
      build: (k) => [k.kvTable(r.inputs)],
    ),
    ReportSection(
      id: 'k.results',
      title: t('Sonuçlar', 'Results'),
      build: (k) => [k.kvTable(r.results), k.warningBox(r.warnings)],
    ),
    if (drawing != null)
      ReportSection(
        id: 'k.drawing',
        title: t('Çizim', 'Drawing'),
        build: (k) => [k.imageBlock(drawing!, height: 200)],
      ),
    if (r.extra.isNotEmpty)
      ReportSection(
        id: 'k.volume',
        title: t('Hacim, ağırlık ve uzama', 'Volume, weight and expansion'),
        build: (k) => [k.kvTable(r.extra)],
      ),
    if (r.curve.isNotEmpty)
      ReportSection(
        id: 'k.curve',
        title: t('Anahtar eğrisi', 'Rating curve'),
        build: (k) => [
          if (chart != null) k.imageBlock(chart, height: 200),
          pw.SizedBox(height: 6),
          k.dataTable(
            headers: r.curveHeader,
            rows: r.curve,
            numeric: const {0, 1, 2},
          ),
        ],
      ),
    ReportSection(
      id: 'k.notes',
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
    project: projectName.isEmpty
        ? t('Açık kanal', 'Open channel')
        : projectName,
    sections: sections,
    include: chosen,
    summary: [
      if (r.results.isNotEmpty) kit.summaryBand(r.results.take(3).toList()),
    ],
  );
  if (!context.mounted) return;
  await saveBytes(
    context,
    '${safeFileName(projectName, fallback: 'kanal')}.pdf',
    bytes,
    'application/pdf',
  );
}

/// Ana sayfa kartı özeti (SI, varsayılan birimlerle).
String channelSummaryText(T t, Project p) {
  final raw = p.ext['channel'];
  if (raw == null) return '';
  final st = ChannelState.fromJson(raw);
  if (st.tab == 'weir') {
    final o = solveWeir(st.weir);
    if (o.invalid) return t('Savak', 'Weir');
    return '${t('Savak', 'Weir')} · Q ${t.n(o.flow! * 1000, 1)} L/s · H ${t.n(o.head! * 1000, 0)} mm';
  }
  final c = st.active;
  final o = solveCase(c);
  final name = sectionName(t, c.sec);
  if (!o.ok) return name;
  return '$name · Q ${t.n(o.result!.flow * 1000, 1)} L/s · y ${t.n(o.depth * 1000, 0)} mm';
}

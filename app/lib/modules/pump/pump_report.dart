/// Pompa veri sayfası PDF'i (AG-099), eğri noktaları CSV ve çok sayfalı xlsx dışa aktarımı.
library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/pdf_kit.dart';
import '../../ui/unit_field.dart';
import '../../ui/xlsx_kit.dart';
import 'pump_chart.dart';
import 'pump_core.dart';
import 'pump_doc.dart';
import 'pump_extras.dart';
import 'pump_family.dart';
import 'pump_view.dart';

/// Rapora yazılacak ölçüm tabloları: (çap [m], noktalar). Ölçülmüş çap ailesi varsa
/// bütün üyeler, yoksa kullanılan eğri (ara değer eğrisi ölçüm olmadığından yazılmaz).
List<(double, List<PumpPoint>)> measuredTables(PumpCalc c) => [
      for (final m in c.family?.members ?? [if (c.state != null) c.state!.curve]) (m.diameterM, m.points)
    ];

/// Rapor bölümleri (kimlikler `pump.` önekli). [picture]: projede saklanan katalog
/// görseli (PDF'e gömülebildiği doğrulanmış baytlar).
List<ReportSection> pumpReportSections(T t, AppSettings s, PumpCalc c, Uint8List? chart, {Uint8List? picture}) {
  final d = c.duty;
  final doc = c.doc;
  String f(String q, double? v) => v == null || !v.isFinite ? '–' : fmtSi(t, s, q, v);
  String pc(double? v) => v == null ? '–' : '${t.n(v * 100, 1)} %';
  final st = c.state;
  return [
    ReportSection(
      id: 'pump.duty',
      title: t('Çalışma noktası', 'Operating point'),
      build: (k) => [
        k.kvTable([
          (t('Pompa', 'Pump'), doc.kind == 'curve' ? (doc.name.isEmpty ? '–' : doc.name) : t('Sabit', 'Fixed')),
          if (doc.combo != 'single')
            (t('Düzen', 'Arrangement'),
                '${doc.other == null ? doc.count : 2} × ${doc.combo == 'series' ? t('seri', 'series') : t('paralel', 'parallel')}'),
          (t('Debi', 'Flow'), f('flow', d?.ok == true ? d!.q : null)),
          (t('Basma yüksekliği', 'Head'), f('head', d?.ok == true ? d!.h : null)),
          (t('Verim', 'Efficiency'), pc(d?.eta)),
          (t('Hidrolik güç', 'Hydraulic power'), f('power', d?.ok == true ? d!.hydraulicPowerW : null)),
          (t('Mil gücü', 'Shaft power'), f('power', d?.shaftPowerW)),
          (t('Motor giriş gücü', 'Motor input power'), f('power', d?.motorPowerW)),
          ('NPSHr', f('head', d?.npshr)),
          if (d?.bepRatio != null) ('Q/Q BEP', pc(d!.bepRatio)),
          if (c.ports != null) ...[
            (t('Emme basıncı', 'Suction pressure'),
                fmtSi(t, s, 'pressure', portSiForTile(c.ports!, c.ports!.suctionAbsPa, s), pressureRef: true)),
            (t('Basma basıncı', 'Discharge pressure'),
                fmtSi(t, s, 'pressure', portSiForTile(c.ports!, c.ports!.dischargeAbsPa, s), pressureRef: true)),
          ],
          (t('Akışkan yoğunluğu', 'Fluid density'), f('density', doc.rho)),
        ]),
        if (c.ports != null)
          k.note('${portRefNote(t, s, c.ports!)} ${portNote(t, network: doc.suctionFromNet)}'),
        k.warningBox([for (final w in d?.warnings ?? const <DutyWarning>[]) dutyWarningText(t, w)]),
      ],
    ),
    if (chart != null)
      ReportSection(
        id: 'pump.chart',
        title: t('Performans eğrisi', 'Performance curve'),
        build: (k) => [k.imageBlock(chart, height: 330)],
      ),
    if (st != null)
      ReportSection(
        id: 'pump.curve',
        title: t('Eğri noktaları', 'Curve points'),
        build: (k) => [
          for (final (dia, pts) in measuredTables(c)) ...[
            if (c.family != null) k.note('Ø ${f('diameter', dia)}'),
            k.dataTable(
              headers: [
                '${t('Debi', 'Flow')} [${unitSym('flow', s.unitFor('flow'))}]',
                '${t('Basma', 'Head')} [${unitSym('head', s.unitFor('head'))}]',
                '${t('Verim', 'Eff.')} [%]',
                'NPSHr [${unitSym('head', s.unitFor('head'))}]',
                '${t('Güç', 'Power')} [${unitSym('power', s.unitFor('power'))}]',
              ],
              numeric: {0, 1, 2, 3, 4},
              rows: [
                for (final p in pts)
                  [
                    fmtNum(t, unitFactor('flow', s.unitFor('flow')) * p.q, 3),
                    fmtNum(t, unitFactor('head', s.unitFor('head')) * p.h, 3),
                    p.eta == null ? '' : t.n(p.eta! * 100, 1),
                    p.npshr == null ? '' : fmtNum(t, unitFactor('head', s.unitFor('head')) * p.npshr!, 3),
                    p.powerW == null ? '' : fmtNum(t, unitFactor('power', s.unitFor('power')) * p.powerW!, 3),
                  ]
              ],
            ),
          ],
          k.note([
            '${t('Yöntem', 'Method')}: ${fitText(t, st.curve.method)}',
            if (st.curve.speedRpm > 0) '${t('Referans devir', 'Reference speed')}: ${t.n(st.curve.speedRpm, 0)} rpm',
            if (st.curve.diameterM > 0) '${t('Çark çapı', 'Impeller diameter')}: ${f('diameter', st.curve.diameterM)}',
            if ((st.speedRatio - 1).abs() > 1e-6)
              '${t('Devir', 'Speed')}: ${pc(st.speedRatio)}${st.effectiveSpeed > 0 ? ' (${t.n(st.effectiveSpeed, 0)} rpm)' : ''}',
            if ((st.diameterRatio - 1).abs() > 1e-6)
              '${t('Çap', 'Diameter')}: ${pc(st.diameterRatio)}${st.effectiveDiameter > 0 ? ' (${f('diameter', st.effectiveDiameter)})' : ''}',
            if (st.curve.bepQ != null)
              'BEP: ${f('flow', st.bepQ)} · ${pc(st.etaAt(st.bepQ!))}',
            if (doc.hasAdjust) adjustText(t, s, doc),
          ].join(' · ')),
          if (c.diaMethod != DiameterMethod.reference) k.note(diaMethodText(t, s, c)),
        ],
      ),
    ReportSection(
      id: 'pump.system',
      title: t('Sistem eğrisi', 'System curve'),
      build: (k) => [
        k.kvTable([
          (t('Kaynak', 'Source'), switch (doc.sysMode) {
            'project' => '${t('Sürtünme projesi', 'Friction project')}: ${doc.projName}',
            'points' => t('Girilen noktalar', 'Entered points'),
            'network' => '${t('Boru ağı projesi', 'Network project')}: ${doc.netProjName} · ${doc.net?.label ?? '–'}',
            _ => t('Statik yük + tasarım noktası', 'Static head + design point'),
          }),
          (t('Statik yük', 'Static head'), f('head', c.system?.staticHead)),
          if (c.system != null) (t('Kayıp üssü n', 'Loss exponent n'), t.n(c.system!.exponent, 2)),
          if (doc.sysMode == 'network' && doc.net != null) ...[
            (t('Ağ çözümünde debi', 'Flow in the network solution'), f('flow', doc.net!.q)),
            (t('Ağ çözümünde basma', 'Head in the network solution'), f('head', doc.net!.h)),
            (t('Ağda emme basıncı (mutlak)', 'Network suction pressure (absolute)'),
                f('pressure', doc.net!.atmPa + doc.net!.suctionPa)),
            (t('Ağda basma basıncı (mutlak)', 'Network discharge pressure (absolute)'),
                f('pressure', doc.net!.atmPa + doc.net!.dischargePa)),
          ],
        ]),
        if (doc.sysMode == 'network' && (doc.net?.eps ?? false))
          k.note(t('Ağ süreli simülasyondur; yalnız başlangıç anı kullanıldı.',
              'The network is an extended-period simulation; only the start time was used.')),
      ],
    ),
    if (c.npsh != null)
      ReportSection(
        id: 'pump.npsh',
        title: 'NPSH',
        build: (k) {
          final n = c.npsh!;
          return [
            k.kvTable([
              (doc.suctionFromNet
                  ? t('Emme basıncı, ağdan (mutlak)', 'Suction pressure from the network (absolute)')
                  : t('Yüzey basıncı (mutlak)', 'Surface pressure (absolute)'), f('pressure', c.surfacePa)),
              (t('Basınç yükü', 'Pressure head'), f('head', n.pressureHead)),
              if (!doc.suctionFromNet) ...[
                (t('Statik emme yükü', 'Static suction head'), f('head', n.staticHead)),
                (t('Emme kaybı', 'Suction loss'), f('head', n.lossHead)),
              ],
              (t('Buhar basıncı yükü', 'Vapour pressure head'), f('head', n.vapourHead)),
              if (doc.incV && !doc.suctionFromNet) (t('Hız yükü', 'Velocity head'), f('head', n.velocityHead)),
              ('NPSHa', f('head', n.npsha)),
              ('NPSHr', f('head', n.npshr)),
              (t('Pay', 'Margin'), f('head', n.margin)),
            ]),
            k.warningBox([
              if (n.status == NpshStatus.cavitation)
                t('NPSHa < NPSHr: kavitasyon.', 'NPSHa < NPSHr: cavitation.'),
              if (n.status == NpshStatus.lowMargin)
                t('NPSH payı düşük.', 'NPSH margin is low.'),
            ]),
          ];
        },
      ),
    if (c.shares.isNotEmpty)
      ReportSection(
        id: 'pump.combo',
        title: t('Seri / paralel', 'Series / parallel'),
        build: (k) => [
          k.dataTable(
            headers: [
              '#',
              t('Debi', 'Flow'),
              t('Basma', 'Head'),
              t('Verim', 'Eff.'),
              t('Mil gücü', 'Shaft power'),
              t('Durum', 'State'),
            ],
            numeric: {1, 2, 3, 4},
            rows: [
              for (final sh in c.shares)
                [
                  '${sh.index + 1}',
                  f('flow', sh.q),
                  f('head', sh.h),
                  pc(sh.eta),
                  f('power', sh.shaftPowerW),
                  sh.idle ? t('Çekvalf kapalı', 'Check valve closed') : t('Çalışıyor', 'Running'),
                ]
            ],
          ),
        ],
      ),
    if (c.energy != null)
      ReportSection(
        id: 'pump.energy',
        title: t('Enerji', 'Energy'),
        build: (k) {
          final e = c.energy!;
          final cc = c.control;
          return [
            k.kvTable([
              (t('Giriş gücü', 'Input power'), f('power', e.inputPowerW)),
              (t('Çalışma süresi', 'Running hours'), '${t.n(e.hoursPerYear, 0)} h/${t('yıl', 'yr')}'),
              (t('Yıllık enerji', 'Annual energy'), '${t.n(e.annualKWh, 0)} kWh'),
              (t('Yıllık maliyet', 'Annual cost'), '${t.n(e.annualCost, 0)} ${doc.currency}'),
              (t('Özgül enerji', 'Specific energy'), '${t.n(e.specificKWhPerM3, 3)} kWh/m³'),
            ]),
            if (cc != null) ...[
              k.dataTable(
                headers: [
                  t('Debi', 'Flow'),
                  t('Süre [h]', 'Hours'),
                  t('Kısma [kW]', 'Throttle [kW]'),
                  t('Hız kontrol [kW]', 'Speed control [kW]'),
                  t('Devir', 'Speed'),
                ],
                numeric: {0, 1, 2, 3, 4},
                rows: [
                  for (final sp in cc.steps)
                    [
                      f('flow', sp.step.q),
                      t.n(sp.step.hours, 0),
                      sp.throttleInputW == null ? '–' : t.n(sp.throttleInputW! / 1000, 2),
                      sp.vfdInputW == null ? '–' : t.n(sp.vfdInputW! / 1000, 2),
                      pc(sp.vfdSpeedRatio),
                    ]
                ],
              ),
              k.note(t(
                  'Kısma: ${t.n(cc.throttleKWh, 0)} kWh · Hız kontrolü: ${t.n(cc.vfdKWh, 0)} kWh · Tasarruf: ${t.n(cc.savingKWh, 0)} kWh (${t.n(cc.savingCost, 0)} ${doc.currency})',
                  'Throttling: ${t.n(cc.throttleKWh, 0)} kWh · Speed control: ${t.n(cc.vfdKWh, 0)} kWh · Saving: ${t.n(cc.savingKWh, 0)} kWh (${t.n(cc.savingCost, 0)} ${doc.currency})')),
            ],
          ];
        },
      ),
    if (picture != null)
      ReportSection(
        id: 'pump.picture',
        title: t('Katalog görseli', 'Catalogue picture'),
        defaultOn: false,
        build: (k) => [k.imageBlock(picture, height: 330)],
      ),
    ReportSection(
      id: 'pump.method',
      title: t('Yöntem', 'Method'),
      defaultOn: false,
      build: (k) => [
        k.note(t(
            'Çalışma noktası pompa ve sistem eğrilerinin kesişimidir (büyük debili kararlı kök). Devir/çap değişimi benzeşim yasalarıyla (Q∝r, H∝r², P∝r³) hesaplanır; çark kırpma için benzeşim yaklaşıktır. NPSHa = (p_yüzey − p_buhar)/(ρg) + z − h_kayıp. Güç = ρgQH/η. Eğri noktalardan geçen kübik eğriyle (ya da seçilen yöntemle) uydurulur.',
            'The operating point is the intersection of pump and system curves (stable higher-flow root). Speed/diameter changes use the affinity laws (Q∝r, H∝r², P∝r³); for impeller trimming the laws are approximate. NPSHa = (p_surface − p_vapour)/(ρg) + z − h_loss. Power = ρgQH/η. The curve is fitted with a cubic through the points (or the chosen method).')),
      ],
    ),
  ];
}

/// PDF veri sayfasını üretir ve paylaşır.
Future<void> exportPumpPdf(BuildContext context, Project p, PumpCalc c) async {
  final t = T.of(context);
  final s = settingsOf(context);
  Uint8List? chart;
  try {
    final show = {...c.doc.show}..remove('power');
    chart = await renderChartPng(chartData(c), chartFmt(t, s, c.doc), show);
  } catch (_) {
    chart = null;
  }
  var picture = c.doc.picture?.bytes;
  if (picture != null && !await reportLogoRenders(picture)) picture = null;
  if (!context.mounted) return;
  final sections = pumpReportSections(t, s, c, chart, picture: picture);
  final chosen = await showReportOptions(context, sections);
  if (chosen == null || !context.mounted) return;
  final kit = await PdfKit.load(t, settings: s);
  final d = c.duty;
  final bytes = await kit.build(
    title: t('POMPA VERİ SAYFASI', 'PUMP DATASHEET'),
    project: p.name,
    sections: sections,
    include: chosen,
    summary: [
      if (d != null && d.ok)
        kit.summaryBand([
          (t('Debi', 'Flow'), fmtSi(t, s, 'flow', d.q)),
          (t('Basma', 'Head'), fmtSi(t, s, 'head', d.h)),
          if (d.eta != null) (t('Verim', 'Efficiency'), '${t.n(d.eta! * 100, 1)} %'),
          if (d.shaftPowerW != null) (t('Mil gücü', 'Shaft power'), fmtSi(t, s, 'power', d.shaftPowerW!)),
          if (c.npsh != null) ('NPSHa', fmtSi(t, s, 'head', c.npsh!.npsha)),
        ]),
    ],
  );
  if (!context.mounted) return;
  await saveBytes(context, '${safeFileName(p.name)}-${t('pompa', 'pump')}.pdf', bytes, 'application/pdf');
}

/// Eğri noktalarını (geçerli devir/çapta) ve örneklenmiş eğriyi CSV olarak verir.
Future<void> exportPumpCsv(BuildContext context, Project p, PumpCalc c) async {
  final t = T.of(context);
  final s = settingsOf(context);
  final st = c.state;
  if (st == null) return;
  final qu = s.unitFor('flow'), hu = s.unitFor('head'), pu = s.unitFor('power');
  final qk = unitFactor('flow', qu), hk = unitFactor('head', hu), pk = unitFactor('power', pu);
  final rows = <List<Object?>>[
    [
      '${t('Debi', 'Flow')} [${unitSym('flow', qu)}]',
      '${t('Basma', 'Head')} [${unitSym('head', hu)}]',
      '${t('Verim', 'Efficiency')} [%]',
      'NPSHr [${unitSym('head', hu)}]',
      '${t('Mil gücü', 'Shaft power')} [${unitSym('power', pu)}]',
      if (c.system != null) '${t('Sistem', 'System')} [${unitSym('head', hu)}]',
    ],
  ];
  const n = 40;
  for (var i = 0; i <= n; i++) {
    final q = st.qEnd * i / n;
    final e = st.etaAt(q), np = st.npshrAt(q), pw = st.shaftPowerAt(q, c.doc.rho);
    rows.add([
      t.trim(q * qk, 4),
      t.trim(st.headAt(q) * hk, 4),
      e == null ? '' : t.trim(e * 100, 2),
      np == null ? '' : t.trim(np * hk, 3),
      pw == null ? '' : t.trim(pw * pk, 4),
      if (c.system != null) t.trim(c.system!.headAt(q) * hk, 4),
    ]);
  }
  await saveText(context, '${safeFileName(p.name)}-${t('egri', 'curve')}.csv', toCsv(rows, sep: csvSeparator(t)));
}

/// Ağız basınçlarının nasıl bulunduğu (rapor/tablo notu).
String portNote(T t, {bool network = false}) => network
    ? t('Emme basıncı boru ağı çözümünden (çalışma debisine göre ara değer), basma basıncı buna çalışma noktası basması eklenerek bulunur.',
        'Suction pressure comes from the network solution (interpolated at the operating flow); discharge pressure adds the operating-point head.')
    : t(
    'Emme/basma basıncı: emme tarafı girdilerinden (yüzey basıncı, statik yük, emme kaybı, giriş hızı) ve çalışma noktası basmasından; ağız hızları eşit kabul edilir.',
    'Suction/discharge pressure: from the suction-side inputs (surface pressure, static head, suction loss, inlet velocity) and the operating-point head; equal port velocities assumed.');

/// Ağız basıncının ayardaki referanstaki değeri [Pa]: gösterge modunda pompa
/// yerindeki (rakımdan) atmosfere göre, mutlak modda değişmeden. Ayardaki
/// `atmPa` burada kullanılmaz: tank basıncı ve yüzey basıncı yerel atmosfere
/// göre kurulduğundan gösterge değeri de ona göre alınır.
double portShownPa(PortPressures p, double absPa, AppSettings s) => p.shownPa(absPa, gauge: s.gaugePressure);

/// `pressureRef: true` ile gösteren bileşenlere (sonuç kutusu, `fmtSi`) verilecek
/// SI değer: onlar ayardaki `atmPa`'yı düşer; sonuç [portShownPa] ile aynı olur.
double portSiForTile(PortPressures p, double absPa, AppSettings s) =>
    p.forSettingsRef(absPa, gauge: s.gaugePressure, settingsAtmPa: s.atmPa);

/// Ağız basınçları için referans notu (yerel atmosfer pompa yerinin rakımından).
String portRefNote(T t, AppSettings s, PortPressures p) {
  final kpa = t.n(p.localAtmPa / 1000, 3);
  return s.gaugePressure
      ? t('Emme/basma basınçları gösterge (efektif) değeridir, pompa yerindeki atmosfere göre: mutlak = gösterge + $kpa kPa.',
          'Suction/discharge pressures are gauge values relative to the atmosphere at the pump site: absolute = gauge + $kpa kPa.')
      : t('Emme/basma basınçları mutlak değerdir (pompa yerinde atmosfer $kpa kPa).',
          'Suction/discharge pressures are absolute values (atmosphere at the pump site $kpa kPa).');
}

/// xlsx sayfaları (sayılar görüntü biriminde `num`; birim başlıkta).
/// Sayfalar: Özet, Eğri (örneklenmiş), Noktalar (girilen), varsa Pompa başına,
/// Yük profili.
List<XlsxSheet> pumpXlsxSheets(T t, AppSettings s, PumpCalc c) {
  final qu = s.unitFor('flow'), hu = s.unitFor('head'), pu = s.unitFor('power'), pru = s.unitFor('pressure');
  final qk = unitFactor('flow', qu), hk = unitFactor('head', hu), pk = unitFactor('power', pu);
  final prk = unitFactor('pressure', pru);
  final qs = unitSym('flow', qu), hs = unitSym('head', hu), ps = unitSym('power', pu);
  final prs = pressureUnitLabel(unitSym('pressure', pru), s);
  final doc = c.doc;
  final d = c.duty;
  final ok = d != null && d.ok;
  double? m(double? v, double k) => v == null || !v.isFinite ? null : v * k;
  final summary = <List<Object?>>[
    [t('Büyüklük', 'Quantity'), t('Değer', 'Value'), t('Birim', 'Unit')],
    [t('Pompa', 'Pump'), doc.kind == 'curve' ? doc.name : t('Sabit', 'Fixed'), ''],
    if (doc.combo != 'single')
      [
        t('Düzen', 'Arrangement'),
        '${doc.other == null ? doc.count : 2} × ${doc.combo == 'series' ? t('seri', 'series') : t('paralel', 'parallel')}',
        ''
      ],
    [t('Debi', 'Flow'), ok ? m(d.q, qk) : null, qs],
    [t('Basma yüksekliği', 'Head'), ok ? m(d.h, hk) : null, hs],
    [t('Verim', 'Efficiency'), d?.eta == null ? null : d!.eta! * 100, '%'],
    [t('Hidrolik güç', 'Hydraulic power'), ok ? m(d.hydraulicPowerW, pk) : null, ps],
    [t('Mil gücü', 'Shaft power'), m(d?.shaftPowerW, pk), ps],
    [t('Motor giriş gücü', 'Motor input power'), m(d?.motorPowerW, pk), ps],
    ['NPSHr', m(d?.npshr, hk), hs],
    if (c.npsh != null) ['NPSHa', m(c.npsh!.npsha, hk), hs],
    if (d?.bepRatio != null) ['Q / Q BEP', d!.bepRatio! * 100, '%'],
    if (c.ports != null) ...[
      [t('Emme basıncı', 'Suction pressure'), portShownPa(c.ports!, c.ports!.suctionAbsPa, s) * prk, prs],
      [t('Basma basıncı', 'Discharge pressure'), portShownPa(c.ports!, c.ports!.dischargeAbsPa, s) * prk, prs],
    ],
    if (c.system != null) [t('Statik yük', 'Static head'), m(c.system!.staticHead, hk), hs],
    if (doc.sysMode == 'network' && doc.net != null)
      [t('Sistem kaynağı', 'System source'), '${doc.netProjName} · ${doc.net!.label}', ''],
    if (c.diaMethod != DiameterMethod.reference) [t('Çap yöntemi', 'Diameter method'), diaMethodText(t, s, c), ''],
    if (doc.hasAdjust) [t('Eğri ayarı', 'Curve adjustment'), adjustText(t, s, doc), ''],
    [t('Akışkan yoğunluğu', 'Fluid density'), doc.rho, 'kg/m³'],
    if (c.energy != null) ...[
      [t('Yıllık enerji', 'Annual energy'), c.energy!.annualKWh, 'kWh'],
      [t('Yıllık maliyet', 'Annual cost'), c.energy!.annualCost, doc.currency],
    ],
    for (final w in d?.warnings ?? const <DutyWarning>[]) [t('Uyarı', 'Warning'), dutyWarningText(t, w), ''],
    if (c.ports != null) [t('Not', 'Note'), '${portRefNote(t, s, c.ports!)} ${portNote(t, network: doc.suctionFromNet)}', ''],
  ];
  final sheets = <XlsxSheet>[XlsxSheet(t('Özet', 'Summary'), rows: summary)];
  final st = c.state;
  if (st != null) {
    const n = 40;
    sheets.add(XlsxSheet(t('Eğri', 'Curve'), rows: [
      [
        '${t('Debi', 'Flow')} [$qs]',
        '${t('Basma', 'Head')} [$hs]',
        '${t('Verim', 'Efficiency')} [%]',
        'NPSHr [$hs]',
        '${t('Mil gücü', 'Shaft power')} [$ps]',
        if (c.system != null) '${t('Sistem', 'System')} [$hs]',
      ],
      for (var i = 0; i <= n; i++)
        () {
          final q = st.qEnd * i / n;
          final e = st.etaAt(q);
          return <Object?>[
            q * qk,
            st.headAt(q) * hk,
            e == null ? null : e * 100,
            m(st.npshrAt(q), hk),
            m(st.shaftPowerAt(q, doc.rho), pk),
            if (c.system != null) c.system!.headAt(q) * hk,
          ];
        }(),
    ]));
    sheets.add(XlsxSheet(t('Noktalar', 'Points'), rows: [
      [
        '${t('Debi', 'Flow')} [$qs]',
        '${t('Basma', 'Head')} [$hs]',
        '${t('Verim', 'Efficiency')} [%]',
        'NPSHr [$hs]',
        '${t('Güç', 'Power')} [$ps]',
        if (c.family != null) '${t('Çark çapı', 'Impeller diameter')} [${unitSym('diameter', s.unitFor('diameter'))}]',
      ],
      for (final (dia, pts) in measuredTables(c))
        for (final p in pts)
          [
            p.q * qk,
            p.h * hk,
            p.eta == null ? null : p.eta! * 100,
            m(p.npshr, hk),
            m(p.powerW, pk),
            if (c.family != null) dia * unitFactor('diameter', s.unitFor('diameter')),
          ],
    ]));
  }
  if (c.shares.isNotEmpty) {
    sheets.add(XlsxSheet(t('Pompa başına', 'Per pump'), rows: [
      ['#', '${t('Debi', 'Flow')} [$qs]', '${t('Basma', 'Head')} [$hs]', '${t('Verim', 'Efficiency')} [%]',
        '${t('Mil gücü', 'Shaft power')} [$ps]', t('Durum', 'State')],
      for (final sh in c.shares)
        [
          sh.index + 1,
          sh.q * qk,
          sh.h * hk,
          sh.eta == null ? null : sh.eta! * 100,
          m(sh.shaftPowerW, pk),
          sh.idle ? t('Çekvalf kapalı', 'Check valve closed') : t('Çalışıyor', 'Running'),
        ],
    ]));
  }
  final cc = c.control;
  if (cc != null) {
    sheets.add(XlsxSheet(t('Yük profili', 'Load profile'), rows: [
      ['${t('Debi', 'Flow')} [$qs]', t('Süre [h]', 'Hours [h]'), '${t('Kısma', 'Throttling')} [kW]',
        '${t('Hız kontrolü', 'Speed control')} [kW]', '${t('Devir', 'Speed')} [%]'],
      for (final sp in cc.steps)
        [
          sp.step.q * qk,
          sp.step.hours,
          sp.throttleInputW == null ? null : sp.throttleInputW! / 1000,
          sp.vfdInputW == null ? null : sp.vfdInputW! / 1000,
          sp.vfdSpeedRatio == null ? null : sp.vfdSpeedRatio! * 100,
        ],
    ]));
  }
  return sheets;
}

/// Çok sayfalı xlsx dosyasını üretir ve paylaşır/indirir.
Future<void> exportPumpXlsx(BuildContext context, Project p, PumpCalc c) {
  final t = T.of(context);
  final s = settingsOf(context);
  return saveXlsx(context, '${safeFileName(p.name)}-${t('pompa', 'pump')}', pumpXlsxSheets(t, s, c));
}

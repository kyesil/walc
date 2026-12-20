/// Sonuç tablolarının biçimlendirilmesi (arayüz, CSV, PDF ortak) ve dışa aktarma.
library;

import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' as units;
import '../../data/db/db.dart';
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/pdf_kit.dart';
import '../../ui/unit_field.dart';
import 'net_checks.dart';
import 'net_derived.dart';
import 'net_editor.dart';
import 'net_i18n.dart';
import 'net_issue.dart';
import 'net_model.dart';
import 'net_results.dart';
import 'net_pdf_drawing.dart';

/// Sonuç tablosu türleri.
enum NetTableKind { pipes, nodes, pumps, valves, tanks, energy }

List<NetColumn> columnsOf(NetTableKind k) => switch (k) {
      NetTableKind.pipes => NetTables.pipes,
      NetTableKind.nodes => NetTables.nodes,
      NetTableKind.pumps => NetTables.pumps,
      NetTableKind.valves => NetTables.valves,
      NetTableKind.tanks => NetTables.tanks,
      NetTableKind.energy => NetTables.energy,
    };

List<Map<String, Object?>> rowsOf(NetResults r, NetTableKind k, int t) => switch (k) {
      NetTableKind.pipes => r.pipeRows(t),
      NetTableKind.nodes => r.nodeRows(t),
      NetTableKind.pumps => r.pumpRows(t),
      NetTableKind.valves => r.valveRows(t),
      NetTableKind.tanks => r.tankRows(t),
      NetTableKind.energy => r.energyRows(t),
    };

String tableTitle(T t, NetTableKind k) => switch (k) {
      NetTableKind.pipes => t('Borular', 'Pipes'),
      NetTableKind.nodes => t('Düğümler', 'Nodes'),
      NetTableKind.pumps => t('Pompalar', 'Pumps'),
      NetTableKind.valves => t('Vanalar', 'Valves'),
      NetTableKind.tanks => t('Tank ve kaynaklar', 'Tanks and sources'),
      NetTableKind.energy => t('Enerji dağılımı', 'Energy breakdown'),
    };

/// Boru veri tablosu (rapor ve dışa aktarım): kimlik, malzeme, ölçü, et, dış çap,
/// birim ağırlık, uzunluk, akışkan hacmi, boş ve dolu ağırlık; son satır toplam.
({List<String> headers, List<List<String>> rows, String note}) pipeDataTable(T t, AppSettings s, Network net) {
  final tot = pipeDerivedAll(net);
  String u(String q) => units.unitSymbol(q, s.unitFor(q));
  String f(String q, double? v, {int? d}) => v == null ? '–' : fmtSi(t, s, q, v, withUnit: false, digits: d);
  final headers = [
    t('Boru', 'Pipe'),
    t('Malzeme', 'Material'),
    t('Ölçü', 'Size'),
    '${t('Et', 'Wall')} [${u('diameter')}]',
    '${t('Dış çap', 'OD')} [${u('diameter')}]',
    '${t('Birim ağırlık', 'Unit weight')} [${u('masslen')}]',
    '${t('Uzunluk', 'Length')} [${u('length')}]',
    '${t('Akışkan hacmi', 'Fluid volume')} [${u('volume')}]',
    '${t('Boş ağırlık', 'Empty weight')} [${u('mass')}]',
    '${t('Dolu ağırlık', 'Filled weight')} [${u('mass')}]',
  ];
  final rows = <List<String>>[
    for (final d in tot.rows)
      [
        d.id,
        d.material?.name(t.isTr) ?? net.link(d.id)!.material,
        net.link(d.id)!.size,
        f('diameter', d.wall),
        f('diameter', d.od),
        d.kgPerM == null ? '–' : '${f('masslen', d.kgPerM)}${d.estimated ? '*' : ''}',
        f('length', net.link(d.id)!.length),
        f('volume', d.volume, d: 3),
        d.empty == null ? '–' : '${f('mass', d.empty, d: 1)}${d.estimated ? '*' : ''}',
        f('mass', d.filled, d: 1),
      ],
    [
      t('Toplam', 'Total'),
      '',
      '',
      '',
      '',
      '',
      f('length', tot.length),
      f('volume', tot.volume, d: 3),
      tot.empty > 0 ? f('mass', tot.empty, d: 1) : '–',
      tot.filled > 0 ? f('mass', tot.filled, d: 1) : '–',
    ],
  ];
  final note = [
    if (tot.estimated > 0)
      t('* Birim ağırlık ölçü tablosunda yok; dış/iç çap ve malzeme yoğunluğundan tahmin edildi.',
          '* The unit weight is not in the size table; it is estimated from the outer/inner diameter and the material density.'),
    if (tot.unknownWeight > 0)
      t('${tot.unknownWeight} borunun malzeme/ölçüsü katalogda bulunamadı; ağırlıkları toplama girmez.',
          'The material/size of ${tot.unknownWeight} pipe(s) is not in the catalogue; their weight is left out of the total.'),
    t('Akışkan hacmi model iç çapı ve uzunluğuyla; dolu ağırlık = boş ağırlık + hacim × ρ.',
        'Fluid volume uses the model inner diameter and length; filled weight = empty weight + volume × ρ.'),
  ].join(' ');
  return (headers: headers, rows: rows, note: note);
}

/// Mutlak büyüklük olan (fark olmayan) basınç sütunları: ayardaki gösterge/mutlak
/// referansıyla gösterilir. Diğer basınç sütunları (ör. `dp`) farktır, referanssızdır.
const netAbsPressureKeys = {'pressure', 'pmin', 'pmax', 'ps', 'pd', 'pin', 'pout'};

/// Sonuç/model basıncı (atmosfere göre manometrik Pa) → mutlak Pa (ayardaki atmosferle).
double gaugeToAbs(double gaugePa, AppSettings s) => gaugePa + s.atmPa;

/// Mutlak Pa → model basıncı (atmosfere göre manometrik Pa).
double absToGauge(double absPa, AppSettings s) => absPa - s.atmPa;

/// Manometrik model basıncını ayardaki referansla biçimler (ör. `2,50 bar(g)`).
String fmtNetP(T t, AppSettings s, double gaugePa, {bool withUnit = true}) =>
    fmtSi(t, s, 'pressure', gaugeToAbs(gaugePa, s), pressureRef: true, withUnit: withUnit);

/// Sütunun birim etiketi ('' birimsiz).
String columnUnit(AppSettings s, NetColumn c) {
  if (units.quantities.containsKey(c.q)) {
    final u = s.unitFor(c.q);
    final sym = units.unitSymbol(c.q, u);
    if (c.q == 'pressure' && netAbsPressureKeys.contains(c.key)) return pressureUnitLabel(sym, s);
    return sym;
  }
  return switch (c.q) {
    'percent' => '%',
    'unitHeadloss' => 'm/km',
    _ => '',
  };
}

String columnHeader(T t, AppSettings s, NetColumn c) {
  final u = columnUnit(s, c);
  return u.isEmpty ? c.title(t.isTr) : '${c.title(t.isTr)} [$u]';
}

/// Metin değerlerinin (durum, tür, rejim) çevirisi.
String textValue(T t, String v) => switch (v) {
      'open' => t('Açık', 'Open'),
      'closed' => t('Kapalı', 'Closed'),
      'cv' => t('Çekvalfli', 'Check valve'),
      'active' => t('Ayarlı', 'Active'),
      'xhead' => t('Yük veremiyor', 'Cannot deliver head'),
      'xflow' => t('Debi veremiyor', 'Cannot deliver flow'),
      'laminar' => t('Laminer', 'Laminar'),
      'transition' => t('Geçiş', 'Transitional'),
      'turbulent' => t('Türbülanslı', 'Turbulent'),
      NodeKind.junction => t('Birleşim', 'Junction'),
      NodeKind.reservoir => t('Rezervuar', 'Reservoir'),
      NodeKind.pnode => t('Uç basınç', 'End pressure'),
      NodeKind.tank => t('Tank', 'Tank'),
      LinkKind.pipe => t('Boru', 'Pipe'),
      LinkKind.pump => t('Pompa', 'Pump'),
      LinkKind.valve => t('Vana', 'Valve'),
      PumpModel.curve => t('Eğri', 'Curve'),
      PumpModel.power => t('Sabit güç', 'Power'),
      PumpModel.flow => t('Sabit debi', 'Fixed flow'),
      PumpModel.head => t('Sabit basma', 'Fixed head'),
      _ => v,
    };

/// Hücre metni (kullanıcı birimiyle, birim simgesi olmadan).
String cellText(T t, AppSettings s, NetColumn c, Object? v, {String vtype = ''}) {
  if (v == null) return '–';
  if (c.key == 'setting' && v is double) {
    final q = switch (vtype) {
      ValveType.prv || ValveType.psv || ValveType.pbv => 'pressure',
      ValveType.fcv => 'flow',
      _ => '',
    };
    if (q.isEmpty) return fmtNum(t, v, 2);
    // PRV/PSV ayarı bir basınçtır (referanslı); PBV ayarı bir basınç farkıdır.
    if (vtype == ValveType.prv || vtype == ValveType.psv) return fmtNetP(t, s, v);
    return fmtSi(t, s, q, v);
  }
  if (v is String) return c.q == 'text' ? textValue(t, v) : v;
  if (v is! num) return v.toString();
  final d = v.toDouble();
  if (d.isNaN || d.isInfinite) return '–';
  if (c.q == 'pressure' && netAbsPressureKeys.contains(c.key)) return fmtNetP(t, s, d, withUnit: false);
  if (units.quantities.containsKey(c.q)) return fmtSi(t, s, c.q, d, withUnit: false);
  return switch (c.q) {
    'none' when c.key == 're' => t.n(d, 0),
    _ => fmtNum(t, d, c.digits),
  };
}

/// Sıralama için sayısal anahtar (metinde null).
double? sortKey(Object? v) => v is num ? (v.isNaN ? double.negativeInfinity : v.toDouble()) : null;

// ---------------------------------------------------------------- CSV

/// Tüm tabloları tek CSV'de (bölüm başlıklı) verir. [t] zaman indeksi.
String resultsCsv(T t, AppSettings s, NetResults r, int ti) {
  final sep = csvSeparator(t);
  final rows = <List<Object?>>[
    [r.net.title.isEmpty ? t('Şebeke', 'Network') : netText(r.net.title, t.isTr)],
    if (r.isEps) [t('Zaman', 'Time'), r.timeLabel(ti)],
  ];
  for (final k in NetTableKind.values) {
    final data = rowsOf(r, k, ti);
    if (data.isEmpty) continue;
    final cols = columnsOf(k);
    rows
      ..add(const [])
      ..add([tableTitle(t, k)])
      ..add([for (final c in cols) columnHeader(t, s, c)]);
    for (final d in data) {
      rows.add([for (final c in cols) cellText(t, s, c, d[c.key], vtype: '${d['type'] ?? ''}')]);
    }
  }
  return toCsv(rows, sep: sep);
}

/// EPS zaman serisi (her düğüm basıncı / bağlantı debisi) CSV'si.
String timeSeriesCsv(T t, AppSettings s, NetResults r) {
  final sep = csvSeparator(t);
  final pu = s.unitFor('pressure'), qu = s.unitFor('flow');
  final nodes = r.net.nodes.where((n) => n.isJunction || n.isTank).toList();
  final links = r.net.links;
  final header = [
    t('Zaman', 'Time'),
    for (final n in nodes) '${n.id} p [${pressureUnitLabel(units.unitSymbol('pressure', pu), s)}]',
    for (final l in links) '${l.id} Q [${units.unitSymbol('flow', qu)}]',
  ];
  final rows = <List<Object?>>[header];
  for (var k = 0; k < r.periods; k++) {
    rows.add([
      r.timeLabel(k),
      for (final n in nodes) fmtNetP(t, s, r.nodeValue(n.id, 'pressure', k), withUnit: false),
      for (final l in links) fmtSi(t, s, 'flow', r.linkValue(l.id, 'flow', k), withUnit: false),
    ]);
  }
  return toCsv(rows, sep: sep);
}

// ---------------------------------------------------------------- PDF

/// Ağ raporu (bölüm kimlikleri `network.` önekli).
Future<void> exportNetworkPdf(BuildContext context, NetEditor ed, {required String projectName}) async {
  final t = T.of(context);
  final st = settingsOf(context);
  final r = ed.run?.results;
  final net = r?.net ?? ed.net;

  final issues = ed.issues;
  final sum = r?.summary(ed.t);
  String fq(String q, double v) => fmtSi(t, st, q, v);
  final sections = <ReportSection>[
    ReportSection(
      id: 'network.model',
      title: t('Model', 'Model'),
      build: (k) => [
        k.kvTable([
          (t('Akışkan', 'Fluid'), fluidLabel(net.fluid, t.isTr, dbName: (ref, tr) => Db.fluidById(ref)?.name(tr))),
          (t('Yoğunluk', 'Density'), fq('density', net.fluid.rho)),
          (t('Kinematik viskozite', 'Kinematic viscosity'), fq('kinvisc', net.fluid.nu)),
          (t('Kayıp formülü', 'Head-loss formula'), switch (net.options.headloss) {
            HeadlossFormula.hw => 'Hazen-Williams',
            HeadlossFormula.cm => 'Manning',
            _ => 'Darcy-Weisbach (Colebrook-White)',
          }),
          (t('Talep modeli', 'Demand model'),
              net.options.demandModel == 'PDA' ? t('Basınca bağlı', 'Pressure driven') : t('Talep sabit', 'Demand driven')),
          (t('Öğe sayısı', 'Element count'),
              t('${net.nodes.length} düğüm, ${net.pipeCount} boru, ${net.links.length - net.pipeCount} pompa/vana',
                  '${net.nodes.length} nodes, ${net.pipeCount} pipes, ${net.links.length - net.pipeCount} pumps/valves')),
          if (net.options.isEps) (t('Süre', 'Duration'), '${(net.options.duration / 3600).toStringAsFixed(1)} h'),
          (t('Hesap motoru', 'Solver'), r == null ? '–' : 'EPANET ${r.version ~/ 10000}.${(r.version ~/ 100) % 100}.${r.version % 100}'),
        ]),
      ],
    ),
    if (net.nodes.isNotEmpty)
      ReportSection(
          id: 'network.drawing',
          title: t('Şebeke çizimi', 'Network drawing'),
          build: (k) => [networkDrawing(k, ed, net: net)]),
    if (sum != null)
      ReportSection(
        id: 'network.summary',
        title: r!.isEps ? '${t('Özet', 'Summary')} · ${r.timeLabel(ed.t)}' : t('Özet', 'Summary'),
        build: (k) => [
          k.kvTable([
            (t('Toplam talep', 'Total demand'), fq('flow', sum.totalDemand)),
            (t('Kaynaklardan giriş', 'Supply from sources'), fq('flow', sum.totalSupply)),
            (t('En düşük basınç', 'Minimum pressure'), '${fmtNetP(t, st, sum.minP)} (${sum.minPAt})'),
            (t('En yüksek basınç', 'Maximum pressure'), '${fmtNetP(t, st, sum.maxP)} (${sum.maxPAt})'),
            (t('En yüksek hız', 'Maximum velocity'), '${fq('velocity', sum.maxV)} (${sum.maxVAt})'),
            if (sum.pumpPower > 0) (t('Pompa gücü', 'Pump power'), fq('power', sum.pumpPower)),
          ]),
        ],
      ),
    if (issues.isNotEmpty)
      ReportSection(
        id: 'network.issues',
        title: t('Uyarılar ve kontroller', 'Warnings and checks'),
        build: (k) => [
          k.warningBox([
            for (final i in issues.where((i) => i.severity != Severity.info).take(60))
              '${i.ref.isEmpty ? '' : '${i.ref}: '}${i.text(t.isTr)}'
          ]),
          for (final i in issues.where((i) => i.severity == Severity.info).take(20))
            k.note('${i.ref.isEmpty ? '' : '${i.ref}: '}${i.text(t.isTr)}'),
        ],
      ),
    if (r != null)
      for (final kind in NetTableKind.values)
        if (rowsOf(r, kind, ed.t).isNotEmpty)
          ReportSection(
            id: 'network.${kind.name}',
            title: tableTitle(t, kind),
            defaultOn: kind != NetTableKind.energy,
            build: (k) {
              final cols = columnsOf(kind).where((c) => c.key != 'note' && c.key != 'name').toList();
              final rows = rowsOf(r, kind, ed.t);
              return [
                k.dataTable(
                  headers: [for (final c in cols) columnHeader(t, st, c)],
                  rows: [
                    for (final d in rows) [for (final c in cols) cellText(t, st, c, d[c.key], vtype: '${d['type'] ?? ''}')]
                  ],
                  numeric: {
                    for (var i = 0; i < cols.length; i++)
                      if (cols[i].q != 'text') i
                  },
                  fontSize: cols.length > 12 ? 6 : 7,
                ),
                pw.SizedBox(height: 4),
              ];
            },
          ),
    if (net.pipeCount > 0)
      ReportSection(
        id: 'network.pipeData',
        title: t('Boru verileri (et kalınlığı, ağırlık, hacim)', 'Pipe data (wall, weight, volume)'),
        build: (k) {
          final tb = pipeDataTable(t, st, net);
          return [
            k.dataTable(
              headers: tb.headers,
              rows: tb.rows,
              numeric: {for (var i = 3; i < tb.headers.length; i++) i},
              fontSize: 6.5,
            ),
            if (tb.note.isNotEmpty) k.note(tb.note),
            pw.SizedBox(height: 4),
          ];
        },
      ),
    ReportSection(
      id: 'network.method',
      title: t('Yöntem', 'Method'),
      build: (k) => [
        k.note(t(
            'Ağ, EPANET 2.3 hidrolik çözücüsüyle (gradyan yöntemi) çözülmüştür. Basınç = (H − z)·ρ·g. Darcy-Weisbach sürtünme katsayısı Colebrook-White ile; yerel kayıplar K·v²/2g olarak bağlantıya eklenir. Sabit debili pompa, uçlarına talep yazılarak modellenir; gereken basma yüksekliği düğüm yüklerinden bulunur.',
            'The network is solved with the EPANET 2.3 hydraulic solver (gradient method). Pressure = (H − z)·ρ·g. The Darcy-Weisbach friction factor uses Colebrook-White; minor losses K·v²/2g are added to the link. A fixed-flow pump is modelled with demands at its ends; the required head follows from the node heads.')),
        k.note(pressureRefNote(st, isTr: t.isTr)),
      ],
    ),
  ];
  if (!context.mounted) return;
  final chosen = await showReportOptions(context, sections);
  if (chosen == null || !context.mounted) return;
  final kit = await PdfKit.load(t, settings: st);
  final title = projectName.isEmpty ? (net.title.isEmpty ? t('Şebeke', 'Network') : netText(net.title, t.isTr)) : projectName;
  final bytes = await kit.build(
    title: t('Şebeke analizi', 'Network analysis'),
    project: title,
    sections: sections,
    include: chosen,
    summary: [
      if (sum != null)
        kit.summaryBand([
          (t('Toplam talep', 'Total demand'), fq('flow', sum.totalDemand)),
          (t('En düşük basınç', 'Min pressure'), fmtNetP(t, st, sum.minP)),
          (t('En yüksek hız', 'Max velocity'), fq('velocity', sum.maxV)),
        ]),
    ],
  );
  if (!context.mounted) return;
  await saveBytes(context, '${safeFileName(title, fallback: 'network')}.pdf', bytes, 'application/pdf');
}

/// Sağlık raporu metni (hesap öncesi + varsa sonrası).
String healthText(NetEditor ed, bool isTr) => healthReport(ed.net, results: ed.hasResults && !ed.stale ? ed.run!.results : null, isTr: isTr);

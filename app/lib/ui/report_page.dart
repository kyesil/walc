import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/advisor.dart';
import '../core/catalog.dart';
import '../core/friction_limits.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import '../core/pressure_ref.dart';
import '../core/profile.dart';
import '../core/settings.dart';
import 'common.dart';
import 'export.dart';
import 'friction_units.dart';
import 'friction_widgets.dart';
import 'iso_bom.dart';
import 'iso_view.dart';
import 'pdf_kit.dart';
import 'unit_field.dart' show settingsOf;
import 'xlsx_kit.dart';
import 'routes.dart';

String fluidLabel(T t, Project p, [FrictionUnits u = const FrictionUnits(null)]) => p.fluid == 'water'
    ? '${t('Su', 'Water')} ${u.trimU(t, 'temperature', p.tempC)}'
    : fluidById(p.fluid).name(t.isTr);

/// Eleman dökümünün bir satırı. Kollarda ilk satır, te'nin o kola yazılan kaybıdır.
typedef BreakdownRow = ({String no, String title, String sub, ElRow row, bool onPath});

List<BreakdownRow> breakdownRows(T t, CalcResult r, FrictionUnits u) {
  final path = {for (final (_, x) in r.path) x};
  return [
    for (final l in r.lines) ...[
      if (l.teeRow case final tee?)
        (
          no: '${t('K', 'B')}${l.index}.0',
          title: '${t('Te', 'Tee')} ${rowNo(t, r, l.teeAt)} → ${lineLabel(t, l.index)}',
          sub: [
            if (tee.spec.short == tee.specOut.short) tee.spec.short else '${tee.spec.short} → ${tee.specOut.short}',
            u.trimFlow(t, tee.qOut),
          ].join(' · '),
          row: tee,
          onPath: path.contains(tee),
        ),
      for (final (k, x) in l.rows.indexed)
        (
          no: rowNo(t, r, l.first + k),
          title: elTitle(t, x.el, u),
          sub: elSubtitle(t, x, u),
          row: x,
          onPath: path.contains(x),
        ),
    ]
  ];
}

/// Ana hat ve kolların özet tablosu (kol yoksa boş). İlk satır başlıktır; sayılar `num`.
List<List<Object?>> lineSummary(T t, Project p, CalcResult r, FrictionUnits u) {
  if (!r.branched) return const [];
  final ends = endPressures(r, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(lineRoleOf(p), r));
  return [
    [
      t('Hat', 'Line'),
      t('Başladığı te', 'Starts at tee'),
      '${t('Uç debisi', 'End flow')} (${u.flowSym})',
      '${t('Boy', 'Length')} (${u.sym('length')})',
      '${t('Kendi kaybı', 'Own loss')} (${u.sym('head')})',
      '${t('Uca kadar kayıp', 'Loss to the end')} (${u.sym('head')})',
      '${t('Kot farkı', 'Elevation')} (${u.sym('elevation')})',
      '${t('Uç basıncı', 'End pressure')} (${u.pressureSym})',
      t('Kritik', 'Critical'),
    ],
    for (final l in r.lines)
      [
        lineLabel(t, l.index),
        l.isMain ? '' : rowNo(t, r, l.teeAt),
        u.flowSi(l.qOut),
        u.v('length', l.rows.fold(0.0, (a, x) => a + x.len)),
        u.v('head', l.ownLoss),
        u.v('head', l.hLoss),
        u.v('elevation', l.hStatic),
        u.pressure(ends[l.index]),
        l.index == r.critical ? t('evet', 'yes') : '',
      ],
  ];
}

/// Profil başlığı; kollu hatta hangi uca giden yol olduğu yazılır.
String profileTitle(T t, CalcResult r) =>
    '${t('Hat profili', 'Line profile')}${r.branched ? ' (${t('kritik hat', 'critical line')}: ${lineLabel(t, r.critical)})' : ''}';

/// Kollu hatta toplamların hangi yola ait olduğunu söyleyen not.
String criticalNote(T t, CalcResult r) => t(
    'Hm ve kayıplar kritik hat içindir: hat başından ${lineLabel(t, r.critical)} ucuna. Bütün uçlarda aynı basınç istenir.',
    'Hm and losses are for the critical line: from the start to the end of ${lineLabel(t, r.critical)}. The same pressure is required at every end.');

/// Özet kartları + uyarılar + sistem eğrisi. Editörün geniş düzeninde de kullanılır.
class ReportSummary extends StatelessWidget {
  final Project p;
  final CalcResult r;
  const ReportSummary({super.key, required this.p, required this.r});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final vs = settingsOf(context);
    final band = projectBand(p, vs);
    final u = FrictionUnits.of(vs, p);
    final warn = warnings(t, p, r, vMin: band.min, vMax: band.max, u: u);
    Widget stat(String label, String value, String unit, {String? sub}) => Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: value,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                TextSpan(
                    text: ' $unit',
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              ])),
            ),
            if (sub != null)
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: cs.primary, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Gerekli basma yüksekliği (Hm)', 'Required pump head (Hm)'),
              style: TextStyle(fontSize: 14, color: cs.onPrimary.withValues(alpha: 0.85))),
          Text('${u.n(t, 'head', r.hTotal)} ${u.headSym(t)}',
              style: TextStyle(
                  fontSize: 34, fontWeight: FontWeight.w800, color: cs.onPrimary)),
          Text(
              '${t('Debi', 'Flow')} ${u.flowText(t, p.flow)}  ·  ${u.nu(t, 'pressure', r.rho * gravity * r.hTotal / 1e5)}',
              style: TextStyle(fontSize: 15, color: cs.onPrimary.withValues(alpha: 0.9))),
        ]),
      ),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 560 ? 3 : 2;
        final w = (c.maxWidth - (cols - 1) * 10) / cols;
        final cells = [
          stat(t('Sürtünme kaybı', 'Friction loss'), u.n(t, 'head', r.hLoss), u.sym('head'),
              sub: u.nu(t, 'pressure', r.lossBar, 3)),
          stat(t('Kot farkı', 'Elevation'), u.n(t, 'elevation', r.hStatic), u.sym('elevation')),
          stat(t('Düz boru kaybı', 'Pipe loss'), u.n(t, 'head', r.hMajor), u.sym('head'),
              sub: '${u.trimU(t, 'length', r.totalLen, 1)} ${t('boru', 'pipe')}'),
          stat(t('Ekipman kaybı', 'Fitting loss'), u.n(t, 'head', r.hMinor), u.sym('head'),
              sub: '${r.path.where((x) => x.$2.el.type != 'pipe').length} ${t('adet', 'pcs')}'),
          stat(t('Basınç farkı', 'Pressure diff.'), u.n(t, 'head', r.hPressure), u.sym('head'),
              sub: '${t.trim(u.pressure(p.p1Bar))} → ${t.trim(u.pressure(p.p2Bar))} ${u.pressureSym}'),
          stat(t('Mil gücü', 'Shaft power'), u.n(t, 'power', r.pShaft), u.sym('power'),
              sub: '${t('hidrolik', 'hydraulic')} ${u.nu(t, 'power', r.pHyd)} · η ${t.trim(p.pumpEff)}%'),
        ];
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final cell in cells) SizedBox(width: w, child: cell),
        ]);
      }),
      if (r.branched)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(criticalNote(t, r),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        ),
      for (final w in warn)
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: cs.errorContainer, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.warning_amber_rounded, color: cs.onErrorContainer, size: 20),
            const SizedBox(width: 8),
            Expanded(
                child: Text(w,
                    style: TextStyle(
                        color: cs.onErrorContainer, fontWeight: FontWeight.w600))),
          ]),
        ),
      SectionTitle(t('Sistem eğrisi', 'System curve')),
      Container(
        height: 220,
        padding: const EdgeInsets.fromLTRB(4, 12, 12, 4),
        decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.outlineVariant)),
        child: Semantics(
          label: t('Sistem eğrisi: debiye göre basma yüksekliği',
              'System curve: head versus flow'),
          child: CustomPaint(
              painter: _CurvePainter(systemCurve(p), p, r.hTotal, cs, t, u),
              size: Size.infinite),
        ),
      ),
    ]);
  }
}

double _niceStep(double range, int ticks) {
  if (range <= 0) return 1;
  final raw = range / ticks;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final n = raw / mag;
  return (n <= 1 ? 1 : n <= 2 ? 2 : n <= 5 ? 5 : 10) * mag;
}

class _CurvePainter extends CustomPainter {
  final List<(double, double)> pts;
  final Project p;
  final double hDesign;
  final ColorScheme cs;
  final T t;
  final FrictionUnits u;

  /// [hDesign] ve [pts] m / m³/s; eksenler [u] birimlerindedir.
  _CurvePainter(List<(double, double)> pts, this.p, double hDesign, this.cs, this.t, this.u)
      : pts = [for (final e in pts) (u.flowSi(e.$1), u.v('head', e.$2))],
        hDesign = u.v('head', hDesign);

  @override
  void paint(Canvas canvas, Size size) {
    if (pts.length < 2) return;
    const l = 44.0, b = 30.0, top = 22.0, right = 6.0;
    final w = size.width - l - right, h = size.height - b - top;
    final qMax = pts.last.$1;
    var hMin = pts.map((e) => e.$2).reduce(math.min);
    var hMax = pts.map((e) => e.$2).reduce(math.max);
    hMin = math.min(hMin, 0);
    if (hMax - hMin < 1e-6) hMax = hMin + 1;
    final hs = _niceStep(hMax - hMin, 4), qs = _niceStep(qMax, 4);
    hMax = (hMax / hs).ceil() * hs;
    hMin = (hMin / hs).floor() * hs;
    Offset at(double q, double hh) =>
        Offset(l + q / qMax * w, top + h - (hh - hMin) / (hMax - hMin) * h);

    final grid = Paint()
      ..color = cs.outlineVariant
      ..strokeWidth = 1;
    void text(String s, Offset o, {bool right = false, bool center = false}) {
      final tp = TextPainter(
          text: TextSpan(
              text: s, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(
          canvas,
          o -
              Offset(right ? tp.width : (center ? tp.width / 2 : 0),
                  center ? 0 : tp.height / 2));
    }

    for (var v = hMin; v <= hMax + 1e-9; v += hs) {
      final y = at(0, v).dy;
      canvas.drawLine(Offset(l, y), Offset(l + w, y), grid);
      text(t.trim(v, 1), Offset(l - 6, y), right: true);
    }
    for (var v = 0.0; v <= qMax + 1e-9; v += qs) {
      final x = at(v, hMin).dx;
      canvas.drawLine(Offset(x, top), Offset(x, top + h), grid);
      text(t.trim(v, 2), Offset(x, top + h + 5), center: true);
    }
    text('Q (${u.flowSym})', Offset(l + w, top + h + 17), right: true);
    text('H (${u.sym('head')})', const Offset(4, 8));

    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final o = at(pts[i].$1, pts[i].$2);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = cs.secondary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round);
    final d = at(u.flow(p.flow), hDesign);
    final dash = Paint()
      ..color = cs.tertiary
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(d.dx, top + h), d, dash);
    canvas.drawLine(Offset(l, d.dy), d, dash);
    canvas.drawCircle(d, 6, Paint()..color = cs.tertiary);
    canvas.drawCircle(
        d,
        6,
        Paint()
          ..color = cs.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant _CurvePainter old) => true;
}

class ReportPage extends StatefulWidget {
  final String projectId;
  const ReportPage(this.projectId, {super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  final _isoKey = GlobalKey();
  final _sheetKey = GlobalKey(); // teknik çizim paftası (çizim + malzeme listesi + başlık alanı)
  bool _busy = false;
  double? _step; // hat profili istasyon aralığı (yalnız bu rapor için)

  Future<Uint8List?> _isoPng() async {
    try {
      final b = _isoKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return null;
      final img = await b.toImage(pixelRatio: 2.5);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Bu hatta bağlı yeni bir pompa projesi oluşturup açar (sistem eğrisi = bu proje).
  void _choosePump(Project p) {
    final store = StoreScope.of(context);
    if (!store.canCreate) return;
    final t = T.of(context);
    final np = store.create('${p.name} – ${t('pompa', 'pump')}', module: 'pump', ext: {
      'pump': {
        'v': 1,
        'sys': {'mode': 'project', 'pid': p.id},
      },
    });
    pushPage(context, projectRoute('pump', np.id));
  }

  Future<void> _pdf(Project p, CalcResult r, double step) async {
    final t = T.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final vs = settingsOf(context);
    setState(() => _busy = true);
    try {
      final iso = p.els.isEmpty ? null : await _isoPng();
      if (!mounted) return;
      final sections = frictionPdfSections(t, vs, p, r, iso, step: step);
      final chosen = await showReportOptions(context, sections);
      if (chosen == null) return;
      final bytes =
          await buildPdf(t, p, r, iso, step: step, settings: vs, include: chosen);
      await Printing.sharePdf(bytes: bytes, filename: '${safeFileName(p.name)}.pdf');
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('${t('PDF oluşturulamadı', 'PDF failed')}: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _xlsx(Project p, CalcResult r, List<Station> stations) =>
      exportReportXlsx(context, p, r, stations);

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final p = StoreScope.of(context).byId(widget.projectId);
    if (p == null) return Scaffold(appBar: AppBar());
    final vs = settingsOf(context);
    final r = calculate(p);
    final cs = Theme.of(context).colorScheme;
    final light = buildTheme(Brightness.light);
    final fv = FrictionView.of(p);
    final step = _step ?? fv.step;
    final ph = pumpHeadFor(lineRoleOf(p), r);
    final stations =
        p.els.isEmpty ? const <Station>[] : lossProfile(r, step: step, p1Bar: p.p1Bar, pumpHead: ph);
    final grade = gradeLines(r, p1Bar: p.p1Bar, pumpHead: ph);
    // rapor çizimi renk ölçekli (seçim yoksa hız); teknik izometri siyah beyaz kalır
    final tech = fv.technical;
    final isoView = fv.copyWith(show: fv.show == 'none' && !tech ? 'v' : fv.show);
    final (adv, trig) = reportAdvice(p, r, settings: vs);
    final u = FrictionUnits.of(vs, p);

    final bom = buildBom(t, r, u);
    final drawing = RepaintBoundary(
                key: _isoKey,
                // Baskıya uygun olması için her zaman açık zemin
                child: Theme(
                  data: light,
                  child: Builder(
                    builder: (context) => Container(
                      height: tech ? 460 : 340,
                      color: Colors.white,
                      child: IsoView(
                          result: r,
                          flowUnit: p.flowUnit,
                          view: isoView,
                          overlay: buildIsoOverlay(T.of(context), p, r, isoView, settings: vs)),
                    ),
                  ),
                ),
              );
    final isoCard = p.els.isEmpty
        ? const SizedBox.shrink()
        : Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: tech
                  ? RepaintBoundary(
                      key: _sheetKey,
                      child: Theme(data: light, child: _DrawingSheet(p: p, bom: bom, options: vs.report, drawing: drawing)),
                    )
                  : drawing,
            ),
            Positioned(
              right: 8,
              top: 8,
              child: IsoCopyButton(
                  boundaryKey: tech ? _sheetKey : _isoKey,
                  fileName: '${p.name}_${t('izometri', 'isometric')}',
                  background: Colors.white),
            ),
          ]);

    final table = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 18,
        headingRowHeight: 44,
        dataRowMinHeight: 44,
        dataRowMaxHeight: 52,
        columns: [
          const DataColumn(label: Text('#')),
          DataColumn(label: Text(t('Eleman', 'Element'))),
          DataColumn(label: Text(t('Özellik', 'Spec'))),
          DataColumn(label: Text('D ${u.sym('diameter')}'), numeric: true),
          DataColumn(label: Text('v ${u.sym('velocity')}'), numeric: true),
          const DataColumn(label: Text('Re'), numeric: true),
          const DataColumn(label: Text('f'), numeric: true),
          const DataColumn(label: Text('K'), numeric: true),
          DataColumn(label: Text('hf ${u.sym('head')}'), numeric: true),
        ],
        rows: [
          for (final (:no, :title, :sub, row: x, onPath: _) in breakdownRows(t, r, u))
            DataRow(cells: [
              DataCell(Text(no)),
              DataCell(Text(title)),
              DataCell(Text(sub)),
              DataCell(Text(u.n(t, 'diameter', x.dMm, 1))),
              DataCell(Text(u.n(t, 'velocity', x.v))),
              DataCell(Text(t.n(x.re, 0))),
              DataCell(Text(x.f > 0 ? t.n(x.f, 4) : '')),
              DataCell(Text(x.el.type == 'pipe' ? '' : t.n(x.k, 3))),
              DataCell(Text(u.n(t, 'head', x.hf, 3),
                  style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
        ],
      ),
    );

    final summary = lineSummary(t, p, r, u);
    final linesTable = summary.isEmpty
        ? null
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 18,
              headingRowHeight: 44,
              dataRowMinHeight: 44,
              dataRowMaxHeight: 52,
              columns: [
                for (final h in summary.first) DataColumn(label: Text('$h')),
              ],
              rows: [
                for (final row in summary.skip(1))
                  DataRow(cells: [
                    for (final c in row) DataCell(Text(c is num ? t.n(c.toDouble(), 2) : '$c')),
                  ]),
              ],
            ),
          );

    final inputs = Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (k, v) in [
            (t('Akışkan', 'Fluid'), fluidLabel(t, p, u)),
            (t('Yoğunluk', 'Density'), u.nu(t, 'density', r.rho, 1)),
            (t('Kin. viskozite', 'Kin. viscosity'), u.nu(t, 'kinvisc', r.nu * 1e6, 3)),
            (t('Hat başı borusu', 'Starting pipe'), p.startSpec.label(t.isTr)),
            (t('Hat sonu borusu', 'Ending pipe'), r.endSpec.label(t.isTr)),
            (t('Çıkış hızı', 'Outlet velocity'), u.nu(t, 'velocity', r.vOut)),
            (
              '${t('Basınç', 'Pressure')} (${pressureRefWord(vs, isTr: t.isTr)})',
              '${t.trim(u.pressure(p.p1Bar))} › ${t.trim(u.pressure(p.p2Bar))} ${u.pressureSym}'
            ),
            if (p.notes.isNotEmpty) (t('Notlar', 'Notes'), p.notes),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                    width: 140,
                    child: Text(k, style: TextStyle(color: cs.onSurfaceVariant))),
                Expanded(
                    child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
              ]),
            ),
        ]),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('${t('Rapor', 'Report')} · ${p.name}', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const ValueKey('report-xlsx'),
            tooltip: t('Elektronik tablo (xlsx) olarak dışa aktar', 'Export as spreadsheet (xlsx)'),
            onPressed: () => _xlsx(p, r, stations),
            icon: const Icon(Icons.grid_on_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _pdf(p, r, step),
              icon: _busy
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('PDF'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900;
          final left = [
            ReportSummary(p: p, r: r),
            if (StoreScope.of(context).canCreate) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('choose-pump'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => _choosePump(p),
                icon: const Icon(Icons.water_outlined),
                label: Text(t('Pompa seç', 'Choose pump')),
              ),
            ],
            SectionTitle(t('Girdiler', 'Inputs')),
            inputs,
          ];
          final rightCol = [
            if (p.els.isNotEmpty) ...[
              SectionTitle(t('İzometri (ölçeksiz)', 'Isometric (not to scale)')),
              isoCard,
              if (!tech && bom.items.isNotEmpty) ...[
                SectionTitle(t('Malzeme listesi', 'Material list')),
                Card(child: Padding(padding: const EdgeInsets.all(8), child: BomView(bom))),
              ],
              if (linesTable != null) ...[
                SectionTitle(t('Kollar', 'Branches')),
                Card(child: linesTable),
              ],
              SectionTitle(t('Hızlar', 'Velocities')),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (i, l) in velocitySummaryLines(t, p, r, settings: vs).indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(l,
                            style: TextStyle(
                                fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                                fontFeatures: const [FontFeature.tabularFigures()])),
                      ),
                  ]),
                ),
              ),
              SectionTitle(t('Öneriler', 'Suggestions')),
              AdvicePanel(p: p, list: adv, triggers: trig, showTitle: false),
              SectionTitle(profileTitle(t, r)),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                      Expanded(
                        child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          Text(t('Her', 'Every'), style: TextStyle(color: cs.onSurfaceVariant)),
                          for (final s in FrictionView.steps)
                            ChoiceChip(
                              label: Text(u.trimU(t, 'length', s)),
                              selected: step == s,
                              onSelected: (_) => setState(() => _step = s),
                            ),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                        onPressed: stations.isEmpty ? null : () => exportProfileCsv(context, p, stations),
                        icon: const Icon(Icons.table_view_outlined),
                        label: const Text('CSV'),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        key: const ValueKey('profile-xlsx'),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                        onPressed: stations.isEmpty ? null : () => _xlsx(p, r, stations),
                        icon: const Icon(Icons.grid_on_outlined),
                        label: const Text('XLSX'),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    ProfileChart(pts: grade, stations: stations),
                    const SizedBox(height: 12),
                    StationTable(stations: stations),
                  ]),
                ),
              ),
            ],
            SectionTitle(t('Eleman dökümü', 'Element breakdown')),
            Card(child: table),
            const SizedBox(height: 8),
            Text(
                t('Yöntem: Darcy-Weisbach + Colebrook-White; ekipman kayıpları K = n·fT (Crane TP-410). Sonuçlar ön tasarım içindir; pompa seçiminde emniyet payı ekleyin.',
                    'Method: Darcy-Weisbach + Colebrook-White; fitting losses K = n·fT (Crane TP-410). Results are for preliminary design; add a safety margin when selecting a pump.'),
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ];
          if (wide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 420,
                  child: ListView(padding: const EdgeInsets.all(16), children: left)),
              Expanded(
                  child: ListView(
                      padding: const EdgeInsets.fromLTRB(0, 16, 16, 16), children: rightCol)),
            ]);
          }
          return ListView(
              padding: const EdgeInsets.all(16), children: [...left, ...rightCol]);
        }),
      ),
    );
  }
}

/// Advisor output for the report (never throws). [settings] supplies the user's
/// velocity band and advisor thresholds.
(List<Advice>, List<Trigger>) reportAdvice(Project p, CalcResult r, {AppSettings? settings}) {
  try {
    final lim = settings == null ? const AdvisorLimits() : advisorLimitsForProject(p, settings);
    final trig = adviceTriggers(p, r, limits: lim);
    return (trig.isEmpty ? const <Advice>[] : advise(p, r, limits: lim), trig);
  } catch (_) {
    return (const <Advice>[], const <Trigger>[]);
  }
}

// ------------------------------------------------------------------ xlsx --

/// Teknik çizim paftası: çizim, malzeme listesi ve başlık alanı. Görüntü olarak kopyalanan alan budur.
class _DrawingSheet extends StatelessWidget {
  final Project p;
  final Bom bom;
  final ReportOptions options;
  final Widget drawing;
  const _DrawingSheet({required this.p, required this.bom, required this.options, required this.drawing});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final edge = BorderSide(color: cs.onSurface, width: 1);
    final logo = reportLogoBytes(options);
    Widget field(String k, String v) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(k, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
            Text(v, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: cs.onSurface)),
          ],
        );
    return Material(
      color: Colors.white,
      child: Container(
        decoration: BoxDecoration(border: Border.fromBorderSide(edge)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          drawing,
          Container(
            decoration: BoxDecoration(border: Border(top: edge)),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: BomView(bom),
          ),
          Container(
            decoration: BoxDecoration(border: Border(top: edge)),
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 28, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (logo != null)
                Image.memory(logo, height: 34, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              if (options.company.isNotEmpty) field(t('Firma', 'Company'), options.company),
              field(t('Proje', 'Project'), p.name),
              field(t('Çizim', 'Drawing'), t('Boru izometrisi', 'Piping isometric')),
              if (options.author.isNotEmpty) field(t('Hazırlayan', 'Prepared by'), options.author),
              field(t('Tarih', 'Date'), PdfKit.dateText(DateTime.now()).split(' ').first),
              field(t('Ölçek', 'Scale'), t('Ölçeksiz', 'Not to scale')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Text(
                '${t('Ölçüler boru boyudur, ekipman boyu dahil değildir. Kotlar hat başına göredir.', 'Dimensions are pipe lengths without fittings. Elevations are relative to the line start.')} ${bomNote(t)}',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
          ),
        ]),
      ),
    );
  }
}

/// Sheets of the friction report workbook: summary, pipe segments, fittings and
/// the loss profile. Numbers are `num` cells in the settings' units (named in the
/// header text or the unit column); pressures follow the gauge / absolute
/// setting; the band is the user's velocity band.
List<XlsxSheet> buildReportSheets(
    T t, AppSettings s, Project p, CalcResult r, List<Station> stations) {
  final band = projectBand(p, s);
  final vst = velocityStats(r, band);
  final u = FrictionUnits.of(s, p);
  final role = lineRoleOf(p);
  final rows = breakdownRows(t, r, u);
  final branches = lineSummary(t, p, r, u);
  final bom = buildBom(t, r, u);

  List<Object?> q(String label, String quantity, double v) =>
      [label, u.v(quantity, v), u.sym(quantity)];

  final summary = <List<Object?>>[
    [t('Parametre', 'Parameter'), t('Değer', 'Value'), t('Birim', 'Unit')],
    [t('Proje', 'Project'), p.name, ''],
    [t('Hat görevi', 'Line role'), lineRoleLabel(t, role), ''],
    [t('Akışkan', 'Fluid'), fluidLabel(t, p, u), ''],
    q(t('Yoğunluk', 'Density'), 'density', r.rho),
    q(t('Kin. viskozite', 'Kin. viscosity'), 'kinvisc', r.nu * 1e6),
    [t('Debi', 'Flow'), u.flow(p.flow), u.flowSym],
    [t('Hat başı borusu', 'Starting pipe'), p.startSpec.label(t.isTr), ''],
    [t('Hat sonu borusu', 'Ending pipe'), r.endSpec.label(t.isTr), ''],
    q(t('Toplam boru boyu', 'Total pipe length'), 'length', r.pipeLen),
    q(t('Düz boru kaybı', 'Pipe loss'), 'head', r.hMajor),
    q(t('Ekipman kaybı', 'Fitting loss'), 'head', r.hMinor),
    q(t('Toplam sürtünme kaybı', 'Total friction loss'), 'head', r.hLoss),
    q(t('Sürtünme kaybı', 'Friction loss'), 'pressure', r.lossBar),
    q(t('Kot farkı', 'Elevation'), 'elevation', r.hStatic),
    q(t('Basınç farkı', 'Pressure difference'), 'head', r.hPressure),
    q(t('Gerekli basma yüksekliği (Hm)', 'Required pump head (Hm)'), 'head', r.hTotal),
    q(t('Hm (basınç farkı)', 'Hm (pressure difference)'), 'pressure', r.rho * gravity * r.hTotal / 1e5),
    q(t('Hidrolik güç', 'Hydraulic power'), 'power', r.pHyd),
    [t('Pompa verimi', 'Pump efficiency'), p.pumpEff, '%'],
    q(t('Mil gücü', 'Shaft power'), 'power', r.pShaft),
    q(t('Çıkış hızı', 'Outlet velocity'), 'velocity', r.vOut),
    q(t('Önerilen hız (alt)', 'Recommended velocity (min)'), 'velocity', band.min),
    q(t('Önerilen hız (üst)', 'Recommended velocity (max)'), 'velocity', band.max),
    if (vst != null) ...[
      q(t('En düşük hız', 'Lowest velocity'), 'velocity', vst.vMin),
      q(t('En yüksek hız', 'Highest velocity'), 'velocity', vst.vMax),
      [t('Bant dışı boru boyu payı', 'Pipe length outside the band'), vst.shareOut * 100, '%'],
    ],
    [
      '${t('Hat başı basıncı', 'Pressure at start')} (${pressureRefWord(s, isTr: t.isTr)})',
      u.pressure(p.p1Bar),
      u.pressureSym
    ],
    [
      '${t('Hat sonu basıncı (istenen)', 'Pressure at end (required)')} (${pressureRefWord(s, isTr: t.isTr)})',
      u.pressure(p.p2Bar),
      u.pressureSym
    ],
    if (r.branched) [t('Kritik hat', 'Critical line'), lineLabel(t, r.critical), ''],
    if (p.notes.isNotEmpty) [t('Notlar', 'Notes'), p.notes, ''],
    <Object?>[],
    [pressureRefNote(s, isTr: t.isTr)],
  ];

  String status(double v) => v < band.min
      ? t('bant altı', 'below band')
      : v > band.max
          ? t('bant üstü', 'above band')
          : t('bantta', 'in band');

  final segments = <List<Object?>>[
    [
      '#',
      t('Eleman', 'Element'),
      t('Özellik', 'Spec'),
      '${t('Boy', 'Length')} (${u.sym('length')})',
      '${t('İç çap', 'Inner diameter')} (${u.sym('diameter')})',
      '${t('Hız', 'Velocity')} (${u.sym('velocity')})',
      'Re',
      'f',
      '${t('Birim kayıp', 'Unit loss')} (${u.unitLoss})',
      '${t('Kot farkı', 'Elevation')} (${u.sym('elevation')})',
      '${t('Kayıp', 'Loss')} hf (${u.sym('head')})',
      t('Hız durumu', 'Velocity status'),
    ],
    for (final (:no, :title, :sub, row: x, onPath: _) in rows.where((e) => e.row.el.type == 'pipe'))
      [
        int.tryParse(no) ?? no,
        title,
        sub,
        u.v('length', x.len),
        u.v('diameter', x.dMm),
        u.v('velocity', x.v),
        x.re,
        x.f > 0 ? x.f : null,
        unitLossPer100(x),
        u.v('elevation', x.dz),
        u.v('head', x.hf),
        status(x.v),
      ],
  ];

  final fittings = <List<Object?>>[
    [
      '#',
      t('Eleman', 'Element'),
      t('Özellik', 'Spec'),
      '${t('Çap', 'Diameter')} (${u.sym('diameter')})',
      '${t('Hız', 'Velocity')} (${u.sym('velocity')})',
      'K',
      '${t('Kayıp', 'Loss')} hf (${u.sym('head')})',
      '${t('Toplam kayıp payı', 'Share of total loss')} (%)',
    ],
    for (final (:no, :title, :sub, row: x, :onPath) in rows.where((e) => e.row.el.type != 'pipe'))
      [
        int.tryParse(no) ?? no,
        title,
        sub,
        u.v('diameter', x.dMm),
        u.v('velocity', x.v),
        x.k,
        u.v('head', x.hf),
        onPath && r.hLoss > 0 ? x.hf / r.hLoss * 100 : null,
      ],
  ];

  final profile = <List<Object?>>[
    stationHeader(t, settings: s),
    for (final st in stations)
      [
        u.v('length', st.x),
        u.v('head', st.hInterval),
        u.v('head', st.hCum),
        u.v('elevation', st.z),
        u.pressure(st.pBar),
        u.v('head', st.head),
        u.v('velocity', st.v),
      ],
    <Object?>[],
    [pressureRefNote(s, isTr: t.isTr)],
  ];

  return [
    XlsxSheet(t('Özet', 'Summary'), rows: summary),
    if (branches.isNotEmpty) XlsxSheet(t('Kollar', 'Branches'), rows: branches),
    XlsxSheet(t('Borular', 'Segments'), rows: segments),
    XlsxSheet(t('Ekipmanlar', 'Fittings'), rows: fittings),
    XlsxSheet(t('Hat profili', 'Line profile'), rows: profile),
    if (bom.items.isNotEmpty) XlsxSheet(t('Malzeme listesi', 'Material list'), rows: bomTable(t, bom)),
  ];
}

/// Saves the friction report as an xlsx workbook ([buildReportSheets]).
Future<void> exportReportXlsx(
    BuildContext context, Project p, CalcResult r, List<Station> stations) {
  final t = T.of(context);
  final s = settingsOf(context);
  return saveXlsx(context, '${safeFileName(p.name)}_${t('rapor', 'report')}',
      buildReportSheets(t, s, p, r, stations));
}

// ------------------------------------------------------------------- pdf --

List<double> _ticks(double lo, double hi, int n) {
  final range = hi - lo;
  if (range <= 0) return [lo, lo + 1];
  final raw = range / n;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / mag;
  final st = (f < 1.5 ? 1 : f < 3 ? 2 : f < 7 ? 5 : 10) * mag;
  final out = <double>[];
  for (var v = (lo / st).floor() * st; v <= hi + st * 0.999; v += st) {
    out.add(double.parse(v.toStringAsFixed(6)));
  }
  return out;
}

/// Sections of the friction PDF report (ids `f.*`). Page size, font scale,
/// company, author and logo come from [settings] through [PdfKit]; the velocity
/// band, advisor limits and pressure reference also follow the settings.
List<ReportSection> frictionPdfSections(
    T t, AppSettings settings, Project p, CalcResult r, Uint8List? isoPng,
    {double? step}) {
  final fs = settings.report.fontScale;
  double f(double v) => v * fs;
  final band = projectBand(p, settings);
  final u = FrictionUnits.of(settings, p);
  final warn = warnings(t, p, r, vMin: band.min, vMax: band.max, u: u);
  final fv = FrictionView.of(p);
  final st = step ?? fv.step;
  final ph = pumpHeadFor(lineRoleOf(p), r);
  final stations =
      r.rows.isEmpty ? const <Station>[] : lossProfile(r, step: st, p1Bar: p.p1Bar, pumpHead: ph);
  final grade = profileInUnits(gradeLines(r, p1Bar: p.p1Bar, pumpHead: ph), u);
  final (adv, trig) = reportAdvice(p, r, settings: settings);
  final curve = systemCurve(p, n: 8);
  final refWord = pressureRefWord(settings, isTr: t.isTr);
  String pv(double gaugeBar) => t.trim(u.pressure(gaugeBar));
  const blue = PdfColor.fromInt(0xFF2563EB);
  const slate = PdfColor.fromInt(0xFF64748B);

  final branches = lineSummary(t, p, r, u);
  final bom = buildBom(t, r, u);
  final technical = FrictionView.of(p).technical;
  pw.Widget? profileChart;
  if (grade.length >= 2) {
    var lo = double.infinity, hi = -double.infinity;
    for (final g in grade) {
      lo = math.min(lo, math.min(g.z, math.min(g.hgl, g.egl)));
      hi = math.max(hi, math.max(g.z, math.max(g.hgl, g.egl)));
    }
    final ys = _ticks(lo, hi, 4);
    final xs = _ticks(0, math.max(grade.last.x, 1), 6);
    pw.LineDataSet set(double Function(GradePoint) fn, PdfColor c, double w, {bool surface = false}) =>
        pw.LineDataSet(
          data: [for (final g in grade) pw.PointChartValue(g.x, fn(g))],
          color: c,
          lineWidth: w,
          drawPoints: false,
          drawSurface: surface,
          surfaceColor: c,
          surfaceOpacity: 0.15,
        );
    String fmt(num v) => t.trim(v.toDouble());
    profileChart = pw.SizedBox(
      height: 190,
      child: pw.Chart(
        grid: pw.CartesianGrid(
          xAxis: pw.FixedAxis(xs,
              format: fmt,
              textStyle: pw.TextStyle(fontSize: f(7), color: pdfGrey),
              divisions: true,
              divisionsColor: pdfLine,
              divisionsWidth: 0.4),
          yAxis: pw.FixedAxis(ys,
              format: fmt,
              textStyle: pw.TextStyle(fontSize: f(7), color: pdfGrey),
              divisions: true,
              divisionsColor: pdfLine,
              divisionsWidth: 0.4),
        ),
        datasets: [
          set((g) => g.z, slate, 1, surface: true),
          set((g) => g.hgl, blue, 1.4),
          set((g) => g.egl, pdfNavy, 1.8),
        ],
      ),
    );
  }
  pw.Widget legendKey(PdfColor c, String s) => pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.Container(width: 14, height: 2, color: c),
        pw.SizedBox(width: 4),
        pw.Text(s, style: pw.TextStyle(fontSize: f(7.5), color: pdfGrey)),
        pw.SizedBox(width: 12),
      ]);
  pw.Widget line(String s, {double size = 9, PdfColor? color}) => pw.Text(pdfSafe(s),
      style: pw.TextStyle(fontSize: f(size), color: color));

  return [
    ReportSection(
      id: 'f.io',
      title: t('Girdiler ve sonuçlar', 'Inputs and results'),
      showTitle: false,
      build: (k) => [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            k.sectionTitle(t('Girdiler', 'Inputs')),
            k.kvTable([
              (t('Akışkan', 'Fluid'), fluidLabel(t, p, u)),
              (t('Yoğunluk', 'Density'), u.nu(t, 'density', r.rho, 1)),
              (t('Kin. viskozite', 'Kin. viscosity'), u.nu(t, 'kinvisc', r.nu * 1e6, 3)),
              (t('Hat başı borusu', 'Starting pipe'), p.startSpec.label(t.isTr)),
              (t('Hat sonu borusu', 'Ending pipe'), r.endSpec.label(t.isTr)),
              ('${t('Basınç (baş › son)', 'Pressure (start › end)')} · $refWord',
                  '${pv(p.p1Bar)} › ${pv(p.p2Bar)} ${u.pressureSym}'),
            ]),
          ])),
          pw.SizedBox(width: 20),
          pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            k.sectionTitle(t('Sonuçlar', 'Results')),
            k.kvTable([
              (t('Toplam boru boyu', 'Total pipe length'), u.nu(t, 'length', r.pipeLen)),
              (t('Düz boru kaybı', 'Pipe loss'), u.nu(t, 'head', r.hMajor, 3)),
              (t('Ekipman kaybı', 'Fitting loss'), u.nu(t, 'head', r.hMinor, 3)),
              (t('Kot farkı', 'Elevation'), u.nu(t, 'elevation', r.hStatic)),
              (t('Basınç farkı', 'Pressure diff.'), u.nu(t, 'head', r.hPressure)),
              (t('Hidrolik güç', 'Hydraulic power'),
                  '${u.nu(t, 'power', r.pHyd)} (η ${t.trim(p.pumpEff)}%)'),
            ]),
          ])),
        ]),
      ],
    ),
    if (warn.isNotEmpty)
      ReportSection(
        id: 'f.warn',
        title: t('Uyarılar', 'Warnings'),
        showTitle: false,
        build: (k) => [k.warningBox(warn)],
      ),
    if (isoPng != null)
      ReportSection(
        id: 'f.iso',
        title: t('İzometri (ölçeksiz)', 'Isometric (not to scale)'),
        build: (k) => [k.imageBlock(isoPng, height: technical ? 340 : 250)],
      ),
    if (bom.items.isNotEmpty)
      ReportSection(
        id: 'f.bom',
        title: t('Malzeme listesi', 'Material list'),
        build: (k) {
          final rows = bomTable(t, bom, text: true);
          return [
            k.dataTable(
              headers: [for (final h in rows.first) '$h'],
              rows: [
                for (final row in rows.skip(1)) [for (final c in row) '$c']
              ],
              numeric: const {1},
              flex: const {0: 0.6, 1: 1.1, 2: 1.4, 3: 3.4, 4: 2.4, 5: 1.4},
            ),
            pw.SizedBox(height: 4),
            line(bomNote(t), size: 8, color: pdfGrey),
          ];
        },
      ),
    if (branches.isNotEmpty)
      ReportSection(
        id: 'f.lines',
        title: t('Kollar', 'Branches'),
        build: (k) => [
          k.dataTable(
            headers: [for (final h in branches.first) '$h'],
            rows: [
              for (final row in branches.skip(1))
                [for (final c in row) c is num ? t.n(c.toDouble(), 2) : '$c'],
            ],
            numeric: const {2, 3, 4, 5, 6, 7},
          ),
          pw.SizedBox(height: 4),
          line(criticalNote(t, r), size: 8, color: pdfGrey),
        ],
      ),
    if (r.rows.isNotEmpty)
      ReportSection(
        id: 'f.vel',
        title: t('Hızlar', 'Velocities'),
        build: (k) => [
          for (final l in velocitySummaryLines(t, p, r, settings: settings)) line(l),
        ],
      ),
    if (r.rows.isNotEmpty)
      ReportSection(
        id: 'f.adv',
        title: t('Öneriler', 'Suggestions'),
        build: (k) => [
          if (trig.isEmpty)
            line(
                t('Hat dengeli: hız ve kayıplar önerilen sınırlar içinde.',
                    'Line looks balanced: velocities and losses are within the recommended limits.'),
                color: pdfGrey)
          else ...[
            for (final g in trig.take(4))
              line('• ${triggerText(t, g, settings: settings)}', size: 8.5, color: g.strong ? PdfColors.red800 : pdfGrey),
            pw.SizedBox(height: 4),
            if (adv.isEmpty)
              line(t('Güvenli bir iyileştirme bulunamadı.', 'No safe improvement found.'),
                  color: pdfGrey)
            else
              k.dataTable(
                headers: [
                  t('Öneri', 'Suggestion'),
                  t('Gerekçe', 'Reason'),
                  'Hm (${u.sym('head')})',
                  t('Kazanç', 'Gain'),
                ],
                rows: [
                  for (final a in adv)
                    [
                      adviceTitle(t, a),
                      adviceReason(t, a, settings: settings),
                      '${u.n(t, 'head', a.hmBefore)} › ${u.n(t, 'head', a.hmAfter)}',
                      '-${u.nu(t, 'head', a.gain)}',
                    ]
                ],
                numeric: const {2, 3},
                flex: const {0: 3.2, 1: 3.2, 2: 1.6, 3: 1.4},
              ),
          ],
        ],
      ),
    ReportSection(
      id: 'f.elements',
      title: t('Eleman dökümü', 'Element breakdown'),
      build: (k) => [
        k.dataTable(
          headers: ['#', t('Eleman', 'Element'), t('Özellik', 'Spec'), 'D ${u.sym('diameter')}', 'v ${u.sym('velocity')}', 'Re', 'f', 'K', 'hf ${u.sym('head')}'],
          rows: [
            for (final (:no, :title, :sub, row: x, onPath: _) in breakdownRows(t, r, u))
              [
                no,
                title,
                sub,
                u.n(t, 'diameter', x.dMm, 1),
                u.n(t, 'velocity', x.v),
                t.n(x.re, 0),
                x.f > 0 ? t.n(x.f, 4) : '',
                x.el.type == 'pipe' ? '' : t.n(x.k, 3),
                u.n(t, 'head', x.hf, 3),
              ],
          ],
          numeric: const {3, 4, 5, 6, 7, 8},
        ),
      ],
    ),
    if (profileChart != null)
      ReportSection(
        id: 'f.profile',
        title: '${profileTitle(t, r)} · ${t('her', 'every')} ${u.trimU(t, 'length', st)}',
        build: (k) => [
          pw.Row(children: [
            legendKey(pdfNavy, t('Enerji çizgisi (EGL)', 'Energy grade line (EGL)')),
            legendKey(blue, t('Hidrolik eğim (HGL)', 'Hydraulic grade line (HGL)')),
            legendKey(slate, t('Boru kotu', 'Pipe elevation')),
            pw.Text('x: ${t('konum', 'position')} (${u.sym('length')}), y: ${t('kot / yük', 'elevation / head')} (${u.sym('head')})',
                style: pw.TextStyle(fontSize: f(7.5), color: pdfGrey)),
          ]),
          pw.SizedBox(height: 4),
          profileChart!,
          pw.SizedBox(height: 8),
          k.dataTable(
            headers: stationHeader(t, settings: settings),
            rows: stationRows(t, stations.take(300).toList(), settings: settings),
            numeric: const {0, 1, 2, 3, 4, 5, 6},
            fontSize: 7.5,
          ),
          if (stations.length > 300)
            line(
                t('İlk 300 istasyon; tamamı CSV dışa aktarımında.',
                    'First 300 stations; the CSV export has all of them.'),
                size: 7.5,
                color: pdfGrey),
        ],
      ),
    if (curve.isNotEmpty)
      ReportSection(
        id: 'f.curve',
        title: t('Sistem eğrisi noktaları', 'System curve points'),
        build: (k) => [
          k.dataTable(
            headers: ['Q (${u.flowSym})', for (final c in curve) t.trim(u.flowSi(c.$1), 2)],
            rows: [
              ['H (${u.sym('head')})', for (final c in curve) u.n(t, 'head', c.$2)]
            ],
            numeric: {for (var i = 1; i <= curve.length; i++) i},
          ),
        ],
      ),
    if (p.notes.isNotEmpty)
      ReportSection(
        id: 'f.notes',
        title: t('Notlar', 'Notes'),
        build: (k) => [line(p.notes)],
      ),
    ReportSection(
      id: 'f.method',
      title: t('Yöntem', 'Method'),
      showTitle: false,
      build: (k) => [
        k.note(t(
            'Yöntem: Darcy-Weisbach + Colebrook-White; ekipman kayıpları K = n·fT (Crane TP-410). Sonuçlar ön tasarım içindir.',
            'Method: Darcy-Weisbach + Colebrook-White; fitting losses K = n·fT (Crane TP-410). Results are for preliminary design.')),
        k.note(pressureRefNote(settings, isTr: t.isTr)),
      ],
    ),
  ];
}

/// Friction report as PDF bytes. Uses [PdfKit]: A4 / Letter, font scale, company,
/// author and logo come from [settings] (`AppSettings.report`); [include] limits
/// the section ids (`f.*`, see [frictionPdfSections]); null = the sections not
/// hidden in the settings.
Future<Uint8List> buildPdf(T t, Project p, CalcResult r, Uint8List? isoPng,
    {double? step, AppSettings? settings, Set<String>? include}) async {
  final s = settings ?? AppSettings();
  final sections = frictionPdfSections(t, s, p, r, isoPng, step: step);
  final u = FrictionUnits.of(s, p);
  final kit = await PdfKit.load(t, settings: s);
  return kit.build(
    title: t('SÜRTÜNME KAYBI HESAP RAPORU', 'FRICTION LOSS CALCULATION REPORT'),
    project: p.name,
    sections: sections,
    include: include,
    summary: [
      kit.summaryBand([
        (t('Debi', 'Flow'), u.flowText(t, p.flow)),
        (t('Basma yüksekliği Hm', 'Pump head Hm'), u.nu(t, 'head', r.hTotal)),
        (t('Sürtünme kaybı', 'Friction loss'), u.nu(t, 'head', r.hLoss)),
        (t('Mil gücü', 'Shaft power'), u.nu(t, 'power', r.pShaft)),
      ]),
    ],
  );
}

/// PDF-safe text (characters missing from the embedded font are replaced).
String pdfSafeA(String s) => pdfSafe(s).replaceAll('’', "'");

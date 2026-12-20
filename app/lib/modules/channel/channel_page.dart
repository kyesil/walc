import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/settings.dart';
import '../../core/units.dart' as units;
import '../../data/store.dart';
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/image_copy.dart';
import '../../ui/module_scaffold.dart';
import '../../ui/unit_field.dart';
import '../../ui/xlsx_kit.dart';
import '../tank/tank_data.dart';
import 'channel_core.dart';
import 'channel_data.dart';
import 'channel_painters.dart';
import 'channel_report.dart';
import 'channel_state.dart';
import 'k_widgets.dart';
import 'plot_painter.dart';

/// Açık kanal / kısmi dolu boru / savak modülü (KT-001 … KT-021, KT-034 … KT-037).
class ChannelPage extends StatefulWidget {
  const ChannelPage({super.key, required this.projectId});
  final String projectId;

  @override
  State<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends State<ChannelPage> {
  ChannelState? _st;
  Project? _p;
  Timer? _save;
  Store? _store;

  /// Kesit / savak çiziminin görüntü olarak kopyalanacak alanı.
  final _secKey = GlobalKey(debugLabel: 'channel.drawing');
  final _weirKey = GlobalKey(debugLabel: 'weir.drawing');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.read(context);
    if (_st == null) {
      _p = _store!.byId(widget.projectId);
      _st = ChannelState.fromJson(_p?.ext['channel']);
    }
  }

  @override
  void dispose() {
    if (_save?.isActive ?? false) {
      _save!.cancel();
      _flush();
    }
    super.dispose();
  }

  bool get _canEdit {
    final p = _p, store = _store;
    return p != null && store != null && store.canEdit(p);
  }

  void _flush() {
    final p = _p, store = _store;
    if (p == null || store == null || !store.canEdit(p)) return;
    p.ext['channel'] = _st!.toJson();
    store.touch(p);
  }

  /// Değişikliği uygula: anında yeniden hesap, kısa gecikmeyle kaydet.
  void _ch(VoidCallback f) {
    setState(f);
    if (!_canEdit) return;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 500), _flush);
  }

  String? _u(String key) => _st!.units[key];
  void _setU(String key, String id) => _ch(() => _st!.units[key] = id);

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final st = _st!;
    final p = _p;
    final title = p == null
        ? t('Açık kanal', 'Open channel')
        : (p.name.isEmpty ? t('Açık kanal', 'Open channel') : p.name);
    final accent = cs.brightness == Brightness.dark
        ? const Color(0xFF7DD3FC)
        : const Color(0xFF0369A1);

    late List<Widget> inputs, results;
    late ChannelReport report;
    if (st.tab == 'weir') {
      final o = solveWeir(st.weir);
      inputs = _weirInputs(t, st.weir);
      results = _weirResults(t, cs, st.weir, o);
      report = weirReport(t, settingsOf(context), st.weir, o);
    } else {
      final c = st.active;
      final o = solveCase(c);
      inputs = _caseInputs(t, cs, c, o);
      results = _caseResults(t, cs, c, o);
      report = caseReport(t, settingsOf(context), c, o, pipe: st.tab == 'pipe');
    }

    return ModuleScaffold(
      title: title,
      accent: accent,
      actions: [
        IconButton(
          tooltip: t('Sonuçları kopyala', 'Copy results'),
          icon: const Icon(Icons.copy_all_outlined),
          onPressed: () => copyText(context, report.toText()),
        ),
        PopupMenuButton<String>(
          tooltip: t('Dışa aktar', 'Export'),
          icon: const Icon(Icons.ios_share),
          onSelected: (v) => _export(v, report, p),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'csv',
              child: ListTile(
                leading: const Icon(Icons.table_chart_outlined),
                title: Text(
                  t('CSV (sonuçlar + eğri)', 'CSV (results + curve)'),
                ),
              ),
            ),
            PopupMenuItem(
              value: 'xlsx',
              child: ListTile(
                leading: const Icon(Icons.grid_on_outlined),
                title: Text(t('Excel (xlsx)', 'Excel (xlsx)')),
              ),
            ),
            PopupMenuItem(
              value: 'pdf',
              child: ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: Text(t('PDF rapor', 'PDF report')),
              ),
            ),
          ],
        ),
      ],
      bottom: NavigationBar(
        selectedIndex: const ['channel', 'pipe', 'weir'].indexOf(st.tab),
        onDestinationSelected: (i) =>
            _ch(() => st.tab = const ['channel', 'pipe', 'weir'][i]),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.water_outlined),
            label: t('Kanal', 'Channel'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.circle_outlined),
            label: t('Kısmi dolu boru', 'Part-full pipe'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.waves),
            label: t('Savak', 'Weir'),
          ),
        ],
      ),
      inputs: [
        if (p != null && !_canEdit)
          NoteBox(
            t(
              'Salt okunur proje: değişiklikler kaydedilmez.',
              'Read-only project: changes are not saved.',
            ),
            level: ResultLevel.normal,
            icon: Icons.lock_outline,
          ),
        ...inputs,
      ],
      results: results,
    );
  }

  /// Görüntü dosya adı gövdesi (proje adı, yoksa [fallback]).
  String _fileBase(String fallback) =>
      safeFileName(_p?.name ?? '', fallback: fallback);

  Future<void> _export(String kind, ChannelReport r, Project? p) async {
    final t = T.of(context);
    final name = safeFileName(p?.name ?? '', fallback: 'kanal');
    if (kind == 'csv') {
      await saveText(context, '$name.csv', r.toCsvText(t));
    } else if (kind == 'xlsx') {
      await saveXlsx(context, name, r.toXlsxSheets(t, settingsOf(context)));
    } else {
      await exportChannelPdf(context, r, projectName: p?.name ?? '');
    }
  }

  // -------------------------------------------------------------------------
  // Kanal / boru girdileri
  // -------------------------------------------------------------------------

  String _secName(T t, String s) => switch (s) {
    'rect' => t('Dikdörtgen', 'Rectangular'),
    'trap' => t('Trapez', 'Trapezoidal'),
    'tri' => t('V (üçgen)', 'V (triangular)'),
    'tube' => t('Kapalı dikdörtgen', 'Closed box'),
    _ => t('Daire boru', 'Circular pipe'),
  };

  String _solveName(T t, String s) => switch (s) {
    'flow' => t('Debi', 'Flow'),
    'depth' => t('Su derinliği', 'Water depth'),
    'slope' => t('Eğim', 'Slope'),
    'size' => t('Boyut', 'Size'),
    _ => t('Manning n', 'Manning n'),
  };

  List<Widget> _caseInputs(
    T t,
    ColorScheme cs,
    SectionCase c,
    ChannelOutcome o,
  ) {
    final solving = c.solve;
    final pipe = c.sec == 'circ';
    final solvedSec = o.section;
    Widget gap() => const SizedBox(height: 12);

    final dims = <Widget>[];
    void dimField(
      String key,
      String label,
      double value,
      ValueChanged<double> set, {
      String qty = 'length',
      bool sizeSolved = false,
      double? solved,
      String? helper,
      double min = 0,
      bool exclusive = true,
    }) {
      dims.add(
        UnitField(
          key: ValueKey('${c.sec}.$key.${sizeSolved ? 's' : 'i'}'),
          quantity: qty,
          si: sizeSolved ? solved : value,
          enabled: !sizeSolved,
          label: sizeSolved
              ? '$label · ${t('hesaplanan', 'calculated')}'
              : label,
          helper: helper,
          min: min,
          minExclusive: exclusive,
          unit: _u('in.$key'),
          onUnitChanged: (u) => _setU('in.$key', u),
          onChanged: (v) {
            if (v != null) _ch(() => set(v));
          },
        ),
      );
      dims.add(gap());
    }

    void zField(
      String key,
      String label,
      double value,
      ValueChanged<double> set,
    ) {
      dims.add(
        NumField(
          key: ValueKey('${c.sec}.$key'),
          value: value,
          label: label,
          suffix: t('Y:D', 'H:V'),
          helper: t(
            'Şev: yatay / düşey (1 → 45°)',
            'Side slope: horizontal / vertical (1 → 45°)',
          ),
          min: 0,
          onChanged: (v) {
            if (v != null) _ch(() => set(v));
          },
        ),
      );
      dims.add(gap());
    }

    final sizeSolved = solving == 'size';
    switch (c.sec) {
      case 'circ':
        dimField(
          'd',
          t('İç çap D', 'Internal diameter D'),
          c.d,
          (v) => c.d = v,
          qty: 'diameter',
          sizeSolved: sizeSolved,
          solved: solvedSec?.diameter,
        );
      case 'tube':
        dimField(
          'b',
          t('İç genişlik b', 'Internal width b'),
          c.b,
          (v) => c.b = v,
          qty: 'diameter',
          sizeSolved: sizeSolved,
          solved: solvedSec?.width,
        );
        dimField(
          'h',
          t('İç yükseklik', 'Internal height'),
          c.h,
          (v) => c.h = v,
          qty: 'diameter',
        );
      case 'rect':
        dimField(
          'b',
          t('Kanal genişliği b', 'Channel width b'),
          c.b,
          (v) => c.b = v,
          sizeSolved: sizeSolved,
          solved: solvedSec?.width,
        );
        dimField(
          'h',
          t(
            'Kanal derinliği (0 = belirtilmedi)',
            'Channel depth (0 = not given)',
          ),
          c.h,
          (v) => c.h = v,
          exclusive: false,
          helper: t(
            'Hava payı denetimi ve çizim için',
            'For freeboard check and drawing',
          ),
        );
      case 'trap':
        dimField(
          'b',
          t('Taban genişliği b', 'Bottom width b'),
          c.b,
          (v) => c.b = v,
          sizeSolved: sizeSolved,
          solved: solvedSec?.width,
        );
        zField(
          'zl',
          t('Sol şev z', 'Left side slope z'),
          c.zl,
          (v) => c.zl = v,
        );
        zField(
          'zr',
          t('Sağ şev z', 'Right side slope z'),
          c.zr,
          (v) => c.zr = v,
        );
        dimField(
          'h',
          t(
            'Kanal derinliği (0 = belirtilmedi)',
            'Channel depth (0 = not given)',
          ),
          c.h,
          (v) => c.h = v,
          exclusive: false,
        );
      case 'tri':
        zField(
          'zl',
          t('Sol şev z', 'Left side slope z'),
          c.zl,
          (v) => c.zl = v,
        );
        zField(
          'zr',
          t('Sağ şev z', 'Right side slope z'),
          c.zr,
          (v) => c.zr = v,
        );
        dimField(
          'h',
          t(
            'Kanal derinliği (0 = belirtilmedi)',
            'Channel depth (0 = not given)',
          ),
          c.h,
          (v) => c.h = v,
          exclusive: false,
        );
    }

    final mat = c.material;
    final slopeSolved = solving == 'slope';
    final nSolved = solving == 'n';

    return [
      if (!pipe) ...[
        SectionTitle(t('Kesit', 'Section')),
        ChoiceRow<String>(
          values: const ['rect', 'trap', 'tri', 'tube'],
          selected: c.sec,
          label: (s) => _secName(t, s),
          icon: (s, sel) => SizedBox(
            width: 26,
            height: 20,
            child: CustomPaint(
              painter: SectionIconPainter(
                s,
                sel ? cs.onPrimary : cs.onSurfaceVariant,
              ),
            ),
          ),
          onSelected: (s) => _ch(() {
            c.sec = s;
            if (!c.solves.contains(c.solve)) c.solve = 'flow';
          }),
        ),
      ],
      SectionTitle(t('Hesaplanacak', 'Solve for')),
      ChoiceRow<String>(
        values: c.solves,
        selected: c.solve,
        label: (s) => _solveName(t, s),
        onSelected: (s) => _ch(() => c.solve = s),
      ),
      if (sizeSolved)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            pipe
                ? t(
                    'Verilen debi, eğim ve doluluk oranı için gereken iç çap.',
                    'Internal diameter needed for the given flow, slope and fill ratio.',
                  )
                : c.sec == 'tube' || c.sec == 'rect' || c.sec == 'trap'
                ? t(
                    'Verilen debi, eğim ve su derinliği için gereken genişlik.',
                    'Width needed for the given flow, slope and water depth.',
                  )
                : '',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ),
      SectionTitle(t('Ölçüler', 'Dimensions')),
      ...dims,
      SectionTitle(t('Pürüzlülük', 'Roughness')),
      _ManningTile(
        material: mat,
        n: nSolved ? o.n : c.n,
        solved: nSolved,
        onPick: () async {
          final m = await showManningPicker(context, c.nId);
          if (m != null) {
            _ch(() {
              c.nId = m.id;
              c.n = m.n;
            });
          }
        },
      ),
      gap(),
      if (!nSolved)
        NumField(
          key: ValueKey('n.${c.nId}.${c.sec}'),
          value: c.n,
          label: t('Manning n (elle düzeltilebilir)', 'Manning n (editable)'),
          suffix: 's/m^⅓',
          min: 0.005,
          max: 0.2,
          helper: mat == null
              ? t('Elle girilen değer', 'Manual value')
              : t(
                  'Aralık ${t.trim(mat.nMin)} – ${t.trim(mat.nMax)}',
                  'Range ${t.trim(mat.nMin)} – ${t.trim(mat.nMax)}',
                ),
          onChanged: (v) {
            if (v != null) {
              _ch(() {
                c.n = v;
                if (mat != null && (v - mat.n).abs() > 1e-12) c.nId = '';
              });
            }
          },
        ),
      SectionTitle(t('Eğim', 'Slope')),
      if (slopeSolved)
        NoteBox(
          t(
            'Eğim hesaplanıyor; sonuç panelinde.',
            'Slope is being solved; see results.',
          ),
          level: ResultLevel.normal,
        )
      else ...[
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'slope', label: Text(t('Eğim', 'Slope'))),
            ButtonSegment(
              value: 'drop',
              label: Text(t('Uzunluk + düşü', 'Length + drop')),
            ),
          ],
          selected: {c.slopeMode},
          onSelectionChanged: (s) => _ch(() {
            final cur = c.effSlope;
            c.slopeMode = s.first;
            if (c.slopeMode == 'drop' && cur > 0) c.drop = cur * c.len;
            if (c.slopeMode == 'slope' && cur > 0) c.slope = cur;
          }),
        ),
        gap(),
        if (c.slopeMode == 'slope')
          UnitField(
            key: const ValueKey('slope'),
            quantity: 'slope',
            si: c.slope,
            label: t('Taban eğimi S', 'Bed slope S'),
            min: 0,
            minExclusive: true,
            helper: '${t('Açı', 'Angle')} ${t.n(slopeAngleDeg(c.slope), 3)}°',
            unit: _u('in.s'),
            onUnitChanged: (u) => _setU('in.s', u),
            onChanged: (v) {
              if (v != null) _ch(() => c.slope = v);
            },
          )
        else ...[
          UnitField(
            key: const ValueKey('len'),
            quantity: 'length',
            si: c.len,
            label: t('Uzunluk L', 'Length L'),
            min: 0,
            minExclusive: true,
            unit: _u('in.len'),
            onUnitChanged: (u) => _setU('in.len', u),
            onChanged: (v) {
              if (v != null) _ch(() => c.len = v);
            },
          ),
          gap(),
          Row(
            children: [
              Expanded(
                child: UnitField(
                  key: const ValueKey('drop'),
                  quantity: 'elevation',
                  si: c.drop,
                  label: t('Düşü (kot farkı)', 'Drop (fall)'),
                  min: 0,
                  minExclusive: true,
                  helper:
                      '${t('Eğim', 'Slope')} ${t.n(c.effSlope * 100, 3)} % · '
                      '${t.n(slopeAngleDeg(c.effSlope), 3)}°',
                  unit: _u('in.drop'),
                  onUnitChanged: (u) => _setU('in.drop', u),
                  onChanged: (v) {
                    if (v != null) _ch(() => c.drop = v);
                  },
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: t('Düşüyü azalt (%10)', 'Reduce drop (10 %)'),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => _ch(() => c.drop = c.drop / 1.1),
              ),
              IconButton(
                tooltip: t('Düşüyü artır (%10)', 'Increase drop (10 %)'),
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => _ch(() => c.drop = c.drop * 1.1),
              ),
            ],
          ),
        ],
      ],
      SectionTitle(t('Akış', 'Flow')),
      if (sizeSolved && pipe)
        UnitField(
          key: const ValueKey('fill'),
          quantity: 'fraction',
          si: c.fill,
          label: t('Doluluk oranı y/D', 'Fill ratio y/D'),
          min: 0.05,
          max: 1,
          helper: t(
            'Kanalizasyon için genelde %50–80',
            'Typically 50–80 % for sewers',
          ),
          unit: _u('in.fill'),
          onUnitChanged: (u) => _setU('in.fill', u),
          onChanged: (v) {
            if (v != null) _ch(() => c.fill = v);
          },
        )
      else
        UnitField(
          key: ValueKey('y.${solving == 'depth'}'),
          quantity: 'level',
          si: solving == 'depth' ? (o.ok ? o.depth : null) : c.y,
          enabled: solving != 'depth',
          label: solving == 'depth'
              ? t(
                  'Normal derinlik y · hesaplanan',
                  'Normal depth y · calculated',
                )
              : t(
                  'Su derinliği y (düzgün akış)',
                  'Water depth y (uniform flow)',
                ),
          min: 0,
          minExclusive: true,
          unit: _u('in.y'),
          onUnitChanged: (u) => _setU('in.y', u),
          onChanged: (v) {
            if (v != null) _ch(() => c.y = v);
          },
        ),
      if (pipe && solving != 'depth' && !sizeSolved)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.vertical_align_top),
              label: Text(
                t(
                  'Azami debi derinliği (≈ 0,938 D)',
                  'Max-flow depth (≈ 0.938 D)',
                ),
              ),
              onPressed: () => _ch(() {
                c.y = circularMaxFlow(c.section, c.n, c.effSlope).depth;
                if (c.solve == 'slope' || c.solve == 'n') return;
                c.solve = 'flow';
              }),
            ),
          ),
        ),
      gap(),
      UnitField(
        key: ValueKey('q.${solving == 'flow'}'),
        quantity: 'flow',
        si: solving == 'flow' ? (o.ok ? o.result!.flow : null) : c.q,
        enabled: solving != 'flow',
        label: solving == 'flow'
            ? t('Debi Q · hesaplanan', 'Flow Q · calculated')
            : t('Debi Q', 'Flow Q'),
        min: 0,
        minExclusive: true,
        unit: _u('in.q'),
        onUnitChanged: (u) => _setU('in.q', u),
        onChanged: (v) {
          if (v != null) _ch(() => c.q = v);
        },
      ),
      const SizedBox(height: 8),
      _ExtrasTile(c: c, unitOf: _u, setUnit: _setU, onChanged: _ch),
    ];
  }

  // -------------------------------------------------------------------------
  // Kanal / boru sonuçları
  // -------------------------------------------------------------------------

  List<Widget> _caseResults(
    T t,
    ColorScheme cs,
    SectionCase c,
    ChannelOutcome o,
  ) {
    if (!o.ok) {
      final msg = o.issues.contains(ChannelIssue.overCapacity)
          ? t(
              'Bu debi, verilen eğim ve kesitte taşınamıyor (normal derinlik yok). Kesiti büyütün ya da eğimi artırın.',
              'This flow cannot be carried by the section at this slope (no normal depth). Enlarge the section or increase the slope.',
            )
          : t(
              'Hesap için ölçüleri, eğimi, n değerini ve debiyi/derinliği pozitif girin.',
              'Enter positive dimensions, slope, n and flow/depth to calculate.',
            );
      return [
        SectionTitle(t('Sonuç', 'Result')),
        NoteBox(
          msg,
          level: o.issues.contains(ChannelIssue.overCapacity)
              ? ResultLevel.error
              : ResultLevel.normal,
        ),
        if (o.section != null && o.section!.isValid)
          KCard(
            title: t('Kesit', 'Section'),
            child: SizedBox(
              height: 200,
              child: CustomPaint(
                painter: CrossSectionPainter(
                  section: o.section!,
                  depth: 0,
                  cs: cs,
                ),
              ),
            ),
          ),
      ];
    }
    final r = o.result!;
    final s = o.section!;
    final rows = caseRows(t, c, o);
    final primaryKey = switch (c.solve) {
      'flow' => 'q',
      'depth' => 'y',
      'slope' => 's',
      'size' => s.kind == SectionKind.circular ? 'd' : 'b',
      _ => 'n',
    };
    final primary = rows.firstWhere(
      (x) => x.key == primaryKey,
      orElse: () => rows.first,
    );
    final rest = rows.where((x) => x != primary && x.key != 'regime').toList();

    final regimeTxt = regimeName(t, r.regime);
    final regimeColor = switch (r.regime) {
      FlowRegime.subcritical => cs.tertiary,
      FlowRegime.supercritical => warningColor(cs),
      FlowRegime.critical => cs.error,
      _ => cs.onSurfaceVariant,
    };
    String fmtDepth(double v) => fmtQ(context, 'level', v, unit: _u('in.y'));
    final widthLbl = switch (s.kind) {
      SectionKind.circular =>
        'D = ${fmtQ(context, 'diameter', s.diameter, unit: _u('in.d'))}',
      SectionKind.triangular =>
        'T = ${fmtQ(context, 'length', r.geometry.topWidth, unit: _u('in.b'))}',
      _ =>
        'b = ${fmtQ(context, s.kind == SectionKind.rectTube ? 'diameter' : 'length', s.width, unit: _u('in.b'))}',
    };

    // Anahtar eğrisi (debi gösterim biriminde)
    final st = settingsOf(context);
    final qUnit = _u('r.q') ?? _u('in.q') ?? st.unitFor('flow');
    final yUnit = _u('in.y') ?? st.unitFor('level');
    double qd(double si) => toSiInv('flow', qUnit, si);
    double yd(double si) => toSiInv('level', yUnit, si);
    final top = s.isClosed
        ? s.depthLimit
        : (s.height > 0
              ? math.max(s.height, o.depth)
              : math.max(o.depth, r.criticalDepth ?? 0) * 1.5);
    final curve = ratingCurve(s, o.n, o.slope, maxDepth: top);

    return [
      SectionTitle(t('Sonuç', 'Result')),
      ResultTile(
        label: primary.label,
        quantity: primary.quantity,
        si: primary.si,
        unitText: primary.unitText,
        digits: primary.digits,
        emphasis: true,
        level: ResultLevel.good,
        unit: _u('r.${primary.key}'),
        onUnitChanged: (u) => _setU('r.${primary.key}', u),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Chip(
            avatar: Icon(Icons.speed, size: 18, color: regimeColor),
            label: Text(
              r.froude.isNaN
                  ? regimeTxt
                  : 'Fr ${t.n(r.froude, 3)} · $regimeTxt',
            ),
            side: BorderSide(color: regimeColor),
          ),
          if (r.fillRatio != null)
            Chip(
              avatar: Icon(
                Icons.water_drop_outlined,
                size: 18,
                color: waterColor(cs),
              ),
              label: Text(
                '${t('Doluluk', 'Fill')} ${t.n(r.fillRatio! * 100, 1)} %',
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      for (final i in o.issues) NoteBox(issueText(t, i, o)),
      KCard(
        title: t('Kesit (ölçekli)', 'Cross-section (to scale)'),
        trailing: CopyImageButton(
          boundaryKey: _secKey,
          fileName: '${_fileBase('kanal')}_kesit',
          pixelRatio: 3,
        ),
        child: Semantics(
          label: t(
            'Kesit çizimi, su derinliği ${fmtDepth(o.depth)}',
            'Cross-section drawing, water depth ${fmtDepth(o.depth)}',
          ),
          child: RepaintBoundary(
            key: _secKey,
            child: SizedBox(
              height: 220,
              child: CustomPaint(
                painter: CrossSectionPainter(
                  section: s,
                  depth: o.depth,
                  criticalDepth: r.criticalDepth,
                  cs: cs,
                  depthLabel: 'y ${fmtDepth(o.depth)}',
                  critLabel: r.criticalDepth == null
                      ? ''
                      : 'y꜀ ${fmtDepth(r.criticalDepth!)}',
                  widthLabel: widthLbl,
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      TileGrid(
        children: [
          for (final x in rest)
            ResultTile(
              label: x.label,
              quantity: x.quantity,
              si: x.si,
              unitText: x.unitText,
              digits: x.digits,
              helper: x.helper,
              unit: _u('r.${x.key}'),
              onUnitChanged: (u) => _setU('r.${x.key}', u),
            ),
        ],
      ),
      const SizedBox(height: 8),
      KCard(
        title: t(
          'Anahtar eğrisi (derinlik – debi)',
          'Rating curve (depth – flow)',
        ),
        child: SizedBox(
          height: 240,
          child: CustomPaint(
            painter: PlotPainter(
              points: [for (final p in curve) Offset(qd(p.flow), yd(p.depth))],
              xLabel:
                  '${t('Debi', 'Flow')} [${units.unitSymbol('flow', qUnit)}]',
              yLabel: 'y [${units.unitSymbol('level', yUnit)}]',
              cs: cs,
              fmtX: (v) => fmtNum(t, v, 2),
              fmtY: (v) => fmtNum(t, v, 2),
              marker: Offset(qd(r.flow), yd(o.depth)),
              markerLabel: t('çalışma', 'duty'),
              extraMarker: r.maxFlow == null
                  ? null
                  : Offset(qd(r.maxFlow!.maxFlow), yd(r.maxFlow!.depth)),
              extraLabel: r.maxFlow == null ? null : 'Q max',
              textScale: MediaQuery.textScalerOf(context)
                  .scale(1)
                  .clamp(1.0, 1.4),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      ..._extrasResults(t, c, o),
      NoteBox(
        t(
          'Manning yöntemi düzgün akış ve su (veya suya benzer akışkan) için yaklaşıktır; basınçlı akış için Tek boru modülünü kullanın.',
          'Manning is approximate, for uniform flow of water (or water-like liquids); use the Single pipe module for pressurised flow.',
        ),
        level: ResultLevel.normal,
      ),
    ];
  }

  List<Widget> _extrasResults(T t, SectionCase c, ChannelOutcome o) {
    final v = caseVolume(c, o);
    if (v == null) return const [];
    return [
      KCard(
        title: t(
          'Hacim, ağırlık ve uzama (L = ${t.trim(c.len)} m)',
          'Volume, weight and expansion (L = ${t.trim(c.len)} m)',
        ),
        child: TileGrid(
          children: [
            for (final x in volumeRows(t, c, o))
              ResultTile(
                label: x.label,
                quantity: x.quantity,
                si: x.si,
                unit: _u('r.${x.key}'),
                onUnitChanged: (u) => _setU('r.${x.key}', u),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
    ];
  }

  // -------------------------------------------------------------------------
  // Savak
  // -------------------------------------------------------------------------

  String _weirName(T t, String k) => switch (k) {
    'rectS' => t('Daralmasız dikdörtgen', 'Suppressed rectangular'),
    'cip' => t('Trapez (1:4)', 'Trapezoidal (1:4)'),
    'vn' => t('Üçgen (V-çentik)', 'Triangular (V-notch)'),
    _ => t('Uç daralmalı dikdörtgen', 'Contracted rectangular'),
  };

  List<Widget> _weirInputs(T t, WeirCase w) {
    final vn = w.kind == 'vn';
    Widget gap() => const SizedBox(height: 12);
    return [
      SectionTitle(t('Savak tipi', 'Weir type')),
      ChoiceRow<String>(
        values: const ['rectC', 'rectS', 'cip', 'vn'],
        selected: w.kind,
        label: (k) => _weirName(t, k),
        onSelected: (k) => _ch(() => w.kind = k),
      ),
      SectionTitle(t('Hesaplanacak', 'Solve for')),
      ChoiceRow<String>(
        values: const ['flow', 'head'],
        selected: w.solve,
        label: (s) => s == 'flow' ? t('Debi', 'Flow') : t('Su yükü', 'Head'),
        onSelected: (s) => _ch(() => w.solve = s),
      ),
      SectionTitle(t('Ölçüler', 'Dimensions')),
      if (!vn) ...[
        UnitField(
          key: const ValueKey('w.len'),
          quantity: 'length',
          si: w.len,
          label: w.kind == 'rectS'
              ? t(
                  'Savak genişliği L (= kanal genişliği)',
                  'Crest length L (= channel width)',
                )
              : t('Savak ağzı genişliği L', 'Crest length L'),
          min: 0,
          minExclusive: true,
          unit: _u('w.len'),
          onUnitChanged: (u) => _setU('w.len', u),
          onChanged: (v) {
            if (v != null) _ch(() => w.len = v);
          },
        ),
        gap(),
      ] else ...[
        NumField(
          key: const ValueKey('w.angle'),
          value: w.angle,
          label: t('Çentik açısı θ', 'Notch angle θ'),
          suffix: '°',
          min: 10,
          max: 150,
          onChanged: (v) {
            if (v != null) _ch(() => w.angle = v);
          },
        ),
        gap(),
        NumField(
          key: const ValueKey('w.cd'),
          value: w.cd,
          label: t('Boşaltma katsayısı Cd', 'Discharge coefficient Cd'),
          min: 0.3,
          max: 1,
          helper: t(
            'Tam daralmalı V-çentik için ≈ 0,58',
            '≈ 0.58 for a fully contracted V-notch',
          ),
          onChanged: (v) {
            if (v != null) _ch(() => w.cd = v);
          },
        ),
        gap(),
      ],
      if (w.solve == 'flow')
        UnitField(
          key: const ValueKey('w.head'),
          quantity: 'level',
          si: w.head,
          label: t('Su yükü H (tepe üstü)', 'Head H (above crest)'),
          min: 0,
          minExclusive: true,
          unit: _u('w.head'),
          onUnitChanged: (u) => _setU('w.head', u),
          onChanged: (v) {
            if (v != null) _ch(() => w.head = v);
          },
        )
      else
        UnitField(
          key: const ValueKey('w.q'),
          quantity: 'flow',
          si: w.q,
          label: t('Debi Q', 'Flow Q'),
          min: 0,
          minExclusive: true,
          unit: _u('w.q'),
          onUnitChanged: (u) => _setU('w.q', u),
          onChanged: (v) {
            if (v != null) _ch(() => w.q = v);
          },
        ),
      const SizedBox(height: 8),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(
          t(
            'Ölçüm düzeni denetimi (isteğe bağlı)',
            'Installation check (optional)',
          ),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          t('Boş bırakılan denetim atlanır', 'Empty fields are skipped'),
        ),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        children: [
          if (w.kind == 'rectC' || w.kind == 'cip') ...[
            UnitField(
              key: const ValueKey('w.side'),
              quantity: 'length',
              si: w.side > 0 ? w.side : null,
              label: t(
                'Yan daralma boyu (ağız kenarı – kanal duvarı)',
                'End contraction (crest edge to channel wall)',
              ),
              min: 0,
              unit: _u('w.side'),
              onUnitChanged: (u) => _setU('w.side', u),
              onChanged: (v) => _ch(() => w.side = v ?? 0),
            ),
            gap(),
          ],
          UnitField(
            key: const ValueKey('w.dist'),
            quantity: 'length',
            si: w.dist > 0 ? w.dist : null,
            label: t(
              'Yük ölçüm noktasının savaktan uzaklığı',
              'Head gauge distance upstream',
            ),
            min: 0,
            unit: _u('w.dist'),
            onUnitChanged: (u) => _setU('w.dist', u),
            onChanged: (v) => _ch(() => w.dist = v ?? 0),
          ),
          gap(),
          UnitField(
            key: const ValueKey('w.crest'),
            quantity: 'length',
            si: w.crest > 0 ? w.crest : null,
            label: t(
              'Savak tepesinin taban üstü yüksekliği',
              'Crest height above channel bed',
            ),
            min: 0,
            unit: _u('w.crest'),
            onUnitChanged: (u) => _setU('w.crest', u),
            onChanged: (v) => _ch(() => w.crest = v ?? 0),
          ),
        ],
      ),
    ];
  }

  List<Widget> _weirResults(T t, ColorScheme cs, WeirCase w, WeirOutcome o) {
    final rules = NoteBox(
      t(
        'Ölçüm kuralları: yan daralmalar ≥ 3H; yük, savaktan en az 2 m (ve ≥ 4H) geride ölçülür; '
            'savak ağzı ≥ 4H (tercihen 8H). Serbest (havalandırılmış) taşma varsayılır.',
        'Measurement rules: end contractions ≥ 3H; head is measured at least 2 m (and ≥ 4H) upstream; '
            'crest length ≥ 4H (preferably 8H). Free (aerated) overfall is assumed.',
      ),
      level: ResultLevel.normal,
    );
    if (o.invalid) {
      return [
        SectionTitle(t('Sonuç', 'Result')),
        NoteBox(
          t(
            'Pozitif ölçü ve debi/yük girin. Uç daralmalı savakta H < 3L olmalı.',
            'Enter positive dimensions and flow/head. For a contracted weir H must be < 3L.',
          ),
          level: ResultLevel.normal,
        ),
        rules,
      ];
    }
    final head = o.head!, q = o.flow!;
    final headTxt = fmtQ(context, 'level', head, unit: _u('w.head'));
    return [
      SectionTitle(t('Sonuç', 'Result')),
      if (w.solve == 'flow')
        ResultTile(
          label: t('Savak debisi Q (yaklaşık)', 'Weir flow Q (approximate)'),
          quantity: 'flow',
          si: q,
          emphasis: true,
          level: ResultLevel.good,
          unit: _u('r.wq'),
          onUnitChanged: (u) => _setU('r.wq', u),
        )
      else
        ResultTile(
          label: t('Su yükü H', 'Head H'),
          quantity: 'level',
          si: head,
          emphasis: true,
          level: ResultLevel.good,
          unit: _u('r.wh'),
          onUnitChanged: (u) => _setU('r.wh', u),
        ),
      const SizedBox(height: 8),
      for (final x in o.warnings) NoteBox(weirWarningText(t, x)),
      KCard(
        title: t(
          'Savak önden görünüş (şematik)',
          'Weir front view (schematic)',
        ),
        trailing: CopyImageButton(
          boundaryKey: _weirKey,
          fileName: '${_fileBase('kanal')}_savak',
          pixelRatio: 3,
        ),
        child: Semantics(
          label: t(
            'Savak çizimi, su yükü $headTxt',
            'Weir drawing, head $headTxt',
          ),
          child: RepaintBoundary(
            key: _weirKey,
            child: SizedBox(
              height: 200,
              child: CustomPaint(
                painter: WeirPainter(
                  kind: w.weirKind,
                  cs: cs,
                  crestLength: w.len,
                  head: head,
                  angleDeg: w.angle,
                  headLabel: 'H $headTxt',
                  lengthLabel:
                      'L ${fmtQ(context, 'length', w.len, unit: _u('w.len'))}',
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      TileGrid(
        children: [
          for (final x in weirRows(
            t,
            w,
            o,
          ).where((x) => x.key != (w.solve == 'flow' ? 'wq' : 'wh')))
            ResultTile(
              label: x.label,
              quantity: x.quantity,
              si: x.si,
              unitText: x.unitText,
              digits: x.digits,
              unit: _u('r.${x.key}'),
              onUnitChanged: (u) => _setU('r.${x.key}', u),
            ),
        ],
      ),
      const SizedBox(height: 8),
      rules,
      NoteBox(
        weirFormulaText(t, w.weirKind),
        level: ResultLevel.normal,
        icon: Icons.functions,
      ),
    ];
  }
}

/// SI değerini verilen birimde gösterim sayısına çevirir.
double toSiInv(String quantity, String unit, double si) {
  try {
    return units.fromSi(quantity, unit, si);
  } catch (_) {
    return si;
  }
}

/// Manning malzeme kutucuğu.
class _ManningTile extends StatelessWidget {
  const _ManningTile({
    required this.material,
    required this.n,
    required this.onPick,
    this.solved = false,
  });
  final ManningMaterial? material;
  final double n;
  final VoidCallback onPick;
  final bool solved;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final name = material == null
        ? t('Elle girilen n', 'Manual n')
        : (t.isTr ? material!.tr : material!.en);
    return Card(
      child: ListTile(
        minTileHeight: 60,
        leading: Icon(Icons.texture, color: cs.secondary),
        title: Text(
          solved ? t('Manning n · hesaplanan', 'Manning n · calculated') : name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          'n = ${n.isFinite ? t.n(n, 4) : '–'}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
        trailing: solved
            ? null
            : TextButton(
                onPressed: onPick,
                child: Text(t('Malzeme seç', 'Pick surface')),
              ),
        onTap: solved ? null : onPick,
      ),
    );
  }
}

/// Aranabilir Manning n listesi (KT-011).
Future<ManningMaterial?> showManningPicker(
  BuildContext context,
  String current,
) {
  return showModalBottomSheet<ManningMaterial>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _ManningSheet(current: current),
  );
}

class _ManningSheet extends StatefulWidget {
  const _ManningSheet({required this.current});
  final String current;
  @override
  State<_ManningSheet> createState() => _ManningSheetState();
}

class _ManningSheetState extends State<_ManningSheet> {
  String _q = '';

  String _group(T t, String g) => switch (g) {
    'pipe' => t('Borular ve düz yüzeyler', 'Pipes and smooth surfaces'),
    'lined' => t('Kaplamalı kanallar', 'Lined channels'),
    'earth' => t('Toprak ve çakıl kanallar', 'Earth and gravel channels'),
    _ => t('Doğal akarsular', 'Natural streams'),
  };

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final q = _q.trim().toLowerCase();
    final list = manningMaterials
        .where(
          (m) =>
              q.isEmpty ||
              m.tr.toLowerCase().contains(q) ||
              m.en.toLowerCase().contains(q),
        )
        .toList();
    final groups = <String>[];
    for (final m in list) {
      if (!groups.contains(m.group)) groups.add(m.group);
    }
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                autofocus: false,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: t(
                    'Yüzey ara (beton, toprak, PVC…)',
                    'Search surface (concrete, earth, PVC…)',
                  ),
                ),
                onChanged: (s) => setState(() => _q = s),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: Text(
                        t('Eşleşen yüzey yok', 'No matching surface'),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final g in groups) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                            child: SectionTitle(_group(t, g)),
                          ),
                          for (final m in list.where((m) => m.group == g))
                            ListTile(
                              minTileHeight: 56,
                              selected: m.id == widget.current,
                              selectedTileColor: cs.secondaryContainer
                                  .withValues(alpha: 0.5),
                              title: Text(t.isTr ? m.tr : m.en),
                              subtitle: m.nMin == m.nMax
                                  ? null
                                  : Text(
                                      '${t.trim(m.nMin)} – ${t.trim(m.nMax)}',
                                    ),
                              trailing: Text(
                                t.n(m.n, 3),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              onTap: () => Navigator.pop(context, m),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hacim-ağırlık ve uzama girdileri (KT-018, KT-019).
class _ExtrasTile extends StatelessWidget {
  const _ExtrasTile({
    required this.c,
    required this.unitOf,
    required this.setUnit,
    required this.onChanged,
  });
  final SectionCase c;
  final String? Function(String) unitOf;
  final void Function(String, String) setUnit;
  final void Function(VoidCallback) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    Widget gap() => const SizedBox(height: 12);
    UnitField f(
      String key,
      String qty,
      String label,
      double v,
      ValueChanged<double> set, {
      bool exclusive = true,
      double? min = 0,
      String? helper,
    }) => UnitField(
      key: ValueKey('x.$key'),
      quantity: qty,
      si: v,
      label: label,
      min: min,
      minExclusive: exclusive,
      helper: helper,
      unit: unitOf('x.$key'),
      onUnitChanged: (u) => setUnit('x.$key', u),
      onChanged: (x) {
        if (x != null) onChanged(() => set(x));
      },
    );
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        t(
          'Hacim, ağırlık ve ısıl uzama',
          'Volume, weight and thermal expansion',
        ),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        t(
          'Hat uzunluğu, cidar, malzeme, sıcaklık farkı',
          'Line length, wall, material, temperature change',
        ),
      ),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: [
        f(
          'len',
          'length',
          t('Hat uzunluğu L', 'Line length L'),
          c.len,
          (v) => c.len = v,
        ),
        gap(),
        f(
          'wall',
          'thickness',
          t('Cidar / kaplama kalınlığı', 'Wall / lining thickness'),
          c.wall,
          (v) => c.wall = v,
          exclusive: false,
        ),
        gap(),
        DropdownButtonFormField<String>(
          initialValue: shellMaterials.any((m) => m.id == c.matId)
              ? c.matId
              : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: t('Cidar malzemesi', 'Wall material'),
          ),
          items: [
            for (final m in shellMaterials)
              DropdownMenuItem(value: m.id, child: Text(t.isTr ? m.tr : m.en)),
          ],
          onChanged: (id) {
            if (id == null) return;
            final m = shellMaterialById(id);
            onChanged(() {
              c.matId = id;
              c.rhoM = m.density;
              c.alpha = m.alpha;
            });
          },
        ),
        gap(),
        f(
          'rhoM',
          'density',
          t('Malzeme yoğunluğu', 'Material density'),
          c.rhoM,
          (v) => c.rhoM = v,
        ),
        gap(),
        f(
          'rhoF',
          'density',
          t('Akışkan yoğunluğu', 'Fluid density'),
          c.rhoF,
          (v) => c.rhoF = v,
        ),
        gap(),
        NumField(
          key: ValueKey('x.alpha.${c.matId}'),
          value: c.alpha * 1e6,
          label: t(
            'Doğrusal uzama katsayısı α',
            'Linear expansion coefficient α',
          ),
          suffix: '×10⁻⁶ 1/K',
          min: 0,
          onChanged: (v) {
            if (v != null) onChanged(() => c.alpha = v * 1e-6);
          },
        ),
        gap(),
        f(
          'dT',
          'dtemp',
          t('Sıcaklık değişimi ΔT', 'Temperature change ΔT'),
          c.dT,
          (v) => c.dT = v,
          min: null,
          exclusive: false,
        ),
      ],
    );
  }
}

/// Ana sayfa kartı için tek satırlık sonuç özeti ('' = özet yok); sabit birimlerle
/// (L/s, mm), [s] imza birliği için.
String channelSummary(T t, Project p, [AppSettings? s]) => channelSummaryText(t, p);

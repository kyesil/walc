import 'dart:async';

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
import '../channel/channel_painters.dart' show waterColor;
import '../channel/channel_report.dart' show KRow;
import '../channel/k_widgets.dart';
import '../channel/plot_painter.dart';
import '../convert/convert_page.dart';
import 'tank_core.dart';
import 'tank_data.dart';
import 'tank_painters.dart';
import 'tank_report.dart';
import 'tank_state.dart';

/// Tank modülü: hacim/ağırlık, boşalma/doldurma süresi, ısıl genleşme (KT-022 … KT-033).
class TankPage extends StatefulWidget {
  const TankPage({super.key, required this.projectId});
  final String projectId;

  @override
  State<TankPage> createState() => _TankPageState();
}

class _TankPageState extends State<TankPage> {
  TankState? _st;
  Project? _p;
  Store? _store;
  Timer? _save;

  /// Tank çiziminin görüntü olarak kopyalanacak alanı.
  final _viewKey = GlobalKey(debugLabel: 'tank.drawing');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.read(context);
    if (_st == null) {
      _p = _store!.byId(widget.projectId);
      _st = TankState.fromJson(_p?.ext['tank']);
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
    p.ext['tank'] = _st!.toJson();
    store.touch(p);
  }

  void _ch(VoidCallback f) {
    setState(f);
    if (!_canEdit) return;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 500), _flush);
  }

  String? _u(String k) => _st!.units[k];
  void _setU(String k, String id) => _ch(() => _st!.units[k] = id);

  Widget _uf(
    String key,
    String qty,
    String label,
    double? v,
    ValueChanged<double> set, {
    double? min = 0,
    bool exclusive = true,
    double? max,
    String? helper,
    bool enabled = true,
  }) {
    return UnitField(
      key: ValueKey('t.$key'),
      quantity: qty,
      si: v,
      label: label,
      min: min,
      max: max,
      minExclusive: exclusive,
      helper: helper,
      enabled: enabled,
      unit: _u('in.$key'),
      onUnitChanged: (u) => _setU('in.$key', u),
      onChanged: (x) {
        if (x != null) _ch(() => set(x));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final s = _st!;
    final p = _p;
    final st = settingsOf(context);
    final report = buildTankReport(t, st, s);
    final title = p == null || p.name.isEmpty ? t('Tank', 'Tank') : p.name;
    final accent = cs.brightness == Brightness.dark
        ? const Color(0xFF4ADE9F)
        : const Color(0xFF047857);

    final inputs = <Widget>[
      if (p != null && !_canEdit)
        NoteBox(
          t(
            'Salt okunur proje: değişiklikler kaydedilmez.',
            'Read-only project: changes are not saved.',
          ),
          level: ResultLevel.normal,
          icon: Icons.lock_outline,
        ),
      SectionTitle(t('Tank şekli', 'Tank shape')),
      _gallery(t, cs, s),
      SectionTitle(t('İç ölçüler', 'Internal dimensions')),
      ..._dims(t, s),
      SectionTitle(t('Sıvı seviyesi', 'Liquid level')),
      ..._level(t, s),
      ...switch (s.tab) {
        'drain' => _drainInputs(t, s),
        'thermal' => _thermalInputs(t, s),
        _ => _volumeInputs(t, s),
      },
    ];
    final results = switch (s.tab) {
      'drain' => _drainResults(t, cs, s),
      'thermal' => _thermalResults(t, cs, s),
      _ => _volumeResults(t, cs, s, report),
    };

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
          onSelected: (v) async {
            final name = safeFileName(p?.name ?? '', fallback: 'tank');
            if (v == 'csv') {
              await saveText(context, '$name.csv', report.toCsvText(t));
            } else if (v == 'xlsx') {
              await saveXlsx(context, name, report.toXlsxSheets(t, st));
            } else {
              await exportTankPdf(context, report, projectName: p?.name ?? '');
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'csv',
              child: ListTile(
                leading: const Icon(Icons.table_chart_outlined),
                title: Text(
                  t('CSV (sonuçlar + tablo)', 'CSV (results + table)'),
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
        selectedIndex: const ['volume', 'drain', 'thermal'].indexOf(s.tab),
        onDestinationSelected: (i) =>
            _ch(() => s.tab = const ['volume', 'drain', 'thermal'][i]),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.propane_tank_outlined),
            label: t('Hacim', 'Volume'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.hourglass_bottom),
            label: t('Boşalma', 'Draining'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.thermostat),
            label: t('Isıl genleşme', 'Thermal'),
          ),
        ],
      ),
      inputs: inputs,
      results: results,
    );
  }

  // -------------------------------------------------------------------------

  Widget _gallery(T t, ColorScheme cs, TankState s) => SizedBox(
    height: 104,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final e in tankShapeIds.entries)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              selected: e.key == s.shape,
              button: true,
              label: shapeName(t, e.key),
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _ch(() {
                  s.shape = e.key;
                  if (s.level > s.geometry.totalHeight) {
                    s.level = s.geometry.totalHeight * 0.8;
                  }
                }),
                child: Container(
                  width: 92,
                  padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
                  decoration: BoxDecoration(
                    color: e.key == s.shape
                        ? cs.secondaryContainer
                        : cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: e.key == s.shape
                          ? cs.secondary
                          : cs.outlineVariant,
                      width: e.key == s.shape ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: CustomPaint(
                          size: const Size(70, 50),
                          painter: TankIconPainter(
                            e.value,
                            cs.onSurface,
                            waterColor(cs).withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        shapeName(t, e.key),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: e.key == s.shape
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  List<Widget> _dims(T t, TankState s) {
    const g = SizedBox(height: 12);
    Widget f(
      String k,
      String label,
      double v,
      ValueChanged<double> set, {
      bool zeroOk = false,
    }) => _uf('d.$k', 'length', label, v, set, exclusive: !zeroOk);
    final out = <Widget>[];
    void add(Widget w) => out
      ..add(w)
      ..add(g);
    switch (s.tankShape) {
      case TankShape.rectangular:
        add(f('l', t('Uzunluk', 'Length'), s.l, (v) => s.l = v));
        add(f('w', t('Genişlik', 'Width'), s.w, (v) => s.w = v));
        add(f('h', t('Yükseklik', 'Height'), s.h, (v) => s.h = v));
      case TankShape.verticalCylinder:
        add(f('d', t('Çap', 'Diameter'), s.d, (v) => s.d = v));
        add(f('h', t('Yükseklik', 'Height'), s.h, (v) => s.h = v));
      case TankShape.horizontalCylinder:
        add(f('d', t('Çap', 'Diameter'), s.d, (v) => s.d = v));
        add(f('l', t('Uzunluk', 'Length'), s.l, (v) => s.l = v));
      case TankShape.sphere:
        add(f('d', t('Çap', 'Diameter'), s.d, (v) => s.d = v));
      case TankShape.frustum:
        add(f('d', t('Üst çap', 'Top diameter'), s.d, (v) => s.d = v));
        add(
          f(
            'd2',
            t('Alt çap', 'Bottom diameter'),
            s.d2,
            (v) => s.d2 = v,
            zeroOk: true,
          ),
        );
        add(f('h', t('Yükseklik', 'Height'), s.h, (v) => s.h = v));
      case TankShape.cone:
        add(f('d', t('Üst çap', 'Top diameter'), s.d, (v) => s.d = v));
        add(f('h', t('Yükseklik', 'Height'), s.h, (v) => s.h = v));
      case TankShape.hopper:
        add(f('l', t('Üst uzunluk', 'Top length'), s.l, (v) => s.l = v));
        add(f('w', t('Üst genişlik', 'Top width'), s.w, (v) => s.w = v));
        add(
          f(
            'l2',
            t('Alt uzunluk', 'Bottom length'),
            s.l2,
            (v) => s.l2 = v,
            zeroOk: true,
          ),
        );
        add(
          f(
            'w2',
            t('Alt genişlik', 'Bottom width'),
            s.w2,
            (v) => s.w2 = v,
            zeroOk: true,
          ),
        );
        add(f('h', t('Yükseklik', 'Height'), s.h, (v) => s.h = v));
      case TankShape.pyramid:
        add(f('l', t('Üst uzunluk', 'Top length'), s.l, (v) => s.l = v));
        add(f('w', t('Üst genişlik', 'Top width'), s.w, (v) => s.w = v));
        add(f('h', t('Yükseklik', 'Height'), s.h, (v) => s.h = v));
    }
    if (s.tankShape == TankShape.cone || s.tankShape == TankShape.pyramid) {
      out.add(
        Text(
          t(
            'Tepe aşağıda; çıkış tepe noktasında.',
            'Apex down; outlet at the apex.',
          ),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return out;
  }

  List<Widget> _level(T t, TankState s) {
    final g = s.geometry;
    final top = g.isValid ? g.totalHeight : 0.0;
    final lv = s.levelClamped;
    return [
      _uf(
        'level',
        'level',
        t('Seviye (tabandan)', 'Level (from bottom)'),
        s.level,
        (v) => s.level = v,
        exclusive: false,
        max: top > 0 ? top : null,
      ),
      if (top > 0)
        Semantics(
          label: t('Seviye kaydırıcısı', 'Level slider'),
          child: Slider(
            min: 0,
            max: top,
            divisions: 200,
            value: lv.clamp(0.0, top),
            label: fmtQ(context, 'level', lv, unit: _u('in.level')),
            onChanged: (v) => _ch(() => s.level = v),
          ),
        ),
      if (top > 0)
        Wrap(
          spacing: 8,
          children: [
            for (final f in const [0.25, 0.5, 0.75, 0.9, 1.0])
              ActionChip(
                label: Text('${(f * 100).round()} %'),
                onPressed: () => _ch(() => s.level = top * f),
              ),
          ],
        ),
    ];
  }

  List<Widget> _volumeInputs(T t, TankState s) {
    const g = SizedBox(height: 12);
    final closedShape =
        s.tankShape == TankShape.horizontalCylinder ||
        s.tankShape == TankShape.sphere;
    return [
      SectionTitle(t('Tank malzemesi', 'Tank material')),
      DropdownButtonFormField<String>(
        initialValue: shellMaterials.any((m) => m.id == s.matId)
            ? s.matId
            : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: t('Malzeme', 'Material')),
        items: [
          for (final m in shellMaterials)
            DropdownMenuItem(value: m.id, child: Text(t.isTr ? m.tr : m.en)),
        ],
        onChanged: (id) {
          if (id == null) return;
          final m = shellMaterialById(id);
          _ch(() {
            s.matId = id;
            s.rhoM = m.density;
            s.alpha = m.alpha;
          });
        },
      ),
      g,
      _uf(
        'rhoM',
        'density',
        t('Malzeme yoğunluğu', 'Material density'),
        s.rhoM,
        (v) => s.rhoM = v,
      ),
      g,
      _uf(
        'wall',
        'thickness',
        t('Cidar kalınlığı', 'Wall thickness'),
        s.wall,
        (v) => s.wall = v,
        exclusive: false,
      ),
      if (!closedShape)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(t('Üstü kapalı (tavan sacı)', 'Closed top (roof plate)')),
          value: s.roof,
          onChanged: (v) => _ch(() => s.roof = v),
        ),
      SectionTitle(t('Sıvı', 'Liquid')),
      ..._liquid(t, s),
    ];
  }

  List<Widget> _liquid(T t, TankState s) => [
    DropdownButtonFormField<String>(
      initialValue: liquidPresets.any((l) => l.id == s.liqId)
          ? s.liqId
          : 'custom',
      isExpanded: true,
      decoration: InputDecoration(labelText: t('Sıvı', 'Liquid')),
      items: [
        for (final l in liquidPresets)
          DropdownMenuItem(
            value: l.id,
            child: Text('${t.isTr ? l.tr : l.en} · ${t.trim(l.density)} kg/m³'),
          ),
        DropdownMenuItem(
          value: 'custom',
          child: Text(t('Diğer (yoğunluğu girin)', 'Other (enter density)')),
        ),
      ],
      onChanged: (id) {
        if (id == null) return;
        _ch(() {
          s.liqId = id;
          for (final l in liquidPresets) {
            if (l.id == id) s.rhoL = l.density;
          }
        });
      },
    ),
    const SizedBox(height: 12),
    _uf(
      'rhoL',
      'density',
      t('Sıvı yoğunluğu', 'Liquid density'),
      s.rhoL,
      (v) => s.rhoL = v,
    ),
  ];

  List<Widget> _drainInputs(T t, TankState s) {
    const g = SizedBox(height: 12);
    final fill = s.mode == 'fill';
    return [
      SectionTitle(t('İşlem', 'Operation')),
      SegmentedButton<String>(
        segments: [
          ButtonSegment(
            value: 'drain',
            label: Text(t('Boşaltma', 'Draining')),
            icon: const Icon(Icons.south),
          ),
          ButtonSegment(
            value: 'fill',
            label: Text(t('Doldurma', 'Filling')),
            icon: const Icon(Icons.north),
          ),
        ],
        selected: {s.mode},
        onSelectionChanged: (v) => _ch(() {
          s.mode = v.first;
          final top = s.geometry.totalHeight;
          if (s.mode == 'fill' && s.h2 <= s.levelClamped) s.h2 = top * 0.95;
          if (s.mode == 'drain' && s.h2 >= s.levelClamped) s.h2 = 0;
          if (s.mode == 'fill' && s.inflow <= 0) s.inflow = 0.005;
        }),
      ),
      g,
      _uf(
        'h2',
        'level',
        fill
            ? t('Hedef seviye', 'Target level')
            : t('Son seviye (0 = tam boşalma)', 'Final level (0 = empty)'),
        s.h2,
        (v) => s.h2 = v,
        exclusive: false,
      ),
      g,
      _uf(
        'inflow',
        'flow',
        fill
            ? t('Giriş debisi', 'Inflow')
            : t(
                'Sabit giriş debisi (isteğe bağlı)',
                'Constant inflow (optional)',
              ),
        s.inflow,
        (v) => s.inflow = v,
        exclusive: fill,
      ),
      SectionTitle(t('Çıkış ağzı', 'Outlet')),
      if (fill)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            t(
              'Doldururken çıkış kapalıysa ölçüyü 0 girin.',
              'Enter 0 size if the outlet is closed while filling.',
            ),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'circ', label: Text(t('Daire', 'Circular'))),
          ButtonSegment(value: 'sq', label: Text(t('Kare', 'Square'))),
        ],
        selected: {s.outShape},
        onSelectionChanged: (v) => _ch(() => s.outShape = v.first),
      ),
      g,
      _uf(
        'out',
        'diameter',
        s.outShape == 'sq'
            ? t('Kenar ölçüsü', 'Side length')
            : t('Çıkış çapı', 'Outlet diameter'),
        s.outSize,
        (v) => s.outSize = v,
        exclusive: !fill,
      ),
      g,
      ChoiceRow<String>(
        values: [for (final o in outletTypes) o.id],
        selected: s.outType,
        label: (id) {
          final o = outletTypeById(id);
          return '${t.isTr ? o.tr : o.en} · ${t.n(o.cd, 2)}';
        },
        onSelected: (id) => _ch(() {
          s.outType = id;
          s.cd = outletTypeById(id).cd;
        }),
      ),
      g,
      NumField(
        key: ValueKey('cd.${s.outType}'),
        value: s.cd,
        label: t('Boşaltma katsayısı Cd', 'Discharge coefficient Cd'),
        min: 0.1,
        max: 1,
        onChanged: (v) {
          if (v != null) _ch(() => s.cd = v);
        },
      ),
      g,
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(
          t('Çıkışa bağlı boru', 'Pipe on the outlet'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          t(
            'Düşey düşü yükü artırır, boru sürtünmesi debiyi azaltır',
            'A vertical drop adds head, pipe friction reduces flow',
          ),
        ),
        children: [
          _uf(
            'pipeDrop',
            'length',
            t(
              'Çıkış borusunun tank altına inişi',
              'Outlet pipe drop below tank',
            ),
            s.pipeDrop,
            (v) => s.pipeDrop = v,
            exclusive: false,
          ),
          g,
          _uf(
            'pipeLen',
            'length',
            t(
              'Boru uzunluğu (çap = çıkış ölçüsü)',
              'Pipe length (bore = outlet size)',
            ),
            s.pipeLen,
            (v) => s.pipeLen = v,
            exclusive: false,
          ),
          g,
        ],
      ),
    ];
  }

  List<Widget> _thermalInputs(T t, TankState s) {
    const g = SizedBox(height: 12);
    double k(double c) => c + 273.15;
    return [
      SectionTitle(t('Sıcaklıklar', 'Temperatures')),
      _uf(
        't1',
        'temperature',
        t('Başlangıç sıcaklığı T1', 'Initial temperature T1'),
        k(s.t1),
        (v) => s.t1 = v - 273.15,
        min: null,
      ),
      g,
      _uf(
        't2',
        'temperature',
        t('Son sıcaklık T2', 'Final temperature T2'),
        k(s.t2),
        (v) => s.t2 = v - 273.15,
        min: null,
      ),
      SectionTitle(t('Tank malzemesi', 'Tank material')),
      DropdownButtonFormField<String>(
        initialValue: shellMaterials.any((m) => m.id == s.matId)
            ? s.matId
            : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: t('Malzeme', 'Material')),
        items: [
          for (final m in shellMaterials)
            DropdownMenuItem(
              value: m.id,
              child: Text(
                '${t.isTr ? m.tr : m.en} · α ${t.n(m.alpha * 1e6, 1)}',
              ),
            ),
        ],
        onChanged: (id) {
          if (id == null) return;
          final m = shellMaterialById(id);
          _ch(() {
            s.matId = id;
            s.rhoM = m.density;
            s.alpha = m.alpha;
          });
        },
      ),
      g,
      NumField(
        key: ValueKey('alpha.${s.matId}'),
        value: s.alpha * 1e6,
        label: t(
          'Doğrusal uzama katsayısı α',
          'Linear expansion coefficient α',
        ),
        suffix: '×10⁻⁶ 1/K',
        min: 0,
        onChanged: (v) {
          if (v != null) _ch(() => s.alpha = v * 1e-6);
        },
      ),
      SectionTitle(t('Sıvı', 'Liquid')),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: true, label: Text(t('Su', 'Water'))),
          ButtonSegment(
            value: false,
            label: Text(t('Diğer sıvı (β)', 'Other liquid (β)')),
          ),
        ],
        selected: {s.isWater},
        onSelectionChanged: (v) =>
            _ch(() => s.liqId = v.first ? 'water' : 'custom'),
      ),
      if (!s.isWater) ...[
        g,
        NumField(
          key: const ValueKey('beta'),
          value: s.beta * 1e6,
          label: t(
            'Hacimsel genleşme katsayısı β',
            'Volumetric expansion coefficient β',
          ),
          suffix: '×10⁻⁶ 1/K',
          helper: t(
            'Motorin ≈ 830, fuel oil ≈ 700, glikol ≈ 650',
            'Diesel ≈ 830, fuel oil ≈ 700, glycol ≈ 650',
          ),
          min: 0,
          onChanged: (v) {
            if (v != null) _ch(() => s.beta = v * 1e-6);
          },
        ),
      ],
    ];
  }

  // -------------------------------------------------------------------------

  Widget _view(ColorScheme cs, TankState s, {bool drain = false}) {
    final t = T.of(context);
    final g = s.geometry;
    final widthLbl = switch (g.shape) {
      TankShape.horizontalCylinder => t(
        'uç görünüş · Ø ${fmtQ(context, 'length', g.diameter, unit: _u('in.d.d'))}',
        'end view · Ø ${fmtQ(context, 'length', g.diameter, unit: _u('in.d.d'))}',
      ),
      TankShape.sphere =>
        'Ø ${fmtQ(context, 'length', g.diameter, unit: _u('in.d.d'))}',
      TankShape.rectangular || TankShape.hopper || TankShape.pyramid =>
        t('ön görünüş · ', 'front view · ') +
            fmtQ(context, 'length', g.length, unit: _u('in.d.l')),
      _ =>
        t('ön görünüş · Ø ', 'front view · Ø ') +
            fmtQ(context, 'length', g.diameter, unit: _u('in.d.d')),
    };
    final lv = fmtQ(context, 'level', s.levelClamped, unit: _u('in.level'));
    return KCard(
      title: t('Tank görünüşü (ölçekli)', 'Tank view (to scale)'),
      trailing: CopyImageButton(
        boundaryKey: _viewKey,
        fileName: '${safeFileName(_p?.name ?? '', fallback: 'tank')}_tank',
        pixelRatio: 3,
      ),
      child: Semantics(
        label: t('Tank çizimi, seviye $lv', 'Tank drawing, level $lv'),
        child: RepaintBoundary(
          key: _viewKey,
          child: SizedBox(
            height: 240,
            child: CustomPaint(
              painter: TankViewPainter(
                geometry: g,
                level: s.levelClamped,
                cs: cs,
                roof: s.roof,
                levelLabel: lv,
                heightLabel: fmtQ(
                  context,
                  'length',
                  g.totalHeight,
                  unit: _u('in.d.h'),
                ),
                widthLabel: widthLbl,
                endLevel: drain ? s.h2 : null,
                showOutlet: drain,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(
    KRow x, {
    bool emphasis = false,
    ResultLevel level = ResultLevel.normal,
  }) => ResultTile(
    label: x.label,
    quantity: x.quantity,
    si: x.si,
    unitText: x.unitText,
    digits: x.digits,
    helper: x.helper,
    emphasis: emphasis,
    level: level,
    unit: _u('r.${x.key}'),
    onUnitChanged: (u) => _setU('r.${x.key}', u),
  );

  List<Widget> _volumeResults(
    T t,
    ColorScheme cs,
    TankState s,
    TankReport report,
  ) {
    final r = tankVolumeOf(s);
    if (r == null) {
      return [
        SectionTitle(t('Sonuç', 'Result')),
        NoteBox(
          tankIssueText(t, TankIssue.invalidTank),
          level: ResultLevel.normal,
        ),
      ];
    }
    final rows = volumeRows(t, r);
    return [
      SectionTitle(t('Sonuç', 'Result')),
      _tile(rows.first, emphasis: true, level: ResultLevel.good),
      const SizedBox(height: 8),
      if (s.level > s.geometry.totalHeight * (1 + 1e-9))
        NoteBox(tankIssueText(t, TankIssue.levelAboveTop)),
      _view(cs, s),
      const SizedBox(height: 8),
      TileGrid(children: [for (final x in rows.skip(1)) _tile(x)]),
      const SizedBox(height: 8),
      KCard(
        title: report.tableTitle,
        trailing: IconButton(
          tooltip: t('Tabloyu CSV olarak kaydet', 'Save table as CSV'),
          icon: const Icon(Icons.download_outlined),
          onPressed: () => saveText(
            context,
            '${safeFileName(_p?.name ?? '', fallback: 'tank')}_kalibrasyon.csv',
            toCsv([report.tableHeader, ...report.table], sep: csvSeparator(t)),
          ),
        ),
        child: _table(report.tableHeader, report.table),
      ),
      const SizedBox(height: 8),
      NoteBox(report.notes.first, level: ResultLevel.normal),
    ];
  }

  Widget _table(List<String> header, List<List<String>> rows) {
    final cs = Theme.of(context).colorScheme;
    TextStyle hs = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: cs.onSurfaceVariant,
    );
    const ns = TextStyle(
      fontSize: 14,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Table(
      columnWidths: const {0: FlexColumnWidth(1)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: cs.outline)),
          ),
          children: [
            for (var i = 0; i < header.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Text(
                  header[i],
                  style: hs,
                  textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                ),
              ),
          ],
        ),
        for (final r in rows)
          TableRow(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: cs.outlineVariant)),
            ),
            children: [
              for (var i = 0; i < r.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: Text(
                    r[i],
                    style: ns,
                    textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  List<Widget> _drainResults(T t, ColorScheme cs, TankState s) {
    final o = tankDrainOf(s);
    final fill = s.mode == 'fill';
    final info = NoteBox(
      t(
        'Sonuçlar yalnız su ve suya benzer viskozitedeki sıvılar için geçerlidir (yaklaşık).',
        'Results apply to water and liquids of water-like viscosity only (approximate).',
      ),
      level: ResultLevel.normal,
    );
    if (o.result == null) {
      return [
        SectionTitle(t('Sonuç', 'Result')),
        NoteBox(tankIssueText(t, o.issue!), level: ResultLevel.normal),
        _view(cs, s, drain: true),
        info,
      ];
    }
    final r = o.result!;
    final st = settingsOf(context);
    final lu = _u('in.level') ?? st.unitFor('level');
    final moved = r.steps.isEmpty ? 0.0 : r.steps.last.discharged;
    final total = r.totalTime;
    final inMinutes = (r.curve.isNotEmpty ? r.curve.last.time : 0) < 3 * 3600;
    final tScale = inMinutes ? 60.0 : 3600.0;
    final rep = buildTankReport(t, st, s);
    return [
      SectionTitle(t('Sonuç', 'Result')),
      KCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              fill
                  ? t('Doldurma süresi', 'Filling time')
                  : t('Boşalma süresi', 'Draining time'),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(
              total == null
                  ? t('Ulaşılamaz', 'Not reached')
                  : fmtDuration(t, total),
              style: TextStyle(
                fontSize: 30 * st.resultScale,
                fontWeight: FontWeight.w800,
                color: total == null ? warningColor(cs) : cs.tertiary,
              ),
            ),
            Text(
              '${fmtQ(context, 'level', s.levelClamped, unit: lu)} → ${fmtQ(context, 'level', s.h2, unit: lu)}',
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      for (final w in r.warnings)
        NoteBox(drainWarningText(t, w, eq: r.equilibriumLevel, st: st)),
      TileGrid(
        children: [
          _tile(
            KRow(
              'q1',
              t('Başlangıç çıkış debisi', 'Initial outflow'),
              'flow',
              r.initialFlow,
            ),
          ),
          _tile(
            KRow(
              'q2',
              t('Son çıkış debisi', 'Final outflow'),
              'flow',
              r.finalFlow,
            ),
          ),
          _tile(
            KRow(
              'dv',
              fill
                  ? t('Eklenen hacim', 'Volume added')
                  : t('Boşalan hacim', 'Volume drained'),
              'volume',
              moved,
            ),
          ),
          if (total != null && total > 0)
            _tile(
              KRow(
                'qa',
                t('Ortalama net debi', 'Mean net flow'),
                'flow',
                moved / total,
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      _view(cs, s, drain: true),
      const SizedBox(height: 8),
      if (r.curve.length > 2)
        KCard(
          title: t('Seviye – zaman', 'Level – time'),
          child: SizedBox(
            height: 230,
            child: CustomPaint(
              painter: PlotPainter(
                points: [
                  for (final p in r.curve)
                    Offset(p.time / tScale, units.fromSi('level', lu, p.level)),
                ],
                xLabel: inMinutes
                    ? t('Süre [dk]', 'Time [min]')
                    : t('Süre [sa]', 'Time [h]'),
                yLabel:
                    '${t('Seviye', 'Level')} [${units.unitSymbol('level', lu)}]',
                cs: cs,
                fmtX: (v) => fmtNum(t, v, 1),
                fmtY: (v) => fmtNum(t, v, 2),
                textScale: MediaQuery.textScalerOf(context)
                    .scale(1)
                    .clamp(1.0, 1.4),
              ),
            ),
          ),
        ),
      const SizedBox(height: 8),
      KCard(title: rep.tableTitle, child: _table(rep.tableHeader, rep.table)),
      const SizedBox(height: 8),
      info,
    ];
  }

  /// Birim çevirici kategorisi (çevrilemeyen büyüklük için null).
  static String? converterCategoryOf(String quantity) => switch (quantity) {
    'volume' => 'volume',
    'length' ||
    'diameter' ||
    'thickness' ||
    'level' ||
    'head' ||
    'elevation' => 'length',
    'density' => 'density',
    'mass' => 'mass',
    'area' => 'area',
    'flow' => 'flow',
    _ => null,
  };

  /// "Birim çeviriciyle aç" menüsü: sonuç satırlarından birini seçip çeviriciyi o değerle açar.
  Widget _convertMenu(T t, List<KRow> rows) {
    final items = [
      for (final x in rows)
        if (x.si != null &&
            x.si!.isFinite &&
            converterCategoryOf(x.quantity) != null)
          x,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<KRow>(
      key: const ValueKey('tank.convertMenu'),
      tooltip: t('Birim çeviriciyle aç', 'Open in unit converter'),
      icon: const Icon(Icons.swap_horiz),
      onSelected: _openConverter,
      itemBuilder: (_) => [
        for (final x in items)
          PopupMenuItem<KRow>(
            value: x,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.swap_horiz),
              title: Text(x.label),
              subtitle: Text(x.value(t, settingsOf(context))),
            ),
          ),
      ],
    );
  }

  /// Seçilen sonucu çeviriciye hazır değer olarak taşır; dönüşte çevrilen değeri bildirir.
  Future<void> _openConverter(KRow x) async {
    final t = T.of(context);
    final cat = converterCategoryOf(x.quantity);
    final si = x.si;
    if (cat == null || si == null || !si.isFinite) return;
    final st = settingsOf(context);
    final id = _u('r.${x.key}') ?? st.unitFor(x.quantity);
    final res = await Navigator.of(context).push<ConvertReturn>(
      MaterialPageRoute(
        builder: (_) => ConvertPage(
          prefill: ConvertPrefill(
            category: cat,
            siValue: si,
            unit: id,
            source: '${t('Tank', 'Tank')} · ${x.label}',
            backLabel: t('Tanka dön', 'Back to tank'),
          ),
        ),
      ),
    );
    if (res == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${x.label}: ${res.text}'),
          action: SnackBarAction(
            label: t('Kopyala', 'Copy'),
            onPressed: () => copyText(context, res.text),
          ),
        ),
      );
  }

  List<Widget> _thermalResults(T t, ColorScheme cs, TankState s) {
    final r = tankThermalOf(s);
    if (r == null) {
      return [
        SectionTitle(t('Sonuç', 'Result')),
        NoteBox(
          tankIssueText(t, TankIssue.invalidTank),
          level: ResultLevel.normal,
        ),
      ];
    }
    final rows = thermalRows(t, s, r);
    return [
      Row(
        children: [
          Expanded(child: SectionTitle(t('Sonuç', 'Result'))),
          _convertMenu(t, rows),
        ],
      ),
      _tile(
        rows[2],
        emphasis: true,
        level: r.overflows ? ResultLevel.warning : ResultLevel.good,
      ),
      const SizedBox(height: 8),
      if (r.overflows)
        NoteBox(
          t(
            'Net genleşme sıvı üstündeki boş hacimden büyük: tank taşar. Seviyeyi düşürün veya genleşme kabı ekleyin.',
            'Net expansion exceeds the free space above the liquid: the tank overflows. Lower the level or add an expansion vessel.',
          ),
        ),
      TileGrid(
        children: [
          for (final x in rows)
            if (x.key != 'net') _tile(x),
        ],
      ),
      const SizedBox(height: 8),
      _view(cs, s),
      const SizedBox(height: 8),
      NoteBox(
        t(
          'ΔL = α·L·ΔT. Tank iç hacmi yaklaşık 3α·V·ΔT büyür; su genleşmesi yoğunluk oranıyla (Kell bağıntısı) hesaplanır.',
          'ΔL = α·L·ΔT. Tank volume grows by about 3α·V·ΔT; water expansion is computed from the density ratio (Kell).',
        ),
        level: ResultLevel.normal,
      ),
    ];
  }
}

/// Ana sayfa kartı için tek satırlık sonuç özeti ('' = özet yok); sabit birimlerle
/// (m³), [s] imza birliği için.
String tankSummary(T t, Project p, [AppSettings? s]) => tankSummaryText(t, p);

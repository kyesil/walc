// Lane G — gas properties tool (AG-111, TB-046…TB-049, MB-060): density, Z, viscosity, k,
// speed of sound at a temperature and pressure, for one gas or all listed gases, including the user's
// own gases ("My gases", user-level database shared with the gas line).
import 'package:material_ui/material_ui.dart';

import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' show UnitDef, quantities;
import '../../data/db/user_db.dart';
import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/image_copy.dart';
import '../../ui/module_scaffold.dart';
import '../../ui/unit_field.dart';
import '../../ui/xlsx_kit.dart';
import 'gas_core.dart';
import 'gas_page.dart';
import 'gas_state.dart';
import 'gas_user.dart';
import 'gas_widgets.dart';

Color _accent(ColorScheme cs) => cs.brightness == Brightness.dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);

const _prefKey = 'tool.gasprops';

/// The app-setting unit of [quantity].
UnitDef _qu(String quantity, AppSettings st) => quantities[quantity]!.unit(st.unitFor(quantity));

class GasPropsPage extends StatefulWidget {
  const GasPropsPage({super.key});

  @override
  State<GasPropsPage> createState() => _GasPropsPageState();
}

class _GasPropsPageState extends State<GasPropsPage> {
  String _gas = 'air';
  double _tK = 293.15;
  double _p = pStdAtm;

  /// null = recommended method for the gas.
  ZMethod? _zm;
  double _zFix = 1;
  bool? _gauge;
  bool _all = false;
  final Set<String> _bad = {};
  bool _loaded = false;
  final _shotKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    UserDb.instance.addListener(_dbChanged);
    UserDb.instance.load().then((_) => _dbChanged());
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_dbChanged);
    super.dispose();
  }

  void _dbChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final scope = context.getInheritedWidgetOfExactType<StoreScope>();
    final raw = scope == null ? null : StoreScope.read(context).getPref(_prefKey);
    if (raw is Map) {
      final id = raw['gas'];
      if (id is String && (gasById(id) != null || id.startsWith(userGasRefPrefix))) _gas = id;
      if (raw['tK'] is num) _tK = (raw['tK'] as num).toDouble();
      if (raw['p'] is num) _p = (raw['p'] as num).toDouble();
      for (final z in ZMethod.values) {
        if (z.name == raw['zm']) _zm = z;
      }
      if (raw['zFix'] is num) _zFix = (raw['zFix'] as num).toDouble();
      if (raw['gauge'] is bool) _gauge = raw['gauge'] as bool;
      _all = raw['all'] == true;
    }
  }

  void _set(VoidCallback f) {
    setState(f);
    if (context.getInheritedWidgetOfExactType<StoreScope>() == null) return;
    StoreScope.read(context).setPref(_prefKey, {
      'gas': _gas,
      'tK': _tK,
      'p': _p,
      'zm': _zm?.name,
      'zFix': _zFix,
      'gauge': _gauge,
      'all': _all,
    });
  }

  void _num(String key, double? v, void Function(double) apply) => _set(() {
    if (v == null) {
      _bad.add(key);
    } else {
      _bad.remove(key);
      apply(v);
    }
  });

  /// "My gases" entry selected (null = a built-in gas, or the user gas was deleted).
  UserGas? get _userGas =>
      _gas.startsWith(userGasRefPrefix) ? userGasById(UserDb.instance, _gas.substring(userGasRefPrefix.length)) : null;

  GasRecord get _rec => _userGas?.toRecord() ?? gasById(_gas) ?? gasTable.first;
  ZMethod get _method => _zm ?? defaultZMethod(_rec);

  GasState _state(GasRecord g, double pAtm) => gasState(g, _tK, _p, zMethod: _zm, zFixed: _zFix, pAtm: pAtm);

  Future<void> _pickGas() async {
    final user = _userGas;
    final c = await showGasPicker(
      context,
      currentId: user != null ? 'custom' : _rec.id,
      currentUid: user?.id,
      alwaysSave: true,
    );
    if (c == null || !mounted) return;
    if (c.custom != null) {
      if (c.custom!.id.isNotEmpty) _set(() => _gas = '$userGasRefPrefix${c.custom!.id}');
    } else {
      _set(() => _gas = c.id);
    }
  }

  Future<void> _pickZ() async {
    final t = T.of(context);
    final rec = defaultZMethod(_rec);
    final v = await showOptionSheet<String>(
      context,
      title: t('Sıkıştırılabilirlik faktörü Z', 'Compressibility factor Z'),
      current: _zm?.name ?? '',
      options: [
        (
          value: '',
          title: t('Önerilen: ${zMethodName(t, rec)}', 'Recommended: ${zMethodName(t, rec)}'),
          subtitle: t(
            'Gaza göre seçilir; 1 atm’de referans tablo değerini verir.',
            'Chosen per gas; matches the reference table at 1 atm.',
          ),
          dim: false,
        ),
        for (final z in ZMethod.values)
          (value: z.name, title: zMethodName(t, z), subtitle: zMethodHint(t, z), dim: false),
      ],
    );
    if (v == null || !mounted) return;
    _set(() => _zm = v.isEmpty ? null : ZMethod.values.byName(v));
  }

  String _pressureText(T t, AppSettings st) =>
      fmtSi(t, gasPressureSettings(st, _gauge), 'pressure', _p, pressureRef: true);

  String _copyText(T t, GasState s, AppSettings st) {
    final g = _rec;
    final rows = _rows(t, s);
    return [
      '${g.name(t.isTr)} — ${fmtQ(context, 'temperature', _tK)}, ${_pressureText(t, st)}',
      for (final (k, v) in rows) '$k: $v',
    ].join('\n');
  }

  /// Workbook: the selected gas's properties (numbers + units) and, when on, the all-gases table.
  List<XlsxSheet> _xlsx(T t, GasState s, AppSettings st) {
    final g = _rec;
    (double, String) v(String q, double si) {
      final u = _qu(q, st);
      return (u.fromSi(si), u.symbol);
    }

    List<Object?> row(String label, String q, double si) {
      if (!si.isFinite) return [label, null, ''];
      final (x, sym) = v(q, si);
      return [label, x, sym];
    }

    List<Object?> n(String label, double x, [String unit = '']) => [label, x.isFinite ? x : null, unit];
    final ps = gasPressureSettings(st, _gauge);
    final head = [t('Büyüklük', 'Item'), t('Değer', 'Value'), t('Birim', 'Unit')];
    return [
      XlsxSheet(
        t('Özellikler', 'Properties'),
        rows: [
          head,
          [t('Gaz', 'Gas'), g.name(t.isTr), ''],
          row(t('Sıcaklık', 'Temperature'), 'temperature', _tK),
          [
            t('Basınç', 'Pressure'),
            _qu('pressure', st).fromSi(gasDisplayPa(_p, st, _gauge)),
            pressureUnitLabel(_qu('pressure', st).symbol, ps),
          ],
          [t('Z yöntemi', 'Z method'), zMethodName(t, s.zMethod), ''],
          row(t('Yoğunluk (gerçek)', 'Density (real)'), 'density', s.rhoReal),
          row(t('Yoğunluk (ideal)', 'Density (ideal)'), 'density', s.rhoIdeal),
          n(t('Sıkıştırılabilirlik Z', 'Compressibility Z'), s.z),
          n(t('Özgül hacim', 'Specific volume'), s.specificVolume, 'm³/kg'),
          row(t('Dinamik viskozite', 'Dynamic viscosity'), 'dynvisc', s.viscosity),
          row(t('Kinematik viskozite', 'Kinematic viscosity'), 'kinvisc', s.kinematicViscosity),
          n(t('Özgül ısı oranı k', 'Specific heat ratio k'), s.k),
          row(t('Ses hızı', 'Speed of sound'), 'velocity', s.sonic),
          row(t('İzotermal ses hızı', 'Isothermal speed of sound'), 'velocity', s.sonicIsothermal),
          n(t('Kritik basınç oranı', 'Critical pressure ratio'), s.criticalRatio),
          n(t('Özgül ağırlık G (havaya göre)', 'Specific gravity G (air = 1)'), s.sg),
          n(t('Molar kütle', 'Molar mass'), s.molarMass * 1000, 'g/mol'),
          [t('Basınç referansı', 'Pressure reference'), pressureRefNote(ps, isTr: t.isTr), ''],
        ],
      ),
      if (_all)
        XlsxSheet(
          t('Tüm gazlar', 'All gases'),
          rows: [
            [
              t('Gaz', 'Gas'),
              '${t('Yoğunluk', 'Density')} (${_qu('density', st).symbol})',
              'Z',
              '${t('Viskozite', 'Viscosity')} (${_qu('dynvisc', st).symbol})',
              'k',
              '${t('Ses hızı', 'Speed of sound')} (${_qu('velocity', st).symbol})',
            ],
            for (final (rec, x) in _allRows(t))
              [
                rec.name(t.isTr),
                v('density', x.rhoReal).$1,
                x.z,
                v('dynvisc', x.viscosity).$1,
                x.k.isNaN ? null : x.k,
                x.sonic.isNaN ? null : v('velocity', x.sonic).$1,
              ],
          ],
        ),
    ];
  }

  List<(String, String)> _rows(T t, GasState s) => [
    (t('Yoğunluk (gerçek)', 'Density (real)'), fmtQ(context, 'density', s.rhoReal)),
    (t('Yoğunluk (ideal)', 'Density (ideal)'), fmtQ(context, 'density', s.rhoIdeal)),
    (t('Sıkıştırılabilirlik Z', 'Compressibility Z'), t.n(s.z, 5)),
    (t('Özgül hacim', 'Specific volume'), '${t.n(s.specificVolume, 5)} m³/kg'),
    (t('Dinamik viskozite', 'Dynamic viscosity'), fmtQ(context, 'dynvisc', s.viscosity)),
    (t('Kinematik viskozite', 'Kinematic viscosity'), fmtQ(context, 'kinvisc', s.kinematicViscosity)),
    (t('Özgül ısı oranı k', 'Specific heat ratio k'), s.k.isNaN ? '–' : t.n(s.k, 4)),
    (t('Ses hızı', 'Speed of sound'), s.sonic.isNaN ? '–' : fmtQ(context, 'velocity', s.sonic)),
    (t('İzotermal ses hızı', 'Isothermal speed of sound'), fmtQ(context, 'velocity', s.sonicIsothermal)),
    (t('Kritik basınç oranı', 'Critical pressure ratio'), s.criticalRatio.isNaN ? '–' : t.n(s.criticalRatio, 4)),
    (t('Özgül ağırlık G (havaya göre)', 'Specific gravity G (air = 1)'), t.n(s.sg, 4)),
    (t('Molar kütle', 'Molar mass'), '${t.n(s.molarMass * 1000, 3)} g/mol'),
  ];

  void _useInCalculation(T t, double atm) {
    final store = StoreScope.read(context);
    if (!store.canCreate) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t('Bu çalışma alanında proje oluşturma yetkiniz yok.', 'You cannot create projects in this workspace.'),
          ),
        ),
      );
      return;
    }
    final g = _rec;
    final user = _userGas;
    final doc = GasDoc()
      ..gasId = user != null ? 'custom' : g.id
      ..tK = _tK
      ..p1 = _p
      ..p2 = atm + (_p - atm) * 0.9
      ..gauge = _gauge
      ..zMethod = _zm ?? (g.naturalGas ? ZMethod.cnga : defaultZMethod(g))
      ..zFixed = _zFix;
    if (doc.p2 <= 0) doc.p2 = _p * 0.9;
    if (user != null) doc.useUserGas(user);
    final p = store.create(
      '${t('Gaz hattı', 'Gas line')} — ${g.name(t.isTr)}',
      module: 'gas',
      ext: {'gas': doc.toJson()},
    );
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => GasPage(projectId: p.id)));
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final st = settingsOf(context);
    final gauge = _gauge ?? st.gaugePressure;
    final atm = st.atmPa;
    final g = _rec;
    final ok = _bad.isEmpty;
    final s = ok ? _state(g, atm) : null;
    final hasStore = context.getInheritedWidgetOfExactType<StoreScope>() != null;
    final fallback = _zm == ZMethod.pengRobinson && !hasCriticalData(g);
    final user = _userGas;
    final zMissing = user != null && !user.hasCritical && _method == ZMethod.ideal;

    final inputs = <Widget>[
      GasSection(t('Gaz ve koşullar', 'Gas and conditions')),
      ChoiceRow(
        label: t('Gaz', 'Gas'),
        value: g.name(t.isTr),
        detail: _userGas != null
            ? '${t('Gazlarım', 'My gases')} · ${userGasDetail(context, _userGas!)}'
            : (g.naturalGas ? 'G ${t.n(g.sg ?? g.molarMass / mAir, 2)}' : g.formula),
        icon: Icons.bubble_chart_outlined,
        onTap: _pickGas,
      ),
      const SizedBox(height: 12),
      UnitField(
        key: const ValueKey('tK'),
        quantity: 'temperature',
        si: _tK,
        label: t('Sıcaklık', 'Temperature'),
        min: 0,
        minExclusive: true,
        onChanged: (v) => _num('tK', v, (x) => _tK = x),
      ),
      const SizedBox(height: 12),
      // typed in the chosen reference, stored and computed in absolute Pa
      UnitField(
        key: ValueKey('p-$gauge-$atm'),
        quantity: 'pressure',
        si: gasDisplayPa(_p, st, _gauge),
        label: '${t('Basınç', 'Pressure')} (${gauge ? t('gösterge', 'gauge') : t('mutlak', 'absolute')})',
        min: gasDisplayPa(0, st, _gauge),
        minExclusive: true,
        onChanged: (v) => _num('p', v, (x) => _p = gasAbsPa(x, st, _gauge)),
      ),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: true, label: Text(t('Gösterge', 'Gauge'))),
          ButtonSegment(value: false, label: Text(t('Mutlak', 'Absolute'))),
        ],
        selected: {gauge},
        onSelectionChanged: (v) => _set(() => _gauge = v.first == st.gaugePressure ? null : v.first),
      ),
      const SizedBox(height: 12),
      ChoiceRow(
        label: t('Z yöntemi', 'Z method'),
        value: _zm == null
            ? t('Önerilen: ${zMethodName(t, _method)}', 'Recommended: ${zMethodName(t, _method)}')
            : zMethodName(t, _zm!),
        detail: zMethodHint(t, _method),
        onTap: _pickZ,
      ),
      if (_zm == ZMethod.fixed) ...[
        const SizedBox(height: 12),
        PlainNumField(
          key: const ValueKey('zFix'),
          label: 'Z',
          value: _zFix,
          min: 0.05,
          max: 2,
          onChanged: (v) => _num('zFix', v, (x) => _zFix = x),
        ),
      ],
      const SizedBox(height: 16),
      Text(
        t(
          'Referans tablolar 1 atm’dedir. Basınç etkisi Z için hal denklemi veya korelasyonla, k için '
              'Peng-Robinson artık terimiyle eklenir; viskozitede basınç etkisi ihmal edilir.',
          'Reference tables are at 1 atm. Pressure effects are added through an equation of state or '
              'correlation for Z and a Peng-Robinson residual term for k; viscosity ignores pressure.',
        ),
        style: TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 13.5),
      ),
      if (user != null) ...[
        const SizedBox(height: 8),
        Text(
          [
            user.hasSutherland
                ? t(
                    'Bu gazın viskozitesi Sutherland yasasıyla sıcaklığa göre değişir.',
                    'The viscosity of this gas follows Sutherland’s law with temperature.',
                  )
                : t(
                    'Bu gazın viskozitesi girilen sabit değerdir (Sutherland sabiti verilmedi).',
                    'The viscosity of this gas is the constant value entered (no Sutherland constant given).',
                  ),
            if (user.mix != null) ...[
              '${t('Karışım (mol)', 'Mixture (mole)')}: ${mixText(t, user.mix!)}.',
              mixMethodText(t),
            ],
          ].join(' '),
          style: TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 13.5),
        ),
      ],
      if (zMissing) ...[
        const SizedBox(height: 12),
        MessageBox(
          key: const ValueKey('gas-z-missing'),
          kind: MessageKind.info,
          lines: [zMissingDataText(t)],
        ),
      ],
    ];

    final results = <Widget>[
      GasSection(t('Özellikler', 'Properties')),
      if (s == null)
        MessageBox(
          kind: MessageKind.info,
          lines: [t('Kırmızı ile işaretli alanları düzeltin.', 'Fix the fields marked in red.')],
        )
      else ...[
        RepaintBoundary(
          key: _shotKey,
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${g.name(t.isTr)} · ${fmtQ(context, 'temperature', _tK)} · ${_pressureText(t, st)}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                  ),
                ),
                ResultTile(
                  label: t('Yoğunluk', 'Density'),
                  quantity: 'density',
                  si: s.rhoReal,
                  emphasis: true,
                  helper: t('Z = ${t.n(s.z, 5)} ile', 'with Z = ${t.n(s.z, 5)}'),
                ),
                const SizedBox(height: 10),
                TileGrid(
                  children: [
                    ResultTile(
                      label: t('Sıkıştırılabilirlik Z', 'Compressibility Z'),
                      quantity: '',
                      si: s.z,
                      digits: 5,
                      helper: zMissing ? t('ideal gaz: kritik veri yok', 'ideal gas: no critical data') : null,
                      level: s.zOutOfRange ? ResultLevel.warning : ResultLevel.normal,
                    ),
                    ResultTile(
                      label: t('İdeal gaz yoğunluğu', 'Ideal-gas density'),
                      quantity: 'density',
                      si: s.rhoIdeal,
                    ),
                    ResultTile(
                      label: t('Dinamik viskozite', 'Dynamic viscosity'),
                      quantity: 'dynvisc',
                      si: s.viscosity,
                    ),
                    ResultTile(
                      label: t('Kinematik viskozite', 'Kinematic viscosity'),
                      quantity: 'kinvisc',
                      si: s.kinematicViscosity,
                    ),
                    ResultTile(
                      label: t('Özgül ısı oranı k', 'Specific heat ratio k'),
                      quantity: '',
                      si: s.k,
                      digits: 4,
                    ),
                    ResultTile(label: t('Ses hızı', 'Speed of sound'), quantity: 'velocity', si: s.sonic),
                    ResultTile(
                      label: t('İzotermal ses hızı', 'Isothermal speed of sound'),
                      quantity: 'velocity',
                      si: s.sonicIsothermal,
                    ),
                    ResultTile(
                      label: t('Kritik basınç oranı', 'Critical pressure ratio'),
                      quantity: '',
                      si: s.criticalRatio,
                      digits: 4,
                    ),
                    ResultTile(
                      label: t('Özgül hacim', 'Specific volume'),
                      quantity: '',
                      si: s.specificVolume,
                      digits: 5,
                      unitText: 'm³/kg',
                    ),
                    ResultTile(label: t('Özgül ağırlık G', 'Specific gravity G'), quantity: '', si: s.sg, digits: 4),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (s.zOutOfRange || fallback) ...[
          const SizedBox(height: 12),
          MessageBox(
            kind: MessageKind.warning,
            lines: [
              if (fallback) warningText(t, GasWarning.zMethodFallback),
              if (s.zOutOfRange) warningText(t, GasWarning.zOutOfRange),
            ],
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (hasStore)
              FilledButton.icon(
                onPressed: () => _useInCalculation(t, atm),
                icon: const Icon(Icons.east),
                label: Text(t('Bu değerlerle hesapla', 'Use in a gas line calculation')),
              ),
            OutlinedButton.icon(
              onPressed: () => copyText(context, _copyText(t, s, st)),
              icon: const Icon(Icons.content_copy_outlined),
              label: Text(t('Kopyala', 'Copy')),
            ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        title: Text(t('Tüm gazlar tablosu', 'All gases table'), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          t(
            'Aynı sıcaklık ve basınçta, önerilen Z yöntemiyle',
            'At the same temperature and pressure, recommended Z method',
          ),
        ),
        value: _all,
        onChanged: (v) => _set(() => _all = v),
      ),
      if (_all && ok) _allTable(t, cs, atm),
      const SizedBox(height: 24),
    ];

    return ModuleScaffold(
      title: t('Gaz özellikleri', 'Gas properties'),
      accent: _accent(cs),
      actions: [
        if (s != null) ...[
          IconButton(
            tooltip: t('Kopyala', 'Copy'),
            onPressed: () => copyText(context, _copyText(t, s, st)),
            icon: const Icon(Icons.content_copy_outlined),
          ),
          IconButton(
            tooltip: t('Excel (xlsx) olarak kaydet', 'Save as Excel (xlsx)'),
            onPressed: () => saveXlsx(
              context,
              safeFileName('${t('gaz-ozellikleri', 'gas-properties')}-${g.name(t.isTr)}', fallback: 'gas'),
              _xlsx(t, s, st),
            ),
            icon: const Icon(Icons.grid_on_outlined),
          ),
          CopyImageButton(
            boundaryKey: _shotKey,
            fileName: safeFileName(g.name(t.isTr), fallback: 'gas'),
          ),
        ],
      ],
      inputs: inputs,
      results: results,
    );
  }

  /// Built-in and "My gases" records at the current T and P (recommended Z method), sorted by name.
  List<(GasRecord, GasState)> _allRows(T t) => [
    for (final g in [...gasTable, for (final u in userGasesOf(UserDb.instance)) u.toRecord()])
      (g, gasState(g, _tK, _p)),
  ]..sort((a, b) => a.$1.name(t.isTr).compareTo(b.$1.name(t.isTr)));

  Widget _allTable(T t, ColorScheme cs, double atm) {
    final rows = _allRows(t);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
          columnSpacing: 18,
          showCheckboxColumn: false,
          columns: [
            DataColumn(label: Text(t('Gaz', 'Gas'))),
            DataColumn(label: Text(t('Yoğunluk', 'Density')), numeric: true),
            const DataColumn(label: Text('Z'), numeric: true),
            DataColumn(label: Text(t('Viskozite', 'Viscosity')), numeric: true),
            const DataColumn(label: Text('k'), numeric: true),
            DataColumn(label: Text(t('Ses hızı', 'Sonic')), numeric: true),
          ],
          rows: [
            for (final (g, s) in rows)
              DataRow(
                selected: g.id == _gas || g.id == _rec.id,
                onSelectChanged: (_) => _set(() => _gas = g.id),
                cells: [
                  DataCell(Text(g.name(t.isTr))),
                  DataCell(Text(fmtQ(context, 'density', s.rhoReal))),
                  DataCell(Text(t.n(s.z, 4))),
                  DataCell(Text(fmtQ(context, 'dynvisc', s.viscosity))),
                  DataCell(Text(s.k.isNaN ? '–' : t.n(s.k, 3))),
                  DataCell(Text(s.sonic.isNaN ? '–' : fmtQ(context, 'velocity', s.sonic))),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

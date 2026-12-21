// Lane G — gas line page (single pipe, isothermal compressible flow; research 08).
import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/settings.dart';
import '../../data/db/db.dart';
import '../../data/db/fitting_library.dart';
import '../../ui/common.dart';
import '../../ui/db_pickers.dart';
import '../../ui/export.dart';
import '../../ui/image_copy.dart';
import '../../ui/module_scaffold.dart';
import '../../ui/unit_field.dart';
import '../../ui/xlsx_kit.dart';
import 'gas_core.dart';
import 'gas_report.dart';
import 'gas_state.dart';
import 'gas_user.dart';
import 'gas_widgets.dart';

/// Module accent (same as the registry entry).
Color gasAccent(ColorScheme cs) =>
    cs.brightness == Brightness.dark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C);

/// Sum of the picked fittings' K at the current diameter (database K-methods, fully turbulent).
double docFittingK(GasDoc doc) {
  var k = 0.0;
  final dMm = (doc.d > 0 ? doc.d : 0.1) * 1000;
  for (final f in doc.fittings) {
    final r = resolveFitting(f.id, doc.fitSnaps[f.id]);
    if (r == null) continue;
    final kk = Db.fittingK(r, dMm: dMm);
    if (kk.isFinite && kk > 0) k += kk * f.qty;
  }
  return k;
}

/// Copies user fittings picked by older versions into the project. Needs a loaded library.
void captureFittingSnaps(GasDoc doc) {
  for (final f in doc.fittings) {
    if (doc.fitSnaps.containsKey(f.id)) continue;
    final s = librarySnapshot(f.id);
    if (s != null) doc.fitSnaps[f.id] = s;
  }
}

class GasPage extends StatelessWidget {
  const GasPage({super.key, required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context) {
    final p = StoreScope.read(context).byId(projectId);
    if (p == null) {
      final t = T.of(context);
      return Scaffold(
        appBar: AppBar(title: Text(t('Gaz hattı', 'Gas line'))),
        body: Center(child: Text(t('Proje bulunamadı.', 'Project not found.'))),
      );
    }
    return _GasView(key: ValueKey(p.id), project: p);
  }
}

/// One-line home-card summary: equation and the solved value ('' = no payload yet).
/// [settings]: the user's settings (standard condition, atmosphere, gauge/absolute,
/// units); defaults when omitted.
String gasSummary(T t, Project p, [AppSettings? settings]) {
  final raw = p.ext['gas'];
  if (raw == null) return '';
  final doc = GasDoc.fromJson(raw);
  final s = settings ?? AppSettings();
  doc.fittingK = docFittingK(doc);
  final input = doc.input(s.stdCondition, s.atmPa);
  final r = solveGasPipe(input);
  final d = GasReportData(doc: doc, input: input, result: r, settings: s, project: p.name);
  final head = equationShort(t, doc.equation);
  final name = unknownName(t, doc.unknown, valve: doc.rsValve);
  if (!r.ok) return '$head · $name: –';
  return '$head · $name: ${GasFmt(t, d).solved(r)}';
}

class _GasView extends StatefulWidget {
  const _GasView({super.key, required this.project});
  final Project project;

  @override
  State<_GasView> createState() => _GasViewState();
}

/// Which input field keys a given unknown hides ([valve]: the restriction is a valve).
String _unknownKey(GasUnknown u, bool valve) => switch (u) {
      GasUnknown.outletPressure => 'p2',
      GasUnknown.inletPressure => 'p1',
      GasUnknown.flow => 'flow',
      GasUnknown.diameter => 'd',
      GasUnknown.length => 'L',
      GasUnknown.restrictionSize => valve ? 'rsKv' : 'rsD',
    };

class _GasViewState extends State<_GasView> {
  late GasDoc doc;

  /// Keys of fields whose current text is invalid (no calculation until fixed).
  final Set<String> _bad = {};

  /// Result area copied as an image.
  final _shotKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    doc = GasDoc.fromJson(widget.project.ext['gas']);
    UserDb.instance.addListener(_userDbChanged);
    UserDb.instance.load().then((_) => _userDbChanged());
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_userDbChanged);
    super.dispose();
  }

  /// A "My gases" entry used by this project was edited (here or in another project): refresh the copy.
  void _userDbChanged() {
    if (!mounted) return;
    captureFittingSnaps(doc);
    final uid = doc.userGasId;
    final g = uid == null ? null : userGasById(UserDb.instance, uid);
    if (doc.syncUserGas(g)) {
      _set(() {});
    } else {
      setState(() {});
    }
  }

  void _set(VoidCallback f) {
    setState(f);
    widget.project.ext['gas'] = doc.toJson();
    StoreScope.read(context).touch(widget.project);
  }

  void _num(String key, double? v, void Function(double) apply) => _set(() {
        if (v == null) {
          _bad.add(key);
        } else {
          _bad.remove(key);
          apply(v);
        }
      });

  void _unit(String key, String u) => _set(() => doc.units[key] = u);

  Set<String> get _relevantBad {
    final hidden = <String>{
      _unknownKey(doc.unknown, doc.rsValve),
      if (doc.unknown == GasUnknown.flow) ...{'q', 'm'},
      if (doc.basis == 'mass') 'q' else 'm',
      if (doc.zMethod != ZMethod.fixed) 'zFix',
      if (doc.fixedFriction == null) 'fFix',
      if (!equationEmpirical(doc.equation)) 'eff',
      if (doc.equation != GasEquation.aga) 'df',
      if (!doc.rsOn || doc.rsValve) ...{'rsD', 'rsCd'},
      if (!doc.rsOn || !doc.rsValve) ...{'rsKv', 'rsXt'},
    };
    return _bad.difference(hidden);
  }

  Color _unknownColor(ColorScheme cs, GasUnknown u) => switch (u) {
        GasUnknown.outletPressure || GasUnknown.inletPressure => gasAccent(cs),
        GasUnknown.flow => cs.secondary,
        GasUnknown.diameter => cs.tertiary,
        GasUnknown.length =>
          cs.brightness == Brightness.dark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
        GasUnknown.restrictionSize =>
          cs.brightness == Brightness.dark ? const Color(0xFFF9A8D4) : const Color(0xFFBE185D),
      };

  // -------------------------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------------------------

  Future<void> _pickGas() async {
    final c = await showGasPicker(context,
        currentId: doc.gasId,
        currentUid: doc.userGasId,
        custom: doc.isCustom ? doc.customAsUserGas : null);
    if (c == null || !mounted) return;
    _set(() {
      // ideal gas only because the previous gas had no critical data: pick a method again
      final wasForced = doc.zIdealForMissingData;
      final custom = c.custom;
      if (custom != null) {
        doc.useUserGas(custom);
      } else {
        doc.gasId = c.id;
        doc.userGasId = null;
      }
      if (doc.zMethod != ZMethod.fixed && (doc.zMethod != ZMethod.ideal || wasForced)) {
        doc.zMethod = doc.suggestedZMethod;
      }
    });
  }

  Future<void> _pickEquation(GasFluid g) async {
    final t = T.of(context);
    final e = await showOptionSheet<GasEquation>(context,
        title: t('Akış denklemi', 'Flow equation'),
        current: doc.equation,
        options: [
          for (final e in GasEquation.values)
            (
              value: e,
              title: equationName(t, e),
              subtitle: equationHint(t, e),
              dim: equationEmpirical(e) && !g.naturalGasLike,
            ),
        ]);
    if (e == null || !mounted) return;
    _set(() {
      doc.equation = e;
      if (e == GasEquation.aga || equationEmpirical(e)) doc.fixedFriction = null;
    });
  }

  Future<void> _pickZ() async {
    final t = T.of(context);
    final z = await showOptionSheet<ZMethod>(context,
        title: t('Sıkıştırılabilirlik faktörü Z', 'Compressibility factor Z'),
        current: doc.zMethod,
        options: [
          for (final z in ZMethod.values)
            (value: z, title: zMethodName(t, z), subtitle: zMethodHint(t, z), dim: false),
        ]);
    if (z == null || !mounted) return;
    _set(() => doc.zMethod = z);
  }

  Future<void> _pickBase(AppSettings st) async {
    final t = T.of(context);
    final app = stdConditionById(stdIdFromSetting(st.stdCondition));
    final v = await showOptionSheet<String>(context,
        title: t('Standart koşul', 'Standard condition'),
        current: doc.baseId ?? '',
        options: [
          (
            value: '',
            title: t('Uygulama ayarı', 'App setting'),
            subtitle: app.label,
            dim: false,
          ),
          for (final c in stdConditions) (value: c.id, title: c.label, subtitle: null, dim: false),
        ]);
    if (v == null || !mounted) return;
    _set(() => doc.baseId = v.isEmpty ? null : v);
  }

  Future<void> _pickPipe() async {
    final r = await showPipePicker(context, materialId: doc.materialId, nominal: doc.nominal);
    if (r == null || !mounted) return;
    _set(() {
      doc.materialId = r.material.id;
      doc.nominal = r.size.nominal;
      doc.d = r.size.idMm / 1000;
      doc.rough = r.material.roughMm / 1000;
      _bad
        ..remove('d')
        ..remove('e');
    });
  }

  Future<void> _editFittings() async {
    final list = await showFittingListEditor(context,
        current: doc.fittings, dMm: (doc.d > 0 ? doc.d : 0.1) * 1000, snaps: doc.fitSnaps);
    if (list == null || !mounted) return;
    _set(() {
      doc.fittings = [for (final f in list) if (f.qty > 0) (id: f.fitting.id, qty: f.qty)];
      doc.fitSnaps = {for (final f in list) if (f.qty > 0) f.fitting.id: ?snapshotOf(f.fitting)};
    });
  }

  GasReportData? _data(GasPipeInput input, GasPipeResult? r, Map<GasEquation, GasPipeResult>? cmp,
          AppSettings st) =>
      r == null
          ? null
          : GasReportData(
              doc: doc,
              input: input,
              result: r,
              settings: st,
              project: widget.project.name.trim().isEmpty
                  ? T.of(context)('Gaz hattı', 'Gas line')
                  : widget.project.name.trim(),
              compare: cmp);

  // -------------------------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final st = settingsOf(context);
    final gauge = doc.gauge ?? st.gaugePressure;
    final atm = st.atmPa;
    doc.fittingK = docFittingK(doc);
    final input = doc.input(st.stdCondition, atm);
    final bad = _relevantBad;
    final r = bad.isEmpty ? solveGasPipe(input) : null;
    final cmp = bad.isEmpty && doc.compare ? compareEquations(input) : null;
    final data = _data(input, r, cmp, st);
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final title = widget.project.name.trim().isEmpty ? t('Gaz hattı', 'Gas line') : widget.project.name.trim();

    return ModuleScaffold(
      title: t('Gaz hattı', 'Gas line'),
      project: widget.project,
      accent: gasAccent(cs),
      actions: [
        IconButton(
          tooltip: t('Özeti kopyala', 'Copy summary'),
          onPressed: data == null ? null : () => copyText(context, gasSummaryText(t, data)),
          icon: const Icon(Icons.content_copy_outlined),
        ),
        IconButton(
          tooltip: t('CSV olarak kaydet', 'Save as CSV'),
          onPressed: data == null
              ? null
              : () => saveText(context, '${safeFileName(title, fallback: 'gas')}.csv', gasCsv(t, data)),
          icon: const Icon(Icons.table_view_outlined),
        ),
        IconButton(
          tooltip: t('Excel (xlsx) olarak kaydet', 'Save as Excel (xlsx)'),
          onPressed: data == null
              ? null
              : () => saveXlsx(context, safeFileName(title, fallback: 'gas'), gasXlsxSheets(t, data)),
          icon: const Icon(Icons.grid_on_outlined),
        ),
        CopyImageButton(boundaryKey: _shotKey, fileName: safeFileName(title, fallback: 'gas')),
        IconButton(
          tooltip: t('PDF rapor', 'PDF report'),
          onPressed: data == null ? null : () => exportGasPdf(context, data),
          icon: const Icon(Icons.picture_as_pdf_outlined),
        ),
      ],
      inputs: _inputs(t, cs, st, input, r, gauge, atm),
      results: _results(t, cs, st, input, r, cmp, bad, gauge, atm),
      bottom: wide ? null : _bottomBar(t, cs, r, data, bad),
    );
  }

  // ---- inputs ---------------------------------------------------------------------------------

  List<Widget> _inputs(T t, ColorScheme cs, AppSettings st, GasPipeInput input, GasPipeResult? r,
      bool gauge, double atm) {
    final u = doc.unknown;
    final g = input.gas;
    final pressureUnknown = u == GasUnknown.outletPressure || u == GasUnknown.inletPressure;
    const gap = SizedBox(height: 12);

    // typed and shown in the document's reference (gauge/absolute); stored and solved in absolute Pa
    Widget pressure(String key, String label, double abs, void Function(double) apply) => UnitField(
          key: ValueKey('p-$key-$gauge-$atm'),
          quantity: 'pressure',
          si: gasDisplayPa(abs, st, doc.gauge),
          label: '$label (${gauge ? t('gösterge', 'gauge') : t('mutlak', 'absolute')})',
          unit: doc.units[key],
          onUnitChanged: (v) => _unit(key, v),
          min: gasDisplayPa(0, st, doc.gauge),
          minExclusive: true,
          onChanged: (v) => _num(key, v, (x) => apply(gasAbsPa(x, st, doc.gauge))),
        );

    final outOfScope = r == null
        ? const <GasWarning>[]
        : [
            for (final w in r.warnings)
              if (w == GasWarning.notNaturalGas ||
                  w == GasWarning.reynoldsOutsideRange ||
                  w == GasWarning.agaLowReynolds)
                w
          ];

    final pipeLabel = () {
      final m = doc.materialId == null ? null : Db.materialById(doc.materialId!);
      if (m == null || doc.nominal == null) return null;
      return '${m.name(t.isTr)} · ${doc.nominal}';
    }();

    return [
      GasSection(t('Ne hesaplanacak?', 'Solve for')),
      _UnknownSelector(
        value: u,
        colorOf: (x) => _unknownColor(cs, x),
        onChanged: (x) => _set(() => doc.solveFor(x)),
      ),
      if (pressureUnknown) ...[
        const SizedBox(height: 8),
        SegmentedButton<GasUnknown>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: GasUnknown.outletPressure, label: Text(t('Çıkış basıncı P2', 'Outlet P2'))),
            ButtonSegment(value: GasUnknown.inletPressure, label: Text(t('Giriş basıncı P1', 'Inlet P1'))),
          ],
          selected: {u},
          onSelectionChanged: (s) => _set(() => doc.unknown = s.first),
        ),
      ],
      if (u == GasUnknown.restrictionSize) ...[
        const SizedBox(height: 8),
        Text(
            t('Giriş ve çıkış basıncı ile debi verilir; borunun kendi kaybı düşülür, kalan basınç farkı için '
                    'gereken vana katsayısı (veya orifis çapı) bulunur.',
                'Inlet pressure, outlet pressure and flow are given; the pipe takes its own loss and the valve coefficient '
                    '(or orifice bore) is found for the pressure drop that is left.'),
            style: TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 14)),
      ],

      GasSection(t('Gaz', 'Gas')),
      ChoiceRow(
        label: t('Gaz', 'Gas'),
        value: doc.gasName(t),
        detail: 'M ${t.n(g.molarMass * 1000, 2)} g/mol · G ${t.n(g.sg, 3)} · '
            'μ ${fmtQ(context, 'dynvisc', g.viscosity)}${g.k == null ? '' : ' · k ${t.n(g.k!, 3)}'}',
        icon: Icons.bubble_chart_outlined,
        onTap: _pickGas,
      ),
      gap,
      UnitField(
        key: const ValueKey('tK'),
        quantity: 'temperature',
        si: doc.tK,
        label: t('Akış sıcaklığı', 'Flow temperature'),
        unit: doc.units['tK'],
        onUnitChanged: (v) => _unit('tK', v),
        min: 0,
        minExclusive: true,
        onChanged: (v) => _num('tK', v, (x) => doc.tK = x),
      ),
      gap,
      ChoiceRow(
        label: t('Sıkıştırılabilirlik Z', 'Compressibility Z'),
        value: docZMethodText(t, doc),
        detail: r != null && r.ok ? 'Z ${t.n(r.zAvg, 4)} @ P ${t('ort.', 'avg')}' : zMethodHint(t, doc.zMethod),
        onTap: _pickZ,
      ),
      if (doc.zMethod == ZMethod.fixed) ...[
        gap,
        PlainNumField(
          key: const ValueKey('zFix'),
          label: 'Z',
          value: doc.zFixed,
          min: 0.05,
          max: 2,
          onChanged: (v) => _num('zFix', v, (x) => doc.zFixed = x),
        ),
      ],

      if (doc.zIdealForMissingData) ...[
        gap,
        MessageBox(
            key: const ValueKey('gas-z-missing'), kind: MessageKind.info, lines: [zMissingDataText(t)]),
      ],

      GasSection(t('Denklem', 'Equation')),
      ChoiceRow(
        label: t('Akış denklemi', 'Flow equation'),
        value: equationName(t, doc.equation),
        onTap: () => _pickEquation(g),
        icon: Icons.functions,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text(equationHint(t, doc.equation),
            style: TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 14)),
      ),
      if (outOfScope.isNotEmpty) ...[
        const SizedBox(height: 10),
        MessageBox(kind: MessageKind.warning, lines: [for (final w in outOfScope) warningText(t, w)]),
      ],
      if (equationEmpirical(doc.equation)) ...[
        gap,
        UnitField(
          key: const ValueKey('eff'),
          quantity: 'fraction',
          si: doc.efficiency,
          label: t('Boru hattı verimi E', 'Pipeline efficiency E'),
          helper: t('Tipik 0,90–1,00', 'Typically 0.90–1.00'),
          unit: doc.units['eff'],
          onUnitChanged: (v) => _unit('eff', v),
          min: 0,
          minExclusive: true,
          max: 1.2,
          onChanged: (v) => _num('eff', v, (x) => doc.efficiency = x),
        ),
      ],
      if (doc.equation == GasEquation.aga) ...[
        gap,
        PlainNumField(
          key: const ValueKey('df'),
          label: t('Sürükleme katsayısı Df', 'Drag factor Df'),
          helper: t('Tipik 0,90–0,99 (bükümlere ve vanalara göre)', 'Typically 0.90–0.99 (bends and valves)'),
          value: doc.dragFactor,
          min: 0.5,
          max: 1.0,
          onChanged: (v) => _num('df', v, (x) => doc.dragFactor = x),
        ),
      ],
      if (doc.equation == GasEquation.general || doc.equation == GasEquation.complete) ...[
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(t('Sabit sürtünme katsayısı', 'Fixed friction factor')),
          subtitle: Text(doc.fixedFriction == null
              ? t('Kapalı: Colebrook-White ile hesaplanır', 'Off: computed with Colebrook-White')
              : t('Darcy f elle girildi', 'Darcy f entered by hand')),
          value: doc.fixedFriction != null,
          onChanged: (on) => _set(() {
            doc.fixedFriction = on ? ((r != null && r.ok && r.f.isFinite) ? r.f : 0.02) : null;
            _bad.remove('fFix');
          }),
        ),
        if (doc.fixedFriction != null)
          PlainNumField(
            key: const ValueKey('fFix'),
            label: t('Darcy sürtünme katsayısı f', 'Darcy friction factor f'),
            value: doc.fixedFriction,
            min: 0,
            minExclusive: true,
            max: 0.2,
            digits: 5,
            onChanged: (v) => _num('fFix', v, (x) => doc.fixedFriction = x),
          ),
      ],

      GasSection(
        t('Basınç', 'Pressure'),
        trailing: SegmentedButton<bool>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            ButtonSegment(value: true, label: Text(t('Gösterge', 'Gauge')), tooltip: t('Atmosfere göre', 'Relative to atmosphere')),
            ButtonSegment(value: false, label: Text(t('Mutlak', 'Absolute'))),
          ],
          selected: {gauge},
          // the same choice as the app setting is stored as "follow the app setting"
          onSelectionChanged: (s) => _set(() => doc.gauge = s.first == st.gaugePressure ? null : s.first),
        ),
      ),
      if (u != GasUnknown.inletPressure) ...[
        pressure('p1', t('Giriş basıncı P1', 'Inlet pressure P1'), doc.p1, (x) => doc.p1 = x),
      ],
      if (u != GasUnknown.inletPressure && u != GasUnknown.outletPressure) gap,
      if (u != GasUnknown.outletPressure)
        pressure('p2', t('Çıkış basıncı P2', 'Outlet pressure P2'), doc.p2, (x) => doc.p2 = x),

      GasSection(t('Debi', 'Flow')),
      if (u != GasUnknown.flow) ...[
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'std', label: Text(t('Standart hacim', 'Standard volume'))),
            ButtonSegment(value: 'mass', label: Text(t('Kütle', 'Mass'))),
          ],
          selected: {doc.basis},
          onSelectionChanged: (s) => _set(() => doc.basis = s.first),
        ),
        gap,
        if (doc.basis == 'std')
          UnitField(
            key: const ValueKey('q'),
            quantity: 'stdflow',
            si: doc.q,
            label: t('Standart debi', 'Standard flow'),
            helper: doc.normalFlowUnit ? t('Nm³/h: 0 °C · 101,325 kPa a', 'Nm³/h: 0 °C · 101.325 kPa a') : null,
            unit: doc.units['q'],
            onUnitChanged: (v) => _unit('q', v),
            min: 0,
            minExclusive: true,
            onChanged: (v) => _num('q', v, (x) => doc.q = x),
          )
        else
          UnitField(
            key: const ValueKey('m'),
            quantity: 'massflow',
            si: doc.m,
            label: t('Kütlesel debi', 'Mass flow'),
            unit: doc.units['m'],
            onUnitChanged: (v) => _unit('m', v),
            min: 0,
            minExclusive: true,
            onChanged: (v) => _num('m', v, (x) => doc.m = x),
          ),
        gap,
      ],
      ChoiceRow(
        label: t('Standart koşul', 'Standard condition'),
        value: input.base.label,
        detail: doc.baseId == null ? t('Uygulama ayarından', 'From app settings') : null,
        onTap: () => _pickBase(st),
      ),

      GasSection(t('Boru', 'Pipe'),
          trailing: TextButton.icon(
            onPressed: _pickPipe,
            icon: const Icon(Icons.search),
            label: Text(t('Listeden seç', 'Pick from list')),
          )),
      if (pipeLabel != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(pipeLabel, style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
        ),
      if (u != GasUnknown.diameter) ...[
        UnitField(
          key: const ValueKey('d'),
          quantity: 'diameter',
          si: doc.d,
          label: t('İç çap', 'Inside diameter'),
          unit: doc.units['d'],
          onUnitChanged: (v) => _unit('d', v),
          min: 0,
          minExclusive: true,
          onChanged: (v) => _num('d', v, (x) => doc
            ..d = x
            ..nominal = null),
        ),
        gap,
      ],
      if (u != GasUnknown.length) ...[
        UnitField(
          key: const ValueKey('L'),
          quantity: 'length',
          si: doc.length,
          label: t('Boru uzunluğu', 'Pipe length'),
          unit: doc.units['L'],
          onUnitChanged: (v) => _unit('L', v),
          min: 0,
          minExclusive: true,
          onChanged: (v) => _num('L', v, (x) => doc.length = x),
        ),
        gap,
      ],
      UnitField(
        key: const ValueKey('e'),
        quantity: 'roughness',
        si: doc.rough,
        label: t('Mutlak pürüzlülük', 'Absolute roughness'),
        unit: doc.units['e'],
        onUnitChanged: (v) => _unit('e', v),
        min: 0,
        onChanged: (v) => _num('e', v, (x) => doc.rough = x),
      ),

      GasSection(t('Kot ve bağlantı elemanları', 'Elevation and fittings')),
      Row(children: [
        Expanded(
          child: UnitField(
            key: const ValueKey('z1'),
            quantity: 'elevation',
            si: doc.z1,
            label: t('Giriş kotu', 'Inlet elevation'),
            unit: doc.units['z1'],
            onUnitChanged: (v) => _unit('z1', v),
            onChanged: (v) => _num('z1', v, (x) => doc.z1 = x),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: UnitField(
            key: const ValueKey('z2'),
            quantity: 'elevation',
            si: doc.z2,
            label: t('Çıkış kotu', 'Outlet elevation'),
            unit: doc.units['z2'],
            onUnitChanged: (v) => _unit('z2', v),
            onChanged: (v) => _num('z2', v, (x) => doc.z2 = x),
          ),
        ),
      ]),
      if (doc.z1 != doc.z2 && doc.equation != GasEquation.complete) ...[
        gap,
        SegmentedButton<ElevationMethod>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
                value: ElevationMethod.averageDensity,
                label: Text(t('Ortalama yoğunluk', 'Average density'))),
            ButtonSegment(value: ElevationMethod.sParameter, label: Text(t('s parametresi', 's parameter'))),
          ],
          selected: {doc.elevation},
          onSelectionChanged: (s) => _set(() => doc.elevation = s.first),
        ),
      ],
      gap,
      OutlinedButton.icon(
        onPressed: _editFittings,
        icon: const Icon(Icons.call_split),
        label: Text(doc.fittings.isEmpty
            ? t('Bağlantı elemanı ekle', 'Add fittings')
            : t('Bağlantı elemanları (${doc.fittings.fold<int>(0, (a, f) => a + f.qty)} adet) · ΣK ${t.n(doc.fittingK, 2)}',
                'Fittings (${doc.fittings.fold<int>(0, (a, f) => a + f.qty)} pcs) · ΣK ${t.n(doc.fittingK, 2)}')),
      ),
      gap,
      PlainNumField(
        key: const ValueKey('kx'),
        label: t('Ek kayıp katsayısı K', 'Additional loss coefficient K'),
        helper: t('Listede olmayan kayıplar için (boş = 0)', 'For losses not in the list (empty = 0)'),
        value: doc.kExtra == 0 ? null : doc.kExtra,
        min: 0,
        onChanged: (v) => _set(() => doc.kExtra = v ?? 0),
      ),

      GasSection(t('Kısılma (vana / orifis)', 'Restriction (valve / orifice)')),
      SwitchListTile(
        key: const ValueKey('gas-rs-switch'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        title: Text(t('Hatta kısılma var', 'The line has a restriction')),
        subtitle: Text(t('Kontrol vanası veya orifis; boğulmuş (kritik) akışı denetler.',
            'Control valve or orifice; checks for choked (critical) flow.')),
        value: doc.rsOn,
        onChanged: (v) => _set(() => doc.setRestriction(v)),
      ),
      if (doc.rsOn) ...[
        const SizedBox(height: 4),
        SegmentedButton<RestrictionKind>(
          key: const ValueKey('gas-rs-kind'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: RestrictionKind.orifice, label: Text(t('Orifis / lüle', 'Orifice / nozzle'))),
            ButtonSegment(value: RestrictionKind.valve, label: Text(t('Vana (Kv/Cv)', 'Valve (Kv/Cv)'))),
          ],
          selected: {doc.rsKind},
          onSelectionChanged: (s) => _set(() => doc.rsKind = s.first),
        ),
        const SizedBox(height: 8),
        SegmentedButton<RestrictionPosition>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: RestrictionPosition.inlet, label: Text(t('Hat başında', 'At the inlet'))),
            ButtonSegment(value: RestrictionPosition.outlet, label: Text(t('Hat sonunda', 'At the outlet'))),
          ],
          selected: {doc.rsPos},
          onSelectionChanged: (s) => _set(() => doc.rsPos = s.first),
        ),
        gap,
        if (doc.rsValve) ...[
          if (u != GasUnknown.restrictionSize) ...[
            UnitField(
              key: const ValueKey('rsKv'),
              quantity: 'flowcoef',
              si: doc.rsKv,
              label: t('Vana katsayısı', 'Valve coefficient'),
              helper: t('Vananın o açıklıktaki değeri (üretici verisi)', 'Value at the valve’s actual opening (maker’s data)'),
              unit: doc.units['rsKv'],
              onUnitChanged: (v) => _unit('rsKv', v),
              min: 0,
              minExclusive: true,
              onChanged: (v) => _num('rsKv', v, (x) => doc.rsKv = x),
            ),
            gap,
          ],
          PlainNumField(
            key: const ValueKey('rsXt'),
            label: t('Basınç düşüm oranı katsayısı xT', 'Pressure drop ratio factor xT'),
            helper: t('Tipik: glob 0,70 · küresel ve kelebek 0,35–0,42. Üretici değerini kullanın.',
                'Typical: globe 0.70 · ball and butterfly 0.35–0.42. Use the maker’s value.'),
            value: doc.rsXt,
            min: 0,
            minExclusive: true,
            max: 1,
            onChanged: (v) => _num('rsXt', v, (x) => doc.rsXt = x),
          ),
        ] else ...[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (u != GasUnknown.restrictionSize) ...[
              Expanded(
                child: UnitField(
                  key: const ValueKey('rsD'),
                  quantity: 'diameter',
                  si: doc.rsD,
                  label: t('Ağız çapı', 'Bore diameter'),
                  unit: doc.units['rsD'],
                  onUnitChanged: (v) => _unit('rsD', v),
                  min: 0,
                  minExclusive: true,
                  onChanged: (v) => _num('rsD', v, (x) => doc.rsD = x),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: PlainNumField(
                key: const ValueKey('rsCd'),
                label: t('Akış katsayısı Cd', 'Discharge coefficient Cd'),
                helper: t('Keskin orifis 0,61 · lüle 0,95–0,99', 'Sharp orifice 0.61 · nozzle 0.95–0.99'),
                value: doc.rsCd,
                min: 0,
                minExclusive: true,
                max: 1.2,
                onChanged: (v) => _num('rsCd', v, (x) => doc.rsCd = x),
              ),
            ),
          ]),
          SwitchListTile(
            key: const ValueKey('gas-rs-approach'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(t('Yaklaşma hızını hesaba kat', 'Include the velocity of approach')),
            subtitle: Text(t('Orifis öncesi boru da bu çaptaysa açık; gaz bir depodan geliyorsa kapalı.',
                'On when the pipe before the orifice has this bore too; off when the gas comes from a vessel.')),
            value: doc.rsApproach,
            onChanged: (v) => _set(() => doc.rsApproach = v),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(restrictionMethodText(t, doc.restriction!),
              style: TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 13.5)),
        ),
        if (g.k == null) ...[
          gap,
          MessageBox(kind: MessageKind.warning, lines: [errorText(t, GasError.missingK)]),
        ],
      ],
      const SizedBox(height: 24),
    ];
  }

  // ---- results --------------------------------------------------------------------------------

  List<Widget> _results(T t, ColorScheme cs, AppSettings st, GasPipeInput input, GasPipeResult? r,
      Map<GasEquation, GasPipeResult>? cmp, Set<String> bad, bool gauge, double atm) {
    final u = doc.unknown;
    final color = _unknownColor(cs, u);
    if (r == null) {
      return [
        GasSection(t('Sonuç', 'Result')),
        MessageBox(
          kind: MessageKind.info,
          title: t('Hesap bekliyor', 'Waiting for valid inputs'),
          lines: [t('Kırmızı ile işaretli alanları düzeltin; sonuç anında güncellenir.',
              'Fix the fields marked in red; the result updates as you type.')],
        ),
      ];
    }
    final data = _data(input, r, cmp, st)!;
    final f = GasFmt(t, data);
    final pSuffix = gauge ? t('gösterge', 'gauge') : t('mutlak', 'absolute');
    // shown in the document's reference; the solver result is absolute
    double pDisp(double abs) => gasDisplayPa(abs, st, doc.gauge);
    final rs = r.restriction;

    Widget main;
    if (!r.ok) {
      main = MessageBox(kind: MessageKind.error, title: t('Çözüm yok', 'No solution'), lines: [
        errorText(t, r.error!),
        if ((r.error == GasError.choked || r.error == GasError.restrictionChoked) &&
            r.massFlowMax.isFinite &&
            r.massFlowMax > 0)
          t('Bu hat için boğulma debisi: ${f.q('massflow', r.massFlowMax)} (${f.stdFlow(r.massFlowMax)})',
              'Choked flow of this line: ${f.q('massflow', r.massFlowMax)} (${f.stdFlow(r.massFlowMax)})'),
      ]);
    } else {
      final key = _unknownKey(u, doc.rsValve);
      main = Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color, width: 2),
        ),
        padding: const EdgeInsets.all(2),
        child: switch (u) {
          GasUnknown.outletPressure || GasUnknown.inletPressure => ResultTile(
              label: '${unknownName(t, u)} ($pSuffix)',
              quantity: 'pressure',
              si: pDisp(u == GasUnknown.outletPressure ? r.p2 : r.p1),
              unit: doc.units[key],
              onUnitChanged: (v) => _unit(key, v),
              emphasis: true,
              level: r.p2 < atm ? ResultLevel.warning : ResultLevel.normal,
            ),
          GasUnknown.flow => doc.basis == 'mass'
              ? ResultTile(
                  label: t('Kütlesel debi', 'Mass flow'),
                  quantity: 'massflow',
                  si: r.massFlow,
                  unit: doc.units['m'],
                  onUnitChanged: (v) => _unit('m', v),
                  helper: rs != null && rs.choked
                      ? t('Kısılmada boğulmayla sınırlı', 'Limited by choking at the restriction')
                      : null,
                  level: rs != null && rs.choked ? ResultLevel.warning : ResultLevel.normal,
                  emphasis: true)
              : ResultTile(
                  label: t('Standart debi', 'Standard flow'),
                  quantity: 'stdflow',
                  si: massToStdFlow(r.massFlow, input.gas.molarMass,
                      doc.normalFlowUnit ? stdConditionById('0C') : input.base),
                  unit: doc.units['q'],
                  onUnitChanged: (v) => _unit('q', v),
                  helper: [
                    doc.normalFlowUnit ? '0 °C · 101,325 kPa a' : input.base.label,
                    if (rs != null && rs.choked) t('kısılmada boğulmayla sınırlı', 'limited by choking at the restriction'),
                  ].join(' · '),
                  level: rs != null && rs.choked ? ResultLevel.warning : ResultLevel.normal,
                  emphasis: true),
          GasUnknown.diameter => ResultTile(
              label: t('Gereken en küçük iç çap', 'Minimum inside diameter'),
              quantity: 'diameter',
              si: r.d,
              unit: doc.units['d'],
              onUnitChanged: (v) => _unit('d', v),
              helper: _sizeSuggestion(t, r.d),
              emphasis: true),
          GasUnknown.length => ResultTile(
              label: t('İzin verilen en büyük uzunluk', 'Maximum allowable length'),
              quantity: 'length',
              si: r.length,
              unit: doc.units['L'],
              onUnitChanged: (v) => _unit('L', v),
              emphasis: true),
          GasUnknown.restrictionSize => ResultTile(
              label: unknownName(t, u, valve: doc.rsValve),
              quantity: doc.rsValve ? 'flowcoef' : 'diameter',
              si: solvedValue(r),
              unit: doc.units[key],
              onUnitChanged: (v) => _unit(key, v),
              helper: doc.rsValve
                  ? t('Bu koşulda vananın sağlaması gereken değer; tam açık değeri bundan büyük olan vana seçin.',
                      'What the valve must provide at this condition; choose one whose fully open value is larger.')
                  : null,
              level: rs != null && rs.choked ? ResultLevel.warning : ResultLevel.normal,
              emphasis: true),
        },
      );
    }

    final tiles = !r.ok
        ? const <Widget>[]
        : <Widget>[
            ResultTile(label: t('Toplam basınç kaybı', 'Total pressure drop'), quantity: 'dp', si: r.dp),
            ResultTile(label: t('Ortalama basınç ($pSuffix)', 'Average pressure ($pSuffix)'), quantity: 'pressure', si: pDisp(r.pAvg)),
            if (u != GasUnknown.inletPressure && u != GasUnknown.outletPressure) ...[
              ResultTile(label: 'P1 ($pSuffix)', quantity: 'pressure', si: pDisp(r.p1)),
              ResultTile(label: 'P2 ($pSuffix)', quantity: 'pressure', si: pDisp(r.p2)),
            ],
            if (u == GasUnknown.flow)
              doc.basis == 'mass'
                  ? ResultTile(
                      label: t('Standart debi', 'Standard flow'),
                      quantity: 'stdflow',
                      si: massToStdFlow(r.massFlow, input.gas.molarMass, input.base),
                      helper: input.base.label)
                  : ResultTile(label: t('Kütlesel debi', 'Mass flow'), quantity: 'massflow', si: r.massFlow),
            ResultTile(
                label: t('Giriş hızı', 'Inlet velocity'),
                quantity: 'velocity',
                si: r.vIn,
                level: r.vIn > 20 ? ResultLevel.warning : ResultLevel.normal),
            ResultTile(
                label: t('Çıkış hızı', 'Outlet velocity'),
                quantity: 'velocity',
                si: r.vOut,
                level: r.vOut > 20 ? ResultLevel.warning : ResultLevel.normal),
            if (r.machOut.isFinite)
              ResultTile(
                  label: t('Mach (çıkış)', 'Mach (outlet)'),
                  quantity: '',
                  si: r.machOut,
                  digits: 3,
                  level: r.machOut > 0.3 ? ResultLevel.warning : ResultLevel.normal),
            ResultTile(
                label: t('Z (ortalama)', 'Z (average)'),
                quantity: '',
                si: r.zAvg,
                digits: 4,
                helper: doc.zIdealForMissingData ? t('ideal gaz: kritik veri yok', 'ideal gas: no critical data') : null),
            ResultTile(label: t('Reynolds sayısı', 'Reynolds number'), quantity: '', si: r.re, digits: 0),
            ResultTile(
                label: equationEmpirical(r.input.equation)
                    ? t('Eşdeğer f (Darcy)', 'Equivalent f (Darcy)')
                    : t('Sürtünme f (Darcy)', 'Friction f (Darcy)'),
                quantity: '',
                si: r.f,
                digits: 5),
            ResultTile(label: t('İletim faktörü F', 'Transmission factor F'), quantity: '', si: r.transmission, digits: 2),
            ResultTile(label: t('Giriş yoğunluğu', 'Inlet density'), quantity: 'density', si: r.rhoIn),
            ResultTile(label: t('Çıkış yoğunluğu', 'Outlet density'), quantity: 'density', si: r.rhoOut),
            ResultTile(label: t('Gerçek debi (giriş)', 'Actual flow (inlet)'), quantity: 'flow', si: r.qIn),
            ResultTile(label: t('Gerçek debi (çıkış)', 'Actual flow (outlet)'), quantity: 'flow', si: r.qOut),
            if (r.sonicOut.isFinite)
              ResultTile(label: t('Ses hızı (çıkış)', 'Speed of sound (outlet)'), quantity: 'velocity', si: r.sonicOut),
            if (r.dpFittings != 0)
              ResultTile(label: t('Bağlantı kaybı', 'Fittings loss'), quantity: 'dp', si: r.dpFittings),
            if (r.dpElevation != 0)
              ResultTile(label: t('Kot farkı etkisi', 'Elevation effect'), quantity: 'dp', si: r.dpElevation),
            if (r.leFittings > 0)
              ResultTile(label: t('Bağlantı eşdeğer uzunluğu', 'Fittings equivalent length'), quantity: 'length', si: r.leFittings),
            if (rs != null) ...[
              ResultTile(label: t('Kısılma basınç kaybı', 'Restriction pressure drop'), quantity: 'dp', si: r.dpRestriction),
              ResultTile(
                  label: rs.choked
                      ? t('Kısılma basınç oranı (boğulmuş)', 'Restriction pressure ratio (choked)')
                      : t('Kısılma basınç oranı', 'Restriction pressure ratio'),
                  quantity: '',
                  si: rs.ratio,
                  digits: 3,
                  level: rs.choked ? ResultLevel.warning : ResultLevel.normal),
              ResultTile(label: t('Kritik basınç oranı', 'Critical pressure ratio'), quantity: '', si: rs.criticalRatio, digits: 4),
              ResultTile(
                  label: t('Kısılma kritik debisi', 'Restriction critical flow'),
                  quantity: 'massflow',
                  si: rs.massFlowChoked,
                  unit: doc.units['m']),
              ResultTile(
                  label: doc.rsPos == RestrictionPosition.outlet
                      ? t('Kısılma öncesi basınç ($pSuffix)', 'Before the restriction ($pSuffix)')
                      : t('Kısılma sonrası basınç ($pSuffix)', 'After the restriction ($pSuffix)'),
                  quantity: 'pressure',
                  si: pDisp(doc.rsPos == RestrictionPosition.outlet ? rs.pUp : r.pipeP1)),
              if (rs.beta > 0)
                ResultTile(
                    label: t('Çap oranı β = d/D', 'Diameter ratio β = d/D'),
                    quantity: '',
                    si: rs.beta,
                    digits: 3,
                    level: rs.beta > 0.75 ? ResultLevel.warning : ResultLevel.normal),
              if (rs.spec.isValve) ...[
                ResultTile(
                    label: 'x = Δp/P1',
                    quantity: '',
                    si: rs.x,
                    digits: 3,
                    helper: t('Boğulma sınırı Fk·xT = ${t.n(rs.xChoked, 3)}', 'Choked limit Fk·xT = ${t.n(rs.xChoked, 3)}'),
                    level: rs.choked ? ResultLevel.warning : ResultLevel.normal),
                ResultTile(label: t('Genleşme katsayısı Y', 'Expansion factor Y'), quantity: '', si: rs.y, digits: 3),
              ],
            ],
          ];

    return [
      // everything inside the boundary is what "copy as image" captures
      RepaintBoundary(
        key: _shotKey,
        child: ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GasSection(t('Sonuç', 'Result'),
                trailing: Text(equationShort(t, r.input.equation),
                    style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600))),
            main,
            if (tiles.isNotEmpty) ...[
              const SizedBox(height: 10),
              TileGrid(children: tiles),
            ],
            if (r.ok && r.warnings.isNotEmpty) ...[
              const SizedBox(height: 12),
              MessageBox(
                kind: MessageKind.warning,
                title: t('Dikkat', 'Check'),
                lines: gasWarningLines(t, r),
              ),
            ],
            const SizedBox(height: 4),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        title: Text(t('Tüm denklemleri karşılaştır', 'Compare all equations'),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(t('Aynı girdilerle yedi denklemin sonucu', 'The seven equations with the same inputs')),
        value: doc.compare,
        onChanged: (v) => _set(() => doc.compare = v),
      ),
      if (cmp != null) ..._compare(t, cs, data, cmp, color),
      const SizedBox(height: 24),
    ];
  }

  String? _sizeSuggestion(T t, double dReq) {
    final mat = doc.materialId;
    if (mat == null) return null;
    final sizes = [...Db.sizes(mat)]..sort((a, b) => a.idMm.compareTo(b.idMm));
    for (final s in sizes) {
      if (s.idMm >= dReq * 1000) {
        return t('Önerilen: ${s.label} (iç çap ${t.n(s.idMm, 1)} mm)', 'Suggested: ${s.label} (ID ${t.n(s.idMm, 1)} mm)');
      }
    }
    return t('Seçili malzemede yeterli boyut yok', 'No large enough size in the selected material');
  }

  List<Widget> _compare(T t, ColorScheme cs, GasReportData data, Map<GasEquation, GasPipeResult> cmp, Color color) {
    final f = GasFmt(t, data);
    final pressureUnknown =
        doc.unknown == GasUnknown.outletPressure || doc.unknown == GasUnknown.inletPressure;
    final bars = <CompareBar>[
      for (final e in GasEquation.values)
        () {
          final r = cmp[e]!;
          final v = !r.ok ? double.nan : (pressureUnknown ? r.dp : solvedValue(r));
          return (
            label: equationShort(t, e),
            value: v,
            text: !r.ok ? t('çözüm yok', 'no result') : (pressureUnknown ? f.q('dp', r.dp) : f.solved(r)),
            selected: e == doc.equation,
            dim: !r.ok || equationOutOfScope(r),
          );
        }(),
    ];
    final table = gasCompareTable(t, data);
    return [
      const SizedBox(height: 4),
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                pressureUnknown
                    ? t('Basınç kaybı', 'Pressure drop')
                    : unknownName(t, doc.unknown, valve: doc.rsValve),
                style: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            CompareBars(bars: bars, color: color),
            const SizedBox(height: 6),
            Text(t('Soluk çubuklar: çözümsüz veya denklemin kapsamı dışında. Seçili denklem koyu.',
                    'Faded bars: no result or outside the equation\'s scope. The selected equation is solid.'),
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingTextStyle: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
            columnSpacing: 20,
            showCheckboxColumn: false,
            columns: [
              for (var i = 0; i < table.headers.length; i++)
                DataColumn(label: Text(table.headers[i]), numeric: i >= 1 && i <= 4),
            ],
            rows: [
              for (var j = 0; j < table.rows.length; j++)
                DataRow(
                  selected: GasEquation.values[j] == doc.equation,
                  onSelectChanged: (_) => _set(() => doc.equation = GasEquation.values[j]),
                  cells: [for (final c in table.rows[j]) DataCell(Text(c))],
                ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
        child: Text(t('Bir satıra dokunarak o denklemi seçin.', 'Tap a row to make that equation the selected one.'),
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
      ),
    ];
  }

  Widget _bottomBar(T t, ColorScheme cs, GasPipeResult? r, GasReportData? data, Set<String> bad) {
    final color = _unknownColor(cs, doc.unknown);
    final String value;
    final Color valueColor;
    if (r == null) {
      value = t('Girdileri düzeltin', 'Fix the inputs');
      valueColor = cs.onSurfaceVariant;
    } else if (!r.ok) {
      value = t('Çözüm yok', 'No solution');
      valueColor = cs.error;
    } else {
      value = GasFmt(t, data!).solved(r);
      valueColor = cs.onSurface;
    }
    final warn = r != null && r.ok && r.warnings.isNotEmpty;
    return Material(
      key: const ValueKey('gas-bottom-bar'),
      color: cs.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: cs.outlineVariant))),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Semantics(
            liveRegion: true,
            label: '${unknownName(t, doc.unknown, valve: doc.rsValve)}: $value',
            excludeSemantics: true,
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(unknownName(t, doc.unknown, valve: doc.rsValve),
                      style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: valueColor)),
                ]),
              ),
              if (warn)
                Tooltip(
                  message: t('${r.warnings.length} uyarı', '${r.warnings.length} warnings'),
                  child: Icon(Icons.warning_amber_rounded, color: warningColor(cs)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Five-way unknown selector (pressure / flow / diameter / length / valve); each with its own colour.
class _UnknownSelector extends StatelessWidget {
  const _UnknownSelector({required this.value, required this.colorOf, required this.onChanged});
  final GasUnknown value;
  final Color Function(GasUnknown) colorOf;
  final ValueChanged<GasUnknown> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final pressure = value == GasUnknown.outletPressure || value == GasUnknown.inletPressure;
    final items = <(GasUnknown, IconData, String, bool)>[
      (pressure ? value : GasUnknown.outletPressure, Icons.speed, t('Basınç', 'Pressure'), pressure),
      (GasUnknown.flow, Icons.air, t('Debi', 'Flow'), value == GasUnknown.flow),
      (GasUnknown.diameter, Icons.radio_button_unchecked, t('Çap', 'Diameter'), value == GasUnknown.diameter),
      (GasUnknown.length, Icons.straighten, t('Uzunluk', 'Length'), value == GasUnknown.length),
      (GasUnknown.restrictionSize, Icons.tune, t('Vana', 'Valve'), value == GasUnknown.restrictionSize),
    ];
    return Row(children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(
          child: () {
            final (u, icon, label, sel) = items[i];
            final c = colorOf(u);
            return Semantics(
              key: ValueKey('gas-unknown-${u == GasUnknown.inletPressure ? 'outletPressure' : u.name}'),
              button: true,
              selected: sel,
              label: t('Hesapla: $label', 'Solve for: $label'),
              excludeSemantics: true,
              child: Material(
                color: sel ? c.withValues(alpha: 0.12) : cs.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: sel ? c : cs.outlineVariant, width: sel ? 2 : 1),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onChanged(u),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 64),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(icon, color: sel ? c : cs.onSurfaceVariant),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(label,
                              maxLines: 1,
                              style: TextStyle(
                                  fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                                  color: sel ? cs.onSurface : cs.onSurfaceVariant)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          }(),
        ),
      ],
    ]);
  }
}

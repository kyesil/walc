import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../data/db/db.dart';
import '../../data/db/fitting_library.dart';
import '../../data/store.dart';
import '../../ui/common.dart';
import '../../ui/project_widgets.dart';
import '../../ui/db_pickers.dart';
import '../../ui/export.dart';
import '../../ui/image_copy.dart';
import '../../ui/module_scaffold.dart';
import '../../ui/unit_field.dart';
import 'single_core.dart';
import 'single_model.dart';
import 'single_report.dart';
import 'single_results.dart';
import 'single_widgets.dart';
import '../../ui/routes.dart';

/// Tek boru (sıvı) hesabı: dört bilinmeyen (Δp, Q, D, L), Darcy-Weisbach / Hazen-Williams.
/// Durum `p.ext['single']` içinde ([SingleState]); her değişiklikte `store.touch(p)`.
class SinglePage extends StatefulWidget {
  const SinglePage({super.key, required this.projectId});
  final String projectId;

  @override
  State<SinglePage> createState() => _SinglePageState();
}

/// Ana sayfa kartı için tek satırlık sonuç özeti ('' = özet yok); [settings] kullanıcı
/// ayarları (birimler, basınç referansı), verilmezse varsayılanlar.
String singleSummary(T t, Project p, [AppSettings? settings]) {
  final raw = p.ext['single'];
  if (raw == null) return '';
  final st = SingleState.fromJson(raw);
  final o = computeSingle(st);
  final r = o.main;
  if (!o.ok || r == null) return t('Hesap tamamlanmadı', 'Not calculated yet');
  final s = settings ?? AppSettings();
  final v = fmtSi(t, s, 'velocity', r.velocity);
  return '${modeLabel(t, st.mode)}: ${solvedText(t, s, r)} · v $v';
}

class _SinglePageState extends State<SinglePage> {
  Project? _p;
  SingleState? _s;
  bool _barOpen = false;
  final _resultsKey = GlobalKey();

  /// "Görüntü olarak kopyala / paylaş" için yakalanan sonuç alanı.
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

  /// Eski projede kopyası olmayan kullanıcı elemanları kütüphane yüklenince tanımını alır;
  /// kopya bir sonraki değişiklikte projeyle kaydedilir.
  void _dbChanged() {
    if (!mounted) return;
    setState(() => _s?.captureSnapshots());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_s == null) {
      final p = StoreScope.read(context).byId(widget.projectId);
      if (p != null) {
        _p = p;
        _s = SingleState.fromJson(p.ext['single']);
        _s!.captureSnapshots();
      }
    }
  }

  Store get _store => StoreScope.read(context);

  /// Durumu değiştir, projeye yaz, kaydet.
  void _update(void Function(SingleState s) f) {
    final p = _p, s = _s;
    if (p == null || s == null) return;
    setState(() => f(s));
    p.ext['single'] = s.toJson();
    _store.touch(p);
  }

  // ------------------------------------------------------------------ seçiciler

  Future<void> _pickFluid() async {
    final rec = await showFluidPicker(context, currentId: _s?.fluidId);
    if (rec == null || !mounted) return;
    _update((s) {
      s.fluidId = rec.id;
      s.fluidTr = rec.tr;
      s.fluidEn = rec.en;
      s.tempC = rec.tempC;
      s.rho = rec.rho;
      s.mu = rec.mu;
      s.fluidOverride = false;
    });
  }

  void _restoreFluid() => _update((s) {
        s.fluidOverride = false;
        final rec = s.fluidId == null ? null : Db.fluidById(s.fluidId!)?.at(s.tempC);
        if (rec == null) return;
        s.rho = rec.rho;
        s.mu = rec.mu;
      });

  Future<void> _pickPipe() async {
    final s = _s!;
    final res = await showPipePicker(context, materialId: s.materialId, nominal: s.nominal);
    if (res == null || !mounted) return;
    _update((s) {
      s.materialId = res.material.id;
      s.materialTr = res.material.tr;
      s.materialEn = res.material.en;
      s.pipeGroup = res.material.group;
      s.nominal = res.size.nominal;
      s.d = res.size.idMm / 1000;
      s.e = res.material.roughMm / 1000;
      s.wall = res.size.wallMm == null ? null : res.size.wallMm! / 1000;
    });
  }

  Future<void> _editFittings() async {
    final s = _s!;
    final current = [
      for (final f in s.fittings)
        if (f.id != null) (id: f.id!, qty: f.qty)
    ];
    final res = await showFittingListEditor(context,
        current: current,
        dMm: s.d == null ? null : s.d! * 1000,
        snaps: {for (final f in s.fittings) if (f.snap != null) f.id!: f.snap!});
    if (res == null || !mounted) return;
    _update((s) {
      final custom = [for (final f in s.fittings) if (f.id == null) f];
      final old = {for (final f in s.fittings) if (f.id != null) f.id: f};
      s.fittings = [
        for (final r in res)
          _entryOf(r.fitting, r.qty, old[r.fitting.id]?.outlet ?? false, s.d),
        ...custom,
      ];
    });
  }

  /// Listeden seçilen eleman; kullanıcı elemanının tanımı projeye kopyalanır.
  static FitEntry _entryOf(FittingRec f, int qty, bool outlet, double? dM) {
    final e = FitEntry(id: f.id, name: f.en, k: f.k, qty: qty, outlet: outlet);
    final snap = snapshotOf(f);
    if (snap != null) e.setSnapshot(snap, dM: dM);
    return e;
  }

  Future<void> _editCustom([int? index]) async {
    final t = T.of(context);
    final s = _s!;
    final cur = index == null ? null : s.fittings[index];
    final res = await showDialog<FitEntry>(
      context: context,
      builder: (_) => _CustomKDialog(t: t, initial: cur),
    );
    if (res == null || !mounted) return;
    _update((s) {
      if (index == null) {
        s.fittings.add(res);
      } else {
        s.fittings[index] = res;
      }
    });
  }

  void _duplicate() {
    final t = T.of(context);
    final p = _p!;
    final c = _store.duplicate(p, t('(kopya)', '(copy)'));
    replacePage(context, projectRoute('single', c.id));
  }

  void _showAllResults() {
    final ctx = _resultsKey.currentContext;
    if (ctx == null) return;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Scrollable.ensureVisible(ctx,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
  }

  // ------------------------------------------------------------------ yapı

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final p = _p, s = _s;
    if (p == null || s == null) {
      return Scaffold(
        appBar: AppBar(title: Text(t('Tek boru', 'Single pipe'))),
        body: Center(child: Text(t('Hesap bulunamadı.', 'Calculation not found.'))),
      );
    }
    final set = store.settings;
    final o = computeSingle(s, vMin: set.vMin, vMax: set.vMax);
    final r = o.main;
    if (o.ok && r != null) s.last[modeIds[s.mode]!] = solvedValue(r);
    final cs = Theme.of(context).colorScheme;
    final accent = modeColor(s.mode, cs);
    final editable = store.canEdit(p);

    return LayoutBuilder(builder: (context, c) {
      final sc = sizeClassOf(c.maxWidth);
      final inputs = _inputs(t, s, o, set, editable, sc);
      final results = SingleResults(
        key: _resultsKey,
        state: s,
        outcome: o,
        settings: set,
        onUnit: (k, u) => _update((s) => s.units[k] = u),
        showVisuals: sc != SizeClass.wide,
      );
      // Görüntü olarak kopyalanan alan: proje adı + mod başlığı + sonuçlar (arka planı kopyalama dolduruyor).
      final shot = RepaintBoundary(
        key: _shotKey,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(p.name,
                key: const ValueKey('single.shotTitle'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            Text(modeLabel(t, s.mode), style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            results,
          ]),
        ),
      );
      // Tüm çocuklar hemen kurulur (tembel ListView değil): sonuç alanı ekran dışında olsa da
      // "Tüm sonuçlar" kaydırması ve görüntü yakalama çalışır.
      Widget col(List<Widget> children, {double bottom = 32}) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottom),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          );
      final Widget body = switch (sc) {
        SizeClass.phone => col([...inputs, const SizedBox(height: 16), shot], bottom: 24),
        SizeClass.tablet => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 5, child: col(inputs)),
            VerticalDivider(width: 1, color: cs.outlineVariant),
            Expanded(flex: 6, child: col([shot])),
          ]),
        SizeClass.wide => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 5, child: col(inputs)),
            VerticalDivider(width: 1, color: cs.outlineVariant),
            Expanded(flex: 5, child: col([shot])),
            VerticalDivider(width: 1, color: cs.outlineVariant),
            Expanded(flex: 4, child: col([SingleVisuals(state: s, outcome: o, settings: set)])),
          ]),
      };
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: ProjectTitle(p, fallback: t('Tek boru', 'Single pipe')),
          actions: [
            ProjectNoteButton(p),
            IconButton(
              tooltip: t('Sonuçları kopyala', 'Copy results'),
              icon: const Icon(Icons.content_copy_outlined),
              onPressed: () => copyText(context, plainSummary(t, set, p, s, o)),
            ),
            IconButton(
              tooltip: t('PDF raporu', 'PDF report'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => exportPdf(context, p, s, o),
            ),
            PopupMenuButton<String>(
              tooltip: t('Diğer', 'More'),
              onSelected: (v) {
                if (v == 'csv') exportCsv(context, p, s, o);
                if (v == 'xlsx') exportXlsx(context, p, s, o);
                if (v == 'img') copyWidgetImage(context, _shotKey, fileName: safeFileName(p.name));
                if (v == 'dup') _duplicate();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'csv',
                  height: 52,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.table_chart_outlined),
                    title: Text(t('CSV olarak indir', 'Download as CSV')),
                  ),
                ),
                PopupMenuItem(
                  value: 'xlsx',
                  height: 52,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.grid_on_outlined),
                    title: Text(t('Excel (xlsx) olarak indir', 'Download as Excel (xlsx)')),
                  ),
                ),
                copyImageMenuItem<String>(context, 'img'),
                if (store.canCreate)
                  PopupMenuItem(
                    value: 'dup',
                    height: 52,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.control_point_duplicate_outlined),
                      title: Text(t('Yeni hesap olarak çoğalt', 'Duplicate as new calculation')),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: Container(height: 3, color: accent),
          ),
        ),
        bottomNavigationBar: sc == SizeClass.phone
            ? ResultBar(
                state: s,
                outcome: o,
                settings: set,
                open: _barOpen,
                onToggle: () => setState(() => _barOpen = !_barOpen),
                onShowAll: _showAllResults,
              )
            : null,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1600), child: body),
          ),
        ),
      );
    });
  }

  // ------------------------------------------------------------------ girdiler

  Widget _field(
    SingleState s,
    String key,
    String quantity,
    double? si,
    void Function(SingleState s, double? v) on,
    String label, {
    String? helper,
    double? min,
    double? max,
    bool minExclusive = false,
    bool enabled = true,
    TextInputAction? action,
    bool pressureRef = false,
  }) =>
      UnitField(
        key: ValueKey('single.$key'),
        quantity: quantity,
        si: si,
        label: label,
        helper: helper,
        unit: s.units[key],
        onUnitChanged: (u) => _update((s) => s.units[key] = u),
        onChanged: (v) => _update((s) => on(s, v)),
        min: min,
        max: max,
        minExclusive: minExclusive,
        enabled: enabled,
        textInputAction: action,
        pressureRef: pressureRef,
      );

  /// Çözülen büyüklüğün girdi yerindeki gösterimi.
  Widget _solvedSlot(T t, SingleState s, SingleOutcome o, AppSettings set, String label) {
    final r = o.main;
    final txt = o.ok && r != null ? solvedText(t, set, r, unit: s.units['res.${modeIds[s.mode]}']) : '–';
    return SolvedSlot(label: label, value: txt, color: modeColor(s.mode, Theme.of(context).colorScheme));
  }

  List<Widget> _inputs(T t, SingleState s, SingleOutcome o, AppSettings set, bool editable, SizeClass sc) {
    final cs = Theme.of(context).colorScheme;
    final m = s.mode;
    final atm = set.atmPa;
    // Çekirdek ve saklanan değer MUTLAK Pa; gösterge/mutlak çevrimini UnitField (pressureRef) yapar.
    final pTag = pressureRefWord(set, isTr: t.isTr);
    final area = s.d == null || s.d! <= 0 ? null : pipeArea(s.d!);
    final dbFluid = s.fluidId == null ? null : Db.fluidById(s.fluidId!);
    final hasSeries = dbFluid?.hasSeries ?? false;
    final fluidSub = [
      fmtQ(context, 'temperature', celsiusToK(s.tempC)),
      if (s.rho != null) 'ρ ${fmtQ(context, 'density', s.rho!)}',
      if (s.mu != null) 'μ ${fmtQ(context, 'dynvisc', s.mu!)}',
      if (s.fluidOverride) t('elle girildi', 'manual'),
    ].join(' · ');
    final pipeTitle = s.materialId == null ? t('Özel boru', 'Custom pipe') : s.materialName(t.isTr);
    final pipeSub = [
      s.nominal ?? t('özel iç çap', 'custom bore'),
      if (s.d != null && m != SingleUnknown.diameter) '${t('iç çap', 'bore')} ${fmtQ(context, 'diameter', s.d!)}',
      if (s.e != null) 'ε ${fmtQ(context, 'roughness', s.e!)}',
    ].join(' · ');
    final sumK = o.pipe?.sumK ??
        (s.fittings.fold<double>(0, (a, f) => a + f.k * f.qty) + s.kEntrance + (s.exitLoss ? exitK : 0));
    final nFit = s.fittings.fold<int>(0, (a, f) => a + f.qty);

    final list = <Widget>[
      ModeSelector(value: m, onChanged: (v) => _update((s) => s.switchMode(v)), enabled: editable),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(modeVerb(t, m),
            style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant), textAlign: TextAlign.center),
      ),
      if (!editable)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            Icon(Icons.lock_outline, size: 18, color: cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
                child: Text(t('Bu hesap salt okunur.', 'This calculation is read-only.'),
                    style: TextStyle(color: cs.onSurfaceVariant))),
          ]),
        ),

      // ---- akışkan
      SectionTitle(t('Akışkan', 'Fluid')),
      PickTile(
        key: const ValueKey('single.fluid'),
        icon: Icons.water_drop_outlined,
        title: s.fluidName(t.isTr),
        subtitle: fluidSub,
        onTap: editable ? _pickFluid : null,
        semantics: t('Akışkan seç', 'Choose fluid'),
      ),
      const SizedBox(height: 12),
      // Yükte °C saklanır; UnitField SI (K) ister → kenarda dönüştür.
      _field(s, 'tempC', 'temperature', celsiusToK(s.tempC), (s, v) {
        if (v == null) return;
        final tc = kToCelsius(v);
        s.tempC = tc;
        if (s.fluidOverride || s.fluidId == null) return;
        final rec = Db.fluidById(s.fluidId!)?.at(tc);
        if (rec == null) return;
        s.rho = rec.rho;
        s.mu = rec.mu;
      }, t('Sıcaklık', 'Temperature'),
          helper: hasSeries && !s.fluidOverride
              ? t('Veri aralığı ${fmtQ(context, 'temperature', celsiusToK(dbFluid!.tMinC), digits: 0)} – ${fmtQ(context, 'temperature', celsiusToK(dbFluid.tMaxC), digits: 0)}',
                  'Data range ${fmtQ(context, 'temperature', celsiusToK(dbFluid.tMinC), digits: 0)} – ${fmtQ(context, 'temperature', celsiusToK(dbFluid.tMaxC), digits: 0)}')
              : null,
          min: 0,
          minExclusive: true),
      const SizedBox(height: 12),
      FieldPair(
        a: _field(s, 'rho', 'density', s.rho, (s, v) {
          s.rho = v;
          s.fluidOverride = true;
        }, t('Yoğunluk', 'Density'), min: 0, minExclusive: true),
        b: _field(s, 'mu', 'dynvisc', s.mu, (s, v) {
          s.mu = v;
          s.fluidOverride = true;
        }, t('Dinamik viskozite', 'Dynamic viscosity'), min: 0, minExclusive: true),
      ),
      ViscosityNote(state: s, settings: set),
      if (s.fluidOverride && s.fluidId != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: editable ? _restoreFluid : null,
            icon: const Icon(Icons.restore),
            label: Text(t('Veritabanı değerlerine dön', 'Restore database values')),
          ),
        ),

      // ---- boru
      SectionTitle(t('Boru', 'Pipe')),
      PickTile(
        key: const ValueKey('single.pipe'),
        icon: Icons.circle_outlined,
        title: pipeTitle,
        subtitle: pipeSub,
        onTap: editable ? _pickPipe : null,
        semantics: t('Boru malzemesi ve ölçüsü seç', 'Choose pipe material and size'),
      ),
      const SizedBox(height: 12),
      SegmentedButton<FrictionMethod>(
        key: const ValueKey('single.method'),
        showSelectedIcon: false,
        style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(64, 48))),
        segments: const [
          ButtonSegment(value: FrictionMethod.darcyWeisbach, label: Text('Darcy-Weisbach')),
          ButtonSegment(value: FrictionMethod.hazenWilliams, label: Text('Hazen-Williams')),
        ],
        selected: {s.method},
        onSelectionChanged: editable ? (v) => _update((s) => s.method = v.first) : null,
      ),
      const SizedBox(height: 12),
      FieldPair(
        a: m == SingleUnknown.diameter
            ? _solvedSlot(t, s, o, set, t('İç çap (aranan)', 'Inner diameter (solved)'))
            : _field(s, 'd', 'diameter', s.d, (s, v) {
                s.d = v;
                s.nominal = null;
              }, t('İç çap', 'Inner diameter'), min: 0, minExclusive: true),
        b: s.method == FrictionMethod.hazenWilliams
            ? HwCField(
                key: const ValueKey('single.hwC'),
                value: s.hwC,
                enabled: editable,
                onChanged: (v) => _update((s) => s.hwC = v),
              )
            : _field(s, 'e', 'roughness', s.e, (s, v) => s.e = v, t('Mutlak pürüzlülük', 'Absolute roughness'), min: 0),
      ),

      // ---- güzergâh
      SectionTitle(t('Güzergâh', 'Route')),
      FieldPair(
        a: m == SingleUnknown.length
            ? _solvedSlot(t, s, o, set, t('Uzunluk (aranan)', 'Length (solved)'))
            : _field(s, 'L', 'length', s.length, (s, v) => s.length = v, t('Boru uzunluğu', 'Pipe length'),
                min: 0, minExclusive: true),
        b: _field(s, 'dz', 'elevation', s.dz, (s, v) => s.dz = v, t('Kot farkı', 'Elevation change'),
            helper: t('Çıkış kotu − giriş kotu (yukarı +)', 'Outlet minus inlet level (uphill +)')),
      ),

      // ---- bağlantı elemanları
      SectionTitle(t('Bağlantı elemanları', 'Fittings')),
      Text(
        t('$nFit adet · ΣK = ${t.n(sumK, 2)}', '$nFit item${nFit == 1 ? '' : 's'} · ΣK = ${t.n(sumK, 2)}'),
        key: const ValueKey('single.fitSummary'),
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: cs.onSurface),
      ),
      const SizedBox(height: 4),
      for (var i = 0; i < s.fittings.length; i++) ...[
        FittingRow(
          name: s.fittings[i].id == null
              ? (s.fittings[i].name.isEmpty ? t('Özel K', 'Custom K') : s.fittings[i].name)
              : s.fittings[i].label(t.isTr),
          qty: s.fittings[i].qty,
          k: i < o.fittingK.length ? o.fittingK[i] : s.fittings[i].k,
          custom: s.fittings[i].id == null,
          enabled: editable,
          onEdit: s.fittings[i].id == null ? () => _editCustom(i) : _editFittings,
          onRemove: () => _update((s) => s.fittings.removeAt(i)),
        ),
        if (s.fittings[i].snap != null)
          SnapshotHint(
            snap: s.fittings[i].snap!,
            onUpdate: editable
                ? (snap) => _update((s) => s.fittings[i].setSnapshot(snap, dM: s.d))
                : null,
          ),
      ],
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          key: const ValueKey('single.editFittings'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: editable ? _editFittings : null,
          icon: const Icon(Icons.playlist_add),
          label: Text(t('Listeden ekle / düzenle', 'Add / edit from list')),
        ),
        OutlinedButton.icon(
          key: const ValueKey('single.addCustomK'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: editable ? () => _editCustom() : null,
          icon: const Icon(Icons.add),
          label: Text(t('Özel K ekle', 'Add custom K')),
        ),
      ]),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: const ValueKey('single.entrance'),
        initialValue: s.entrance,
        isExpanded: true,
        decoration: InputDecoration(labelText: t('Boru girişi', 'Pipe entrance')),
        items: [
          for (final id in const ['none', 'sharp', 'projecting', 'rounded'])
            DropdownMenuItem(
              value: id,
              child: Text(
                id == 'none' ? entranceName(t, id) : '${entranceName(t, id)} · K ${t.n(_entK(id, s.roundRd), 2)}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: editable ? (v) => _update((s) => s.entrance = v ?? 'none') : null,
      ),
      if (s.entrance == 'rounded') ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<double>(
          key: const ValueKey('single.roundRd'),
          initialValue: _rdOptions.contains(s.roundRd) ? s.roundRd : 0.1,
          decoration: InputDecoration(labelText: t('Yuvarlatma oranı r/D', 'Rounding ratio r/D')),
          items: [
            for (final v in _rdOptions)
              DropdownMenuItem(value: v, child: Text('${t.trim(v, 2)} · K ${t.n(entranceK(rOverD: v), 2)}')),
          ],
          onChanged: editable ? (v) => _update((s) => s.roundRd = v ?? 0.1) : null,
        ),
      ],
      SwitchListTile(
        key: const ValueKey('single.exit'),
        contentPadding: EdgeInsets.zero,
        value: s.exitLoss,
        onChanged: editable ? (v) => _update((s) => s.exitLoss = v) : null,
        title: Text(t('Çıkışta hız yükü kaybı (K = 1)', 'Exit velocity-head loss (K = 1)')),
        subtitle: Text(t('Depoya veya atmosfere boşaltımda açın', 'Turn on when discharging into a tank or to atmosphere')),
      ),

      // ---- debi
      SectionTitle(t('Debi', 'Flow')),
      if (m == SingleUnknown.flow)
        _solvedSlot(t, s, o, set, t('Debi (aranan)', 'Flow rate (solved)'))
      else ...[
        SegmentedButton<String>(
          key: const ValueKey('single.flowKind'),
          showSelectedIcon: false,
          style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48))),
          segments: [
            ButtonSegment(value: 'vol', label: Text(t('Hacimsel', 'Volume'))),
            ButtonSegment(value: 'mass', label: Text(t('Kütlesel', 'Mass'))),
            ButtonSegment(value: 'vel', label: Text(t('Hız', 'Velocity')), enabled: m != SingleUnknown.diameter),
          ],
          selected: {m == SingleUnknown.diameter && s.flowKind == 'vel' ? 'vol' : s.flowKind},
          onSelectionChanged: editable ? (v) => _update((s) => s.flowKind = v.first) : null,
        ),
        const SizedBox(height: 12),
        switch (m == SingleUnknown.diameter && s.flowKind == 'vel' ? 'vol' : s.flowKind) {
          'mass' => _field(s, 'qm', 'massflow', s.q == null || s.rho == null ? null : s.q! * s.rho!, (s, v) {
              s.q = v == null || s.rho == null ? null : v / s.rho!;
            }, t('Kütlesel debi', 'Mass flow rate'), min: 0, minExclusive: true, enabled: s.rho != null),
          'vel' => _field(s, 'qv', 'velocity', s.q == null || area == null ? null : s.q! / area, (s, v) {
              final a = s.d == null || s.d! <= 0 ? null : pipeArea(s.d!);
              s.q = v == null || a == null ? null : v * a;
            }, t('Ortalama hız', 'Mean velocity'),
              min: 0,
              minExclusive: true,
              enabled: area != null,
              helper: t('Debi = hız × boru kesit alanı', 'Flow = velocity × bore area')),
          _ => _field(s, 'q', 'flow', s.q, (s, v) => s.q = v, t('Hacimsel debi', 'Volume flow rate'),
              min: 0, minExclusive: true),
        },
      ],

      // ---- basınç
      SectionTitle(t('Basınç', 'Pressure')),
      if (m == SingleUnknown.pressureDrop) ...[
        _solvedSlot(t, s, o, set, t('Basınç kaybı (aranan)', 'Pressure drop (solved)')),
        const SizedBox(height: 12),
        _field(s, 'p1', 'pressure', s.p1Abs, (s, v) => s.p1Abs = v,
            t('Giriş basıncı ($pTag, isteğe bağlı)', 'Inlet pressure ($pTag, optional)'),
            helper: t('Girilirse çıkış basıncı hesaplanır', 'If given, the outlet pressure is calculated'),
            min: 0,
            pressureRef: true,
            action: TextInputAction.done),
      ] else ...[
        SegmentedButton<String>(
          key: const ValueKey('single.pMode'),
          showSelectedIcon: false,
          style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48))),
          segments: [
            ButtonSegment(value: 'dp', label: Text(t('Basınç farkı', 'Difference'))),
            ButtonSegment(value: 'p12', label: Text(t('Giriş ve çıkış', 'Inlet and outlet'))),
          ],
          selected: {s.pMode},
          onSelectionChanged: editable
              ? (v) => _update((s) {
                    s.pMode = v.first;
                    // geçişte mevcut farkı koru
                    if (s.pMode == 'p12' && s.dp != null) {
                      s.p1Abs ??= atm + s.dp!;
                      s.p2Abs = s.p1Abs! - s.dp!;
                    } else if (s.pMode == 'dp' && s.p1Abs != null && s.p2Abs != null) {
                      s.dp = s.p1Abs! - s.p2Abs!;
                    }
                  })
              : null,
        ),
        const SizedBox(height: 12),
        if (s.pMode == 'p12')
          FieldPair(
            a: _field(s, 'p1', 'pressure', s.p1Abs, (s, v) => s.p1Abs = v,
                t('Giriş basıncı ($pTag)', 'Inlet pressure ($pTag)'), min: 0, pressureRef: true),
            b: _field(s, 'p2', 'pressure', s.p2Abs, (s, v) => s.p2Abs = v,
                t('Çıkış basıncı ($pTag)', 'Outlet pressure ($pTag)'),
                min: 0, pressureRef: true, action: TextInputAction.done),
          )
        else
          _field(s, 'dp', 'dp', s.dp, (s, v) => s.dp = v, t('İzin verilen basınç farkı p1 − p2', 'Available pressure difference p1 − p2'),
              helper: t('Kot farkı dahil toplam fark', 'Total difference, elevation included'),
              action: TextInputAction.done),
      ],
      const SizedBox(height: 8),
    ];
    return list;
  }

  static const _rdOptions = [0.02, 0.04, 0.06, 0.1, 0.15];

  double _entK(String id, double rd) => switch (id) {
        'sharp' => entranceK(),
        'projecting' => entranceK(projecting: true),
        'rounded' => entranceK(rOverD: rd),
        _ => 0,
      };
}

/// Özel K satırı ekleme / düzenleme.
class _CustomKDialog extends StatefulWidget {
  const _CustomKDialog({required this.t, this.initial});
  final T t;
  final FitEntry? initial;

  @override
  State<_CustomKDialog> createState() => _CustomKDialogState();
}

class _CustomKDialogState extends State<_CustomKDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _k = TextEditingController(
      text: widget.initial == null ? '' : widget.t.trim(widget.initial!.k, 4));
  late int _qty = widget.initial?.qty ?? 1;
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    _k.dispose();
    super.dispose();
  }

  void _ok() {
    final t = widget.t;
    final k = parseNum(_k.text);
    if (k == null || !k.isFinite || k < 0) {
      setState(() => _err = t('K sıfır veya pozitif bir sayı olmalı', 'K must be zero or a positive number'));
      return;
    }
    Navigator.pop(
      context,
      FitEntry(name: _name.text.trim(), k: k, qty: _qty, outlet: widget.initial?.outlet ?? false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return AlertDialog(
      title: Text(widget.initial == null ? t('Özel K ekle', 'Add custom K') : t('Özel K', 'Custom K')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          key: const ValueKey('single.customName'),
          controller: _name,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: t('Ad (ör. süzgeç)', 'Name (e.g. strainer)')),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('single.customK'),
          controller: _k,
          autofocus: widget.initial == null,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _ok(),
          decoration: InputDecoration(labelText: t('Kayıp katsayısı K', 'Loss coefficient K'), errorText: _err),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text(t('Adet', 'Quantity'))),
          IconButton(
            tooltip: t('Azalt', 'Decrease'),
            onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
            icon: const Icon(Icons.remove),
          ),
          Text('$_qty', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          IconButton(
            tooltip: t('Artır', 'Increase'),
            onPressed: () => setState(() => _qty++),
            icon: const Icon(Icons.add),
          ),
        ]),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Vazgeç', 'Cancel'))),
        FilledButton(key: const ValueKey('single.customOk'), onPressed: _ok, child: Text(t('Tamam', 'OK'))),
      ],
    );
  }
}

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/advisor.dart';
import '../core/catalog.dart';
import '../core/friction_limits.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import '../core/profile.dart';
import '../data/db/fitting_library.dart';
import '../data/db/user_db.dart';
import 'common.dart';
import 'friction_units.dart';
import 'friction_widgets.dart';
import 'iso_shapes.dart';
import 'iso_view.dart';
import 'report_page.dart';
import 'sheets.dart';
import 'unit_field.dart' show settingsOf;

class EditorPage extends StatefulWidget {
  final String projectId;
  const EditorPage(this.projectId, {super.key});
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  String? _sel; // seçili eleman = ekleme imleci
  final _undo = <String>[];
  final _advice = AdviceCache();
  String? _focus; // vurgulanan öneri
  Set<String> _hl = const {};
  FrictionView? _localView; // salt okunur kullanıcı için (kaydedilmez)
  final _isoKey = GlobalKey(); // "görüntü olarak kopyala" için çizim sınırı

  @override
  void initState() {
    super.initState();
    // kullanıcı elemanlarının kütüphane durumu (fark ipucu) için
    UserDb.instance.addListener(_dbChanged);
    UserDb.instance.load();
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_dbChanged);
    super.dispose();
  }

  void _dbChanged() {
    if (mounted) setState(() {});
  }

  Project? get _p => StoreScope.read(context).byId(widget.projectId);

  void _snapshot(Project p) {
    _undo.add(jsonEncode(p.dataJson()));
    if (_undo.length > 40) _undo.removeAt(0);
  }

  void _changed(Project p) {
    StoreScope.read(context).touch(p);
    setState(() {});
  }

  void _undoLast(Project p) {
    if (_undo.isEmpty) return;
    p.applyData(Map<String, dynamic>.from(jsonDecode(_undo.removeLast()) as Map));
    if (!p.els.any((e) => e.id == _sel)) _sel = null;
    _changed(p);
  }

  int _insertIndex(Project p) {
    final i = p.els.indexWhere((e) => e.id == _sel);
    return i < 0 ? p.els.length : i + 1;
  }

  Future<void> _add(Project p, String type) async {
    final store = StoreScope.read(context);
    final t = T.of(context);
    final idx = _insertIndex(p);
    final rows = calculate(p).rows;
    final spec = idx == 0 ? p.startSpec : rows[idx - 1].specOut;
    final dir = idx == 0 ? dirVec(p.startDir) : rows[idx - 1].dirOut;

    El? el;
    var quick = false;
    switch (type) {
      case 'pipe':
        el = El('pipe');
      case 'elbow':
        el = El('elbow', kind: defaultElbowKind(spec.series));
      case 'tee':
        el = El('tee', kind: 'branch');
      case 'reducer':
        el = El('reducer', spec: spec.copy());
      default:
        final pick = await showFitPicker(context, type, store.recentFits,
            series: spec.series, dMm: spec.idMm);
        if (pick == null || !mounted) return;
        final snap = pick.user == null ? null : snapshotOf(pick.user!);
        if (snap != null) {
          el = El('custom');
          setElFitting(el, snap, spec.idMm);
          quick = true;
        } else if (pick.id == 'custom') {
          el = El('custom');
        } else {
          el = El('fit', fit: pick.id);
          store.rememberFit(pick.id);
          quick = true;
        }
    }
    if (!quick) {
      if (!mounted) return;
      final res =
          await showElementSheet(context, el: el, isNew: true, spec: spec, dir: dir);
      if (res == null) return;
      el = res.el;
    }
    _snapshot(p);
    p.els.insert(idx, el);
    _sel = el.id;
    if (el.type == 'reducer' && el.spec != null) store.rememberSpec(el.spec!);
    _changed(p);
    if (quick && mounted) {
      final added = el;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 3),
          persist: false,
          // ekleme çubuğunu kapatmasın
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 100),
          content: Text('${elTitle(t, added, FrictionUnits(settingsOf(context)))} ${t('eklendi', 'added')}'),
          action: SnackBarAction(
              label: t('Özellikler', 'Properties'), onPressed: () => _edit(p, added)),
        ));
    }
  }

  Future<void> _edit(Project p, El el) async {
    final idx = p.els.indexOf(el);
    if (idx < 0) return;
    setState(() => _sel = el.id);
    if (!StoreScope.read(context).canEdit(p)) return;
    final row = calculate(p).rows[idx];
    final draft = El.fromJson(el.toJson());
    final res = await showElementSheet(context,
        el: draft, isNew: false, spec: row.spec, dir: row.dirIn);
    if (res == null) return;
    _snapshot(p);
    switch (res.action) {
      case 'delete':
        p.els.removeAt(idx);
        _sel = idx > 0 ? p.els[idx - 1].id : null;
      case 'duplicate':
        final c = res.el.copy();
        p.els[idx] = res.el;
        p.els.insert(idx + 1, c);
        _sel = c.id;
      default:
        p.els[idx] = res.el;
    }
    _changed(p);
  }

  void _setView(Project p, FrictionView v, bool canEdit) {
    if (!canEdit) {
      setState(() => _localView = v);
      return;
    }
    // görünüm tercihi: geri alma geçmişine girmez
    v.store(p);
    _changed(p);
  }

  void _apply(Project p, Advice a) {
    final t = T.of(context);
    final u = FrictionUnits(settingsOf(context));
    _snapshot(p);
    a.apply(p);
    _focus = null;
    _hl = const {};
    _changed(p);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 5),
        persist: false,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 100),
        content: Text('${adviceTitle(t, a)} · Hm ${u.n(t, 'head', a.hmBefore)} → ${u.nu(t, 'head', a.hmAfter)}'),
        action: SnackBarAction(label: t('Geri al', 'Undo'), onPressed: () => _undoLast(p)),
      ));
  }

  void _focusAdvice(Advice a) => setState(() {
        if (_focus == a.key) {
          _focus = null;
          _hl = const {};
        } else {
          _focus = a.key;
          _hl = a.elIds.toSet();
        }
      });

  Future<void> _rename(Project p) async {
    final t = T.of(context);
    final name = await promptText(context,
        title: t('Hat adı', 'Line name'), initial: p.name, label: t('Ad', 'Name'));
    if (name == null || name.isEmpty) return;
    p.name = name;
    _changed(p);
  }

  void _openReport(Project p) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => ReportPage(p.id)));

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final p = _p;
    if (p == null || p.deleted) {
      return Scaffold(
          appBar: AppBar(),
          body: Center(child: Text(t('Hesap bulunamadı', 'Calculation not found'))));
    }
    final canEdit = store.canEdit(p);
    final r = calculate(p);
    final cs = Theme.of(context).colorScheme;
    final view = canEdit ? FrictionView.of(p) : (_localView ?? FrictionView.of(p));
    final settings = settingsOf(context);
    final overlay = buildIsoOverlay(t, p, r, view, settings: settings);
    final (advice, triggers) =
        _advice.of(p, r, jsonEncode(p.dataJson()), settings: settings);
    final strong = triggers.any((g) => g.strong);
    final band = projectBand(p, settings);
    void openAdvice() => showAdviceSheet(context,
        p: p,
        list: advice,
        triggers: triggers,
        onApply: canEdit ? (a) => _apply(p, a) : null);

    final iso = p.els.isEmpty
        ? _Empty(canEdit: canEdit)
        : Stack(children: [
            Positioned.fill(
              child: RepaintBoundary(
                key: _isoKey,
                child: IsoView(
                  result: r,
                  selectedId: _sel,
                  view: view,
                  overlay: overlay,
                  highlight: _hl,
                  onSelect: (id) => setState(() => _sel = id == _sel ? null : id),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: IsoCopyButton(
                  boundaryKey: _isoKey,
                  fileName: '${p.name}_${t('izometri', 'isometric')}',
                  background: cs.surfaceContainerLowest),
            ),
            Positioned(
              left: 8,
              top: 8,
              child: IsoViewButton(
                view: view,
                onTap: () => showIsoViewSheet(context, view, (v) => _setView(p, v, canEdit)),
              ),
            ),
          ]);
    Widget resultBar({bool adviceButton = true}) => _ResultBar(
          p: p,
          r: r,
          onFlow: canEdit ? () => showFlowSheet(context, p, () => _changed(p)) : null,
          onReport: () => _openReport(p),
          trailing: adviceButton && p.els.isNotEmpty
              ? AdviceButton(count: advice.length, strong: strong, onTap: openAdvice)
              : null,
        );
    final list = _ElList(
      rows: r.rows,
      selected: _sel,
      band: band,
      canEdit: canEdit,
      onTap: (e) => _edit(p, e),
      onReorder: (a, b) {
        _snapshot(p);
        final e = p.els.removeAt(a);
        p.els.insert(b, e);
        _changed(p);
      },
    );
    final addBar = canEdit
        ? _AddBar(
            series: p.startSpec.series,
            onAdd: (type) => _add(p, type),
            hint: _sel == null
                ? null
                : t('Seçili elemandan sonra eklenir', 'Inserts after selected element'),
          )
        : Container(
            padding: const EdgeInsets.all(12),
            color: cs.surfaceContainer,
            child: Row(children: [
              const Icon(Icons.lock_outline, size: 20),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(t('Salt okunur: bu çalışma alanında düzenleme yetkiniz yok.',
                      'Read only: you cannot edit in this workspace.'))),
            ]),
          );
    Widget isoBox = DecoratedBox(
      decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          border: Border.symmetric(horizontal: BorderSide(color: cs.outlineVariant))),
      child: iso,
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: canEdit ? () => _rename(p) : null,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Text(p.name, overflow: TextOverflow.ellipsis),
          ),
        ),
        actions: [
          if (canEdit)
            IconButton(
                tooltip: t('Geri al', 'Undo'),
                onPressed: _undo.isEmpty ? null : () => _undoLast(p),
                icon: const Icon(Icons.undo)),
          if (canEdit)
            IconButton(
                tooltip: t('Hat ayarları', 'Line settings'),
                onPressed: () {
                  _snapshot(p);
                  showLineSettings(context, p, () {
                    store.rememberSpec(p.startSpec);
                    _changed(p);
                  });
                },
                icon: const Icon(Icons.tune)),
          IconButton(
              tooltip: t('Rapor', 'Report'),
              onPressed: () => _openReport(p),
              icon: const Icon(Icons.assessment_outlined)),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          if (c.maxWidth >= 1100) {
            // Geniş tablet / masaüstü: liste | çizim | canlı sonuç
            return Row(children: [
              SizedBox(
                  width: 340,
                  child: Column(
                      children: [resultBar(adviceButton: false), Expanded(child: list)])),
              VerticalDivider(width: 1, color: cs.outlineVariant),
              Expanded(child: Column(children: [Expanded(child: isoBox), addBar])),
              VerticalDivider(width: 1, color: cs.outlineVariant),
              SizedBox(
                  width: 360,
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        ReportSummary(p: p, r: r),
                        if (p.els.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          AdvicePanel(
                            p: p,
                            list: advice,
                            triggers: triggers,
                            focusedKey: _focus,
                            onFocus: _focusAdvice,
                            onApply: canEdit ? (a) => _apply(p, a) : null,
                          ),
                        ],
                      ]))),
            ]);
          }
          if (c.maxWidth >= 700) {
            // Tablet: çizim + ekleme | sonuç + liste
            return Row(children: [
              Expanded(child: Column(children: [Expanded(child: isoBox), addBar])),
              VerticalDivider(width: 1, color: cs.outlineVariant),
              SizedBox(width: 340, child: Column(children: [resultBar(), Expanded(child: list)])),
            ]);
          }
          return Column(children: [
            resultBar(),
            Expanded(flex: 5, child: isoBox),
            Expanded(flex: 4, child: list),
            addBar,
          ]);
        }),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final bool canEdit;
  const _Empty({required this.canEdit});
  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.timeline, size: 48, color: cs.outline),
          const SizedBox(height: 12),
          Text(t('Hat boş', 'Line is empty'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          if (canEdit)
            Text(
                t('Aşağıdan “Boru” ile başlayın; dirsek, vana ve diğerlerini sırayla ekleyin.',
                    'Start with “Pipe” below, then add elbows, valves and the rest in order.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _ResultBar extends StatelessWidget {
  final Project p;
  final CalcResult r;
  final VoidCallback? onFlow;
  final VoidCallback onReport;
  final Widget? trailing;
  const _ResultBar(
      {required this.p,
      required this.r,
      required this.onFlow,
      required this.onReport,
      this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final u = FrictionUnits.of(settingsOf(context), p);
    Widget cell(String label, String value, String unit, {bool strong = false}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            Text.rich(
              TextSpan(children: [
                TextSpan(
                    text: value,
                    style: TextStyle(
                        fontSize: strong ? 24 : 18,
                        fontWeight: FontWeight.w700,
                        color: strong ? cs.tertiary : cs.onSurface)),
                TextSpan(
                    text: ' $unit',
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              ]),
              maxLines: 1,
            ),
          ],
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Row(children: [
        Semantics(
          button: true,
          label: t('Debiyi değiştir', 'Change flow rate'),
          child: Material(
            color: cs.surfaceContainerLowest,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: cs.outline)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onFlow,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  // dar sütunda uzun debi metni küçülür, sonuçların yerini almaz
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 84),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: cell(t('Debi Q', 'Flow Q'), t.trim(u.flow(p.flow)), u.flowSym),
                    ),
                  ),
                  if (onFlow != null) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.edit, size: 18, color: cs.secondary),
                  ],
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onReport,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Row(children: [
                Expanded(
                    flex: 5,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Padding(padding: const EdgeInsets.only(right: 12), child: cell('Hm', u.n(t, 'head', r.hTotal), u.headSym(t), strong: true)))),
                Expanded(
                    flex: 4,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Padding(padding: const EdgeInsets.only(right: 12), child: cell(t('Kayıp', 'Loss'), u.n(t, 'head', r.hLoss), u.sym('head'))))),
                Expanded(
                    flex: 4,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Padding(padding: const EdgeInsets.only(right: 12), child: cell(t('Kot', 'Elev.'), u.n(t, 'elevation', r.hStatic, 1), u.sym('elevation'))))),
                Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
              ]),
            ),
          ),
        ),
        ?trailing,
      ]),
    );
  }
}

class _ElList extends StatelessWidget {
  final List<ElRow> rows;
  final String? selected;
  final VelocityBand band;
  final bool canEdit;
  final ValueChanged<El> onTap;
  final void Function(int, int) onReorder;
  const _ElList(
      {required this.rows,
      required this.selected,
      required this.band,
      required this.canEdit,
      required this.onTap,
      required this.onReorder});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final u = FrictionUnits(settingsOf(context));
    if (rows.isEmpty) {
      return Center(
          child: Text(t('Eleman yok', 'No elements'),
              style: TextStyle(color: cs.onSurfaceVariant)));
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      buildDefaultDragHandles: false,
      itemCount: rows.length,
      onReorderItem: onReorder,
      itemBuilder: (context, i) {
        final r = rows[i];
        final sel = r.el.id == selected;
        return Material(
          key: ValueKey(r.el.id),
          color: sel ? cs.secondary.withValues(alpha: 0.14) : Colors.transparent,
          child: InkWell(
            onTap: () => onTap(r.el),
            child: Container(
              constraints: const BoxConstraints(minHeight: 60),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: cs.outlineVariant))),
              child: Row(children: [
                SizedBox(
                    width: 26,
                    child: Text('${i + 1}',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: sel ? cs.secondary : cs.onSurfaceVariant))),
                IsoGlyph.el(r.el, spec: r.spec, out: r.specOut, size: 42),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(elTitle(t, r.el, u),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                        Text(elSubtitle(t, r, u),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                      ]),
                ),
                if (r.el.rec != null && snapshotState(r.el.rec) == SnapState.changed)
                  Tooltip(
                    message: t('Kütüphanedeki kayıt farklı; güncellemek için elemana dokunun',
                        'The library entry differs; tap the element to update'),
                    child: Icon(Icons.sync_problem, size: 18, color: cs.secondary),
                  ),
                const SizedBox(width: 8),
                Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(u.nu(t, 'head', r.hf, 3),
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()])),
                      Text(u.nu(t, 'velocity', r.v),
                          style: TextStyle(
                              fontSize: 13,
                              fontFeatures: const [FontFeature.tabularFigures()],
                              fontWeight: r.v > band.max ? FontWeight.w700 : null,
                              color: r.v > band.max ? cs.error : cs.onSurfaceVariant)),
                    ]),
                if (canEdit)
                  ReorderableDragStartListener(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                      child: Icon(Icons.drag_handle, color: cs.outline),
                    ),
                  )
                else
                  const SizedBox(width: 12),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _AddBar extends StatelessWidget {
  final ValueChanged<String> onAdd;
  final String? hint;
  final String series;
  const _AddBar({required this.onAdd, this.hint, this.series = 'steel_sch40'});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final items = <(String, IsoSpec, String)>[
      ('pipe', IsoSpec('pipe', series: series), t('Boru', 'Pipe')),
      ('elbow', IsoSpec('elbow', series: series), t('Dirsek', 'Elbow')),
      ('tee', IsoSpec('tee', series: series), t('Te', 'Tee')),
      ('reducer', IsoSpec('reducer', series: series, ratio: 0.6), t('Redüksiyon', 'Reducer')),
      ('valve', IsoSpec.fit('gate', series: series), t('Vana', 'Valve')),
      ('check', IsoSpec.fit('chk_swing', series: series), t('Çekvalf', 'Check')),
      ('other', IsoSpec.fit('strainer', series: series), t('Diğer', 'Other')),
    ];
    Widget btn((String, IsoSpec, String) it, {double? width}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Material(
            color: it.$1 == 'pipe' ? cs.primary : cs.surfaceContainerLowest,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: it.$1 == 'pipe' ? cs.primary : cs.outline)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onAdd(it.$1),
              child: SizedBox(
                width: width,
                height: 64,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IsoGlyph(it.$2, size: 34),
                  Text(it.$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: it.$1 == 'pipe' ? cs.onPrimary : cs.onSurface)),
                ]),
              ),
            ),
          ),
        );
    return Container(
      decoration: BoxDecoration(
          color: cs.surfaceContainer,
          border: Border(top: BorderSide(color: cs.outlineVariant))),
      padding: const EdgeInsets.fromLTRB(5, 8, 5, 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(hint!, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
        LayoutBuilder(builder: (context, c) {
          if (c.maxWidth >= items.length * 78) {
            return Row(children: [for (final it in items) Expanded(child: btn(it))]);
          }
          return SizedBox(
            height: 64,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [for (final it in items) btn(it, width: 84)],
            ),
          );
        }),
      ]),
    );
  }
}

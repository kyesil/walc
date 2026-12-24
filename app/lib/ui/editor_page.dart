import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/advisor.dart';
import '../core/catalog.dart';
import '../core/friction_limits.dart';
import '../core/edit_ops.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import '../core/profile.dart';
import '../data/db/fitting_library.dart';
import '../data/db/user_db.dart';
import 'common.dart';
import 'project_widgets.dart';
import 'friction_units.dart';
import 'friction_widgets.dart';
import 'iso_shapes.dart';
import 'iso_bom.dart';
import 'iso_view.dart';
import 'report_page.dart';
import 'sheets.dart';
import 'unit_field.dart' show settingsOf;
import 'routes.dart';

class EditorPage extends StatefulWidget {
  final String projectId;
  const EditorPage(this.projectId, {super.key});
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  String? _sel; // seçili eleman = ekleme imleci
  bool _side = false; // imleç, seçili te'nin ikinci çıkışında (kol)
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
    if (p.elById(_sel) == null) _sel = null;
    _side = false;
    _changed(p);
  }

  /// Ekleme imleci: liste (ana hat ya da kol), sıra, oradaki boru ve yön.
  (List<El>, int, PipeSpec, Vec3) _cursor(Project p) {
    final rows = {for (final r in calculate(p).rows) r.el.id: r};
    var (list, idx) = p.locate(_sel) ?? (p.els, p.els.length - 1);
    if (_side && idx >= 0 && list[idx].type == 'tee') {
      final tee = list[idx];
      if (tee.side.isEmpty) {
        final out = rows[tee.id]!.side!;
        return (tee.side, 0, out.specOut, out.dirOut);
      }
      (list, idx) = (tee.side, tee.side.length - 1);
    }
    if (idx < 0) return (list, 0, p.startSpec, dirVec(p.startDir));
    final prev = rows[list[idx].id]!;
    return (list, idx + 1, prev.specOut, prev.dirOut);
  }

  Future<void> _add(Project p, String type) async {
    final store = StoreScope.read(context);
    final t = T.of(context);
    final (list, idx, spec, dir) = _cursor(p);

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
          await showElementSheet(context,
              el: el, isNew: true, spec: spec, dir: dir, flowUnit: p.flowUnit);
      if (res == null) return;
      el = res.el;
    }
    _snapshot(p);
    list.insert(idx, el);
    _sel = el.id;
    _side = false;
    if (el.type == 'reducer' && el.spec != null) store.rememberSpec(el.spec!);
    _changed(p);
    final line = calculate(p).lines.where((l) => l.rows.any((x) => x.el.id == el!.id)).firstOrNull;
    final tee = line?.tee;
    if (tee != null && line!.rows.length == 1 && line.qIn <= 0 && mounted) {
      // yeni kol: debisi girilmeden kaybı sıfır çıkar
      final name = lineLabel(t, line.index);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          persist: false,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 100),
          content: Text(t('$name başladı. Ucundaki debiyi girin.', '$name started. Enter its end flow.')),
          action: SnackBarAction(label: t('Debi gir', 'Enter flow'), onPressed: () => _edit(p, tee)),
        ));
    } else if (quick && mounted) {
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
    final at = p.locate(el.id);
    if (at == null) return;
    final (list, idx) = at;
    setState(() {
      _sel = el.id;
      _side = false;
    });
    if (!StoreScope.read(context).canEdit(p)) return;
    final row = calculate(p).rows.firstWhere((x) => x.el.id == el.id);
    final draft = El.fromJson(list[idx].toJson());
    final res = await showElementSheet(context,
        el: draft, isNew: false, spec: row.spec, dir: row.dirIn, flowUnit: p.flowUnit, qIn: row.qIn);
    if (res == null || !mounted) return;
    final old = list[idx];
    final typed = res.el.type != old.type; // tür değişti
    if (res.el.side.isNotEmpty &&
        (res.action == 'delete' || typed && res.el.type != 'tee') &&
        !await _confirmBranchDelete(res.el, replace: res.action != 'delete')) {
      return;
    }
    if (!mounted) return;
    final before = calculate(p);
    final lost0 = {for (final e in lostTurns(before)) e.id};
    _snapshot(p);
    var reducers = 0;
    if (res.action == 'delete') {
      list.removeAt(idx);
      _sel = idx > 0 ? list[idx - 1].id : null;
    } else {
      // yalnız türüne ait alanlar kalır (ör. dirsek olan te'nin kolu düşer)
      final next = list[idx] = El.fromJson(res.el.toJson());
      if (res.pipe != null) reducers = setPipeSpec(p, next.id, res.pipe!);
      if (typed) keepSizeAfter(p, next.id, row.specOut);
      if (next.type == 'fit' && next.fit != old.fit) StoreScope.read(context).rememberFit(next.fit);
      if (res.action == 'duplicate') {
        final c = next.copy();
        list.insert(p.locate(next.id)!.$2 + 1, c);
        _sel = c.id;
      }
      _side = res.action == 'side';
    }
    _changed(p);
    _afterEdit(p, before, lost0, res.pipe, reducers);
  }

  /// Düzenlemenin yan etkisi: yönü geçersiz kalan dirsek/te'ler ya da eklenen redüksiyonlar.
  void _afterEdit(Project p, CalcResult before, Set<String> lost0, PipeSpec? pipe, int reducers) {
    final t = T.of(context);
    final r = calculate(p);
    final lost = [for (final e in lostTurns(r)) if (!lost0.contains(e.id)) e];
    if (lost.isEmpty && pipe == null) return;
    final u = FrictionUnits(settingsOf(context));
    final n = lost.length;
    final text = n > 0
        ? t(
            n == 1
                ? 'Bir dirsek ya da te artık hattı döndürmüyor: yönü gelen hatla aynı doğrultuda kaldı.'
                : '$n dirsek ya da te artık hattı döndürmüyor: yönleri gelen hatla aynı doğrultuda kaldı.',
            n == 1
                ? 'One elbow or tee no longer turns the line: its direction is now in line with the pipe.'
                : '$n elbows or tees no longer turn the line: their directions are now in line with the pipe.')
        : [
            '${t('Boru', 'Pipe')} ${pipe!.short}',
            if (reducers > 0) t('$reducers redüksiyon eklendi', reducers == 1 ? '1 reducer added' : '$reducers reducers added'),
            if (reducers < 0) t('${-reducers} redüksiyon kalktı', reducers == -1 ? '1 reducer removed' : '${-reducers} reducers removed'),
            'Hm ${u.n(t, 'head', before.hTotal)} → ${u.nu(t, 'head', r.hTotal)}',
          ].join(' · ');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: Duration(seconds: n > 0 ? 8 : 5),
        persist: false,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 100),
        content: Text(text),
        action: n > 0
            ? SnackBarAction(label: t('Yön seç', 'Set direction'), onPressed: () => _edit(p, lost.first))
            : SnackBarAction(label: t('Geri al', 'Undo'), onPressed: () => _undoLast(p)),
      ));
  }

  Future<bool> _confirmBranchDelete(El tee, {bool replace = false}) async {
    final t = T.of(context);
    final n = walkEls(tee.side).length;
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(replace
                ? t('Te\'nin kolu silinsin mi?', 'Delete the branch of the tee?')
                : t('Te ve kolu silinsin mi?', 'Delete the tee and its branch?')),
            content: Text(t('Te\'nin diğer çıkışına bağlı $n eleman da silinir. Geri al ile geri getirebilirsiniz.',
                'The $n elements on its other outlet are deleted too. Undo brings them back.')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Vazgeç', 'Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Sil', 'Delete'))),
            ],
          ),
        ) ??
        false;
  }

  /// Çizimde dokunma: seçer; seçili elemana ikinci dokunuş düzenleme penceresini açar.
  void _tapDrawing(Project p, IsoHit? hit, bool canEdit) {
    final same = hit != null && hit.id == _sel && hit.side == _side;
    final el = p.elById(hit?.id);
    if (same && el != null && canEdit) {
      _edit(p, el);
      return;
    }
    setState(() {
      _sel = same ? null : hit?.id;
      _side = !same && (hit?.side ?? false);
    });
  }

  /// Listede sürükleme: [a] satırını [b] konumuna, bırakıldığı yerdeki kola taşır.
  void _reorder(Project p, List<_Item> items, int a, int b) {
    final el = items[a].row?.el;
    if (el == null) return;
    final rest = [...items]..removeAt(a);
    final prev = b > 0 && b <= rest.length ? rest[b - 1] : null;
    // önündeki satırdan sonra; başlığın hemen altıysa o kolun başına
    final anchor = prev?.row?.el;
    final tee = anchor == null ? prev?.line.tee : null;
    final target = anchor?.id ?? tee?.id;
    if (target != null && walkEls([el]).any((e) => e.id == target)) return; // kendi kolunun içine
    _snapshot(p);
    final (from, i) = p.locate(el.id)!;
    final moved = from.removeAt(i);
    if (anchor != null) {
      final (to, j) = p.locate(anchor.id)!;
      to.insert(j + 1, moved);
    } else {
      (tee == null ? p.els : p.elById(tee.id)!.side).insert(0, moved);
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

  void _openReport(Project p) => pushPage(context, reportRoute(p.id));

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
                  flowUnit: p.flowUnit,
                  selectedId: _sel,
                  selectedSide: _side,
                  view: view,
                  overlay: overlay,
                  highlight: _hl,
                  onSelect: (hit) => _tapDrawing(p, hit, canEdit),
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
            if (view.technical)
              Positioned(
                left: 8,
                top: 62,
                child: Material(
                  color: cs.surfaceContainerLowest.withValues(alpha: 0.95),
                  shape: CircleBorder(side: BorderSide(color: cs.outlineVariant)),
                  child: IconButton(
                    tooltip: t('Malzeme listesi', 'Material list'),
                    onPressed: () =>
                        showBomSheet(context, buildBom(t, r, FrictionUnits.of(settingsOf(context), p))),
                    icon: Icon(Icons.format_list_numbered, size: 22, color: cs.primary),
                  ),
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
    final items = _Item.of(r);
    final list = _ElList(
      items: items,
      r: r,
      ends: r.branched
          ? endPressures(r, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(lineRoleOf(p), r))
          : const [],
      flowUnit: p.flowUnit,
      selected: _sel,
      band: band,
      canEdit: canEdit,
      onTap: (e) => _edit(p, e),
      onAppend: (l) => setState(() {
        _sel = l.rows.lastOrNull?.el.id;
        _side = false;
      }),
      onReorder: (a, b) => _reorder(p, items, a, b),
    );
    final addBar = canEdit
        ? _AddBar(
            series: p.startSpec.series,
            onAdd: (type) => _add(p, type),
            hint: _sel == null
                ? null
                : _side
                    ? t('Te\'nin diğer çıkışına (kola) eklenir', 'Adds to the other outlet of the tee (branch)')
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
        title: ProjectTitle(p, fallback: t('Hat', 'Line'), onChanged: () => _changed(p)),
        actions: [
          ProjectNoteButton(p, onChanged: () => _changed(p)),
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

/// Eleman listesinin bir satırı: eleman ya da ([row] null) kol başlığı.
class _Item {
  final LineRun line;
  final int index; // CalcResult.rows sırası
  final ElRow? row;
  const _Item(this.line, this.index, this.row);

  static List<_Item> of(CalcResult r) => [
        for (final l in r.lines) ...[
          if (r.branched) _Item(l, -1, null),
          for (final (i, x) in l.rows.indexed) _Item(l, l.first + i, x),
        ]
      ];
}

class _ElList extends StatelessWidget {
  final List<_Item> items;
  final CalcResult r;

  /// Kol uçlarındaki basınç (bar, gösterge); kol yoksa boş.
  final List<double> ends;
  final ValueChanged<LineRun> onAppend;
  final String? selected;
  final VelocityBand band;
  final bool canEdit;
  final ValueChanged<El> onTap;
  final void Function(int, int) onReorder;
  final String flowUnit;
  const _ElList(
      {required this.items,
      required this.r,
      required this.ends,
      required this.onAppend,
      this.flowUnit = 'm³/h',
      required this.selected,
      required this.band,
      required this.canEdit,
      required this.onTap,
      required this.onReorder});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final u = FrictionUnits(settingsOf(context), projectFlowUnit: flowUnit);
    final res = r;
    if (items.isEmpty) {
      return Center(
          child: Text(t('Eleman yok', 'No elements'),
              style: TextStyle(color: cs.onSurfaceVariant)));
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      buildDefaultDragHandles: false,
      itemCount: items.length,
      onReorderItem: onReorder,
      itemBuilder: (context, i) {
        final item = items[i];
        final r = item.row;
        if (r == null) return _header(context, t, cs, u, item.line);
        final sel = r.el.id == selected;
        return Material(
          key: ValueKey(r.el.id),
          color: sel ? cs.secondary.withValues(alpha: 0.14) : Colors.transparent,
          child: InkWell(
            onTap: () => onTap(r.el),
            child: Container(
              constraints: const BoxConstraints(minHeight: 60),
              padding: EdgeInsets.only(left: item.line.isMain ? 12 : 10),
              decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: cs.outlineVariant))),
              child: Row(children: [
                SizedBox(
                    width: item.line.isMain ? 26 : 38,
                    child: Text(rowNo(t, res, item.index),
                        maxLines: 1,
                        style: TextStyle(
                            fontSize: item.line.isMain ? null : 12.5,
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

  Widget _header(BuildContext context, T t, ColorScheme cs, FrictionUnits u, LineRun l) {
    final crit = l.index == r.critical;
    final noFlow = !l.isMain && l.tee!.draw <= 0;
    final sub = noFlow
        ? t('Uç debisi girilmedi', 'No end flow entered')
        : [
            u.trimFlow(t, l.qOut),
            '${t('kayıp', 'loss')} ${u.nu(t, 'head', l.hLoss)}',
            '${t('uç', 'end')} ${t.n(u.pressure(ends[l.index]), 2)} ${u.pressureSym}',
          ].join(' · ');
    return Material(
      key: ValueKey('line-${l.tee?.id ?? 'main'}'),
      color: cs.surfaceContainer,
      child: InkWell(
        onTap: l.isMain ? null : () => onTap(l.tee!),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: lineLabel(t, l.index)),
                    if (!l.isMain)
                      TextSpan(
                          text: ' · ${t('te', 'tee')} ${rowNo(t, r, l.teeAt)}',
                          style: TextStyle(fontWeight: FontWeight.w500, color: cs.onSurfaceVariant)),
                    if (crit)
                      TextSpan(
                          text: ' · ${t('kritik hat', 'critical line')}',
                          style: TextStyle(color: cs.tertiary)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: noFlow ? FontWeight.w700 : null,
                        color: noFlow ? cs.error : cs.onSurfaceVariant)),
              ]),
            ),
            if (canEdit)
              IconButton(
                  tooltip: t('Bu hattın sonuna ekle', 'Add to the end of this line'),
                  onPressed: l.rows.isEmpty ? null : () => onAppend(l),
                  icon: const Icon(Icons.add)),
          ]),
        ),
      ),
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

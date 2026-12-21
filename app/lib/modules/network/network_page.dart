/// Boru şebekesi modülü sayfası: dokunmatik çizim tuvali, özellik/sonuç paneli
/// (telefonda alt panel, ≥700 px yan panel), EPANET 2.3 ile hesap, dışa aktarma.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/settings.dart';
import '../../data/store.dart';
import '../../ui/xlsx_kit.dart';
import '../../ui/image_copy.dart';
import '../../ui/common.dart';
import '../../ui/project_widgets.dart';
import '../../ui/export.dart';
import '../../ui/unit_field.dart';
import 'inp_reader.dart';
import 'inp_writer.dart';
import 'net_canvas.dart';
import 'net_curves.dart' show NumField;
import 'net_editor.dart';
import 'net_xlsx.dart';
import 'net_input_tables.dart';
import 'net_i18n.dart';
import 'net_issue.dart';
import 'net_model.dart';
import 'net_props.dart';
import 'net_report.dart';
import 'net_results_view.dart';
import 'net_samples.dart';

/// Şebeke modülü sayfası.
class NetworkPage extends StatefulWidget {
  const NetworkPage({super.key, required this.projectId});
  final String projectId;

  @override
  State<NetworkPage> createState() => _NetworkPageState();
}

enum _Pane { props, tables, results }

class _NetworkPageState extends State<NetworkPage> {
  NetEditor? _ed;
  Project? _p;
  Store? _store;
  Timer? _save;
  Size _canvas = const Size(400, 600);
  _Pane _pane = _Pane.props;

  /// Çizimi görüntü olarak kopyalamak için sınır.
  final _canvasShot = GlobalKey();

  /// Telefon alt paneli: 0 kapalı (yalnız başlık), 1 yarım, 2 tam.
  int _sheet = 0;
  double? _dragH;

  NetEditor get ed => _ed!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.read(context);
    if (_ed == null) {
      _p = _store!.byId(widget.projectId);
      final net = _p == null ? Network() : Network.fromExt(_p!.ext);
      // örnek/içe aktarma metinleri arayüz dilinde gösterilsin (kayda dokunmadan)
      localizeNetwork(net, T.of(context).isTr);
      _ed = NetEditor(net)..onChanged = _schedule;
      ed.addListener(_onEd);
      _syncBg();
    }
  }

  @override
  void dispose() {
    if (_save?.isActive ?? false) {
      _save!.cancel();
      _flush();
    }
    ed.removeListener(_onEd);
    ed.dispose();
    super.dispose();
  }

  String? _lastSel;
  bool _wasRunning = false;

  ui.Image? _bg;
  String _bgSrc = '';

  /// Arka plan görselini (data URI) gerektiğinde çözer.
  Future<void> _syncBg() async {
    final src = ed.net.view.bgImage;
    if (src == _bgSrc) return;
    _bgSrc = src;
    if (src.isEmpty) {
      setState(() => _bg = null);
      return;
    }
    try {
      final i = src.indexOf(',');
      final codec = await ui.instantiateImageCodec(base64Decode(i < 0 ? src : src.substring(i + 1)));
      final f = await codec.getNextFrame();
      if (mounted && _bgSrc == src) setState(() => _bg = f.image);
    } catch (_) {
      if (mounted) setState(() => _bg = null);
    }
  }

  /// Seçim değişince telefonda paneli aç; hesap bitince sonuçlara geç.
  void _onEd() {
    if (!mounted) return;
    _syncBg();
    final s = ed.single;
    final key = s == null ? null : '${s.$1}:${s.$2}';
    var changed = false;
    if (key != _lastSel) {
      _lastSel = key;
      if (key != null && _pane == _Pane.props && _sheet == 0) {
        _sheet = 1;
        changed = true;
      }
    }
    if (_wasRunning && !ed.running && !ed.runCancelled) {
      _pane = _Pane.results;
      if (_sheet == 0) _sheet = 1;
      changed = true;
    }
    _wasRunning = ed.running;
    if (changed) setState(() {});
  }

  bool get _canEdit {
    final p = _p, store = _store;
    return p != null && store != null && store.canEdit(p);
  }

  void _flush() {
    final p = _p, store = _store;
    if (p == null || store == null || !store.canEdit(p)) return;
    ed.net.writeExt(p.ext);
    if (p.module.isEmpty) p.module = 'network';
    store.touch(p);
  }

  void _schedule() {
    if (!_canEdit) return;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 500), _flush);
  }

  // ---------------------------------------------------------------- görünüm

  /// Tüm ağı tuvale sığdırır.
  void _fit({bool save = true}) {
    final b = ed.net.bounds();
    final v = ed.net.view;
    if (b == null) {
      v
        ..cx = 0
        ..cy = 0;
      ed.live();
      if (save) _schedule();
      return;
    }
    if (v.iso) {
      // izdüşümün sınırları (kotlar dahil), merkez z = 0 düzlemine geri çevrilir
      const u = NetXform(0, 0, 1, Size.zero, iso: true);
      var r = Rect.fromCenter(center: u.nodeAt(ed.net.nodes.first), width: 0, height: 0);
      for (final n in ed.net.nodes) {
        final p = u.nodeAt(n);
        r = r.expandToInclude(Rect.fromCenter(center: p, width: 0, height: 0));
      }
      final c = u.toWorld(r.center);
      v
        ..cx = c.dx
        ..cy = c.dy
        ..scale = math
            .min(_canvas.width / (math.max(r.width, 1.0) * 1.25), _canvas.height / (math.max(r.height, 1.0) * 1.25))
            .clamp(1e-4, 1e4);
      ed.live();
      if (save) _schedule();
      return;
    }
    final w = math.max(b[2] - b[0], 1.0), h = math.max(b[3] - b[1], 1.0);
    v.cx = (b[0] + b[2]) / 2;
    v.cy = (b[1] + b[3]) / 2;
    v.scale = math.min(_canvas.width / (w * 1.25), _canvas.height / (h * 1.25)).clamp(1e-4, 1e4);
    ed.live();
    if (save) _schedule();
  }

  bool _fitted = false;

  void _zoom(double f) {
    ed.net.view.scale = (ed.net.view.scale * f).clamp(1e-4, 1e4);
    ed.live();
    _schedule();
  }

  /// Öğeyi seçer ve görünümü ona kaydırır.
  void _locate(String kind, String id) {
    final net = ed.net;
    Offset? w;
    if (kind == 'node') {
      final n = net.node(id);
      if (n == null) return;
      w = Offset(n.x, n.y);
    } else {
      final l = net.link(id);
      if (l == null) return;
      final a = net.node(l.from), b = net.node(l.to);
      if (a == null || b == null) return;
      w = Offset((a.x + b.x) / 2, (a.y + b.y) / 2);
    }
    ed.select(kind, id);
    if (!net.view.iso) {
      final x = NetXform.of(net, _canvas);
      final p = x.toScreen(w.dx, w.dy);
      final visible = p.dx > 40 && p.dy > 40 && p.dx < _canvas.width - 40 && p.dy < _canvas.height - 40;
      if (!visible) {
        net.view
          ..cx = w.dx
          ..cy = w.dy;
        ed.live();
      }
    }
  }

  // ---------------------------------------------------------------- eylemler

  Future<void> _openSample() async {
    final t = T.of(context);
    final s = await showModalBottomSheet<NetSample>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(t('Örnek şebekeler', 'Sample networks'), style: Theme.of(c).textTheme.titleLarge),
              ),
              for (final s in netSamples)
                ListTile(
                  minTileHeight: 56,
                  leading: const Icon(Icons.hub_outlined),
                  title: Text(t(s.tr, s.en)),
                  subtitle: Text(t(s.descTr, s.descEn)),
                  onTap: () => Navigator.pop(c, s),
                ),
            ],
          ),
        ),
      ),
    );
    if (s == null || !mounted) return;
    if (!await _confirmReplace()) return;
    ed.replace(s.buildFor(t.isTr));
    _fit();
  }

  Future<bool> _confirmReplace() async {
    if (ed.net.nodes.isEmpty) return true;
    final t = T.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Mevcut çizim değiştirilsin mi?', 'Replace the current drawing?')),
        content: Text(t('Geri al ile eski çizime dönebilirsiniz.', 'You can return to it with Undo.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Vazgeç', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Değiştir', 'Replace'))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _importInp() async {
    final t = T.of(context);
    try {
      final f = await FilePicker.pickFile(type: FileType.any);
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);
      final imp = readInp(text);
      if (!mounted) return;
      if (imp.net.nodes.isEmpty) {
        _snack(
          t(
            'Dosyada düğüm bulunamadı; EPANET INP dosyası mı?',
            'No nodes found in the file; is it an EPANET INP file?',
          ),
        );
        return;
      }
      if (!await _confirmReplace()) return;
      ed.replace(imp.net);
      _fit();
      if (imp.issues.isNotEmpty && mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(t('İçe aktarma notları', 'Import notes')),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: NetIssuesList(issues: imp.issues, onLocate: (_, _) {}),
              ),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(t('Tamam', 'OK')))],
          ),
        );
      }
    } catch (e) {
      if (mounted) _snack(t('Dosya okunamadı: $e', 'Could not read the file: $e'));
    }
  }

  String get _name => safeFileName(_p?.name ?? ed.net.title, fallback: 'network');

  Future<void> _menu(String v) async {
    final t = T.of(context);
    final st = settingsOf(context);
    final r = ed.run?.results;
    switch (v) {
      case 'sample':
        await _openSample();
      case 'import':
        await _importInp();
      case 'export':
        await saveText(context, '$_name.inp', writeInp(ed.net).text);
      case 'csv':
        if (r != null && r.ok) await saveText(context, '$_name.csv', resultsCsv(t, st, r, ed.t));
      case 'tcsv':
        if (r != null && r.ok) await saveText(context, '$_name-zaman.csv', timeSeriesCsv(t, st, r));
      case 'pdf':
        await exportNetworkPdf(context, ed, projectName: _p?.name ?? '');
      case 'xlsx':
        await saveXlsx(context, _name, networkXlsxSheets(t, st, ed.net, r != null && r.ok && !ed.stale ? r : null, ed.t));
      case 'img':
        await copyWidgetImage(context, _canvasShot, fileName: _name);
      case 'health':
        await copyText(
          context,
          healthText(ed, t.isTr),
          message: t('Sağlık raporu panoya kopyalandı', 'Health report copied to clipboard'),
        );
      case 'find':
        await _find();
      case 'all':
        ed.selectAll();
      case 'ids':
        ed.edit((m) => m.view.showIds = !m.view.showIds);
      case 'values':
        ed.edit((m) => m.view.showValues = !m.view.showValues);
      case 'arrows':
        ed.edit((m) => m.view.showArrows = !m.view.showArrows);
      case 'iso':
        ed.net.view.iso = !ed.net.view.iso;
        // çizim düzlemi: seçili düğümün kotu, yoksa en alt düğüm
        final sel = ed.single;
        final n = sel?.$1 == 'node' ? ed.net.node(sel!.$2) : null;
        if (ed.net.view.iso && ed.net.nodes.isNotEmpty) {
          ed.isoPlane = n?.elev ?? ed.net.nodes.map((n) => n.elev).reduce(math.min);
        }
        ed.setTool(NetTool.select);
        _fit();
      case 'bg':
        await _bgDialog();
      case 'clear':
        if (await _confirmReplace()) ed.replace(Network());
    }
  }

  /// İzometrik çizim düzleminin kotu.
  Future<void> _planeDialog() async {
    final t = T.of(context);
    final sel = ed.single;
    final n = sel?.$1 == 'node' ? ed.net.node(sel!.$2) : null;
    double? z = ed.isoPlane;
    final r = await showDialog<double>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text(t('Çizim kotu', 'Drawing elevation')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t('İzometrik görünümde dokunulan nokta bu kottaki yatay düzlemde yorumlanır; yeni düğümler bu kota eklenir. Var olan düğümler taşınırken kendi kotunda kalır; kot, özellik panelinden değişir.',
                'In the isometric view a tap is read on the horizontal plane at this elevation and new nodes get this elevation. Existing nodes keep their own elevation when moved; change it in the properties panel.')),
            const SizedBox(height: 12),
            UnitField(
              quantity: 'length',
              si: z,
              label: t('Kot', 'Elevation'),
              onChanged: (v) => setS(() => z = v),
            ),
            if (n != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => Navigator.pop(c, n.elev),
                  child: Text(t('${n.id} kotunu kullan', 'Use the elevation of ${n.id}')),
                ),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(t('Vazgeç', 'Cancel'))),
            FilledButton(onPressed: z == null ? null : () => Navigator.pop(c, z), child: Text(t('Uygula', 'Apply'))),
          ],
        ),
      ),
    );
    if (r == null || !mounted) return;
    ed
      ..isoPlane = r
      ..touch();
  }

  /// Arka plan görseli (AG-044): seç, saydamlık, genişlik, görünüme yerleştir, kaldır.
  Future<void> _bgDialog() async {
    final t = T.of(context);
    Future<void> pick() async {
      final f = await FilePicker.pickFile(type: FileType.image);
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      if (bytes.length > 1500000) {
        _snack(t('Görsel 1,5 MB\'tan büyük; küçültüp yeniden deneyin.', 'The image is over 1.5 MB; shrink it and try again.'));
        return;
      }
      final name = f.name.toLowerCase();
      final mime = name.endsWith('.png') ? 'image/png' : (name.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      final x = NetXform.of(ed.net, _canvas);
      final tl = x.toWorld(const Offset(16, 16)), br = x.toWorld(Offset(_canvas.width - 16, _canvas.height - 16));
      ed.edit((m) => m.view
        ..bgImage = 'data:$mime;base64,${base64Encode(bytes)}'
        ..bgX = tl.dx
        ..bgY = tl.dy
        ..bgW = (br.dx - tl.dx).abs());
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => ListenableBuilder(
        listenable: ed,
        builder: (c, _) {
          final v = ed.net.view;
          final has = v.bgImage.isNotEmpty;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(c).bottom),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(t('Arka plan görseli', 'Background image'), style: Theme.of(c).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  t('Bir plan veya şema görselini altlık yapıp üzerine çizin. Görsel projeyle kaydedilir; hesaba etkisi yoktur.',
                      'Use a plan or schematic image as an underlay and draw over it. It is saved with the project and does not affect the calculation.'),
                  style: Theme.of(c).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.image_outlined),
                  label: Text(has ? t('Görseli değiştir', 'Replace image') : t('Görsel seç', 'Choose image')),
                  onPressed: pick,
                ),
                if (has) ...[
                  const SizedBox(height: 12),
                  Text(t('Saydamlık', 'Opacity')),
                  Slider(
                    value: v.bgOpacity.clamp(0.05, 1.0),
                    min: 0.05,
                    max: 1,
                    label: '${(v.bgOpacity * 100).round()} %',
                    onChanged: (x) => ed.set('bg.op', (m) => m.view.bgOpacity = x),
                  ),
                  NumField(
                    key: const ValueKey('bg.w'),
                    value: v.bgW,
                    label: t('Görsel genişliği', 'Image width'),
                    suffix: 'm',
                    min: 0,
                    minExclusive: true,
                    onChanged: (x) => ed.set('bg.w', (m) => m.view.bgW = x),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.center_focus_strong_outlined),
                      label: Text(t('Görünür alana yerleştir', 'Fit to visible area')),
                      onPressed: () {
                        final x = NetXform.of(ed.net, _canvas);
                        final tl = x.toWorld(const Offset(16, 16)), br = x.toWorld(Offset(_canvas.width - 16, _canvas.height - 16));
                        ed.edit((m) => m.view
                          ..bgX = tl.dx
                          ..bgY = tl.dy
                          ..bgW = (br.dx - tl.dx).abs());
                      },
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: Text(t('Kaldır', 'Remove')),
                      onPressed: () => ed.edit((m) => m.view.bgImage = ''),
                    ),
                  ]),
                ],
              ]),
            ),
          );
        },
      ),
    );
  }

  Future<void> _find() async {
    final t = T.of(context);
    final ids = [
      for (final n in ed.net.nodes) ('node', n.id, n.name),
      for (final l in ed.net.links) ('link', l.id, l.name),
    ];
    final hit = await showDialog<(String, String)>(
      context: context,
      builder: (c) {
        var q = '';
        return StatefulBuilder(
          builder: (c, setS) {
            final f = q.toLowerCase();
            final list = ids
                .where((e) => f.isEmpty || e.$2.toLowerCase().contains(f) || e.$3.toLowerCase().contains(f))
                .take(100)
                .toList();
            return AlertDialog(
              title: Text(t('Öğe bul', 'Find element')),
              content: SizedBox(
                width: 420,
                height: 420,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: t('Kimlik veya ad', 'ID or name'),
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) => setS(() => q = v.trim()),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: list.isEmpty
                          ? Center(child: Text(t('Eşleşme yok.', 'No match.')))
                          : ListView(
                              children: [
                                for (final e in list)
                                  ListTile(
                                    leading: Icon(e.$1 == 'node' ? Icons.circle_outlined : Icons.linear_scale),
                                    title: Text(e.$2),
                                    subtitle: e.$3.isEmpty ? null : Text(e.$3),
                                    onTap: () => Navigator.pop(c, (e.$1, e.$2)),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(t('Kapat', 'Close')))],
            );
          },
        );
      },
    );
    if (hit != null) _locate(hit.$1, hit.$2);
  }

  void _snack(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s)));

  Future<String?> _askLabel() async {
    final t = T.of(context);
    final c = TextEditingController();
    final s = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('Metin etiketi', 'Text label')),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(border: const OutlineInputBorder(), hintText: t('Etiket metni', 'Label text')),
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(t('Vazgeç', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(t('Ekle', 'Add'))),
        ],
      ),
    );
    c.dispose();
    return s;
  }

  Future<void> _context(Offset global, NetHit? hit) async {
    final t = T.of(context);
    final ro = !_canEdit;
    if (hit != null && !ed.selNodes.contains(hit.id) && !ed.selLinks.contains(hit.id)) {
      ed.select(hit.kind, hit.id);
    }
    final link = hit?.kind == 'link' ? ed.net.link(hit!.id) : null;
    final box = context.findRenderObject() as RenderBox?;
    final local = box?.globalToLocal(global) ?? global;
    final xf = NetXform.of(ed.net, _canvas);
    final world = xf.toWorld(local, ed.isoPlane);
    final onLink = link != null && xf.iso ? planPointOnLink(ed.net, link, xf, local) ?? world : world;
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(global.dx, global.dy, global.dx + 1, global.dy + 1),
      items: [
        if (hit != null) PopupMenuItem(value: 'props', child: Text(t('Özellikler', 'Properties'))),
        if (!ro && link != null) PopupMenuItem(value: 'reverse', child: Text(t('Yönü çevir', 'Reverse direction'))),
        if (!ro && link != null && link.isPipe) ...[
          PopupMenuItem(value: 'split', child: Text(t('Buradan böl', 'Split here'))),
          PopupMenuItem(value: 'pump', child: Text(t('Pompa ekle', 'Insert pump'))),
          PopupMenuItem(value: 'valve', child: Text(t('Vana ekle', 'Insert valve'))),
        ],
        if (!ro && ed.selNodes.isNotEmpty) PopupMenuItem(value: 'copy', child: Text(t('Kopyala', 'Copy'))),
        if (!ro && ed.clipboard != null) PopupMenuItem(value: 'paste', child: Text(t('Buraya yapıştır', 'Paste here'))),
        if (!ro && ed.hasSelection) PopupMenuItem(value: 'delete', child: Text(t('Sil', 'Delete'))),
      ],
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'props':
        setState(() {
          _pane = _Pane.props;
          if (_sheet == 0) _sheet = 1;
        });
      case 'reverse':
        ed.flipLinks([link!.id]);
      case 'split':
        NetNode? n;
        ed.edit((m) => n = m.splitPipe(link!.id, onLink.dx, onLink.dy));
        if (n != null) ed.select('node', n!.id);
      case 'pump' || 'valve':
        NetLink? c;
        ed.edit((m) => c = m.insertOnPipe(link!.id, v == 'pump' ? LinkKind.pump : LinkKind.valve, vtype: ed.valveType));
        if (c != null) ed.select('link', c!.id);
      case 'copy':
        ed.copySelection();
      case 'paste':
        _pasteAt(world);
      case 'delete':
        ed.deleteSelection();
    }
  }

  void _pasteAt(Offset world) {
    final c = ed.clipboard;
    if (c == null) return;
    final j = jsonDecode(c) as Map<String, dynamic>;
    final ns = (j['nodes'] as List).cast<Map>();
    if (ns.isEmpty) return;
    var sx = 0.0, sy = 0.0;
    for (final n in ns) {
      sx += (n['x'] as num?)?.toDouble() ?? 0;
      sy += (n['y'] as num?)?.toDouble() ?? 0;
    }
    ed.paste(world.dx - sx / ns.length, world.dy - sy / ns.length);
  }

  // ---------------------------------------------------------------- yapı

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final p = _p;
    final title = p == null || p.name.isEmpty ? t('Şebeke', 'Network') : p.name;
    final accent = cs.brightness == Brightness.dark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);
    final ro = !_canEdit;
    // basınç referansı ve yerel atmosfer ayarlardan (NPSHa, etiketler)
    final st = settingsOf(context);
    ed
      ..atmPa = st.atmPa
      ..gaugeRef = st.gaugePressure;

    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) => LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 700;
          final panelW = c.maxWidth >= 1100 ? 420.0 : 360.0;
          return Scaffold(
            appBar: AppBar(
              titleSpacing: p == null ? null : 0,
              title: p == null
                  ? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)
                  : ProjectTitle(p, fallback: t('Şebeke', 'Network')),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: Container(height: 3, color: accent),
              ),
              actions: [
                if (!ro) ...[
                  IconButton(
                    tooltip: t('Geri al', 'Undo'),
                    icon: const Icon(Icons.undo),
                    onPressed: ed.canUndo ? ed.undo : null,
                  ),
                  IconButton(
                    tooltip: t('Yinele', 'Redo'),
                    icon: const Icon(Icons.redo),
                    onPressed: ed.canRedo ? ed.redo : null,
                  ),
                ],
                if (p != null) ProjectNoteButton(p),
                _runButton(t, compact: !wide),
                _overflow(t),
                const SizedBox(width: 4),
              ],
            ),
            body: SafeArea(
              child: wide
                  ? Row(
                      children: [
                        Expanded(child: _canvasArea(context, t, ro, wide: true)),
                        VerticalDivider(width: 1, color: cs.outlineVariant),
                        SizedBox(width: panelW, child: _panel(context, t, ro)),
                      ],
                    )
                  : LayoutBuilder(
                      builder: (context, cc) {
                        final full = cc.maxHeight;
                        const header = 56.0;
                        final target = switch (_sheet) {
                          1 => full * 0.46,
                          2 => full * 0.88,
                          _ => header,
                        };
                        final h = (_dragH ?? target).clamp(header, full * 0.92);
                        final reduce = MediaQuery.of(context).disableAnimations;
                        return Column(
                          children: [
                            Expanded(child: _canvasArea(context, t, ro, wide: false)),
                            AnimatedContainer(
                              duration: _dragH != null || reduce ? Duration.zero : const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              height: h,
                              decoration: BoxDecoration(
                                border: Border(top: BorderSide(color: cs.outlineVariant)),
                              ),
                              child: Material(
                                color: cs.surface,
                                child: Column(
                                  children: [
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onVerticalDragUpdate: (d) => setState(() => _dragH = (_dragH ?? h) - d.delta.dy),
                                      onVerticalDragEnd: (d) {
                                        final cur = _dragH ?? h;
                                        final v = d.primaryVelocity ?? 0;
                                        int next;
                                        if (v < -600) {
                                          next = math.min(_sheet + 1, 2);
                                        } else if (v > 600) {
                                          next = math.max(_sheet - 1, 0);
                                        } else {
                                          final opts = [header, full * 0.46, full * 0.88];
                                          var best = 0;
                                          for (var i = 1; i < 3; i++) {
                                            if ((opts[i] - cur).abs() < (opts[best] - cur).abs()) best = i;
                                          }
                                          next = best;
                                        }
                                        setState(() {
                                          _sheet = next;
                                          _dragH = null;
                                        });
                                      },
                                      child: SizedBox(height: header - 1, child: _panelHeader(context, t, phone: true)),
                                    ),
                                    if (h > header + 40) Expanded(child: _panelBody(context, t, ro)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          );
        },
      ),
    );
  }

  /// Hesapla / iptal. Telefonda yalnız simge (başlığa yer kalsın), genişte etiketli.
  Widget _runButton(T t, {required bool compact}) {
    const spinner = SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2));
    if (ed.running) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: compact
            ? IconButton.outlined(tooltip: t('Hesabı iptal et', 'Cancel run'), icon: spinner, onPressed: ed.cancelRun)
            : OutlinedButton.icon(icon: spinner, label: Text(t('İptal', 'Cancel')), onPressed: ed.cancelRun),
      );
    }
    final f = ed.net.nodes.isEmpty ? null : ed.solve;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: compact
          // Üst çubuk simgeleri kendi rengine boyar; dolu düğmede renk açıkça verilir.
          ? IconButton.filled(
              tooltip: t('Hesapla', 'Run'),
              icon: Icon(Icons.play_arrow, color: Theme.of(context).colorScheme.onPrimary),
              onPressed: f)
          : FilledButton.icon(icon: const Icon(Icons.play_arrow), label: Text(t('Hesapla', 'Run')), onPressed: f),
    );
  }

  Widget _overflow(T t) {
    final v = ed.net.view;
    final ok = ed.hasResults;
    PopupMenuItem<String> item(String value, IconData icon, String label, {bool enabled = true}) => PopupMenuItem(
      value: value,
      enabled: enabled,
      child: ListTile(leading: Icon(icon), title: Text(label), contentPadding: EdgeInsets.zero),
    );
    CheckedPopupMenuItem<String> check(String value, bool on, String label) =>
        CheckedPopupMenuItem(value: value, checked: on, child: Text(label));
    final ro = !_canEdit;
    return PopupMenuButton<String>(
      tooltip: t('Diğer', 'More'),
      onSelected: _menu,
      itemBuilder: (_) => [
        if (!ro) item('sample', Icons.auto_awesome_mosaic_outlined, t('Örnek şebeke aç', 'Open sample network')),
        if (!ro) item('import', Icons.file_open_outlined, t('INP içe aktar', 'Import INP')),
        item('export', Icons.save_alt, t('INP dışa aktar', 'Export INP'), enabled: ed.net.nodes.isNotEmpty),
        item('csv', Icons.table_chart_outlined, t('Sonuçlar CSV', 'Results CSV'), enabled: ok),
        if (ok && ed.run!.results!.isEps) item('tcsv', Icons.timeline, t('Zaman serisi CSV', 'Time series CSV')),
        item('pdf', Icons.picture_as_pdf_outlined, t('PDF rapor', 'PDF report'), enabled: ed.net.nodes.isNotEmpty),
        item('xlsx', Icons.grid_on_outlined, t('Tüm tablolar (xlsx)', 'All tables (xlsx)'), enabled: ed.net.nodes.isNotEmpty),
        if (ed.net.nodes.isNotEmpty) copyImageMenuItem(context, 'img'),
        item(
          'health',
          Icons.health_and_safety_outlined,
          t('Sağlık raporunu kopyala', 'Copy health report'),
          enabled: ed.net.nodes.isNotEmpty,
        ),
        const PopupMenuDivider(),
        item('find', Icons.search, t('Öğe bul', 'Find element'), enabled: ed.net.nodes.isNotEmpty),
        item('all', Icons.select_all, t('Tümünü seç', 'Select all'), enabled: ed.net.nodes.isNotEmpty),
        check('ids', v.showIds, t('Kimlikleri göster', 'Show IDs')),
        check('values', v.showValues, t('Değerleri göster', 'Show values')),
        check('arrows', v.showArrows, t('Akış okları', 'Flow arrows')),
        check('iso', v.iso, t('İzometrik görünüm (kotlu)', 'Isometric view (with elevations)')),
        if (!ro) item('bg', Icons.wallpaper, t('Arka plan görseli…', 'Background image…')),
        if (!ro) ...[
          const PopupMenuDivider(),
          item(
            'clear',
            Icons.delete_sweep_outlined,
            t('Yeni boş çizim', 'New empty drawing'),
            enabled: ed.net.nodes.isNotEmpty,
          ),
        ],
      ],
    );
  }

  // ---- tuval alanı

  Widget _canvasArea(BuildContext context, T t, bool ro, {required bool wide}) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              _canvas = c.biggest;
              if (!_fitted) {
                _fitted = true;
                // ilk açılışta ağı ekrana sığdır (kaydetmeden: yalnız görünüm)
                if (ed.net.nodes.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _fit(save: false));
              }
              return Stack(
                children: [
                  Positioned.fill(
                    child: Semantics(
                      label: t(
                        'Şebeke çizim alanı: ${ed.net.nodes.length} düğüm, ${ed.net.links.length} bağlantı',
                        'Network drawing area: ${ed.net.nodes.length} nodes, ${ed.net.links.length} links',
                      ),
                      child: RepaintBoundary(
                        key: _canvasShot,
                        child: ColoredBox(
                          color: cs.surfaceContainerLowest,
                          child: NetCanvas(ed: ed, readOnly: ro, onLongPress: _context, onTextLabel: _askLabel, background: _bg),
                        ),
                      ),
                    ),
                  ),
                  if (ed.net.nodes.isEmpty && (ed.tool == NetTool.select || ed.tool == NetTool.pan))
                    Positioned.fill(child: _empty(context, t, ro)),
                  Positioned(left: 8, top: 8, child: NetLegend(ed: ed, startOpen: wide)),
                  if (_hint(t) != null)
                    Positioned(left: 0, right: 0, top: 8, child: Center(child: _hintChip(context, t))),
                  if (ed.net.view.iso && !ro)
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: ActionChip(
                        avatar: const Icon(Icons.layers_outlined, size: 18),
                        label: Text(t('Çizim kotu: ${fmtQ(context, 'length', ed.isoPlane)}',
                            'Drawing elevation: ${fmtQ(context, 'length', ed.isoPlane)}')),
                        tooltip: t('Yeni düğümlerin ekleneceği yatay düzlem', 'Horizontal plane where new nodes are added'),
                        onPressed: _planeDialog,
                      ),
                    ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Column(
                      children: [
                        _round(context, Icons.add, t('Yakınlaştır', 'Zoom in'), () => _zoom(1.4)),
                        const SizedBox(height: 6),
                        _round(context, Icons.remove, t('Uzaklaştır', 'Zoom out'), () => _zoom(1 / 1.4)),
                        const SizedBox(height: 6),
                        _round(context, Icons.fit_screen, t('Tümünü sığdır', 'Fit all'), _fit),
                      ],
                    ),
                  ),
                  if (wide && ed.net.nodes.length > 1 && !ed.net.view.iso)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: ExcludeSemantics(
                        child: Container(
                          width: 140,
                          height: 100,
                          decoration: BoxDecoration(
                            color: cs.surface.withValues(alpha: 0.92),
                            border: Border.all(color: cs.outlineVariant),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: CustomPaint(painter: MiniMapPainter(ed, cs, _canvas)),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        _toolbar(context, t, ro),
      ],
    );
  }

  Widget _round(BuildContext context, IconData icon, String tip, VoidCallback f) => IconButton.filledTonal(
    tooltip: tip,
    icon: Icon(icon),
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    onPressed: f,
  );

  Widget _empty(BuildContext context, T t, bool ro) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return IgnorePointer(
      ignoring: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.hub_outlined, size: 48, color: cs.outline),
                const SizedBox(height: 12),
                Text(t('Şebeke boş', 'The network is empty'), style: tt.titleLarge),
                const SizedBox(height: 6),
                Text(
                  ro
                      ? t('Bu projede çizim yok.', 'This project has no drawing.')
                      : t(
                          'Rezervuar ekleyin, boru aracıyla düğümleri birleştirin ve Hesapla\'ya basın. Ya da bir örnekle başlayın.',
                          'Add a reservoir, connect nodes with the pipe tool and press Run. Or start from a sample.',
                        ),
                  textAlign: TextAlign.center,
                ),
                if (!ro) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.auto_awesome_mosaic_outlined),
                        label: Text(t('Örnek aç', 'Open sample')),
                        onPressed: _openSample,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.file_open_outlined),
                        label: Text(t('INP içe aktar', 'Import INP')),
                        onPressed: _importInp,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.water),
                        label: Text(t('Rezervuarla başla', 'Start with a reservoir')),
                        onPressed: () => ed.setTool(NetTool.reservoir),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _hint(T t) => switch (ed.tool) {
    NetTool.junction => t('Birleşim eklemek için dokunun', 'Tap to add a junction'),
    NetTool.reservoir => t('Rezervuar eklemek için dokunun', 'Tap to add a reservoir'),
    NetTool.tank => t('Tank eklemek için dokunun', 'Tap to add a tank'),
    NetTool.pnode => t('Uç basınç düğümü eklemek için dokunun', 'Tap to add an end-pressure node'),
    NetTool.pipe =>
      ed.pipeStart == null
          ? t('Başlangıç düğümüne veya boş alana dokunun', 'Tap the start node or empty space')
          : t('${ed.pipeStart} → sonraki düğüme dokunun', '${ed.pipeStart} → tap the next node'),
    NetTool.pump => t('Pompanın gireceği boruya dokunun', 'Tap the pipe to insert a pump'),
    NetTool.valve => t('Vananın gireceği boruya dokunun', 'Tap the pipe to insert a valve'),
    NetTool.split => t('Bölmek istediğiniz noktada boruya dokunun', 'Tap a pipe where it should split'),
    NetTool.box => t('Seçmek için dikdörtgen çizin', 'Drag a rectangle to select'),
    NetTool.text => t('Etiketin yerine dokunun', 'Tap where the label goes'),
    _ => null,
  };

  Widget _hintChip(BuildContext context, T t) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.inverseSurface,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(_hint(t)!, style: TextStyle(color: cs.onInverseSurface)),
            ),
            if (ed.tool == NetTool.valve)
              PopupMenuButton<String>(
                tooltip: t('Vana türü', 'Valve type'),
                initialValue: ed.valveType,
                onSelected: (v) {
                  ed.valveType = v;
                  ed.touch();
                },
                itemBuilder: (_) => [for (final v in ValveType.all) PopupMenuItem(value: v, child: Text(v))],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: Text(
                    '${ed.valveType} ▾',
                    style: TextStyle(color: cs.onInverseSurface, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            IconButton(
              tooltip: t('Seçim aracına dön', 'Back to select tool'),
              icon: Icon(Icons.close, color: cs.onInverseSurface, size: 18),
              onPressed: () => ed.setTool(NetTool.select),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context, T t, bool ro) {
    final cs = Theme.of(context).colorScheme;
    final tools = <(NetTool, IconData, String)>[
      (NetTool.select, Icons.ads_click, t('Seç / taşı', 'Select / move')),
      (NetTool.pan, Icons.pan_tool_outlined, t('Kaydır', 'Pan')),
      if (!ro) ...[
        (NetTool.pipe, Icons.timeline, t('Boru çiz', 'Draw pipe')),
        (NetTool.junction, Icons.fiber_manual_record_outlined, t('Birleşim', 'Junction')),
        (NetTool.reservoir, Icons.water, t('Rezervuar', 'Reservoir')),
        (NetTool.tank, Icons.propane_tank_outlined, t('Tank', 'Tank')),
        (NetTool.pnode, Icons.change_history, t('Uç basınç düğümü', 'End-pressure node')),
        (NetTool.pump, Icons.cyclone, t('Pompa ekle', 'Insert pump')),
        (NetTool.valve, Icons.tune, t('Vana ekle', 'Insert valve')),
        (NetTool.split, Icons.call_split, t('Boruyu böl', 'Split pipe')),
        (NetTool.box, Icons.highlight_alt, t('Kutu seçimi', 'Box select')),
        (NetTool.text, Icons.title, t('Metin', 'Text')),
      ],
    ];
    return Material(
      color: cs.surfaceContainer,
      child: SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          children: [
            for (final (tool, icon, label) in tools)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Semantics(
                  selected: ed.tool == tool,
                  child: ed.tool == tool
                      ? IconButton.filled(tooltip: label, icon: Icon(icon), onPressed: () => ed.setTool(tool))
                      : IconButton(tooltip: label, icon: Icon(icon), onPressed: () => ed.setTool(tool)),
                ),
              ),
            if (!ro && ed.hasSelection) ...[
              const VerticalDivider(width: 12, indent: 8, endIndent: 8),
              IconButton(tooltip: t('Kopyala', 'Copy'), icon: const Icon(Icons.copy), onPressed: ed.copySelection),
              IconButton(
                tooltip: t('Sil', 'Delete'),
                icon: const Icon(Icons.delete_outline),
                onPressed: ed.deleteSelection,
              ),
            ],
            if (!ro && ed.clipboard != null)
              IconButton(
                tooltip: t('Yapıştır', 'Paste'),
                icon: const Icon(Icons.content_paste),
                onPressed: () => _pasteAt(NetXform.of(ed.net, _canvas).toWorld(_canvas.center(Offset.zero), ed.isoPlane)),
              ),
          ],
        ),
      ),
    );
  }

  // ---- panel

  Widget _panel(BuildContext context, T t, bool ro) => Column(
    children: [
      SizedBox(height: 56, child: _panelHeader(context, t, phone: false)),
      const Divider(height: 1),
      Expanded(child: _panelBody(context, t, ro)),
    ],
  );

  Widget _panelHeader(BuildContext context, T t, {required bool phone}) {
    final cs = Theme.of(context).colorScheme;
    final r = ed.run;
    final errs = r?.issues.where((i) => i.severity == Severity.error).length ?? 0;
    final warns = r?.issues.where((i) => i.severity == Severity.warning).length ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          if (phone)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Container(
                width: 4,
                height: 28,
                decoration: BoxDecoration(color: cs.outlineVariant, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          Expanded(
            child: SegmentedButton<_Pane>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: _Pane.props, label: Text(t('Özellikler', 'Properties'))),
                ButtonSegment(value: _Pane.tables, label: Text(t('Tablolar', 'Tables'))),
                ButtonSegment(
                  value: _Pane.results,
                  label: Badge(
                    isLabelVisible: errs + warns > 0,
                    offset: const Offset(14, -6),
                    label: Text('${errs > 0 ? errs : warns}'),
                    backgroundColor: errs > 0 ? cs.error : const Color(0xFFB45309),
                    child: Text(t('Sonuçlar', 'Results')),
                  ),
                ),
              ],
              selected: {_pane},
              onSelectionChanged: (s) => setState(() {
                _pane = s.first;
                if (phone && _sheet == 0) _sheet = 1;
              }),
            ),
          ),
          if (phone)
            IconButton(
              tooltip: _sheet == 0 ? t('Paneli aç', 'Open panel') : t('Paneli küçült', 'Collapse panel'),
              icon: Icon(_sheet == 0 ? Icons.expand_less : Icons.expand_more),
              onPressed: () => setState(() => _sheet = _sheet == 0 ? 1 : 0),
            ),
        ],
      ),
    );
  }

  Widget _panelBody(BuildContext context, T t, bool ro) => switch (_pane) {
    _Pane.props => NetPropsPanel(ed: ed, readOnly: ro),
    _Pane.tables => NetInputTables(ed: ed, onLocate: _locate, canEdit: !ro),
    _Pane.results => NetResultsPanel(ed: ed, onLocate: _locate, canEdit: _canEdit),
  };
}

/// Ana sayfa kartı için tek satırlık özet ('' = özet yok): yalnız sayımlar, ayar
/// gerektirmez ([s] imza birliği için).
String networkSummary(T t, Project p, [AppSettings? s]) {
  if (p.ext['network'] is! Map) return '';
  final n = Network.fromExt(p.ext);
  if (n.nodes.isEmpty) return '';
  final pumps = n.links.where((l) => l.isPump).length;
  final valves = n.links.where((l) => l.isValve).length;
  return [
    t('${n.nodes.length} düğüm', '${n.nodes.length} nodes'),
    t('${n.pipeCount} boru', '${n.pipeCount} pipes'),
    if (pumps > 0) t('$pumps pompa', '$pumps pumps'),
    if (valves > 0) t('$valves vana', '$valves valves'),
  ].join(' · ');
}

/// Pompa kütüphanesi: çalışma noktasına göre arama (AG-104…108, #19),
/// tüm pompalar ve "Pompalarım" (kullanıcı düzeyinde, tüm projelerde ortak;
/// tek pompa JSON dosyası olarak içe/dışa aktarılır). Eski projelerin yükünde
/// saklanmış pompalar listelenir ve kütüphaneye taşınabilir.
library;

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/common.dart';
import '../../ui/export.dart';
import '../../ui/unit_field.dart';
import 'pump_core.dart';
import 'pump_data.dart';
import 'pump_doc.dart';
import 'pump_extras.dart';
import 'pump_store.dart';
import 'pump_view.dart';
import 'pump_widgets.dart';

/// Pompa dosyası hatasının iki dilli metni.
String pumpFileErrorText(T t, PumpFileError e) => switch (e) {
      PumpFileError.notJson => t('Dosya JSON değil.', 'The file is not JSON.'),
      PumpFileError.notPump => t('Dosya bir pompa kaydı içermiyor.', 'The file does not contain a pump.'),
      PumpFileError.newerVersion => t('Dosya uygulamanın daha yeni bir sürümüyle yazılmış.',
          'The file was written by a newer version of the app.'),
      PumpFileError.badCurve => t('Pompa eğrisi geçersiz (en az iki farklı debide nokta, negatif değer yok).',
          'The pump curve is invalid (needs points at two or more flows, no negative values).'),
    };

/// Tek pompayı JSON dosyası olarak verir.
Future<void> exportPumpFile(BuildContext context, LibraryPump p) {
  final t = T.of(context);
  final name = t(p.nameTr, p.nameEn);
  return saveText(context, '${safeFileName(name.isEmpty ? t('pompa', 'pump') : name)}.json', encodePumpFile(p),
      mime: 'application/json');
}

/// Dosya seçtirip pompayı kütüphaneye alır; alınan kaydı döndürür (iptal/hata → null).
Future<LibraryPump?> importPumpFile(BuildContext context, PumpLibraryStore lib) async {
  final t = T.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void snack(String m) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));
  try {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['json']);
    if (f == null) return null;
    final text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
    final before = lib.pumps.length;
    final p = await lib.importText(text);
    snack(lib.pumps.length > before
        ? t('"${p.nameTr}" pompalarıma alındı.', '"${p.nameEn}" imported into my pumps.')
        : t('"${p.nameTr}" zaten pompalarımda.', '"${p.nameEn}" is already in my pumps.'));
    return p;
  } on PumpFileException catch (e) {
    snack(pumpFileErrorText(t, e.error));
  } catch (e) {
    snack(t('Dosya okunamadı: $e', 'Could not read the file: $e'));
  }
  return null;
}

/// Kütüphaneden seçim sonucu.
class LibraryChoice {
  const LibraryChoice(this.pump, {this.speedRatio = 1, this.diameterRatio = 1});
  final LibraryPump pump;
  final double speedRatio, diameterRatio;
}

/// Kütüphane sayfasını açar. [pickOnly]: yalnız pompa seçimi (ör. ikinci pompa).
/// [store]: kullanıcı kütüphanesi (null → [PumpLibraryStore.shared]).
Future<LibraryChoice?> openPumpLibrary(
  BuildContext context, {
  required PumpDoc doc,
  required VoidCallback onSave,
  required bool canEdit,
  double? q,
  double? h,
  bool pickOnly = false,
  PumpLibraryStore? store,
  int initialTab = 0,
}) =>
    Navigator.of(context).push<LibraryChoice>(MaterialPageRoute(
      builder: (_) => _LibraryPage(
          doc: doc,
          onSave: onSave,
          canEdit: canEdit,
          q: q,
          h: h,
          pickOnly: pickOnly,
          store: store ?? PumpLibraryStore.shared,
          initialTab: initialTab),
    ));

class _LibraryPage extends StatefulWidget {
  const _LibraryPage({
    required this.doc,
    required this.onSave,
    required this.canEdit,
    required this.store,
    this.q,
    this.h,
    this.pickOnly = false,
    this.initialTab = 0,
  });
  final PumpDoc doc;
  final VoidCallback onSave;
  final bool canEdit, pickOnly;
  final double? q, h;
  final PumpLibraryStore store;
  final int initialTab;

  @override
  State<_LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<_LibraryPage> {
  double? _q, _h;
  double _tol = 0.05;
  bool _asIs = true, _speed = true, _trim = true;
  double _sMin = 0, _sMax = 3600;
  SearchRank _rank = SearchRank.efficiency;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _q = widget.q;
    _h = widget.h;
    widget.store.db.addListener(_changed);
    widget.store.load();
  }

  @override
  void dispose() {
    widget.store.db.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Kullanıcı kütüphanesi.
  List<LibraryPump> get _mine => widget.store.pumps;

  /// Bu projede saklı, kütüphanede olmayan eski pompalar.
  List<LibraryPump> get _legacy => widget.store.notInLibrary(widget.doc.my);

  /// Arama/liste için tüm pompalar: kütüphane + eski proje pompaları + yerleşik.
  List<LibraryPump> get _all => [..._mine, ..._legacy, ...builtinPumps];

  List<SearchHit> _hits() {
    final q = _q, h = _h;
    if (q == null || h == null || q <= 0 || h <= 0) return const [];
    return searchPumps(
      _all,
      PumpSearch(
        q: q,
        h: h,
        tolerance: _tol,
        allowAsIs: _asIs,
        allowSpeed: _speed,
        allowTrim: _trim,
        speedMin: _sMin,
        speedMax: _sMax,
        rank: _rank,
      ),
      rho: widget.doc.rho,
    );
  }

  String _name(T t, LibraryPump p) => t(p.nameTr, p.nameEn);

  bool _inLibrary(LibraryPump p) => widget.store.findSame(withUser(p)) != null;

  void _snack(String m) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _addMine(T t, LibraryPump p) async {
    final had = _inLibrary(p);
    await widget.store.save(p);
    if (!mounted) return;
    setState(() {});
    _snack(had
        ? t('Bu pompa zaten pompalarımda.', 'This pump is already in my pumps.')
        : t('Pompalarıma eklendi (tüm projelerde kullanılabilir).', 'Added to my pumps (available in all projects).'));
  }

  Future<void> _removeMine(T t, LibraryPump p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Pompayı sil', 'Delete pump')),
        content: Text(t(
            '"${p.nameTr}" pompalarımdan silinsin mi? Tüm projelerin kütüphanesinden kalkar; bu pompayı kullanan projelerdeki eğri değişmez.',
            'Delete "${p.nameEn}" from my pumps? It leaves the library of every project; curves already loaded in projects are not changed.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Vazgeç', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Sil', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    await widget.store.remove(p.id);
    if (mounted) setState(() {});
  }

  Future<void> _promote(T t, List<LibraryPump> legacy) async {
    await widget.store.promote(legacy);
    if (!mounted) return;
    setState(() {});
    _snack(t('${legacy.length} pompa kütüphaneye taşındı.', '${legacy.length} pump(s) moved to the library.'));
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final nMine = _mine.length + _legacy.length;
    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab.clamp(0, 2),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.pickOnly ? t('Pompa seç', 'Choose a pump') : t('Pompa kütüphanesi', 'Pump library')),
          bottom: TabBar(tabs: [
            Tab(text: t('Çalışma noktasına göre', 'By duty point')),
            Tab(text: t('Tümü', 'All')),
            Tab(text: t('Pompalarım ($nMine)', 'My pumps ($nMine)')),
          ]),
        ),
        body: TabBarView(children: [
          _search(t),
          _list(t, _all),
          _myTab(t),
        ]),
      ),
    );
  }

  Widget _center(Widget child) => Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: child),
      );

  Widget _search(T t) {
    final hits = _hits();
    final ready = _q != null && _h != null && _q! > 0 && _h! > 0;
    return _center(ListView(padding: const EdgeInsets.all(16), children: [
      PCard(title: t('İstenen çalışma noktası', 'Required duty point'), children: [
        FieldRow([
          UnitField(
              quantity: 'flow',
              si: _q,
              label: t('Debi', 'Flow'),
              min: 0,
              minExclusive: true,
              onChanged: (v) => setState(() => _q = v)),
          UnitField(
              quantity: 'head',
              si: _h,
              label: t('Basma yüksekliği', 'Head'),
              min: 0,
              minExclusive: true,
              onChanged: (v) => setState(() => _h = v)),
        ]),
        gap12,
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilterChip(
              label: Text(searchModeText(t, SearchMode.asIs)),
              selected: _asIs,
              onSelected: (v) => setState(() => _asIs = v)),
          FilterChip(
              label: Text(searchModeText(t, SearchMode.speed)),
              selected: _speed,
              onSelected: (v) => setState(() => _speed = v)),
          FilterChip(
              label: Text(searchModeText(t, SearchMode.trim)),
              selected: _trim,
              onSelected: (v) => setState(() => _trim = v)),
        ]),
        gap12,
        FieldRow([
          NumField(
              value: _tol * 100,
              label: t('Basma toleransı', 'Head tolerance'),
              suffix: '%',
              min: 0,
              max: 50,
              onChanged: (v) => setState(() => _tol = (v ?? 5) / 100)),
          DropdownButtonFormField<SearchRank>(
            initialValue: _rank,
            decoration: InputDecoration(labelText: t('Sıralama', 'Sort by')),
            items: [
              DropdownMenuItem(value: SearchRank.efficiency, child: Text(t('En yüksek verim', 'Best efficiency'))),
              DropdownMenuItem(value: SearchRank.bep, child: Text(t('BEP\'e en yakın', 'Closest to BEP'))),
              DropdownMenuItem(value: SearchRank.power, child: Text(t('En düşük güç', 'Lowest power'))),
            ],
            onChanged: (v) => setState(() => _rank = v ?? SearchRank.efficiency),
          ),
        ]),
        if (_speed) ...[
          gap12,
          FieldRow([
            NumField(
                value: _sMin,
                label: t('En düşük devir', 'Minimum speed'),
                suffix: 'rpm',
                min: 0,
                onChanged: (v) => setState(() => _sMin = v ?? 0)),
            NumField(
                value: _sMax,
                label: t('En yüksek devir', 'Maximum speed'),
                suffix: 'rpm',
                min: 1,
                onChanged: (v) => setState(() => _sMax = v ?? 3600)),
          ]),
        ],
      ]),
      if (!ready)
        NoticeList([
          (t('Aramak için debi ve basma yüksekliği girin.', 'Enter flow and head to search.'), null)
        ])
      else if (hits.isEmpty)
        NoticeList([
          (
            t('Bu noktaya uyan pompa yok. Toleransı artırın, devir/kırpma seçeneklerini açın ya da kendi eğrinizi ekleyin.',
                'No pump fits this duty. Widen the tolerance, allow speed change or trimming, or add your own curve.'),
            false
          )
        ])
      else ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(t('${hits.length} uygun seçenek', '${hits.length} matching options'),
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        for (final h in hits) _hitCard(t, h),
      ],
    ]));
  }

  Widget _hitCard(T t, SearchHit h) {
    final cs = Theme.of(context).colorScheme;
    final s = settingsOf(context);
    final p = h.pump;
    final details = <String>[
      searchModeText(t, h.mode),
      if (h.speedRpm > 0) '${t.n(h.speedRpm, 0)} rpm',
      if (h.diameterM > 0) 'Ø ${fmtSi(t, s, 'diameter', h.diameterM)}',
      if (h.bepRatio != null) t('BEP\'in %${t.n(h.bepRatio! * 100, 0)}\'i', '${t.n(h.bepRatio! * 100, 0)} % of BEP'),
      if (h.shaftPowerW != null) fmtSi(t, s, 'power', h.shaftPowerW!),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name(t, p), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(details.join(' · '), style: TextStyle(color: cs.onSurfaceVariant)),
              if (p.user)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(t('Pompalarım', 'My pumps'),
                      style: TextStyle(color: cs.secondary, fontWeight: FontWeight.w600, fontSize: 12)),
                ),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(h.eta == null ? '–' : '${t.n(h.eta! * 100, 1)} %',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: cs.tertiary,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            Text(t('verim', 'efficiency'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ]),
          const SizedBox(width: 4),
          Column(mainAxisSize: MainAxisSize.min, children: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(LibraryChoice(p,
                  speedRatio: h.state.speedRatio, diameterRatio: h.pump.family.isNotEmpty && h.pump.curve.diameterM > 0
                      ? h.state.effectiveDiameter / h.pump.curve.diameterM
                      : h.state.diameterRatio)),
              child: Text(t('Seç', 'Use')),
            ),
            if (!widget.pickOnly && !_inLibrary(p))
              IconButton(
                tooltip: t('Pompalarıma ekle', 'Add to my pumps'),
                onPressed: () => _addMine(t, p),
                icon: const Icon(Icons.bookmark_add_outlined),
              ),
          ]),
        ]),
      ),
    );
  }

  Widget _pumpCard(T t, LibraryPump p, {List<Widget> extra = const [], bool legacy = false}) {
    final cs = Theme.of(context).colorScheme;
    final s = settingsOf(context);
    return Card(
      child: ListTile(
        minVerticalPadding: 12,
        title: Text(_name(t, p), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text([
          if (legacy) t('Bu projede kayıtlı', 'Saved in this project'),
          if (p.series.isNotEmpty && p.series != 'Pompalarım') p.series,
          if (p.curve.speedRpm > 0) '${t.n(p.curve.speedRpm, 0)} rpm',
          if (p.curve.diameterM > 0) 'Ø ${fmtSi(t, s, 'diameter', p.curve.diameterM)}',
          if (p.curve.bepQ != null)
            'BEP ${fmtSi(t, s, 'flow', p.curve.bepQ!)} · ${fmtSi(t, s, 'head', p.curve.headAt(p.curve.bepQ!))}',
        ].join(' · ')),
        subtitleTextStyle: TextStyle(color: legacy ? cs.secondary : cs.onSurfaceVariant),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          ...extra,
          FilledButton.tonal(
            onPressed: () => Navigator.of(context).pop(LibraryChoice(p)),
            child: Text(t('Seç', 'Use')),
          ),
        ]),
      ),
    );
  }

  Widget _list(T t, List<LibraryPump> list) {
    final f = _filter.trim().toLowerCase();
    final shown = f.isEmpty
        ? list
        : list.where((p) => '${p.nameTr} ${p.nameEn} ${p.series}'.toLowerCase().contains(f)).toList();
    return _center(ListView(padding: const EdgeInsets.all(16), children: [
      TextField(
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), labelText: t('Ada göre ara', 'Search by name')),
        onChanged: (v) => setState(() => _filter = v),
      ),
      gap12,
      if (shown.isEmpty) NoticeList([(t('Eşleşen pompa yok.', 'No matching pumps.'), null)]),
      for (final p in shown)
        _pumpCard(t, p, extra: [
          if (!widget.pickOnly && !_inLibrary(p))
            IconButton(
              tooltip: t('Pompalarıma ekle', 'Add to my pumps'),
              onPressed: () => _addMine(t, p),
              icon: const Icon(Icons.bookmark_add_outlined),
            ),
        ]),
    ]));
  }

  Widget _myTab(T t) {
    final cs = Theme.of(context).colorScheme;
    final mine = _mine, legacy = _legacy;
    return _center(ListView(padding: const EdgeInsets.all(16), children: [
      Text(
          t('Pompalarım cihazdaki tüm projelerde ortaktır. Tek pompayı JSON dosyası olarak verip başka bir cihazda içe aktarabilirsiniz.',
              'My pumps are shared by all projects on this device. Export a single pump as a JSON file and import it on another device.'),
          style: TextStyle(color: cs.onSurfaceVariant)),
      gap12,
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          onPressed: () async {
            await importPumpFile(context, widget.store);
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.file_open_outlined),
          label: Text(t('Dosyadan içe aktar', 'Import from file')),
        ),
      ]),
      gap12,
      if (mine.isEmpty && legacy.isEmpty)
        NoticeList([
          (
            t('Henüz kayıtlı pompa yok. Pompa sekmesinde eğrinizi girip "Pompalarıma ekle"ye dokunun, arama sonuçlarından ekleyin ya da dosyadan içe aktarın.',
                'No saved pumps yet. Enter a curve on the Pump tab and tap "Add to my pumps", add one from the search results, or import a file.'),
            null
          )
        ]),
      for (final p in mine)
        _pumpCard(t, p, extra: [
          IconButton(
            tooltip: t('Dosya olarak ver', 'Export as file'),
            onPressed: () => exportPumpFile(context, p),
            icon: const Icon(Icons.ios_share),
          ),
          IconButton(
            tooltip: t('Pompalarımdan sil', 'Delete from my pumps'),
            onPressed: () => _removeMine(t, p),
            icon: Icon(Icons.delete_outline, color: cs.error),
          ),
        ]),
      if (legacy.isNotEmpty) ...[
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: Text(t('Bu projede saklı pompalar (eski kayıt)', 'Pumps saved in this project (older format)'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          TextButton.icon(
            onPressed: () => _promote(t, legacy),
            icon: const Icon(Icons.drive_file_move_outline),
            label: Text(t('Tümünü taşı', 'Move all')),
          ),
        ]),
        Text(
            t('Bu pompalar yalnız bu projenin içinde. Kütüphaneye taşıyınca tüm projelerde kullanılabilir.',
                'These pumps live only in this project. Move them to the library to use them in every project.'),
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
        gap12,
        for (final p in legacy)
          _pumpCard(t, p, legacy: true, extra: [
            IconButton(
              tooltip: t('Kütüphaneye taşı', 'Move to library'),
              onPressed: () => _promote(t, [p]),
              icon: const Icon(Icons.drive_file_move_outline),
            ),
          ]),
      ],
    ]));
  }
}

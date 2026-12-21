/// Kayıtlara ortak parçalar: başlıkta ad düzenleme, post-it not, boş yeni kaydı
/// çıkışta silen koruma ve çöp kutusu sayfası.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/model.dart';
import '../data/store.dart';
import '../modules/registry.dart';
import 'common.dart';

// ---------------------------------------------------------------- post-it renkleri

/// Not kağıdı rengi ve üstündeki yazı rengi.
({Color paper, Color ink, Color edge}) notePalette(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return dark
      ? (paper: const Color(0xFF4A4216), ink: const Color(0xFFFFF4C2), edge: const Color(0xFF6B5F1F))
      : (paper: const Color(0xFFFFF3B0), ink: const Color(0xFF3D3300), edge: const Color(0xFFE9D77A));
}

// ---------------------------------------------------------------- başlıkta ad

/// Üst çubuk başlığı: kaydın adı; dokununca yerinde düzenlenir. Enter veya başka
/// yere dokunmak kaydeder, Esc vazgeçer. Boş ad kabul edilmez.
class ProjectTitle extends StatefulWidget {
  const ProjectTitle(this.project, {super.key, this.fallback = '', this.onChanged});
  final Project project;

  /// Ad boşken gösterilen yazı.
  final String fallback;

  /// Verilirse kaydı [Store.touch] yerine bu çağrı işaretler (ör. geri alma yığını olan sayfa).
  final VoidCallback? onChanged;

  @override
  State<ProjectTitle> createState() => _ProjectTitleState();
}

class _ProjectTitleState extends State<ProjectTitle> {
  final _c = TextEditingController();
  final _focus = FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) _commit();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    _c
      ..text = widget.project.name
      ..selection = TextSelection(baseOffset: 0, extentOffset: widget.project.name.length);
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _commit() {
    final p = widget.project;
    final v = _c.text.trim();
    setState(() => _editing = false);
    if (v.isEmpty || v == p.name) return;
    p.name = v;
    final cb = widget.onChanged;
    cb == null ? StoreScope.read(context).touch(p) : cb();
  }

  void _cancel() => setState(() => _editing = false);

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final p = widget.project;
    final canEdit = store.canEdit(p);
    final style = DefaultTextStyle.of(context).style;
    final name = p.name.trim().isEmpty ? widget.fallback : p.name;

    if (_editing) {
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
        child: TextField(
          controller: _c,
          focusNode: _focus,
          style: style,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          maxLength: 200,
          decoration: InputDecoration(
            isDense: true,
            counterText: '',
            hintText: widget.fallback,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            border: const UnderlineInputBorder(),
          ),
          onSubmitted: (_) => _commit(),
        ),
      );
    }
    final text = Text(name, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (!canEdit) return text;
    return Tooltip(
      message: t('Adı düzenle', 'Edit name'),
      child: InkWell(
        onTap: _start,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: text),
            const SizedBox(width: 6),
            Icon(Icons.edit_outlined, size: 18, color: cs.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- not

/// Üst çubukta not düğmesi: not varsa sarı nokta; dokununca post-it açılır.
class ProjectNoteButton extends StatelessWidget {
  const ProjectNoteButton(this.project, {super.key, this.onChanged});
  final Project project;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    StoreScope.of(context); // not değişince yeniden çiz
    final has = project.notes.trim().isNotEmpty;
    final light = Theme.of(context).brightness == Brightness.light;
    return IconButton(
      tooltip: has ? t('Not', 'Note') : t('Not ekle', 'Add a note'),
      onPressed: () => showProjectNote(context, project, onChanged: onChanged),
      icon: Icon(has ? Icons.sticky_note_2 : Icons.sticky_note_2_outlined,
          color: has ? (light ? const Color(0xFFB08A00) : const Color(0xFFF2D35B)) : null),
    );
  }
}

// ---------------------------------------------------------------- notta konum

/// Notta tek başına duran `lat,long,alt` satırı (yükseklik boş olabilir).
final _locLine = RegExp(r'^[ \t]*(-?\d{1,2}(?:\.\d+)?),[ \t]*(-?\d{1,3}(?:\.\d+)?),[ \t]*(-?\d+(?:\.\d+)?)?[ \t]*$', multiLine: true);

/// Nottaki konum satırları.
List<({double lat, double lon, String text})> noteLocations(String note) => [
      for (final m in _locLine.allMatches(note))
        if (double.parse(m[1]!).abs() <= 90 && double.parse(m[2]!).abs() <= 180)
          (lat: double.parse(m[1]!), lon: double.parse(m[2]!), text: m[0]!.trim()),
    ];

/// Bu noktaya yol tarifi (tarayıcıda harita; telefonda harita uygulaması açılabilir).
Uri directionsUri(double lat, double lon) =>
    Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lon');

/// Cihazın şu anki konumu `lat,long,alt` biçiminde; yükseklik alınamazsa son alan boş.
/// Hata olursa kullanıcıya gösterilecek metinle [StateError] atar.
Future<String> currentLocationLine(T t) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw StateError(t('Konum servisi kapalı.', 'Location services are off.'));
  }
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
    throw StateError(t('Konum izni verilmedi.', 'Location permission was not given.'));
  }
  final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 30)));
  // Tarayıcı ve bazı cihazlar yüksekliği bilmezse 0 ve doğruluğu 0 verir: o zaman boş bırak.
  final hasAlt = pos.altitude != 0 || pos.altitudeAccuracy > 0;
  final alt = hasAlt ? pos.altitude.toStringAsFixed(1) : '';
  return '${pos.latitude.toStringAsFixed(6)},${pos.longitude.toStringAsFixed(6)},$alt';
}

/// Post-it görünümlü not düzenleyici. Yazdıkça kaydeder. "Konumumu ekle" şu anki
/// konumu notun altına ekler; nottaki konum satırları yol tarifi bağlantısı olur.
Future<void> showProjectNote(BuildContext context, Project p, {VoidCallback? onChanged}) {
  final store = StoreScope.read(context);
  final canEdit = store.canEdit(p);
  final t = T.of(context);
  final c = TextEditingController(text: p.notes);
  Timer? save;
  void flush() {
    save?.cancel();
    if (!canEdit || c.text == p.notes) return;
    p.notes = c.text;
    onChanged == null ? store.touch(p) : onChanged();
  }

  var locating = false;
  String? locError;

  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final pal = notePalette(ctx);
      return StatefulBuilder(builder: (ctx, setState) {
        final locs = noteLocations(c.text);

        Future<void> addLocation() async {
          setState(() {
            locating = true;
            locError = null;
          });
          try {
            final line = await currentLocationLine(t);
            final body = c.text.trimRight();
            c.text = body.isEmpty ? line : '$body\n$line';
            c.selection = TextSelection.collapsed(offset: c.text.length);
            flush();
          } on StateError catch (e) {
            locError = e.message;
          } catch (_) {
            locError = t('Konum alınamadı.', 'Could not get the location.');
          }
          if (ctx.mounted) setState(() => locating = false);
        }

        return Dialog(
          backgroundColor: pal.paper,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: BorderSide(color: pal.edge)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(Icons.sticky_note_2, color: pal.ink, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700, fontSize: 16))),
                  IconButton(
                      tooltip: t('Kapat', 'Close'),
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(Icons.close, color: pal.ink)),
                ]),
                TextField(
                  controller: c,
                  autofocus: canEdit && p.notes.isEmpty,
                  readOnly: !canEdit,
                  minLines: 6,
                  maxLines: 14,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(color: pal.ink, fontSize: 16, height: 1.45),
                  cursorColor: pal.ink,
                  decoration: InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    hintText: t('Bu hesapla ilgili not: müşteri, varsayımlar, yapılacaklar…',
                        'A note on this calculation: client, assumptions, to-dos…'),
                    hintStyle: TextStyle(color: pal.ink.withValues(alpha: 0.55)),
                  ),
                  onChanged: (_) {
                    setState(() {}); // konum bağlantıları güncellensin
                    save?.cancel();
                    save = Timer(const Duration(milliseconds: 400), flush);
                  },
                ),
                for (final l in locs)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                      message: t('Tarayıcıda yol tarifi', 'Directions in the browser'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => launchUrl(directionsUri(l.lat, l.lon), mode: LaunchMode.externalApplication),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.directions, size: 18, color: pal.ink),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(l.text,
                                  style: TextStyle(
                                      color: pal.ink,
                                      fontSize: 14.5,
                                      decoration: TextDecoration.underline,
                                      decorationColor: pal.ink,
                                      fontFeatures: const [FontFeature.tabularFigures()])),
                            ),
                            const SizedBox(width: 6),
                            Text(t('Yol tarifi', 'Directions'),
                                style: TextStyle(color: pal.ink, fontSize: 13, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                if (locError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(children: [
                      Icon(Icons.error_outline, size: 16, color: pal.ink),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(locError!,
                              style: TextStyle(color: pal.ink, fontSize: 13.5, fontWeight: FontWeight.w600))),
                    ]),
                  ),
                if (canEdit)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      TextButton.icon(
                        onPressed: locating ? null : addLocation,
                        style: TextButton.styleFrom(foregroundColor: pal.ink),
                        icon: locating
                            ? SizedBox(
                                width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: pal.ink))
                            : const Icon(Icons.my_location),
                        label: Text(locating ? t('Konum alınıyor…', 'Getting location…') : t('Konumumu ekle', 'Add my location')),
                      ),
                      TextButton(
                        onPressed: c.text.isEmpty && p.notes.isEmpty
                            ? null
                            : () {
                                c.clear();
                                flush();
                                Navigator.pop(ctx);
                              },
                        style: TextButton.styleFrom(foregroundColor: pal.ink),
                        child: Text(t('Notu sil', 'Delete note')),
                      ),
                    ]),
                  ),
              ]),
            ),
          ),
        );
      });
    },
  ).whenComplete(() {
    flush();
    c.dispose();
  });
}

// ---------------------------------------------------------------- boş yeni kayıt

/// Projeli sayfayı sarar: "Yeni" ile açılan kayıt hiç değişmeden kapanırsa silinir.
/// Alt sayfaların dispose'u (bekleyen kaydı yazar) bundan önce çalışır.
class ProjectGuard extends StatefulWidget {
  const ProjectGuard({super.key, required this.projectId, required this.child});
  final String projectId;
  final Widget child;

  @override
  State<ProjectGuard> createState() => _ProjectGuardState();
}

class _ProjectGuardState extends State<ProjectGuard> {
  Store? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.read(context);
  }

  @override
  void dispose() {
    final store = _store, id = widget.projectId;
    if (store != null && store.isFresh(id)) scheduleMicrotask(() => store.discardIfUntouched(id));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ---------------------------------------------------------------- çöp kutusu

class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final list = store.trashedProjects;
    return Scaffold(
      appBar: AppBar(
        title: Text(t('Çöp kutusu', 'Trash')),
        actions: [
          if (list.isNotEmpty && store.canCreate)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(t('Çöp kutusu boşaltılsın mı?', 'Empty the trash?')),
                    content: Text(t('${list.length} kayıt kalıcı olarak silinir. Bu geri alınamaz.',
                        '${list.length} calculations are deleted for good. This cannot be undone.')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Vazgeç', 'Cancel'))),
                      FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(t('Kalıcı sil', 'Delete for good'))),
                    ],
                  ),
                );
                if (ok == true) store.emptyTrash();
              },
              child: Text(t('Boşalt', 'Empty')),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 32), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Text(
                    t('Silinen kayıtlar ${Store.trashDays} gün burada kalır, sonra kendiliğinden silinir.',
                        'Deleted calculations stay here for ${Store.trashDays} days, then they are removed.'),
                    style: TextStyle(color: cs.onSurfaceVariant, height: 1.4)),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(children: [
                    Icon(Icons.delete_outline, size: 48, color: cs.outline),
                    const SizedBox(height: 12),
                    Text(t('Çöp kutusu boş', 'The trash is empty'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  ]),
                ),
              for (final p in list) _TrashRow(p),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TrashRow extends StatelessWidget {
  const _TrashRow(this.p);
  final Project p;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final m = moduleById(p.module);
    final canEdit = store.canEdit(p);
    final date = DateFormat('d MMM HH:mm', t.isTr ? 'tr' : 'en').format(DateTime.fromMillisecondsSinceEpoch(p.updatedAt));
    final left = store.trashDaysLeft(p);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(children: [
          Icon(m.icon, color: m.accent(cs)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name.isEmpty ? m.title(t) : p.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                  '${m.title(t)} · ${t('silindi', 'deleted')} $date · ${t('$left gün kaldı', '$left days left')}',
                  maxLines: 2,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            ]),
          ),
          if (canEdit) ...[
            TextButton.icon(
              onPressed: () {
                store.restore(p);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(
                      persist: false,
                      content: Text('“${p.name}” ${t('geri yüklendi', 'restored')}')));
              },
              icon: const Icon(Icons.restore),
              label: Text(t('Geri yükle', 'Restore')),
            ),
            IconButton(
              tooltip: t('Kalıcı sil', 'Delete for good'),
              icon: const Icon(Icons.delete_forever_outlined),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(t('Kalıcı olarak silinsin mi?', 'Delete for good?')),
                    content: Text(t('“${p.name}” geri getirilemez.', '“${p.name}” cannot be brought back.')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Vazgeç', 'Cancel'))),
                      FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(t('Kalıcı sil', 'Delete for good'))),
                    ],
                  ),
                );
                if (ok == true) store.purge(p);
              },
            ),
          ],
        ]),
      ),
    );
  }
}

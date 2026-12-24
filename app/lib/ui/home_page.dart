import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../data/store.dart';
import '../modules/registry.dart';
import 'common.dart';
import 'module_scaffold.dart';
import 'logo.dart';
import 'pill_nav.dart';
import 'project_widgets.dart';
import 'sheets.dart';
import 'routes.dart';

/// Projeyi modülüne göre açar ve "son kullanılan"lara ekler.
void openProject(BuildContext context, Project p) {
  final m = moduleById(p.module);
  StoreScope.read(context).rememberModule(m.id);
  pushPage(context, projectRoute(m.id, p.id));
}

/// Projesiz aracı açar.
void openTool(BuildContext context, ModuleDef m) {
  StoreScope.read(context).rememberModule(m.id);
  pushPage(context, toolRoute(m.id));
}

/// [m] modülünde yeni proje oluşturup açar.
void newProject(BuildContext context, ModuleDef m) {
  final store = StoreScope.read(context);
  final t = T.of(context);
  final n = store.visibleProjects.where((p) => moduleById(p.module).id == m.id).length + 1;
  final base = m.id == 'friction' ? t('Hat', 'Line') : m.title(t);
  final p = store.create('$base $n', module: m.id);
  store.markFresh(p); // hiçbir şey değişmeden çıkılırsa kayıt silinir
  openProject(context, p);
}

/// Aramada büyük/küçük harf ve Türkçe I/İ farkını yok sayar.
String _fold(String s) => s
    .replaceAll('İ', 'i')
    .replaceAll('I', 'ı')
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('ş', 's')
    .replaceAll('ğ', 'g')
    .replaceAll('ü', 'u')
    .replaceAll('ö', 'o')
    .replaceAll('ç', 'c');

/// Örnek sistemden proje oluşturup açar.
void openSample(BuildContext context, SampleDef s) {
  final store = StoreScope.read(context);
  final t = T.of(context);
  final p = store.create(s.title(t), module: s.module);
  s.apply(p, isTr: t.isTr);
  p.module = s.module;
  store.touch(p);
  openProject(context, p);
}

/// Son kullanılanlar önde olacak şekilde sıralar.
List<ModuleDef> _byRecent(List<ModuleDef> list, List<String> recent) {
  int rank(ModuleDef m) {
    final i = recent.indexOf(m.id);
    return i < 0 ? 1000 + list.indexOf(m) : i;
  }

  return [...list]..sort((a, b) => rank(a).compareTo(rank(b)));
}

/// Modül seçici (Yeni). Son kullanılan modüller önde.
Future<void> showModulePicker(BuildContext context) async {
  final store = StoreScope.read(context);
  final t = T.of(context);
  final list = _byRecent(projectModules, store.recentModules);
  final m = await showModalBottomSheet<ModuleDef>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(t('Yeni hesap', 'New calculation'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          ),
          Flexible(
            child: LayoutBuilder(builder: (ctx, c) {
              final cols = c.maxWidth >= 700 ? 2 : 1;
              return GridView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 84),
                itemCount: list.length,
                itemBuilder: (ctx, i) => _ModuleTile(m: list[i], onTap: () => Navigator.pop(ctx, list[i])),
              );
            }),
          ),
        ]),
      ),
    ),
  );
  if (m != null && context.mounted) newProject(context, m);
}

/// Modül renk rozeti.
class ModuleBadge extends StatelessWidget {
  final ModuleDef m;
  final double size;
  const ModuleBadge(this.m, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = m.accent(cs);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: cs.brightness == Brightness.dark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(size * 0.27),
      ),
      child: Icon(m.icon, color: c, size: size * 0.55),
    );
  }
}

class _ModuleTile extends StatelessWidget {
  final ModuleDef m;
  final VoidCallback onTap;
  const _ModuleTile({required this.m, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            ModuleBadge(m),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.title(t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(m.desc(t),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant, height: 1.25)),
                  ]),
            ),
            Icon(Icons.chevron_right, color: cs.outline),
          ]),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0; // 0 projeler, 1 araçlar (dar ekran)
  String? _filter; // modül kimliği
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;

    final (IconData syncIcon, String syncTip) = switch (store.syncState) {
      SyncState.syncing => (Icons.sync, t('Senkronize ediliyor', 'Syncing')),
      SyncState.offline => (
          Icons.cloud_off_outlined,
          t('Çevrimdışı — değişiklikler cihazda, bağlanınca gönderilecek',
              'Offline — changes are kept on device and sent when online')
        ),
      SyncState.error => (Icons.sync_problem, t('Senkron hatası', 'Sync error')),
      SyncState.idle => store.dirtyCount > 0
          ? (Icons.cloud_upload_outlined, t('Gönderilmeyi bekleyen değişiklik var', 'Changes pending upload'))
          : (Icons.cloud_done_outlined, t('Senkron', 'Synced')),
    };

    return LayoutBuilder(builder: (context, c) {
      final wide = sizeClassOf(c.maxWidth) == SizeClass.wide;
      return Scaffold(
        appBar: AppBar(
          title: const WalcLogo(height: 34),
          actions: [
            if (store.loggedIn)
              IconButton(
                  tooltip: syncTip,
                  onPressed: store.sync,
                  icon: Badge(
                      isLabelVisible: store.dirtyCount > 0,
                      label: Text('${store.dirtyCount}'),
                      child: Icon(syncIcon, color: store.syncState == SyncState.error ? cs.error : null))),
            if (store.trashedProjects.isNotEmpty)
              IconButton(
                  tooltip: t('Çöp kutusu', 'Trash'),
                  onPressed: () => pushPage(context, trashRoute),
                  icon: Badge(
                      label: Text('${store.trashedProjects.length}'),
                      child: const Icon(Icons.delete_outline))),
            IconButton(
                tooltip: t('Ayarlar', 'Settings'),
                onPressed: () =>
                    pushPage(context, settingsRoute),
                icon: const Icon(Icons.tune)),
            IconButton(
                tooltip: t('Hesap ve çalışma alanları', 'Account & workspaces'),
                onPressed: () =>
                    pushPage(context, accountRoute),
                icon: Icon(store.loggedIn ? Icons.account_circle : Icons.account_circle_outlined)),
            const SizedBox(width: 4),
          ],
        ),
        extendBody: !wide, // içerik yüzen sekme çubuğunun altından kayar
        floatingActionButton: wide && store.canCreate
            ? FloatingActionButton.extended(
                onPressed: () => showModulePicker(context),
                icon: const Icon(Icons.add),
                label: Text(t('Yeni', 'New')))
            : null,
        bottomNavigationBar: wide
            ? null
            : PillNav(
                index: _tab,
                onTap: (i) => setState(() => _tab = i),
                items: [
                  (icon: Icons.folder_outlined, selected: Icons.folder, label: t('Projeler', 'Projects')),
                  (icon: Icons.handyman_outlined, selected: Icons.handyman, label: t('Araçlar', 'Tools')),
                ],
                action: store.canCreate
                    ? (
                        icon: Icons.add,
                        label: t('Yeni hesap', 'New calculation'),
                        onTap: () => showModulePicker(context)
                      )
                    : null,
              ),
        body: SafeArea(
          bottom: wide,
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(width: 320, child: _ToolsPanel(compact: true)),
                  VerticalDivider(width: 1, color: cs.outlineVariant),
                  Expanded(child: _projects(context, store)),
                ])
              : (_tab == 0 ? _projects(context, store) : const _ToolsPanel(compact: false)),
        ),
      );
    });
  }

  Widget _projects(BuildContext context, Store store) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final all = store.visibleProjects;
    final present = <String>{for (final p in all) moduleById(p.module).id};
    final filter = present.contains(_filter) ? _filter : null;
    final byModule = filter == null ? all : [for (final p in all) if (moduleById(p.module).id == filter) p];
    final words = _fold(_query.trim()).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final projects = words.isEmpty
        ? byModule
        : [
            for (final p in byModule)
              if (words.every(_fold('${p.name} ${p.notes} ${moduleById(p.module).title(t)}').contains)) p
          ];

    Widget chip({required String label, required bool selected, required VoidCallback onTap, IconData? icon}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: ChoiceChip(
            avatar: icon == null ? null : Icon(icon, size: 18, color: selected ? cs.onPrimary : cs.onSurfaceVariant),
            label: Text(label),
            selected: selected,
            onSelected: (_) => onTap(),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (all.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: SearchBar(
            controller: _search,
            hintText: t('Kayıtlarda ara: ad, not, hesap türü', 'Search calculations: name, note, type'),
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
            constraints: const BoxConstraints(minHeight: 48, maxHeight: 48),
            trailing: [
              if (_query.isNotEmpty)
                IconButton(
                    tooltip: t('Aramayı temizle', 'Clear search'),
                    onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                        }),
                    icon: const Icon(Icons.close)),
            ],
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
      if (store.loggedIn)
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: [
              for (final (id, name, icon) in [
                ('local', t('Bu cihaz', 'This device'), Icons.smartphone),
                for (final w in store.workspaces) (w.id, w.name, Icons.groups_outlined),
              ])
                chip(label: name, icon: icon, selected: id == store.currentWs, onTap: () => store.setWorkspace(id)),
            ],
          ),
        ),
      if (present.length > 1)
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: [
              chip(label: t('Tümü', 'All'), selected: filter == null, onTap: () => setState(() => _filter = null)),
              for (final m in projectModules)
                if (present.contains(m.id))
                  chip(
                      label: m.title(t),
                      icon: m.icon,
                      selected: filter == m.id,
                      onTap: () => setState(() => _filter = m.id)),
            ],
          ),
        ),
      Expanded(
        child: projects.isEmpty && words.isNotEmpty
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(t('“${_query.trim()}” ile eşleşen kayıt yok.', 'No calculation matches “${_query.trim()}”.'),
                    textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 15)),
              )
            : projects.isEmpty
            ? _EmptyHome(canCreate: store.canCreate)
            : LayoutBuilder(builder: (context, c) {
                final cols = (c.maxWidth / 380).floor().clamp(1, 4);
                return GridView.builder(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, math.max(96, MediaQuery.paddingOf(context).bottom + 24)),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 128),
                  itemCount: projects.length,
                  itemBuilder: (context, i) =>
                      _ProjectCard(p: projects[i], onOpen: () => openProject(context, projects[i])),
                );
              }),
      ),
    ]);
  }
}

/// Araçlar + örnekler (+ geniş ekranda yeni hesap kısayolları).
class _ToolsPanel extends StatelessWidget {
  final bool compact; // geniş ekran yan paneli
  const _ToolsPanel({required this.compact});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final tools = _byRecent(toolModules, store.recentModules);

    Widget row({required Widget leading, required String title, String? sub, required VoidCallback onTap}) =>
        ListTile(
          minTileHeight: 60,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          leading: leading,
          title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          subtitle: sub == null ? null : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: Icon(Icons.chevron_right, color: cs.outline),
          onTap: onTap,
        );

    Widget head(String s) =>
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SectionTitle(s));

    return ListView(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24), children: [
      if (compact && store.canCreate) ...[
        head(t('Yeni hesap', 'New calculation')),
        for (final m in _byRecent(projectModules, store.recentModules))
          row(
              leading: ModuleBadge(m, size: 40),
              title: m.title(t),
              sub: m.desc(t),
              onTap: () => newProject(context, m)),
      ],
      head(t('Araçlar', 'Tools')),
      for (final m in tools)
        row(
            leading: ModuleBadge(m, size: 40),
            title: m.title(t),
            sub: compact ? null : m.desc(t),
            onTap: () => openTool(context, m)),
      row(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(11)),
            child: Icon(Icons.tune, color: cs.onSurfaceVariant, size: 22),
          ),
          title: t('Ayarlar', 'Settings'),
          sub: compact
              ? null
              : t('Birimler, ondalıklar, basınç referansı, rapor', 'Units, decimals, pressure reference, report'),
          onTap: () => pushPage(context, settingsRoute)),
      row(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(11)),
            child: Icon(Icons.help_outline, color: cs.onSurfaceVariant, size: 22),
          ),
          title: t('Yardım ve doğrulama', 'Help and validation'),
          sub: compact
              ? null
              : t('Modül kılavuzları, hesapların neye karşı denendiği', 'Module guides, what the calculations are checked against'),
          onTap: () => pushPage(context, helpRoute)),
      row(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(11)),
            child: Icon(Icons.info_outline, color: cs.onSurfaceVariant, size: 22),
          ),
          title: t('Hakkında', 'About'),
          sub: compact ? null : t('Sürüm, kaynak kodu, lisans, destek ol', 'Version, source code, license, support'),
          onTap: () => pushPage(context, aboutRoute)),
      row(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(11)),
            child: Icon(Icons.delete_outline, color: cs.onSurfaceVariant, size: 22),
          ),
          title: t('Çöp kutusu', 'Trash'),
          sub: compact
              ? null
              : t('Silinen kayıtlar ${Store.trashDays} gün geri yüklenebilir', 'Deleted calculations can be restored for ${Store.trashDays} days'),
          onTap: () => pushPage(context, trashRoute)),
      if (samples.isNotEmpty && store.canCreate) ...[
        head(t('Örnekler', 'Examples')),
        for (final s in samples)
          row(
              leading: ModuleBadge(moduleById(s.module), size: 40),
              title: s.title(t),
              sub: s.desc(t),
              onTap: () => openSample(context, s)),
      ],
    ]);
  }
}

class _EmptyHome extends StatelessWidget {
  final bool canCreate;
  const _EmptyHome({required this.canCreate});
  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final store = StoreScope.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(padding: EdgeInsets.fromLTRB(16, 24, 16, math.max(96, MediaQuery.paddingOf(context).bottom + 24)), children: [
          Text(t('Henüz hesap yok', 'No calculations yet'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
              t('Bir hesap türü seçin; girdikçe sonuçlar hemen güncellenir. İnternet gerekmez.',
                  'Pick a calculation type; results update as you type. No internet needed.'),
              style: TextStyle(color: cs.onSurfaceVariant, height: 1.4, fontSize: 15)),
          const SizedBox(height: 20),
          if (canCreate)
            for (final m in _byRecent(projectModules, store.recentModules))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(height: 84, child: _ModuleTile(m: m, onTap: () => newProject(context, m))),
              )
          else
            Text(
                t('Bu çalışma alanında yalnızca görüntüleme yetkiniz var.',
                    'You have view-only access in this workspace.'),
                style: TextStyle(color: cs.onSurfaceVariant)),
          if (canCreate && samples.isNotEmpty) ...[
            SectionTitle(t('Örnekle başla', 'Start from an example')),
            for (final s in samples)
              ListTile(
                minTileHeight: 56,
                leading: Icon(moduleById(s.module).icon, color: moduleById(s.module).accent(cs)),
                title: Text(s.title(t)),
                subtitle: Text(s.desc(t)),
                onTap: () => openSample(context, s),
              ),
          ],
        ]),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  final Project p;
  final VoidCallback onOpen;
  const _ProjectCard({required this.p, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final m = moduleById(p.module);
    var summary = '';
    try {
      summary = m.summary?.call(t, p, store.settings) ?? '';
    } catch (_) {
      summary = ''; // modül özeti hatalı veriyle ana sayfayı çökertmesin
    }
    final canEdit = store.canEdit(p);
    final date =
        DateFormat('d MMM HH:mm', t.isTr ? 'tr' : 'en').format(DateTime.fromMillisecondsSinceEpoch(p.updatedAt));
    final cloud =
        p.workspaceId == 'local' ? null : (p.dirty ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ModuleBadge(m, size: 36),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.2)),
                // not: başlığın hemen altında, silik, tek satır; ayrı satır açmaz
                if (p.notes.trim().isNotEmpty)
                  Text(p.notes.trim().replaceAll(RegExp(r'\s*\n\s*'), ' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.25)),
              ])),
              if (cloud != null)
                Icon(cloud,
                    size: 18,
                    color: cs.onSurfaceVariant,
                    semanticLabel: p.dirty ? t('Gönderilecek', 'Pending upload') : t('Senkron', 'Synced')),
              PopupMenuButton<String>(
                tooltip: t('Seçenekler', 'Options'),
                onSelected: (v) => _menu(context, v),
                itemBuilder: (_) => [
                  if (canEdit) PopupMenuItem(value: 'rename', child: Text(t('Yeniden adlandır', 'Rename'))),
                  PopupMenuItem(
                      value: 'note',
                      child: Text(p.notes.trim().isEmpty ? t('Not ekle', 'Add a note') : t('Notu aç', 'Open note'))),
                  if (store.canCreate) PopupMenuItem(value: 'dup', child: Text(t('Çoğalt', 'Duplicate'))),
                  if (canEdit && store.workspaces.any((w) => w.canEdit))
                    PopupMenuItem(value: 'move', child: Text(t('Çalışma alanına taşı', 'Move to workspace'))),
                  if (canEdit) PopupMenuItem(value: 'del', child: Text(t('Sil', 'Delete'))),
                ],
              ),
            ]),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(summary.isEmpty ? m.desc(t) : summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: summary.isEmpty ? FontWeight.w400 : FontWeight.w700,
                      color: summary.isEmpty ? cs.onSurfaceVariant : cs.onSurface)),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text('${m.title(t)} · $date',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, String v) async {
    final t = T.of(context);
    final store = StoreScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    switch (v) {
      case 'rename':
        final name =
            await promptText(context, title: t('Proje adı', 'Project name'), initial: p.name, label: t('Ad', 'Name'));
        if (name != null && name.isNotEmpty) {
          p.name = name;
          store.touch(p);
        }
      case 'note':
        await showProjectNote(context, p);
      case 'dup':
        store.duplicate(p, t('(kopya)', '(copy)'));
      case 'move':
        final targets = [
          if (p.workspaceId != 'local') ('local', t('Bu cihaz', 'This device')),
          for (final w in store.workspaces)
            if (w.canEdit && w.id != p.workspaceId) (w.id, w.name),
        ];
        final id = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(t('Çalışma alanına taşı', 'Move to workspace')),
            children: [
              for (final (id, name) in targets)
                SimpleDialogOption(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    onPressed: () => Navigator.pop(ctx, id),
                    child: Text(name, style: const TextStyle(fontSize: 16))),
            ],
          ),
        );
        if (id != null) store.move(p, id);
      case 'del':
        store.remove(p);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            persist: false,
            duration: const Duration(seconds: 6),
            content: Text('“${p.name}” ${t('çöp kutusuna taşındı', 'moved to the trash')}'),
            action: SnackBarAction(label: t('Geri al', 'Undo'), onPressed: () => store.restore(p)),
          ));
    }
  }
}

/// Veritabanı seçicileri: akışkan, boru (malzeme + ölçü), bağlantı elemanı ve
/// bağlantı listesi düzenleyici. Telefonda alt sayfa, ≥ 700 px'te pencere.
///
/// Ayrıca kullanıcı kaydı formları (`showFluidForm`, `showMaterialForm`,
/// `showSizeForm`, `showFittingForm`) ve `DbPage` ile paylaşılan küçük bileşenler.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart' show fitCatalog, fitById;
import '../core/fitting_snapshot.dart';
import '../data/db/db.dart';
import '../data/db/fitting_library.dart';
import 'common.dart';
import 'iso_shapes.dart';

// ====================================================================
// Ortak yardımcılar (DbPage ile paylaşılır)
// ====================================================================

const double _kWide = 700;

/// Telefonda alt sayfa, geniş ekranda pencere olarak açar.
Future<R?> showDbSheet<R>({required BuildContext context, required WidgetBuilder builder}) {
  final size = MediaQuery.sizeOf(context);
  if (size.width >= _kWide) {
    return showDialog<R>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: 620, maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
          child: builder(ctx),
        ),
      ),
    );
  }
  return showModalBottomSheet<R>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      final h = MediaQuery.sizeOf(ctx).height;
      return SizedBox(
        height: h * 0.9,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: builder(ctx),
        ),
      );
    },
  );
}

/// Başlık satırı + kapatma düğmesi + gövde.
class DbFrame extends StatelessWidget {
  const DbFrame({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.onBack,
    this.footer,
    this.actions = const [],
  });
  final String title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onBack;
  final Widget? footer;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 4, 4),
        child: Row(children: [
          if (onBack != null)
            IconButton(
                tooltip: t('Geri', 'Back'),
                icon: const Icon(Icons.arrow_back),
                onPressed: onBack)
          else
            const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              if (subtitle != null)
                Text(subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            ]),
          ),
          ...actions,
          IconButton(
              tooltip: t('Kapat', 'Close'),
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.maybePop(context)),
        ]),
      ),
      Expanded(child: child),
      if (footer != null)
        Container(
          decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              border: Border(top: BorderSide(color: cs.outlineVariant))),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: SafeArea(top: false, child: footer!),
        ),
    ]);
  }
}

/// Arama alanı.
class DbSearchField extends StatelessWidget {
  const DbSearchField(
      {super.key, required this.controller, required this.onChanged, this.autofocus = false});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: t('Ara…', 'Search…'),
        prefixIcon: const Icon(Icons.search),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: t('Temizle', 'Clear'),
                icon: const Icon(Icons.clear),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                }),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      ),
    );
  }
}

/// Yatay kaydırılabilir grup çipleri (`null` = Tümü).
class DbChips extends StatelessWidget {
  const DbChips(
      {super.key,
      required this.groups,
      required this.selected,
      required this.label,
      required this.onPick});
  final List<String> groups;
  final String? selected;
  final String Function(String) label;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
              label: Text(t('Tümü', 'All')),
              selected: selected == null,
              onSelected: (_) => onPick(null)),
        ),
        for (final g in groups)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
                label: Text(label(g)),
                selected: selected == g,
                onSelected: (_) => onPick(selected == g ? null : g)),
          ),
      ]),
    );
  }
}

/// Liste ayırıcı başlığı.
class DbSectionLabel extends StatelessWidget {
  const DbSectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(dbUpper(T.of(context), text),
            style: TextStyle(
                fontSize: 12,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

/// Büyük harfe çevirir; Türkçede i → İ, ı → I (Dart'ın varsayılan eşlemesi noktalı İ vermez).
String dbUpper(T t, String s) =>
    (t.isTr ? s.replaceAll('i', 'İ').replaceAll('ı', 'I') : s).toUpperCase();

/// Boş sonuç mesajı.
class DbEmpty extends StatelessWidget {
  const DbEmpty(this.message, {super.key, this.icon = Icons.search_off});
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 40, color: cs.outline),
          const SizedBox(height: 8),
          Text(message,
              textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

/// Küçük rozet (kullanıcı / doğrulanmamış).
class DbBadge extends StatelessWidget {
  const DbBadge(this.text, {super.key, this.warn = false, this.icon});
  final String text;
  final bool warn;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = warn ? cs.error : cs.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: warn ? cs.error.withValues(alpha: 0.12) : cs.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
        Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
      ]),
    );
  }
}

/// Sayı biçimi: küçük değerlerde anlamlı basamak korunur.
String dbNum(T t, double v, [int digits = 2]) {
  if (v.isNaN || v.isInfinite) return '–';
  if (v == 0) return '0';
  final a = v.abs();
  if (a >= 1e7 || a < 1e-6) {
    final s = v.toStringAsExponential(2);
    return t.isTr ? s.replaceAll('.', ',') : s;
  }
  final mag = (math.log(a) / math.ln10).floor();
  final need = mag < 0 ? (-mag + digits - 1) : 0;
  return t.n(v, math.min(8, math.max(digits, need)));
}

/// Doğal sıralama (`Sch. 5` < `Sch. 10`).
int naturalCompare(String a, String b) {
  final ra = RegExp(r'(\d+(?:\.\d+)?)|(\D+)');
  final ta = ra.allMatches(dbFold(a)).map((m) => m.group(0)!).toList();
  final tb = ra.allMatches(dbFold(b)).map((m) => m.group(0)!).toList();
  for (var i = 0; i < math.min(ta.length, tb.length); i++) {
    final x = double.tryParse(ta[i]);
    final y = double.tryParse(tb[i]);
    final c = (x != null && y != null) ? x.compareTo(y) : ta[i].compareTo(tb[i]);
    if (c != 0) return c;
  }
  return ta.length.compareTo(tb.length);
}

String fluidGroupLabel(T t, String g) => switch (g) {
      'water' => t('Su', 'Water'),
      'glycol' => t('Glikol', 'Glycol'),
      'alcohol' => t('Alkol', 'Alcohol'),
      'hydrocarbon' => t('Hidrokarbon / yakıt', 'Hydrocarbon / fuel'),
      'oil' => t('Yağ', 'Oil'),
      'refrigerant' => t('Soğutkan', 'Refrigerant'),
      'chemical' => t('Kimyasal', 'Chemical'),
      'user' => t('Kullanıcı', 'User'),
      _ => g,
    };

String materialGroupLabel(T t, String g) => switch (g) {
      'steel' => t('Çelik', 'Steel'),
      'stainless' => t('Paslanmaz', 'Stainless'),
      'plastic' => t('Plastik', 'Plastic'),
      'copper' => t('Bakır / pirinç', 'Copper / brass'),
      'iron' => t('Dökme / sünek demir', 'Cast / ductile iron'),
      'concrete' => t('Beton', 'Concrete'),
      'other' => t('Diğer', 'Other'),
      _ => g,
    };

String fittingGroupLabel(T t, String g) => switch (g) {
      'valve' => t('Vana', 'Valve'),
      'check' => t('Çekvalf', 'Check valve'),
      'elbow' => t('Dirsek', 'Elbow'),
      'tee' => t('Te', 'Tee'),
      'reducer' => t('Redüksiyon', 'Reducer'),
      'entrance' => t('Giriş', 'Entrance'),
      'exit' => t('Çıkış', 'Exit'),
      'other' => t('Diğer', 'Other'),
      _ => g,
    };

/// Akışkan özet satırı: `ρ 998,2 kg/m³ · ν 1,00 mm²/s · 20 °C`.
String fluidLine(T t, FluidRec f) =>
    'ρ ${dbNum(t, f.rho, 1)} kg/m³ · μ ${dbNum(t, f.mu * 1e3, 2)} mPa·s · ν ${dbNum(t, f.nu * 1e6, 2)} mm²/s · ${t.trim(f.tempC, 1)} °C';

/// Malzeme özet satırı.
String materialLine(T t, PipeMaterial m) {
  final parts = <String>[
    if (m.schedule.isNotEmpty) m.schedule,
    'ε ${dbNum(t, m.roughMm, 3)} mm',
    if (m.standard != null) m.standard!,
    m.hasSizes ? t('${m.sizeCount} ölçü', '${m.sizeCount} sizes') : t('ölçü yok', 'no sizes'),
  ];
  return parts.join(' · ');
}

/// Ölçü özet satırı.
String sizeLine(T t, PipeSize s) {
  final parts = <String>[
    'ø${dbNum(t, s.idMm, 1)} ${t('iç', 'ID')}',
    if (s.odMm != null) 'ø${dbNum(t, s.odMm!, 1)} ${t('dış', 'OD')}',
    if (s.wallMm != null) '${t('et', 'wall')} ${dbNum(t, s.wallMm!, 2)}',
    if (s.weightKgM != null) '${dbNum(t, s.weightKgM!, 2)} kg/m',
  ];
  return parts.join(' · ');
}

/// K özet etiketi (verilen çapa göre).
String kLabel(T t, FittingRec f, {double? dMm}) {
  final d = dMm != null && dMm > 0 ? ' (ø${t.trim(dMm, 1)} mm)' : '';
  switch (f.method) {
    case 'K':
      return 'K = ${dbNum(t, f.k)}';
    case 'fT':
    case 'Ktab':
      final k = Db.fittingK(f, dMm: dMm);
      return 'K = ${dbNum(t, k)}${dMm == null ? ' (${f.sizeLabel ?? '4"'})' : d}';
    case '2K':
    case '3K':
      final k = Db.fittingK(f, dMm: dMm);
      return 'K∞ = ${dbNum(t, k)}$d · ${t('Re\'ye bağlı', 'Re-dependent')}';
    default:
      return t('K çaplardan hesaplanır', 'K from diameters');
  }
}

/// Kullanıcı elemanının sembolü (seçilen ya da türüne göre).
class FittingGlyph extends StatelessWidget {
  const FittingGlyph(this.fitting, {super.key, this.size = 40});
  final FittingRec fitting;
  final double size;

  @override
  Widget build(BuildContext context) =>
      IsoGlyph(IsoSpec.user(fitting.symbol, fitting.group), size: size);
}

/// Projedeki eleman kopyası kütüphaneden farklıysa ipucu + "Kütüphaneden güncelle";
/// kayıt kütüphanede yoksa kısa bilgi; aynıysa hiçbir şey. [onUpdate] null → yalnız bilgi.
class SnapshotHint extends StatelessWidget {
  const SnapshotHint({super.key, required this.snap, required this.onUpdate});
  final Map<String, dynamic> snap;
  final ValueChanged<Map<String, dynamic>>? onUpdate;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: UserDb.instance,
      builder: (context, _) {
        final state = snapshotState(snap);
        if (state == SnapState.missing) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
                t('Bu cihazın kütüphanesinde yok; projedeki tanım kullanılıyor.',
                    'Not in this device\'s library; the definition in the project is used.'),
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          );
        }
        if (state != SnapState.changed) return const SizedBox.shrink();
        return Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.sync_problem, size: 18, color: cs.secondary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                  t('Kütüphanedeki kayıt farklı; projedeki tanım kullanılıyor.',
                      'The library entry differs; the definition in the project is used.'),
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
            ),
          ]),
          if (onUpdate != null)
            TextButton(
              key: ValueKey('snap-update-${snap['id']}'),
              onPressed: () {
                final s = librarySnapshot(snap['id'] as String);
                if (s != null) onUpdate!(s);
              },
              child: Text(t('Kütüphaneden güncelle', 'Update from library')),
            ),
        ]);
      },
    );
  }
}

/// Sayısal giriş alanı (virgül/nokta kabul eder).
class DbNumField extends StatelessWidget {
  const DbNumField(this.controller, this.label,
      {super.key, this.suffix, this.onChanged, this.error, this.helper});
  final TextEditingController controller;
  final String label;
  final String? suffix;
  final ValueChanged<String>? onChanged;
  final String? error;
  final String? helper;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        onChanged: onChanged,
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-eE+]'))],
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
            labelText: label, suffixText: suffix, errorText: error, helperText: helper),
      );
}

void _pushRecent(String kind, String id) {
  // sonuç beklenmez; depolama hatası seçimi engellemez
  UserDb.instance.pushRecent(kind, id);
}

Future<void> _ensureLoaded() async {
  if (!UserDb.instance.loaded) await UserDb.instance.load();
}

// ====================================================================
// Akışkan seçici
// ====================================================================

/// Akışkan seçici. Tek sıcaklık noktalı akışkana dokunmak seçer; sıcaklık serisi olan
/// akışkanda sıcaklık alanı açılır ve seçilen sıcaklığa göre değerlendirilmiş kayıt
/// (`rec.at(T)`) döner. İptalde null.
Future<FluidRec?> showFluidPicker(BuildContext context, {String? currentId}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<FluidRec>(
      context: context, builder: (ctx) => _FluidPickerBody(currentId: currentId));
}

class _FluidPickerBody extends StatefulWidget {
  const _FluidPickerBody({this.currentId});
  final String? currentId;
  @override
  State<_FluidPickerBody> createState() => _FluidPickerBodyState();
}

class _FluidPickerBodyState extends State<_FluidPickerBody> {
  final _q = TextEditingController();
  final _temp = TextEditingController();
  String? _group;
  FluidRec? _sel;

  @override
  void initState() {
    super.initState();
    UserDb.instance.addListener(_changed);
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_changed);
    _q.dispose();
    _temp.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<FluidRec> _list(T t) {
    final q = _q.text;
    final l = _group == 'user'
        ? [for (final f in Db.fluids(query: q)) if (f.user) f]
        : Db.fluids(query: q, group: _group);
    l.sort((a, b) {
      if (a.user != b.user) return a.user ? -1 : 1;
      if (a.id == 'water') return -1;
      if (b.id == 'water') return 1;
      return dbFold(a.name(t.isTr)).compareTo(dbFold(b.name(t.isTr)));
    });
    return l;
  }

  void _pick(FluidRec f) {
    if (!f.hasSeries) {
      _pushRecent('fluid', f.id);
      Navigator.pop(context, f);
      return;
    }
    setState(() {
      _sel = f;
      _temp.text = T.of(context).trim(f.tempC, 1);
    });
  }

  FluidRec _evaluated() {
    final s = _sel!;
    final v = parseNum(_temp.text);
    return v == null ? s : s.at(v);
  }

  Future<void> _add() async {
    final r = await showFluidForm(context);
    if (r != null && mounted) {
      _pushRecent('fluid', r.id);
      Navigator.pop(context, r);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final list = _list(t);
    final showRecents = _q.text.isEmpty && _group == null;
    final recents = showRecents
        ? [
            for (final id in UserDb.instance.recents('fluid')) ?Db.fluidById(id)
          ]
        : <FluidRec>[];
    final rows = <Object>[
      if (recents.isNotEmpty) ...[t('Son kullanılanlar', 'Recent'), ...recents],
      if (recents.isNotEmpty) t('Tüm akışkanlar', 'All fluids'),
      ...list,
    ];

    Widget footer() {
      final s = _sel!;
      final e = _evaluated();
      final v = parseNum(_temp.text);
      final out = v != null && (v < s.tMinC || v > s.tMaxC);
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(s.name(t.isTr),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          IconButton(
              tooltip: t('Seçimi kaldır', 'Clear selection'),
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _sel = null)),
        ]),
        Row(children: [
          SizedBox(
              width: 150,
              child: DbNumField(_temp, t('Sıcaklık', 'Temperature'),
                  suffix: '°C',
                  onChanged: (_) => setState(() {}),
                  error: v == null ? t('Sayı girin', 'Enter a number') : null)),
          const SizedBox(width: 12),
          Expanded(
              child: Text(
                  '${fluidLine(t, e)}\n${t('Geçerli aralık', 'Valid range')}: ${t.trim(s.tMinC, 0)}…${t.trim(s.tMaxC, 0)} °C'
                  '${out ? '\n${t('Aralık dışı: uç değer kullanılır', 'Out of range: end value is used')}' : ''}',
                  style: TextStyle(
                      fontSize: 13, color: out ? cs.error : cs.onSurfaceVariant, height: 1.3))),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
              onPressed: v == null
                  ? null
                  : () {
                      _pushRecent('fluid', s.id);
                      Navigator.pop(context, e);
                    },
              child: Text(t('Seç', 'Select'))),
        ),
      ]);
    }

    return DbFrame(
      title: t('Akışkan seç', 'Select fluid'),
      subtitle: t('${Db.fluids().length} akışkan', '${Db.fluids().length} fluids'),
      actions: [
        IconButton(
            tooltip: t('Özel akışkan ekle', 'Add custom fluid'),
            icon: const Icon(Icons.add_circle_outline),
            onPressed: _add),
      ],
      footer: _sel == null ? null : footer(),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: DbSearchField(
              controller: _q,
              autofocus: MediaQuery.sizeOf(context).width >= _kWide,
              onChanged: (_) => setState(() {})),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: DbChips(
              groups: [...Db.fluidGroups, 'user'],
              selected: _group,
              label: (g) => fluidGroupLabel(t, g),
              onPick: (g) => setState(() => _group = g)),
        ),
        Expanded(
          child: list.isEmpty && recents.isEmpty
              ? DbEmpty(t('Sonuç yok. Özel akışkan ekleyebilirsiniz.',
                  'No results. You can add a custom fluid.'))
              : ListView.builder(
                  itemCount: rows.length + 1,
                  itemBuilder: (ctx, i) {
                    if (i == rows.length) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: OutlinedButton.icon(
                            onPressed: _add,
                            icon: const Icon(Icons.add),
                            label: Text(t('Özel akışkan ekle', 'Add custom fluid'))),
                      );
                    }
                    final r = rows[i];
                    if (r is String) return DbSectionLabel(r);
                    final f = r as FluidRec;
                    final selected = _sel?.id == f.id || (_sel == null && f.id == widget.currentId);
                    return ListTile(
                      minTileHeight: 60,
                      selected: selected,
                      selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.5),
                      title: Text(f.name(t.isTr),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      subtitle: Text(fluidLine(t, f), style: const TextStyle(fontSize: 13)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (f.user) DbBadge(t('Kullanıcı', 'User'), icon: Icons.person),
                        if (f.confidence == 'low')
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: DbBadge(t('Doğrulanmadı', 'Unverified'),
                                warn: true, icon: Icons.warning_amber),
                          ),
                        if (f.hasSeries)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(Icons.thermostat, size: 20, color: cs.onSurfaceVariant),
                          ),
                      ]),
                      onTap: () => _pick(f),
                    );
                  }),
        ),
      ]),
    );
  }
}

// ====================================================================
// Boru seçici (malzeme + ölçü)
// ====================================================================

/// Boru seçici: önce malzeme/seri, sonra ölçü. [materialId] verilirse doğrudan ölçü
/// listesi açılır ([nominal] işaretli). İptalde null.
Future<({PipeMaterial material, PipeSize size})?> showPipePicker(BuildContext context,
    {String? materialId, String? nominal}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<({PipeMaterial material, PipeSize size})>(
      context: context,
      builder: (ctx) => _PipePickerBody(materialId: materialId, nominal: nominal));
}

class _PipePickerBody extends StatefulWidget {
  const _PipePickerBody({this.materialId, this.nominal});
  final String? materialId;
  final String? nominal;
  @override
  State<_PipePickerBody> createState() => _PipePickerBodyState();
}

class _PipePickerBodyState extends State<_PipePickerBody> {
  final _q = TextEditingController();
  String? _group;
  PipeMaterial? _mat;

  @override
  void initState() {
    super.initState();
    UserDb.instance.addListener(_changed);
    final id = widget.materialId;
    if (id != null) {
      final m = Db.materialById(id);
      if (m != null) _mat = m;
    }
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_changed);
    _q.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<PipeMaterial> _list(T t) {
    final l = _group == 'user'
        ? [for (final m in Db.materials(query: _q.text, sizedOnly: false)) if (m.user) m]
        : Db.materials(query: _q.text, group: _group, sizedOnly: true);
    l.sort((a, b) {
      if (a.user != b.user) return a.user ? -1 : 1;
      final ga = Db.materialGroups.indexOf(a.group), gb = Db.materialGroups.indexOf(b.group);
      if (ga != gb) return ga.compareTo(gb);
      return naturalCompare(a.name(t.isTr), b.name(t.isTr));
    });
    return l;
  }

  Future<void> _addMaterial() async {
    final m = await showMaterialForm(context);
    if (m != null && mounted) setState(() => _mat = m);
  }

  Future<void> _addSize(PipeMaterial m) async {
    await showSizeForm(context, m);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final m = _mat;
    return m == null ? _materials(t) : _sizes(t, m);
  }

  Widget _materials(T t) {
    final cs = Theme.of(context).colorScheme;
    final list = _list(t);
    final showRecents = _q.text.isEmpty && _group == null;
    final recents = showRecents
        ? [
            for (final id in UserDb.instance.recents('material'))
              if (Db.materialById(id) case final x? when x.hasSizes) x
          ]
        : <PipeMaterial>[];
    final rows = <Object>[
      if (recents.isNotEmpty) ...[t('Son kullanılanlar', 'Recent'), ...recents],
      if (recents.isNotEmpty) t('Tüm malzemeler', 'All materials'),
      ...list,
    ];
    return DbFrame(
      title: t('Boru malzemesi / seri', 'Pipe material / series'),
      subtitle: t('1/2: malzeme seç, sonra ölçü', 'Step 1/2: pick material, then size'),
      actions: [
        IconButton(
            tooltip: t('Özel malzeme ekle', 'Add custom material'),
            icon: const Icon(Icons.add_circle_outline),
            onPressed: _addMaterial),
      ],
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: DbSearchField(
              controller: _q,
              autofocus: MediaQuery.sizeOf(context).width >= _kWide,
              onChanged: (_) => setState(() {})),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: DbChips(
              groups: [...Db.materialGroups, 'user'],
              selected: _group,
              label: (g) => g == 'user' ? t('Kullanıcı', 'User') : materialGroupLabel(t, g),
              onPick: (g) => setState(() => _group = g)),
        ),
        Expanded(
          child: list.isEmpty && recents.isEmpty
              ? DbEmpty(t('Sonuç yok. Özel malzeme ekleyebilirsiniz.',
                  'No results. You can add a custom material.'))
              : ListView.builder(
                  itemCount: rows.length + 1,
                  itemBuilder: (ctx, i) {
                    if (i == rows.length) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: OutlinedButton.icon(
                            onPressed: _addMaterial,
                            icon: const Icon(Icons.add),
                            label: Text(t('Özel malzeme ekle', 'Add custom material'))),
                      );
                    }
                    final r = rows[i];
                    if (r is String) return DbSectionLabel(r);
                    final x = r as PipeMaterial;
                    return ListTile(
                      minTileHeight: 60,
                      selected: x.id == widget.materialId,
                      selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.5),
                      title: Text(x.name(t.isTr),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      subtitle: Text(materialLine(t, x), style: const TextStyle(fontSize: 13)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (x.user) DbBadge(t('Kullanıcı', 'User'), icon: Icons.person),
                        if (x.confidence == 'low')
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: DbBadge(t('Doğrulanmadı', 'Unverified'),
                                warn: true, icon: Icons.warning_amber),
                          ),
                        const Icon(Icons.chevron_right),
                      ]),
                      onTap: () => setState(() => _mat = x),
                    );
                  }),
        ),
      ]),
    );
  }

  Widget _sizes(T t, PipeMaterial m) {
    final cs = Theme.of(context).colorScheme;
    final sizes = [...Db.sizes(m.id)]..sort((a, b) => a.idMm.compareTo(b.idMm));
    final sel = widget.nominal;
    return DbFrame(
      title: m.name(t.isTr),
      subtitle: '${t('2/2: ölçü seç', 'Step 2/2: pick size')} · ${materialLine(t, m)}',
      onBack: () => setState(() => _mat = null),
      actions: [
        if (m.user)
          IconButton(
              tooltip: t('Ölçü ekle', 'Add size'),
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () => _addSize(m)),
      ],
      child: sizes.isEmpty
          ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              DbEmpty(t('Bu malzemede ölçü yok.', 'This material has no sizes.'),
                  icon: Icons.straighten),
              if (m.user)
                FilledButton.icon(
                    onPressed: () => _addSize(m),
                    icon: const Icon(Icons.add),
                    label: Text(t('Ölçü ekle', 'Add size'))),
            ])
          : ListView.builder(
              itemCount: sizes.length,
              itemBuilder: (ctx, i) {
                final s = sizes[i];
                return ListTile(
                  minTileHeight: 56,
                  selected: s.nominal == sel && m.id == widget.materialId,
                  selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.5),
                  title: Text(s.label,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  subtitle: Text(sizeLine(t, s), style: const TextStyle(fontSize: 13)),
                  onTap: () {
                    _pushRecent('material', m.id);
                    Navigator.pop(context, (material: m, size: s));
                  },
                );
              }),
    );
  }
}

// ====================================================================
// Bağlantı elemanı seçici
// ====================================================================

/// Bağlantı elemanı seçici. [dMm] verilirse K değerleri o boru iç çapına göre
/// gösterilir. [group] başlangıç süzgeci. İptalde null.
Future<FittingRec?> showFittingPicker(BuildContext context,
    {String? group, double? dMm}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<FittingRec>(
      context: context, builder: (ctx) => _FittingPickerBody(group: group, dMm: dMm));
}

class _FittingPickerBody extends StatefulWidget {
  const _FittingPickerBody({this.group, this.dMm});
  final String? group;
  final double? dMm;
  @override
  State<_FittingPickerBody> createState() => _FittingPickerBodyState();
}

class _FittingPickerBodyState extends State<_FittingPickerBody> {
  final _q = TextEditingController();
  String? _group;
  bool _allMethods = false;

  @override
  void initState() {
    super.initState();
    _group = widget.group;
    UserDb.instance.addListener(_changed);
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_changed);
    _q.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// "Benim" elemanları: kullanıcı veritabanındaki, tüm projelerde ortak kayıtlar.
  List<FittingRec> _mine() => [
        for (final f in Db.fittings(group: _group == 'user' ? null : _group, query: _q.text))
          if (f.user) f
      ];

  /// Yerleşik elemanlar (Benim grubu hariç).
  List<FittingRec> _list(T t) {
    if (_group == 'user') return const [];
    final l = [for (final f in Db.fittings(group: _group, query: _q.text)) if (!f.user) f];
    // varsayılan: standart K tabloları; Hooper/Darby ve açı serileri "tüm yöntemler" ile
    return (_allMethods || _q.text.isNotEmpty)
        ? l
        : [for (final f in l) if (const ['K', 'fT', 'Ktab'].contains(f.method)) f];
  }

  void _pick(FittingRec f) {
    _pushRecent('fitting', f.id);
    Navigator.pop(context, f);
  }

  Future<void> _add() async {
    final r = await showFittingForm(context);
    if (r != null && mounted) _pick(r);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final list = _list(t);
    final mine = _mine();
    final showRecents = _q.text.isEmpty && _group == null;
    final recents = showRecents
        ? [
            for (final id in UserDb.instance.recents('fitting')) ?Db.fittingById(id)
          ]
        : <FittingRec>[];
    final rows = <Object>[
      if (recents.isNotEmpty) ...[t('Son kullanılanlar', 'Recent'), ...recents],
      if (mine.isNotEmpty) ...[
        t('Benim elemanlarım (tüm projelerde)', 'Mine (available in all projects)'),
        ...mine
      ],
      if (list.isNotEmpty && (recents.isNotEmpty || mine.isNotEmpty))
        t('Tüm elemanlar', 'All fittings'),
      ...list,
    ];
    return DbFrame(
      title: t('Bağlantı elemanı seç', 'Select fitting'),
      subtitle: widget.dMm == null
          ? t('K değerleri 4" (102 mm) boruya göre', 'K values for a 4" (102 mm) pipe')
          : t('K değerleri ø${t0(widget.dMm!)} mm boruya göre',
              'K values for a ø${t0(widget.dMm!)} mm pipe'),
      actions: [
        IconButton(
            tooltip: t('Özel eleman ekle', 'Add custom fitting'),
            icon: const Icon(Icons.add_circle_outline),
            onPressed: _add),
      ],
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: DbSearchField(
              controller: _q,
              autofocus: MediaQuery.sizeOf(context).width >= _kWide,
              onChanged: (_) => setState(() {})),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: DbChips(
              groups: [...Db.fittingGroups, 'user'],
              selected: _group,
              label: (g) => g == 'user' ? t('Benim', 'Mine') : fittingGroupLabel(t, g),
              onPick: (g) => setState(() => _group = g)),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          title: Text(t('Hooper 2K / Darby 3K ve açılı geçişler de',
              'Include Hooper 2K / Darby 3K and angled transitions')),
          value: _allMethods,
          onChanged: (v) => setState(() => _allMethods = v),
        ),
        Expanded(
          child: list.isEmpty && recents.isEmpty && mine.isEmpty
              ? DbEmpty(t('Sonuç yok. Özel eleman ekleyebilirsiniz.',
                  'No results. You can add a custom fitting.'))
              : ListView.builder(
                  itemCount: rows.length + 1,
                  itemBuilder: (ctx, i) {
                    if (i == rows.length) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: OutlinedButton.icon(
                            onPressed: _add,
                            icon: const Icon(Icons.add),
                            label: Text(t('Özel eleman ekle', 'Add custom fitting'))),
                      );
                    }
                    final r = rows[i];
                    if (r is String) return DbSectionLabel(r);
                    final f = r as FittingRec;
                    return ListTile(
                      minTileHeight: 60,
                      leading: f.user ? FittingGlyph(f) : null,
                      title: Text(f.name(t.isTr),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      subtitle: Text(kLabel(t, f, dMm: widget.dMm),
                          style: const TextStyle(fontSize: 13)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (f.user) DbBadge(t('Benim', 'Mine'), icon: Icons.person),
                        if (f.confidence == 'low')
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: DbBadge(t('Doğrulanmadı', 'Unverified'),
                                warn: true, icon: Icons.warning_amber),
                          ),
                        if (f.method != 'K')
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(f.methodLabel,
                                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                          ),
                      ]),
                      onTap: () => _pick(f),
                    );
                  }),
        ),
      ]),
    );
  }

  String t0(double v) => T.of(context).trim(v, 1);
}

// ====================================================================
// Bağlantı listesi düzenleyici
// ====================================================================

/// Bir hattaki bağlantı elemanlarını (tür + adet) düzenler. [maxTypes] farklı tür
/// sayısını sınırlar. Tamam → liste, iptal → null.
///
/// [snaps]: projede saklanan kullanıcı elemanı kopyaları (kimlik → kopya, bkz.
/// `fitting_library.dart`). Kopyası olan satır onunla gösterilir ve aynen geri döner;
/// silinmiş ve kopyası da olmayan kayıtlar atlanır.
Future<List<({FittingRec fitting, int qty})>?> showFittingListEditor(BuildContext context,
    {required List<({String id, int qty})> current,
    double? dMm,
    int? maxTypes,
    Map<String, Map<String, dynamic>> snaps = const {}}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<List<({FittingRec fitting, int qty})>>(
      context: context,
      builder: (ctx) => _FittingListBody(current: current, dMm: dMm, maxTypes: maxTypes, snaps: snaps));
}

class _FittingListBody extends StatefulWidget {
  const _FittingListBody({required this.current, this.dMm, this.maxTypes, this.snaps = const {}});
  final Map<String, Map<String, dynamic>> snaps;
  final List<({String id, int qty})> current;
  final double? dMm;
  final int? maxTypes;
  @override
  State<_FittingListBody> createState() => _FittingListBodyState();
}

class _FittingListBodyState extends State<_FittingListBody> {
  late final List<({FittingRec fitting, int qty})> _items;
  int _missing = 0;

  @override
  void initState() {
    super.initState();
    _items = [];
    for (final c in widget.current) {
      final f = resolveFitting(c.id, widget.snaps[c.id]);
      if (f == null) {
        _missing++;
      } else if (c.qty > 0) {
        _items.add((fitting: f, qty: c.qty));
      }
    }
  }

  bool get _full => widget.maxTypes != null && _items.length >= widget.maxTypes!;

  double get _sumK {
    var s = 0.0;
    for (final i in _items) {
      final k = Db.fittingK(i.fitting, dMm: widget.dMm);
      if (k.isFinite) s += k * i.qty;
    }
    return s;
  }

  Future<void> _add() async {
    final f = await showFittingPicker(context, dMm: widget.dMm);
    if (f == null || !mounted) return;
    setState(() {
      final i = _items.indexWhere((e) => e.fitting.id == f.id);
      if (i >= 0) {
        // listedeki tanım korunur; güncelleme ayrı, açık bir eylemdir
        _items[i] = (fitting: _items[i].fitting, qty: _items[i].qty + 1);
      } else if (!_full) {
        _items.add((fitting: f, qty: 1));
      }
    });
  }

  void _setQty(int i, int q) {
    setState(() {
      if (q <= 0) {
        _items.removeAt(i);
      } else {
        _items[i] = (fitting: _items[i].fitting, qty: math.min(q, 999));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final hasD2 = _items.any((e) => e.fitting.needsD2);
    return DbFrame(
      title: t('Bağlantı elemanları', 'Fittings'),
      subtitle: widget.maxTypes == null
          ? null
          : t('En çok ${widget.maxTypes} farklı tür', 'At most ${widget.maxTypes} different types'),
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
              child: Text('ΣK = ${dbNum(t, _sumK)}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          Text(widget.dMm == null ? '4"' : 'ø${t.trim(widget.dMm!, 1)} mm',
              style: TextStyle(color: cs.onSurfaceVariant)),
        ]),
        if (hasD2 || _items.any((e) => e.fitting.needsReynolds))
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
                t('Re\'ye bağlı (2K/3K) elemanlar tam türbülans değeriyle, genişleme/daralma hariç sayılır.',
                    'Re-dependent (2K/3K) fittings use the fully turbulent value; expansions/contractions are excluded.'),
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
              child: OutlinedButton(
                  onPressed: () => Navigator.pop(context), child: Text(t('İptal', 'Cancel')))),
          const SizedBox(width: 12),
          Expanded(
              child: FilledButton(
                  onPressed: () => Navigator.pop(context, List.of(_items)),
                  child: Text(t('Tamam', 'Done')))),
        ]),
      ]),
      child: ListView(children: [
        if (_missing > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
                t('$_missing kayıt bulunamadı (silinmiş kullanıcı kaydı) ve listeden çıkarıldı.',
                    '$_missing record(s) not found (deleted user records) and removed.'),
                style: TextStyle(color: cs.error, fontSize: 13)),
          ),
        if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: DbEmpty(t('Henüz eleman yok. Ekle ile başlayın.', 'No fittings yet. Tap Add.'),
                icon: Icons.settings_input_component),
          ),
        for (var i = 0; i < _items.length; i++) ...[
          ListTile(
            minTileHeight: 64,
            leading: _items[i].fitting.user ? FittingGlyph(_items[i].fitting) : null,
            title: Text(_items[i].fitting.name(t.isTr),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            subtitle: Text(kLabel(t, _items[i].fitting, dMm: widget.dMm)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  tooltip: t('Azalt', 'Decrease'),
                  icon: Icon(_items[i].qty == 1 ? Icons.delete_outline : Icons.remove_circle_outline),
                  onPressed: () => _setQty(i, _items[i].qty - 1)),
              SizedBox(
                  width: 32,
                  child: Text('${_items[i].qty}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              IconButton(
                  tooltip: t('Artır', 'Increase'),
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => _setQty(i, _items[i].qty + 1)),
            ]),
          ),
          if (_items[i].fitting.user)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: SnapshotHint(
                  snap: snapshotOf(_items[i].fitting)!,
                  onUpdate: (s) => setState(() =>
                      _items[i] = (fitting: fittingFromSnapshot(s)!, qty: _items[i].qty))),
            ),
        ],
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FilledButton.tonalIcon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: Text(t('Eleman ekle', 'Add fitting'))),
            if (_full)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                    t('Tür sınırına ulaşıldı; var olan türün adedini artırabilirsiniz.',
                        'Type limit reached; you can still increase the quantity of an existing type.'),
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
          ]),
        ),
      ]),
    );
  }
}

// ====================================================================
// Kullanıcı kaydı formları
// ====================================================================

Widget _formButtons(BuildContext ctx, T t, {required VoidCallback? onSave}) => Row(children: [
      Expanded(
          child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx), child: Text(t('İptal', 'Cancel')))),
      const SizedBox(width: 12),
      Expanded(child: FilledButton(onPressed: onSave, child: Text(t('Kaydet', 'Save')))),
    ]);

/// Özel akışkan formu. [edit] verilirse düzenler. Kaydedilirse kaydı döndürür.
Future<FluidRec?> showFluidForm(BuildContext context, {FluidRec? edit}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<FluidRec>(context: context, builder: (ctx) => _FluidForm(edit: edit));
}

class _PointCtl {
  _PointCtl([FluidPoint? p])
      : t = TextEditingController(text: p == null ? '20' : _plain(p.tempC)),
        rho = TextEditingController(text: p == null ? '' : _plain(p.rho)),
        mu = TextEditingController(text: p == null ? '' : _plain(p.mu * 1e3)),
        pv = TextEditingController(text: p?.pvPa == null ? '' : _plain(p!.pvPa! / 1000));
  final TextEditingController t, rho, mu, pv;
  void dispose() {
    t.dispose();
    rho.dispose();
    mu.dispose();
    pv.dispose();
  }
}

String _plain(double v) {
  var s = v.toStringAsPrecision(7);
  if (s.contains('e')) return v.toString();
  if (s.contains('.')) s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  return s;
}

class _FluidForm extends StatefulWidget {
  const _FluidForm({this.edit});
  final FluidRec? edit;
  @override
  State<_FluidForm> createState() => _FluidFormState();
}

class _FluidFormState extends State<_FluidForm> {
  final _tr = TextEditingController();
  final _en = TextEditingController();
  late final List<_PointCtl> _pts;
  bool _kinematic = false;
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _tr.text = e.tr;
      _en.text = e.en == e.tr ? '' : e.en;
      _pts = [
        for (final p in (e.points.isEmpty ? [FluidPoint(e.tempC, e.rho, e.mu, e.pvPa)] : e.points))
          _PointCtl(p)
      ];
    } else {
      _pts = [_PointCtl()];
    }
  }

  @override
  void dispose() {
    _tr.dispose();
    _en.dispose();
    for (final p in _pts) {
      p.dispose();
    }
    super.dispose();
  }

  List<FluidPoint>? _parse() {
    final out = <FluidPoint>[];
    for (final c in _pts) {
      final tc = parseNum(c.t.text);
      final rho = parseNum(c.rho.text);
      final mv = parseNum(c.mu.text);
      if (tc == null || rho == null || rho <= 0 || mv == null || mv <= 0) return null;
      final pvKpa = c.pv.text.trim().isEmpty ? null : parseNum(c.pv.text);
      if (c.pv.text.trim().isNotEmpty && (pvKpa == null || pvKpa < 0)) return null;
      // dinamik: mPa·s ; kinematik: mm²/s -> mu = nu·rho
      final mu = _kinematic ? mv * 1e-6 * rho : mv * 1e-3;
      out.add(FluidPoint(tc, rho, mu, pvKpa == null ? null : pvKpa * 1000));
    }
    final temps = out.map((p) => p.tempC).toSet();
    if (temps.length != out.length) return null;
    out.sort((a, b) => a.tempC.compareTo(b.tempC));
    return out;
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    final pts = _parse();
    if (_tr.text.trim().isEmpty || pts == null || pts.isEmpty) return;
    final u = UserDb.instance;
    var base = pts.first;
    for (final q in pts) {
      if ((q.tempC - 20).abs() < (base.tempC - 20).abs()) base = q;
    }
    final rec = FluidRec(
      id: widget.edit?.id ?? u.newId(),
      tr: _tr.text.trim(),
      en: _en.text.trim().isEmpty ? _tr.text.trim() : _en.text.trim(),
      group: 'user',
      tempC: base.tempC,
      rho: base.rho,
      mu: base.mu,
      pvPa: base.pvPa,
      user: true,
      points: pts,
    );
    await u.upsertFluid(rec);
    if (mounted) Navigator.pop(context, rec);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final nameErr = _tried && _tr.text.trim().isEmpty ? t('Ad gerekli', 'Name required') : null;
    final ptsErr = _tried && _parse() == null
        ? t('Sıcaklık, yoğunluk ve viskozite pozitif sayı olmalı; sıcaklıklar farklı olmalı.',
            'Temperature, density and viscosity must be valid; temperatures must differ.')
        : null;
    return DbFrame(
      title: widget.edit == null
          ? t('Özel akışkan', 'Custom fluid')
          : t('Akışkanı düzenle', 'Edit fluid'),
      footer: _formButtons(context, t, onSave: _save),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
        TextField(
            controller: _tr,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: t('Ad (Türkçe)', 'Name (Turkish)'), errorText: nameErr),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        TextField(
            controller: _en,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: t('Ad (İngilizce, isteğe bağlı)', 'Name (English, optional)'))),
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(t('Dinamik μ (mPa·s)', 'Dynamic μ (mPa·s)'))),
            ButtonSegment(value: true, label: Text(t('Kinematik ν (mm²/s)', 'Kinematic ν (mm²/s)'))),
          ],
          selected: {_kinematic},
          onSelectionChanged: (s) => setState(() => _kinematic = s.first),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _pts.length; i++) ...[
          Row(children: [
            Text(t('Nokta ${i + 1}', 'Point ${i + 1}'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            if (_pts.length > 1)
              IconButton(
                  tooltip: t('Noktayı sil', 'Remove point'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() {
                        _pts.removeAt(i).dispose();
                      })),
          ]),
          Row(children: [
            Expanded(child: DbNumField(_pts[i].t, t('Sıcaklık', 'Temperature'), suffix: '°C')),
            const SizedBox(width: 8),
            Expanded(child: DbNumField(_pts[i].rho, t('Yoğunluk', 'Density'), suffix: 'kg/m³')),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: DbNumField(_pts[i].mu,
                    _kinematic ? t('Kin. viskozite', 'Kin. viscosity') : t('Viskozite', 'Viscosity'),
                    suffix: _kinematic ? 'mm²/s' : 'mPa·s')),
            const SizedBox(width: 8),
            Expanded(
                child: DbNumField(_pts[i].pv, t('Buhar basıncı (ops.)', 'Vapour pressure (opt.)'),
                    suffix: 'kPa abs')),
          ]),
          const SizedBox(height: 12),
        ],
        if (ptsErr != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(ptsErr, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        OutlinedButton.icon(
            onPressed: () => setState(() => _pts.add(_PointCtl())),
            icon: const Icon(Icons.add),
            label: Text(t('Sıcaklık noktası ekle', 'Add temperature point'))),
        const SizedBox(height: 8),
        Text(
            t('Birden çok nokta girerseniz ara sıcaklıklar enterpolasyonla hesaplanır.',
                'With several points, intermediate temperatures are interpolated.'),
            style: TextStyle(
                fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]),
    );
  }
}

/// Özel boru malzemesi formu (ölçüler ayrı eklenir). Kaydedilirse kaydı döndürür.
Future<PipeMaterial?> showMaterialForm(BuildContext context, {PipeMaterial? edit}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<PipeMaterial>(context: context, builder: (ctx) => _MaterialForm(edit: edit));
}

class _MaterialForm extends StatefulWidget {
  const _MaterialForm({this.edit});
  final PipeMaterial? edit;
  @override
  State<_MaterialForm> createState() => _MaterialFormState();
}

class _MaterialFormState extends State<_MaterialForm> {
  final _tr = TextEditingController();
  final _en = TextEditingController();
  final _sch = TextEditingController();
  final _std = TextEditingController();
  final _rough = TextEditingController(text: '0.046');
  String _group = 'steel';
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _tr.text = e.tr;
      _en.text = e.en == e.tr ? '' : e.en;
      _sch.text = e.schedule;
      _std.text = e.standard ?? '';
      _rough.text = _plain(e.roughMm);
      _group = e.group;
    }
  }

  @override
  void dispose() {
    _tr.dispose();
    _en.dispose();
    _sch.dispose();
    _std.dispose();
    _rough.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    final r = parseNum(_rough.text);
    if (_tr.text.trim().isEmpty || r == null || r < 0) return;
    final u = UserDb.instance;
    final id = widget.edit?.id ?? u.newId();
    final old = u.sizesOf(id);
    final m = PipeMaterial(
      id: id,
      tr: _tr.text.trim(),
      en: _en.text.trim().isEmpty ? _tr.text.trim() : _en.text.trim(),
      group: _group,
      schedule: _sch.text.trim(),
      roughMm: r,
      standard: _std.text.trim().isEmpty ? null : _std.text.trim(),
      user: true,
      source: 'user',
      sizeCount: old.length,
    );
    await u.upsertMaterial(m, old);
    if (mounted) Navigator.pop(context, Db.materialById(id) ?? m);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final r = parseNum(_rough.text);
    return DbFrame(
      title: widget.edit == null
          ? t('Özel boru malzemesi', 'Custom pipe material')
          : t('Malzemeyi düzenle', 'Edit material'),
      footer: _formButtons(context, t, onSave: _save),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
        TextField(
            controller: _tr,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: t('Ad (Türkçe)', 'Name (Turkish)'),
                errorText: _tried && _tr.text.trim().isEmpty ? t('Ad gerekli', 'Name required') : null),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        TextField(
            controller: _en,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: t('Ad (İngilizce, isteğe bağlı)', 'Name (English, optional)'))),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _group,
          decoration: InputDecoration(labelText: t('Grup', 'Group')),
          items: [
            for (final g in Db.materialGroups)
              DropdownMenuItem(value: g, child: Text(materialGroupLabel(t, g)))
          ],
          onChanged: (v) => setState(() => _group = v ?? _group),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: _sch,
                  decoration: InputDecoration(labelText: t('Çizelge / sınıf', 'Schedule / class')))),
          const SizedBox(width: 8),
          Expanded(
              child: TextField(
                  controller: _std,
                  decoration: InputDecoration(labelText: t('Standart (ops.)', 'Standard (opt.)')))),
        ]),
        const SizedBox(height: 12),
        DbNumField(_rough, t('İç pürüzlülük ε', 'Inner roughness ε'),
            suffix: 'mm',
            onChanged: (_) => setState(() {}),
            error: _tried && (r == null || r < 0) ? t('Geçerli bir sayı girin', 'Enter a valid number') : null),
        const SizedBox(height: 8),
        Text(t('Tipik değerler (dokununca doldurur)', 'Typical values (tap to fill)'),
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final x in Db.roughness())
            ActionChip(
              label: Text('${x.name(t.isTr)} · ${dbNum(t, x.typicalMm, 3)}'),
              onPressed: () => setState(() => _rough.text = _plain(double.parse(x.typicalMm.toStringAsPrecision(3)))),
            ),
        ]),
        const SizedBox(height: 12),
        Text(t('Ölçüleri kaydettikten sonra malzeme listesinden ekleyebilirsiniz.',
            'Add sizes after saving, from the material\'s size list.'),
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
      ]),
    );
  }
}

/// Özel malzemeye ölçü ekleme/düzenleme formu.
Future<PipeSize?> showSizeForm(BuildContext context, PipeMaterial material,
    {PipeSize? edit}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<PipeSize>(
      context: context, builder: (ctx) => _SizeForm(material: material, edit: edit));
}

class _SizeForm extends StatefulWidget {
  const _SizeForm({required this.material, this.edit});
  final PipeMaterial material;
  final PipeSize? edit;
  @override
  State<_SizeForm> createState() => _SizeFormState();
}

class _SizeFormState extends State<_SizeForm> {
  final _nom = TextEditingController();
  final _id = TextEditingController();
  final _od = TextEditingController();
  final _wall = TextEditingController();
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _nom.text = e.nominal;
      _id.text = _plain(e.idMm);
      _od.text = e.odMm == null ? '' : _plain(e.odMm!);
      _wall.text = e.wallMm == null ? '' : _plain(e.wallMm!);
    }
  }

  @override
  void dispose() {
    _nom.dispose();
    _id.dispose();
    _od.dispose();
    _wall.dispose();
    super.dispose();
  }

  double? get _idVal {
    final id = parseNum(_id.text);
    if (id != null) return id > 0 ? id : null;
    final od = parseNum(_od.text), w = parseNum(_wall.text);
    if (od != null && w != null && od - 2 * w > 0) return od - 2 * w;
    return null;
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    final id = _idVal;
    if (_nom.text.trim().isEmpty || id == null) return;
    final m = widget.material;
    final u = UserDb.instance;
    final s = PipeSize(
      materialId: m.id,
      nominal: _nom.text.trim(),
      idMm: id,
      odMm: parseNum(_od.text),
      wallMm: parseNum(_wall.text),
    );
    final list = [
      for (final z in u.sizesOf(m.id))
        if (z.nominal != (widget.edit?.nominal ?? s.nominal) && z.nominal != s.nominal) z,
      s,
    ];
    await u.upsertMaterial(m, list);
    if (mounted) Navigator.pop(context, s);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return DbFrame(
      title: widget.edit == null ? t('Ölçü ekle', 'Add size') : t('Ölçüyü düzenle', 'Edit size'),
      subtitle: widget.material.name(t.isTr),
      footer: _formButtons(context, t, onSave: _save),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
        TextField(
            controller: _nom,
            decoration: InputDecoration(
                labelText: t('Anma ölçüsü etiketi', 'Nominal size label'),
                hintText: '63 mm, 2", DN50',
                errorText: _tried && _nom.text.trim().isEmpty ? t('Etiket gerekli', 'Label required') : null),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        DbNumField(_id, t('İç çap', 'Inner diameter'),
            suffix: 'mm',
            onChanged: (_) => setState(() {}),
            error: _tried && _idVal == null
                ? t('İç çap girin ya da dış çap ve et kalınlığı verin',
                    'Enter inner diameter, or outer diameter and wall')
                : null),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: DbNumField(_od, t('Dış çap (ops.)', 'Outer dia. (opt.)'), suffix: 'mm', onChanged: (_) => setState(() {}))),
          const SizedBox(width: 8),
          Expanded(child: DbNumField(_wall, t('Et kalınlığı (ops.)', 'Wall (opt.)'), suffix: 'mm', onChanged: (_) => setState(() {}))),
        ]),
      ]),
    );
  }
}

/// Sembol seçici sonucu: [symbol] null = türüne göre otomatik.
typedef SymbolPick = ({String? symbol});

/// Sembol adı (TR/EN); null → "Türüne göre".
String symbolName(T t, String? symbol) => symbol == null
    ? t('Türüne göre (otomatik)', 'By type (automatic)')
    : symbol == genericSymbol
        ? t('Genel kutu', 'Generic box')
        : fitById(symbol).name(t.isTr);

/// Çizim sembolü seçici: var olan izometrik semboller. İptalde null.
Future<SymbolPick?> showSymbolPicker(BuildContext context, {String? current, String? group}) =>
    showDbSheet<SymbolPick>(
      context: context,
      builder: (ctx) {
        final t = T.of(ctx);
        final cs = Theme.of(ctx).colorScheme;
        final ids = <String?>[null, genericSymbol, for (final f in fitCatalog) f.id];
        return DbFrame(
          title: t('Çizim sembolü', 'Drawing symbol'),
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 132, mainAxisExtent: 124, crossAxisSpacing: 8, mainAxisSpacing: 8),
            itemCount: ids.length,
            itemBuilder: (ctx, i) {
              final id = ids[i];
              final sel = id == current;
              return Semantics(
                button: true,
                selected: sel,
                child: Material(
                  color: sel ? cs.secondaryContainer.withValues(alpha: 0.5) : cs.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                          color: sel ? cs.secondary : cs.outlineVariant, width: sel ? 2 : 1)),
                  child: InkWell(
                    key: ValueKey('symbol-${id ?? 'auto'}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.pop<SymbolPick>(ctx, (symbol: id)),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        IsoGlyph(IsoSpec.user(id, group), size: 64),
                        const SizedBox(height: 4),
                        Expanded(
                          child: Text(symbolName(t, id),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.2)),
                        ),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );

/// Özel bağlantı elemanı formu (sabit K, Hooper 2K veya Darby 3K) ve çizim sembolü.
/// [group]: yeni kayıtta başlangıç türü.
Future<FittingRec?> showFittingForm(BuildContext context, {FittingRec? edit, String? group}) async {
  await _ensureLoaded();
  if (!context.mounted) return null;
  return showDbSheet<FittingRec>(context: context, builder: (ctx) => _FittingForm(edit: edit, group: group));
}

class _FittingForm extends StatefulWidget {
  const _FittingForm({this.edit, this.group});
  final FittingRec? edit;
  final String? group;
  @override
  State<_FittingForm> createState() => _FittingFormState();
}

class _FittingFormState extends State<_FittingForm> {
  final _tr = TextEditingController();
  final _en = TextEditingController();
  final _k = TextEditingController();
  final _k1 = TextEditingController();
  final _kinf = TextEditingController();
  final _ki = TextEditingController();
  final _kd = TextEditingController();
  late String _group = widget.group ?? 'valve';
  String? _symbol;
  String _method = 'K';
  bool _dia = true;
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _tr.text = e.tr;
      _en.text = e.en == e.tr ? '' : e.en;
      _group = e.group;
      _symbol = e.symbol;
      _method = e.method;
      _k.text = _plain(e.k);
      String p(String k) => e.params[k] is num ? _plain((e.params[k] as num).toDouble()) : '';
      _k1.text = p('k1');
      _kinf.text = p('kinf');
      _ki.text = p('ki');
      _kd.text = p('kd');
      _dia = (e.params['dia'] as bool?) ?? true;
    }
  }

  @override
  void dispose() {
    for (final c in [_tr, _en, _k, _k1, _kinf, _ki, _kd]) {
      c.dispose();
    }
    super.dispose();
  }

  FittingRec? _build() {
    final u = UserDb.instance;
    double? n(TextEditingController c) => parseNum(c.text);
    final id = widget.edit?.id ?? u.newId();
    final en = _en.text.trim().isEmpty ? _tr.text.trim() : _en.text.trim();
    switch (_method) {
      case 'K':
        final k = n(_k);
        if (k == null || k < 0) return null;
        return FittingRec(
            id: id, tr: _tr.text.trim(), en: en, group: _group, k: k, symbol: _symbol, user: true);
      case '2K':
        final k1 = n(_k1), kinf = n(_kinf);
        if (k1 == null || kinf == null || k1 < 0 || kinf < 0) return null;
        return FittingRec(
            id: id,
            tr: _tr.text.trim(),
            en: en,
            group: _group,
            k: kinf * (_dia ? 1 + 1 / 4.026 : 1),
            method: '2K',
            params: {'k1': k1, 'kinf': kinf, 'dia': _dia},
            symbol: _symbol,
            user: true);
      default:
        final k1 = n(_k1), ki = n(_ki), kd = n(_kd);
        if (k1 == null || ki == null || kd == null || k1 < 0 || ki < 0 || kd < 0) return null;
        return FittingRec(
            id: id,
            tr: _tr.text.trim(),
            en: en,
            group: _group,
            k: ki * (1 + kd / math.pow(4.0, 0.3)),
            method: '3K',
            params: {'k1': k1, 'ki': ki, 'kd': kd},
            symbol: _symbol,
            user: true);
    }
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    final rec = _build();
    if (_tr.text.trim().isEmpty || rec == null) return;
    await UserDb.instance.upsertFitting(rec);
    if (mounted) Navigator.pop(context, rec);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final bad = _tried && _build() == null;
    final err = bad ? t('Değerler geçerli ve ≥ 0 olmalı', 'Values must be valid and ≥ 0') : null;
    return DbFrame(
      title: widget.edit == null
          ? t('Özel bağlantı elemanı', 'Custom fitting')
          : t('Elemanı düzenle', 'Edit fitting'),
      footer: _formButtons(context, t, onSave: _save),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
        TextField(
            controller: _tr,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: t('Ad (Türkçe)', 'Name (Turkish)'),
                errorText: _tried && _tr.text.trim().isEmpty ? t('Ad gerekli', 'Name required') : null),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        TextField(
            controller: _en,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: t('Ad (İngilizce, isteğe bağlı)', 'Name (English, optional)'))),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _group,
          decoration: InputDecoration(labelText: t('Tür', 'Type')),
          items: [
            for (final g in Db.fittingGroups)
              DropdownMenuItem(value: g, child: Text(fittingGroupLabel(t, g)))
          ],
          onChanged: (v) => setState(() => _group = v ?? _group),
        ),
        const SizedBox(height: 12),
        ListTile(
          key: const ValueKey('fitting-symbol'),
          minTileHeight: 64,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12), side: BorderSide(color: cs.outline)),
          leading: IsoGlyph(IsoSpec.user(_symbol, _group), size: 48),
          title: Text(t('Çizim sembolü', 'Drawing symbol')),
          subtitle: Text(symbolName(t, _symbol)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final r = await showSymbolPicker(context, current: _symbol, group: _group);
            if (r != null && mounted) setState(() => _symbol = r.symbol);
          },
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'K', label: Text(t('Sabit K', 'Constant K'))),
            const ButtonSegment(value: '2K', label: Text('2K')),
            const ButtonSegment(value: '3K', label: Text('3K')),
          ],
          selected: {_method},
          onSelectionChanged: (s) => setState(() => _method = s.first),
        ),
        const SizedBox(height: 12),
        if (_method == 'K') DbNumField(_k, t('Kayıp katsayısı K', 'Loss coefficient K'), error: err),
        if (_method == '2K') ...[
          Row(children: [
            Expanded(child: DbNumField(_k1, 'K₁', error: err)),
            const SizedBox(width: 8),
            Expanded(child: DbNumField(_kinf, 'K∞')),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t('Çap terimi (1 + 1/D)', 'Diameter term (1 + 1/D)')),
            value: _dia,
            onChanged: (v) => setState(() => _dia = v),
          ),
          Text('K = K₁/Re + K∞·(1 + 1/D[in])',
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        ],
        if (_method == '3K') ...[
          Row(children: [
            Expanded(child: DbNumField(_k1, 'K₁', error: err)),
            const SizedBox(width: 8),
            Expanded(child: DbNumField(_ki, 'Kᵢ')),
            const SizedBox(width: 8),
            Expanded(child: DbNumField(_kd, 'K_d', suffix: 'in^0.3')),
          ]),
          const SizedBox(height: 8),
          Text('K = K₁/Re + Kᵢ·(1 + K_d/Dₙ^0.3)',
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        ],
        const SizedBox(height: 12),
        Text(
            t('K, kaynak boru (memba) hızına göredir.',
                'K refers to the upstream pipe velocity.'),
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
      ]),
    );
  }
}

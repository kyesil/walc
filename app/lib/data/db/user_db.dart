/// Kullanıcı tanımlı akışkan / boru / bağlantı elemanı kayıtları + son kullanılanlar.
///
/// `shared_preferences` anahtarı: `walc.userdb.v1` (JSON). Hiçbir yerde `main.dart`
/// değişikliği gerektirmez: seçiciler ve veritabanı sayfası [load] çağrısını bekler.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// İçe aktarma sonucu. [items]: genel kullanıcı deposuna (gaz, pompa …) alınan kayıt sayısı.
typedef UserDbImportResult =
    ({int fluids, int materials, int fittings, int items, int skipped});

class UserDb extends ChangeNotifier {
  UserDb._();

  /// Uygulama genelinde tek örnek.
  static final UserDb instance = UserDb._();

  /// Test için bağımsız örnek.
  @visibleForTesting
  factory UserDb.forTest() => UserDb._();

  static const prefsKey = 'walc.userdb.v1';
  static const _maxRecents = 12;

  /// Genel kayıt deposu anahtarları (`Store.getPref/setPref` anahtarları; saklama
  /// `SharedPreferences` içinde `kv.<anahtar>` olur): `tool.userdb.items.<tür>` kayıt
  /// listesi, `tool.userdb.kinds` tür dizini.
  static const prefsKeyPrefix = 'tool.userdb.items.';
  static const prefsKindsKey = 'tool.userdb.kinds';

  /// Geçerli tür adı: küçük harfle başlar, en çok 32 karakter (`gas`, `pump` …).
  static final RegExp kindPattern = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

  final List<FluidRec> _fluids = [];
  final List<PipeMaterial> _materials = [];
  final Map<String, List<PipeSize>> _sizes = {};
  final List<FittingRec> _fittings = [];
  final Map<String, List<String>> _recents = {'fluid': [], 'material': [], 'fitting': []};
  final Map<String, List<Map<String, dynamic>>> _items = {};

  // Genel deponun saklama arka ucu: [attachPrefs] ile Store, aksi halde SharedPreferences.
  Object? Function(String key)? _prefGet;
  void Function(String key, Object? value)? _prefSet;
  SharedPreferences? _sp;

  Future<void>? _loading;
  bool _loaded = false;
  int _idCounter = 0;

  bool get loaded => _loaded;

  /// Yükler; ilk çağrıdan sonra aynı Future döner (idempotent).
  Future<void> load() => _loading ??= _doLoad();

  Future<void> _doLoad() async {
    try {
      final p = await SharedPreferences.getInstance();
      _sp = p;
      final s = p.getString(prefsKey);
      if (s != null && s.isNotEmpty) {
        _applyJson(s, replace: true, includeRecents: true);
      }
    } catch (_) {
      // bozuk kayıt: boş başla
    }
    try {
      _loadItems();
    } catch (_) {
      // bozuk genel depo: boş başla
    }
    _loaded = true;
    notifyListeners();
  }

  // ---- okuma

  List<FluidRec> get fluids => List.unmodifiable(_fluids);
  List<PipeMaterial> get materials => List.unmodifiable(_materials);
  List<FittingRec> get fittings => List.unmodifiable(_fittings);
  List<PipeSize> sizesOf(String materialId) =>
      List.unmodifiable(_sizes[materialId] ?? const <PipeSize>[]);

  bool get isEmpty =>
      _fluids.isEmpty && _materials.isEmpty && _fittings.isEmpty && _items.values.every((l) => l.isEmpty);
  int get count =>
      _fluids.length +
      _materials.length +
      _fittings.length +
      _items.values.fold(0, (a, l) => a + l.length);

  /// Son kullanılanlar (`fluid` | `material` | `fitting`), en yenisi başta.
  List<String> recents(String kind) => List.unmodifiable(_recents[kind] ?? const []);

  /// Yeni kullanıcı kimliği (`u-…`).
  String newId() =>
      'u-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_idCounter++).toRadixString(36)}';

  // ---- yazma

  Future<void> pushRecent(String kind, String id) async {
    final l = _recents.putIfAbsent(kind, () => []);
    l.remove(id);
    l.insert(0, id);
    if (l.length > _maxRecents) l.removeRange(_maxRecents, l.length);
    notifyListeners();
    await _save();
  }

  Future<void> upsertFluid(FluidRec r) async {
    final rec = r.user ? r : _asUserFluid(r);
    _replace(_fluids, rec, (x) => x.id == rec.id);
    await _changed();
  }

  Future<void> deleteFluid(String id) async {
    _fluids.removeWhere((x) => x.id == id);
    _recents['fluid']?.remove(id);
    await _changed();
  }

  Future<void> upsertMaterial(PipeMaterial m, List<PipeSize> sizes) async {
    _putMaterial(m, sizes);
    await _changed();
  }

  void _putMaterial(PipeMaterial m, List<PipeSize> sizes) {
    final ok = [
      for (final s in sizes)
        PipeSize(
            materialId: m.id,
            nominal: s.nominal,
            dnMm: s.dnMm,
            idMm: s.idMm,
            odMm: s.odMm,
            wallMm: s.wallMm,
            weightKgM: s.weightKgM)
    ]..sort((a, b) => a.idMm.compareTo(b.idMm));
    _sizes[m.id] = ok;
    final rec = PipeMaterial(
      id: m.id,
      tr: m.tr,
      en: m.en,
      group: m.group,
      schedule: m.schedule,
      roughMm: m.roughMm,
      standard: m.standard,
      user: true,
      source: 'user',
      sizeCount: ok.length,
    );
    _replace(_materials, rec, (x) => x.id == rec.id);
  }

  Future<void> deleteMaterial(String id) async {
    _materials.removeWhere((x) => x.id == id);
    _sizes.remove(id);
    _recents['material']?.remove(id);
    await _changed();
  }

  Future<void> upsertFitting(FittingRec r) async {
    final rec = _asUserFitting(r);
    _replace(_fittings, rec, (x) => x.id == rec.id);
    await _changed();
  }

  FittingRec _asUserFitting(FittingRec r) => r.user
      ? r
      : FittingRec(
          id: r.id,
          tr: r.tr,
          en: r.en,
          group: r.group,
          sizeLabel: r.sizeLabel,
          k: r.k,
          method: r.method,
          params: r.params,
          symbol: r.symbol,
          user: true);

  Future<void> deleteFitting(String id) async {
    _fittings.removeWhere((x) => x.id == id);
    _recents['fitting']?.remove(id);
    await _changed();
  }

  /// Tüm kullanıcı kayıtlarını siler.
  Future<void> clear() async {
    _fluids.clear();
    _materials.clear();
    _sizes.clear();
    _fittings.clear();
    for (final l in _recents.values) {
      l.clear();
    }
    _items.clear();
    await _changed(items: true);
  }

  /// Birden çok akışkanı tek kayıtta ekler/günceller (CSV içe aktarma).
  Future<void> upsertFluids(List<FluidRec> list) async {
    for (final r in list) {
      final rec = r.user ? r : _asUserFluid(r);
      _replace(_fluids, rec, (x) => x.id == rec.id);
    }
    await _changed();
  }

  /// Birden çok boru malzemesini (ölçüleriyle) tek kayıtta ekler/günceller.
  Future<void> upsertMaterials(
      List<({PipeMaterial material, List<PipeSize> sizes})> list) async {
    for (final e in list) {
      _putMaterial(e.material, e.sizes);
    }
    await _changed();
  }

  /// Birden çok bağlantı elemanını tek kayıtta ekler/günceller.
  Future<void> upsertFittings(List<FittingRec> list) async {
    for (final r in list) {
      _replace(_fittings, _asUserFitting(r), (x) => x.id == r.id);
    }
    await _changed();
  }

  FluidRec _asUserFluid(FluidRec r) => FluidRec(
      id: r.id,
      tr: r.tr,
      en: r.en,
      group: r.group,
      tempC: r.tempC,
      rho: r.rho,
      mu: r.mu,
      pvPa: r.pvPa,
      user: true,
      formula: r.formula,
      points: r.points);

  void _replace<T>(List<T> l, T rec, bool Function(T) test) {
    final i = l.indexWhere(test);
    if (i >= 0) {
      l[i] = rec;
    } else {
      l.add(rec);
    }
  }

  Future<void> _changed({bool items = false}) async {
    notifyListeners();
    await _save();
    if (items) await _saveItems();
  }

  // ---- genel kullanıcı deposu (kullanıcı gazları, pompaları …)

  /// Şu an en az bir kaydı olan türler.
  List<String> get itemKinds =>
      List.unmodifiable([for (final e in _items.entries) if (e.value.isNotEmpty) e.key]);

  /// [kind] türündeki kayıt sayısı.
  int itemCount(String kind) => _items[kind]?.length ?? 0;

  /// [kind] türündeki kayıtların kopyaları (ekleme sırasıyla). Henüz yüklenmediyse
  /// ya da tür yoksa boş. Önce `await load()` çağırın.
  List<Map<String, dynamic>> items(String kind) =>
      [for (final x in _items[kind] ?? const <Map<String, dynamic>>[]) _copyItem(x)];

  /// Kimliği [id] olan kaydın kopyası; yoksa null.
  Map<String, dynamic>? item(String kind, String id) {
    for (final x in _items[kind] ?? const <Map<String, dynamic>>[]) {
      if (x['id'] == id) return _copyItem(x);
    }
    return null;
  }

  /// Yeni kayıt ekler. `data['id']` yoksa `u-…` kimliği atanır. Tür geçersizse, veri
  /// JSON-güvenli değilse ya da kimlik bu türde zaten varsa [ArgumentError].
  /// Saklanan kopyayı (kimlikli) döner.
  Future<Map<String, dynamic>> addItem(String kind, Map<String, dynamic> data) async {
    _checkKind(kind);
    if (!_loaded) await load();
    final it = _cleanItem(data);
    if (it == null) throw ArgumentError.value(data, 'data', 'JSON-safe map required');
    if ((it['id'] as String?)?.isNotEmpty != true) it['id'] = newId();
    final list = _items.putIfAbsent(kind, () => []);
    if (list.any((x) => x['id'] == it['id'])) {
      throw ArgumentError.value(it['id'], 'data.id', 'id already exists in "$kind"');
    }
    list.add(it);
    await _itemsChanged();
    return _copyItem(it);
  }

  /// Kaydın tamamını [data] ile değiştirir (kimlik [id] kalır). Kayıt yoksa false.
  Future<bool> updateItem(String kind, String id, Map<String, dynamic> data) async {
    _checkKind(kind);
    if (!_loaded) await load();
    final it = _cleanItem(data);
    if (it == null) throw ArgumentError.value(data, 'data', 'JSON-safe map required');
    it['id'] = id;
    final list = _items[kind];
    final i = list?.indexWhere((x) => x['id'] == id) ?? -1;
    if (list == null || i < 0) return false;
    list[i] = it;
    await _itemsChanged();
    return true;
  }

  /// Kimlik yoksa ya da bilinmiyorsa ekler, varsa değiştirir. Saklanan kopyayı döner.
  Future<Map<String, dynamic>> upsertItem(String kind, Map<String, dynamic> data) async {
    final id = data['id'];
    if (id is String && id.isNotEmpty && item(kind, id) != null) {
      await updateItem(kind, id, data);
      return item(kind, id)!;
    }
    return addItem(kind, data);
  }

  /// Kaydı siler; yoksa false.
  Future<bool> removeItem(String kind, String id) async {
    _checkKind(kind);
    if (!_loaded) await load();
    final list = _items[kind];
    final n = list?.length ?? 0;
    list?.removeWhere((x) => x['id'] == id);
    if (list == null || list.length == n) return false;
    await _itemsChanged();
    return true;
  }

  /// Bir türdeki tüm kayıtları siler.
  Future<void> clearItems(String kind) async {
    _checkKind(kind);
    if (!_loaded) await load();
    if (_items.remove(kind) != null) await _itemsChanged();
  }

  /// Genel deponun saklamasını [get]/[set] çiftine bağlar (örn. `store.getPref` /
  /// `store.setPref`). Bağlanmazsa aynı `kv.<anahtar>` düzeniyle doğrudan
  /// `SharedPreferences` kullanılır (Store ile uyumlu). Arka ucun bildiği türler
  /// bellekteki yerine geçer; arka ucun bilmediği bellekteki türler ona yazılır.
  void attachPrefs(
      {required Object? Function(String key) get,
      required void Function(String key, Object? value) set}) {
    _prefGet = get;
    _prefSet = set;
    try {
      _loadItems(keepMissing: true);
    } catch (_) {
      // bozuk veri: bellekteki kalır
    }
    _writeItems();
    notifyListeners();
  }

  void _checkKind(String kind) {
    if (!kindPattern.hasMatch(kind)) {
      throw ArgumentError.value(kind, 'kind', 'must match ${kindPattern.pattern}');
    }
  }

  /// JSON-güvenli derin kopya; `id` yoksa/boşsa alan eklenmez. Geçersizse null.
  Map<String, dynamic>? _cleanItem(Map data) {
    try {
      final c = jsonDecode(jsonEncode(data));
      if (c is! Map<String, dynamic>) return null;
      final id = c['id'];
      if (id != null && id is! String) return null;
      return c;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _copyItem(Map<String, dynamic> x) =>
      jsonDecode(jsonEncode(x)) as Map<String, dynamic>;

  Object? _readKey(String key) {
    final g = _prefGet;
    if (g != null) return g(key);
    final raw = _sp?.getString('kv.$key');
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeKey(String key, Object? value) async {
    final w = _prefSet;
    if (w != null) {
      w(key, value);
      return;
    }
    final sp = _sp ??= await SharedPreferences.getInstance();
    if (value == null) {
      await sp.remove('kv.$key');
    } else {
      await sp.setString('kv.$key', jsonEncode(value));
    }
  }

  final Set<String> _persistedKinds = {};

  void _loadItems({bool keepMissing = false}) {
    final kinds = <String>{};
    final idx = _readKey(prefsKindsKey);
    if (idx is List) {
      for (final k in idx) {
        if (k is String) kinds.add(k);
      }
    }
    if (_prefGet == null) {
      final prefix = 'kv.$prefsKeyPrefix';
      for (final k in _sp?.getKeys() ?? const <String>{}) {
        if (k.startsWith(prefix)) kinds.add(k.substring(prefix.length));
      }
    }
    if (!keepMissing) _items.clear();
    for (final kind in kinds) {
      if (!kindPattern.hasMatch(kind)) continue;
      final raw = _readKey('$prefsKeyPrefix$kind');
      if (raw is! List) continue;
      final list = <Map<String, dynamic>>[];
      for (final x in raw) {
        final it = x is Map ? _cleanItem(x) : null;
        if (it != null && (it['id'] as String?)?.isNotEmpty == true) list.add(it);
      }
      if (list.isNotEmpty) _items[kind] = list;
      _persistedKinds.add(kind);
    }
  }

  Future<void> _itemsChanged() async {
    notifyListeners();
    await _saveItems();
  }

  void _writeItems() => unawaited(_saveItems());

  Future<void> _saveItems() async {
    try {
      final live = [for (final e in _items.entries) if (e.value.isNotEmpty) e.key]..sort();
      for (final kind in live) {
        await _writeKey('$prefsKeyPrefix$kind', _items[kind]);
      }
      for (final kind in _persistedKinds.difference(live.toSet())) {
        await _writeKey('$prefsKeyPrefix$kind', null);
      }
      _persistedKinds
        ..clear()
        ..addAll(live);
      await _writeKey(prefsKindsKey, live.isEmpty ? null : live);
    } catch (_) {
      // depolama kullanılamıyor: bellekte kalır
    }
  }

  // ---- JSON

  Map<String, dynamic> _toMap({bool recents = false, bool items = false}) => {
        'v': 1,
        'fluids': [for (final f in _fluids) f.toJson()],
        'materials': [
          for (final m in _materials)
            {...m.toJson(), 'sizes': [for (final s in sizesOf(m.id)) s.toJson()]}
        ],
        'fittings': [for (final f in _fittings) f.toJson()],
        if (items)
          'items': {
            for (final e in _items.entries)
              if (e.value.isNotEmpty) e.key: [for (final x in e.value) _copyItem(x)]
          },
        if (recents) 'recents': _recents,
      };

  /// Dışa aktarma metni (paylaşılabilir JSON; genel kayıt deposu `items` anahtarında,
  /// son kullanılanlar dahil değil).
  String exportJson() => const JsonEncoder.withIndent('  ').convert(_toMap(items: true));

  /// JSON metnini içe aktarır. Aynı kimlikli kayıtların üzerine yazılır.
  /// Biçim geçersizse [FormatException] fırlatır.
  Future<UserDbImportResult> importJson(String text, {bool replace = false}) async {
    if (!_loaded) await load();
    final r = _applyJson(text, replace: replace, includeRecents: false);
    await _changed(items: true);
    return r;
  }

  UserDbImportResult _applyJson(String text,
      {required bool replace, required bool includeRecents}) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      throw const FormatException('JSON');
    }
    if (root is! Map) throw const FormatException('JSON');
    if (replace) {
      _fluids.clear();
      _materials.clear();
      _sizes.clear();
      _fittings.clear();
      if (!includeRecents) _items.clear();
    }
    var nf = 0, nm = 0, nt = 0, ni = 0, skipped = 0;
    for (final x in (root['fluids'] as List? ?? const [])) {
      final f = FluidRec.fromJson(x);
      if (f == null) {
        skipped++;
        continue;
      }
      _replace(_fluids, f, (e) => e.id == f.id);
      nf++;
    }
    for (final x in (root['materials'] as List? ?? const [])) {
      if (x is! Map) {
        skipped++;
        continue;
      }
      final id = x['id'];
      final sizes = <PipeSize>[
        if (id is String)
          for (final s in (x['sizes'] as List? ?? const []))
            ?PipeSize.fromJson(id, s)
      ]..sort((a, b) => a.idMm.compareTo(b.idMm));
      final m = PipeMaterial.fromJson(x, sizeCount: sizes.length);
      if (m == null) {
        skipped++;
        continue;
      }
      _sizes[m.id] = sizes;
      _replace(_materials, m, (e) => e.id == m.id);
      nm++;
    }
    for (final x in (root['fittings'] as List? ?? const [])) {
      final f = FittingRec.fromJson(x);
      if (f == null) {
        skipped++;
        continue;
      }
      _replace(_fittings, f, (e) => e.id == f.id);
      nt++;
    }
    final rawItems = root['items'];
    if (!includeRecents && rawItems is Map) {
      for (final e in rawItems.entries) {
        final kind = e.key;
        final list = e.value;
        if (kind is! String || !kindPattern.hasMatch(kind) || list is! List) {
          skipped += list is List ? list.length : 1;
          continue;
        }
        for (final x in list) {
          final it = x is Map ? _cleanItem(x) : null;
          if (it == null) {
            skipped++;
            continue;
          }
          if ((it['id'] as String?)?.isNotEmpty != true) it['id'] = newId();
          _replace(_items.putIfAbsent(kind, () => []), it, (o) => o['id'] == it['id']);
          ni++;
        }
      }
    }
    if (includeRecents && root['recents'] is Map) {
      final rm = root['recents'] as Map;
      for (final k in _recents.keys) {
        final l = rm[k];
        if (l is List) {
          _recents[k] = [for (final e in l) if (e is String) e].take(_maxRecents).toList();
        }
      }
    }
    return (fluids: nf, materials: nm, fittings: nt, items: ni, skipped: skipped);
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(prefsKey, jsonEncode(_toMap(recents: true)));
    } catch (_) {
      // depolama kullanılamıyor: bellekte kalır
    }
  }
}

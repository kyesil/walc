import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_info.dart';
import '../core/model.dart';
import '../core/settings.dart';

const _apiDefine = String.fromEnvironment('API_BASE');

/// Web'de aynı origin, mobilde yayın alan adı.
String get apiBase {
  if (_apiDefine.isNotEmpty) return _apiDefine;
  if (kIsWeb) return Uri.base.origin;
  return siteUrl;
}

class ApiException implements Exception {
  final int status;
  final String code;
  ApiException(this.status, this.code);
  @override
  String toString() => code;
}

class Workspace {
  final String id;
  final String name;
  final String role; // owner | editor | viewer
  const Workspace(this.id, this.name, this.role);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'role': role};
  factory Workspace.fromJson(Map<String, dynamic> j) => Workspace(
      j['id'] as String, j['name'] as String? ?? '', j['role'] as String? ?? 'viewer');
  bool get canEdit => role == 'owner' || role == 'editor';
}

enum SyncState { idle, syncing, offline, error }

/// Uygulama durumu: yerel depolama (offline-first) + isteğe bağlı senkron.
class Store extends ChangeNotifier {
  late SharedPreferences _prefs;
  final List<Project> _projects = [];
  List<Workspace> workspaces = [];
  String currentWs = 'local';
  String? token;
  String userEmail = '';
  String userName = '';
  Map<String, int> _revs = {};
  SyncState syncState = SyncState.idle;
  DateTime? lastSync;
  PipeSpec lastSpec = PipeSpec('steel_sch40', 'DN50');
  List<String> recentFits = [];

  /// Uygulama ayarları (birimler, ondalıklar, rapor seçenekleri…). Değiştirince [saveSettings].
  AppSettings settings = AppSettings();

  /// Son kullanılan modül/araç kimlikleri (en yeni başta).
  List<String> recentModules = [];
  Timer? _saveTimer;
  Timer? _syncTimer;
  bool _syncing = false;

  bool get loggedIn => token != null;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      final raw = _prefs.getString('projects');
      if (raw != null) {
        for (final j in jsonDecode(raw) as List) {
          try {
            _projects.add(Project.fromJson(Map<String, dynamic>.from(j as Map)));
          } catch (e) {
            debugPrint('project load error: $e'); // bozuk tek kayıt diğerlerini engellemesin
          }
        }
      }
      token = _prefs.getString('token');
      userEmail = _prefs.getString('userEmail') ?? '';
      userName = _prefs.getString('userName') ?? '';
      currentWs = _prefs.getString('currentWs') ?? 'local';
      final ws = _prefs.getString('workspaces');
      if (ws != null) {
        workspaces = [
          for (final j in jsonDecode(ws) as List)
            Workspace.fromJson(Map<String, dynamic>.from(j as Map))
        ];
      }
      final revs = _prefs.getString('revs');
      if (revs != null) {
        _revs = Map<String, dynamic>.from(jsonDecode(revs) as Map)
            .map((k, v) => MapEntry(k, (v as num).toInt()));
      }
      final ls = _prefs.getString('lastSpec');
      if (ls != null) {
        lastSpec = PipeSpec.fromJson(Map<String, dynamic>.from(jsonDecode(ls) as Map));
      }
      recentFits = _prefs.getStringList('recentFits') ?? [];
      recentModules = _prefs.getStringList('recentModules') ?? [];
      final st = _prefs.getString('settings');
      if (st != null) {
        settings = AppSettings.fromJson(Map<String, dynamic>.from(jsonDecode(st) as Map));
      }
    } catch (e) {
      debugPrint('load error: $e');
    }
    if (currentWs != 'local' && workspace(currentWs) == null) currentWs = 'local';
    _purgeExpired();
    notifyListeners();
    if (loggedIn) unawaited(sync());
  }

  // ---- projeler ----

  /// Silinen kayıt bu kadar gün çöp kutusunda kalır.
  static const trashDays = 30;
  static const _trashMs = trashDays * 24 * 60 * 60 * 1000;

  /// Çöp kutusundaki kayıtlar (bu çalışma alanı, en son silinen başta). Silinen kaydın
  /// [Project.updatedAt] değeri silinme anıdır.
  List<Project> get trashedProjects {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _projects
        .where((p) => p.deleted && !p.purged && p.workspaceId == currentWs && now - p.updatedAt < _trashMs)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  /// Çöp kutusunda kalan gün (en az 1).
  int trashDaysLeft(Project p) {
    final left = _trashMs - (DateTime.now().millisecondsSinceEpoch - p.updatedAt);
    return (left / (24 * 60 * 60 * 1000)).ceil().clamp(1, trashDays);
  }

  /// Süresi dolan ve kalıcı silinen kayıtları cihazdan atar (gönderilmeyi bekleyenler kalır).
  void _purgeExpired() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _projects.removeWhere((p) => p.deleted && !p.dirty && (p.purged || now - p.updatedAt >= _trashMs));
  }

  List<Project> get visibleProjects {
    final list = _projects
        .where((p) => !p.deleted && p.workspaceId == currentWs)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  int get dirtyCount =>
      _projects.where((p) => p.dirty && p.workspaceId != 'local').length;

  Project? byId(String id) {
    for (final p in _projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  Workspace? workspace(String id) {
    for (final w in workspaces) {
      if (w.id == id) return w;
    }
    return null;
  }

  bool canEdit(Project p) =>
      p.workspaceId == 'local' || (workspace(p.workspaceId)?.canEdit ?? false);

  bool get canCreate => currentWs == 'local' || (workspace(currentWs)?.canEdit ?? false);

  /// Yeni proje. [module]: friction | single | gas | network | pump | channel | tank.
  /// [ext] derin kopyalanır.
  Project create(String name, {String module = 'friction', Map<String, dynamic>? ext}) {
    final p = Project(
      name: name,
      workspaceId: currentWs,
      module: module,
      startSpec: lastSpec.copy(),
      ext: ext == null ? null : deepCopyJson(ext),
    );
    _projects.add(p);
    touch(p);
    return p;
  }

  // ---- boş yeni kayıt ----
  // "Yeni" ile açılan kaydın ilk hali. Kullanıcı hiçbir şey değiştirmeden çıkarsa
  // kayıt silinir; ad, not veya hesap verisi değiştiyse kalır.
  final Map<String, String> _fresh = {};

  String _signature(Project p) => jsonEncode([p.name, p.dataJson()]);

  /// [p] yeni ve henüz dokunulmamış: çıkışta değişmemişse [discardIfUntouched] siler.
  void markFresh(Project p) => _fresh[p.id] = _signature(p);

  bool isFresh(String id) => _fresh.containsKey(id);

  /// Yeni açılmış kayıt hiç değişmediyse kalıcı olarak siler (geri al yok); silindiyse true.
  bool discardIfUntouched(String id) {
    final sig = _fresh.remove(id);
    final p = byId(id);
    if (sig == null || p == null || p.deleted) return false;
    if (_signature(p) != sig) return false;
    purge(p);
    return true;
  }

  /// Değişikliği işaretle, yerelde sakla, senkronu planla.
  void touch(Project p) {
    p.updatedAt = DateTime.now().millisecondsSinceEpoch;
    p.dirty = true;
    p.updatedBy = userEmail;
    notifyListeners();
    _persistSoon();
    if (loggedIn && p.workspaceId != 'local') {
      _syncTimer?.cancel();
      _syncTimer = Timer(const Duration(seconds: 3), sync);
    }
  }

  /// Çöp kutusuna taşır; [trashDays] gün içinde [restore] ile geri gelir.
  void remove(Project p) {
    _fresh.remove(p.id);
    p.deleted = true;
    touch(p);
  }

  void restore(Project p) {
    if (!_projects.contains(p)) _projects.add(p);
    p
      ..deleted = false
      ..purged = false;
    touch(p);
  }

  /// Kalıcı siler: cihazdaki kayıt hemen gider, bulut kaydı sunucuya silindi olarak gönderilir.
  void purge(Project p) {
    _fresh.remove(p.id);
    if (p.workspaceId == 'local') {
      _projects.remove(p);
      notifyListeners();
      _persistSoon();
    } else {
      p
        ..deleted = true
        ..purged = true;
      touch(p);
    }
  }

  /// Bu çalışma alanının çöp kutusunu boşaltır.
  void emptyTrash() {
    for (final p in trashedProjects) {
      purge(p);
    }
  }

  Project duplicate(Project p, String suffix) {
    final c = Project.fromJson(p.toJson())
      ..id = newId()
      ..name = '${p.name} $suffix'
      ..workspaceId = currentWs;
    _projects.add(c);
    touch(c);
    return c;
  }

  /// Projeyi başka çalışma alanına taşır (yerel -> bulut dahil).
  void move(Project p, String wsId) {
    if (p.workspaceId == wsId) return;
    if (p.workspaceId != 'local') {
      // eski alanda silindi olarak işaretle, yeni kimlikle kopyala
      final c = Project.fromJson(p.toJson())
        ..id = newId()
        ..workspaceId = wsId;
      _projects.add(c);
      p.deleted = true;
      touch(p);
      touch(c);
    } else {
      p.workspaceId = wsId;
      touch(p);
    }
  }

  void setWorkspace(String id) {
    currentWs = id;
    _prefs.setString('currentWs', id);
    notifyListeners();
    if (id != 'local') unawaited(sync());
  }

  void rememberSpec(PipeSpec s) {
    lastSpec = s.copy();
    _prefs.setString('lastSpec', jsonEncode(s.toJson()));
  }

  void rememberFit(String id) {
    recentFits
      ..remove(id)
      ..insert(0, id);
    if (recentFits.length > 6) recentFits = recentFits.sublist(0, 6);
    _prefs.setStringList('recentFits', recentFits);
  }

  // ---- ayarlar ve küçük tercihler ----

  /// Ayarları kaydeder ve dinleyicileri uyarır.
  void saveSettings() {
    _prefs.setString('settings', jsonEncode(settings.toJson()));
    notifyListeners();
  }

  /// `store.updateSettings((s) => s.system = 'imperial')`.
  void updateSettings(void Function(AppSettings s) change) {
    change(settings);
    saveSettings();
  }

  /// Modül/araç açıldığında çağrılır (ana sayfada "son kullanılanlar").
  void rememberModule(String id) {
    recentModules
      ..remove(id)
      ..insert(0, id);
    if (recentModules.length > 8) recentModules = recentModules.sublist(0, 8);
    _prefs.setStringList('recentModules', recentModules);
  }

  /// Araçlar için basit kalıcı anahtar-değer (JSON-güvenli değer). Anahtara `tool.` öneki önerilir.
  Object? getPref(String key) {
    final raw = _prefs.getString('kv.$key');
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// [value] null ise siler.
  void setPref(String key, Object? value) {
    if (value == null) {
      _prefs.remove('kv.$key');
    } else {
      _prefs.setString('kv.$key', jsonEncode(value));
    }
  }

  void _persistSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), persist);
  }

  Future<void> persist() async {
    _saveTimer?.cancel();
    await _prefs.setString(
        'projects', jsonEncode([for (final p in _projects) p.toJson()]));
  }

  // ---- API ----

  Future<Map<String, dynamic>> _call(String method, String path,
      [Map<String, dynamic>? body]) async {
    final uri = Uri.parse('$apiBase/api/v1$path');
    final headers = {
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    };
    final http.Response r;
    if (method == 'GET') {
      r = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    } else {
      r = await http
          .post(uri, headers: headers, body: jsonEncode(body ?? {}))
          .timeout(const Duration(seconds: 20));
    }
    Map<String, dynamic> j = {};
    try {
      j = Map<String, dynamic>.from(jsonDecode(utf8.decode(r.bodyBytes)) as Map);
    } catch (_) {}
    if (r.statusCode >= 400) {
      throw ApiException(r.statusCode, j['error'] as String? ?? 'http_${r.statusCode}');
    }
    return j;
  }

  Future<void> auth(String email, String password, {String? name}) async {
    final j = await _call('POST', name == null ? '/auth/login' : '/auth/register',
        {'email': email, 'password': password, 'name': ?name});
    token = j['token'] as String;
    final u = Map<String, dynamic>.from(j['user'] as Map);
    userEmail = u['email'] as String? ?? email;
    userName = u['name'] as String? ?? '';
    await _prefs.setString('token', token!);
    await _prefs.setString('userEmail', userEmail);
    await _prefs.setString('userName', userName);
    notifyListeners();
    await sync();
    if (currentWs == 'local' && workspaces.isNotEmpty) setWorkspace(workspaces.first.id);
  }

  Future<void> logout() async {
    token = null;
    userEmail = '';
    userName = '';
    workspaces = [];
    _revs = {};
    currentWs = 'local';
    // buluttan gelen ve bekleyen değişikliği olmayan kopyaları cihazdan kaldır
    _projects.removeWhere((p) => p.workspaceId != 'local' && !p.dirty);
    for (final k in ['token', 'userEmail', 'userName', 'workspaces', 'revs', 'currentWs']) {
      await _prefs.remove(k);
    }
    syncState = SyncState.idle;
    notifyListeners();
    await persist();
  }

  /// Hesabı sunucudan kalıcı siler; cihazda yalnız "Bu cihaz" alanındaki projeler kalır.
  Future<void> deleteAccount(String password) async {
    await _call('POST', '/me/delete', {'password': password});
    _projects.removeWhere((p) => p.workspaceId != 'local');
    await logout();
  }

  Future<Workspace> createWorkspace(String name) async {
    final j = await _call('POST', '/workspaces', {'name': name});
    final w = Workspace.fromJson(j);
    workspaces = [...workspaces, w];
    await _prefs.setString(
        'workspaces', jsonEncode([for (final x in workspaces) x.toJson()]));
    notifyListeners();
    return w;
  }

  /// Bekleyen değişiklikleri gönderir, sunucudaki yenilikleri alır.
  Future<void> sync() async {
    if (!loggedIn || _syncing) return;
    _syncing = true;
    syncState = SyncState.syncing;
    notifyListeners();
    try {
      final me = await _call('GET', '/me');
      workspaces = [
        for (final j in me['workspaces'] as List)
          Workspace.fromJson(Map<String, dynamic>.from(j as Map))
      ];
      await _prefs.setString(
          'workspaces', jsonEncode([for (final x in workspaces) x.toJson()]));
      if (currentWs != 'local' && workspace(currentWs) == null) currentWs = 'local';

      for (final w in workspaces) {
        final pending = _projects
            .where((p) => p.workspaceId == w.id && p.dirty)
            .toList();
        final sentAt = {for (final p in pending) p.id: p.updatedAt};
        final j = await _call('POST', '/sync', {
          'workspaceId': w.id,
          'since': _revs[w.id] ?? 0,
          'changes': [
            if (w.canEdit)
              for (final p in pending)
                {
                  'id': p.id,
                  'name': p.name,
                  'updatedAt': p.updatedAt,
                  'deleted': p.deleted,
                  'data': p.dataJson(),
                }
          ],
        });
        for (final c in j['changes'] as List) {
          _applyRemote(w.id, Map<String, dynamic>.from(c as Map), sentAt);
        }
        // gönderilip yanıtta dönmeyenler (sunucudaki daha yeni) de temiz sayılır
        for (final p in pending) {
          if (p.updatedAt == sentAt[p.id]) p.dirty = false;
        }
        _revs[w.id] = (j['rev'] as num).toInt();
      }
      _purgeExpired();
      // artık üyesi olunmayan alanların kopyalarını temizle
      _projects.removeWhere(
          (p) => p.workspaceId != 'local' && workspace(p.workspaceId) == null && !p.dirty);
      await _prefs.setString('revs', jsonEncode(_revs));
      await persist();
      lastSync = DateTime.now();
      syncState = SyncState.idle;
    } on ApiException catch (e) {
      if (e.status == 401) {
        token = null;
        await _prefs.remove('token');
        syncState = SyncState.idle;
      } else {
        syncState = SyncState.error;
      }
    } catch (_) {
      syncState = SyncState.offline; // ağ yok: yerelde çalışmaya devam
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  void _applyRemote(String wsId, Map<String, dynamic> c, Map<String, int> sentAt) {
    final id = c['id'] as String;
    final remoteAt = (c['updatedAt'] as num).toInt();
    final local = byId(id);
    if (local != null) {
      // gönderimden sonra yerelde yeniden düzenlendiyse yerel kalır
      final editedSinceSend = local.dirty && local.updatedAt != sentAt[id];
      if (editedSinceSend && local.updatedAt > remoteAt) return;
    }
    final data = Map<String, dynamic>.from(c['data'] as Map? ?? const {});
    final deleted = c['deleted'] == true;
    // Silinen kayıt çöp kutusuna gider. Eski sunucu silinen kaydın verisini boş
    // gönderir: o zaman yerel kopyanın verisi korunur, yerel kopya yoksa gösterilecek bir şey yoktur.
    if (deleted && data.isEmpty) {
      if (local == null) return;
      local
        ..deleted = true
        ..updatedAt = remoteAt
        ..dirty = false;
      return;
    }
    final p = local ?? Project(id: id);
    p
      ..workspaceId = wsId
      ..name = c['name'] as String? ?? ''
      ..updatedAt = remoteAt
      ..updatedBy = c['updatedBy'] as String? ?? ''
      ..dirty = false
      ..applyData(data)
      ..deleted = deleted;
    if (local == null) _projects.add(p);
  }
}

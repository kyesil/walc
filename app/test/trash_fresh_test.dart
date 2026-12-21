// Çöp kutusu (30 gün), boş yeni kaydın atılması ve not alanı.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/model.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/project_widgets.dart';

Future<Store> _store([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final s = Store();
  await s.load();
  return s;
}

void main() {
  test('silinen kayıt çöp kutusuna gider ve geri yüklenir', () async {
    final s = await _store();
    final p = s.create('Hat 1');
    s.remove(p);
    expect(s.visibleProjects, isEmpty);
    expect(s.trashedProjects.map((x) => x.id), [p.id]);
    expect(s.trashDaysLeft(p), Store.trashDays);
    s.restore(p);
    expect(s.visibleProjects.map((x) => x.id), [p.id]);
    expect(s.trashedProjects, isEmpty);
  });

  test('kalıcı silme ve çöpü boşaltma', () async {
    final s = await _store();
    final a = s.create('A'), b = s.create('B');
    s
      ..remove(a)
      ..remove(b);
    s.purge(a);
    expect(s.byId(a.id), isNull);
    expect(s.trashedProjects.map((x) => x.id), [b.id]);
    s.emptyTrash();
    expect(s.trashedProjects, isEmpty);
    expect(s.byId(b.id), isNull);
  });

  test('30 günü geçen silinmiş kayıt açılışta temizlenir', () async {
    final old = DateTime.now().subtract(const Duration(days: 31)).millisecondsSinceEpoch;
    final recent = DateTime.now().subtract(const Duration(days: 29)).millisecondsSinceEpoch;
    final a = Project(name: 'eski', deleted: true, dirty: false, updatedAt: old);
    final b = Project(name: 'yeni', deleted: true, dirty: false, updatedAt: recent);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('projects', jsonEncode([a.toJson(), b.toJson()]));
    final s = Store();
    await s.load();
    expect(s.byId(a.id), isNull);
    expect(s.trashedProjects.map((x) => x.id), [b.id]);
    expect(s.trashDaysLeft(s.byId(b.id)!), 1);
  });

  test('hiç değişmeyen yeni kayıt atılır, değişen kalır', () async {
    final s = await _store();
    final a = s.create('Hat 1');
    s.markFresh(a);
    expect(s.discardIfUntouched(a.id), isTrue);
    expect(s.byId(a.id), isNull);
    expect(s.trashedProjects, isEmpty, reason: 'boş kayıt çöpe de gitmez');

    final b = s.create('Hat 2');
    s.markFresh(b);
    b.notes = 'müşteri: ...';
    expect(s.discardIfUntouched(b.id), isFalse);
    expect(s.byId(b.id), isNotNull);

    final c = s.create('Hat 3');
    s.markFresh(c);
    c.name = 'Kazan dairesi';
    expect(s.discardIfUntouched(c.id), isFalse);
  });

  test('not ve kalıcı silinme JSON ile korunur', () {
    final p = Project(name: 'x', notes: 'satır 1\nsatır 2')..purged = true;
    final q = Project.fromJson(p.toJson());
    expect(q.notes, 'satır 1\nsatır 2');
    expect(q.purged, isTrue);
    expect(Project.fromJson(Project(name: 'y').toJson()).purged, isFalse);
  });

  test('nottaki lat,long,alt satırları konum olur, yükseklik boş olabilir', () {
    final l = noteLocations('Pompa dairesi\n41.015137,28.979530,35.2\nvana 3\n-33.8,151.2,\n99.0,10.0,1');
    expect(l.map((x) => x.text), ['41.015137,28.979530,35.2', '-33.8,151.2,']);
    expect(l.first.lat, closeTo(41.015137, 1e-9));
    expect(directionsUri(41.0, 29.0).queryParameters['destination'], '41.0,29.0');
  });
}

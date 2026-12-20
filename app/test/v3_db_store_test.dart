import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/data/db/db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('generic user store', () {
    test('add / list / update / remove round trip', () async {
      final u = UserDb.forTest();
      await u.load();
      expect(u.items('gas'), isEmpty);
      final a = await u.addItem('gas', {'name': 'Biogas', 'z': 0.998});
      expect((a['id'] as String).startsWith('u-'), isTrue);
      final b = await u.addItem('gas', {'id': 'my-gas', 'name': 'Syngas'});
      expect(b['id'], 'my-gas');
      expect(u.itemCount('gas'), 2);
      expect(u.itemKinds, ['gas']);
      expect(u.item('gas', 'my-gas')!['name'], 'Syngas');

      expect(await u.updateItem('gas', 'my-gas', {'name': 'Syngas 2', 'id': 'ignored'}), isTrue);
      expect(u.item('gas', 'my-gas')!['name'], 'Syngas 2');
      expect(u.item('gas', 'my-gas')!['id'], 'my-gas');
      expect(await u.updateItem('gas', 'nope', {'name': 'x'}), isFalse);

      final up = await u.upsertItem('gas', {'id': 'my-gas', 'name': 'Syngas 3'});
      expect(up['name'], 'Syngas 3');
      expect(u.itemCount('gas'), 2);
      await u.upsertItem('gas', {'id': 'fresh', 'name': 'F'});
      expect(u.itemCount('gas'), 3);

      expect(await u.removeItem('gas', 'fresh'), isTrue);
      expect(await u.removeItem('gas', 'fresh'), isFalse);
      expect(u.itemCount('gas'), 2);
    });

    test('returned maps are copies', () async {
      final u = UserDb.forTest();
      await u.addItem('pump', {'id': 'p1', 'pts': [1, 2]});
      final l = u.items('pump');
      (l.first['pts'] as List).add(3);
      l.first['name'] = 'changed';
      expect(u.item('pump', 'p1')!['pts'], [1, 2]);
      expect(u.item('pump', 'p1')!.containsKey('name'), isFalse);
    });

    test('rejects bad kind, duplicate id and non JSON data', () async {
      final u = UserDb.forTest();
      expect(() => u.addItem('Gas', {}), throwsArgumentError);
      expect(() => u.addItem('1gas', {}), throwsArgumentError);
      expect(() => u.items('gas'), returnsNormally);
      await u.addItem('gas', {'id': 'a'});
      await expectLater(u.addItem('gas', {'id': 'a'}), throwsArgumentError);
      await expectLater(u.addItem('gas', {'x': double.nan}), throwsArgumentError);
      await expectLater(u.addItem('gas', {'x': DateTime.now()}), throwsArgumentError);
      await expectLater(u.addItem('gas', {'id': 5}), throwsArgumentError);
      expect(u.itemCount('gas'), 1);
    });

    test('persists under Store pref keys (kv.tool.userdb...) and reloads', () async {
      final u = UserDb.forTest();
      await u.addItem('gas', {'id': 'g1', 'name': 'A'});
      await u.addItem('pump', {'id': 'p1', 'name': 'P'});
      final sp = await SharedPreferences.getInstance();
      expect(jsonDecode(sp.getString('kv.tool.userdb.items.gas')!), [
        {'id': 'g1', 'name': 'A'}
      ]);
      expect(jsonDecode(sp.getString('kv.tool.userdb.kinds')!), ['gas', 'pump']);

      final v = UserDb.forTest();
      await v.load();
      expect(v.item('gas', 'g1')!['name'], 'A');
      expect(v.item('pump', 'p1')!['name'], 'P');

      await v.removeItem('pump', 'p1');
      expect(sp.getString('kv.tool.userdb.items.pump'), isNull);
      expect(jsonDecode(sp.getString('kv.tool.userdb.kinds')!), ['gas']);
      await v.clearItems('gas');
      expect(sp.getString('kv.tool.userdb.kinds'), isNull);
    });

    test('attachPrefs routes through get/set callbacks', () async {
      final mem = <String, Object?>{
        'tool.userdb.kinds': ['gas'],
        'tool.userdb.items.gas': [
          {'id': 'old', 'name': 'Old'}
        ],
      };
      final u = UserDb.forTest();
      await u.addItem('pump', {'id': 'p1'}); // before attaching: only in SharedPreferences
      u.attachPrefs(get: (k) => mem[k], set: (k, v) => v == null ? mem.remove(k) : mem[k] = v);
      expect(u.item('gas', 'old')!['name'], 'Old'); // taken from backend
      await Future<void>.delayed(Duration.zero);
      expect(mem['tool.userdb.items.pump'], isNotNull); // pushed to backend
      await u.addItem('gas', {'id': 'new'});
      expect((mem['tool.userdb.items.gas'] as List).length, 2);
      expect(mem['tool.userdb.kinds'], ['gas', 'pump']);
    });

    test('ids from newId() are unique and usable', () async {
      final u = UserDb.forTest();
      final ids = {for (var i = 0; i < 50; i++) (await u.addItem('gas', {}))['id']};
      expect(ids.length, 50);
    });
  });

  group('JSON export / import includes generic items', () {
    test('round trip through exportJson/importJson', () async {
      final u = UserDb.forTest();
      await u.addItem('gas', {'id': 'g1', 'name': 'A', 'z': 1.0});
      await u.addItem('pump', {'id': 'p1', 'curve': [1, 2, 3]});
      await u.upsertFluid(const FluidRec(
          id: 'u-f', tr: 'Yağ', en: 'Oil', group: 'oil', tempC: 20, rho: 870, mu: 0.05, user: true));
      final text = u.exportJson();
      final m = jsonDecode(text) as Map;
      expect((m['items'] as Map).keys, containsAll(['gas', 'pump']));
      expect(u.isEmpty, isFalse);

      SharedPreferences.setMockInitialValues({});
      final v = UserDb.forTest();
      final r = await v.importJson(text);
      expect(r.items, 2);
      expect(r.fluids, 1);
      expect(r.skipped, 0);
      expect(v.item('pump', 'p1')!['curve'], [1, 2, 3]);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString('kv.tool.userdb.items.gas'), isNotNull);
    });

    test('import skips invalid kinds / entries and replace clears items', () async {
      final u = UserDb.forTest();
      await u.addItem('gas', {'id': 'old'});
      final r = await u.importJson(
          jsonEncode({
            'items': {
              'Bad Kind': [
                {'id': 'x'}
              ],
              'pump': [
                {'id': 'p'},
                'not a map',
                {'id': 7}
              ],
            }
          }),
          replace: true);
      expect(r.items, 1);
      expect(r.skipped, 3);
      expect(u.itemCount('gas'), 0);
      expect(u.itemCount('pump'), 1);
      expect(u.itemKinds, ['pump']);
    });

    test('old exports without items still import', () async {
      final u = UserDb.forTest();
      final r = await u.importJson(jsonEncode({'v': 1, 'fluids': [], 'materials': [], 'fittings': []}));
      expect(r.items, 0);
      expect(r.skipped, 0);
    });

    test('clear() wipes generic items too', () async {
      final u = UserDb.forTest();
      await u.addItem('gas', {'id': 'a'});
      await u.clear();
      expect(u.isEmpty, isTrue);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString('kv.tool.userdb.items.gas'), isNull);
    });
  });
}

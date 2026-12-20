import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/data/db/db.dart';
import 'package:walc/data/db/fitting_library.dart';
import 'package:walc/modules/gas/gas_page.dart';
import 'package:walc/modules/gas/gas_state.dart';
import 'package:walc/modules/registry.dart';
import 'package:walc/ui/common.dart';

const _own = FittingRec(id: 'u-x', tr: 'Vanam', en: 'My valve', group: 'valve', k: 4, user: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await UserDb.instance.load();
    await UserDb.instance.clear();
  });

  test('gaz: kütüphane kaydı değişse veya silinse de sonuç aynı', () async {
    await UserDb.instance.upsertFitting(_own);
    final doc = GasDoc()..fittings = [(id: 'u-x', qty: 2)];
    captureFittingSnaps(doc);
    expect(snapshotState(doc.fitSnaps['u-x']), SnapState.same);
    expect(docFittingK(doc), 8);

    await UserDb.instance.upsertFitting(
        const FittingRec(id: 'u-x', tr: 'Vanam', en: 'My valve', group: 'valve', k: 50, user: true));
    final back = GasDoc.fromJson(jsonDecode(jsonEncode(doc.toJson())));
    expect(docFittingK(back), 8);
    await UserDb.instance.deleteFitting('u-x');
    expect(docFittingK(back), 8);
  });

  test('gaz: kopyasız eski kayıt okunur, yerleşik elemana kopya yazılmaz', () {
    final id = Db.fittings().firstWhere((f) => !f.user).id;
    final doc = GasDoc.fromJson({'fit': [{'id': id, 'qty': 1}]});
    captureFittingSnaps(doc);
    expect(doc.fitSnaps, isEmpty);
    expect((doc.toJson()['fit'] as List).single, {'id': id, 'qty': 1});
  });

  test('sürtünme kartı: metrik değişmez, ABD biriminde feet', () {
    final p = Project();
    samples.firstWhere((s) => s.module == 'friction').apply(p);
    const t = T(false);
    expect(frictionSummary(t, p, AppSettings()), frictionSummary(t, p));
    expect(frictionSummary(t, p), contains(p.flowUnit));
    expect(frictionSummary(t, p, AppSettings(system: 'imperial')), contains(' ft '));
  });
}

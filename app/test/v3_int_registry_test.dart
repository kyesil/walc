// Entegrasyon: ana sayfa kartı özetleri kullanıcı ayarlarını alır (gaz: gösterge/mutlak +
// atmosfer), örnek projeler arayüz dilinde oluşturulur.
import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/modules/gas/gas_page.dart';
import 'package:walc/modules/gas/gas_state.dart';
import 'package:walc/modules/network/net_model.dart';
import 'package:walc/modules/network/net_samples.dart';
import 'package:walc/modules/registry.dart';
import 'package:walc/ui/common.dart';

void main() {
  test('V3-INT-REG-01 gas home-card summary follows gauge/absolute and the atmosphere setting', () {
    const t = T(false);
    final p = Project(module: 'gas')..ext['gas'] = GasDoc().toJson(); // çıkış basıncı çözülür
    final gauge = AppSettings()..gaugePressure = true;
    final abs = AppSettings()..gaugePressure = false;
    final thin = AppSettings()
      ..gaugePressure = true
      ..atmPa = 90000;
    final sum = moduleById('gas').summary!;
    final g = sum(t, p, gauge), a = sum(t, p, abs), h = sum(t, p, thin);
    expect(g, contains('(g)'));
    expect(a, contains('(a)'));
    expect(g, isNot(a));
    expect(h, isNot(g), reason: 'gösterge değeri yerel atmosfere bağlıdır');
    expect(g, gasSummary(t, p, gauge), reason: 'kayıt defteri modülün kendi özetini çağırır');
    // ayarsız çağrı (eski imza) varsayılanlarla aynı
    expect(gasSummary(t, p), gasSummary(t, p, AppSettings()));
  });

  test('V3-INT-REG-02 every project module summary accepts settings', () {
    for (final m in projectModules) {
      expect(m.summary, isNotNull, reason: m.id);
      expect(() => m.summary!(const T(true), Project(module: m.id), AppSettings()), returnsNormally, reason: m.id);
    }
  });

  test('V3-INT-REG-03 network samples are created in the UI language', () {
    var differs = 0;
    for (final s in samples.where((s) => s.module == 'network')) {
      final tr = Project(), en = Project(), def = Project();
      s.apply(tr, isTr: true);
      s.apply(en, isTr: false);
      s.apply(def);
      final nt = Network.fromExt(tr.ext), ne = Network.fromExt(en.ext), nd = Network.fromExt(def.ext);
      final src = netSamples.firstWhere((x) => x.id == s.id);
      expect(ne.title, src.buildFor(false).title, reason: s.id);
      expect(ne.notes, src.buildFor(false).notes, reason: s.id);
      expect(ne.fluid.name, src.buildFor(false).fluid.name, reason: s.id);
      expect(nt.title, src.buildFor(true).title, reason: s.id);
      expect(nd.title, nt.title, reason: '${s.id}: varsayılan Türkçe');
      if (ne.title != nt.title) differs++;
      expect(ne.nodes.length, nt.nodes.length, reason: s.id);
    }
    expect(differs, greaterThan(0), reason: 'en az bir örnek başlığı dile göre değişmeli');
  });
}

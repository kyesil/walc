/// Ağ modülünde modele yazılmış hazır metinlerin (örnek başlıkları, notlar, akışkan adları)
/// arayüz diline göre gösterimi.
///
/// Örnekler ve INP içe aktarma modele Türkçe (eski kayıtlarda "TR / EN" birleşik) metin
/// yazar. Kullanıcının kendi yazdığı metin bu tablolarla eşleşmez ve olduğu gibi kalır.
/// Saf Dart.
library;

import 'net_model.dart';

/// Hazır metin çiftleri (TR, EN). Eski kayıtlardaki `"TR / EN"` biçimi de tanınır.
const List<(String, String)> netTextPairs = [
  // örnek başlıkları
  ('Üç rezervuar', 'Three reservoirs'),
  ('Pompalı aktarma', 'Pumped transfer'),
  ('Halkalı şebeke', 'Looped grid'),
  ('PRV bölgesi', 'PRV zone'),
  ('PRV basınç bölgesi', 'PRV pressure zone'), // eski kayıtlar
  ('Sprinkler kolu', 'Sprinkler branch'),
  ('Kapalı soğuk su devresi', 'Closed chilled-water loop'),
  ('Tank dolumu (24 saat)', 'Tank filling (24 h)'),
  ('Tank dolumu 24 saat', 'Tank filling over 24 h'), // eski kayıtlar
  ('Paralel pompalar', 'Parallel pumps'),
  ('Hidrofor istasyonu', 'Booster station'),
  ('Cazibeli iletim', 'Gravity main'),
  ('Cazibeli iletim hattı', 'Gravity main'), // eski kayıtlar
  ('Gereken pompa basması', 'Required pump head'),
  // örnek notları
  ('Rezervuar kotları 100 / 85 / 60 m, birleşimde 60 L/s çekiş, ε = 0.5 mm, su 10 °C.',
      'Reservoir levels 100 / 85 / 60 m, 60 L/s draw at the junction, ε = 0.5 mm, water at 10 °C.'),
  ('Statik yükseklik 36 m; pompa çalışma noktası eğri ile sistem eğrisinin kesişimi.',
      'Static lift 36 m; the pump duty point is where the pump curve meets the system curve.'),
  ('Dokuz birleşimli ızgara; debiler halkalar arasında kendiliğinden dağılır.',
      'Nine-junction grid; the flows split between the loops by themselves.'),
  ('Yüksek bölgeden beslenen alçak bölge; PRV çıkış basıncını 3.5 bar ile sınırlar.',
      'Low zone fed from the high zone; the PRV limits the outlet pressure to 3.5 bar.'),
  ('Dört K80 sprinkler; besleme noktasında 3 bar. Debiler basınca göre emitter denklemiyle bulunur.',
      'Four K80 sprinklers; 3 bar at the supply point. The flows follow from the pressure through the emitter equation.'),
  ('Genleşme tankı basınç referansıdır (devredeki tek sabit yük); serpantin kayıpları K ile, '
          'dengeleme vanası kısma vanası (TCV) ile modellenmiştir.',
      'The expansion tank is the pressure reference (the only fixed head in the loop); coil losses are '
          'modelled with K, the balancing valve as a throttle control valve (TCV).'),
  ('Kaynaktan beslenen depo; günlük tüketim deseniyle seviye zamanla değişir.',
      'Storage tank fed from a source; its level changes over the day with the demand pattern.'),
  ('İki özdeş pompa ortak emme ve basma kollektörü ile paralel çalışır.',
      'Two identical pumps run in parallel on common suction and discharge headers.'),
  ('Uzun iletim hattının sonunda basınç artırma pompası yüksek bölgeyi besler.',
      'A booster pump at the end of a long transmission main feeds the high zone.'),
  ('Pompasız iletim: tepe noktasında basınç en düşük, hidrolik eğim çizgisi profilin üstünde kalmalı.',
      'Pumpless transmission: the pressure is lowest at the high point; the hydraulic grade line must stay above the profile.'),
  ('Pompa debisi 20 L/s olarak verilir; gereken basma yüksekliği çözümden bulunur.',
      'The pump flow is given as 20 L/s; the required head comes from the solution.'),
  // öğe notları, desen notları
  ('Serpantin A', 'Coil A'),
  ('Serpantin B', 'Coil B'),
  ('Dengeleme vanası', 'Balancing valve'),
  ('Günlük tüketim', 'Daily use'),
  // akışkan
  ('Su', 'Water'),
];

final RegExp _water = RegExp(r'^(?:Su|Water)\s+(-?\d+(?:[.,]\d+)?)\s*°C$');
final RegExp _sg = RegExp(r'^(?:Akışkan|Fluid)\s*\(SG\s*([0-9.,]+)\)$');

/// Hazır metni [isTr] diline çevirir; tanınmayan metni olduğu gibi döndürür.
String netText(String s, bool isTr) {
  final k = s.trim();
  if (k.isEmpty) return s;
  for (final (tr, en) in netTextPairs) {
    if (k == tr || k == en || k == '$tr / $en' || k == '$tr/$en') return isTr ? tr : en;
  }
  final w = _water.firstMatch(k);
  if (w != null) return isTr ? 'Su ${w.group(1)} °C' : 'Water ${w.group(1)} °C';
  final g = _sg.firstMatch(k);
  if (g != null) return isTr ? 'Akışkan (SG ${g.group(1)})' : 'Fluid (SG ${g.group(1)})';
  return s;
}

/// Akışkan adı arayüz dilinde. [dbName] verilirse ve akışkan bir veritabanı kaydına
/// bağlıysa (`ref`), kaydın o dildeki adı + sıcaklık kullanılır.
String fluidLabel(NetFluid f, bool isTr, {String? Function(String ref, bool isTr)? dbName}) {
  if (f.ref.isNotEmpty && dbName != null) {
    final n = dbName(f.ref, isTr);
    if (n != null && n.isNotEmpty) return '$n ${f.tempC.toStringAsFixed(0)} °C';
  }
  return netText(f.name, isTr);
}

/// Modeldeki hazır metinleri yerinde [isTr] diline çevirir (başlık, notlar, akışkan,
/// öğe/desen/eğri notları, serbest etiketler). Bir şey değiştiyse true.
bool localizeNetwork(Network n, bool isTr) {
  var changed = false;
  String tx(String s) {
    final r = netText(s, isTr);
    if (r != s) changed = true;
    return r;
  }

  n.title = tx(n.title);
  n.notes = tx(n.notes);
  n.fluid.name = tx(n.fluid.name);
  for (final x in n.nodes) {
    x.note = tx(x.note);
    x.name = tx(x.name);
  }
  for (final l in n.links) {
    l.note = tx(l.note);
    l.name = tx(l.name);
  }
  for (final p in n.patterns) {
    p.note = tx(p.note);
  }
  for (final c in n.curves) {
    c.note = tx(c.note);
  }
  for (final lb in n.labels) {
    lb.text = tx(lb.text);
  }
  return changed;
}

/// "Pompalarım": kullanıcı düzeyinde (tüm projelerde ortak) pompa kütüphanesi.
/// Kayıtlar ortak kullanıcı deposunda `pump` türünde tutulur (veritabanı aracının
/// JSON dışa/içe aktarımına da girer). Eski projelerde proje yükünde saklanmış
/// pompalar (`Project.ext['pump']['my']`) okunmaya devam eder ve kütüphaneye
/// taşınabilir.
library;

import '../../data/db/user_db.dart';
import 'pump_core.dart';
import 'pump_extras.dart';

/// Ortak depodaki tür adı.
const String pumpItemKind = 'pump';

/// Depo kaydı şema sürümü.
const int pumpItemVersion = 1;

/// Kütüphane pompasını depo kaydına çevirir (JSON-güvenli).
Map<String, dynamic> pumpToItem(LibraryPump p) => {
      ...p.toJson(),
      'u': true,
      'name': p.nameTr,
      'v': pumpItemVersion,
    };

/// Depo kaydından pompa (bozuk kayıt → null).
LibraryPump? pumpFromItem(Map<String, dynamic> m) {
  final lp = LibraryPump.fromJson(m);
  if (lp == null || lp.id.isEmpty) return null;
  return withUser(lp);
}

/// Kullanıcı pompa kütüphanesi (ortak depo üstünde ince katman).
class PumpLibraryStore {
  PumpLibraryStore(this.db);

  /// Uygulama genelindeki örnek.
  static final PumpLibraryStore shared = PumpLibraryStore(UserDb.instance);

  final UserDb db;
  int _seq = 0;

  /// Depoyu yükler (idempotent; yüklüyse beklemeden döner).
  Future<void> load() async {
    if (!db.loaded) await db.load();
  }

  /// Kütüphanedeki pompalar (ekleme sırasıyla).
  List<LibraryPump> get pumps => [
        for (final m in db.items(pumpItemKind)) ?pumpFromItem(m)
      ];

  /// Bu kimlikte kayıt var mı.
  bool has(String id) => db.item(pumpItemKind, id) != null;

  /// Aynı içerikte (kimlik hariç) kayıt varsa onu döndürür.
  LibraryPump? findSame(LibraryPump p) {
    for (final x in pumps) {
      if (samePump(x, p)) return x;
    }
    return null;
  }

  String _newId() {
    String id;
    do {
      id = 'my-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';
    } while (has(id));
    return id;
  }

  /// Pompayı kütüphaneye kaydeder. Aynı içerikte kayıt varsa yenisini eklemez,
  /// onu döndürür. Kimlik boşsa ya da başka içerikli bir kayıtta kullanılıyorsa
  /// yeni kimlik verilir. Yerleşik pompa kimlikleri `my-` önekiyle saklanır.
  Future<LibraryPump> save(LibraryPump p) async {
    await load();
    final same = findSame(p);
    if (same != null) return same;
    var id = p.id;
    if (id.isNotEmpty && !p.user && !id.startsWith('my-')) id = 'my-$id';
    if (id.isEmpty || has(id)) id = _newId();
    final rec = withUser(p, id: id);
    await db.addItem(pumpItemKind, pumpToItem(rec));
    return rec;
  }

  /// Kaydı günceller (aynı kimlik); kayıt yoksa ekler.
  Future<LibraryPump> put(LibraryPump p) async {
    await load();
    final rec = withUser(p);
    await db.upsertItem(pumpItemKind, pumpToItem(rec));
    return rec;
  }

  /// Kaydı siler (yoksa false).
  Future<bool> remove(String id) async {
    await load();
    return db.removeItem(pumpItemKind, id);
  }

  /// Pompa dosyası metnini içe aktarır ([decodePumpFile] kuralları). Aynı içerik
  /// zaten varsa var olan kayıt döner. Hatalarda [PumpFileException].
  Future<LibraryPump> importText(String text) async => save(decodePumpFile(text));

  /// Eski (proje yükünde saklı) pompaları kütüphaneye taşır; eklenen/var olan
  /// kayıtları sırayla döndürür.
  Future<List<LibraryPump>> promote(Iterable<LibraryPump> legacy) async {
    final out = <LibraryPump>[];
    for (final p in legacy) {
      out.add(await save(p));
    }
    return out;
  }

  /// Projedeki eski pompalardan kütüphanede (aynı içerikte) olmayanlar.
  List<LibraryPump> notInLibrary(Iterable<LibraryPump> legacy) =>
      [for (final p in legacy) if (findSame(withUser(p)) == null) p];
}

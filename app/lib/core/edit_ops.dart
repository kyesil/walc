/// Eklenmiş elemanı sonradan değiştirme: boru çapı/malzemesi, ekipman cinsi, eleman türü.
library;

import 'catalog.dart';
import 'hydraulics.dart';
import 'model.dart';

bool sameSpec(PipeSpec a, PipeSpec b) =>
    a.series == b.series &&
    (a.isCustom ? a.customId == b.customId && a.customRough == b.customRough : a.size == b.size);

ElRow _row(Project p, String id) => calculate(p).rows.firstWhere((r) => r.el.id == id);

/// Yalnız [id] borusunu [next] yapar; önceki ve sonraki elemanlar kendi çapında kalır.
/// Fark olan uçlara redüksiyon girer, uçta zaten redüksiyon varsa o kullanılır (gereksiz
/// kalan silinir). Hattın ilk elemanıysa hat başı borusu değişir. Sonuç: eklenen
/// redüksiyon sayısı (silinenler eksi sayılır).
int setPipeSpec(Project p, String id, PipeSpec next) {
  final at = p.locate(id);
  if (at == null) return 0;
  var (list, i) = at;
  final old = _row(p, id).spec.copy();
  if (list[i].type != 'pipe' || sameSpec(old, next)) return 0;
  final n0 = p.allEls.length;

  // çıkış: girişten önce işlenir, sıra numarası kaymaz
  if (i + 1 < list.length) {
    final after = list[i + 1];
    if (after.type != 'reducer') {
      list.insert(i + 1, El('reducer', spec: old));
    } else if (sameSpec(after.spec ??= old, next)) {
      list.removeAt(i + 1);
    }
  }
  // giriş
  if (i > 0 && list[i - 1].type == 'reducer') {
    final before = list[i - 1];
    if (sameSpec(_row(p, before.id).spec, next)) {
      list.removeAt(i - 1);
    } else {
      before.spec = next.copy();
    }
  } else if (i == 0 && identical(list, p.els)) {
    p.startSpec = next.copy();
  } else {
    list.insert(i, El('reducer', spec: next.copy()));
  }
  return p.allEls.length - n0;
}

/// [id] elemanının türü değiştiğinde çıkış çapı da değiştiyse ([out] eski çıkış borusu)
/// araya redüksiyon koyar; sonraki elemanlar kendi çapında kalır.
bool keepSizeAfter(Project p, String id, PipeSpec out) {
  final (list, i) = p.locate(id)!;
  if (i + 1 >= list.length || sameSpec(_row(p, id).specOut, out)) return false;
  if (list[i + 1].type == 'reducer' && list[i + 1].spec != null) return false;
  list.insert(i + 1, El('reducer', spec: out.copy()));
  return true;
}

/// Seçilen dönüş yönü gelen hatla aynı doğrultuda kaldığı için hattı döndürmeyen
/// dirsek ve te'ler.
List<El> lostTurns(CalcResult r) => [
      for (final x in r.rows)
        if ((x.el.type == 'elbow' || x.el.type == 'tee') &&
            !turnOptions(x.dirIn).contains(x.el.to))
          x.el
    ];

/// Basınç sınıfı seçilebilen ekipman.
bool hasPressureClass(FitDef d) => d.group != 'other' || d.sym == 'strainer' || d.sym == 'meter';

/// [e]'yi dirsek, te ya da elle girilen özel kayıp yapar. Dönüş yönü geçerliyse korunur.
/// Te'nin kolu ve debisi [e] üzerinde durur; kayıtta yalnız te'ler için yazılır.
void convertEl(El e, String type, {required String series, required Vec3 dir}) {
  final from = e.type;
  if (from == type) return;
  _clearFit(e);
  e
    ..type = type
    ..spec = null
    ..angle = 90
    ..kind = switch (type) {
      'elbow' => defaultElbowKind(series),
      // dönen elemanın yerine geçen te'de hat branşa döner, düz elemanınkinde düz gider
      'tee' => from == 'elbow' ? 'branch' : 'run',
      _ => '',
    };
  final o = turnOptions(dir);
  if (type != 'custom' && !o.contains(e.to)) e.to = o.first;
}

/// [e]'yi katalogdaki [fitId] yapar; uyuyorsa açıklığı, tipi ve basınç sınıfı korunur.
void swapFit(El e, String fitId) {
  final d = fitById(fitId);
  final open = e.open, variant = e.variant, pn = e.pn;
  _clearFit(e);
  e
    ..type = 'fit'
    ..spec = null
    ..fit = fitId
    ..open = isThrottleable(d) ? open : 100
    ..variant = d.specs.contains(variant) ? variant : ''
    ..pn = hasPressureClass(d) ? pn : '';
}

void _clearFit(El e) => e
  ..fit = ''
  ..variant = ''
  ..pn = ''
  ..open = 100
  ..name = ''
  ..k = 0
  ..dh = 0
  ..rec = null;

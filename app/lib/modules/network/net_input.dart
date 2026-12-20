/// Girdi tabloları (düğümler, borular, pompalar, vanalar, tanklar): sütun tanımları,
/// hücre okuma/yazma ve sütun yapıştırma. Saf Dart; değerler SI.
///
/// Yazma işlemleri bir [Network] üzerinde çalışır; arayüz bunları `NetEditor.edit` /
/// `NetEditor.set` içinde çağırır, böylece tablo düzenlemeleri çizimle aynı geri alma
/// yığınına girer.
library;

import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' as units;
import 'net_derived.dart';
import 'net_model.dart';

enum NetInputKind { nodes, pipes, pumps, valves, tanks }

/// Hücre değeri türü.
enum InputType {
  /// Sayı (SI); [InputColumn.q] birim büyüklüğü ('' birimsiz).
  number,

  /// Serbest metin.
  text,

  /// Seçenek listesinden biri ([InputColumn.options]).
  choice,
}

class InputColumn {
  final String key;
  final String tr, en;
  final InputType type;

  /// Birim büyüklüğü (`length`, `flow` …); '' birimsiz.
  final String q;
  final int digits;

  /// true: basınç değeri modelde manometrik Pa'dır, gösterimde ayardaki referans kullanılır.
  final bool pRef;

  /// Seçenekler (değer, TR, EN).
  final List<(String, String, String)> options;

  /// Değeri okur (sayı: double?, metin/seçenek: String). null: bu satırda uygulanmaz.
  final Object? Function(Network n, String id) get;

  /// Değeri yazar; null: salt okunur. Satıra uygulanmıyorsa false döner.
  final bool Function(Network n, String id, Object v)? set;

  /// Sayı için alt sınır (SI) ve sınırın dışlayıcı olup olmadığı.
  final double? min;
  final bool minExclusive;

  const InputColumn(this.key, this.tr, this.en, this.type, this.get,
      {this.q = '',
      this.digits = 2,
      this.pRef = false,
      this.options = const [],
      this.set,
      this.min,
      this.minExclusive = false});

  bool get editable => set != null;
  String label(bool isTr) => isTr ? tr : en;
}

NetNode? _n(Network n, String id) => n.node(id);
NetLink? _l(Network n, String id) => n.link(id);
double? _d(Object v) => v is num ? v.toDouble() : null;
const _active = 'active';

InputColumn _num(String key, String tr, String en, String q, double? Function(Network n, String id) get,
        void Function(Network n, String id, double v)? set,
        {int digits = 2, double? min = 0, bool excl = false, bool pRef = false}) =>
    InputColumn(key, tr, en, InputType.number, get,
        q: q,
        digits: digits,
        pRef: pRef,
        min: min,
        minExclusive: excl,
        set: set == null
            ? null
            : (n, id, v) {
                final x = _d(v);
                if (x == null || !x.isFinite) return false;
                if (min != null && (excl ? x <= min : x < min)) return false;
                if (get(n, id) == null) return false;
                set(n, id, x);
                return true;
              });

InputColumn _text(String key, String tr, String en, String? Function(Network n, String id) get,
        void Function(Network n, String id, String v)? set) =>
    InputColumn(key, tr, en, InputType.text, get,
        set: set == null
            ? null
            : (n, id, v) {
                if (v is! String || get(n, id) == null) return false;
                set(n, id, v);
                return true;
              });

final InputColumn _idNode = InputColumn('id', 'Kimlik', 'ID', InputType.text, (n, id) => id,
    set: (n, id, v) => v is String && v.trim().isNotEmpty && n.renameNode(id, v.trim()));
final InputColumn _idLink = InputColumn('id', 'Kimlik', 'ID', InputType.text, (n, id) => id,
    set: (n, id, v) => v is String && v.trim().isNotEmpty && n.renameLink(id, v.trim()));
final InputColumn _from = _text('from', 'Başlangıç', 'From', (n, id) => _l(n, id)?.from, null);
final InputColumn _to = _text('to', 'Bitiş', 'To', (n, id) => _l(n, id)?.to, null);
final InputColumn _noteN = _text('note', 'Not', 'Note', (n, id) => _n(n, id)?.note, (n, id, v) => _n(n, id)!.note = v);
final InputColumn _noteL = _text('note', 'Not', 'Note', (n, id) => _l(n, id)?.note, (n, id, v) => _l(n, id)!.note = v);

/// Tablonun sütunları.
List<InputColumn> inputColumns(NetInputKind k) => switch (k) {
      NetInputKind.nodes => [
          _idNode,
          InputColumn('kind', 'Tür', 'Type', InputType.choice, (n, id) => _n(n, id)?.kind, options: const [
            (NodeKind.junction, 'Birleşim', 'Junction'),
            (NodeKind.reservoir, 'Rezervuar', 'Reservoir'),
            (NodeKind.pnode, 'Basınç düğümü', 'Pressure node'),
            (NodeKind.tank, 'Tank', 'Tank'),
          ]),
          _num('elev', 'Kot', 'Elevation', 'elevation', (n, id) => _n(n, id)?.elev, (n, id, v) => _n(n, id)!.elev = v,
              min: null),
          _num('demand', 'Talep', 'Demand', 'flow', (n, id) {
            final x = _n(n, id);
            return x == null || x.kind != NodeKind.junction ? null : x.baseDemand;
          }, (n, id, v) {
            final x = _n(n, id)!;
            if (x.demands.isEmpty) {
              x.demands = [NetDemand(v)];
            } else if (x.demands.length == 1) {
              x.demands.first.q = v;
            } else {
              // birden çok talep kalemi: oranları koruyarak ölçekle
              final s = x.baseDemand;
              if (s.abs() < 1e-15) {
                x.demands.first.q = v;
              } else {
                for (final d in x.demands) {
                  d.q = d.q * v / s;
                }
              }
            }
          }, digits: 3, min: null),
          _num('level', 'Seviye', 'Level', 'length', (n, id) {
            final x = _n(n, id);
            return x == null || x.kind != NodeKind.reservoir ? null : x.level;
          }, (n, id, v) => _n(n, id)!.level = v, min: null),
          _num('pSurf', 'Yüzey / uç basıncı', 'Surface / fixed pressure', 'pressure', (n, id) {
            final x = _n(n, id);
            return x == null || (x.kind != NodeKind.reservoir && x.kind != NodeKind.pnode) ? null : x.pSurf;
          }, (n, id, v) => _n(n, id)!.pSurf = v, min: null, pRef: true),
          _noteN,
        ],
      NetInputKind.tanks => [
          _idNode,
          _num('elev', 'Taban kotu', 'Bottom elevation', 'elevation', (n, id) => _n(n, id)?.elev,
              (n, id, v) => _n(n, id)!.elev = v,
              min: null),
          _num('tInit', 'İlk seviye', 'Initial level', 'length', (n, id) => _n(n, id)?.tInit, (n, id, v) => _n(n, id)!.tInit = v),
          _num('tMin', 'En düşük seviye', 'Minimum level', 'length', (n, id) => _n(n, id)?.tMin, (n, id, v) => _n(n, id)!.tMin = v),
          _num('tMax', 'En yüksek seviye', 'Maximum level', 'length', (n, id) => _n(n, id)?.tMax, (n, id, v) => _n(n, id)!.tMax = v),
          _num('tDiam', 'Çap', 'Diameter', 'length', (n, id) => _n(n, id)?.tDiam, (n, id, v) => _n(n, id)!.tDiam = v, excl: true),
          _noteN,
        ],
      NetInputKind.pipes => [
          _idLink,
          _from,
          _to,
          _num('L', 'Uzunluk', 'Length', 'length', (n, id) => _l(n, id)?.length, (n, id, v) => _l(n, id)!.length = v,
              excl: true),
          _num('D', 'İç çap', 'Inner diameter', 'diameter', (n, id) => _l(n, id)?.diam,
              (n, id, v) => setPipeDiam(_l(n, id)!, v), excl: true),
          _num('e', 'Pürüzlülük ε', 'Roughness ε', 'roughness', (n, id) => _l(n, id)?.rough, (n, id, v) => _l(n, id)!.rough = v,
              digits: 3),
          _num('ks', 'Baş K', 'Start K', '', (n, id) => _l(n, id)?.minorK, (n, id, v) => _l(n, id)!.minorK = v),
          _num('ke', 'Son K', 'End K', '', (n, id) => _l(n, id)?.minorKEnd, (n, id, v) => _l(n, id)!.minorKEnd = v),
          InputColumn('status', 'Durum', 'Status', InputType.choice, (n, id) => _l(n, id)?.status,
              options: const [
                (PipeStatus.open, 'Açık', 'Open'),
                (PipeStatus.closed, 'Kapalı', 'Closed'),
                (PipeStatus.cv, 'Çekvalfli', 'Check valve'),
              ],
              set: (n, id, v) {
                if (v is! String || !{PipeStatus.open, PipeStatus.closed, PipeStatus.cv}.contains(v)) return false;
                _l(n, id)!.status = v;
                return true;
              }),
          _text('size', 'Ölçü', 'Size', (n, id) => _l(n, id)?.size, null),
          // veritabanından türetilen (salt okunur)
          _num('wall', 'Et kalınlığı', 'Wall thickness', 'diameter', (n, id) => _derived(n, id)?.wall, null),
          _num('kgm', 'Birim ağırlık', 'Unit weight', 'masslen', (n, id) => _derived(n, id)?.kgPerM, null),
          _num('vol', 'Akışkan hacmi', 'Fluid volume', 'volume', (n, id) => _derived(n, id)?.volume, null, digits: 3),
          _num('mEmpty', 'Boş ağırlık', 'Empty weight', 'mass', (n, id) => _derived(n, id)?.empty, null, digits: 1),
          _num('mFull', 'Dolu ağırlık', 'Filled weight', 'mass', (n, id) => _derived(n, id)?.filled, null, digits: 1),
          _noteL,
        ],
      NetInputKind.pumps => [
          _idLink,
          _from,
          _to,
          InputColumn('model', 'Model', 'Model', InputType.choice, (n, id) => _l(n, id)?.pumpModel, options: const [
            (PumpModel.curve, 'Eğri', 'Curve'),
            (PumpModel.power, 'Sabit güç', 'Constant power'),
            (PumpModel.flow, 'Sabit debi', 'Fixed flow'),
            (PumpModel.head, 'Sabit basma', 'Fixed head'),
          ]),
          _num('power', 'Güç', 'Power', 'power', (n, id) {
            final l = _l(n, id);
            return l == null || l.pumpModel != PumpModel.power ? null : l.power;
          }, (n, id, v) => _l(n, id)!.power = v, excl: true),
          _num('qFix', 'Sabit debi', 'Fixed flow', 'flow', (n, id) {
            final l = _l(n, id);
            return l == null || l.pumpModel != PumpModel.flow ? null : l.qFix;
          }, (n, id, v) => _l(n, id)!.qFix = v, digits: 3, excl: true),
          _num('hFix', 'Sabit basma', 'Fixed head', 'head', (n, id) {
            final l = _l(n, id);
            return l == null || l.pumpModel != PumpModel.head ? null : l.hFix;
          }, (n, id, v) => _l(n, id)!.hFix = v, excl: true),
          _num('speed', 'Hız oranı', 'Speed ratio', '', (n, id) => _l(n, id)?.speed, (n, id, v) => _l(n, id)!.speed = v,
              digits: 3),
          InputColumn('status', 'Durum', 'Status', InputType.choice, (n, id) => _l(n, id)?.status,
              options: const [
                (PipeStatus.open, 'Açık', 'Open'),
                (PipeStatus.closed, 'Kapalı', 'Closed'),
              ],
              set: (n, id, v) {
                if (v != PipeStatus.open && v != PipeStatus.closed) return false;
                _l(n, id)!.status = v as String;
                return true;
              }),
          _noteL,
        ],
      NetInputKind.valves => [
          _idLink,
          _from,
          _to,
          _text('vtype', 'Tür', 'Type', (n, id) => _l(n, id)?.vtype, null),
          _num('D', 'Çap', 'Diameter', 'diameter', (n, id) => _l(n, id)?.diam, (n, id, v) => _l(n, id)!.diam = v, excl: true),
          _num('set', 'Ayar', 'Setting', '', (n, id) => _l(n, id)?.setting, (n, id, v) => _l(n, id)!.setting = v, min: null),
          _num('K', 'Yerel kayıp K', 'Minor loss K', '', (n, id) => _l(n, id)?.minorK, (n, id, v) => _l(n, id)!.minorK = v),
          InputColumn('status', 'Durum', 'Status', InputType.choice, (n, id) => _l(n, id)?.status,
              options: const [
                (_active, 'Etkin', 'Active'),
                (PipeStatus.open, 'Açık', 'Open'),
                (PipeStatus.closed, 'Kapalı', 'Closed'),
              ],
              set: (n, id, v) {
                if (v != _active && v != PipeStatus.open && v != PipeStatus.closed) return false;
                _l(n, id)!.status = v as String;
                return true;
              }),
          _noteL,
        ],
    };

PipeDerived? _derived(Network n, String id) {
  final l = n.link(id);
  if (l == null || !l.isPipe) return null;
  return pipeDerived(l, n.fluid);
}

/// Vana ayarının birim büyüklüğü (PRV/PSV/PBV: basınç, FCV: debi, diğerleri birimsiz) ve
/// basınç referansının uygulanıp uygulanmadığı.
(String, bool) valveSettingQty(String vtype) => switch (vtype) {
      ValveType.prv || ValveType.psv => ('pressure', true),
      ValveType.pbv => ('pressure', false),
      ValveType.fcv => ('flow', false),
      _ => ('', false),
    };

/// Tablonun satır kimlikleri (model sırası).
List<String> inputIds(Network n, NetInputKind k) => switch (k) {
      NetInputKind.nodes => [for (final x in n.nodes) if (!x.isTank) x.id],
      NetInputKind.tanks => [for (final x in n.nodes) if (x.isTank) x.id],
      NetInputKind.pipes => [for (final l in n.links) if (l.isPipe) l.id],
      NetInputKind.pumps => [for (final l in n.links) if (l.isPump) l.id],
      NetInputKind.valves => [for (final l in n.links) if (l.isValve) l.id],
    };

/// Yapıştırılan metni sayı listesine çevirir: satır (veya sekme/;) ayrımlı, ondalık
/// ayırıcı virgül ya da nokta. Boş satırlar atlanır; sayı olmayan satır null olur.
List<double?> parseNumberList(String text) {
  final out = <double?>[];
  for (final raw in text.split(RegExp(r'[\r\n\t;]+'))) {
    final s = raw.trim();
    if (s.isEmpty) continue;
    out.add(parseCellNum(s));
  }
  return out;
}

/// Tek bir sayı hücresi metnini çözer. Boşluk ve binlik ayırıcı kabul edilir:
/// `1.234,5` ve `1,234.5` → 1234.5; tek ayırıcı (`1,5` / `1.5`) ondalıktır.
double? parseCellNum(String text) {
  var x = text.trim().replaceAll(RegExp(r'[\s  ]'), '');
  if (x.isEmpty) return null;
  if (x.contains(',') && x.contains('.')) {
    x = x.lastIndexOf(',') > x.lastIndexOf('.') ? x.replaceAll('.', '').replaceAll(',', '.') : x.replaceAll(',', '');
  } else {
    x = x.replaceAll(',', '.');
  }
  return double.tryParse(x);
}

/// Hücre düzenleme metni: binlik gruplama yok, 12 anlamlı basamak, gereksiz sıfır
/// yok; Türkçede ondalık ayırıcı virgül. [parseCellNum] ile geri okunur.
String cellEditText(double v, {required bool tr}) {
  if (v.isNaN || v.isInfinite) return '';
  if (v == 0) return '0';
  var s = v.toStringAsPrecision(12);
  if (s.contains('e')) {
    final p = s.split('e');
    var m = p[0];
    if (m.contains('.')) m = m.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    s = '${m}e${p[1]}';
  } else if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return tr ? s.replaceAll('.', ',') : s;
}

/// Hücre değeri değişmemiş sayılır mı: sayılar birim dönüşümü yuvarlamasıyla
/// ([sameSi]) karşılaştırılır, diğerleri eşitlikle.
bool sameCellValue(Object? a, Object? b) {
  if (a is num && b is num) return sameSi(a.toDouble(), b.toDouble());
  return a == b;
}

/// Sütuna değer listesi uygular: [ids] sırasındaki satırlara (ilk [values.length] satır)
/// SI değerleri yazar. Yazılan hücre sayısını döndürür. Uygulanamayan (null değer,
/// satırda geçersiz, sınır dışı) hücreler atlanır.
int applyColumn(Network n, InputColumn c, List<String> ids, List<Object?> values) {
  if (c.set == null) return 0;
  var k = 0;
  for (var i = 0; i < ids.length && i < values.length; i++) {
    final v = values[i];
    if (v == null) continue;
    if (c.set!(n, ids[i], v)) k++;
  }
  return k;
}

/// Satır kimliklerini [c] sütununa göre sıralar (sayılar sayısal, metinler doğal sırada;
/// değeri olmayanlar sona).
List<String> sortIds(Network n, List<String> ids, InputColumn c, {bool asc = true, int Function(String, String)? textCmp}) {
  final cmpT = textCmp ?? (a, b) => a.compareTo(b);
  final list = [...ids];
  list.sort((a, b) {
    final va = c.get(n, a), vb = c.get(n, b);
    if (va == null && vb == null) return 0;
    if (va == null) return 1;
    if (vb == null) return -1;
    final r = (va is num && vb is num) ? va.compareTo(vb) : cmpT('$va', '$vb');
    return asc ? r : -r;
  });
  return list;
}

/// Filtre: kimlik ya da metin hücrelerinden biri [q] içeriyorsa (büyük/küçük harf duyarsız).
List<String> filterIds(Network n, List<String> ids, List<InputColumn> cols, String q) {
  final s = q.trim().toLowerCase();
  if (s.isEmpty) return ids;
  return [
    for (final id in ids)
      if (id.toLowerCase().contains(s) ||
          cols.any((c) => c.type != InputType.number && '${c.get(n, id) ?? ''}'.toLowerCase().contains(s)))
        id
  ];
}

// ---------------------------------------------------------------- birim dönüşümü

/// Hücrenin birim büyüklüğü ve basınç referansı (vana ayarı satıra göre değişir).
(String, bool) cellQty(Network n, NetInputKind k, InputColumn c, String id) {
  if (k == NetInputKind.valves && c.key == 'set') return valveSettingQty(n.link(id)?.vtype ?? '');
  return (c.q, c.pRef);
}

/// SI (basınçta manometrik model Pa) → gösterim birimi.
double toDisplay(AppSettings s, String q, bool pRef, double si) {
  if (q.isEmpty || units.quantities[q] == null) return si;
  final u = units.quantities[q]!.unit(s.unitFor(q));
  if (q == 'pressure' && pRef) return u.fromSi(toDisplayPa(si + s.atmPa, s));
  return u.fromSi(si);
}

/// Gösterim birimi → SI (basınçta manometrik model Pa).
double fromDisplay(AppSettings s, String q, bool pRef, double v) {
  if (q.isEmpty || units.quantities[q] == null) return v;
  final u = units.quantities[q]!.unit(s.unitFor(q));
  if (q == 'pressure' && pRef) return toAbsPa(u.toSi(v), s) - s.atmPa;
  return u.toSi(v);
}

/// Sütun başlığındaki birim etiketi.
String unitLabel(AppSettings s, String q, bool pRef) {
  if (q.isEmpty || units.quantities[q] == null) return '';
  final sym = units.unitSymbol(q, s.unitFor(q));
  return q == 'pressure' && pRef ? pressureUnitLabel(sym, s) : sym;
}


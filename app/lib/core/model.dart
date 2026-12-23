import 'dart:convert';
import 'dart:math' as math;

import 'catalog.dart';
import 'fitting_snapshot.dart';

String newId() {
  final r = math.Random.secure();
  String hex(int n) =>
      List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  // UUID v4 biçimi
  return '${hex(8)}-${hex(4)}-4${hex(3)}-${'89ab'[r.nextInt(4)]}${hex(3)}-${hex(12)}';
}

class Vec3 {
  final double x, y, z;
  const Vec3(this.x, this.y, this.z);
  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);
  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;
  double get length => math.sqrt(dot(this));
  Vec3 get unit {
    final l = length;
    return l < 1e-9 ? this : Vec3(x / l, y / l, z / l);
  }
}

const dirCodes = ['+x', '-x', '+y', '-y', '+z', '-z'];

Vec3 dirVec(String code) => switch (code) {
      '+x' => const Vec3(1, 0, 0),
      '-x' => const Vec3(-1, 0, 0),
      '+y' => const Vec3(0, 1, 0),
      '-y' => const Vec3(0, -1, 0),
      '+z' => const Vec3(0, 0, 1),
      _ => const Vec3(0, 0, -1),
    };

/// Dirsek / te ile dönüşte yeni yön. [angle] 90 veya 45.
Vec3 turn(Vec3 cur, String to, int angle) {
  final t = dirVec(to);
  final perp = (t - cur * t.dot(cur));
  if (perp.length < 1e-6) return cur; // paralel: dönüş yok
  final p = perp.unit;
  return angle == 45 ? (cur + p).unit : p;
}

/// Mevcut yöne göre seçilebilir dönüş yönleri.
List<String> turnOptions(Vec3 cur) =>
    [for (final c in dirCodes) if (dirVec(c).dot(cur).abs() < 0.99) c];

class PipeSpec {
  String series;
  String size;
  double customId; // mm, series == 'custom'
  double customRough; // mm
  PipeSpec(this.series, this.size, {this.customId = 100, this.customRough = 0.045});

  bool get isCustom => series == 'custom';
  double get idMm => isCustom ? customId : seriesById(series).sizeByLabel(size).id;
  double get roughMm => isCustom ? customRough : seriesById(series).rough;

  String label(bool isTr) {
    if (isCustom) {
      return '${isTr ? 'Özel boru' : 'Custom pipe'} Ø${customId.toStringAsFixed(1)}';
    }
    return '${seriesById(series).name(isTr)} $size';
  }

  String get short => isCustom ? 'Ø${customId.toStringAsFixed(0)}' : size;

  PipeSpec copy() =>
      PipeSpec(series, size, customId: customId, customRough: customRough);

  Map<String, dynamic> toJson() => {
        'series': series,
        'size': size,
        if (isCustom) 'id': customId,
        if (isCustom) 'rough': customRough,
      };

  factory PipeSpec.fromJson(Map<String, dynamic> j) => PipeSpec(
        j['series'] as String? ?? 'steel_sch40',
        j['size'] as String? ?? 'DN50',
        customId: (j['id'] as num?)?.toDouble() ?? 100,
        customRough: (j['rough'] as num?)?.toDouble() ?? 0.045,
      );
}

/// Hat elemanı. type: pipe | elbow | tee | reducer | fit | custom
class El {
  String id;
  String type;
  double len; // pipe (m)
  int angle; // elbow: 90 | 45
  String kind; // elbow: lr/sr/std/mitre, tee: run/branch
  String to; // elbow / tee branş yönü
  PipeSpec? spec; // reducer hedefi, inegal te branş çapı
  String fit; // fit: katalog id
  String variant; // fit: tip
  String pn; // fit: basınç sınıfı
  double open; // fit (vana): açıklık %, 100 = tam açık
  /// tee: diğer çıkışa bağlı kolun ucundaki debi (m³/s, tasarım debisinde). Kolda eleman
  /// yoksa doğrudan te ağzından çekilen debidir. Kol içindeki te'lerin debileri ayrıca eklenir.
  double draw;

  /// tee: ana hattın devam etmediği çıkışa bağlı elemanlar (kol).
  List<El> side;
  String name; // custom
  double k; // custom K
  double dh; // custom sabit kayıp (m)

  /// custom: kullanıcı kütüphanesinden eklenen elemanın projedeki tanımı
  /// (bkz. `fitting_snapshot.dart`); null = elle girilen K.
  Map<String, dynamic>? rec;

  El(this.type,
      {String? id,
      this.len = 1,
      this.angle = 90,
      this.kind = '',
      this.to = '+z',
      this.spec,
      this.fit = '',
      this.variant = '',
      this.pn = '',
      this.open = 100,
      this.draw = 0,
      this.name = '',
      this.k = 0,
      this.dh = 0,
      List<El>? side,
      this.rec})
      : id = id ?? newId(),
        side = side ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        if (type == 'pipe') 'len': len,
        if (type == 'elbow') 'angle': angle,
        if (type == 'elbow' || type == 'tee') 'kind': kind,
        if (type == 'elbow' || type == 'tee') 'to': to,
        if (spec != null) 'spec': spec!.toJson(),
        if (type == 'fit') 'fit': fit,
        if (variant.isNotEmpty) 'variant': variant,
        if (pn.isNotEmpty) 'pn': pn,
        if (type == 'fit' && open < 100) 'open': open,
        if (type == 'tee' && draw > 0) 'draw': draw,
        if (type == 'tee' && side.isNotEmpty) 'side': [for (final e in side) e.toJson()],
        if (type == 'custom') 'name': name,
        if (type == 'custom') 'k': k,
        if (type == 'custom') 'dh': dh,
        if (type == 'custom' && rec != null) 'rec': cleanSnapshot(rec),
      };

  factory El.fromJson(Map<String, dynamic> j) => El(
        j['type'] as String? ?? 'pipe',
        id: j['id'] as String?,
        len: (j['len'] as num?)?.toDouble() ?? 1,
        angle: (j['angle'] as num?)?.toInt() ?? 90,
        kind: j['kind'] as String? ?? '',
        to: j['to'] as String? ?? '+z',
        spec: j['spec'] == null
            ? null
            : PipeSpec.fromJson(Map<String, dynamic>.from(j['spec'] as Map)),
        fit: j['fit'] as String? ?? '',
        variant: j['variant'] as String? ?? '',
        pn: j['pn'] as String? ?? '',
        draw: math.max(0.0, (j['draw'] as num?)?.toDouble() ?? 0),
        side: [
          for (final e in (j['side'] as List? ?? const []))
            El.fromJson(Map<String, dynamic>.from(e as Map))
        ],
        open: ((j['open'] as num?)?.toDouble() ?? 100).clamp(5, 100).toDouble(),
        name: j['name'] as String? ?? '',
        k: (j['k'] as num?)?.toDouble() ?? 0,
        dh: (j['dh'] as num?)?.toDouble() ?? 0,
        rec: cleanSnapshot(j['rec']),
      );

  /// Yeni kimlikli kopya (te'nin kolu da yeni kimliklerle kopyalanır).
  El copy() {
    final c = El.fromJson(toJson());
    for (final e in walkEls([c])) {
      e.id = newId();
    }
    return c;
  }

  /// Te'nin diğer çıkışına giden toplam debi: kol ucu + kol içindeki te'lerin kolları.
  double get sideFlow => draw + nestedSideFlow;

  /// Kol içindeki te'lerin kollarına giden debi.
  double get nestedSideFlow =>
      side.fold(0.0, (a, e) => a + (e.type == 'tee' ? e.sideFlow : 0));
}

/// [els] ve te kollarındaki bütün elemanlar; kol elemanları te'den hemen sonra gelir.
Iterable<El> walkEls(List<El> els) sync* {
  for (final e in els) {
    yield e;
    if (e.type == 'tee') yield* walkEls(e.side);
  }
}

const flowUnits = ['m³/h', 'L/s', 'L/min'];

double flowToM3s(double v, String unit) => switch (unit) {
      'L/s' => v / 1000,
      'L/min' => v / 60000,
      _ => v / 3600,
    };

class Project {
  String id;
  String workspaceId; // 'local' = yalnızca bu cihaz
  String name;
  String notes;
  /// friction | single | gas | network | pump | channel | tank
  String module;
  String fluid;
  double tempC;
  double customRho;
  double customNu; // m2/s
  double flow;
  String flowUnit;
  PipeSpec startSpec;
  String startDir;
  double p1Bar; // hat başı basıncı (efektif)
  double p2Bar; // hat sonunda istenen basınç
  double pumpEff; // %
  List<El> els;

  /// Modül yükü: JSON-güvenli, kaydedilir ve senkronlanır (friction dışı modüller).
  Map<String, dynamic> ext;

  // senkron meta
  int updatedAt; // ms
  bool dirty;
  bool deleted;

  /// Çöp kutusundan da kaldırıldı (kalıcı silindi). Bulut kaydında sunucuya silindi
  /// olarak gider; çöp kutusunda görünmez.
  bool purged;
  String updatedBy;

  Project({
    String? id,
    this.workspaceId = 'local',
    this.name = '',
    this.notes = '',
    this.module = 'friction',
    this.fluid = 'water',
    this.tempC = 20,
    this.customRho = 1000,
    this.customNu = 1e-6,
    this.flow = 20,
    this.flowUnit = 'm³/h',
    PipeSpec? startSpec,
    this.startDir = '+x',
    this.p1Bar = 0,
    this.p2Bar = 0,
    this.pumpEff = 70,
    List<El>? els,
    Map<String, dynamic>? ext,
    int? updatedAt,
    this.dirty = true,
    this.deleted = false,
    this.purged = false,
    this.updatedBy = '',
  })  : id = id ?? newId(),
        startSpec = startSpec ?? PipeSpec('steel_sch40', 'DN50'),
        els = els ?? [],
        ext = ext ?? <String, dynamic>{},
        updatedAt = updatedAt ?? DateTime.now().millisecondsSinceEpoch;

  /// Ana hat ve kollardaki bütün elemanlar.
  Iterable<El> get allEls => walkEls(els);

  El? elById(String? id) {
    for (final e in allEls) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Elemanın bulunduğu liste (ana hat ya da bir te kolu) ve oradaki sırası.
  (List<El>, int)? locate(String? id) {
    (List<El>, int)? find(List<El> list) {
      for (final (i, e) in list.indexed) {
        if (e.id == id) return (list, i);
        if (e.type == 'tee') {
          final hit = find(e.side);
          if (hit != null) return hit;
        }
      }
      return null;
    }

    return id == null ? null : find(els);
  }

  double get rho => switch (fluid) {
        'water' => waterDensity(tempC),
        'custom' => customRho,
        _ => fluidById(fluid).rho,
      };

  double get nu => switch (fluid) {
        'water' => waterViscosity(tempC) / waterDensity(tempC),
        'custom' => customNu,
        _ => fluidById(fluid).nu,
      };

  /// Sunucuya giden hesap verisi.
  Map<String, dynamic> dataJson() => {
        'module': module,
        'notes': notes,
        'fluid': fluid,
        'tempC': tempC,
        'customRho': customRho,
        'customNu': customNu,
        'flow': flow,
        'flowUnit': flowUnit,
        'startSpec': startSpec.toJson(),
        'startDir': startDir,
        'p1Bar': p1Bar,
        'p2Bar': p2Bar,
        'pumpEff': pumpEff,
        'els': [for (final e in els) e.toJson()],
        'ext': ext,
        if (purged) 'purged': true,
      };

  void applyData(Map<String, dynamic> d) {
    double n(String k, double def) => (d[k] as num?)?.toDouble() ?? def;
    module = d['module'] as String? ?? 'friction';
    notes = d['notes'] as String? ?? '';
    fluid = d['fluid'] as String? ?? 'water';
    tempC = n('tempC', 20);
    customRho = n('customRho', 1000);
    customNu = n('customNu', 1e-6);
    flow = n('flow', 20);
    flowUnit = d['flowUnit'] as String? ?? 'm³/h';
    startSpec = d['startSpec'] == null
        ? PipeSpec('steel_sch40', 'DN50')
        : PipeSpec.fromJson(Map<String, dynamic>.from(d['startSpec'] as Map));
    startDir = d['startDir'] as String? ?? '+x';
    p1Bar = n('p1Bar', 0);
    p2Bar = n('p2Bar', 0);
    pumpEff = n('pumpEff', 70);
    els = [
      for (final e in (d['els'] as List? ?? const []))
        El.fromJson(Map<String, dynamic>.from(e as Map))
    ];
    ext = deepCopyJson(d['ext']);
    purged = d['purged'] == true;
  }

  /// Yerel depolama biçimi.
  Map<String, dynamic> toJson() => {
        'id': id,
        'workspaceId': workspaceId,
        'name': name,
        'updatedAt': updatedAt,
        'dirty': dirty,
        'deleted': deleted,
        'updatedBy': updatedBy,
        'data': dataJson(),
      };

  factory Project.fromJson(Map<String, dynamic> j) {
    final p = Project(
      id: j['id'] as String?,
      workspaceId: j['workspaceId'] as String? ?? 'local',
      name: j['name'] as String? ?? '',
      updatedAt: (j['updatedAt'] as num?)?.toInt(),
      dirty: j['dirty'] as bool? ?? false,
      deleted: j['deleted'] as bool? ?? false,
      updatedBy: j['updatedBy'] as String? ?? '',
    );
    p.applyData(Map<String, dynamic>.from(j['data'] as Map? ?? const {}));
    return p;
  }
}

/// JSON-güvenli bir haritanın derin kopyası (Map değilse boş harita).
Map<String, dynamic> deepCopyJson(Object? v) {
  if (v is! Map) return <String, dynamic>{};
  try {
    return Map<String, dynamic>.from(jsonDecode(jsonEncode(v)) as Map);
  } catch (_) {
    return <String, dynamic>{};
  }
}

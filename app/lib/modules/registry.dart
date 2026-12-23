import 'package:material_ui/material_ui.dart';

import '../core/hydraulics.dart';
import '../core/model.dart';
import '../core/settings.dart';
import '../ui/common.dart';
import '../ui/db_page.dart';
import '../ui/editor_page.dart';
import '../ui/friction_units.dart';
import 'channel/channel_page.dart';
import 'convert/convert_page.dart';
import 'gas/gas_page.dart';
import 'gas/gas_props_page.dart';
import 'network/net_samples.dart';
import 'network/network_page.dart';
import 'pump/pump_page.dart';
import 'single/single_page.dart';
import 'tank/tank_page.dart';

/// Bir hesap modülü (projeli) veya araç (projesiz) tanımı.
class ModuleDef {
  /// friction | single | gas | network | pump | channel | tank | (araçlar) convert | gasprops | db
  final String id;
  final IconData icon;
  final String tr, en; // başlık
  final String descTr, descEn; // tek satır açıklama
  /// false = araç: proje olmadan açılır, `page(null)` çağrılır.
  final bool hasProject;

  /// Modül renk kodu (hesap türleri renkle ayrılır).
  final Color Function(ColorScheme) accent;

  /// Sayfa. Projeli modüllerde [projectId] dolu, araçlarda null.
  final Widget Function(String? projectId) page;

  /// Ana sayfa kartı için tek satırlık sonuç özeti; [AppSettings] kullanıcının birim,
  /// basınç referansı (gösterge/mutlak) ve atmosfer ayarlarıdır (`Store.settings`).
  final String Function(T t, Project p, AppSettings s)? summary;

  const ModuleDef({
    required this.id,
    required this.icon,
    required this.tr,
    required this.en,
    required this.descTr,
    required this.descEn,
    required this.hasProject,
    required this.accent,
    required this.page,
    this.summary,
  });

  String title(T t) => t(tr, en);
  String desc(T t) => t(descTr, descEn);
}

/// Örnek sistem: boş bir projeyi (modülü [module]) doldurur.
class SampleDef {
  final String id;
  final String module;
  final String tr, en;
  final String descTr, descEn;

  /// [Store.create] ile oluşturulmuş yeni projeyi doldurur (ad hariç). Hazır metinler
  /// (başlık, notlar, akışkan adı) [isTr] diline göre yazılır (varsayılan Türkçe).
  final void Function(Project p, {bool isTr}) apply;

  const SampleDef({
    required this.id,
    required this.module,
    required this.tr,
    required this.en,
    required this.descTr,
    required this.descEn,
    required this.apply,
  });

  String title(T t) => t(tr, en);
  String desc(T t) => t(descTr, descEn);
}

Color _pick(ColorScheme cs, int light, int dark) =>
    Color(cs.brightness == Brightness.dark ? dark : light);

/// Sürtünme kaybı kartının özeti: Hm, Q, eleman sayısı (projenin kendi birimleriyle;
/// [s] imza birliği için).
String frictionSummary(T t, Project p, [AppSettings? s]) {
  final r = calculate(p);
  final u = FrictionUnits.of(s, p);
  return 'Hm ${u.nu(t, 'head', r.hTotal)} · Q ${u.flowText(t, p.flow)} · '
      '${p.allEls.length} ${t('eleman', 'elements')}';
}

final List<ModuleDef> modules = [
  ModuleDef(
    id: 'friction',
    icon: Icons.timeline,
    tr: 'Sürtünme kaybı',
    en: 'Friction loss',
    descTr: 'Boru hattını kur; kayıplar, izometri ve pompa basma yüksekliği',
    descEn: 'Build the line; losses, isometric view and pump head',
    hasProject: true,
    accent: (cs) => _pick(cs, 0xFF1E3A5F, 0xFF9CC2F5),
    page: (id) => EditorPage(id!),
    summary: frictionSummary,
  ),
  ModuleDef(
    id: 'single',
    icon: Icons.straighten,
    tr: 'Tek boru',
    en: 'Single pipe',
    descTr: 'Debi, çap veya kayıptan bilinmeyeni çöz',
    descEn: 'Solve for flow, diameter or head loss',
    hasProject: true,
    accent: (cs) => _pick(cs, 0xFF2563EB, 0xFF8FB4FF),
    page: (id) => SinglePage(projectId: id!),
    summary: singleSummary,
  ),
  ModuleDef(
    id: 'gas',
    icon: Icons.local_fire_department_outlined,
    tr: 'Gaz hattı',
    en: 'Gas line',
    descTr: 'Doğal gaz, hava ve gaz hatlarında basınç kaybı',
    descEn: 'Pressure drop in natural gas, air and gas lines',
    hasProject: true,
    accent: (cs) => _pick(cs, 0xFFC2410C, 0xFFFDBA74),
    page: (id) => GasPage(projectId: id!),
    summary: gasSummary,
  ),
  ModuleDef(
    id: 'network',
    icon: Icons.hub_outlined,
    tr: 'Şebeke',
    en: 'Network',
    descTr: 'Boru şebekesi simülasyonu: düğüm basınçları, debiler',
    descEn: 'Pipe network simulation: node pressures, flows',
    hasProject: true,
    accent: (cs) => _pick(cs, 0xFF0F766E, 0xFF5EEAD4),
    page: (id) => NetworkPage(projectId: id!),
    summary: networkSummary,
  ),
  ModuleDef(
    id: 'pump',
    icon: Icons.settings_suggest_outlined,
    tr: 'Pompa',
    en: 'Pump',
    descTr: 'Sistem eğrisi, çalışma noktası, NPSH ve güç',
    descEn: 'System curve, duty point, NPSH and power',
    hasProject: true,
    accent: (cs) => _pick(cs, 0xFF7C3AED, 0xFFC4B5FD),
    page: (id) => PumpPage(projectId: id!),
    summary: pumpSummary,
  ),
  ModuleDef(
    id: 'channel',
    icon: Icons.water_outlined,
    tr: 'Açık kanal',
    en: 'Open channel',
    descTr: 'Kanal, kısmi dolu boru ve savak akışı',
    descEn: 'Channels, partially full pipes and weirs',
    hasProject: true,
    accent: (cs) => _pick(cs, 0xFF0369A1, 0xFF7DD3FC),
    page: (id) => ChannelPage(projectId: id!),
    summary: channelSummary,
  ),
  ModuleDef(
    id: 'tank',
    icon: Icons.propane_tank_outlined,
    tr: 'Tank',
    en: 'Tank',
    descTr: 'Hacim, doldurma ve boşaltma süresi',
    descEn: 'Volume, filling and draining time',
    hasProject: true,
    accent: (cs) => _pick(cs, 0xFF047857, 0xFF4ADE9F),
    page: (id) => TankPage(projectId: id!),
    summary: tankSummary,
  ),
  // ---- araçlar (projesiz) ----
  ModuleDef(
    id: 'convert',
    icon: Icons.swap_horiz,
    tr: 'Birim çevirici',
    en: 'Unit converter',
    descTr: '24 kategori, tüm birimler bir arada',
    descEn: '24 categories, all units at once',
    hasProject: false,
    accent: (cs) => _pick(cs, 0xFF475569, 0xFFB4C0D0),
    page: (_) => const ConvertPage(),
  ),
  ModuleDef(
    id: 'gasprops',
    icon: Icons.science_outlined,
    tr: 'Gaz özellikleri',
    en: 'Gas properties',
    descTr: 'Yoğunluk, viskozite, sıkıştırılabilirlik',
    descEn: 'Density, viscosity, compressibility',
    hasProject: false,
    accent: (cs) => _pick(cs, 0xFFB45309, 0xFFFCD34D),
    page: (_) => const GasPropsPage(),
  ),
  ModuleDef(
    id: 'db',
    icon: Icons.menu_book_outlined,
    tr: 'Veritabanları',
    en: 'Databases',
    descTr: 'Akışkanlar, borular, bağlantı parçaları, vanalar',
    descEn: 'Fluids, pipes, fittings, valves',
    hasProject: false,
    accent: (cs) => _pick(cs, 0xFF334155, 0xFFCBD5E1),
    page: (_) => const DbPage(),
  ),
];

/// Projeli modüller (yeni proje seçicisi).
List<ModuleDef> get projectModules => [for (final m in modules) if (m.hasProject) m];

/// Projesiz araçlar.
List<ModuleDef> get toolModules => [for (final m in modules) if (!m.hasProject) m];

/// Kimliğe göre modül; bilinmeyen kimlik `friction` döner (eski veri uyumu).
ModuleDef moduleById(String id) =>
    modules.firstWhere((m) => m.id == id, orElse: () => modules.first);

/// Örnek sistemler (lane N ekler).
final List<SampleDef> samples = [
  SampleDef(
    id: 'friction_booster',
    module: 'friction',
    tr: 'Hidrofor basma hattı',
    en: 'Booster discharge line',
    descTr: 'DN65 çelik, 25 m³/h, 12 m yükselen hat; vana, çekvalf, dirsekler',
    descEn: 'DN65 steel, 25 m³/h, 12 m rising line; valves, check valve, elbows',
    apply: _frictionBooster,
  ),
  // Şebeke örnekleri: ağ modeli proje yüküne (ext['network']) yazılır.
  for (final s in netSamples)
    SampleDef(
      id: s.id,
      module: 'network',
      tr: s.tr,
      en: s.en,
      descTr: s.descTr,
      descEn: s.descEn,
      apply: (p, {bool isTr = true}) {
        p.module = 'network';
        s.buildFor(isTr).writeExt(p.ext);
      },
    ),
];

void _frictionBooster(Project p, {bool isTr = true}) {
  p
    ..module = 'friction'
    ..fluid = 'water'
    ..tempC = 15
    ..flow = 25
    ..flowUnit = 'm³/h'
    ..startSpec = PipeSpec('steel_sch40', 'DN65')
    ..startDir = '+x'
    ..p1Bar = 0
    ..p2Bar = 2
    ..pumpEff = 70
    ..els = [
      El('fit', fit: 'gate'),
      El('fit', fit: 'chk_swing'),
      El('pipe', len: 4),
      El('elbow', angle: 90, kind: 'lr', to: '+z'),
      El('pipe', len: 12),
      El('elbow', angle: 90, kind: 'lr', to: '+y'),
      El('pipe', len: 18),
      El('elbow', angle: 90, kind: 'lr', to: '+x'),
      El('pipe', len: 6),
      El('fit', fit: 'gate'),
    ];
}

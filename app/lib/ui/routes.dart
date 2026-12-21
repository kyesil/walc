/// Adlandırılmış rotalar: web'de adres çubuğu açık sayfayı gösterir, yenileme ve
/// paylaşılan bağlantı aynı sayfayı açar.
///
/// - `/` ana sayfa
/// - `/{modül}/{projeId}` projeli modül (friction, single, gas, network, pump, …)
/// - `/friction/{projeId}/report` sürtünme kaybı raporu
/// - `/{araç}` projesiz araç (convert, gasprops, db)
/// - `/settings`, `/account`, `/help`, `/about`, `/trash`
library;

import 'package:material_ui/material_ui.dart';

import '../data/store.dart';
import '../modules/registry.dart';
import 'about_page.dart';
import 'common.dart';
import 'account_page.dart';
import 'help_page.dart';
import 'project_widgets.dart';
import 'home_page.dart';
import 'report_page.dart';
import 'settings_page.dart';

String projectRoute(String moduleId, String projectId) => '/$moduleId/$projectId';
String toolRoute(String moduleId) => '/$moduleId';
String reportRoute(String projectId) => '/friction/$projectId/report';

const settingsRoute = '/settings';
const accountRoute = '/account';
const helpRoute = '/help';
const aboutRoute = '/about';
const trashRoute = '/trash';

/// Rota adını sayfaya çevirir; tanınmayan veya silinmiş projeye giden ad için null.
Widget? pageForRoute(String? name, Store store) {
  final uri = Uri.tryParse(name ?? '/');
  if (uri == null) return null;
  final seg = [for (final s in uri.pathSegments) if (s.isNotEmpty) Uri.decodeComponent(s)];
  if (seg.isEmpty) return const HomePage();
  switch (seg.first) {
    case 'settings' when seg.length == 1:
      return const SettingsPage();
    case 'account' when seg.length == 1:
      return const AccountPage();
    case 'help' when seg.length == 1:
      return const HelpPage();
    case 'about' when seg.length == 1:
      return const AboutPage();
    case 'trash' when seg.length == 1:
      return const TrashPage();
  }
  final m = modules.where((m) => m.id == seg.first).firstOrNull;
  if (m == null) return null;
  if (!m.hasProject) return seg.length == 1 ? m.page(null) : null;
  if (seg.length < 2) return null;
  final p = store.byId(seg[1]);
  if (p == null || p.deleted || moduleById(p.module).id != m.id) return null;
  if (seg.length == 2) return ProjectGuard(projectId: p.id, child: m.page(p.id));
  if (seg.length == 3 && seg[2] == 'report' && m.id == 'friction') return ReportPage(p.id);
  return null;
}

/// MaterialApp.onGenerateRoute için.
Route<dynamic>? generateRoute(RouteSettings s, Store store) {
  final page = pageForRoute(s.name, store);
  if (page == null) return null;
  return MaterialPageRoute<dynamic>(settings: s, builder: (_) => page);
}

MaterialPageRoute<R> _routeFor<R>(BuildContext context, String name) {
  final page = pageForRoute(name, StoreScope.read(context));
  return MaterialPageRoute<R>(
      settings: RouteSettings(name: name), builder: (_) => page ?? const HomePage());
}

/// Adlandırılmış sayfa açar. Rota burada kurulur: uygulama düzeyindeki
/// onGenerateRoute'a bağlı kalmaz, adres çubuğu yine [name] olur.
Future<R?> pushPage<R extends Object?>(BuildContext context, String name) =>
    Navigator.of(context).push<R>(_routeFor<R>(context, name));

/// Açık sayfanın yerine adlandırılmış sayfa koyar.
Future<R?> replacePage<R extends Object?>(BuildContext context, String name) =>
    Navigator.of(context).pushReplacement<R, Object?>(_routeFor<R>(context, name));

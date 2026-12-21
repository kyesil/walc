import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_info.dart';
import 'data/store.dart';
import 'ui/common.dart';
import 'ui/home_page.dart';
import 'ui/routes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Web: /app/#/... yerine /app/friction/<id> biçiminde okunur adresler.
  usePathUrlStrategy();
  await initializeDateFormatting();
  final store = Store();
  await store.load();
  runApp(WalcApp(store));
}

class WalcApp extends StatelessWidget {
  final Store store;
  const WalcApp(this.store, {super.key});

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: store,
      child: MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        // Tema ve dil sistem ayarını izler.
        themeMode: ThemeMode.system,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        supportedLocales: const [Locale('tr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        localeResolutionCallback: (locale, supported) =>
            locale?.languageCode == 'tr' ? const Locale('tr') : const Locale('en'),
        // Adlandırılmış rotalar (bkz. ui/routes.dart); bilinmeyen adres ana sayfayı açar.
        onGenerateRoute: (s) => generateRoute(s, store),
        onUnknownRoute: (s) => MaterialPageRoute<dynamic>(
            settings: const RouteSettings(name: '/'), builder: (_) => const HomePage()),
      ),
    );
  }
}

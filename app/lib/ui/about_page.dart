import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_info.dart';
import '../engine/epanet_license.dart';
import 'common.dart';
import 'logo.dart';

/// Bağlantıyı tarayıcıda açar; açılamazsa adresi panoya kopyalayıp söyler.
Future<void> openLink(BuildContext context, String url) async {
  final t = T.of(context);
  final messenger = ScaffoldMessenger.of(context);
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
  if (ok) return;
  await Clipboard.setData(ClipboardData(text: url));
  messenger.showSnackBar(SnackBar(
      content: Text(t('Bağlantı açılamadı, adres kopyalandı: $url', 'Could not open the link, address copied: $url'))));
}

/// Hakkında: sürüm, geliştirici, kaynak kodu, lisans ve destek.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final soft = TextStyle(fontSize: 14, height: 1.4, color: cs.onSurfaceVariant);

    Widget link(String label, String value, String url) => ListTile(
          minTileHeight: 52,
          title: Text(label, style: const TextStyle(fontSize: 15)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(value, style: TextStyle(fontSize: 14, color: cs.primary, fontWeight: FontWeight.w600)),
            const SizedBox(width: 6),
            Icon(Icons.open_in_new, size: 16, color: cs.primary),
          ]),
          onTap: () => openLink(context, url),
        );

    return Scaffold(
      appBar: AppBar(title: Text(t('Hakkında', 'About'))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                const Align(alignment: Alignment.centerLeft, child: WalcLogo(height: 48)),
                const SizedBox(height: 2),
                Text(t('Sürüm $appVersion', 'Version $appVersion'), style: soft),
                const SizedBox(height: 12),
                Text(
                  t(
                    'Boru, pompa, gaz, kanal ve tank hesapları için açık kaynak bir uygulama. Hesaplar cihazınızda yapılır.',
                    'An open-source app for pipe, pump, gas, channel and tank calculations. Everything is calculated on your device.',
                  ),
                  style: const TextStyle(fontSize: 15, height: 1.45),
                ),
                const SizedBox(height: 16),
                // App Store kuralı 3.1.1: iOS uygulamasında dışarıya bağış bağlantısı gösterilmez.
                if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          t(
                            'Uygulama ücretsiz ve reklamsız. Beğendiysen geliştirilmesine destek olabilirsin.',
                            'The app is free and has no ads. If you like it, you can support its development.',
                          ),
                          style: soft,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => openLink(context, donateUrl),
                          icon: const Icon(Icons.favorite, size: 18, color: Color(0xFFE0245E)),
                          label: Text(t('Destek ol', 'Support')),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    link(t('Geliştirici', 'Developer'), developerName, developerUrl),
                    link(t('Kaynak kodu', 'Source code'), 'GitHub', sourceUrl),
                    link(t('Lisans', 'License'), licenseName, licenseUrl),
                    link(t('Hata bildir veya özellik iste', 'Report a bug or request a feature'), 'GitHub', issueUrl),
                    link(t('Gizlilik', 'Privacy'), t('Oku', 'Read'), privacyUrl),
                    ListTile(
                      minTileHeight: 52,
                      title: Text(t('Açık kaynak bileşenler', 'Open-source components'), style: const TextStyle(fontSize: 15)),
                      subtitle: Text(t('EPANET 2.3 (MIT) ve diğer kitaplıklar', 'EPANET 2.3 (MIT) and other libraries'),
                          style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        registerEpanetLicense();
                        showLicensePage(context: context, applicationName: appName, applicationVersion: appVersion);
                      },
                    ),
                  ]),
                ),
                const SizedBox(height: 16),
                Text(
                  t(
                    'Sonuçlar ön tasarım içindir. Can ve mal güvenliğini etkileyen tasarımları yetkili bir mühendis ayrıca doğrulamalıdır.',
                    'Results are for preliminary design. Designs that affect life or property must be checked by a qualified engineer.',
                  ),
                  style: soft,
                ),
                const SizedBox(height: 12),
                Text(t('Birlikte geliştiren: Claude', 'Built together with: Claude'), style: soft),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

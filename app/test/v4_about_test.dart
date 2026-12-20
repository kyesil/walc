import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:walc/core/app_info.dart';
import 'package:walc/data/store.dart';
import 'package:walc/ui/about_page.dart';
import 'package:walc/ui/account_page.dart';
import 'package:walc/ui/common.dart';

Future<void> _pump(WidgetTester tester, Locale locale, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('tr'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: buildTheme(Brightness.light),
    home: const AboutPage(),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('sürüm pubspec ile aynı', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':')[1].trim().split('+').first, appVersion);
  });

  testWidgets('TR, dar ekran: bağlantılar ve destek düğmesi; taşma yok', (tester) async {
    await _pump(tester, const Locale('tr'), const Size(360, 1200));
    for (final s in ['Hakkında', 'Destek ol', 'Geliştirici', 'Kaynak kodu', 'Lisans', 'GPL-3.0', 'Gizlilik']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('iOS: bağış bağlantısı gösterilmez', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pump(tester, const Locale('tr'), const Size(390, 1200));
    expect(find.text('Destek ol'), findsNothing);
    expect(find.text('Kaynak kodu'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('EN: bağlantı açılamazsa adres panoya kopyalanır', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
      return null;
    });
    const ch = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async => false);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
    await _pump(tester, const Locale('en'), const Size(800, 1200));
    await tester.tap(find.text('Support'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(copied, donateUrl);
  });

  testWidgets('açık kaynak bileşenler lisans sayfasını açar', (tester) async {
    await _pump(tester, const Locale('en'), const Size(800, 1200));
    await tester.tap(find.text('Open-source components'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('hesap silme: şifresiz kapalı, hata gösterilir, başarıda kapanır', (tester) async {
    final tried = <String>[];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('tr'),
      supportedLocales: const [Locale('tr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => showDialog<void>(
              context: c,
              builder: (_) => DeleteAccountDialog(onDelete: (p) async {
                    tried.add(p);
                    if (p != 'dogru') throw ApiException(403, 'wrong_password');
                  })),
          child: const Text('aç'),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Hesabı sil');
    await tester.tap(button);
    expect(tried, isEmpty);
    await tester.enterText(find.byType(TextField), 'yanlis');
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Şifre hatalı'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'dogru');
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(DeleteAccountDialog), findsNothing);
    expect(tried, ['yanlis', 'dogru']);
  });

  testWidgets('seçili FilterChip yazısı zeminde okunur', (tester) async {
    for (final b in Brightness.values) {
      final theme = buildTheme(b);
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(body: FilterChip(label: const Text('çip'), selected: true, onSelected: (_) {})),
      ));
      await tester.pumpAndSettle();
      expect(tester.renderObject<RenderParagraph>(find.text('çip')).text.style!.color, theme.colorScheme.onPrimary);
    }
  });
}

import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import 'common.dart';
import 'pill_nav.dart';
import 'project_widgets.dart';

/// Ekran genişlik sınıfları (ORTAK UX: telefon < 700, tablet ≥ 700, geniş ≥ 1100).
enum SizeClass { phone, tablet, wide }

SizeClass sizeClassOf(double width) => width >= 1100
    ? SizeClass.wide
    : width >= 700
        ? SizeClass.tablet
        : SizeClass.phone;

/// Modül sayfaları için ortak kabuk: üst çubuk + (geniş ekranda) giriş | sonuç
/// yan yana, dar ekranda alt alta. [inputs] ve [results] kaydırılabilir sütunlara
/// yerleştirilir. Kendi düzenini isteyen modül bunu kullanmak zorunda değildir.
class ModuleScaffold extends StatelessWidget {
  const ModuleScaffold({
    super.key,
    required this.title,
    this.project,
    required this.inputs,
    this.results = const [],
    this.actions = const [],
    this.accent,
    this.bottom,
    this.floatingActionButton,
    this.wideBreakpoint = 1100,
    this.maxWidth = 1400,
  });

  final String title;

  /// Verilirse başlık bu kaydın adıdır ve yerinde düzenlenir ([title] ad boşken görünür);
  /// üst çubuğa not düğmesi eklenir.
  final Project? project;
  final List<Widget> inputs;
  final List<Widget> results;
  final List<Widget> actions;

  /// Modül renk kodu (üst çubukta ince şerit).
  final Color? accent;
  final Widget? bottom;
  final Widget? floatingActionButton;
  final double wideBreakpoint;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final floating = bottom is PillNav; // içerik yüzen sekme çubuğunun altından kayar
    return Scaffold(
      appBar: AppBar(
        titleSpacing: project == null ? null : 0,
        title: project == null
            ? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)
            : ProjectTitle(project!, fallback: title),
        actions: [if (project != null) ProjectNoteButton(project!), ...actions, const SizedBox(width: 4)],
        bottom: accent == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: Container(height: 3, color: accent)),
      ),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottom,
      extendBody: floating,
      body: SafeArea(
        bottom: !floating,
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= wideBreakpoint && results.isNotEmpty;
          Widget col(List<Widget> children) => ListView(
                padding: EdgeInsets.fromLTRB(
                    16, 8, 16, floating ? MediaQuery.paddingOf(context).bottom + 24 : 96),
                children: children,
              );
          final body = wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 5, child: col(inputs)),
                  VerticalDivider(width: 1, color: cs.outlineVariant),
                  Expanded(flex: 6, child: col(results)),
                ])
              : col([...inputs, if (results.isNotEmpty) const SizedBox(height: 8), ...results]);
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth), child: body),
          );
        }),
      ),
    );
  }
}

/// Henüz uygulanmamış modül/araç için geçici sayfa (stub).
class ComingSoonPage extends StatelessWidget {
  const ComingSoonPage({super.key, required this.title, this.icon = Icons.construction});
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: cs.outline),
            const SizedBox(height: 16),
            Text(t('Yakında', 'Coming soon'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                t('Bu bölüm hazırlanıyor. Projeniz kaydedildi.',
                    'This section is being built. Your project is saved.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant, height: 1.4)),
          ]),
        ),
      ),
    );
  }
}

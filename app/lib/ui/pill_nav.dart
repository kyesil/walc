import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

typedef PillItem = ({IconData icon, IconData? selected, String label});

/// Alt sekme çubuğu: ortada duran, dar ve yüzen hap. İçerik altından kayar; kullanan
/// `Scaffold` `extendBody: true` olmalı, listeler alttan `MediaQuery.paddingOf` kadar boşluk bırakmalı.
class PillNav extends StatelessWidget {
  final List<PillItem> items;
  final int index;
  final ValueChanged<int> onTap;

  /// Hapın sağındaki yuvarlak düğme.
  final ({IconData icon, String label, VoidCallback onTap})? action;
  const PillNav({super.key, required this.items, required this.index, required this.onTap, this.action});

  static const height = 54.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final a = action;

    Widget item(int i) {
      final sel = i == index;
      final color = sel ? cs.primary : cs.onSurfaceVariant;
      return Semantics(
        button: true,
        selected: sel,
        child: Material(
          color: sel ? cs.primary.withValues(alpha: 0.14) : Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onTap(i),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 92, minHeight: height - 6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(sel ? items[i].selected ?? items[i].icon : items[i].icon, size: 21, color: color),
                  const SizedBox(height: 2),
                  Text(items[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5,
                          height: 1.15,
                          fontWeight: sel ? FontWeight.w700 : FontWeight.w600,
                          color: color)),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    Widget glass({required Widget child}) => DecoratedBox(
          decoration: ShapeDecoration(shape: const StadiumBorder(), shadows: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 18, offset: const Offset(0, 5))
          ]),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(height),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                    color: cs.surfaceContainerHigh.withValues(alpha: 0.86),
                    shape: StadiumBorder(side: BorderSide(color: cs.outlineVariant))),
                child: child,
              ),
            ),
          ),
        );

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: glass(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < items.length; i++) Flexible(child: item(i)),
                  ]),
                ),
              ),
            ),
            if (a != null) ...[
              const SizedBox(width: 10),
              FloatingActionButton(
                onPressed: a.onTap,
                tooltip: a.label,
                elevation: 3,
                shape: const CircleBorder(),
                child: Icon(a.icon, size: 26),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

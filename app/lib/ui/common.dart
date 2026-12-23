import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/fitting_snapshot.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import '../data/store.dart';
import 'friction_units.dart';

/// İki dilli metin: `t('Boru', 'Pipe')`. Dil sistem ayarından gelir.
class T {
  final bool isTr;
  const T(this.isTr);
  static T of(BuildContext c) =>
      T(Localizations.localeOf(c).languageCode == 'tr');
  String call(String tr, String en) => isTr ? tr : en;

  String n(double v, [int digits = 2]) {
    if (v.isNaN || v.isInfinite) return '-';
    final f = NumberFormat.decimalPatternDigits(
        locale: isTr ? 'tr' : 'en', decimalDigits: digits);
    return f.format(v);
  }

  /// Gereksiz sıfırları atarak yazar (uzunluk, debi girişi).
  String trim(double v, [int maxDigits = 3]) {
    final f = NumberFormat('0.${'#' * maxDigits}', isTr ? 'tr' : 'en');
    return f.format(v);
  }
}

double? parseNum(String s) =>
    double.tryParse(s.trim().replaceAll(' ', '').replaceAll(',', '.'));

class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child})
      : super(notifier: store);
  static Store of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  static Store read(BuildContext c) =>
      c.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}

// ---- Tema: design-system/walculator/MASTER.md ----

const _navy = Color(0xFF1E3A5F);
const _blue = Color(0xFF2563EB);
const _green = Color(0xFF047857);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final cs = ColorScheme.fromSeed(seedColor: _navy, brightness: b).copyWith(
    primary: dark ? const Color(0xFF9CC2F5) : _navy,
    onPrimary: dark ? const Color(0xFF0B1F38) : Colors.white,
    secondary: dark ? const Color(0xFF8FB4FF) : _blue,
    onSecondary: dark ? const Color(0xFF0B1F38) : Colors.white,
    tertiary: dark ? const Color(0xFF4ADE9F) : _green,
    onTertiary: dark ? const Color(0xFF052E1F) : Colors.white,
    surface: dark ? const Color(0xFF0E1726) : const Color(0xFFF8FAFC),
    onSurface: dark ? const Color(0xFFE8EEF6) : const Color(0xFF0F172A),
    surfaceContainerLowest: dark ? const Color(0xFF0A111D) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF131E30) : Colors.white,
    surfaceContainer: dark ? const Color(0xFF172438) : const Color(0xFFF1F4F8),
    surfaceContainerHigh: dark ? const Color(0xFF1D2C43) : const Color(0xFFE8EDF3),
    surfaceContainerHighest: dark ? const Color(0xFF24354F) : const Color(0xFFDFE6EE),
    onSurfaceVariant: dark ? const Color(0xFFB4C0D0) : const Color(0xFF475569),
    outline: dark ? const Color(0xFF5B6B82) : const Color(0xFF94A3B8),
    outlineVariant: dark ? const Color(0xFF2B3A52) : const Color(0xFFD5DCE5),
    error: dark ? const Color(0xFFFF8A80) : const Color(0xFFC62828),
  );
  final base = ThemeData(colorScheme: cs, useMaterial3: true);
  final radius = BorderRadius.circular(12);
  final btnShape = RoundedRectangleBorder(borderRadius: radius);
  const btnText = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
  return base.copyWith(
    scaffoldBackgroundColor: cs.surface,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surface,
      foregroundColor: cs.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: TextStyle(
          fontSize: 20, fontWeight: FontWeight.w700, color: cs.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: cs.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
          borderRadius: radius, side: BorderSide(color: cs.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: const Size(64, 52), shape: btnShape, textStyle: btnText)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: const Size(64, 52),
            shape: btnShape,
            textStyle: btnText,
            side: BorderSide(color: cs.outline))),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            minimumSize: const Size(48, 48), shape: btnShape, textStyle: btnText)),
    iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      side: BorderSide(color: cs.outline),
      // FilterChip seçiliyken de bu stili kullanır; renk duruma göre değişmeli.
      labelStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) && !s.contains(WidgetState.disabled)
              ? cs.onPrimary
              : cs.onSurface)),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      showCheckmark: false,
      selectedColor: cs.primary,
      secondaryLabelStyle: TextStyle(
          fontSize: 15, fontWeight: FontWeight.w600, color: cs.onPrimary),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.surfaceContainerLowest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
          borderRadius: radius, borderSide: BorderSide(color: cs.outline)),
      enabledBorder: OutlineInputBorder(
          borderRadius: radius, borderSide: BorderSide(color: cs.outline)),
      focusedBorder: OutlineInputBorder(
          borderRadius: radius, borderSide: BorderSide(color: cs.secondary, width: 2)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: cs.tertiary,
      foregroundColor: cs.onTertiary,
      extendedTextStyle: btnText,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cs.surfaceContainerLow,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dividerTheme: DividerThemeData(color: cs.outlineVariant, space: 1),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
  );
}

// ---- Eleman sunumu ----

IconData elIcon(El e) => switch (e.type) {
      'pipe' => Icons.horizontal_rule,
      'elbow' => Icons.turn_right,
      'tee' => Icons.call_split,
      'reducer' => Icons.filter_list,
      'custom' => Icons.tune,
      _ => switch (fitById(e.fit).group) {
          'valve' => Icons.settings_input_component,
          'check' => Icons.keyboard_double_arrow_right,
          _ => Icons.adjust,
        },
    };

String dirLabel(T t, String code) => switch (code) {
      '+x' => t('X+ yönü', 'X+ direction'),
      '-x' => t('X− yönü', 'X− direction'),
      '+y' => t('Y+ yönü', 'Y+ direction'),
      '-y' => t('Y− yönü', 'Y− direction'),
      '+z' => t('Yukarı', 'Up'),
      _ => t('Aşağı', 'Down'),
    };

/// İzometrik ekrandaki yönün açısı (radyan, ekran koordinatı).
double dirScreenAngle(Vec3 d) {
  final dx = (d.x - d.y) * 0.8660254;
  final dy = -(d.x + d.y) * 0.5 - d.z;
  return math.atan2(dy, dx);
}

String elbowKindLabel(T t, String kind) => switch (kind) {
      'lr' => t('Uzun radyus (patent)', 'Long radius'),
      'sr' => t('Kısa radyus', 'Short radius'),
      'mitre' => t('Kesme (köşeli)', 'Mitre'),
      _ => t('Standart / dişli', 'Standard / threaded'),
    };

/// [u] verilirse uzunluklar ayardaki birimde yazılır.
/// Kol adı: 0 = ana hat.
String lineLabel(T t, int line) =>
    line == 0 ? t('Ana hat', 'Main line') : t('Kol $line', 'Branch $line');

/// Satırın görünen numarası: ana hatta `3`, 2 numaralı kolda `K2.3` (EN `B2.3`).
String rowNo(T t, CalcResult r, int i) {
  final l = r.lineOfRow(i);
  return l.isMain ? '${i + 1}' : '${t('K', 'B')}${l.index}.${i - l.first + 1}';
}

String elTitle(T t, El e, [FrictionUnits u = const FrictionUnits(null)]) => switch (e.type) {
      'pipe' => '${t('Boru', 'Pipe')} · ${u.trimU(t, 'length', e.len)}',
      'elbow' => '${e.angle}° ${t('dirsek', 'elbow')}',
      'tee' => e.kind == 'branch'
          ? (e.spec != null ? t('İnegal te (branş)', 'Reducing tee (branch)')
              : t('Eşit te (branş)', 'Equal tee (branch)'))
          : t('Te (düz geçiş)', 'Tee (run)'),
      'reducer' => t('Redüksiyon', 'Reducer'),
      'custom' => e.rec != null
          ? snapshotName(e.rec!, t.isTr)
          : (e.name.isEmpty ? t('Özel kayıp', 'Custom loss') : e.name),
      _ => fitById(e.fit).name(t.isTr),
    };

String elSubtitle(T t, ElRow r, [FrictionUnits u = const FrictionUnits(null)]) {
  final e = r.el;
  final parts = <String>[
    switch (e.type) {
      'pipe' => r.spec.label(t.isTr),
      'elbow' => '${elbowKindLabel(t, e.kind)} · ${r.spec.short}',
      'reducer' => '${r.spec.short} → ${r.specOut.short}',
      'tee' => [
          e.spec != null && e.kind == 'branch' ? '${r.spec.short} → ${r.specOut.short}' : r.spec.short,
          if (r.qDraw > 0) e.side.isEmpty
                ? t('çekilen ${u.trimFlow(t, r.qDraw)}', 'draw-off ${u.trimFlow(t, r.qDraw)}')
                : t('kola ${u.trimFlow(t, r.qDraw)}', 'to branch ${u.trimFlow(t, r.qDraw)}'),
        ].join(' · '),
      'custom' => [
          if (r.k > 0) 'K=${t.trim(r.k)}',
          if (e.dh > 0) u.trimU(t, 'head', e.dh),
        ].join(' · '),
      _ => [
          r.spec.short,
          if (e.variant.isNotEmpty) e.variant,
          if (e.pn.isNotEmpty) e.pn,
          if (e.type == 'fit' && e.open < 100) t('%${e.open.round()} açık', '${e.open.round()}% open'),
        ].join(' · '),
    }
  ];
  return parts.where((s) => s.isNotEmpty).join(' · ');
}

/// Hız uyarıları ve hat denetimleri. [vMin]/[vMax] m/s (hat görevinin hız bandı);
/// [u] gösterim birimleri.
List<String> warnings(T t, Project p, CalcResult r,
    {double vMin = 0.5, double vMax = 3.0, FrictionUnits u = const FrictionUnits(null)}) {
  String vel(double v) => u.nu(t, 'velocity', v);
  String lim(double v) => u.trimU(t, 'velocity', v);
  final w = <String>[];
  if (p.els.isEmpty) return w;
  if (r.totalLen > 0 && r.vMax > vMax) {
    w.add(t('Hız yüksek: ${vel(r.vMax)} (> ${lim(vMax)}). Çapı büyütmeyi düşünün.',
        'High velocity: ${vel(r.vMax)} (> ${lim(vMax)}). Consider a larger size.'));
  }
  if (r.totalLen > 0 && r.vMin > 0 && r.vMin < vMin) {
    w.add(t('Hız düşük: ${vel(r.vMin)} (< ${lim(vMin)}). Çökelme riski.',
        'Low velocity: ${vel(r.vMin)} (< ${lim(vMin)}). Sedimentation risk.'));
  }
  if (r.rows.any((x) => x.el.type == 'pipe' && x.re > 0 && x.re < 4000)) {
    w.add(t('Akış laminer/geçiş bölgesinde (Re < 4000).',
        'Flow is laminar/transitional (Re < 4000).'));
  }
  // debisi olmayan uçlar
  final asked = p.els.fold(0.0, (a, e) => a + (e.type == 'tee' ? e.sideFlow : 0));
  if (asked > r.q * (1 + 1e-9)) {
    w.add(t('Kollara verilen debi (${u.trimFlow(t, asked)}) hattaki debiden büyük: bazı uçlara akış ulaşmıyor.',
        'The branch flows (${u.trimFlow(t, asked)}) exceed the line flow: some ends get no flow.'));
  } else {
    final main = r.lines.first;
    final lastTee = main.rows.lastIndexWhere((x) => x.qDraw > 0);
    if (lastTee >= 0 && main.qOut <= r.q * 1e-9 && lastTee < main.rows.length - 1) {
      w.add(t('Te çıkışlarından çekilen debi hattaki debiye eşit: sonraki elemanlarda akış yok.',
          'The tees draw off the whole flow: the following elements carry no flow.'));
    }
  }
  if (r.q > 0) {
    final dry = [
      for (final l in r.lines)
        if (!l.isMain && l.tee!.draw <= 0) lineLabel(t, l.index)
    ];
    if (dry.isNotEmpty) {
      w.add(t('${dry.join(', ')}: uç debisi girilmedi, kolun ucunda akış yok.',
          '${dry.join(', ')}: no end flow entered, so the branch end carries no flow.'));
    }
  }
  if (r.hTotal < 0) {
    w.add(t('Hm negatif: hat pompasız, kendi basıncı/kotu ile akar.',
        'Negative head: line flows by its own pressure/elevation, no pump needed.'));
  }
  return w;
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(text.toUpperCase(),
            style: TextStyle(
                fontSize: 12,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/advisor.dart';
import '../core/catalog.dart';
import '../core/friction_limits.dart';
import '../core/hydraulics.dart';
import '../core/model.dart';
import '../core/pressure_ref.dart';
import '../core/profile.dart';
import '../core/settings.dart';
import 'common.dart';
import 'export.dart';
import 'friction_units.dart';
import 'iso_shapes.dart';
import 'unit_field.dart' show settingsOf;

const _tab = [FontFeature.tabularFigures()];

// ------------------------------------------------------------------ text --

String fitName(T t, String id) {
  final f = fitById(id);
  return t(f.tr, f.en);
}

String seriesName(T t, String id) {
  final s = seriesById(id);
  return t(s.tr, s.en);
}

String lineRoleLabel(T t, LineRole r) => switch (r) {
      LineRole.suction => t('Emme hattı', 'Suction line'),
      LineRole.discharge => t('Basma hattı', 'Discharge line'),
      LineRole.gravity => t('Cazibeli hat', 'Gravity line'),
    };

String showLabel(T t, String show) => switch (show) {
      'v' => t('Hız', 'Velocity'),
      'unit' => t('Birim kayıp', 'Unit loss'),
      'p' => t('Basınç', 'Pressure'),
      _ => t('Yok', 'None'),
    };

/// One-line title of a suggestion.
String adviceTitle(T t, Advice a) {
  final n = a.count > 1 ? ' (×${a.count})' : '';
  return switch (a.kind) {
    AdviceKind.upsizeRun => t('Çapı büyüt: ${a.from} → ${a.to}', 'Upsize: ${a.from} → ${a.to}'),
    AdviceKind.upsizeLine =>
      t('Tüm hattı bir çap büyüt', 'Upsize the whole line by one size'),
    AdviceKind.valveSwap || AdviceKind.checkSwap =>
      '${fitName(t, a.from)} → ${fitName(t, a.to)}$n',
    AdviceKind.elbowKind =>
      '${t('Dirsek', 'Elbow')}: ${elbowKindLabel(t, a.from)} → ${elbowKindLabel(t, a.to)}$n',
    AdviceKind.elbow2x45 => t('90° dirsek yerine 2 × 45°$n', '2 × 45° instead of a 90° elbow$n'),
    AdviceKind.material =>
      '${seriesName(t, a.from)} → ${seriesName(t, a.to)} ${a.toSize}',
  };
}

/// Why the suggestion is made.
String adviceReason(T t, Advice a, {AppSettings? settings}) {
  final u = FrictionUnits(settings);
  final why = switch (a.trigger) {
    TriggerKind.unitLoss => t('Birim kayıp yüksek', 'High unit loss'),
    TriggerKind.velocity => t('Hız önerilen bandın üstünde', 'Velocity above the recommended band'),
    TriggerKind.fitting => t('Tek eleman kaybın büyük payını alıyor', 'One element takes a large share of the loss'),
    TriggerKind.minorShare => t('Yerel kayıplar baskın', 'Minor losses dominate'),
    TriggerKind.hmShare => t('Kayıp, basma yüksekliğinin büyük kısmı', 'Loss is a large part of the pump head'),
  };
  final what = switch (a.kind) {
    AdviceKind.upsizeRun || AdviceKind.upsizeLine =>
      '${t('hız', 'velocity')} ${u.n(t, 'velocity', a.vBefore)} → ${u.nu(t, 'velocity', a.vAfter)}',
    AdviceKind.material => t('daha düzgün / geniş iç çap', 'smoother / larger bore'),
    AdviceKind.elbow2x45 => t('aynı yön, daha az kayıp', 'same direction, less loss'),
    _ => a.alt.isEmpty ? '' : t('alternatif: ${_altName(t, a)}', 'alternative: ${_altName(t, a)}'),
  };
  return what.isEmpty ? why : '$why · $what';
}

String _altName(T t, Advice a) => switch (a.kind) {
      AdviceKind.material => seriesName(t, a.alt),
      AdviceKind.valveSwap || AdviceKind.checkSwap => fitName(t, a.alt),
      _ => a.alt,
    };

/// Readable trigger line, e.g. "Birim kayıp 12,4 m/100 m (sınır 10)".
String triggerText(T t, Trigger g, {AppSettings? settings}) {
  final u = FrictionUnits(settings);
  final lim = t('sınır', 'limit');
  return switch (g.kind) {
    TriggerKind.unitLoss =>
      '${t('Birim kayıp', 'Unit loss')} ${g.size} ${t.n(g.value, 1)} ${u.unitLoss} ($lim ${t.trim(g.limit)})',
    TriggerKind.velocity =>
      '${t('Hız', 'Velocity')} ${g.size} ${u.nu(t, 'velocity', g.value)} ($lim ${u.n(t, 'velocity', g.limit, 1)})',
    TriggerKind.fitting =>
      '${t('Tek eleman payı', 'Single element share')} %${t.n(g.value * 100, 0)} ($lim %${t.n(g.limit * 100, 0)})',
    TriggerKind.minorShare =>
      '${t('Yerel kayıp payı', 'Minor loss share')} %${t.n(g.value * 100, 0)} ($lim %${t.n(g.limit * 100, 0)})',
    TriggerKind.hmShare =>
      '${t('Kaybın Hm içindeki payı', 'Loss share of Hm')} %${t.n(g.value * 100, 0)} ($lim %${t.n(g.limit * 100, 0)})',
  };
}

IsoSpec _adviceGlyph(Advice a, Project p) {
  final series = p.startSpec.series;
  return switch (a.kind) {
    AdviceKind.valveSwap || AdviceKind.checkSwap => IsoSpec.fit(a.to, series: series),
    AdviceKind.elbowKind => IsoSpec('elbow', series: series, elbowKind: a.to),
    AdviceKind.elbow2x45 => IsoSpec('elbow', series: series, angle: 45, elbowKind: a.to),
    AdviceKind.material => IsoSpec('pipe', series: a.to),
    _ => IsoSpec('reducer', series: series, ratio: 1.45),
  };
}

// --------------------------------------------------------------- advice --

/// Advisor output for a project, cached by its data so rebuilds are free.
class AdviceCache {
  String _key = '';
  List<Advice> _list = const [];
  List<Trigger> _triggers = const [];

  /// [settings] (velocity bands and advisor thresholds) take part in the cache key.
  (List<Advice>, List<Trigger>) of(Project p, CalcResult r, String dataKey,
      {AppSettings? settings}) {
    final key = settings == null ? dataKey : '$dataKey|${advisorSettingsKey(settings)}';
    if (key != _key) {
      _key = key;
      try {
        final lim = settings == null ? const AdvisorLimits() : advisorLimitsForProject(p, settings);
        _triggers = adviceTriggers(p, r, limits: lim);
        _list = _triggers.isEmpty ? const [] : advise(p, r, limits: lim);
      } catch (_) {
        _triggers = const [];
        _list = const [];
      }
    }
    return (_list, _triggers);
  }
}

class AdviceCard extends StatelessWidget {
  final Project p;
  final Advice advice;
  final VoidCallback? onApply;
  final VoidCallback? onFocus;
  final bool focused;
  const AdviceCard(
      {super.key, required this.p, required this.advice, this.onApply, this.onFocus, this.focused = false});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final a = advice;
    final st = settingsOf(context);
    final u = FrictionUnits(st);
    final metric = TextStyle(fontSize: 13, color: cs.onSurfaceVariant, fontFeatures: _tab);
    return Material(
      color: focused ? cs.secondaryContainer.withValues(alpha: 0.45) : cs.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: focused ? cs.secondary : cs.outlineVariant, width: focused ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onFocus,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                    color: cs.surfaceContainer, borderRadius: BorderRadius.circular(10)),
                child: IsoGlyph(_adviceGlyph(a, p), size: 48),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(adviceTitle(t, a),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurface)),
                  const SizedBox(height: 2),
                  Text(adviceReason(t, a, settings: st), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    const TextSpan(text: 'Hm  '),
                    TextSpan(text: u.n(t, 'head', a.hmBefore)),
                    const TextSpan(text: '  →  '),
                    TextSpan(
                        text: u.nu(t, 'head', a.hmAfter),
                        style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurface)),
                  ]), style: metric.copyWith(fontSize: 14)),
                  Text(
                      '${t('Kayıp', 'Loss')}  ${u.n(t, 'head', a.hLossBefore)} → ${u.nu(t, 'head', a.hLossAfter)}  ·  −${u.nu(t, 'head', a.gain)} (%${t.n(a.gainPct, 0)})',
                      style: metric),
                ]),
              ),
              if (onApply != null) ...[
                const SizedBox(width: 8),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
                  onPressed: onApply,
                  child: Text(t('Uygula', 'Apply')),
                ),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Suggestions with their triggers, or the quiet balanced state.
class AdvicePanel extends StatelessWidget {
  final Project p;
  final List<Advice> list;
  final List<Trigger> triggers;
  final ValueChanged<Advice>? onApply;
  final ValueChanged<Advice>? onFocus;
  final String? focusedKey;
  final bool showTitle;
  const AdvicePanel(
      {super.key,
      required this.p,
      required this.list,
      required this.triggers,
      this.onApply,
      this.onFocus,
      this.focusedKey,
      this.showTitle = true});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final children = <Widget>[];
    if (showTitle) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Icon(Icons.lightbulb_outline, size: 20, color: cs.primary),
          const SizedBox(width: 8),
          Text(t('Öneriler', 'Suggestions'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          if (list.isNotEmpty) ...[
            const SizedBox(width: 8),
            _Count(list.length),
          ],
        ]),
      ));
    }
    if (triggers.isEmpty) {
      children.add(_Balanced(
          title: t('Hat dengeli', 'Line looks balanced'),
          text: t('Hız ve kayıplar önerilen sınırlar içinde.',
              'Velocities and losses are within the recommended limits.')));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }
    for (final g in triggers.take(4)) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(g.strong ? Icons.error_outline : Icons.info_outline,
              size: 17, color: g.strong ? cs.error : cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
              child: Text(triggerText(t, g, settings: settingsOf(context)),
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant, fontFeatures: _tab))),
        ]),
      ));
    }
    children.add(const SizedBox(height: 6));
    if (list.isEmpty) {
      children.add(_Balanced(
          title: t('Güvenli bir iyileştirme bulunamadı', 'No safe improvement found'),
          text: t('Çap, vana ve malzeme seçenekleri kaybı belirgin azaltmıyor.',
              'Size, valve and material options do not reduce the loss noticeably.'),
          quiet: true));
    }
    for (final a in list) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: AdviceCard(
          p: p,
          advice: a,
          focused: a.key == focusedKey,
          onApply: onApply == null ? null : () => onApply!(a),
          onFocus: onFocus == null ? null : () => onFocus!(a),
        ),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

class _Count extends StatelessWidget {
  final int n;
  const _Count(this.n);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(color: cs.secondary, borderRadius: BorderRadius.circular(10)),
      child: Text('$n',
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w800, color: cs.onSecondary, fontFeatures: _tab)),
    );
  }
}

class _Balanced extends StatelessWidget {
  final String title;
  final String text;
  final bool quiet;
  const _Balanced({required this.title, required this.text, this.quiet = false});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(children: [
        Icon(quiet ? Icons.info_outline : Icons.check_circle_outline,
            color: quiet ? cs.onSurfaceVariant : cs.tertiary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(text, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}

/// Bottom sheet with the suggestions (phone / tablet).
Future<void> showAdviceSheet(BuildContext context,
    {required Project p,
    required List<Advice> list,
    required List<Trigger> triggers,
    ValueChanged<Advice>? onApply}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (context, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          AdvicePanel(
            p: p,
            list: list,
            triggers: triggers,
            onApply: onApply == null
                ? null
                : (a) {
                    Navigator.pop(context);
                    onApply(a);
                  },
          ),
        ],
      ),
    ),
  );
}

/// Compact suggestions button for the result bar (count badge).
class AdviceButton extends StatelessWidget {
  final int count;
  final bool strong;
  final VoidCallback onTap;
  const AdviceButton({super.key, required this.count, required this.strong, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final label = count == 0
        ? t('Öneri yok, hat dengeli', 'No suggestions, line looks balanced')
        : t('$count öneri', '$count suggestions');
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          child: SizedBox(
            width: 48,
            height: 52,
            child: Stack(alignment: Alignment.center, children: [
              Icon(count == 0 ? Icons.check_circle_outline : Icons.lightbulb_outline,
                  color: count == 0 ? cs.tertiary : (strong ? cs.error : cs.secondary)),
              if (count > 0)
                Positioned(
                  right: 4,
                  top: 8,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                        color: strong ? cs.error : cs.secondary,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: cs.surface, width: 1.5)),
                    child: Text('$count',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: strong ? cs.onError : cs.onSecondary)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------- view options --

/// Drawing view options: what to show, loss stations and drawing style.
class IsoViewOptions extends StatelessWidget {
  final FrictionView view;
  final ValueChanged<FrictionView> onChanged;
  const IsoViewOptions({super.key, required this.view, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final v = view;
    final u = FrictionUnits(settingsOf(context));
    Widget head(String s) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Text(s, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      head(t('Göster', 'Show')),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          for (final s in FrictionView.shows) ButtonSegment(value: s, label: Text(showLabel(t, s))),
        ],
        selected: {v.show},
        onSelectionChanged: (s) => onChanged(v.copyWith(show: s.first)),
      ),
      head(t('Çizim', 'Drawing')),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: '3d', label: Text(t('3B görsel', '3D illustrated'))),
          ButtonSegment(value: 'schematic', label: Text(t('Şematik', 'Schematic'))),
          ButtonSegment(value: 'technical', label: Text(t('Teknik', 'Technical'))),
        ],
        selected: {v.style},
        onSelectionChanged: (s) => onChanged(v.copyWith(style: s.first)),
      ),
      if (v.technical)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
              t('Tek çizgi boru, ölçüler, kotlar ve malzeme numaraları. Kuzey, Y+ yönüdür.',
                  'Single-line pipe with dimensions, elevations and item numbers. North is the Y+ direction.'),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        ),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t('Kayıp istasyonları', 'Loss stations')),
        subtitle: Text(t('Belirli aralıklarla toplam kayıp', 'Cumulative loss at regular distances')),
        value: v.stations,
        onChanged: (b) => onChanged(v.copyWith(stations: b)),
      ),
      if (v.stations)
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in FrictionView.steps)
            ChoiceChip(
              label: Text(u.trimU(t, 'length', s)),
              selected: v.step == s,
              onSelected: (_) => onChanged(v.copyWith(step: s)),
            ),
        ]),
    ]);
  }
}

Future<void> showIsoViewSheet(
    BuildContext context, FrictionView initial, ValueChanged<FrictionView> onChanged) {
  var v = initial;
  final t = T.of(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setS) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t('Çizim görünümü', 'Drawing view'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            IsoViewOptions(
              view: v,
              onChanged: (n) {
                setS(() => v = n);
                onChanged(n);
              },
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Floating button over the drawing that opens the view options.
class IsoViewButton extends StatelessWidget {
  final FrictionView view;
  final VoidCallback onTap;
  const IsoViewButton({super.key, required this.view, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final parts = [
      if (view.show != 'none') showLabel(t, view.show),
      if (view.stations) FrictionUnits(settingsOf(context)).trimU(t, 'length', view.step),
      if (view.schematic) t('Şematik', 'Schematic'),
      if (view.technical) t('Teknik', 'Technical'),
    ];
    return Semantics(
      button: true,
      label: t('Çizim görünümü', 'Drawing view'),
      child: Material(
        color: cs.surfaceContainerLowest.withValues(alpha: 0.95),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24), side: BorderSide(color: cs.outlineVariant)),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.layers_outlined, size: 20, color: cs.primary),
                if (parts.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(parts.join(' · '),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cs.onSurface)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- profile --

/// Station table rows for display / CSV: x, ΔhL interval, ΣhL, Δz, p, head, v.
/// [settings] decides the pressure reference (gauge / absolute); without it the
/// pressures are the model's gauge values.
List<List<String>> stationRows(T t, List<Station> st, {AppSettings? settings}) {
  // no "-0,000" from rounding noise
  final u = FrictionUnits(settings);
  String num(double v, int d) => t.n(v.abs() < 0.5 * math.pow(10, -d) ? 0 : v, d);
  String f(String q, double v, int d) => num(u.v(q, v), u.digits(q, d));
  return [
    for (final s in st)
      [
        f('length', s.x, 1),
        f('head', s.hInterval, 3),
        f('head', s.hCum, 3),
        f('elevation', s.z, 2),
        num(u.pressure(s.pBar), u.digits('pressure', 3)),
        f('head', s.head, 2),
        f('velocity', s.v, 2),
      ]
  ];
}

/// Column titles of the station table in the settings' units; the pressure column
/// carries the reference (`bar(g)` / `bar(a)` …) when [settings] is given.
List<String> stationHeader(T t, {AppSettings? settings}) {
  final u = FrictionUnits(settings);
  final h = u.sym('head');
  return [
    '${t('Konum', 'Position')} (${u.sym('length')})',
    '${t('Aralık kaybı', 'Interval loss')} ($h)',
    '${t('Toplam kayıp', 'Cumulative loss')} ($h)',
    'Δz (${u.sym('elevation')})',
    settings == null
        ? t('Basınç (bar)', 'Pressure (bar)')
        : '${t('Basınç', 'Pressure')} ${u.pressureSym}',
    '${t('Yük, p1’e göre', 'Head vs p1')} ($h)',
    '${t('Hız', 'Velocity')} (${u.sym('velocity')})',
  ];
}

/// Saves the line profile as CSV (pressures in the settings' reference, noted in
/// the last line).
Future<void> exportProfileCsv(BuildContext context, Project p, List<Station> st) {
  final t = T.of(context);
  final s = settingsOf(context);
  final rows = <List<Object?>>[
    stationHeader(t, settings: s),
    ...stationRows(t, st, settings: s),
    <Object?>[],
    [pressureRefNote(s, isTr: t.isTr)],
  ];
  return saveText(context, '${safeFileName(p.name)}_${t('hat_profili', 'line_profile')}.csv',
      toCsv(rows, sep: csvSeparator(t)));
}

double _nice(double range, int ticks) {
  if (range <= 0) return 1;
  final raw = range / ticks;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final n = raw / mag;
  return (n < 1.5 ? 1 : n < 3 ? 2 : n < 7 ? 5 : 10) * mag;
}

/// Energy / hydraulic grade line chart with the pipe elevation (A-PRF).
class ProfileChart extends StatelessWidget {
  final List<GradePoint> pts;
  final List<Station> stations;
  final double height;
  const ProfileChart({super.key, required this.pts, this.stations = const [], this.height = 240});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final u = FrictionUnits(settingsOf(context));
    Widget key(Color c, String s, {bool area = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 18,
              height: area ? 10 : 3,
              decoration: BoxDecoration(
                  color: area ? c.withValues(alpha: 0.3) : c,
                  border: area ? Border(top: BorderSide(color: c, width: 2)) : null)),
          const SizedBox(width: 6),
          Text(s, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 14, runSpacing: 4, children: [
        key(cs.primary, t('Enerji çizgisi (EGL)', 'Energy grade line (EGL)')),
        key(cs.secondary, t('Hidrolik eğim (HGL)', 'Hydraulic grade line (HGL)')),
        key(cs.outline, t('Boru kotu', 'Pipe elevation'), area: true),
      ]),
      const SizedBox(height: 8),
      Semantics(
        label: t('Hat profili grafiği', 'Line profile chart'),
        child: SizedBox(
          height: height,
          child: CustomPaint(
            painter: _ProfilePainter(profileInUnits(pts, u), stations, cs,
                Theme.of(context).textTheme.labelSmall ?? const TextStyle(), t, u),
          ),
        ),
      ),
    ]);
  }
}

/// Grade points with x in the length unit and all heights in the head unit (one axis).
List<GradePoint> profileInUnits(List<GradePoint> pts, FrictionUnits u) => [
      for (final p in pts)
        GradePoint(u.v('length', p.x), u.v('head', p.z), u.v('head', p.egl), u.v('head', p.hgl), p.row)
    ];

class _ProfilePainter extends CustomPainter {
  final List<GradePoint> pts;
  final List<Station> st;
  final ColorScheme cs;
  final TextStyle base;
  final T t;
  final FrictionUnits u;
  _ProfilePainter(this.pts, this.st, this.cs, this.base, this.t, this.u);

  @override
  void paint(Canvas canvas, Size size) {
    if (pts.length < 2) return;
    final xMax = math.max(pts.last.x, 1e-6);
    var yMin = double.infinity, yMax = -double.infinity;
    for (final p in pts) {
      yMin = math.min(yMin, math.min(p.z, math.min(p.hgl, p.egl)));
      yMax = math.max(yMax, math.max(p.z, math.max(p.hgl, p.egl)));
    }
    final ys = _nice(math.max(yMax - yMin, 1), 4);
    yMin = (yMin / ys).floor() * ys;
    yMax = (yMax / ys).ceil() * ys;
    if (yMax - yMin < ys) yMax = yMin + ys;
    final xs = _nice(xMax, 5);
    TextPainter tp(String s) => TextPainter(
        text: TextSpan(text: s, style: base.copyWith(fontSize: 10.5, color: cs.onSurfaceVariant, fontFeatures: _tab)),
        textDirection: TextDirection.ltr)
      ..layout();
    final yLabelW = [for (var y = yMin; y <= yMax + 1e-9; y += ys) tp(t.trim(y)).width].fold(0.0, math.max);
    final plot = Rect.fromLTRB(yLabelW + 8, 6, size.width - 6, size.height - 22);
    Offset at(double x, double y) =>
        Offset(plot.left + x / xMax * plot.width, plot.bottom - (y - yMin) / (yMax - yMin) * plot.height);

    final grid = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var y = yMin; y <= yMax + 1e-9; y += ys) {
      final p = at(0, y);
      canvas.drawLine(Offset(plot.left, p.dy), Offset(plot.right, p.dy), grid);
      final l = tp(t.trim(y));
      l.paint(canvas, Offset(plot.left - 6 - l.width, p.dy - l.height / 2));
    }
    for (var x = 0.0; x <= xMax + 1e-9; x += xs) {
      final p = at(x, yMin);
      canvas.drawLine(Offset(p.dx, plot.bottom), Offset(p.dx, plot.bottom + 4), grid);
      final l = tp(t.trim(x));
      l.paint(canvas, Offset((p.dx - l.width / 2).clamp(0, size.width - l.width), plot.bottom + 6));
    }
    final hu = u.sym('head'), lu = u.sym('length');
    final unit = tp(hu);
    unit.paint(canvas, Offset(math.max(0, plot.left - 6 - unit.width), plot.bottom + 6));
    if (lu != hu) {
      final l = tp(lu);
      l.paint(canvas, Offset(plot.right - l.width, plot.bottom - l.height - 2));
    }

    // pipe elevation as a filled band down to the axis
    final zPath = Path()..moveTo(at(0, yMin).dx, at(0, yMin).dy);
    for (final p in pts) {
      final o = at(p.x, p.z);
      zPath.lineTo(o.dx, o.dy);
    }
    zPath
      ..lineTo(at(xMax, yMin).dx, at(xMax, yMin).dy)
      ..close();
    canvas.drawPath(zPath, Paint()..color = cs.outline.withValues(alpha: 0.16));

    // negative gauge pressure: HGL under the pipe
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      if (a.hgl < a.z - 1e-6 || b.hgl < b.z - 1e-6) {
        canvas.drawPath(
            Path()
              ..moveTo(at(a.x, a.z).dx, at(a.x, a.z).dy)
              ..lineTo(at(b.x, b.z).dx, at(b.x, b.z).dy)
              ..lineTo(at(b.x, math.min(b.hgl, b.z)).dx, at(b.x, math.min(b.hgl, b.z)).dy)
              ..lineTo(at(a.x, math.min(a.hgl, a.z)).dx, at(a.x, math.min(a.hgl, a.z)).dy)
              ..close(),
            Paint()..color = cs.error.withValues(alpha: 0.22));
      }
    }

    Path line(double Function(GradePoint) f) {
      final path = Path();
      for (final (i, p) in pts.indexed) {
        final o = at(p.x, f(p));
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      return path;
    }

    Paint stroke(Color c, double w) => Paint()
      ..color = c
      ..strokeWidth = w
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(line((p) => p.z), stroke(cs.outline, 1.6));
    canvas.drawPath(line((p) => p.hgl), stroke(cs.secondary, 2));
    canvas.drawPath(line((p) => p.egl), stroke(cs.primary, 2.4));

    // stations: ticks on the EGL
    for (final s in st) {
      final x = u.v('length', s.x);
      final egl = _eglAt(x);
      final o = at(x, egl);
      canvas.drawCircle(o, s.isEnd ? 3.6 : 2.6, Paint()..color = cs.primary);
      canvas.drawCircle(o, s.isEnd ? 3.6 : 2.6, stroke(cs.surface, 1));
    }
  }

  double _eglAt(double x) {
    // last point at or before x (fitting steps are vertical)
    for (var i = pts.length - 1; i > 0; i--) {
      final a = pts[i - 1], b = pts[i];
      if (x >= a.x - 1e-9 && x <= b.x + 1e-9) {
        if (b.x - a.x < 1e-9) return b.egl;
        return a.egl + (b.egl - a.egl) * ((x - a.x) / (b.x - a.x)).clamp(0.0, 1.0);
      }
    }
    return pts.first.egl;
  }

  @override
  bool shouldRepaint(covariant _ProfilePainter old) => true;
}

/// Station table (first [limit] rows).
class StationTable extends StatelessWidget {
  final List<Station> stations;
  final int limit;
  const StationTable({super.key, required this.stations, this.limit = 200});

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final st = settingsOf(context);
    final rows = stationRows(t, stations.take(limit).toList(), settings: st);
    final num = TextStyle(fontFeatures: _tab, color: cs.onSurface);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 44,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 40,
          columnSpacing: 18,
          columns: [for (final h in stationHeader(t, settings: st)) DataColumn(label: Text(h), numeric: true)],
          rows: [
            for (final (i, r) in rows.indexed)
              DataRow(cells: [
                for (final c in r)
                  DataCell(Text(c,
                      style: stations[i].isEnd ? num.copyWith(fontWeight: FontWeight.w800) : num))
              ])
          ],
        ),
      ),
      if (stations.length > limit)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
              t('İlk $limit istasyon gösteriliyor; tamamı CSV dosyasında.',
                  'Showing the first $limit stations; the CSV has all of them.'),
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ),
    ]);
  }
}

// ------------------------------------------------------------ velocity --

/// Short velocity summary lines (A-VEL). The recommended band comes from
/// [settings] (user's bands, viscous reduction); without it the built-in water
/// defaults apply.
List<String> velocitySummaryLines(T t, Project p, CalcResult r, {AppSettings? settings}) {
  final role = lineRoleOf(p);
  final band = settings == null ? velocityBand(role, p.nu) : projectBand(p, settings);
  final st = velocityStats(r, band);
  final u = FrictionUnits(settings);
  final lines = <String>[
    '${lineRoleLabel(t, role)} · ${t('önerilen', 'recommended')} ${u.n(t, 'velocity', band.min, 1)}–${u.nu(t, 'velocity', band.max, 1)}',
  ];
  if (st == null) return lines;
  String where(int i) => '#${rowNo(t, r, i)} ${r.rows[i].spec.short}';
  lines
    ..add('${t('En düşük', 'Lowest')} ${u.nu(t, 'velocity', st.vMin)} (${where(st.iMin)}) · '
        '${t('en yüksek', 'highest')} ${u.nu(t, 'velocity', st.vMax)} (${where(st.iMax)})')
    ..add(st.allInBand
        ? t('Tüm boru boyu önerilen bantta.', 'All pipe length is within the band.')
        : '${t('Bant dışı boy', 'Length outside the band')}: %${t.n(st.shareOut * 100, 0)} '
            '(${t('altında', 'below')} ${u.nu(t, 'length', st.lenBelow, 1)}, ${t('üstünde', 'above')} ${u.nu(t, 'length', st.lenAbove, 1)})');
  return lines;
}

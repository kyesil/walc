/// Tek boru modülü — sonuç paneli, telefon sonuç çubuğu ve görseller sütunu.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' show quantities;
import '../../data/db/db.dart';
import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'single_core.dart';
import 'single_model.dart';
import 'single_report.dart';
import 'single_widgets.dart';

String _qOf(SingleUnknown m) => switch (m) {
      SingleUnknown.pressureDrop => 'dp',
      SingleUnknown.flow => 'flow',
      SingleUnknown.diameter => 'diameter',
      SingleUnknown.length => 'length',
    };

/// Hız sınırına göre (çap modunda değilse) önerilen katalog ölçüsü.
PipeSize? _sizeForVelocity(SingleState s, SingleResult r, double vMax) {
  if (s.materialId == null || r.velocity <= vMax) return null;
  final dNeed = diameterForVelocity(r.flow, vMax);
  PipeSize? best;
  for (final z in Db.sizes(s.materialId!)) {
    if (z.idMm / 1000 >= dNeed && (best == null || z.idMm < best.idMm)) best = z;
  }
  return best;
}

/// Büyük sonuç bloğu + kırılım + ayrıntılar.
class SingleResults extends StatelessWidget {
  const SingleResults({
    super.key,
    required this.state,
    required this.outcome,
    required this.settings,
    required this.onUnit,
    this.showVisuals = true,
  });
  final SingleState state;
  final SingleOutcome outcome;
  final AppSettings settings;
  final void Function(String key, String unit) onUnit;
  final bool showVisuals;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final s = state, o = outcome, set = settings;
    final r = o.main;
    final accent = modeColor(s.mode, cs);
    final ok = o.ok && r != null;

    final children = <Widget>[
      _Hero(state: s, outcome: o, settings: set, onUnit: onUnit),
    ];

    if (ok) {
      final warn = warningColor(cs);
      final vLevel = r.velocity > set.vMax || (r.velocity < set.vMin && r.velocity > 0)
          ? ResultLevel.warning
          : ResultLevel.good;
      final regColor = switch (r.regime) {
        FlowRegime.transition => warn,
        FlowRegime.laminar => cs.secondary,
        _ => null,
      };
      final rows = breakdownRows(t, r);
      final colors = [accent, cs.secondary, cs.onSurfaceVariant];
      final warnings = allWarnings(t, set, o);
      final alt = o.solution?.alt;
      final sugV = s.mode == SingleUnknown.diameter ? null : _sizeForVelocity(s, r, set.vMax);
      final hammer = r.velocity > 0 ? hammerOf(s, r) : null;

      children.addAll([
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          InfoChip(label: 'Re', value: '${t.n(r.re, 0)} · ${regimeLabel(t, r.regime)}', color: regColor),
          InfoChip(label: 'f', value: r.f.toStringAsFixed(4)),
          InfoChip(label: 'ε/D', value: r.relRoughness.toStringAsExponential(2)),
          InfoChip(label: 'ΣK', value: t.n(r.sumK, 2)),
        ]),

        // ---- uyarılar (sonucun hemen altında; gözden kaçmasın)
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final w in warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: warn.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.warning_amber_rounded, size: 20, color: warn),
                  const SizedBox(width: 10),
                  Expanded(child: Text(w, style: TextStyle(color: cs.onSurface, fontSize: 14))),
                ]),
              ),
            ),
        ],

        // ---- kırılım
        SectionTitle(t('Kayıp kırılımı', 'Loss breakdown')),
        LossBar(friction: r.hFriction, fittings: r.hFittings, elevation: r.dz, colors: colors),
        const SizedBox(height: 8),
        for (var i = 0; i < rows.length; i++)
          _BreakdownLine(
            color: colors[i],
            name: rows[i].$1,
            dp: fmtSi(t, set, 'dp', rows[i].$2),
            head: fmtSi(t, set, 'head', rows[i].$3),
            pct: rows[i].$4,
          ),
        _BreakdownLine(
          color: null,
          name: t('Toplam', 'Total'),
          dp: fmtSi(t, set, 'dp', r.dpTotal),
          head: fmtSi(t, set, 'head', r.hTotal),
          pct: null,
        ),

        // ---- ayrıntılar
        SectionTitle(t('Ayrıntılar', 'Details')),
        _Grid(children: [
          ResultTile(
            label: t('Hız', 'Velocity'),
            quantity: 'velocity',
            si: r.velocity,
            unit: s.units['res.v'],
            onUnitChanged: (u) => onUnit('res.v', u),
            level: vLevel,
            helper: t('Sınırlar ${fmtSi(t, set, 'velocity', set.vMin)} – ${fmtSi(t, set, 'velocity', set.vMax)}',
                'Limits ${fmtSi(t, set, 'velocity', set.vMin)} – ${fmtSi(t, set, 'velocity', set.vMax)}'),
          ),
          ResultTile(
            label: t('Sürtünme eğimi', 'Friction gradient'),
            quantity: 'slope',
            si: r.gradient / 100,
            unit: s.units['res.grad'] ?? 'pct',
            onUnitChanged: (u) => onUnit('res.grad', u),
            helper: t('% = m kayıp / 100 m boru', '% = m loss per 100 m pipe'),
          ),
          if (r.outletPressure != null)
            ResultTile(
              label: t('Çıkış basıncı (${pressureRefWord(set, isTr: true)})',
                  'Outlet pressure (${pressureRefWord(set, isTr: false)})'),
              quantity: 'pressure',
              // çekirdek mutlak Pa taşır; gösterge/mutlak çevrimini ResultTile yapar
              si: r.outletPressure!,
              pressureRef: true,
              unit: s.units['res.p2'],
              onUnitChanged: (u) => onUnit('res.p2', u),
              level: r.outletPressure! < 0 ? ResultLevel.error : ResultLevel.normal,
            ),
          if (s.mode != SingleUnknown.flow)
            ResultTile(
              label: t('Kütlesel debi', 'Mass flow'),
              quantity: 'massflow',
              si: r.massFlow,
              unit: s.units['res.m'],
              onUnitChanged: (u) => onUnit('res.m', u),
            )
          else
            ResultTile(
              label: t('Ortalama hız × alan', 'Velocity × area'),
              quantity: 'massflow',
              si: r.massFlow,
              unit: s.units['res.m'],
              onUnitChanged: (u) => onUnit('res.m', u),
              helper: t('Kütlesel debi', 'Mass flow'),
            ),
          if (s.mode != SingleUnknown.pressureDrop)
            ResultTile(
              label: t('Toplam basınç farkı', 'Total pressure difference'),
              quantity: 'dp',
              si: r.dpTotal,
              unit: s.units['res.dpt'],
              onUnitChanged: (u) => onUnit('res.dpt', u),
            )
          else
            ResultTile(
              label: t('Toplam yük', 'Total head'),
              quantity: 'head',
              si: r.hTotal,
              unit: s.units['res.h'],
              onUnitChanged: (u) => onUnit('res.h', u),
            ),
          ResultTile(
            label: t('Bağlantıların eşdeğer uzunluğu', 'Equivalent length of fittings'),
            quantity: 'length',
            si: r.equivalentLength,
            unit: s.units['res.le'],
            onUnitChanged: (u) => onUnit('res.le', u),
          ),
          ResultTile(
            label: t('Borudaki akışkan hacmi', 'Fluid volume in pipe'),
            quantity: 'volume',
            si: r.volume,
            unit: s.units['res.vol'],
            onUnitChanged: (u) => onUnit('res.vol', u),
          ),
          ResultTile(
            label: t('Borudaki akışkan kütlesi', 'Fluid mass in pipe'),
            quantity: 'mass',
            si: r.fluidMass,
            unit: s.units['res.mass'],
            onUnitChanged: (u) => onUnit('res.mass', u),
          ),
        ]),

        // ---- yöntem karşılaştırması
        if (alt != null && alt.ok) ...[
          SectionTitle(t('Yöntem karşılaştırması', 'Method comparison')),
          _KeyValue(rows: [
            (methodName(t, r.method), solvedText(t, set, r)),
            (methodName(t, alt.method), solvedText(t, set, alt)),
            (t('Fark', 'Difference'), '%${t.n(o.solution!.altDiffPercent ?? 0, 1)}'),
          ]),
          if (alt.method == FrictionMethod.hazenWilliams)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                t('Hazen-Williams karşılaştırması C = ${t.n(s.hwC, 0)} ile; yalnız su için anlamlıdır.',
                    'Hazen-Williams comparison uses C = ${t.n(s.hwC, 0)}; meaningful for water only.'),
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
            ),
        ],

        // ---- katalog ölçüsü
        if (o.suggested != null || sugV != null) ...[
          SectionTitle(t('Önerilen katalog ölçüsü', 'Suggested catalogue size')),
          if (o.suggested != null)
            _KeyValue(rows: [
              (t('Hesaplanan asgari iç çap', 'Calculated minimum bore'), fmtSi(t, set, 'diameter', r.diameter)),
              (t('Bir üst ölçü', 'Next size up'),
                  '${o.suggested!.label} · ${fmtSi(t, set, 'diameter', o.suggested!.idMm / 1000)}'),
              if (o.suggestedResult?.ok ?? false) ...[
                (t('Bu ölçüde basınç farkı', 'Pressure difference at this size'),
                    fmtSi(t, set, 'dp', o.suggestedResult!.dpTotal)),
                (t('Bu ölçüde hız', 'Velocity at this size'),
                    fmtSi(t, set, 'velocity', o.suggestedResult!.velocity)),
              ],
            ])
          else
            _KeyValue(rows: [
              (t('Hız sınırını sağlayan en küçük ölçü', 'Smallest size within the velocity limit'),
                  '${sugV!.label} · ${fmtSi(t, set, 'diameter', sugV.idMm / 1000)}'),
            ]),
          if (s.materialId != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(s.materialName(t.isTr), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
            ),
        ],

        // ---- su darbesi
        if (hammer != null) ...[
          SectionTitle(t('Su darbesi tahmini', 'Water-hammer estimate')),
          _KeyValue(rows: [
            (t('Dalga hızı a', 'Wave speed a'), fmtSi(t, set, 'velocity', hammer.waveSpeed)),
            (t('Ani kapanmada basınç artışı', 'Pressure rise on sudden closure'), fmtSi(t, set, 'dp', hammer.dp)),
            (t('Kritik kapanma süresi 2L/a', 'Critical closure time 2L/a'), fmtSi(t, set, 'time', hammer.tCritical)),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              t('Tam ve ani kapanma (Δv = v), Joukowsky. 2L/a\'dan uzun sürede kapanan vana bu artışı azaltır.',
                  'Full, sudden closure (Δv = v), Joukowsky. Closing slower than 2L/a reduces this rise.'),
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ]);
    }

    if (showVisuals) {
      children.addAll([
        const SizedBox(height: 8),
        SingleVisuals(state: s, outcome: o, settings: set),
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

/// Ana sonuç: büyük değer (aranan büyüklük) ya da neden hesaplanamadığı.
class _Hero extends StatelessWidget {
  const _Hero({required this.state, required this.outcome, required this.settings, required this.onUnit});
  final SingleState state;
  final SingleOutcome outcome;
  final AppSettings settings;
  final void Function(String key, String unit) onUnit;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final s = state, o = outcome;
    final r = o.main;
    final c = modeColor(s.mode, cs);
    final ok = o.ok && r != null;
    final q = quantities[_qOf(s.mode)]!;
    final key = 'res.${modeIds[s.mode]}';
    final unitId = q.find(s.units[key] ?? '')?.id ?? settings.unitFor(q.id);
    final u = q.unit(unitId);
    final value = ok ? fmtNum(t, u.fromSi(solvedValue(r)), settings.digitsFor(q.id)) : '–';
    final scale = settings.resultScale;

    String? sub;
    if (ok) {
      sub = switch (s.mode) {
        SingleUnknown.pressureDrop =>
          t('= ${fmtSi(t, settings, 'head', r.hTotal)} akışkan sütunu', '= ${fmtSi(t, settings, 'head', r.hTotal)} of fluid'),
        SingleUnknown.flow => '${fmtSi(t, settings, 'velocity', r.velocity)} · ${fmtSi(t, settings, 'massflow', r.massFlow)}',
        SingleUnknown.diameter => o.suggested == null
            ? t('Bu malzemede yeterli katalog ölçüsü yok', 'No catalogue size of this material is large enough')
            : t('Bir üst ölçü: ${o.suggested!.label} (${fmtSi(t, settings, 'diameter', o.suggested!.idMm / 1000)})',
                'Next size up: ${o.suggested!.label} (${fmtSi(t, settings, 'diameter', o.suggested!.idMm / 1000)})'),
        SingleUnknown.length => t('Bu boyda kayıp, izin verilen farkı tam tüketir',
            'At this length the losses use up the whole allowed difference'),
      };
      if (s.mode == SingleUnknown.diameter && s.materialId == null) sub = null;
    }
    final msg = ok
        ? null
        : (o.missing.isNotEmpty
            ? missingText(t, o.missing)
            : failureText(t, r?.failure ?? SingleFailure.noSolution, s.mode));
    final err = !ok && o.missing.isEmpty;

    return Semantics(
      liveRegion: true,
      container: true,
      label: ok ? '${modeLabel(t, s.mode)}: $value ${u.symbol}' : '${modeLabel(t, s.mode)}: $msg',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 10, 16),
        decoration: BoxDecoration(
          color: c.withValues(alpha: cs.brightness == Brightness.dark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(modeIcon(s.mode), size: 18, color: c),
            const SizedBox(width: 6),
            Expanded(
              child: Text(modeLabel(t, s.mode),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c)),
            ),
            Text(methodName(t, s.method), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
            const SizedBox(width: 8),
          ]),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    key: const ValueKey('single.result'),
                    style: TextStyle(
                      fontSize: 44 * scale,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      color: ok ? cs.onSurface : cs.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    )),
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              key: const ValueKey('single.resultUnit'),
              onPressed: () async {
                final id = await showUnitPicker(context, q.id, unitId);
                if (id != null) onUnit(key, id);
              },
              style: TextButton.styleFrom(
                minimumSize: const Size(56, 48),
                foregroundColor: cs.onSurfaceVariant,
                textStyle: TextStyle(fontSize: 18 * scale.clamp(0.8, 1.3), fontWeight: FontWeight.w700),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(u.symbol),
                const Icon(Icons.arrow_drop_down, size: 20),
              ]),
            ),
          ]),
          if (sub != null)
            Text(sub, style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
          if (msg != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(err ? Icons.error_outline : Icons.edit_note, size: 20, color: err ? cs.error : cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(msg,
                      key: const ValueKey('single.message'),
                      style: TextStyle(fontSize: 14, color: err ? cs.error : cs.onSurfaceVariant)),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _BreakdownLine extends StatelessWidget {
  const _BreakdownLine({required this.color, required this.name, required this.dp, required this.head, required this.pct});
  final Color? color;
  final String name, dp, head;
  final double? pct;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final total = color == null;
    final st = TextStyle(
      fontSize: 14,
      fontWeight: total ? FontWeight.w800 : FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(
          width: 18,
          child: color == null
              ? null
              : Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        ),
        Expanded(flex: 5, child: Text(name, style: st)),
        Expanded(flex: 4, child: Text(dp, textAlign: TextAlign.right, style: st)),
        Expanded(flex: 4, child: Text(head, textAlign: TextAlign.right, style: st.copyWith(color: cs.onSurfaceVariant))),
        SizedBox(
          width: 52,
          child: Text(pct == null ? '' : '%${t.n(pct!, 0)}',
              textAlign: TextAlign.right, style: st.copyWith(color: cs.onSurfaceVariant)),
        ),
      ]),
    );
  }
}

class _KeyValue extends StatelessWidget {
  const _KeyValue({required this.rows});
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      for (final (k, v) in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 5, child: Text(k, style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant))),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: Text(v,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
            ),
          ]),
        ),
    ]);
  }
}

/// İki sütunlu kutucuk ızgarası (dar ekranda tek sütun).
class _Grid extends StatelessWidget {
  const _Grid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 420 ? 2 : 1;
        final w = (c.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final ch in children) SizedBox(width: w, child: ch),
        ]);
      });
}

/// Şema + enerji/hidrolik eğim çizgisi.
class SingleVisuals extends StatelessWidget {
  const SingleVisuals({super.key, required this.state, required this.outcome, required this.settings});
  final SingleState state;
  final SingleOutcome outcome;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final s = state, o = outcome;
    final r = o.main;
    final ok = o.ok && r != null;
    final accent = modeColor(s.mode, cs);
    final inN = s.fittings.where((f) => !f.outlet).fold<int>(0, (a, f) => a + f.qty) + (s.entrance == 'none' ? 0 : 1);
    final outN = s.fittings.where((f) => f.outlet).fold<int>(0, (a, f) => a + f.qty) + (s.exitLoss ? 1 : 0);
    final dz = s.dz ?? 0;
    final len = ok ? r.length : s.length;
    String inletLbl() {
      final p1 = ok ? r.inletPressure : null;
      return p1 == null ? t('Giriş', 'Inlet') : '${t('Giriş', 'Inlet')}\n${fmtPressure(t, settings, p1)}';
    }

    String outletLbl() {
      final p2 = ok ? r.outletPressure : null;
      return p2 == null ? t('Çıkış', 'Outlet') : '${t('Çıkış', 'Outlet')}\n${fmtPressure(t, settings, p2)}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(t('Şema', 'Schematic')),
      PipeSchematic(
        dz: dz,
        inletCount: inN,
        outletCount: outN,
        accent: accent,
        labels: [
          inletLbl(),
          outletLbl(),
          'Δz ${dz >= 0 ? '+' : ''}${fmtSi(t, settings, 'elevation', dz)}',
          len == null ? 'L –' : 'L ${fmtSi(t, settings, 'length', len)}',
        ],
      ),
      if (ok && r.velocity > 0) ...[
        SectionTitle(t('Enerji ve hidrolik eğim çizgisi', 'Energy and hydraulic grade line')),
        GradeLineChart(
          points: gradeLine(r),
          accent: accent,
          labels: [
            t('Enerji çizgisi', 'Energy line'),
            t('Hidrolik eğim çizgisi', 'Hydraulic grade line'),
            t('Boru ekseni', 'Pipe axis'),
            fmtSi(t, settings, 'head', gradeLine(r).first.egl),
            fmtSi(t, settings, 'head', gradeLine(r).last.egl),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            r.inletPressure == null
                ? t('Yükler çıkış basıncı sıfır kabul edilerek, giriş kotuna göre çizildi.',
                    'Heads are drawn relative to the inlet level, taking the outlet pressure as zero.')
                : t('Yükler giriş kotuna göre, verilen giriş basıncıyla çizildi.',
                    'Heads are drawn relative to the inlet level, from the given inlet pressure.'),
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    ]);
  }
}

/// Telefonda alt sabit sonuç çubuğu; dokununca genişler.
class ResultBar extends StatelessWidget {
  const ResultBar({
    super.key,
    required this.state,
    required this.outcome,
    required this.settings,
    required this.open,
    required this.onToggle,
    required this.onShowAll,
  });
  final SingleState state;
  final SingleOutcome outcome;
  final AppSettings settings;
  final bool open;
  final VoidCallback onToggle, onShowAll;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final s = state, o = outcome;
    final r = o.main;
    final ok = o.ok && r != null;
    final c = modeColor(s.mode, cs);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final value = ok ? solvedText(t, settings, r, unit: s.units['res.${modeIds[s.mode]}']) : '–';
    final warnN = ok ? allWarnings(t, settings, o).length : 0;

    return Material(
      color: cs.surfaceContainerHigh,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: AnimatedSize(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(
              button: true,
              expanded: open,
              label: '${modeLabel(t, s.mode)}: $value',
              excludeSemantics: true,
              child: InkWell(
                key: const ValueKey('single.bar'),
                onTap: onToggle,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(modeLabel(t, s.mode), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                          Text(
                            ok
                                ? value
                                : (o.missing.isNotEmpty
                                    ? t('Girdiler eksik', 'Inputs incomplete')
                                    : t('Çözüm yok', 'No solution')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w800, color: ok ? cs.onSurface : cs.onSurfaceVariant),
                          ),
                        ]),
                      ),
                      if (warnN > 0) ...[
                        Icon(Icons.warning_amber_rounded, color: warningColor(cs), size: 20),
                        Text(' $warnN', style: TextStyle(color: warningColor(cs), fontWeight: FontWeight.w700)),
                        const SizedBox(width: 4),
                      ],
                      Icon(open ? Icons.expand_more : Icons.expand_less, color: cs.onSurfaceVariant),
                      const SizedBox(width: 8),
                    ]),
                  ),
                ),
              ),
            ),
            if (open && ok)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    InfoChip(label: 'v', value: fmtSi(t, settings, 'velocity', r.velocity)),
                    InfoChip(label: 'Re', value: t.n(r.re, 0)),
                    InfoChip(label: 'Δp', value: fmtSi(t, settings, 'dp', r.dpTotal)),
                    InfoChip(label: t('eğim', 'gradient'), value: '${fmtNum(t, r.gradient, 2)} m/100 m'),
                  ]),
                  const SizedBox(height: 8),
                  LossBar(
                    friction: r.hFriction,
                    fittings: r.hFittings,
                    elevation: r.dz,
                    colors: [c, cs.secondary, cs.onSurfaceVariant],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: onShowAll,
                      child: Text(t('Tüm sonuçlar', 'All results')),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Viskozite girişinin altındaki not: canlı kinematik viskozite ν = μ/ρ ve "cSt = cP ÷ ρ" açıklaması.
class ViscosityNote extends StatelessWidget {
  const ViscosityNote({super.key, required this.state, required this.settings});
  final SingleState state;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final nu = kinematicViscosity(state);
    final live = nu == null
        ? null
        : '${t('Kinematik viskozite', 'Kinematic viscosity')} ν = μ/ρ = ${fmtSi(t, settings, 'kinvisc', nu, unit: 'cSt')}';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline, size: 16, color: cs.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (live != null)
              Text(live,
                  key: const ValueKey('single.nu'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cs.onSurface)),
            Text(cStNote(t),
                key: const ValueKey('single.cstNote'),
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}

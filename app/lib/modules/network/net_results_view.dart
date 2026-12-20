/// Sonuç görünümleri: lejant, zaman çubuğu, iletiler, sıralanabilir tablolar, grafikler
/// (HGL profili, pompa çalışma noktası, zaman serisi) ve senaryo karşılaştırması.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' as units;
import '../../ui/common.dart';
import '../../ui/unit_field.dart';
import 'net_canvas.dart';
import 'net_curves.dart';
import 'net_editor.dart';
import 'net_profile.dart';
import 'net_flip.dart';
import 'net_issue.dart';
import 'net_model.dart';
import 'net_report.dart';
import 'net_results.dart';

/// Ekranda bir öğeyi bulup ortalamak için geri çağrı.
typedef LocateFn = void Function(String kind, String id);

// ---------------------------------------------------------------- lejant

String colorByName(T t, String q) => switch (q) {
      ColorBy.pressure => t('Basınç', 'Pressure'),
      ColorBy.head => t('Hidrolik yük', 'Hydraulic head'),
      ColorBy.flow => t('Debi', 'Flow'),
      ColorBy.velocity => t('Hız', 'Velocity'),
      ColorBy.unitHeadloss => t('Birim kayıp', 'Unit head loss'),
      _ => t('Yok', 'None'),
    };

String _colorQty(String q) => switch (q) {
      ColorBy.pressure => 'pressure',
      ColorBy.head => 'head',
      ColorBy.flow => 'flow',
      ColorBy.velocity => 'velocity',
      _ => '',
    };

String fmtColorValue(BuildContext context, String q, double v) {
  final qty = _colorQty(q);
  if (qty.isEmpty) return '${T.of(context).n(v, 2)} m/km';
  if (qty == 'pressure') return fmtNetP(T.of(context), settingsOf(context), v);
  return fmtQ(context, qty, v);
}

/// Renk ölçeği lejantı ve renklendirme seçimi (tuval üstünde küçük kart).
class NetLegend extends StatefulWidget {
  const NetLegend({super.key, required this.ed, this.startOpen = true});
  final NetEditor ed;

  /// Telefonda kapalı başlar (çizimi örtmesin).
  final bool startOpen;

  @override
  State<NetLegend> createState() => _NetLegendState();
}

class _NetLegendState extends State<NetLegend> {
  late bool _open = widget.startOpen;

  NetEditor get ed => widget.ed;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        if (!ed.hasResults) return const SizedBox.shrink();
        Widget row(bool nodes) {
          final q = nodes ? ed.nodeColor : ed.linkColor;
          final rg = ed.range(nodes);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            PopupMenuButton<String>(
              tooltip: nodes ? t('Düğüm renklendirme', 'Node colouring') : t('Boru renklendirme', 'Pipe colouring'),
              initialValue: q,
              onSelected: (v) {
                if (nodes) {
                  ed.nodeColor = v;
                } else {
                  ed.linkColor = v;
                }
                ed.touch();
              },
              itemBuilder: (_) => [
                for (final v in nodes ? ColorBy.nodeQs : ColorBy.linkQs)
                  PopupMenuItem(value: v, child: Text(colorByName(t, v))),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(nodes ? Icons.circle : Icons.horizontal_rule, size: 14, color: cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(colorByName(t, q), style: Theme.of(context).textTheme.labelMedium),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ]),
              ),
            ),
            if (rg != null)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text(fmtColorValue(context, q, rg.$1), style: Theme.of(context).textTheme.labelSmall),
                const SizedBox(width: 6),
                Container(
                  width: 72,
                  height: 8,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: const LinearGradient(colors: scaleColors),
                  ),
                ),
                const SizedBox(width: 6),
                Text(fmtColorValue(context, q, rg.$2), style: Theme.of(context).textTheme.labelSmall),
              ]),
          ]);
        }

        if (!_open) {
          return Card(
            margin: EdgeInsets.zero,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _open = true),
              child: Tooltip(
                message: t('Renk ölçeğini göster', 'Show colour scale'),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 40,
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        gradient: const LinearGradient(colors: scaleColors),
                      ),
                    ),
                    if (ed.stale) ...[const SizedBox(width: 8), Icon(Icons.update, size: 18, color: cs.error)],
                    const Icon(Icons.expand_more, size: 20),
                  ]),
                ),
              ),
            ),
          );
        }
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 2, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                row(true),
                IconButton(
                  tooltip: t('Renk ölçeğini gizle', 'Hide colour scale'),
                  icon: const Icon(Icons.expand_less, size: 20),
                  onPressed: () => setState(() => _open = false),
                ),
              ]),
              row(false),
              if (ed.stale)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(t('Model değişti, yeniden hesaplayın', 'Model changed, run again'),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.error)),
                ),
            ]),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- zaman çubuğu

class NetTimeBar extends StatelessWidget {
  const NetTimeBar({super.key, required this.ed});
  final NetEditor ed;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        final r = ed.run?.results;
        if (r == null || !r.ok || !r.isEps) return const SizedBox.shrink();
        return Row(children: [
          IconButton(
            tooltip: t('Önceki adım', 'Previous step'),
            icon: const Icon(Icons.chevron_left),
            onPressed: ed.t > 0 ? () => ed.setTime(ed.t - 1) : null,
          ),
          Expanded(
            child: Slider(
              value: ed.t.toDouble(),
              min: 0,
              max: (r.periods - 1).toDouble(),
              divisions: math.max(r.periods - 1, 1),
              label: r.timeLabel(ed.t),
              semanticFormatterCallback: (_) => r.timeLabel(ed.t),
              onChanged: (v) => ed.setTime(v.round()),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(r.timeLabel(ed.t),
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()], fontWeight: FontWeight.w600)),
          ),
          IconButton(
            tooltip: t('Sonraki adım', 'Next step'),
            icon: const Icon(Icons.chevron_right),
            onPressed: ed.t < r.periods - 1 ? () => ed.setTime(ed.t + 1) : null,
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- iletiler

IconData severityIcon(Severity s) => switch (s) {
      Severity.error => Icons.error_outline,
      Severity.warning => Icons.warning_amber,
      Severity.info => Icons.info_outline,
    };

Color severityColor(ColorScheme cs, Severity s) => switch (s) {
      Severity.error => cs.error,
      Severity.warning => const Color(0xFFB45309),
      Severity.info => cs.primary,
    };

class NetIssuesList extends StatelessWidget {
  const NetIssuesList({super.key, required this.issues, required this.onLocate, this.net});
  final List<NetIssue> issues;
  final LocateFn onLocate;
  final Network? net;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final sorted = [...issues]..sort((a, b) => a.severity.index.compareTo(b.severity.index));
    if (sorted.isEmpty) {
      return ListTile(
        leading: Icon(Icons.check_circle_outline, color: cs.primary),
        title: Text(t('Uyarı yok.', 'No warnings.')),
      );
    }
    return Column(children: [
      for (final i in sorted.take(200))
        ListTile(
          dense: true,
          minTileHeight: 48,
          leading: Icon(severityIcon(i.severity), color: severityColor(cs, i.severity)),
          title: Text(i.text(t.isTr)),
          subtitle: i.ref.isEmpty ? null : Text(i.ref),
          onTap: i.ref.isEmpty || (i.kind != 'node' && i.kind != 'link')
              ? null
              : () => onLocate(i.kind, i.ref),
        ),
      if (sorted.length > 200)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(t('… ve ${sorted.length - 200} ileti daha', '… and ${sorted.length - 200} more')),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- sonuç paneli

/// Sekmeli sonuç paneli. Telefonda alt sayfada, genişte yan panelde.
class NetResultsPanel extends StatefulWidget {
  const NetResultsPanel({super.key, required this.ed, required this.onLocate, this.scroll, this.canEdit = true});
  final NetEditor ed;

  /// false: model salt okunur (yön çevirme gibi düzenleme eylemleri gizlenir).
  final bool canEdit;
  final LocateFn onLocate;
  final ScrollController? scroll;

  @override
  State<NetResultsPanel> createState() => _NetResultsPanelState();
}

class _NetResultsPanelState extends State<NetResultsPanel> {
  int _tab = 0;

  NetEditor get ed => widget.ed;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return ListenableBuilder(
      listenable: ed,
      builder: (context, _) {
        final run = ed.run;
        final r = run?.results;
        final tabs = <(String, Widget Function())>[
          (t('Özet', 'Summary'), () => _summary(context, t)),
          if (r != null && r.ok) ...[
            for (final k in NetTableKind.values)
              if (rowsOf(r, k, ed.t).isNotEmpty)
                (
                  tableTitle(t, k),
                  () => NetTable(key: ValueKey('tbl.${k.name}'), ed: ed, kind: k, onLocate: widget.onLocate),
                ),
            (t('Grafikler', 'Charts'), () => NetCharts(ed: ed)),
            (t('Karşılaştır', 'Compare'), () => _compare(context, t)),
          ],
        ];
        if (_tab >= tabs.length) _tab = 0;
        return Column(children: [
          SizedBox(
            height: 52,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(children: [
                for (var i = 0; i < tabs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(tabs[i].$1),
                      selected: i == _tab,
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                  ),
              ]),
            ),
          ),
          NetTimeBar(ed: ed),
          const Divider(height: 1),
          Expanded(child: tabs[_tab].$2()),
        ]);
      },
    );
  }

  Widget _summary(BuildContext context, T t) {
    final run = ed.run;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final children = <Widget>[];
    if (ed.running) {
      children.add(const LinearProgressIndicator());
      children.add(Padding(
        padding: const EdgeInsets.all(16),
        child: Text(t('EPANET 2.3 ile çözülüyor…', 'Solving with EPANET 2.3…')),
      ));
    } else if (run == null) {
      children.add(Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Icon(Icons.play_circle_outline, size: 40, color: cs.outline),
          const SizedBox(height: 8),
          Text(t('Henüz hesap yapılmadı.', 'Not solved yet.'), style: tt.titleMedium),
          const SizedBox(height: 4),
          Text(
            t('Çizimi tamamlayıp "Hesapla" düğmesine basın. Ağ, EPANET 2.3 ile çözülür.',
                'Finish the drawing and press "Run". The network is solved with EPANET 2.3.'),
            textAlign: TextAlign.center,
          ),
        ]),
      ));
    } else {
      final r = run.results;
      if (run.unavailable != null) {
        children.add(_banner(context, Severity.error,
            t('Hesap motoru yüklenemedi: ${run.unavailable}', 'The solver could not be loaded: ${run.unavailable}')));
      } else if (run.blocked) {
        children.add(_banner(context, Severity.error,
            t('Hesap yapılmadı: aşağıdaki hataları düzeltin.', 'Not solved: fix the errors below.')));
      } else if (r != null && !r.ok) {
        children.add(_banner(context, Severity.error,
            t('EPANET çözümü başarısız (kod ${r.errorCode}).', 'EPANET run failed (code ${r.errorCode}).')));
      } else if (r != null) {
        if (ed.stale) {
          children.add(_banner(context, Severity.warning,
              t('Sonuçlar eski: model hesaptan sonra değişti.', 'Results are out of date: the model changed after the run.')));
        }
        final s = r.summary(ed.t);
        final st = settingsOf(context);
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(spacing: 12, runSpacing: 12, children: [
            _stat(context, t('Toplam talep', 'Total demand'), fmtQ(context, 'flow', s.totalDemand)),
            _stat(context, t('Kaynaklardan giriş', 'Supply'), fmtQ(context, 'flow', s.totalSupply)),
            _stat(context, t('En düşük basınç', 'Min pressure'), fmtNetP(t, st, s.minP), sub: s.minPAt,
                onTap: s.minPAt.isEmpty ? null : () => widget.onLocate('node', s.minPAt)),
            _stat(context, t('En yüksek basınç', 'Max pressure'), fmtNetP(t, st, s.maxP), sub: s.maxPAt,
                onTap: s.maxPAt.isEmpty ? null : () => widget.onLocate('node', s.maxPAt)),
            _stat(context, t('En yüksek hız', 'Max velocity'), fmtQ(context, 'velocity', s.maxV), sub: s.maxVAt,
                onTap: s.maxVAt.isEmpty ? null : () => widget.onLocate('link', s.maxVAt)),
            if (s.pumpPower > 0) _stat(context, t('Pompa gücü', 'Pump power'), fmtQ(context, 'power', s.pumpPower)),
          ]),
        ));
        final rev = ed.reversedPipes;
        if (rev.isNotEmpty && widget.canEdit) {
          children.add(Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text(t('${rev.length} boruda akış çizim yönünün tersine',
                    '${rev.length} pipe(s) flow against the drawing direction')),
                subtitle: Text(rev.length <= 6 ? rev.join(', ') : '${rev.take(6).join(', ')} …'),
                trailing: TextButton(
                  onPressed: () => confirmFlip(context, ed, rev),
                  child: Text(t('Tümünü çevir', 'Flip all')),
                ),
              ),
            ),
          ));
        }
        final it = (r.balance['iterations'] as num?)?.toInt();
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            'EPANET ${r.version ~/ 10000}.${(r.version ~/ 100) % 100}.${r.version % 100}'
            '${it == null ? '' : t(' · $it iterasyon', ' · $it iterations')}'
            '${r.isEps ? t(' · ${r.periods} zaman adımı', ' · ${r.periods} time steps') : ''}',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ));
      }
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: SectionTitle(t('Uyarılar ve kontroller (${run.issues.length})', 'Warnings and checks (${run.issues.length})')),
      ));
      children.add(NetIssuesList(issues: run.issues, onLocate: widget.onLocate));
    }
    return ListView(controller: widget.scroll, padding: const EdgeInsets.only(bottom: 24), children: children);
  }

  Widget _banner(BuildContext context, Severity s, String text) {
    final cs = Theme.of(context).colorScheme;
    final c = severityColor(cs, s);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        border: Border.all(color: c.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(children: [
        Icon(severityIcon(s), color: c),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ]),
    );
  }

  Widget _stat(BuildContext context, String k, String v, {String? sub, VoidCallback? onTap}) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: onTap != null,
      label: '$k $v ${sub ?? ''}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 140, minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            border: Border.all(color: cs.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(k, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
            Text(v,
                style: tt.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
            if (sub != null && sub.isNotEmpty) Text(sub, style: tt.labelSmall),
          ]),
        ),
      ),
    );
  }

  Widget _compare(BuildContext context, T t) {
    final base = ed.baseline?.results;
    final cur = ed.run?.results;
    final tt = Theme.of(context).textTheme;
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          t('Bir çözümü taban olarak sabitleyin, modeli değiştirip yeniden hesaplayın; farklar burada listelenir.',
              'Pin a solution as the baseline, change the model and run again; the differences are listed here.'),
          style: tt.bodySmall,
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.push_pin_outlined),
            label: Text(t('Bu çözümü taban yap', 'Pin this solution')),
            onPressed: ed.hasResults ? () => ed.pinBaseline(TimeOfDay.now().format(context)) : null,
          ),
          if (base != null)
            TextButton(onPressed: ed.clearBaseline, child: Text(t('Tabanı kaldır', 'Clear baseline'))),
        ]),
      ),
    ];
    if (base != null && cur != null && cur.ok) {
      final ti = math.min(ed.t, math.max(base.periods - 1, 0));
      final nd = <(String, double, double)>[];
      for (final n in cur.net.nodes.where((n) => n.isJunction)) {
        final a = base.nodeValue(n.id, 'pressure', ti), b = cur.nodeValue(n.id, 'pressure', ed.t);
        if (a.isNaN || b.isNaN) continue;
        nd.add((n.id, a, b));
      }
      nd.sort((x, y) => (y.$3 - y.$2).abs().compareTo((x.$3 - x.$2).abs()));
      final ld = <(String, double, double)>[];
      for (final l in cur.net.links) {
        final a = base.linkValue(l.id, 'flow', ti), b = cur.linkValue(l.id, 'flow', ed.t);
        if (a.isNaN || b.isNaN) continue;
        ld.add((l.id, a, b));
      }
      ld.sort((x, y) => (y.$3 - y.$2).abs().compareTo((x.$3 - x.$2).abs()));
      Widget table(String title, String q, List<(String, double, double)> rows, String kind) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: SectionTitle(title)),
              for (final (id, a, b) in rows.take(40))
                ListTile(
                  dense: true,
                  minTileHeight: 44,
                  title: Text(id),
                  subtitle: Text(q == 'pressure'
                      ? '${fmtNetP(t, settingsOf(context), a)} → ${fmtNetP(t, settingsOf(context), b)}'
                      : '${fmtQ(context, q, a)} → ${fmtQ(context, q, b)}'),
                  trailing: Text(
                    '${b - a >= 0 ? '+' : ''}${fmtQ(context, q, b - a)}',
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()], fontWeight: FontWeight.w600),
                  ),
                  onTap: () => widget.onLocate(kind, id),
                ),
            ],
          );
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Text(t('Taban: ${ed.baselineName}', 'Baseline: ${ed.baselineName}'), style: tt.labelLarge),
      ));
      children.add(table(t('Basınç farkı', 'Pressure change'), 'pressure', nd, 'node'));
      children.add(table(t('Debi farkı', 'Flow change'), 'flow', ld, 'link'));
    }
    return ListView(controller: widget.scroll, padding: const EdgeInsets.only(bottom: 24), children: children);
  }
}

// ---------------------------------------------------------------- tablo

/// Sıralanabilir, süzülebilir sonuç tablosu; satıra dokununca öğe çizimde seçilir.
class NetTable extends StatefulWidget {
  const NetTable({super.key, required this.ed, required this.kind, required this.onLocate});
  final NetEditor ed;
  final NetTableKind kind;
  final LocateFn onLocate;

  @override
  State<NetTable> createState() => _NetTableState();
}

class _NetTableState extends State<NetTable> {
  String _sort = 'id';
  bool _asc = true;
  String _filter = '';
  final _h = ScrollController();

  @override
  void dispose() {
    _h.dispose();
    super.dispose();
  }

  double _w(NetColumn c) => switch (c.key) {
        'id' || 'from' || 'to' => 84,
        'name' || 'note' => 120,
        'regime' || 'state' || 'status' || 'kind' || 'model' => 104,
        _ => 96,
      };

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final s = settingsOf(context);
    final cs = Theme.of(context).colorScheme;
    final ed = widget.ed;
    final r = ed.run!.results!;
    final cols = columnsOf(widget.kind);
    var rows = rowsOf(r, widget.kind, ed.t);
    if (_filter.isNotEmpty) {
      final f = _filter.toLowerCase();
      rows = rows
          .where((d) => '${d['id']} ${d['name'] ?? ''} ${d['from'] ?? ''} ${d['to'] ?? ''}'.toLowerCase().contains(f))
          .toList();
    }
    rows.sort((a, b) {
      final x = a[_sort], y = b[_sort];
      final kx = sortKey(x), ky = sortKey(y);
      final c = (kx != null && ky != null) ? kx.compareTo(ky) : naturalCompare('${x ?? ''}', '${y ?? ''}');
      return _asc ? c : -c;
    });
    final isNode = widget.kind == NetTableKind.nodes || widget.kind == NetTableKind.tanks;
    final sel = isNode ? ed.selNodes : ed.selLinks;
    final width = cols.fold<double>(0, (a, c) => a + _w(c)) + 16;
    final head = Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);
    final cell = Theme.of(context).textTheme.bodySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: TextField(
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.filter_list),
            hintText: t('Kimlik veya ada göre süz', 'Filter by ID or name'),
            border: const OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => _filter = v.trim()),
        ),
      ),
      Expanded(
        child: Scrollbar(
          controller: _h,
          child: SingleChildScrollView(
            controller: _h,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: Column(children: [
                Container(
                  color: cs.surfaceContainerHighest,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(children: [
                    for (final c in cols)
                      InkWell(
                        onTap: () => setState(() {
                          if (_sort == c.key) {
                            _asc = !_asc;
                          } else {
                            _sort = c.key;
                            _asc = c.q == 'text';
                          }
                        }),
                        child: Container(
                          width: _w(c),
                          constraints: const BoxConstraints(minHeight: 48),
                          alignment: c.q == 'text' ? Alignment.centerLeft : Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (_sort == c.key)
                              Icon(_asc ? Icons.arrow_upward : Icons.arrow_downward, size: 12, color: cs.primary),
                            Flexible(
                              child: Text(columnHeader(t, s, c),
                                  style: head,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: c.q == 'text' ? TextAlign.left : TextAlign.right),
                            ),
                          ]),
                        ),
                      ),
                  ]),
                ),
                Expanded(
                  child: rows.isEmpty
                      ? Center(child: Text(t('Eşleşen satır yok.', 'No matching rows.')))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemExtent: 44,
                          itemBuilder: (context, i) {
                            final d = rows[i];
                            final id = '${d['id']}';
                            final on = sel.contains(id);
                            return Material(
                              color: on ? cs.primaryContainer : (i.isOdd ? cs.surfaceContainerLow : cs.surface),
                              child: InkWell(
                                onTap: widget.kind == NetTableKind.energy && d['kind'] == null
                                    ? null
                                    : () => widget.onLocate(isNode ? 'node' : 'link', id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  child: Row(children: [
                                    for (final c in cols)
                                      SizedBox(
                                        width: _w(c),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 4),
                                          child: Text(
                                            cellText(t, s, c, d[c.key], vtype: '${d['type'] ?? ''}'),
                                            style: c.key == 'id' ? cell?.copyWith(fontWeight: FontWeight.w600) : cell,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: c.q == 'text' ? TextAlign.left : TextAlign.right,
                                          ),
                                        ),
                                      ),
                                  ]),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- grafikler

/// Grafikler: HGL profili, pompa çalışma noktası, zaman serisi.
class NetCharts extends StatefulWidget {
  const NetCharts({super.key, required this.ed});
  final NetEditor ed;

  @override
  State<NetCharts> createState() => _NetChartsState();
}

class _NetChartsState extends State<NetCharts> {
  String? _from, _to;

  NetEditor get ed => widget.ed;

  double _u(AppSettings s, String q, double v) => units.fromSi(q, s.unitFor(q), v);
  String _sym(AppSettings s, String q) => units.unitSymbol(q, s.unitFor(q));

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final s = settingsOf(context);
    final cs = Theme.of(context).colorScheme;
    final r = ed.run!.results!;
    final net = r.net;
    final children = <Widget>[];

    // ---- HGL profili
    final ids = [for (final n in net.nodes) n.id];
    if (ids.length >= 2) {
      final src = net.nodes.firstWhere((n) => n.isFixedHead, orElse: () => net.nodes.first).id;
      final low = r.summary(ed.t).minPAt;
      _from ??= src;
      _to ??= low.isNotEmpty && low != src ? low : ids.last;
      if (!ids.contains(_from)) _from = ids.first;
      if (!ids.contains(_to)) _to = ids.last;
      final path = ed.path(_from!, _to!);
      children.add(SectionTitle(
          t('Hidrolik eğim çizgisi profili (enerji çizgisiyle)', 'Hydraulic grade line profile (with energy line)')));
      children.add(Row(children: [
        Expanded(child: _pick(t('Başlangıç', 'From'), _from!, ids, (v) => setState(() => _from = v))),
        const SizedBox(width: 8),
        Expanded(child: _pick(t('Bitiş', 'To'), _to!, ids, (v) => setState(() => _to = v))),
      ]));
      if (path == null) {
        children.add(Padding(
          padding: const EdgeInsets.all(12),
          child: Text(t('Bu iki düğüm arasında yol yok.', 'There is no path between these nodes.')),
        ));
      } else {
        final pr = profileSeries(r, net, path.$1, path.$2, ed.t);
        List<List<double>> conv(List<List<double>> p, String q) =>
            [for (final e in p) [_u(s, 'length', e[0]), _u(s, q, e[1])]];
        final hgl = conv(pr.hgl, 'head'), egl = conv(pr.egl, 'head'), z = conv(pr.ground, 'elevation');
        final eglColor = cs.tertiary;
        children.add(_chart(
          context,
          height: 220,
          label: t('HGL ve EGL profili', 'HGL and EGL profile'),
          painter: CurveChartPainter(
            series: [egl, hgl, z],
            xLabel: '${t('Mesafe', 'Distance')} [${_sym(s, 'length')}]',
            yLabel: '${t('Kot / yük', 'Elevation / head')} [${_sym(s, 'head')}]',
            xFmt: (v) => fmtNum(t, v, 0),
            yFmt: (v) => fmtNum(t, v, 1),
            colors: [eglColor, cs.primary, cs.outline],
            cs: cs,
            yZero: false,
          ),
        ));
        children.add(_legend(context, [
          (eglColor, t('Enerji çizgisi (EGL = H + v²/2g)', 'Energy grade line (EGL = H + v²/2g)')),
          (cs.primary, t('Hidrolik eğim çizgisi (HGL)', 'Hydraulic grade line (HGL)')),
          (cs.outline, t('Zemin kotu', 'Ground elevation')),
        ]));
      }
    }

    // ---- pompa çalışma noktası
    for (final p in net.links.where((l) => l.isPump)) {
      final q = r.linkValue(p.id, 'flow', ed.t);
      final hl = r.links[p.id]?.headloss ?? const [];
      final h = hl.isEmpty ? double.nan : -hl[ed.t.clamp(0, hl.length - 1)];
      final series = <List<List<double>>>[];
      final c = p.pumpModel == PumpModel.curve ? net.curveById(p.curve) : null;
      if (c != null && c.pts.isNotEmpty) {
        final sp = p.speed <= 0 ? 1.0 : p.speed;
        final pts = c.pts.length == 1
            ? [
                [0.0, c.pts[0][1] * 1.33],
                c.pts[0],
                [c.pts[0][0] * 2, 0.0],
              ]
            : c.pts;
        series.add([
          for (final pt in pts) [_u(s, 'flow', pt[0] * sp), _u(s, 'head', pt[1] * sp * sp)]
        ]);
      }
      children.add(SectionTitle('${t('Pompa çalışma noktası', 'Pump operating point')} · ${p.id}'));
      children.add(_chart(
        context,
        height: 200,
        label: t('Pompa ${p.id} eğrisi ve çalışma noktası', 'Pump ${p.id} curve and operating point'),
        painter: CurveChartPainter(
          series: series,
          xLabel: '${t('Debi', 'Flow')} [${_sym(s, 'flow')}]',
          yLabel: '${t('Basma yüksekliği', 'Head')} [${_sym(s, 'head')}]',
          xFmt: (v) => fmtNum(t, v, 1),
          yFmt: (v) => fmtNum(t, v, 1),
          colors: [cs.primary],
          cs: cs,
          marker: q.isNaN || h.isNaN ? null : Offset(_u(s, 'flow', q), _u(s, 'head', h)),
        ),
      ));
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('Q = ${fmtQ(context, 'flow', q)} · H = ${fmtQ(context, 'head', h)}',
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
      ));
    }

    // ---- zaman serisi
    if (r.isEps) {
      final sel = ed.single;
      final times = [for (final x in r.times) x / 3600.0];
      List<List<double>> serie(double Function(int k) f) => [
            for (var k = 0; k < r.periods; k++) [times[k], f(k)]
          ];
      if (sel == null) {
        children.add(SectionTitle(t('Zaman serisi', 'Time series')));
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(t('Zaman grafiği için çizimde bir düğüm veya bağlantı seçin.',
              'Select a node or link on the drawing to see its time chart.')),
        ));
      } else {
        final isNode = sel.$1 == 'node';
        final n = isNode ? net.node(sel.$2) : null;
        final q = isNode ? (n?.isTank == true ? 'level' : 'pressure') : 'flow';
        final label = isNode
            ? (n?.isTank == true ? t('Seviye', 'Level') : t('Basınç', 'Pressure'))
            : t('Debi', 'Flow');
        children.add(SectionTitle('${t('Zaman serisi', 'Time series')} · ${sel.$2}'));
        children.add(_chart(
          context,
          height: 200,
          label: '$label ${sel.$2}',
          painter: CurveChartPainter(
            series: [
              serie((k) {
                if (!isNode) return _u(s, q, r.linkValue(sel.$2, 'flow', k));
                final v = r.nodeValue(sel.$2, q, k);
                // basınç: ayardaki referansla (gösterge/mutlak)
                return q == 'pressure' ? _u(s, q, toDisplayPa(gaugeToAbs(v, s), s)) : _u(s, q, v);
              }),
            ],
            xLabel: t('Saat', 'Hour'),
            yLabel: '$label [${q == 'pressure' ? pressureUnitLabel(_sym(s, q), s) : _sym(s, q)}]',
            xFmt: (v) => fmtNum(t, v, 0),
            yFmt: (v) => fmtNum(t, v, 2),
            colors: [cs.primary],
            cs: cs,
            cursorX: times[ed.t.clamp(0, times.length - 1)],
            yZero: false,
          ),
        ));
      }
    }
    if (children.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.all(24),
        child: Text(t('Gösterilecek grafik yok.', 'No charts to show.')),
      ));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: children);
  }

  Widget _pick(String label, String v, List<String> ids, ValueChanged<String> f) => DropdownButtonFormField<String>(
        initialValue: v,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        items: [for (final id in ids) DropdownMenuItem(value: id, child: Text(id))],
        onChanged: (x) {
          if (x != null) f(x);
        },
      );

  Widget _chart(BuildContext context, {required double height, required String label, required CustomPainter painter}) =>
      Semantics(
        label: label,
        image: true,
        child: SizedBox(height: height, child: CustomPaint(size: Size.infinite, painter: painter)),
      );

  Widget _legend(BuildContext context, List<(Color, String)> items) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        child: Wrap(spacing: 16, children: [
          for (final (c, s) in items)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 16, height: 3, color: c),
              const SizedBox(width: 6),
              // uzun etiket dar yan panelde taşmasın: satıra sığmazsa alt satıra kayar
              Flexible(child: Text(s, style: Theme.of(context).textTheme.labelSmall)),
            ]),
        ]),
      );
}

/// Doğal sıralama: "P2" < "P10" (rakam grupları sayı olarak karşılaştırılır).
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final x = re.allMatches(a).toList(), y = re.allMatches(b).toList();
  for (var i = 0; i < math.min(x.length, y.length); i++) {
    final p = x[i].group(0)!, q = y[i].group(0)!;
    final np = int.tryParse(p), nq = int.tryParse(q);
    final c = (np != null && nq != null) ? np.compareTo(nq) : p.toLowerCase().compareTo(q.toLowerCase());
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

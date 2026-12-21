/// Pompa seçimi modülü (#7, #19, #20, #34): sistem eğrisi, pompa eğrisi
/// (tablo / kütüphane / görsel), çalışma noktası grafiği, NPSH, devir-çark
/// (benzeşim), seri-paralel ve enerji. Telefonda sekmeler, geniş ekranda
/// adım listesi | girişler | grafik + sonuçlar.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/hydraulics.dart' as hyd;
import '../../core/model.dart';
import '../../core/settings.dart';
import '../../data/store.dart';
import '../../ui/common.dart';
import '../../ui/project_widgets.dart';
import '../../ui/db_pickers.dart';
import '../../ui/image_copy.dart';
import '../../ui/module_scaffold.dart';
import '../../ui/unit_field.dart';
import '../network/net_model.dart' show NetLink, Network;
import 'pump_chart.dart';
import 'pump_core.dart';
import 'pump_digitiser.dart';
import 'pump_doc.dart';
import 'pump_extras.dart';
import 'pump_family.dart';
import 'pump_imaging.dart';
import 'pump_library.dart';
import 'pump_network.dart';
import 'pump_report.dart';
import 'pump_store.dart';
import 'pump_view.dart';
import 'pump_widgets.dart';

class PumpPage extends StatefulWidget {
  const PumpPage({super.key, required this.projectId});
  final String projectId;

  @override
  State<PumpPage> createState() => _PumpPageState();
}

/// Ana sayfa kartı için tek satırlık sonuç özeti ('' = özet yok); [settings] kullanıcı
/// ayarları (birimler), verilmezse varsayılanlar.
String pumpSummary(T t, Project p, [AppSettings? settings]) {
  final raw = p.ext['pump'];
  if (raw is! Map) return '';
  try {
    final c = PumpCalc.run(PumpDoc.fromJson(raw));
    return dutyLine(t, settings ?? AppSettings(), c);
  } catch (_) {
    return '';
  }
}

const _stepCount = 7;

class _PumpPageState extends State<PumpPage> with SingleTickerProviderStateMixin {
  PumpDoc? _doc;
  Project? _p;
  Store? _store;
  Timer? _save;
  late final TabController _tabs = TabController(length: _stepCount, vsync: this);
  int _step = 2;

  // tablo ham satırları (yarım satırlar kaybolmasın)
  List<List<double?>> _sysRows = [], _pumpRows = [], _profRows = [];
  int _gen = 0; // dış yükleme sayacı → tablo yeniden kurulur
  bool _powerCol = false, _otherOn = false;
  double? _tq, _th; // hedef çalışma noktası

  /// Öteki ölçülmüş çapların ham satırları ([PumpDoc.meas] ile aynı sırada).
  List<List<List<double?>>> _measRows = [];

  /// Grafiğin altına soluk çizilen katalog görseli: bu oturumda sayısallaştırılan
  /// ya da projede saklanan.
  ChartBackdrop? _backdrop;

  /// Bu oturumda sayısallaştırılan görsel (projeye saklamak için) ve oturumu.
  DigitiseResult? _digitised;
  bool _picBusy = false;

  // ağ projesinden okuma
  bool _netBusy = false;
  String? _netLink;
  (String, String)? _netError;
  Object? _netSrc;
  int _netHash = 0;
  List<NetLink> _netPumps = const [];

  /// Her adımın grafik kartı için ayrı görüntü sınırı (sekme geçişinde çakışmasın).
  final List<GlobalKey> _chartKeys = List.generate(_stepCount, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    PumpLibraryStore.shared.load();
    _tabs.addListener(() {
      if (_tabs.index != _step) setState(() => _step = _tabs.index);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.read(context);
    if (_doc == null) {
      _p = _store!.byId(widget.projectId);
      final d = PumpDoc.fromJson(_p?.ext['pump']);
      _doc = d;
      _rowsFromDoc();
      _powerCol = d.pts.any((p) => p.powerW != null);
      _otherOn = d.other != null;
      _step = d.pts.length >= 2 || d.kind != 'curve' ? 2 : 1;
      _tabs.index = _step;
      _loadPicture();
    }
  }

  /// Projede saklanan görseli açıp grafiğin altına koyar.
  Future<void> _loadPicture() async {
    final pic = _doc!.picture, e = pic?.edges, bytes = pic?.bytes;
    if (e == null || bytes == null) return;
    final img = await decodePicture(bytes);
    if (img == null || !mounted || !identical(_doc!.picture, pic)) return;
    final b = ChartBackdrop(img, qLeft: e.$1, qRight: e.$2, hTop: e.$3, hBottom: e.$4);
    if (b.valid) setState(() => _backdrop ??= b);
  }

  /// Sayısallaştırılan görseli küçültüp projeye yazar.
  Future<void> _keepPicture() async {
    final r = _digitised, img = r?.image;
    if (r == null || img == null || _picBusy) return;
    final t = T.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _picBusy = true);
    ({Uint8List bytes, int width, int height})? small;
    try {
      small = await shrinkImage(img);
    } catch (_) {
      small = null;
    }
    if (!mounted) return;
    setState(() => _picBusy = false);
    final out = small;
    if (out == null) {
      messenger.showSnackBar(SnackBar(
          content: Text(t('Görsel sınırın altına küçültülemedi.', 'The picture could not be reduced below the size limit.'))));
      return;
    }
    if (!identical(_digitised, r)) return;
    final b = r.backdrop();
    _ch(() => _doc!.picture = PumpPicture.fromBytes(out.bytes, out.width, out.height,
        edges: b == null ? null : (b.qLeft, b.qRight, b.hTop, b.hBottom)));
  }

  void _rowsFromDoc() {
    final d = _doc!;
    _sysRows = [for (final p in d.sysPts) [p.$1, p.$2]];
    _pumpRows = [for (final p in d.pts) [p.q, p.h, p.eta, p.npshr, p.powerW]];
    _profRows = [for (final p in d.profile) [p.$1, p.$2 * 3600]];
    _measRows = [
      for (final m in d.meas) [for (final p in m.pts) [p.q, p.h, p.eta, p.npshr]]
    ];
    _gen++;
  }

  @override
  void dispose() {
    if (_save?.isActive ?? false) {
      _save!.cancel();
      _flush();
    }
    _tabs.dispose();
    super.dispose();
  }

  bool get _canEdit {
    final p = _p, s = _store;
    return p != null && s != null && s.canEdit(p);
  }

  void _flush() {
    final p = _p, s = _store;
    if (p == null || s == null || !s.canEdit(p)) return;
    p.ext['pump'] = _doc!.toJson();
    s.touch(p);
  }

  void _schedule() {
    if (!_canEdit) return;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 500), _flush);
  }

  void _ch(VoidCallback f) {
    setState(f);
    _schedule();
  }

  void _go(int i) {
    setState(() => _step = i);
    if (_tabs.index != i) _tabs.animateTo(i);
  }

  // ---- alan yardımcıları ----

  Widget _uf(String key, String qty, String label, double? v, ValueChanged<double> set,
      {double? min = 0,
      bool exclusive = true,
      double? max,
      String? helper,
      String? unit,
      List<String>? units,
      ValueChanged<double?>? setNull}) {
    final d = _doc!;
    return UnitField(
      key: ValueKey('p.$key'),
      quantity: qty,
      si: v,
      label: label,
      min: min,
      max: max,
      minExclusive: exclusive,
      helper: helper,
      enabled: _canEdit,
      units: units,
      unit: d.units['in.$key'] ?? unit,
      onUnitChanged: (u) => _ch(() => d.units['in.$key'] = u),
      onChanged: (x) {
        if (setNull != null) {
          _ch(() => setNull(x));
        } else if (x != null) {
          _ch(() => set(x));
        }
      },
    );
  }

  String _colUnit(String key, String qty) {
    final id = _doc!.units['col.$key'];
    return id ?? settingsOf(context).unitFor(qty);
  }

  // ---- hesap ----

  List<(double, double)>? _livePoints() {
    final d = _doc!;
    if (d.sysMode != 'project' || d.projId == null) return null;
    final fp = StoreScope.of(context).byId(d.projId!);
    if (fp == null || fp.deleted) return null;
    final pts = hyd.systemCurve(fp);
    // anlık kopya (özet ve rapor için) — sessizce güncellenir
    final changed = pts.length != d.sysPts.length ||
        d.projName != fp.name ||
        [for (var i = 0; i < pts.length; i++) (pts[i].$1 - d.sysPts[i].$1).abs() + (pts[i].$2 - d.sysPts[i].$2).abs()]
            .any((e) => e > 1e-9);
    if (changed) {
      d.sysPts = pts;
      d.projName = fp.name;
      _schedule();
    }
    return pts;
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final p = _p;
    if (p == null || p.deleted) {
      return Scaffold(
        appBar: AppBar(title: Text(t('Pompa', 'Pump'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(t('Proje bulunamadı.', 'Project not found.')),
          ),
        ),
      );
    }
    final d = _doc!;
    final calc = PumpCalc.run(d, projectPoints: _livePoints());
    final s = settingsOf(context);
    final steps = _steps(t, s, store, calc);

    final titleW = ProjectTitle(p, fallback: t('Pompa', 'Pump'));
    final actions = <Widget>[
      ProjectNoteButton(p),
      IconButton(
        tooltip: t('Pompa kütüphanesi', 'Pump library'),
        onPressed: () => _openLibrary(calc),
        icon: const Icon(Icons.menu_book_outlined),
      ),
      IconButton(
        tooltip: t('Veri sayfası (PDF)', 'Datasheet (PDF)'),
        onPressed: () => exportPumpPdf(context, p, calc),
        icon: const Icon(Icons.picture_as_pdf_outlined),
      ),
      IconButton(
        tooltip: t('Eğriyi CSV olarak ver', 'Export curve as CSV'),
        onPressed: calc.state == null ? null : () => exportPumpCsv(context, p, calc),
        icon: const Icon(Icons.table_view_outlined),
      ),
      IconButton(
        tooltip: t('Excel tablosu (xlsx)', 'Spreadsheet (xlsx)'),
        onPressed: () => exportPumpXlsx(context, p, calc),
        icon: const Icon(Icons.grid_on_outlined),
      ),
      const SizedBox(width: 4),
    ];

    return LayoutBuilder(builder: (context, c) {
      final size = sizeClassOf(c.maxWidth);
      if (size == SizeClass.wide) {
        return Scaffold(
          appBar: AppBar(titleSpacing: 0, title: titleW, actions: actions),
          body: SafeArea(child: _wide(t, steps, calc)),
        );
      }
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: titleW,
          actions: actions,
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final st in steps) Tab(text: st.label)],
          ),
        ),
        body: SafeArea(
          child: Column(children: [
            _dutyStrip(t, s, calc),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  for (final st in steps)
                    size == SizeClass.tablet && st.results.isNotEmpty
                        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(flex: 5, child: _col([..._readOnly(t), ...st.inputs])),
                            VerticalDivider(width: 1, color: Theme.of(context).colorScheme.outlineVariant),
                            Expanded(flex: 6, child: _col(st.results)),
                          ])
                        : _col([
                            ..._readOnly(t),
                            // grafik adımlarında önce grafik: kaydırıcı/seçim etkisi hemen görülür
                            if (st.resultsFirst) ...[...st.results, const SizedBox(height: 4), ...st.inputs]
                            else ...[
                              ...st.inputs,
                              if (st.results.isNotEmpty) const SizedBox(height: 4),
                              ...st.results,
                            ],
                          ]),
                ],
              ),
            ),
          ]),
        ),
      );
    });
  }

  Widget _col(List<Widget> children) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
        children: children,
      );

  List<Widget> _readOnly(T t) => _canEdit
      ? const []
      : [
          NoticeList([
            (t('Bu proje salt okunur: değişiklikler kaydedilmez.',
                'This project is read-only: changes are not saved.'), null)
          ])
        ];

  /// Telefon/tablet: üstte sabit çalışma noktası şeridi.
  Widget _dutyStrip(T t, AppSettings s, PumpCalc c) {
    final cs = Theme.of(context).colorScheme;
    final d = c.duty;
    final ok = d != null && d.ok;
    final severe = d?.warnings.any((w) => dutyWarningSevere(w) == true) ?? false;
    final text = ok
        ? dutyLine(t, s, c)
        : c.issues.isNotEmpty
            ? pumpIssueText(t, c.issues.first)
            : d != null && d.warnings.isNotEmpty
                ? dutyWarningText(t, d.warnings.first)
                : t('Çalışma noktası yok.', 'No operating point.');
    return Material(
      color: ok ? cs.primaryContainer : (severe ? cs.errorContainer : cs.surfaceContainerHigh),
      child: InkWell(
        onTap: () => _go(2),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Icon(ok ? Icons.adjust : Icons.info_outline,
                size: 20, color: ok ? cs.onPrimaryContainer : cs.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: ok ? cs.onPrimaryContainer : cs.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _wide(T t, List<_Step> steps, PumpCalc calc) {
    final cs = Theme.of(context).colorScheme;
    final st = steps[_step];
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1700),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 220,
            child: ListView(padding: const EdgeInsets.fromLTRB(8, 12, 8, 24), children: [
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ListTile(
                    selected: i == _step,
                    selectedTileColor: cs.secondaryContainer,
                    selectedColor: cs.onSecondaryContainer,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: Icon(steps[i].icon),
                    title: Text(steps[i].label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    minTileHeight: 52,
                    onTap: () => _go(i),
                  ),
                ),
            ]),
          ),
          VerticalDivider(width: 1, color: cs.outlineVariant),
          Expanded(flex: 5, child: _col([..._readOnly(t), ...st.inputs])),
          VerticalDivider(width: 1, color: cs.outlineVariant),
          Expanded(
            flex: 6,
            child: _col([
              if (!st.hasChart) _chartCard(t, calc, height: 340, step: _step),
              if (!st.hasChart) _dutyTiles(t, calc),
              if (!st.hasChart) NoticeList(_dutyNotices(t, calc)),
              ...st.results,
            ]),
          ),
        ]),
      ),
    );
  }

  // ---- adımlar ----

  List<_Step> _steps(T t, AppSettings s, Store store, PumpCalc c) => [
        _system(t, s, store, c),
        _pump(t, s, c),
        _duty(t, s, c),
        _npsh(t, s, c),
        _speed(t, s, c),
        _combo(t, s, c),
        _energy(t, s, c),
      ];

  Widget _chartCard(T t, PumpCalc c, {double height = 380, required int step}) {
    final s = settingsOf(context);
    final data = chartData(c, backdrop: _backdrop);
    final has = c.state != null || c.system != null;
    if (!has) {
      return PCard(children: [
        SizedBox(
          height: 160,
          child: Center(
            child: Text(t('Grafik için sistem ve pompa eğrisi girin.', 'Enter a system and a pump curve to draw the chart.'),
                textAlign: TextAlign.center),
          ),
        ),
      ]);
    }
    final cs = Theme.of(context).colorScheme;
    final key = _chartKeys[step];
    return PCard(children: [
      RepaintBoundary(
        key: key,
        child: ColoredBox(
          color: cs.surfaceContainerLow,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PumpChart(
              data: data,
              fmt: chartFmt(t, s, c.doc),
              show: c.doc.show,
              height: height,
              semantics: t('Pompa performans grafiği. ', 'Pump performance chart. ') + dutyLine(t, s, c),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _legend(t, c),
            ),
          ]),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: CopyImageButton(
          boundaryKey: key,
          fileName: '${_p?.name.isNotEmpty == true ? _p!.name : t('pompa', 'pump')}-${t('grafik', 'chart')}',
        ),
      ),
    ]);
  }

  Widget _legend(T t, PumpCalc c) {
    final cs = Theme.of(context).colorScheme;
    final col = ChartColors.of(cs);
    Widget item(Color color, String label, {bool dot = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
          dot
              ? Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle))
              : Container(width: 18, height: 3, color: color),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
        ]);
    final d = c.doc;
    return Wrap(spacing: 14, runSpacing: 6, children: [
      if (c.state != null) item(col.pump, c.combined != null ? t('Grup eğrisi', 'Combined curve') : t('Pompa', 'Pump')),
      if (c.system != null) item(col.system, t('Sistem', 'System')),
      if (c.combined == null && d.show.contains('eta') && c.state?.curve.eta != null) item(col.eta, t('Verim', 'Efficiency')),
      if (c.duty?.ok == true) item(col.op, t('Çalışma noktası', 'Operating point'), dot: true),
      if (c.combined == null && d.show.contains('bep') && c.state?.bepQ != null) item(col.eta, 'BEP', dot: true),
      if (c.combined == null && c.duty?.minFlow != null) item(col.min, t('Asgari debi', 'Minimum flow')),
      if (c.envelope != null && d.show.contains('env'))
        item(col.pump.withValues(alpha: 0.35), t('Çark zarfı', 'Impeller envelope')),
      if (c.isoLines.isNotEmpty && d.show.contains('iso'))
        item(col.eta.withValues(alpha: 0.75),
            c.isoBasis == 'speed' ? t('Eş-verim (devirler)', 'Iso-efficiency (speeds)') : t('Eş-verim', 'Iso-efficiency')),
      if (c.rawCurve != null && c.combined == null) item(col.text, t('Ayarsız eğri', 'Unadjusted curve')),
      if (c.family != null && c.combined == null)
        item(col.pump.withValues(alpha: 0.5), t('Ölçülmüş çaplar', 'Measured diameters')),
      if (_backdrop != null && d.kind == 'curve' && c.combined == null && d.show.contains('img'))
        item(cs.outline, t('Katalog görseli', 'Catalogue picture')),
    ]);
  }

  List<Widget> _dutyTilesList(T t, PumpCalc c) {
    final d = c.duty;
    final ok = d != null && d.ok;
    final s = settingsOf(context);
    ResultLevel porLevel() => switch (d?.por) {
          PorPosition.inside => ResultLevel.good,
          null => ResultLevel.normal,
          _ => ResultLevel.warning,
        };
    return [
      ResultTile(label: t('Debi', 'Flow'), quantity: 'flow', si: ok ? d.q : null, emphasis: true),
      ResultTile(label: t('Basma yüksekliği', 'Head'), quantity: 'head', si: ok ? d.h : null, emphasis: true),
      ResultTile(
          label: t('Verim', 'Efficiency'),
          quantity: 'fraction',
          si: ok ? d.eta : null,
          level: ok && d.eta != null ? porLevel() : ResultLevel.normal),
      ResultTile(label: t('Mil gücü', 'Shaft power'), quantity: 'power', si: ok ? d.shaftPowerW : null),
      ResultTile(label: t('Motor giriş gücü', 'Motor input'), quantity: 'power', si: ok ? d.motorPowerW : null),
      ResultTile(label: 'NPSHr', quantity: 'head', si: ok ? d.npshr : null),
      if (ok && c.ports != null) ...[
        ResultTile(
            label: t('Emme basıncı', 'Suction pressure'),
            quantity: 'pressure',
            si: portSiForTile(c.ports!, c.ports!.suctionAbsPa, s),
            pressureRef: true,
            level: c.ports!.suctionBelowVapour ? ResultLevel.error : ResultLevel.normal,
            helper: c.doc.suctionFromNet
                ? t('Ağ çözümünden', 'From the network solution')
                : s.gaugePressure
                ? t('Emme tarafı girdilerinden; yerel atmosfere göre (${fmtSi(t, s, 'pressure', c.localAtmPa)} mutlak)',
                    'From suction-side inputs; relative to local atmosphere (${fmtSi(t, s, 'pressure', c.localAtmPa)} absolute)')
                : t('Emme tarafı girdilerinden', 'From suction-side inputs')),
        ResultTile(
            label: t('Basma basıncı', 'Discharge pressure'),
            quantity: 'pressure',
            si: portSiForTile(c.ports!, c.ports!.dischargeAbsPa, s),
            pressureRef: true),
      ],
      if (ok && d.bepRatio != null)
        ResultTile(
            label: 'Q / Q BEP',
            quantity: 'fraction',
            si: d.bepRatio,
            level: porLevel(),
            helper: switch (d.por) {
              PorPosition.inside => t('Tercih edilen bölgede', 'Inside preferred region'),
              PorPosition.left => t('Bölgenin solunda', 'Left of region'),
              PorPosition.right => t('Bölgenin sağında', 'Right of region'),
              null => null,
            }),
    ];
  }

  Widget _dutyTiles(T t, PumpCalc c) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ResultGrid(_dutyTilesList(t, c)),
      );

  List<(String, bool?)> _dutyNotices(T t, PumpCalc c) => [
        for (final i in c.issues) (pumpIssueText(t, i), i == PumpIssue.projectMissing ? false : null),
        for (final w in c.duty?.warnings ?? const <DutyWarning>[]) (dutyWarningText(t, w), dutyWarningSevere(w)),
        if (c.diaMethod != DiameterMethod.reference) (diaMethodText(t, settingsOf(context), c), null),
      ];

  // ---- 1. Sistem ----

  _Step _system(T t, AppSettings s, Store store, PumpCalc c) {
    final d = _doc!;
    final friction = store.visibleProjects.where((x) => x.module == 'friction' && !x.deleted).toList();
    final inputs = <Widget>[
      PCard(title: t('Sistem eğrisi', 'System curve'), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (v, label) in [
            ('design', t('Tasarım', 'Design')),
            ('project', t('Proje', 'Project')),
            ('network', t('Boru ağı', 'Network')),
            ('points', t('Noktalar', 'Points')),
          ])
            ChoiceChip(
              label: Text(label),
              selected: d.sysMode == v,
              onSelected: _canEdit ? (_) => _ch(() => d.sysMode = v) : null,
            ),
        ]),
        const SizedBox(height: 8),
        Text(
          switch (d.sysMode) {
            'project' => t('Bu çalışma alanındaki bir sürtünme projesinin sistem eğrisi canlı olarak kullanılır.',
                'Uses the live system curve of a friction project in this workspace.'),
            'network' => t('Boru ağı projesindeki bir pompanın gördüğü sistem: ağ çözülür, debi, basma ve emme basıncı alınır. Ağ projesi değiştirilmez.',
                'The system seen by a pump in a pipe network project: the network is solved and flow, head and suction pressure are read. The network project is not changed.'),
            'points' => t('Debi–basma noktalarını yazın ya da tablodan yapıştırın.', 'Type flow–head points or paste a table.'),
            _ => t('H = Hs + k·Qⁿ; k tasarım noktasından bulunur.', 'H = Hs + k·Qⁿ; k comes from the design point.'),
          },
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        gap12,
        if (d.sysMode == 'design') ...[
          _uf('hs', 'head', t('Statik yük Hs', 'Static head Hs'), d.hs, (v) => d.hs = v,
              min: null,
              helper: t('Seviye farkı + basınç farkı (akış yokken gereken basma)',
                  'Level difference + pressure difference (head needed at zero flow)')),
          gap12,
          FieldRow([
            _uf('sq', 'flow', t('Tasarım debisi', 'Design flow'), d.sysQ, (v) => d.sysQ = v),
            _uf('sh', 'head', t('Bu debide toplam basma', 'Total head at this flow'), d.sysH, (v) => d.sysH = v),
          ]),
          gap12,
          NumField(
            key: const ValueKey('p.sn'),
            value: d.sysN,
            label: t('Kayıp üssü n', 'Loss exponent n'),
            min: 1,
            max: 3,
            enabled: _canEdit,
            helper: t('2 = tam türbülanslı akış; 1,85 Hazen-Williams', '2 = fully turbulent flow; 1.85 Hazen-Williams'),
            onChanged: (v) {
              if (v != null) _ch(() => d.sysN = v);
            },
          ),
        ],
        if (d.sysMode == 'project') ...[
          if (friction.isEmpty)
            NoticeList([
              (t('Bu çalışma alanında sürtünme projesi yok. Önce Hat sürtünmesi modülünde hattı kurun.',
                  'There is no friction project in this workspace. Build the line in the Line friction module first.'), null)
            ])
          else
            DropdownButtonFormField<String>(
              key: ValueKey('p.proj.${d.projId}'),
              initialValue: friction.any((x) => x.id == d.projId) ? d.projId : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: t('Sürtünme projesi', 'Friction project')),
              items: [
                for (final f in friction)
                  DropdownMenuItem(
                      value: f.id,
                      child: Text(f.name.isEmpty ? t('Adsız proje', 'Untitled project') : f.name,
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _canEdit
                  ? (id) => _ch(() {
                        d.projId = id;
                        final f = friction.firstWhere((x) => x.id == id);
                        d.projName = f.name;
                        d.sysPts = hyd.systemCurve(f);
                      })
                  : null,
            ),
          if (d.projId != null && d.sysPts.length >= 2) ...[
            gap12,
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _canEdit
                    ? () => _ch(() {
                          d.sysMode = 'points';
                          _rowsFromDoc();
                        })
                    : null,
                icon: const Icon(Icons.copy_all_outlined),
                label: Text(t('Noktalara kopyala ve düzenle', 'Copy to points and edit')),
              ),
            ),
          ],
        ],
        if (d.sysMode == 'network') ..._networkInputs(t, s, store),
        if (d.sysMode == 'points')
          PointsEditor(
            key: ValueKey('sys$_gen'),
            enabled: _canEdit,
            cols: [
              PtCol(t('Debi', 'Flow'), 'flow', _colUnit('sq', 'flow'),
                  onUnit: (u) => _ch(() => d.units['col.sq'] = u)),
              PtCol(t('Basma', 'Head'), 'head', _colUnit('sh', 'head'),
                  onUnit: (u) => _ch(() => d.units['col.sh'] = u)),
            ],
            rows: _sysRows,
            onChanged: (rows) => _ch(() {
              _sysRows = rows;
              d.sysPts = [
                for (final r in rows)
                  if (r[0] != null && r[1] != null) (r[0]!, r[1]!)
              ]..sort((a, b) => a.$1.compareTo(b.$1));
            }),
          ),
      ]),
      _fluidCard(t, s, c),
    ];
    final sys = c.system;
    final results = <Widget>[
      _chartCard(t, c, height: 320, step: 0),
      if (sys != null)
        ResultGrid([
          ResultTile(label: t('Statik yük', 'Static head'), quantity: 'head', si: sys.staticHead),
          ResultTile(label: t('Kayıp üssü n', 'Loss exponent n'), quantity: '', si: sys.exponent, digits: 2, unitText: ''),
          if (c.duty?.ok == true)
            ResultTile(label: t('Çalışma noktasında kayıp', 'Loss at operating point'), quantity: 'head',
                si: sys.headAt(c.duty!.q) - sys.staticHead),
        ]),
      gap12,
      NoticeList([for (final i in c.issues) if (i != PumpIssue.noCurve) (pumpIssueText(t, i), false)]),
    ];
    return _Step(t('Sistem', 'System'), Icons.timeline, inputs, results, hasChart: true);
  }

  /// Seçili ağ projesi; pompa listesi ve özet, ağ yükü değişmedikçe yeniden hesaplanmaz.
  Project? _netProject(Store store) {
    final id = _doc!.netProjId;
    final p = id == null ? null : store.byId(id);
    if (p == null || p.deleted || p.module != 'network') return null;
    final src = p.ext['network'];
    if (!identical(src, _netSrc)) {
      _netSrc = src;
      _netHash = networkHash(src);
      try {
        _netPumps = networkPumps(Network.fromExt(p.ext));
      } catch (_) {
        _netPumps = const [];
      }
    }
    return p;
  }

  Future<void> _readNet(Project np, String linkId) async {
    final d = _doc!;
    final atm = settingsOf(context).atmPa;
    final hash = _netHash;
    setState(() {
      _netBusy = true;
      _netError = null;
    });
    NetPumpRead r;
    Network? net;
    try {
      net = Network.fromExt(np.ext);
      r = await readNetworkPump(net, linkId, pAtm: atm, hash: hash);
    } catch (_) {
      r = const NetPumpRead.fail(NetPumpError.failed);
    }
    if (!mounted) return;
    setState(() => _netBusy = false);
    // okuma sürerken başka proje seçildiyse sonuç atılır
    if (d.netProjId != np.id) return;
    final snap = r.snapshot;
    if (snap == null) {
      final more = r.detail;
      String text(bool tr) => [netPumpErrorText(T(tr), r.error!), if (more != null) more.text(tr)].join(' ');
      setState(() => _netError = (text(true), text(false)));
      return;
    }
    _ch(() {
      d.net = snap;
      d.netProjName = np.name;
      final f = net!.fluid;
      d.fluidName = f.name;
      d.rho = f.rho;
      d.tC = f.tempC;
      d.pv = f.pv;
    });
  }

  List<Widget> _networkInputs(T t, AppSettings s, Store store) {
    final d = _doc!;
    final nets = store.visibleProjects.where((x) => x.module == 'network' && !x.deleted).toList();
    final np = _netProject(store);
    final n = d.net;
    final wanted = _netLink ?? n?.linkId;
    final link = np == null
        ? null
        : _netPumps.any((l) => l.id == wanted)
            ? wanted
            : _netPumps.length == 1
                ? _netPumps.first.id
                : null;
    return [
      if (nets.isEmpty)
        NoticeList([
          (t('Bu çalışma alanında boru ağı projesi yok. Önce Boru ağı modülünde ağı kurun.',
              'There is no pipe network project in this workspace. Build the network in the Pipe network module first.'), null)
        ])
      else
        DropdownButtonFormField<String>(
          key: ValueKey('p.netproj.${d.netProjId}'),
          initialValue: nets.any((x) => x.id == d.netProjId) ? d.netProjId : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: t('Boru ağı projesi', 'Pipe network project')),
          items: [
            for (final f in nets)
              DropdownMenuItem(
                  value: f.id,
                  child: Text(f.name.isEmpty ? t('Adsız proje', 'Untitled project') : f.name,
                      overflow: TextOverflow.ellipsis)),
          ],
          onChanged: _canEdit && !_netBusy
              ? (id) {
                  if (id == d.netProjId) return;
                  _ch(() {
                    d.netProjId = id;
                    d.netProjName = nets.firstWhere((x) => x.id == id).name;
                    d.net = null;
                    _netLink = null;
                    _netError = null;
                  });
                }
              : null,
        ),
      if (np != null && _netPumps.isEmpty) ...[
        gap12,
        NoticeList([(t('Bu ağda pompa yok.', 'This network has no pump.'), false)]),
      ],
      if (np != null && _netPumps.isNotEmpty) ...[
        gap12,
        DropdownButtonFormField<String>(
          key: ValueKey('p.netlink.${np.id}.$link'),
          initialValue: link,
          isExpanded: true,
          decoration: InputDecoration(labelText: t('Ağdaki pompa', 'Pump in the network')),
          items: [
            for (final l in _netPumps)
              DropdownMenuItem(
                  value: l.id, child: Text(l.name.isEmpty ? l.id : '${l.id} · ${l.name}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: _canEdit && !_netBusy ? (id) => setState(() => _netLink = id) : null,
        ),
        gap12,
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: _canEdit && !_netBusy && link != null ? () => _readNet(np, link) : null,
            icon: _netBusy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_arrow),
            label: Text(_netBusy
                ? t('Ağ çözülüyor…', 'Solving the network…')
                : n == null
                    ? t('Ağı çöz ve al', 'Solve network and read')
                    : t('Ağı çöz ve yenile', 'Solve network and refresh')),
          ),
        ),
      ],
      gap12,
      NoticeList([
        if (_netError != null) (t(_netError!.$1, _netError!.$2), true),
        if (n != null && d.netProjId != null && np == null)
          (t('Ağ projesi bulunamadı; son okunan değerler kullanılıyor.',
              'The network project was not found; the last values read are used.'), false),
        if (n != null && np != null && link != null && link != n.linkId)
          (t('Gösterilen değerler ${n.label} pompasına ait; seçili pompa için yeniden okuyun.',
              'The values shown belong to pump ${n.label}; read again for the selected pump.'), false),
        if (n != null && np != null && (n.hash != _netHash || (n.atmPa - s.atmPa).abs() > 1))
          (t('Ağ ya da atmosfer basıncı ayarı okumadan sonra değişti: yenileyin.',
              'The network or the atmospheric pressure setting changed since it was read: refresh.'), false),
        if (n != null && n.eps)
          (t('Ağ süreli simülasyondur; yalnız başlangıç anı (t = 0) kullanılır.',
              'The network is an extended-period simulation; only the start time (t = 0) is used.'), null),
        if (n != null && !n.hasCurve)
          (t('Bu pompanın debisini ağdaki talepler belirliyor; sistem eğrisi çıkarılamadı. Eğri, ağdaki çalışma noktasından ve aşağıdaki statik yükten kurulur.',
              'The flow of this pump is set by the demands; no system curve could be read. The curve is built from the network operating point and the static head below.'), false),
      ]),
      if (n != null) ...[
        _kv(t('Pompa', 'Pump'), n.label),
        _kv(t('Ağ çözümünde debi', 'Flow in the network solution'), fmtSi(t, s, 'flow', n.q)),
        _kv(t('Ağ çözümünde basma', 'Head in the network solution'), fmtSi(t, s, 'head', n.h)),
        _kv(t('Emme basıncı (mutlak)', 'Suction pressure (absolute)'), fmtSi(t, s, 'pressure', n.atmPa + n.suctionPa)),
        _kv(t('Basma basıncı (mutlak)', 'Discharge pressure (absolute)'), fmtSi(t, s, 'pressure', n.atmPa + n.dischargePa)),
        if (!n.hasCurve) ...[
          gap12,
          _uf('hsn', 'head', t('Statik yük Hs', 'Static head Hs'), d.hs, (v) => d.hs = v, min: null),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.netSuction,
          title: Text(t('Emme basıncı ve NPSHa ağdan', 'Suction pressure and NPSHa from the network')),
          subtitle: Text(t('Kapalı: NPSH adımındaki emme girdileri kullanılır', 'Off: the suction inputs of the NPSH step are used')),
          onChanged: _canEdit ? (v) => _ch(() => d.netSuction = v) : null,
        ),
        Text(t('Akışkan özellikleri ağ projesinden alındı.', 'Fluid properties were taken from the network project.'),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
        if (n.hasCurve)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _canEdit
                  ? () => _ch(() {
                        d.sysPts = [for (final p in n.pts) (p.$1, p.$2)];
                        d.sysMode = 'points';
                        _rowsFromDoc();
                      })
                  : null,
              icon: const Icon(Icons.copy_all_outlined),
              label: Text(t('Noktalara kopyala ve düzenle', 'Copy to points and edit')),
            ),
          ),
      ],
    ];
  }

  Widget _fluidCard(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    return PCard(
      title: t('Akışkan', 'Fluid'),
      trailing: TextButton.icon(
        onPressed: _canEdit
            ? () async {
                final f = await showFluidPicker(context);
                if (f == null || !mounted) return;
                _ch(() {
                  d.fluidName = t(f.tr, f.en);
                  d.rho = f.rho;
                  d.tC = f.tempC;
                  d.pv = f.pvPa;
                });
              }
            : null,
        icon: const Icon(Icons.water_drop_outlined),
        label: Text(t('Seç', 'Choose')),
      ),
      children: [
        Text(d.fluidName.isEmpty ? t('Su', 'Water') : d.fluidName, style: const TextStyle(fontWeight: FontWeight.w600)),
        gap12,
        FieldRow([
          _uf('rho', 'density', t('Yoğunluk', 'Density'), d.rho, (v) => d.rho = v),
          _uf('t', 'temperature', t('Sıcaklık', 'Temperature'), d.tC + 273.15, (v) => d.tC = v - 273.15,
              min: 173.15, exclusive: false),
        ]),
        gap12,
        _uf('pv', 'pressure', t('Buhar basıncı (mutlak)', 'Vapour pressure (absolute)'), d.pv, (_) {},
            min: 0,
            exclusive: false,
            setNull: (v) => d.pv = v,
            helper: d.pv == null
                ? t('Boş: su, sıcaklıktan (${fmtSi(t, s, 'pressure', c.vapourPa)})',
                    'Empty: water at this temperature (${fmtSi(t, s, 'pressure', c.vapourPa)})')
                : null),
      ],
    );
  }

  // ---- 2. Pompa ----

  Future<void> _openLibrary(PumpCalc c) async {
    final d = _doc!;
    final q = c.duty?.ok == true ? c.duty!.q : (d.sysMode == 'design' ? d.sysQ : null);
    final h = c.duty?.ok == true ? c.duty!.h : (d.sysMode == 'design' ? d.sysH : null);
    final ch = await openPumpLibrary(context, doc: d, onSave: () => _ch(() {}), canEdit: _canEdit, q: q, h: h);
    if (ch == null || !mounted || !_canEdit) return;
    _ch(() {
      _backdrop = null;
      _digitised = null;
      d.loadPump(ch.pump, speedRatio: ch.speedRatio, diaRatio: ch.diameterRatio);
      d.name = T.of(context)(ch.pump.nameTr, ch.pump.nameEn);
      _rowsFromDoc();
      _powerCol = d.pts.any((p) => p.powerW != null);
    });
  }

  Future<void> _digitise() async {
    final res = await openDigitiser(context);
    if (res == null || !mounted) return;
    final hadPicture = _doc!.picture != null;
    _ch(() {
      final d = _doc!;
      _digitised = res;
      _backdrop = res.backdrop();
      d.loadDigitised(res.points);
      _rowsFromDoc();
    });
    // projede görsel saklanıyorsa yenisiyle değişir (eskisi bu eğriye ait değil)
    if (hadPicture) await _keepPicture();
  }

  /// [i]. ölçülmüş çapın eğrisini görselden okur; bu oturumda açık bir görsel varsa
  /// eksenleri yeniden işaretlemek gerekmez.
  Future<void> _digitiseMeasured(int i) async {
    final t = T.of(context);
    final s = settingsOf(context);
    final m = _doc!.meas[i];
    final res = await openDigitiser(context,
        session: _digitised?.session?..clearPoints(),
        target: m.dia > 0 ? 'Ø ${fmtSi(t, s, 'diameter', m.dia)}' : t('${i + 2}. çap', 'diameter ${i + 2}'));
    if (res == null || !mounted || !_doc!.meas.contains(m)) return;
    _ch(() {
      m.pts = [...res.points];
      _measRows[_doc!.meas.indexOf(m)] = [for (final p in m.pts) [p.q, p.h, p.eta, p.npshr]];
      _digitised ??= res;
      _backdrop ??= res.backdrop();
      _gen++;
    });
  }

  Future<void> _addMine(T t) async {
    final d = _doc!;
    final lib = PumpLibraryStore.shared;
    await lib.load();
    final n = lib.pumps.length + 1;
    final name = d.name.trim().isEmpty ? t('Pompam $n', 'My pump $n') : d.name.trim();
    final lp = d.asLibraryPump(id: '', nameTr: name, nameEn: name);
    if (lp == null) return;
    final before = lib.findSame(lp);
    final saved = await lib.save(lp);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(before != null
            ? t('"${saved.nameTr}" zaten pompalarımda.', '"${saved.nameTr}" is already in my pumps.')
            : t('"$name" pompalarıma eklendi (tüm projelerde kullanılabilir).',
                '"$name" added to my pumps (available in all projects).'))));
  }

  _Step _pump(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final cs = Theme.of(context).colorScheme;
    final curve = c.curve;
    final inputs = <Widget>[
      PCard(title: t('Pompa', 'Pump'), children: [
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'curve', label: Text(t('Eğri', 'Curve'))),
            ButtonSegment(value: 'flow', label: Text(t('Sabit debi', 'Fixed flow'))),
            ButtonSegment(value: 'head', label: Text(t('Sabit basma', 'Fixed head'))),
          ],
          selected: {d.kind},
          showSelectedIcon: false,
          onSelectionChanged: _canEdit ? (v) => _ch(() => d.kind = v.first) : null,
        ),
        gap12,
        if (d.kind == 'curve') ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: _canEdit ? () => _openLibrary(c) : null,
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(t('Kütüphaneden seç', 'Choose from library')),
            ),
            OutlinedButton.icon(
              onPressed: _canEdit ? _digitise : null,
              icon: const Icon(Icons.image_search_outlined),
              label: Text(t('Görselden al', 'Digitise picture')),
            ),
          ]),
          gap12,
          TextFormField(
            key: ValueKey('p.name$_gen'),
            initialValue: d.name,
            enabled: _canEdit,
            decoration: InputDecoration(labelText: t('Pompa adı / tanımı', 'Pump name / description')),
            onChanged: (v) => _ch(() => d.name = v),
          ),
          gap12,
          FieldRow([
            // belgede devir/dakika; alanın SI birimi Hz (devir/saniye)
            _uf('n', 'frequency', t('Referans devir', 'Reference speed'), d.speed / 60, (v) => d.speed = v * 60,
                min: 0, exclusive: false, unit: 'rpm', units: const ['rpm', 'Hz'], helper: t('0 = bilinmiyor', '0 = unknown')),
            _uf('d', 'diameter', t('Çark çapı', 'Impeller diameter'), d.dia, (v) => d.dia = v,
                min: 0, exclusive: false, helper: t('0 = bilinmiyor', '0 = unknown')),
          ]),
        ] else if (d.kind == 'flow') ...[
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'vol', label: Text(t('Hacimsel', 'Volumetric'))),
              ButtonSegment(value: 'mass', label: Text(t('Kütlesel', 'Mass'))),
            ],
            selected: {d.fixBasis},
            showSelectedIcon: false,
            onSelectionChanged: _canEdit
                ? (v) => _ch(() {
                      final to = v.first;
                      if (to == d.fixBasis) return;
                      // değer korunur: aynı debi diğer tabanda
                      if (to == 'mass') {
                        d.fixM = massFlowFromVolume(d.fixQ, d.rho);
                      } else {
                        final q = volumeFlowFromMass(d.fixM, d.rho);
                        if (q.isFinite) d.fixQ = q;
                      }
                      d.fixBasis = to;
                    })
                : null,
          ),
          gap12,
          if (d.fixBasis == 'mass')
            _uf('fm', 'massflow', t('Kütlesel debi', 'Mass flow'), d.fixM, (v) => d.fixM = v,
                helper: d.fixFlowQ.isFinite
                    ? t('= ${fmtSi(t, s, 'flow', d.fixFlowQ)} (ρ = ${fmtSi(t, s, 'density', d.rho)})',
                        '= ${fmtSi(t, s, 'flow', d.fixFlowQ)} (ρ = ${fmtSi(t, s, 'density', d.rho)})')
                    : null)
          else
            _uf('fq', 'flow', t('Pompa debisi', 'Pump flow'), d.fixQ, (v) => d.fixQ = v),
          gap12,
          _uf('fe', 'fraction', t('Verim (isteğe bağlı)', 'Efficiency (optional)'), d.fixEta, (_) {},
              max: 1, setNull: (v) => d.fixEta = v),
        ] else ...[
          _uf('fh', 'head', t('Basma artışı', 'Head rise'), d.fixH, (v) => d.fixH = v),
          gap12,
          _uf('fe', 'fraction', t('Verim (isteğe bağlı)', 'Efficiency (optional)'), d.fixEta, (_) {},
              max: 1, setNull: (v) => d.fixEta = v),
        ],
      ]),
      if (d.kind == 'curve')
        PCard(
          title: t('Eğri noktaları', 'Curve points'),
          trailing: TextButton(
            onPressed: () => setState(() => _powerCol = !_powerCol),
            child: Text(_powerCol ? t('Gücü gizle', 'Hide power') : t('Güç sütunu', 'Power column')),
          ),
          children: [
            if (_pumpRows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                    t('Katalog eğrisinden 4–10 nokta yazın (kapama noktası Q = 0 dahil). Verim, NPSHr ve güç isteğe bağlıdır.',
                        'Type 4–10 points from the catalogue curve (including shut-off, Q = 0). Efficiency, NPSHr and power are optional.'),
                    style: TextStyle(color: cs.onSurfaceVariant)),
              ),
            PointsEditor(
              key: ValueKey('pump$_gen$_powerCol'),
              enabled: _canEdit,
              cols: [
                PtCol(t('Debi', 'Flow'), 'flow', _colUnit('pq', 'flow'), onUnit: (u) => _ch(() => d.units['col.pq'] = u)),
                PtCol(t('Basma', 'Head'), 'head', _colUnit('ph', 'head'), onUnit: (u) => _ch(() => d.units['col.ph'] = u)),
                PtCol(t('Verim', 'Eff.'), 'fraction', 'pct', optional: true),
                PtCol('NPSHr', 'head', _colUnit('pn', 'head'),
                    optional: true, onUnit: (u) => _ch(() => d.units['col.pn'] = u)),
                if (_powerCol)
                  PtCol(t('Güç', 'Power'), 'power', _colUnit('pp', 'power'),
                      optional: true, onUnit: (u) => _ch(() => d.units['col.pp'] = u)),
              ],
              rows: [
                for (final r in _pumpRows) _powerCol ? r : r.sublist(0, 4),
              ],
              onChanged: (rows) => _ch(() {
                _pumpRows = [
                  for (var i = 0; i < rows.length; i++)
                    [
                      ...rows[i],
                      if (!_powerCol) i < _pumpRows.length && _pumpRows[i].length > 4 ? _pumpRows[i][4] : null,
                    ]
                ];
                d.pts = [
                  for (final r in _pumpRows)
                    if (r[0] != null && r[1] != null)
                      PumpPoint(r[0]!, r[1]!, eta: r[2], npshr: r[3], powerW: r.length > 4 ? r[4] : null)
                ]..sort((a, b) => a.q.compareTo(b.q));
                d.libId = null;
              }),
            ),
            gap12,
            DropdownButtonFormField<FitMethod>(
              initialValue: d.fit,
              isExpanded: true,
              decoration: InputDecoration(labelText: t('Eğri uydurma', 'Curve fit')),
              items: [
                for (final m in FitMethod.values) DropdownMenuItem(value: m, child: Text(fitText(t, m))),
              ],
              onChanged: _canEdit ? (m) => _ch(() => d.fit = m ?? FitMethod.auto) : null,
            ),
            gap12,
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: curve != null ? () => _addMine(t) : null,
                icon: const Icon(Icons.bookmark_add_outlined),
                label: Text(t('Pompalarıma ekle', 'Add to my pumps')),
              ),
              OutlinedButton.icon(
                onPressed: curve != null
                    ? () {
                        final name = d.name.trim().isEmpty ? t('Pompa', 'Pump') : d.name.trim();
                        final lp = d.asLibraryPump(id: d.libId ?? '', nameTr: name, nameEn: name);
                        if (lp != null) exportPumpFile(context, lp);
                      }
                    : null,
                icon: const Icon(Icons.ios_share),
                label: Text(t('Pompa dosyası olarak ver', 'Export as pump file')),
              ),
            ]),
          ],
        ),
      if (d.kind == 'curve' && d.pts.length >= 2) ...[
        _adjustCard(t, s, c),
        _measuredCard(t, s, c),
      ],
      if (d.kind == 'curve' && (d.picture != null || _digitised?.image != null)) _pictureCard(t, d),
    ];
    final results = <Widget>[
      _chartCard(t, c, height: 320, step: 1),
      if (d.kind == 'curve')
        NoticeList([
          for (final i in c.curveIssues)
            (curveIssueText(t, i), i == CurveIssue.tooFewPoints || i == CurveIssue.negativeValue || i == CurveIssue.etaOutOfRange
                ? true
                : i == CurveIssue.risingHead
                    ? false
                    : null),
        ]),
      if (curve != null)
        ResultGrid([
          ResultTile(label: t('Kapama basıncı', 'Shut-off head'), quantity: 'head', si: curve.shutoffHead),
          ResultTile(label: t('Eğri sonu debisi', 'End-of-curve flow'), quantity: 'flow', si: curve.qMax),
          if (curve.bepQ != null) ResultTile(label: t('BEP debisi', 'BEP flow'), quantity: 'flow', si: curve.bepQ),
          if (curve.bepEta != null) ResultTile(label: t('BEP verimi', 'BEP efficiency'), quantity: 'fraction', si: curve.bepEta),
          if (curve.head.method == FitMethod.quadratic || curve.head.method == FitMethod.cubic || curve.head.method == FitMethod.linear)
            ResultTile(
                label: t('Uydurma hatası (en büyük)', 'Fit error (max)'),
                quantity: 'head',
                si: curve.head.maxResidual,
                level: curve.head.maxResidual > 0.02 * curve.shutoffHead ? ResultLevel.warning : ResultLevel.normal),
        ]),
    ];
    return _Step(t('Pompa', 'Pump'), Icons.settings_input_component_outlined, inputs, results, hasChart: true);
  }

  /// Eğri ayarı: basma kaydırma ve eğrilik; grafik anında güncellenir.
  Widget _adjustCard(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final cs = Theme.of(context).colorScheme;
    final h0 = d.pts.map((p) => p.h).reduce(math.max);
    final span = math.max(1.0, 0.3 * h0);
    Widget slider(String label, double v, double lim, ValueChanged<double> set, String text) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
          ]),
          Slider(
            value: v.clamp(-lim, lim),
            min: -lim,
            max: lim,
            divisions: 120,
            label: text,
            semanticFormatterCallback: (_) => '$label $text',
            onChanged: _canEdit ? (x) => _ch(() => set(x.abs() < lim / 121 ? 0 : x)) : null,
          ),
        ]);
    String sign(double v) => v > 0 ? '+' : '';
    return PCard(
      title: t('Eğri ayarı', 'Curve adjustment'),
      trailing: TextButton(
        onPressed: _canEdit && d.hasAdjust ? () => _ch(() => d.adjH = d.adjK = 0) : null,
        child: Text(t('Sıfırla', 'Reset')),
      ),
      children: [
        Text(
            t('Deneme sonucu ya da farklı bir kapama basıncına uydurmak için. Tablodaki noktalar değişmez; ayarsız eğri grafikte kesikli kalır.',
                'To match a test result or a different shut-off head. The table points stay as entered; the unadjusted curve stays dashed on the chart.'),
            style: TextStyle(color: cs.onSurfaceVariant)),
        gap12,
        slider(t('Basma kaydırma', 'Head shift'), d.adjH, span, (x) => d.adjH = x,
            '${sign(d.adjH)}${fmtSi(t, s, 'head', d.adjH)}'),
        slider(t('Eğrilik', 'Curvature'), d.adjK, 0.3, (x) => d.adjK = x, '${sign(d.adjK)}${t.n(d.adjK * 100, 1)} %'),
        gap12,
        FieldRow([
          _uf('ah', 'head', t('Kaydırma ΔH', 'Shift ΔH'), d.adjH, (v) => d.adjH = v, min: null),
          NumField(
            key: const ValueKey('p.ak'),
            value: d.adjK * 100,
            label: t('Eğrilik κ', 'Curvature κ'),
            suffix: '%',
            min: -100,
            max: 100,
            enabled: _canEdit,
            onChanged: (v) {
              if (v != null) _ch(() => d.adjK = v / 100);
            },
          ),
        ]),
        gap12,
        Text(
            t("H' = H + ΔH − κ·H₀·(Q/Q son)². κ = %10, eğri sonunda basmayı kapama basıncının %10'u kadar düşürür; kapama noktası değişmez.",
                "H' = H + ΔH − κ·H₀·(Q/Q end)². κ = 10 % lowers the head at the curve end by 10 % of the shut-off head; the shut-off point is unchanged."),
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
      ],
    );
  }

  /// Aynı devirde başka çark çaplarında ölçülmüş eğriler.
  Widget _measuredCard(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final cs = Theme.of(context).colorScheme;
    final fam = c.family;
    final used = fam == null ? '' : fam.members.map((m) => fmtSi(t, s, 'diameter', m.diameterM)).join(', ');
    bool repeated(int i) {
      final x = d.meas[i].dia;
      return x > 0 &&
          [d.dia, for (var k = 0; k < i; k++) d.meas[k].dia].any((o) => (o - x).abs() <= 1e-6 * x);
    }

    return PCard(title: t('Başka çaplarda ölçülmüş eğriler', 'Curves measured at other diameters'), children: [
      Text(
          t('Katalogda birden fazla çark çapı varsa eğrilerini ekleyin: aradaki çaplar benzeşim yerine ölçümlerden bulunur, eş-verim çizgileri bu eğrilerden çizilir. Hepsi aynı devirde olmalı.',
              'If the catalogue shows several impeller diameters, add their curves: diameters in between are then taken from the measurements instead of the affinity laws, and iso-efficiency lines are drawn from them. All at the same speed.'),
          style: TextStyle(color: cs.onSurfaceVariant)),
      gap12,
      NoticeList([
        if (d.meas.isNotEmpty && !(d.dia > 0))
          (t('Önce yukarıda bu eğrinin çark çapını girin.', 'Enter the impeller diameter of the main curve above first.'), false),
        if (fam != null)
          (t('${fam.members.length} ölçülmüş çap kullanılıyor: $used.', '${fam.members.length} measured diameters in use: $used.'),
              null),
      ]),
      for (var i = 0; i < d.meas.length; i++) ...[
        const Divider(height: 24),
        Row(children: [
          Expanded(
            child: _uf('md$i', 'diameter', t('${i + 2}. çark çapı', 'Impeller diameter ${i + 2}'),
                d.meas[i].dia > 0 ? d.meas[i].dia : null, (v) => d.meas[i].dia = v),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: t('Bu çapı sil', 'Remove this diameter'),
            onPressed: _canEdit
                ? () => _ch(() {
                      d.meas.removeAt(i);
                      _measRows.removeAt(i);
                      _gen++;
                    })
                : null,
            icon: const Icon(Icons.delete_outline),
          ),
        ]),
        gap12,
        PointsEditor(
          key: ValueKey('meas$i.$_gen'),
          enabled: _canEdit,
          cols: [
            PtCol(t('Debi', 'Flow'), 'flow', _colUnit('pq', 'flow'), onUnit: (u) => _ch(() => d.units['col.pq'] = u)),
            PtCol(t('Basma', 'Head'), 'head', _colUnit('ph', 'head'), onUnit: (u) => _ch(() => d.units['col.ph'] = u)),
            PtCol(t('Verim', 'Eff.'), 'fraction', 'pct', optional: true),
            PtCol('NPSHr', 'head', _colUnit('pn', 'head'),
                optional: true, onUnit: (u) => _ch(() => d.units['col.pn'] = u)),
          ],
          rows: _measRows[i],
          onChanged: (rows) => _ch(() {
            _measRows[i] = rows;
            d.meas[i].pts = [
              for (final r in rows)
                if (r[0] != null && r[1] != null) PumpPoint(r[0]!, r[1]!, eta: r[2], npshr: r[3])
            ]..sort((a, b) => a.q.compareTo(b.q));
          }),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _canEdit ? () => _digitiseMeasured(i) : null,
            icon: const Icon(Icons.image_search_outlined),
            label: Text(_digitised?.session != null
                ? t('Aynı görselden al', 'Digitise from the same picture')
                : t('Bu çapı görselden al', 'Digitise this diameter')),
          ),
        ),
        NoticeList([
          if (repeated(i))
            (t('Bu çap zaten girilmiş; hesapta kullanılmaz.', 'This diameter is already entered; it is not used.'), false)
          else if (!d.meas[i].valid)
            (t('Çapı ve en az iki noktayı girin; o zamana kadar hesapta kullanılmaz.',
                'Enter the diameter and at least two points; it is not used until then.'), null),
        ]),
      ],
      gap12,
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _canEdit && d.meas.length < 8
              ? () => _ch(() {
                    d.meas.add(MeasuredCurve());
                    _measRows.add([for (var k = 0; k < 4; k++) List<double?>.filled(4, null)]);
                  })
              : null,
          icon: const Icon(Icons.add),
          label: Text(t('Ölçülmüş çap ekle', 'Add measured diameter')),
        ),
      ),
    ]);
  }

  /// Katalog görselini projede saklama.
  Widget _pictureCard(T t, PumpDoc d) {
    final cs = Theme.of(context).colorScheme;
    final pic = d.picture, bytes = pic?.bytes;
    final cap = maxPumpPictureBytes ~/ 1024;
    return PCard(title: t('Katalog görseli', 'Catalogue picture'), children: [
      if (pic == null) ...[
        Text(
            t('Görsel yalnız bu oturumda görünür. Projede saklarsanız küçültülür (en çok $cap KB), diğer cihazlara eşitlenir ve PDF\'e eklenebilir.',
                'The picture is visible in this session only. Keeping it in the project reduces it (at most $cap KB), syncs it to your other devices and lets you add it to the PDF.'),
            style: TextStyle(color: cs.onSurfaceVariant)),
        gap12,
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: _canEdit && !_picBusy ? _keepPicture : null,
            icon: const Icon(Icons.save_outlined),
            label: Text(_picBusy ? t('Küçültülüyor…', 'Reducing…') : t('Projede sakla', 'Keep in project')),
          ),
        ),
      ] else ...[
        if (bytes != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: Image.memory(bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                semanticLabel: t('Projede saklanan katalog görseli', 'Catalogue picture kept in the project'),
                errorBuilder: (_, _, _) => Text(t('Görsel açılamadı.', 'The picture could not be opened.'))),
          ),
        gap12,
        Text(
            '${pic.width} × ${pic.height} px · ${t.n(pic.byteLength / 1024, 0)} KB. ${t('PDF seçeneklerinden rapora eklenebilir.', 'Can be added to the report from the PDF options.')}',
            style: TextStyle(color: cs.onSurfaceVariant)),
        if (pic.edges == null)
          Text(t('Logaritmik eksenli görsel grafiğin altına bindirilemez.', 'A picture with logarithmic axes cannot be laid under the chart.'),
              style: TextStyle(color: cs.onSurfaceVariant)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _canEdit
                ? () => _ch(() {
                      d.picture = null;
                      _backdrop = _digitised?.backdrop();
                    })
                : null,
            icon: const Icon(Icons.delete_outline),
            label: Text(t('Projeden kaldır', 'Remove from project')),
          ),
        ),
      ],
    ]);
  }

  // ---- 3. Çalışma noktası ----

  _Step _duty(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final cs = Theme.of(context).colorScheme;
    Widget chip(String key, String label) => FilterChip(
          label: Text(label),
          selected: d.show.contains(key),
          onSelected: (v) => _ch(() => v ? d.show.add(key) : d.show.remove(key)),
        );
    final inputs = <Widget>[
      PCard(title: t('Grafik', 'Chart'), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          chip('eta', t('Verim', 'Efficiency')),
          chip('npshr', 'NPSHr'),
          chip('power', t('Güç', 'Power')),
          chip('por', t('Tercih edilen bölge', 'Preferred region')),
          chip('bep', 'BEP'),
          if (c.envelope != null) chip('env', t('Çark zarfı', 'Impeller envelope')),
          if (c.isoLines.isNotEmpty) chip('iso', t('Eş-verim', 'Iso-efficiency')),
          if (_backdrop != null && d.kind == 'curve') chip('img', t('Katalog görseli', 'Catalogue picture')),
        ]),
        gap12,
        Text(t('Grafiğe dokunun ya da sürükleyin: değer okuma. İki parmak: yakınlaştır. Çift dokunuş: sıfırla.',
            'Tap or drag on the chart to read values. Two fingers: zoom. Double tap: reset.'),
            style: TextStyle(color: cs.onSurfaceVariant)),
      ]),
      PCard(title: t('Çalışma sınırları', 'Operating limits'), children: [
        FieldRow([
          NumField(
            key: const ValueKey('p.pl'),
            value: d.porLo * 100,
            label: t('Bölge alt sınırı (BEP\'in)', 'Region low (of BEP)'),
            suffix: '%',
            min: 10,
            max: 100,
            enabled: _canEdit,
            onChanged: (v) {
              if (v != null) _ch(() => d.porLo = v / 100);
            },
          ),
          NumField(
            key: const ValueKey('p.ph'),
            value: d.porHi * 100,
            label: t('Bölge üst sınırı (BEP\'in)', 'Region high (of BEP)'),
            suffix: '%',
            min: 100,
            max: 200,
            enabled: _canEdit,
            onChanged: (v) {
              if (v != null) _ch(() => d.porHi = v / 100);
            },
          ),
        ]),
        gap12,
        FieldRow([
          NumField(
            key: const ValueKey('p.mf'),
            value: d.minF * 100,
            label: t('Asgari debi (eğri sonunun)', 'Minimum flow (of curve end)'),
            suffix: '%',
            min: 0,
            max: 80,
            enabled: _canEdit,
            onChanged: (v) {
              if (v != null) _ch(() => d.minF = v / 100);
            },
          ),
          _uf('me', 'fraction', t('Motor verimi', 'Motor efficiency'), d.motorEff, (v) => d.motorEff = v, max: 1),
        ]),
      ]),
    ];
    final nq = specificSpeedText(t, c);
    final results = <Widget>[
      _chartCard(t, c, height: 440, step: 2),
      _dutyTiles(t, c),
      NoticeList([
        ..._dutyNotices(t, c),
        if (nq != null) (nq, null),
      ]),
    ];
    return _Step(t('Çalışma noktası', 'Operating point'), Icons.adjust, inputs, results, hasChart: true, resultsFirst: true);
  }

  // ---- 4. NPSH ----

  _Step _npsh(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final n = c.npsh;
    final inputs = <Widget>[
      if (d.suctionFromNet)
        NoticeList([
          (t('Emme basıncı boru ağı çözümünden (${d.netProjName} · ${d.net!.label}) alınıyor; aşağıdaki emme girdileri kullanılmıyor. Değiştirmek için Sistem adımına bakın.',
              'Suction pressure comes from the network solution (${d.netProjName} · ${d.net!.label}); the suction inputs below are not used. Change this in the System step.'), null)
        ]),
      PCard(title: t('Emme tarafı', 'Suction side'), children: [
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'open', label: Text(t('Açık tank', 'Open tank'))),
            ButtonSegment(value: 'closed', label: Text(t('Basınçlı kap', 'Closed vessel'))),
          ],
          selected: {d.npshMode},
          showSelectedIcon: false,
          onSelectionChanged: _canEdit ? (v) => _ch(() => d.npshMode = v.first) : null,
        ),
        gap12,
        FieldRow([
          _uf('alt', 'elevation', t('Rakım', 'Altitude'), d.alt, (v) => d.alt = v,
              min: -500, exclusive: false, helper: t('Atmosfer basıncı için', 'For atmospheric pressure')),
          if (d.npshMode == 'closed')
            _uf('pt', 'pressure', t('Kap basıncı (gösterge)', 'Vessel pressure (gauge)'), d.pTank, (v) => d.pTank = v,
                min: -101325, exclusive: false),
        ]),
        gap12,
        _uf('z', 'head', t('Sıvı yüzeyi – pompa ekseni', 'Liquid surface – pump axis'), d.zS, (v) => d.zS = v,
            min: null,
            helper: t('+ yüzey eksenin üstünde (basma altında emme), − altında (emme)',
                '+ surface above the axis (flooded suction), − below (suction lift)')),
        gap12,
        _uf('hf', 'head', t('Emme hattı kaybı', 'Suction line loss'), d.hfS, (v) => d.hfS = v, exclusive: false),
        gap12,
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.incV,
          title: Text(t('Giriş hız yükünü ekle', 'Add inlet velocity head')),
          subtitle: Text(t('Varsayılan: eklenmez (tutucu)', 'Default: not added (conservative)')),
          onChanged: _canEdit ? (v) => _ch(() => d.incV = v) : null,
        ),
        if (d.incV) ...[
          gap12,
          _uf('v', 'velocity', t('Emme ağzı hızı', 'Inlet velocity'), d.vIn, (v) => d.vIn = v, exclusive: false),
        ],
        gap12,
        NumField(
          key: const ValueKey('p.margin'),
          value: d.margin * 100,
          label: t('İstenen pay (NPSHr\'nin)', 'Required margin (of NPSHr)'),
          suffix: '%',
          min: 0,
          max: 300,
          enabled: _canEdit,
          onChanged: (v) {
            if (v != null) _ch(() => d.margin = v / 100);
          },
        ),
      ]),
    ];
    final level = switch (n?.status) {
      NpshStatus.ok => ResultLevel.good,
      NpshStatus.lowMargin => ResultLevel.warning,
      NpshStatus.cavitation => ResultLevel.error,
      _ => ResultLevel.normal,
    };
    final results = <Widget>[
      if (n != null) ...[
        ResultGrid([
          ResultTile(label: 'NPSHa', quantity: 'head', si: n.npsha, emphasis: true, level: level),
          ResultTile(
              label: c.shares.isNotEmpty ? t('NPSHr (en büyük)', 'NPSHr (largest)') : 'NPSHr',
              quantity: 'head',
              si: n.npshr,
              emphasis: true),
          ResultTile(label: t('Pay', 'Margin'), quantity: 'head', si: n.margin, level: level),
        ]),
        gap12,
        PCard(title: t('NPSHa bileşenleri', 'NPSHa components'), children: [
          _kv(
              d.suctionFromNet
                  ? t('Emme basıncı, ağdan (mutlak)', 'Suction pressure from the network (absolute)')
                  : t('Yüzey basıncı (mutlak)', 'Surface pressure (absolute)'),
              fmtSi(t, s, 'pressure', c.surfacePa)),
          _kv(t('Basınç yükü', 'Pressure head'), fmtSi(t, s, 'head', n.pressureHead)),
          if (!d.suctionFromNet) ...[
            _kv(t('Statik yük', 'Static head'), fmtSi(t, s, 'head', n.staticHead)),
            _kv(t('Emme kaybı', 'Suction loss'), '− ${fmtSi(t, s, 'head', n.lossHead)}'),
          ],
          _kv(t('Buhar basıncı yükü', 'Vapour pressure head'), '− ${fmtSi(t, s, 'head', n.vapourHead)}'),
          if (d.incV && !d.suctionFromNet) _kv(t('Hız yükü', 'Velocity head'), '+ ${fmtSi(t, s, 'head', n.velocityHead)}'),
        ]),
        NoticeList([
          if (n.status == NpshStatus.cavitation)
            (t('NPSHa, NPSHr\'nin altında: kavitasyon. Pompayı alçaltın, emme kaybını azaltın ya da daha düşük NPSHr\'li pompa seçin.',
                'NPSHa is below NPSHr: cavitation. Lower the pump, reduce suction losses or choose a pump with lower NPSHr.'), true),
          if (n.status == NpshStatus.lowMargin)
            (t('Pay istenen değerin altında.', 'Margin is below the required value.'), false),
          if (n.status == NpshStatus.unknown)
            (t('NPSHr bilinmiyor: pompa eğrisine NPSHr değerlerini girin.', 'NPSHr unknown: enter NPSHr values in the pump curve.'), null),
        ]),
      ],
    ];
    return _Step('NPSH', Icons.water_outlined, inputs, results);
  }

  Widget _kv(String k, String v) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, box) => Row(children: [
          Expanded(child: Text(k, style: TextStyle(color: cs.onSurfaceVariant))),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 0.6),
            child: Text(v,
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
          ),
        ]),
      ),
    );
  }

  // ---- 5. Devir / çark ----

  _Step _speed(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final curve = c.curve;
    if (d.kind != 'curve' || curve == null) {
      return _Step(t('Devir / çark', 'Speed / impeller'), Icons.speed, [
        NoticeList([
          (t('Devir ve çark ayarı için önce pompa eğrisi girin.', 'Enter a pump curve first to adjust speed or impeller.'), null)
        ])
      ], const []);
    }
    final q0 = _tq ?? (d.sysMode == 'design' ? d.sysQ : c.duty?.q);
    final h0 = _th ?? (d.sysMode == 'design' ? d.sysH : c.duty?.h);
    final ar = q0 != null && h0 != null && q0 > 0 && h0 > 0 ? ratioForDuty(curve, q0, h0) : null;
    final fam = c.family;
    // ölçülmüş çaplar varsa gereken çap onlardan; yoksa benzeşimden
    final dh = fam != null && q0 != null && h0 != null ? diameterForDuty(fam, q0, h0) : null;
    final trimRatio = fam != null ? (dh == null ? null : dh.diameterM / d.dia) : ar?.ratio;
    final trimMax = fam != null ? math.max(1.0, fam.dMax / d.dia) : 1.0;
    final diaLo = fam == null ? 0.6 : math.min(0.6, 0.95 * fam.dMin / d.dia);
    final diaHi = fam == null ? 1.1 : math.max(1.1, 1.02 * fam.dMax / d.dia);
    Widget slider(String label, double v, double lo, double hi, ValueChanged<double> set, String extra) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${t.n(v * 100, 1)} %$extra',
                style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
          ]),
          Slider(
            value: v.clamp(lo, hi),
            min: lo,
            max: hi,
            divisions: ((hi - lo) * 200).round(),
            label: '${t.n(v * 100, 1)} %',
            onChanged: _canEdit ? (x) => _ch(() => set(x)) : null,
          ),
        ]);
    final inputs = <Widget>[
      PCard(title: t('Devir ve çark çapı', 'Speed and impeller diameter'), children: [
        slider(t('Devir', 'Speed'), d.speedRatio, 0.3, 1.3, (x) => d.speedRatio = x,
            d.speed > 0 ? ' · ${t.n(d.speed * d.speedRatio, 0)} rpm' : ''),
        slider(t('Çark çapı', 'Impeller diameter'), d.diaRatio, diaLo, diaHi, (x) => d.diaRatio = x,
            d.dia > 0 ? ' · ${fmtSi(t, s, 'diameter', d.dia * d.diaRatio)}' : ''),
        if (d.speed > 0 || d.dia > 0) ...[
          gap12,
          FieldRow([
            if (d.speed > 0)
              _uf('ns', 'frequency', t('Çalışma devri', 'Running speed'), d.speed * d.speedRatio / 60,
                  (v) => d.speedRatio = v * 60 / d.speed,
                  unit: 'rpm', units: const ['rpm', 'Hz']),
            if (d.dia > 0)
              _uf('ds', 'diameter', t('Kırpılmış çap', 'Trimmed diameter'), d.dia * d.diaRatio,
                  (v) => d.diaRatio = v / d.dia),
          ]),
        ],
        gap12,
        _uf('ed', 'fraction', t('Devir düşüşünde verim kaybı (%50 başına)', 'Efficiency loss at reduced speed (per 50 %)'),
            d.etaDrop, (v) => d.etaDrop = v,
            exclusive: false, max: 0.3, helper: t('0 = saf benzeşim; tipik 5 puan', '0 = pure affinity; typical 5 points')),
        gap12,
        _uf('et', 'fraction', t('Çark kırpmada verim kaybı (%10 başına)', 'Efficiency loss from trimming (per 10 %)'),
            d.etaTrim, (v) => d.etaTrim = v,
            exclusive: false,
            max: 0.2,
            helper: t('0 = kayıp yok; yalnız benzeşimle bulunan çaplarda uygulanır',
                '0 = no loss; applied only to diameters found with the affinity laws')),
        gap12,
        NoticeList([(diaMethodText(t, s, c), null)]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _canEdit && ((d.speedRatio - 1).abs() > 1e-9 || (d.diaRatio - 1).abs() > 1e-9)
                ? () => _ch(() {
                      d.speedRatio = 1;
                      d.diaRatio = 1;
                    })
                : null,
            icon: const Icon(Icons.restart_alt),
            label: Text(t('Nominale dön', 'Back to nominal')),
          ),
        ),
      ]),
      _envelopeCard(t, s, c),
      PCard(title: t('Hedef çalışma noktası', 'Target duty point'), children: [
        Text(
            fam == null
                ? t('Pompanın bu noktadan geçmesi için gereken devir ya da çark çapı (benzeşim yasaları).',
                    'Speed or impeller diameter needed for the pump to pass through this point (affinity laws).')
                : t('Gereken devir girilen eğriden benzeşim yasalarıyla, gereken çap ölçülmüş çaplardan bulunur.',
                    'The required speed comes from the entered curve with the affinity laws; the required diameter from the measured diameters.'),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        gap12,
        FieldRow([
          UnitField(
              key: const ValueKey('p.tq'),
              quantity: 'flow',
              si: q0,
              label: t('Hedef debi', 'Target flow'),
              min: 0,
              minExclusive: true,
              onChanged: (v) => setState(() => _tq = v)),
          UnitField(
              key: const ValueKey('p.th'),
              quantity: 'head',
              si: h0,
              label: t('Hedef basma', 'Target head'),
              min: 0,
              minExclusive: true,
              onChanged: (v) => setState(() => _th = v)),
        ]),
        gap12,
        if (ar == null && dh == null)
          NoticeList([
            (t('Bu nokta benzeşim parabolüyle eğriyi kesmiyor.', 'This point does not meet the curve along an affinity parabola.'),
                false)
          ])
        else ...[
          if (ar != null) ...[
            _kv(t('Gereken oran', 'Required ratio'), '${t.n(ar.ratio * 100, 1)} %'),
            if (ar.speedRpm != null) _kv(t('Gereken devir', 'Required speed'), '${t.n(ar.speedRpm!, 0)} rpm'),
            if (fam == null && ar.diameterM != null)
              _kv(t('Gereken çap', 'Required diameter'), fmtSi(t, s, 'diameter', ar.diameterM!)),
            if (ar.eta != null) _kv(t('Bu noktada verim', 'Efficiency at this point'), '${t.n(ar.eta! * 100, 1)} %'),
          ],
          if (dh != null) ...[
            _kv(
                dh.method == DiameterMethod.affinityNearest
                    ? t('Gereken çap (en yakın ölçümden)', 'Required diameter (from nearest measurement)')
                    : t('Gereken çap (ölçümlerden)', 'Required diameter (from measurements)'),
                fmtSi(t, s, 'diameter', dh.diameterM)),
            if (dh.eta != null) _kv(t('Bu çapta verim', 'Efficiency at this diameter'), '${t.n(dh.eta! * 100, 1)} %'),
          ],
          if (fam != null && dh == null)
            NoticeList([
              (t('Ölçülmüş çaplarla bu noktaya ulaşılamıyor.', 'This point cannot be reached with the measured diameters.'), false)
            ]),
          if (ar != null && ar.unstableBranch)
            NoticeList([
              (t('Nokta eğrinin kararsız bölgesinde.', 'The point lies on the unstable part of the curve.'), false)
            ]),
          if (fam == null && ar != null && ar.ratio > 1.0001)
            NoticeList([
              (t('Oran %100\'ün üstünde: çark kırpılamaz; yalnızca devir artırılabilir (motor gücünü kontrol edin).',
                  'Ratio above 100 %: the impeller cannot be trimmed; only speed can be raised (check motor power).'), false)
            ]),
          if (fam == null && ar != null && ar.ratio < 0.8)
            NoticeList([
              (t('%20\'den fazla kırpma: benzeşim yaklaşımı zayıflar, üretici verisi ile doğrulayın.',
                  'Trim beyond 20 %: the affinity approximation weakens; confirm with maker data.'), false)
            ]),
          gap12,
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonal(
              onPressed: _canEdit && ar != null
                  ? () => _ch(() {
                        d.speedRatio = ar.ratio;
                        d.diaRatio = 1;
                      })
                  : null,
              child: Text(t('Devir olarak uygula', 'Apply as speed')),
            ),
            OutlinedButton(
              onPressed: _canEdit && trimRatio != null && trimRatio <= trimMax + 1e-4
                  ? () => _ch(() {
                        d.diaRatio = trimRatio;
                        d.speedRatio = 1;
                      })
                  : null,
              child: Text(t('Kırpma olarak uygula', 'Apply as trim')),
            ),
          ]),
        ],
      ]),
    ];
    final st = c.state;
    final results = <Widget>[
      _chartCard(t, c, height: 340, step: 4),
      if (st != null)
        ResultGrid([
          ResultTile(label: t('Kapama basıncı', 'Shut-off head'), quantity: 'head', si: st.headAt(0)),
          if (st.bepQ != null) ResultTile(label: t('BEP debisi', 'BEP flow'), quantity: 'flow', si: st.bepQ),
          if (st.bepQ != null)
            ResultTile(label: t('BEP verimi', 'BEP efficiency'), quantity: 'fraction', si: st.etaAt(st.bepQ!)),
          if (c.duty?.ok == true)
            ResultTile(label: t('Mil gücü', 'Shaft power'), quantity: 'power', si: c.duty!.shaftPowerW),
        ]),
    ];
    return _Step(t('Devir / çark', 'Speed / impeller'), Icons.speed, inputs, results, hasChart: true, resultsFirst: true);
  }

  /// Çark zarfı (izinli en küçük / en büyük çap) girişi.
  Widget _envelopeCard(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final cs = Theme.of(context).colorScheme;
    final bad = d.envLo != null && d.envHi != null && !d.hasEnvelope;
    final fields = d.dia > 0
        ? FieldRow([
            _uf('elo', 'diameter', t('En küçük çap', 'Minimum diameter'), d.envLo == null ? null : d.envLo! * d.dia, (_) {},
                setNull: (v) => d.envLo = v == null ? null : v / d.dia),
            _uf('ehi', 'diameter', t('En büyük çap', 'Maximum diameter'), d.envHi == null ? null : d.envHi! * d.dia, (_) {},
                setNull: (v) => d.envHi = v == null ? null : v / d.dia),
          ])
        : FieldRow([
            NumField(
              key: const ValueKey('p.elo%'),
              value: d.envLo == null ? null : d.envLo! * 100,
              label: t('En küçük çap (referansın)', 'Minimum diameter (of reference)'),
              suffix: '%',
              min: 30,
              max: 150,
              enabled: _canEdit,
              onChanged: (v) => _ch(() => d.envLo = v == null ? null : v / 100),
            ),
            NumField(
              key: const ValueKey('p.ehi%'),
              value: d.envHi == null ? null : d.envHi! * 100,
              label: t('En büyük çap (referansın)', 'Maximum diameter (of reference)'),
              suffix: '%',
              min: 30,
              max: 150,
              enabled: _canEdit,
              onChanged: (v) => _ch(() => d.envHi = v == null ? null : v / 100),
            ),
          ]);
    return PCard(
      title: t('Çark zarfı', 'Impeller envelope'),
      trailing: d.envLo != null || d.envHi != null
          ? TextButton(
              onPressed: _canEdit ? () => _ch(() => d.envLo = d.envHi = null) : null,
              child: Text(t('Temizle', 'Clear')),
            )
          : null,
      children: [
        Text(
            t('Gövdeye takılabilen en küçük ve en büyük çark çapı. Grafikte iki eğri arası gölgelenir; verim verisi varsa eş-verim çizgileri çizilir.',
                'Smallest and largest impeller that fit the casing. The area between the two curves is shaded on the chart; with efficiency data, iso-efficiency lines are drawn.'),
            style: TextStyle(color: cs.onSurfaceVariant)),
        gap12,
        fields,
        if (bad) ...[
          gap12,
          NoticeList([
            (t('En küçük çap en büyük çaptan küçük olmalı.', 'The minimum diameter must be smaller than the maximum.'), false)
          ]),
        ],
        if (c.envelope != null && c.family == null && c.curve?.bepQ == null) ...[
          gap12,
          NoticeList([
            (t('Eş-verim çizgileri için eğri tablosuna verim değerleri girin.',
                'Enter efficiency values in the curve table to draw iso-efficiency lines.'), null)
          ]),
        ],
        if (c.isoLines.isNotEmpty) ...[
          gap12,
          Text(
              c.isoBasis == 'measured'
                  ? t('Eş-verim çizgileri ölçülmüş çap eğrilerinden ve aralarındaki ara değerlerden çizilir.',
                      'Iso-efficiency lines are drawn from the curves measured at each diameter and interpolation between them.')
                  : c.isoBasis == 'diameter' && d.etaTrim > 0
                      ? t('Eş-verim çizgileri benzeşim yasalarıyla bu eğriden türetilir (girilen kırpma verim kaybı dahil).',
                          'Iso-efficiency lines are derived from this curve with the affinity laws (including the entered trim efficiency loss).')
                      : t('Eş-verim çizgileri benzeşim yasalarıyla bu eğriden türetilir (kırpmadaki verim düşüşü hesaba katılmaz).',
                          'Iso-efficiency lines are derived from this curve with the affinity laws (efficiency loss from trimming is not included).'),
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
        ],
      ],
    );
  }

  // ---- 6. Seri / paralel ----

  _Step _combo(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final cs = Theme.of(context).colorScheme;
    if (d.kind != 'curve' || c.state == null) {
      return _Step(t('Seri / paralel', 'Series / parallel'), Icons.call_split, [
        NoticeList([
          (t('Seri/paralel çalışma için önce pompa eğrisi girin.', 'Enter a pump curve first for series/parallel operation.'), null)
        ])
      ], const []);
    }
    final inputs = <Widget>[
      PCard(title: t('Düzen', 'Arrangement'), children: [
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'single', label: Text(t('Tek', 'Single'))),
            ButtonSegment(value: 'parallel', label: Text(t('Paralel', 'Parallel'))),
            ButtonSegment(value: 'series', label: Text(t('Seri', 'Series'))),
          ],
          selected: {d.combo},
          showSelectedIcon: false,
          onSelectionChanged: _canEdit ? (v) => _ch(() => d.combo = v.first) : null,
        ),
        if (d.combo != 'single') ...[
          gap12,
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _otherOn,
            title: Text(t('Farklı ikinci pompa', 'Different second pump')),
            subtitle: Text(_otherOn
                ? (d.other == null ? t('Pompa seçilmedi', 'No pump chosen') : t(d.other!.nameTr, d.other!.nameEn))
                : t('Kapalı: özdeş pompalar', 'Off: identical pumps')),
            onChanged: _canEdit
                ? (v) => _ch(() {
                      _otherOn = v;
                      if (!v) d.other = null;
                    })
                : null,
          ),
          if (_otherOn)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: _canEdit
                    ? () async {
                        final ch = await openPumpLibrary(context,
                            doc: d, onSave: () => _ch(() {}), canEdit: _canEdit, pickOnly: true);
                        if (ch == null || !mounted) return;
                        _ch(() => d.other = ch.pump);
                      }
                    : null,
                icon: const Icon(Icons.menu_book_outlined),
                label: Text(t('İkinci pompayı seç', 'Choose second pump')),
              ),
            )
          else ...[
            gap12,
            Row(children: [
              Expanded(child: Text(t('Pompa sayısı', 'Number of pumps'), style: const TextStyle(fontWeight: FontWeight.w600))),
              IconButton.outlined(
                tooltip: t('Azalt', 'Fewer'),
                onPressed: _canEdit && d.count > 2 ? () => _ch(() => d.count--) : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 44,
                child: Text('${d.count}',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              IconButton.outlined(
                tooltip: t('Artır', 'More'),
                onPressed: _canEdit && d.count < 6 ? () => _ch(() => d.count++) : null,
                icon: const Icon(Icons.add),
              ),
            ]),
          ],
        ],
      ]),
    ];
    final duty = c.duty, single = c.singleDuty;
    final results = <Widget>[
      _chartCard(t, c, height: 340, step: 5),
      if (d.combo != 'single' && duty != null && duty.ok) ...[
        ResultGrid([
          ResultTile(label: t('Grup debisi', 'Combined flow'), quantity: 'flow', si: duty.q, emphasis: true),
          ResultTile(label: t('Grup basması', 'Combined head'), quantity: 'head', si: duty.h, emphasis: true),
          ResultTile(
              label: t('Toplam mil gücü', 'Total shaft power'),
              quantity: 'power',
              si: c.shares.every((x) => x.idle || x.shaftPowerW != null)
                  ? c.shares.fold<double>(0, (a, x) => a + (x.shaftPowerW ?? 0))
                  : null),
          if (single != null && single.ok)
            ResultTile(
                label: t('Tek pompaya göre debi', 'Flow vs single pump'),
                quantity: 'fraction',
                si: duty.q / single.q,
                helper: t('Tek pompa: ${fmtSi(t, s, 'flow', single.q)}', 'Single pump: ${fmtSi(t, s, 'flow', single.q)}')),
        ]),
        gap12,
        PCard(title: t('Pompa başına', 'Per pump'), children: [
          for (final sh in c.shares)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                SizedBox(width: 28, child: Text('${sh.index + 1}', style: const TextStyle(fontWeight: FontWeight.w800))),
                Expanded(
                  child: Text(
                    sh.idle
                        ? t('Çekvalf kapalı — pompa akış vermiyor', 'Check valve closed — pump delivers no flow')
                        : [
                            fmtSi(t, s, 'flow', sh.q),
                            fmtSi(t, s, 'head', sh.h),
                            if (sh.eta != null) 'η ${t.n(sh.eta! * 100, 1)} %',
                            if (sh.shaftPowerW != null) fmtSi(t, s, 'power', sh.shaftPowerW!),
                          ].join(' · '),
                    style: TextStyle(
                        color: sh.idle ? cs.error : cs.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
              ]),
            ),
        ]),
      ],
      NoticeList([
        if (c.shares.any((x) => x.idle))
          (t('Bir pompa grup basmasına ulaşamıyor ve çekvalfi kapalı kalıyor. Kapama basıncına yakın çalışmak ısınmaya yol açar.',
              'One pump cannot reach the group head and its check valve stays closed. Running near shut-off causes overheating.'), true),
        if (d.combo == 'parallel' && duty != null && duty.ok && single != null && single.ok && duty.q / single.q < 1.3)
          (t('Paralel çalışmada debi artışı küçük: sistem eğrisi dik (sürtünme baskın). Seri çalışma ya da daha büyük boru düşünün.',
              'Small flow gain in parallel: the system curve is steep (friction-dominated). Consider series operation or a larger pipe.'), null),
        ..._dutyNotices(t, c).where((e) => d.combo != 'single'),
      ]),
    ];
    return _Step(t('Seri / paralel', 'Series / parallel'), Icons.call_split, inputs, results, hasChart: true, resultsFirst: true);
  }

  // ---- 7. Enerji ----

  _Step _energy(T t, AppSettings s, PumpCalc c) {
    final d = _doc!;
    final e = c.energy, cc = c.control;
    final inputs = <Widget>[
      PCard(title: t('İşletme', 'Operation'), children: [
        FieldRow([
          NumField(
            key: const ValueKey('p.hours'),
            value: d.hours,
            label: t('Yıllık çalışma', 'Running per year'),
            suffix: t('saat', 'h'),
            min: 0,
            max: 8760,
            digits: 0,
            enabled: _canEdit,
            onChanged: (v) {
              if (v != null) _ch(() => d.hours = v);
            },
          ),
          NumField(
            key: const ValueKey('p.tariff'),
            value: d.tariff,
            label: t('Elektrik birim fiyatı', 'Electricity price'),
            suffix: '${d.currency}/kWh',
            min: 0,
            enabled: _canEdit,
            onChanged: (v) {
              if (v != null) _ch(() => d.tariff = v);
            },
          ),
        ]),
        gap12,
        FieldRow([
          TextFormField(
            key: const ValueKey('p.cur'),
            initialValue: d.currency,
            enabled: _canEdit,
            maxLength: 4,
            decoration: InputDecoration(labelText: t('Para birimi', 'Currency'), counterText: ''),
            onChanged: (v) => _ch(() => d.currency = v.trim().isEmpty ? '₺' : v.trim()),
          ),
          _uf('me2', 'fraction', t('Motor verimi', 'Motor efficiency'), d.motorEff, (v) => d.motorEff = v, max: 1),
        ]),
      ]),
      if (d.kind == 'curve' && d.combo == 'single')
        PCard(title: t('Yük profili (kısma ve hız kontrolü)', 'Load profile (throttling vs speed control)'), children: [
          Text(t('Debi oranı, çalışma noktası debisine göredir.', 'Flow share is relative to the operating-point flow.'),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          gap12,
          PointsEditor(
            key: ValueKey('prof$_gen'),
            enabled: _canEdit,
            cols: [
              PtCol(t('Debi oranı', 'Flow share'), 'fraction', 'pct'),
              PtCol(t('Süre', 'Duration'), 'time', 'h'),
            ],
            rows: _profRows,
            onChanged: (rows) => _ch(() {
              _profRows = rows;
              d.profile = [
                for (final r in rows)
                  if (r[0] != null && r[1] != null && r[0]! > 0) (r[0]!, r[1]! / 3600)
              ];
            }),
          ),
          gap12,
          _uf('vfd', 'fraction', t('Sürücü (VFD) verimi', 'Drive (VFD) efficiency'), d.vfdEff, (v) => d.vfdEff = v, max: 1),
        ]),
    ];
    final results = <Widget>[
      if (e == null)
        NoticeList([
          (t('Enerji için verimi bilinen bir çalışma noktası gerekir.', 'Energy needs an operating point with known efficiency.'), null)
        ])
      else ...[
        ResultGrid([
          ResultTile(label: t('Giriş gücü', 'Input power'), quantity: 'power', si: e.inputPowerW, emphasis: true),
          ResultTile(label: t('Yıllık enerji', 'Annual energy'), quantity: 'energy', si: e.annualKWh * 3.6e6, unit: 'kWh'),
          ResultTile(label: t('Yıllık maliyet', 'Annual cost'), quantity: '', si: e.annualCost, digits: 0, unitText: d.currency),
          ResultTile(
              label: t('Özgül enerji', 'Specific energy'), quantity: '', si: e.specificKWhPerM3, digits: 3, unitText: 'kWh/m³'),
        ]),
        if (cc != null) ...[
          gap12,
          PCard(title: t('Kısma ile hız kontrolü', 'Throttling vs speed control'), children: [
            Row(children: [
              Expanded(flex: 3, child: _th3(t('Debi', 'Flow'))),
              Expanded(flex: 2, child: _th3(t('Kısma', 'Throttle'), right: true)),
              Expanded(flex: 2, child: _th3(t('Hız kont.', 'Speed ctl.'), right: true)),
              Expanded(flex: 2, child: _th3(t('Devir', 'Speed'), right: true)),
            ]),
            const Divider(height: 12),
            for (final sp in cc.steps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(flex: 3, child: _td('${fmtSi(t, s, 'flow', sp.step.q)} · ${t.n(sp.step.hours, 0)} h')),
                  Expanded(flex: 2, child: _td(sp.throttleInputW == null ? '–' : fmtSi(t, s, 'power', sp.throttleInputW!), right: true)),
                  Expanded(flex: 2, child: _td(sp.vfdInputW == null ? '–' : fmtSi(t, s, 'power', sp.vfdInputW!), right: true)),
                  Expanded(
                      flex: 2,
                      child: _td(sp.vfdSpeedRatio == null ? '–' : '${t.n(sp.vfdSpeedRatio! * 100, 0)} %', right: true)),
                ]),
              ),
          ]),
          ResultGrid([
            ResultTile(label: t('Kısma ile', 'Throttling'), quantity: 'energy', si: cc.throttleKWh * 3.6e6, unit: 'kWh'),
            ResultTile(label: t('Hız kontrolü ile', 'Speed control'), quantity: 'energy', si: cc.vfdKWh * 3.6e6, unit: 'kWh'),
            ResultTile(
                label: t('Yıllık tasarruf', 'Annual saving'),
                quantity: '',
                si: cc.savingCost,
                digits: 0,
                unitText: d.currency,
                level: cc.savingKWh > 0 ? ResultLevel.good : ResultLevel.normal,
                helper: '${t.n(cc.savingKWh, 0)} kWh'),
          ]),
        ],
      ],
    ];
    return _Step(t('Enerji', 'Energy'), Icons.bolt_outlined, inputs, results);
  }

  Widget _th3(String s, {bool right = false}) => Text(s,
      textAlign: right ? TextAlign.right : TextAlign.left,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurfaceVariant));

  Widget _td(String s, {bool right = false}) => Text(s,
      textAlign: right ? TextAlign.right : TextAlign.left,
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]));
}

/// Bir adımın girişleri ve sonuçları.
class _Step {
  _Step(this.label, this.icon, this.inputs, this.results, {this.hasChart = false, this.resultsFirst = false});

  /// Telefonda sonuçlar (grafik) girişlerden önce.
  final bool resultsFirst;
  final String label;
  final IconData icon;
  final List<Widget> inputs, results;

  /// Sonuçlar kendi grafiğini içeriyor.
  final bool hasChart;
}

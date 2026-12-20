/// "Veritabanları / Databases" aracı: akışkanlar, boru malzemeleri/ölçüleri,
/// bağlantı elemanı K değerleri, vana Cv/Kv ve pürüzlülük başvurusu; kullanıcı
/// kayıtları (ekle/düzenle/sil), JSON dışa/içe aktarma ve CSV dışa/içe aktarma
/// (akışkan, boru, bağlantı elemanı; sütunlar `lib/data/db/user_csv.dart` başında belgeli).
library;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/db/db.dart';
import '../data/db/user_csv.dart';
import 'common.dart';
import 'db_pickers.dart';
import 'export.dart';

class DbPage extends StatefulWidget {
  const DbPage({super.key});

  @override
  State<DbPage> createState() => _DbPageState();
}

class _DbPageState extends State<DbPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);

  @override
  void initState() {
    super.initState();
    UserDb.instance.load();
    UserDb.instance.addListener(_changed);
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_changed);
    _tabs.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _export() async {
    final t = T.of(context);
    final u = UserDb.instance;
    if (u.isEmpty) {
      _snack(t('Dışa aktarılacak kullanıcı kaydı yok.', 'No user records to export.'));
      return;
    }
    await saveText(context, 'walc-veritabani.json', u.exportJson(),
        mime: 'application/json;charset=utf-8');
  }

  Future<void> _copyJson() async {
    final t = T.of(context);
    final u = UserDb.instance;
    if (u.isEmpty) {
      _snack(t('Kopyalanacak kullanıcı kaydı yok.', 'No user records to copy.'));
      return;
    }
    await copyText(context, u.exportJson());
  }

  Future<void> _import() async {
    final t = T.of(context);
    final ctl = TextEditingController();
    String? error;
    bool replace = false;
    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        return AlertDialog(
          title: Text(t('JSON içe aktar', 'Import JSON')),
          content: SizedBox(
            width: 480,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                  t('Dışa aktarılmış JSON metnini yapıştırın. Aynı kimlikli kayıtların üzerine yazılır.',
                      'Paste exported JSON text. Records with the same id are overwritten.'),
                  style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              TextField(
                controller: ctl,
                maxLines: 8,
                minLines: 5,
                autofocus: true,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: InputDecoration(
                    hintText: '{ "v": 1, "fluids": [ … ] }', errorText: error),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('Mevcut kullanıcı kayıtlarını sil', 'Replace existing user records')),
                value: replace,
                onChanged: (v) => setS(() => replace = v),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false), child: Text(t('İptal', 'Cancel'))),
            FilledButton(
              onPressed: () async {
                try {
                  final r = await UserDb.instance.importJson(ctl.text, replace: replace);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx, true);
                  _snack(t(
                      'İçe aktarıldı: ${r.fluids} akışkan, ${r.materials} malzeme, ${r.fittings} eleman'
                          '${r.items > 0 ? ', ${r.items} diğer kayıt' : ''}'
                          '${r.skipped > 0 ? ' · ${r.skipped} geçersiz kayıt atlandı' : ''}',
                      'Imported: ${r.fluids} fluids, ${r.materials} materials, ${r.fittings} fittings'
                          '${r.items > 0 ? ', ${r.items} other' : ''}'
                          '${r.skipped > 0 ? ' · ${r.skipped} invalid skipped' : ''}'));
                } on FormatException {
                  setS(() => error = t('Geçerli bir JSON değil.', 'Not valid JSON.'));
                }
              },
              child: Text(t('İçe aktar', 'Import')),
            ),
          ],
        );
      }),
    );
    ctl.dispose();
    if (done == true && mounted) setState(() {});
  }

  CsvKind? get _csvKind => switch (_tabs.index) {
        0 => CsvKind.fluids,
        1 => CsvKind.pipes,
        2 => CsvKind.fittings,
        _ => null,
      };

  static String _csvTabName(T t, CsvKind k) => switch (k) {
        CsvKind.fluids => t('Akışkanlar', 'Fluids'),
        CsvKind.pipes => t('Borular', 'Pipes'),
        CsvKind.fittings => t('Bağlantı elemanları', 'Fittings'),
      };

  Future<void> _csvExport(CsvKind k) async {
    final t = T.of(context);
    final u = UserDb.instance;
    if (!u.loaded) await u.load();
    if (!mounted) return;
    final sep = csvSeparator(t);
    final comma = t.isTr;
    final String text;
    switch (k) {
      case CsvKind.fluids:
        if (u.fluids.isEmpty) return _noneToExport(t);
        text = fluidsToCsv(u.fluids, sep: sep, decimalComma: comma);
      case CsvKind.pipes:
        if (u.materials.isEmpty) return _noneToExport(t);
        text = pipesToCsv(u.materials, u.sizesOf, sep: sep, decimalComma: comma);
      case CsvKind.fittings:
        if (u.fittings.isEmpty) return _noneToExport(t);
        text = fittingsToCsv(u.fittings, sep: sep, decimalComma: comma);
    }
    await saveText(context, 'walc-${k.name}.csv', text);
  }

  void _noneToExport(T t) => _snack(t(
      'Dışa aktarılacak kullanıcı kaydı yok. Şablonu indirip doldurabilirsiniz.',
      'No user records to export. You can download the template and fill it in.'));

  Future<void> _csvTemplate(CsvKind k) async {
    final t = T.of(context);
    await saveText(context, 'walc-${k.name}-template.csv',
        csvTemplate(k, sep: csvSeparator(t), decimalComma: t.isTr));
  }

  Future<void> _csvImport(CsvKind k) async {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final go = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('CSV içe aktar: ${_csvTabName(t, k)}', 'Import CSV: ${_csvTabName(t, k)}')),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(csvFormatHelp(t, k)),
              const SizedBox(height: 12),
              Text(t('Sütunlar', 'Columns'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              SelectableText(csvHeaders(k).join('; '),
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: cs.onSurfaceVariant)),
              if (csvOptionalHeaders(k).isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                    '${t('İsteğe bağlı sütun', 'Optional column')}: ${csvOptionalHeaders(k).join(', ')}',
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('İptal', 'Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'template'),
              child: Text(t('Şablonu indir', 'Download template'))),
          FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, 'pick'),
              icon: const Icon(Icons.folder_open),
              label: Text(t('Dosya seç…', 'Choose file…'))),
        ],
      ),
    );
    if (!mounted || go == null) return;
    if (go == 'template') {
      await _csvTemplate(k);
      return;
    }
    try {
      final f = await FilePicker.pickFile(type: FileType.any);
      if (f == null || !mounted) return;
      final text = decodeCsvBytes(await f.readAsBytes());
      if (!mounted) return;
      await showCsvImportReview(context, k, text);
    } catch (e) {
      _snack(t('Dosya okunamadı: $e', 'Could not read the file: $e'));
    }
  }

  void _snack(String m) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final tabs = [
      (Icons.water_drop_outlined, t('Akışkanlar', 'Fluids')),
      (Icons.horizontal_rule, t('Borular', 'Pipes')),
      (Icons.settings_input_component_outlined, t('Bağlantı elemanları', 'Fittings')),
      (Icons.tune, t('Vana & pürüzlülük', 'Valves & roughness')),
    ];
    final body = switch (_tabs.index) {
      0 => const _FluidsTab(),
      1 => const _PipesTab(),
      2 => const _FittingsTab(),
      _ => const _ValvesTab(),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(t('Veritabanları', 'Databases'), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<String>(
            tooltip: t('Kullanıcı kayıtları', 'User records'),
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              switch (v) {
                case 'export':
                  _export();
                case 'copy':
                  _copyJson();
                case 'import':
                  _import();
                case 'csv_export':
                  if (_csvKind != null) _csvExport(_csvKind!);
                case 'csv_import':
                  if (_csvKind != null) _csvImport(_csvKind!);
                case 'csv_template':
                  if (_csvKind != null) _csvTemplate(_csvKind!);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: 'export',
                  height: 48,
                  child: Text(t('JSON olarak dışa aktar', 'Export as JSON'))),
              PopupMenuItem(
                  value: 'copy', height: 48, child: Text(t('JSON\'u kopyala', 'Copy JSON'))),
              PopupMenuItem(
                  value: 'import', height: 48, child: Text(t('JSON içe aktar…', 'Import JSON…'))),
              const PopupMenuDivider(),
              PopupMenuItem(
                  value: 'csv_export',
                  height: 48,
                  enabled: _csvKind != null,
                  child: Text(_csvKind == null
                      ? t('CSV (Akışkan/Boru/Eleman sekmesinde)', 'CSV (on Fluids/Pipes/Fittings tab)')
                      : t('CSV dışa aktar: ${_csvTabName(t, _csvKind!)}',
                          'Export CSV: ${_csvTabName(t, _csvKind!)}'))),
              PopupMenuItem(
                  value: 'csv_import',
                  height: 48,
                  enabled: _csvKind != null,
                  child: Text(t('CSV içe aktar…', 'Import CSV…'))),
              PopupMenuItem(
                  value: 'csv_template',
                  height: 48,
                  enabled: _csvKind != null,
                  child: Text(t('CSV şablonunu indir', 'Download CSV template'))),
            ],
          ),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            for (final x in tabs) Tab(height: 48, icon: Icon(x.$1, size: 20), text: x.$2)
          ],
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1400), child: body),
        ),
      ),
    );
  }
}

// ====================================================================
// CSV içe aktarma
// ====================================================================

/// CSV biçimi için kısa açıklama (ayrıntılı sütun belgesi `user_csv.dart` başında).
String csvFormatHelp(T t, CsvKind k) {
  final common = t(
      'İlk satır başlıktır. Ayırıcı ; , ya da sekme olabilir; ondalık nokta ya da virgül. '
      'Ayırıcı virgülse ondalık virgüllü sayılar tırnak içinde olmalı ve her satır başlık kadar hücre içermeli. '
      'Geçersiz hücre içeren kayıt bütünüyle atlanır ve nedeni satır numarasıyla gösterilir.',
      'The first row is the header. The separator can be ; , or TAB; decimals can use a dot or a comma. '
      'With a comma separator, numbers with a decimal comma must be quoted and every row must have as many cells as the header. '
      'A record with an invalid cell is skipped as a whole and the reason is shown with its line number.');
  final extra = switch (k) {
    CsvKind.fluids => t(
        'Her satır bir sıcaklık noktasıdır; aynı id (ya da aynı ad) satırları tek akışkan olur. '
            'Yoğunluk kg/m³, viskozite mPa·s (cP), buhar basıncı kPa (mutlak).',
        'Each row is one temperature point; rows with the same id (or name) form one fluid. '
            'Density kg/m³, viscosity mPa·s (cP), vapour pressure kPa (absolute).'),
    CsvKind.pipes => t(
        'Her satır bir ölçüdür; malzeme alanları her satırda tekrarlanır. Pürüzlülük ve çaplar mm. '
            'İç çap yoksa dış çap − 2 × et kalınlığı kullanılır. Aynı adlı birden çok malzeme '
            '(farklı çizelge) varsa her satırda çizelgeyi ya da material_id\'yi doldurun.',
        'Each row is one size; repeat the material fields on every row. Roughness and diameters in mm. '
            'If the inner diameter is missing, outer diameter − 2 × wall is used. If several materials '
            'share a name (different schedules), fill in schedule or material_id on every row.'),
    CsvKind.fittings => t(
        'Her satır bir elemandır. Yöntem K (sabit), 2K ya da 3K olabilir; K değerleri ≥ 0.',
        'Each row is one fitting. Method is K (constant), 2K or 3K; K values must be ≥ 0.'),
  };
  return '$extra\n\n$common';
}

/// CSV metnini ayrıştırır, sonucu (kabul/ret/uyarı + satır numaraları) gösterir ve
/// onaylanırsa geçerli kayıtları kullanıcı veritabanına yazar. İçe aktarıldıysa true.
/// Dosya seçimi çağıran tarafta yapılır; bu işlev metni alır (testlerde doğrudan çağrılır).
Future<bool> showCsvImportReview(BuildContext context, CsvKind kind, String text) async {
  final u = UserDb.instance;
  if (!u.loaded) await u.load();
  if (!context.mounted) return false;
  final t = T.of(context);
  final CsvParse<Object> parsed = switch (kind) {
    CsvKind.fluids => _widen(parseFluidsCsv(text, existing: u.fluids)),
    CsvKind.pipes => _widen(parsePipesCsv(text, existing: u.materials)),
    CsvKind.fittings => _widen(parseFittingsCsv(text, existing: u.fittings)),
  };
  final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => _CsvReviewDialog(kind: kind, parsed: parsed),
      ) ??
      false;
  if (!ok || !context.mounted) return false;
  switch (kind) {
    case CsvKind.fluids:
      await u.upsertFluids(parsed.records.cast<FluidRec>());
    case CsvKind.pipes:
      await u.upsertMaterials(parsed.records.cast<CsvPipe>());
    case CsvKind.fittings:
      await u.upsertFittings(parsed.records.cast<FittingRec>());
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(t(
              'CSV içe aktarıldı: ${parsed.records.length} kayıt'
                  '${parsed.rejected.isEmpty ? '' : ' · ${parsed.rejected.length} reddedildi'}',
              'CSV imported: ${parsed.records.length} record(s)'
                  '${parsed.rejected.isEmpty ? '' : ' · ${parsed.rejected.length} rejected'}'))));
  }
  return true;
}

CsvParse<Object> _widen<R extends Object>(CsvParse<R> p) =>
    CsvParse<Object>(List<Object>.of(p.records), p.issues, p.rejected, p.rows);

class _CsvReviewDialog extends StatelessWidget {
  const _CsvReviewDialog({required this.kind, required this.parsed});
  final CsvKind kind;
  final CsvParse<Object> parsed;

  static const _maxShown = 200;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final n = parsed.records.length;
    final rej = parsed.rejected.length;
    final warns = parsed.warnings.length;
    final issues = parsed.issues;
    final maxH = (MediaQuery.sizeOf(context).height * 0.42).clamp(160.0, 360.0);
    final report = issues.map((i) => i.describe(t.isTr)).join('\n');
    return AlertDialog(
      title: Text(t('CSV içe aktarma özeti', 'CSV import summary')),
      content: SizedBox(
        width: 560,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              t('${parsed.rows} satır okundu · $n kayıt alınabilir · $rej reddedildi · $warns uyarı',
                  '${parsed.rows} row(s) read · $n record(s) can be imported · $rej rejected · $warns warning(s)'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          if (n == 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(t('Alınabilecek geçerli kayıt yok.', 'There are no valid records to import.'),
                  style: TextStyle(color: cs.error)),
            ),
          if (rej > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  t('Reddedilenler: ${parsed.rejected.take(12).join(', ')}${rej > 12 ? ' …' : ''}',
                      'Rejected: ${parsed.rejected.take(12).join(', ')}${rej > 12 ? ' …' : ''}'),
                  style: TextStyle(color: cs.error, fontSize: 13)),
            ),
          if (issues.isNotEmpty) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: issues.length > _maxShown ? _maxShown + 1 : issues.length,
                itemBuilder: (ctx, i) {
                  if (i == _maxShown) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(t('… ve ${issues.length - _maxShown} sorun daha (raporu kopyalayın)',
                          '… and ${issues.length - _maxShown} more (copy the report)')),
                    );
                  }
                  final it = issues[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(it.error ? Icons.error_outline : Icons.warning_amber,
                          size: 18, color: it.error ? cs.error : cs.tertiary),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(it.describe(t.isTr), style: const TextStyle(fontSize: 13))),
                    ]),
                  );
                },
              ),
            ),
          ],
        ]),
      ),
      actions: [
        if (issues.isNotEmpty)
          TextButton(
              onPressed: () => copyText(context, report,
                  message: t('Rapor kopyalandı', 'Report copied')),
              child: Text(t('Raporu kopyala', 'Copy report'))),
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('İptal', 'Cancel'))),
        FilledButton(
          onPressed: n == 0 ? null : () => Navigator.pop(context, true),
          child: Text(n == 0
              ? t('İçe aktar', 'Import')
              : rej > 0
                  ? t('Geçerli $n kaydı al', 'Import the $n valid')
                  : t('$n kaydı içe aktar', 'Import $n record(s)')),
        ),
      ],
    );
  }
}

// ====================================================================
// Ortak bileşenler
// ====================================================================

/// Anahtar-değer satırı.
class _KV extends StatelessWidget {
  const _KV(this.k, this.v);
  final String k;
  final String v;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: '$k: $v',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 4, child: Text(k, style: TextStyle(color: cs.onSurfaceVariant))),
          Expanded(
              flex: 5,
              child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
        ]),
      ),
    );
  }
}

/// Liste + ayrıntı düzeni: geniş ekranda yan yana, dar ekranda ayrıntı pencere/alt sayfa.
class _MasterDetail extends StatelessWidget {
  const _MasterDetail({required this.master, required this.detail, required this.hasSelection});
  final Widget master;
  final Widget? detail;
  final bool hasSelection;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 1100) {
        return Row(children: [
          SizedBox(width: 440, child: master),
          VerticalDivider(width: 1, color: cs.outlineVariant),
          Expanded(
              child: detail ??
                  DbEmpty(T.of(context)('Ayrıntı için bir kayıt seçin.', 'Select a record for details.'),
                      icon: Icons.touch_app_outlined)),
        ]);
      }
      return master;
    });
  }
}

bool _isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 1100;

Future<bool> _confirmDelete(BuildContext context, String name) async {
  final t = T.of(context);
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t('Kaydı sil?', 'Delete record?')),
      content: Text(t('"$name" silinecek. Bu işlem geri alınamaz.',
          '"$name" will be deleted. This cannot be undone.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('İptal', 'Cancel'))),
        FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('Sil', 'Delete'))),
      ],
    ),
  );
  return r == true;
}

/// Ayrıntıyı geniş ekranda sağ bölmede, dar ekranda pencerede gösteren sarmalayıcı.
Widget _detailFrame(BuildContext context,
    {required String title, String? subtitle, required Widget child, bool inSheet = false}) {
  if (!inSheet) {
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      if (subtitle != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(subtitle,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      const SizedBox(height: 12),
      child,
    ]);
  }
  return DbFrame(
    title: title,
    subtitle: subtitle,
    child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [child]),
  );
}

Widget _actionRow(BuildContext context,
    {VoidCallback? onEdit, VoidCallback? onDelete, List<Widget> extra = const []}) {
  final t = T.of(context);
  return Wrap(spacing: 8, runSpacing: 8, children: [
    ...extra,
    if (onEdit != null)
      OutlinedButton.icon(
          onPressed: onEdit, icon: const Icon(Icons.edit_outlined), label: Text(t('Düzenle', 'Edit'))),
    if (onDelete != null)
      OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline),
          label: Text(t('Sil', 'Delete'))),
  ]);
}

/// Ayrıntı içeriği güncellemek için küçük yardımcı: kayıt kimliğinden yeniden okur.
Widget _tableOf(BuildContext context, List<String> head, List<List<String>> rows) {
  final cs = Theme.of(context).colorScheme;
  return SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 320),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder(horizontalInside: BorderSide(color: cs.outlineVariant)),
        children: [
          TableRow(
              decoration: BoxDecoration(color: cs.surfaceContainerHighest),
              children: [
                for (final h in head)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    child: Text(h, style: const TextStyle(fontWeight: FontWeight.w700)),
                  )
              ]),
          for (final r in rows)
            TableRow(children: [
              for (final c in r)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  child: Text(c),
                )
            ]),
        ],
      ),
    ),
  );
}

// ====================================================================
// Akışkanlar
// ====================================================================

class _FluidsTab extends StatefulWidget {
  const _FluidsTab();
  @override
  State<_FluidsTab> createState() => _FluidsTabState();
}

class _FluidsTabState extends State<_FluidsTab> {
  final _q = TextEditingController();
  String? _group;
  String? _sel;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final r = await showFluidForm(context);
    if (r != null && mounted) setState(() => _sel = r.id);
  }

  void _open(FluidRec f) {
    setState(() => _sel = f.id);
    if (!_isWide(context)) {
      showDbSheet<void>(
          context: context, builder: (ctx) => _FluidDetail(id: f.id, inSheet: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final list = (_group == 'user'
        ? [for (final f in Db.fluids(query: _q.text)) if (f.user) f]
        : Db.fluids(query: _q.text, group: _group))
      ..sort((a, b) {
        if (a.user != b.user) return a.user ? -1 : 1;
        return dbFold(a.name(t.isTr)).compareTo(dbFold(b.name(t.isTr)));
      });
    final master = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: DbSearchField(controller: _q, onChanged: (_) => setState(() {})),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: DbChips(
            groups: [...Db.fluidGroups, 'user'],
            selected: _group,
            label: (g) => fluidGroupLabel(t, g),
            onPick: (g) => setState(() => _group = g)),
      ),
      Expanded(
        child: list.isEmpty
            ? DbEmpty(t('Sonuç yok.', 'No results.'))
            : ListView.builder(
                itemCount: list.length + 1,
                itemBuilder: (ctx, i) {
                  if (i == list.length) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: OutlinedButton.icon(
                          onPressed: _add,
                          icon: const Icon(Icons.add),
                          label: Text(t('Özel akışkan ekle', 'Add custom fluid'))),
                    );
                  }
                  final f = list[i];
                  return ListTile(
                    minTileHeight: 60,
                    selected: _isWide(context) && f.id == _sel,
                    selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.5),
                    title: Text(f.name(t.isTr),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    subtitle: Text(fluidLine(t, f), style: const TextStyle(fontSize: 13)),
                    trailing: f.user ? DbBadge(t('Kullanıcı', 'User'), icon: Icons.person) : null,
                    onTap: () => _open(f),
                  );
                }),
      ),
    ]);
    final sel = _sel == null ? null : Db.fluidById(_sel!);
    return _MasterDetail(
      master: master,
      hasSelection: sel != null,
      detail: sel == null ? null : _FluidDetail(key: ValueKey(sel.id), id: sel.id),
    );
  }
}

class _FluidDetail extends StatefulWidget {
  const _FluidDetail({super.key, required this.id, this.inSheet = false});
  final String id;
  final bool inSheet;
  @override
  State<_FluidDetail> createState() => _FluidDetailState();
}

class _FluidDetailState extends State<_FluidDetail> {
  final _temp = TextEditingController();
  bool _init = false;

  @override
  void dispose() {
    _temp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final f = Db.fluidById(widget.id);
    if (f == null) {
      return DbEmpty(t('Kayıt bulunamadı.', 'Record not found.'));
    }
    if (!_init) {
      _temp.text = t.trim(f.tempC, 1);
      _init = true;
    }
    final v = parseNum(_temp.text);
    final e = v == null ? f : f.at(v);
    final out = v != null && (v < f.tMinC || v > f.tMaxC);
    final pts = f.isWater
        ? [for (final x in const [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]) f.at(x.toDouble())]
        : [for (final p in f.points) f.at(p.tempC)];
    return _detailFrame(context,
        inSheet: widget.inSheet,
        title: f.name(t.isTr),
        subtitle: [
          fluidGroupLabel(t, f.user ? 'user' : f.group),
          if (f.formula != null) f.formula!,
        ].join(' · '),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (f.confidence == 'low')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DbBadge(t('Doğrulanmamış veri', 'Unverified data'),
                  warn: true, icon: Icons.warning_amber),
            ),
          if (f.hasSeries)
            Row(children: [
              SizedBox(
                  width: 150,
                  child: DbNumField(_temp, t('Sıcaklık', 'Temperature'),
                      suffix: '°C',
                      onChanged: (_) => setState(() {}),
                      error: v == null ? t('Sayı girin', 'Enter a number') : null)),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(
                      '${t('Aralık', 'Range')}: ${t.trim(f.tMinC, 0)}…${t.trim(f.tMaxC, 0)} °C'
                      '${out ? '\n${t('Aralık dışı: uç değer', 'Out of range: end value used')}' : ''}',
                      style: TextStyle(
                          color: out
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.onSurfaceVariant))),
            ]),
          const SizedBox(height: 8),
          _KV(t('Sıcaklık', 'Temperature'), '${t.trim(e.tempC, 1)} °C'),
          _KV(t('Yoğunluk ρ', 'Density ρ'), '${dbNum(t, e.rho, 1)} kg/m³'),
          _KV(t('Dinamik viskozite μ', 'Dynamic viscosity μ'), '${dbNum(t, e.mu * 1e3, 3)} mPa·s'),
          _KV(t('Kinematik viskozite ν', 'Kinematic viscosity ν'), '${dbNum(t, e.nu * 1e6, 3)} mm²/s'),
          _KV(t('Buhar basıncı (mutlak)', 'Vapour pressure (abs)'),
              e.pvPa == null ? '–' : '${dbNum(t, e.pvPa! / 1000, 3)} kPa'),
          if (f.hasSeries && pts.length > 1) ...[
            const SizedBox(height: 16),
            Text(t('Sıcaklık tablosu', 'Temperature table'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            _tableOf(context, [
              '°C',
              'ρ kg/m³',
              'μ mPa·s',
              'pv kPa',
            ], [
              for (final p in pts)
                [
                  t.trim(p.tempC, 1),
                  dbNum(t, p.rho, 1),
                  dbNum(t, p.mu * 1e3, 3),
                  p.pvPa == null ? '–' : dbNum(t, p.pvPa! / 1000, 3),
                ]
            ]),
          ],
          const SizedBox(height: 16),
          _actionRow(context, extra: [
            OutlinedButton.icon(
                onPressed: () => copyText(context,
                    '${f.name(t.isTr)}: T=${t.trim(e.tempC, 1)} °C, ρ=${dbNum(t, e.rho, 2)} kg/m³, μ=${dbNum(t, e.mu, 6)} Pa·s'),
                icon: const Icon(Icons.copy),
                label: Text(t('Değerleri kopyala', 'Copy values'))),
          ],
              onEdit: f.user
                  ? () async {
                      await showFluidForm(context, edit: f);
                      if (mounted) setState(() => _init = false);
                    }
                  : null,
              onDelete: f.user
                  ? () async {
                      if (await _confirmDelete(context, f.name(t.isTr))) {
                        await UserDb.instance.deleteFluid(f.id);
                        if (context.mounted && widget.inSheet) Navigator.pop(context);
                      }
                    }
                  : null),
        ]));
  }
}

// ====================================================================
// Borular
// ====================================================================

class _PipesTab extends StatefulWidget {
  const _PipesTab();
  @override
  State<_PipesTab> createState() => _PipesTabState();
}

class _PipesTabState extends State<_PipesTab> {
  final _q = TextEditingController();
  String? _group;
  String? _sel;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final r = await showMaterialForm(context);
    if (r != null && mounted) setState(() => _sel = r.id);
  }

  void _open(PipeMaterial m) {
    setState(() => _sel = m.id);
    if (!_isWide(context)) {
      showDbSheet<void>(
          context: context, builder: (ctx) => _PipeDetail(id: m.id, inSheet: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final list = (_group == 'user'
        ? [for (final m in Db.materials(query: _q.text)) if (m.user) m]
        : Db.materials(query: _q.text, group: _group, sizedOnly: true))
      ..sort((a, b) {
        if (a.user != b.user) return a.user ? -1 : 1;
        final ga = Db.materialGroups.indexOf(a.group), gb = Db.materialGroups.indexOf(b.group);
        if (ga != gb) return ga.compareTo(gb);
        return naturalCompare(a.name(t.isTr), b.name(t.isTr));
      });
    final master = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: DbSearchField(controller: _q, onChanged: (_) => setState(() {})),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: DbChips(
            groups: [...Db.materialGroups, 'user'],
            selected: _group,
            label: (g) => g == 'user' ? t('Kullanıcı', 'User') : materialGroupLabel(t, g),
            onPick: (g) => setState(() => _group = g)),
      ),
      Expanded(
        child: list.isEmpty
            ? DbEmpty(t('Sonuç yok.', 'No results.'))
            : ListView.builder(
                itemCount: list.length + 1,
                itemBuilder: (ctx, i) {
                  if (i == list.length) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: OutlinedButton.icon(
                          onPressed: _add,
                          icon: const Icon(Icons.add),
                          label: Text(t('Özel malzeme ekle', 'Add custom material'))),
                    );
                  }
                  final m = list[i];
                  return ListTile(
                    minTileHeight: 60,
                    selected: _isWide(context) && m.id == _sel,
                    selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.5),
                    title: Text(m.name(t.isTr),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    subtitle: Text(materialLine(t, m), style: const TextStyle(fontSize: 13)),
                    trailing: m.user
                        ? DbBadge(t('Kullanıcı', 'User'), icon: Icons.person)
                        : (m.confidence == 'low'
                            ? DbBadge(t('Doğrulanmadı', 'Unverified'),
                                warn: true, icon: Icons.warning_amber)
                            : null),
                    onTap: () => _open(m),
                  );
                }),
      ),
    ]);
    final sel = _sel == null ? null : Db.materialById(_sel!);
    return _MasterDetail(
      master: master,
      hasSelection: sel != null,
      detail: sel == null ? null : _PipeDetail(key: ValueKey(sel.id), id: sel.id),
    );
  }
}

class _PipeDetail extends StatefulWidget {
  const _PipeDetail({super.key, required this.id, this.inSheet = false});
  final String id;
  final bool inSheet;
  @override
  State<_PipeDetail> createState() => _PipeDetailState();
}

class _PipeDetailState extends State<_PipeDetail> {
  @override
  void initState() {
    super.initState();
    UserDb.instance.addListener(_c);
  }

  @override
  void dispose() {
    UserDb.instance.removeListener(_c);
    super.dispose();
  }

  void _c() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final m = Db.materialById(widget.id);
    if (m == null) return DbEmpty(t('Kayıt bulunamadı.', 'Record not found.'));
    final sizes = [...Db.sizes(m.id)]..sort((a, b) => a.idMm.compareTo(b.idMm));
    return _detailFrame(context,
        inSheet: widget.inSheet,
        title: m.name(t.isTr),
        subtitle: [materialGroupLabel(t, m.group), if (m.standard != null) m.standard!].join(' · '),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (m.confidence == 'low')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DbBadge(t('Doğrulanmamış veri', 'Unverified data'),
                  warn: true, icon: Icons.warning_amber),
            ),
          if (m.schedule.isNotEmpty) _KV(t('Çizelge / sınıf', 'Schedule / class'), m.schedule),
          _KV(t('İç pürüzlülük ε', 'Inner roughness ε'), '${dbNum(t, m.roughMm, 4)} mm'),
          _KV(t('Ölçü sayısı', 'Number of sizes'), '${sizes.length}'),
          const SizedBox(height: 12),
          if (sizes.isEmpty)
            DbEmpty(t('Bu malzemede ölçü yok.', 'This material has no sizes.'),
                icon: Icons.straighten)
          else
            _tableOf(context, [
              t('Ölçü', 'Size'),
              t('İç ø mm', 'ID mm'),
              t('Dış ø mm', 'OD mm'),
              t('Et mm', 'Wall mm'),
              'kg/m',
            ], [
              for (final s in sizes)
                [
                  s.label,
                  dbNum(t, s.idMm, 2),
                  s.odMm == null ? '–' : dbNum(t, s.odMm!, 2),
                  s.wallMm == null ? '–' : dbNum(t, s.wallMm!, 2),
                  s.weightKgM == null ? '–' : dbNum(t, s.weightKgM!, 2),
                ]
            ]),
          if (m.user && sizes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(t('Ölçüleri yönet', 'Manage sizes'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final s in sizes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: 48,
                title: Text(s.label),
                subtitle: Text(sizeLine(t, s)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      tooltip: t('Ölçüyü düzenle', 'Edit size'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => showSizeForm(context, m, edit: s)),
                  IconButton(
                      tooltip: t('Ölçüyü sil', 'Delete size'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await UserDb.instance.upsertMaterial(
                            m, [for (final z in sizes) if (z.nominal != s.nominal) z]);
                      }),
                ]),
              ),
          ],
          const SizedBox(height: 16),
          _actionRow(context,
              extra: [
                if (m.user)
                  OutlinedButton.icon(
                      onPressed: () => showSizeForm(context, m),
                      icon: const Icon(Icons.add),
                      label: Text(t('Ölçü ekle', 'Add size'))),
              ],
              onEdit: m.user ? () => showMaterialForm(context, edit: m) : null,
              onDelete: m.user
                  ? () async {
                      if (await _confirmDelete(context, m.name(t.isTr))) {
                        await UserDb.instance.deleteMaterial(m.id);
                        if (context.mounted && widget.inSheet) Navigator.pop(context);
                      }
                    }
                  : null),
        ]));
  }
}

// ====================================================================
// Bağlantı elemanları
// ====================================================================

class _FittingsTab extends StatefulWidget {
  const _FittingsTab();
  @override
  State<_FittingsTab> createState() => _FittingsTabState();
}

class _FittingsTabState extends State<_FittingsTab> {
  final _q = TextEditingController();
  String? _group;
  String? _method;
  String? _sel;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final r = await showFittingForm(context);
    if (r != null && mounted) setState(() => _sel = r.id);
  }

  void _open(FittingRec f) {
    setState(() => _sel = f.id);
    if (!_isWide(context)) {
      showDbSheet<void>(
          context: context, builder: (ctx) => _FittingDetail(id: f.id, inSheet: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final all = _group == 'user'
        ? [for (final f in Db.fittings(query: _q.text)) if (f.user) f]
        : Db.fittings(group: _group, query: _q.text);
    final list = [
      for (final f in all)
        if (_method == null ||
            (_method == 'std' && const ['K', 'fT', 'Ktab'].contains(f.method)) ||
            (_method == 'ang' && f.needsD2) ||
            f.method == _method)
          f
    ];
    final methods = <(String?, String)>[
      (null, t('Tüm yöntemler', 'All methods')),
      ('std', t('Standart K', 'Standard K')),
      ('2K', 'Hooper 2K'),
      ('3K', 'Darby 3K'),
      ('ang', t('Genişleme/daralma', 'Expansion/contraction')),
    ];
    final master = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: DbSearchField(controller: _q, onChanged: (_) => setState(() {})),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: DbChips(
            groups: [...Db.fittingGroups, 'user'],
            selected: _group,
            label: (g) => g == 'user' ? t('Kullanıcı', 'User') : fittingGroupLabel(t, g),
            onPick: (g) => setState(() => _group = g)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final m in methods)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                    label: Text(m.$2),
                    selected: _method == m.$1,
                    onSelected: (_) => setState(() => _method = m.$1)),
              ),
          ]),
        ),
      ),
      Expanded(
        child: list.isEmpty
            ? DbEmpty(t('Sonuç yok.', 'No results.'))
            : ListView.builder(
                itemCount: list.length + 1,
                itemBuilder: (ctx, i) {
                  if (i == list.length) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: OutlinedButton.icon(
                          onPressed: _add,
                          icon: const Icon(Icons.add),
                          label: Text(t('Özel eleman ekle', 'Add custom fitting'))),
                    );
                  }
                  final f = list[i];
                  return ListTile(
                    minTileHeight: 60,
                    selected: _isWide(context) && f.id == _sel,
                    selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.5),
                    leading: f.user ? FittingGlyph(f) : null,
                    title: Text(f.name(t.isTr),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    subtitle: Text(kLabel(t, f), style: const TextStyle(fontSize: 13)),
                    trailing: f.user
                        ? DbBadge(t('Kullanıcı', 'User'), icon: Icons.person)
                        : (f.confidence == 'low'
                            ? DbBadge(t('Doğrulanmadı', 'Unverified'),
                                warn: true, icon: Icons.warning_amber)
                            : Text(f.methodLabel,
                                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
                    onTap: () => _open(f),
                  );
                }),
      ),
    ]);
    final sel = _sel == null ? null : Db.fittingById(_sel!);
    return _MasterDetail(
      master: master,
      hasSelection: sel != null,
      detail: sel == null ? null : _FittingDetail(key: ValueKey(sel.id), id: sel.id),
    );
  }
}

class _FittingDetail extends StatefulWidget {
  const _FittingDetail({super.key, required this.id, this.inSheet = false});
  final String id;
  final bool inSheet;
  @override
  State<_FittingDetail> createState() => _FittingDetailState();
}

class _FittingDetailState extends State<_FittingDetail> {
  final _d = TextEditingController();
  final _d2 = TextEditingController();
  final _re = TextEditingController();

  @override
  void dispose() {
    _d.dispose();
    _d2.dispose();
    _re.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final f = Db.fittingById(widget.id);
    if (f == null) return DbEmpty(t('Kayıt bulunamadı.', 'Record not found.'));
    final d = parseNum(_d.text);
    final d2 = parseNum(_d2.text);
    final re = parseNum(_re.text);
    final dBad = _d.text.trim().isNotEmpty && (d == null || d <= 0);
    final d2Bad = _d2.text.trim().isNotEmpty && (d2 == null || d2 <= 0);
    final reBad = _re.text.trim().isNotEmpty && (re == null || re <= 0);
    final k = Db.fittingK(f,
        dMm: (d != null && d > 0) ? d : null,
        d2Mm: (d2 != null && d2 > 0) ? d2 : null,
        re: (re != null && re > 0) ? re : null);
    final dFixed = (d != null && d > 0) ? d : 102.26;
    final ds = (f.params['d'] as List?)?.cast<double>();
    final ks = (f.params['ks'] as List?)?.cast<double>();
    return _detailFrame(context,
        inSheet: widget.inSheet,
        title: f.name(t.isTr),
        subtitle: [fittingGroupLabel(t, f.group), f.methodLabel, if (f.code.isNotEmpty) f.code]
            .join(' · '),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (f.confidence == 'low')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DbBadge(t('Az ölçüyle doğrulanmış veri', 'Limited-size data'),
                  warn: true, icon: Icons.warning_amber),
            ),
          if (f.user)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                FittingGlyph(f, size: 64),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('${t('Çizim sembolü', 'Drawing symbol')}: ${symbolName(t, f.symbol)}',
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                ),
              ]),
            ),
          if (f.sizeDependent)
            Wrap(spacing: 12, runSpacing: 4, children: [
              SizedBox(
                  width: 160,
                  child: DbNumField(_d, t('Boru iç çapı', 'Pipe inner dia.'),
                      suffix: 'mm',
                      helper: t('Boş: 4" (102,26)', 'Empty: 4" (102.26)'),
                      onChanged: (_) => setState(() {}),
                      error: dBad ? t('> 0 olmalı', 'must be > 0') : null)),
              if (f.needsD2)
                SizedBox(
                    width: 160,
                    child: DbNumField(_d2, t('Mansap iç çapı', 'Downstream dia.'),
                        suffix: 'mm',
                        onChanged: (_) => setState(() {}),
                        error: d2Bad ? t('> 0 olmalı', 'must be > 0') : null)),
              if (f.needsReynolds || f.needsD2)
                SizedBox(
                    width: 160,
                    child: DbNumField(_re, 'Re',
                        helper: t('Boş: tam türbülans', 'Empty: fully turbulent'),
                        onChanged: (_) => setState(() {}),
                        error: reBad ? t('> 0 olmalı', 'must be > 0') : null)),
            ]),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: cs.secondaryContainer.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(
                  child: Semantics(
                label: k.isNaN
                    ? t('K hesaplanamadı', 'K not computable')
                    : 'K ${dbNum(t, k, 3)}',
                excludeSemantics: true,
                child: Text(
                    k.isNaN
                        ? t('K için mansap çapı girin', 'Enter the downstream diameter for K')
                        : 'K = ${dbNum(t, k, 3)}',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              )),
              if (!k.isNaN)
                IconButton(
                    tooltip: t('K değerini kopyala', 'Copy K'),
                    icon: const Icon(Icons.copy),
                    onPressed: () => copyText(context, t.trim(k, 4))),
            ]),
          ),
          const SizedBox(height: 4),
          Text(
              t('K, boru (memba) hızına göredir: ΔP = K·ρ·v²/2.',
                  'K refers to the pipe (upstream) velocity: ΔP = K·ρ·v²/2.'),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (f.method == '2K') ...[
            _KV('K₁', dbNum(t, (f.params['k1'] as num).toDouble(), 4)),
            _KV('K∞', dbNum(t, (f.params['kinf'] as num).toDouble(), 4)),
            Text('K = K₁/Re + K∞·(1 + 1/D[in])', style: TextStyle(color: cs.onSurfaceVariant)),
          ],
          if (f.method == '3K') ...[
            _KV('K₁', dbNum(t, (f.params['k1'] as num).toDouble(), 4)),
            _KV('Kᵢ', dbNum(t, (f.params['ki'] as num).toDouble(), 4)),
            _KV('K_d', dbNum(t, (f.params['kd'] as num).toDouble(), 4)),
            Text('K = K₁/Re + Kᵢ·(1 + K_d/Dₙ^0.3)', style: TextStyle(color: cs.onSurfaceVariant)),
          ],
          if (f.needsD2)
            _KV(t('Koni tepe açısı', 'Cone angle'), '${dbNum(t, (f.params['theta'] as num?)?.toDouble() ?? 180, 0)}°'),
          if (f.method == 'fT' && f.params['n'] is num)
            _KV(t('Eşdeğer n (K = n·fT)', 'Equivalent n (K = n·fT)'),
                dbNum(t, (f.params['n'] as num).toDouble(), 2)),
          if (ds != null && ks != null && ds.length == ks.length && ds.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(t('Boyuta göre K', 'K by size'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            _tableOf(context, [t('İç ø mm', 'ID mm'), 'K'], [
              for (var i = 0; i < ds.length; i++) [dbNum(t, ds[i], 2), dbNum(t, ks[i], 3)]
            ]),
          ],
          if (f.sizeDependent && !f.needsD2) ...[
            const SizedBox(height: 8),
            Text('${t('Seçili çap', 'Selected diameter')}: ø${t.trim(dFixed, 2)} mm',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          ],
          const SizedBox(height: 16),
          _actionRow(context,
              onEdit: f.user && const ['K', '2K', '3K'].contains(f.method)
                  ? () async {
                      await showFittingForm(context, edit: f);
                      if (mounted) setState(() {});
                    }
                  : null,
              onDelete: f.user
                  ? () async {
                      if (await _confirmDelete(context, f.name(t.isTr))) {
                        await UserDb.instance.deleteFitting(f.id);
                        if (context.mounted && widget.inSheet) Navigator.pop(context);
                      }
                    }
                  : null),
        ]));
  }
}

// ====================================================================
// Vana Cv/Kv ve pürüzlülük
// ====================================================================

class _ValvesTab extends StatefulWidget {
  const _ValvesTab();
  @override
  State<_ValvesTab> createState() => _ValvesTabState();
}

class _ValvesTabState extends State<_ValvesTab> {
  final _cv = TextEditingController();
  final _kv = TextEditingController();
  final _dConv = TextEditingController(text: '50');
  final _dValve = TextEditingController(text: '102.26');
  String _type = 'gate';
  bool _editingCv = true;

  @override
  void dispose() {
    _cv.dispose();
    _kv.dispose();
    _dConv.dispose();
    _dValve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    final cv = parseNum(_cv.text);
    final kv = parseNum(_kv.text);
    final dConv = parseNum(_dConv.text);
    final dV = parseNum(_dValve.text);

    final convValid = _editingCv ? (cv != null && cv > 0) : (kv != null && kv > 0);
    final cvV = _editingCv ? cv : (kv == null ? null : Db.cvFromKv(kv));
    final kvV = _editingCv ? (cv == null ? null : Db.kvFromCv(cv)) : kv;
    final kConv = (convValid && kvV != null && dConv != null && dConv > 0)
        ? Db.kFromKv(kvV, dConv)
        : null;

    final vr = (dV != null && dV > 0) ? Db.valveCv(_type, dV) : null;
    final vk = vr == null ? null : Db.kFromKv(vr.kv, dV!);
    final rows = Db.valves(type: _type)..sort((a, b) => a.dMm.compareTo(b.dMm));
    final types = Db.valveTypes();

    final convert = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Cv ↔ Kv ↔ K dönüştürücü', 'Cv ↔ Kv ↔ K converter'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Kv = 0,86498·Cv · K = 2,592·10⁹·A²/Kv²',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, children: [
            SizedBox(
                width: 150,
                child: DbNumField(_cv, 'Cv', suffix: 'US gpm',
                    onChanged: (_) => setState(() => _editingCv = true),
                    error: _cv.text.trim().isNotEmpty && (cv == null || cv <= 0)
                        ? t('> 0 olmalı', 'must be > 0')
                        : null)),
            SizedBox(
                width: 150,
                child: DbNumField(_kv, 'Kv', suffix: 'm³/h',
                    onChanged: (_) => setState(() => _editingCv = false),
                    error: _kv.text.trim().isNotEmpty && (kv == null || kv <= 0)
                        ? t('> 0 olmalı', 'must be > 0')
                        : null)),
            SizedBox(
                width: 150,
                child: DbNumField(_dConv, t('Boru iç çapı', 'Pipe inner dia.'), suffix: 'mm',
                    onChanged: (_) => setState(() {}),
                    error: dConv == null || dConv <= 0 ? t('> 0 olmalı', 'must be > 0') : null)),
          ]),
          const SizedBox(height: 12),
          if (!convValid)
            Text(t('Cv veya Kv girin.', 'Enter Cv or Kv.'),
                style: TextStyle(color: cs.onSurfaceVariant))
          else ...[
            _KV('Cv', cvV == null ? '–' : '${dbNum(t, cvV, 3)} US gpm/√psi'),
            _KV('Kv', kvV == null ? '–' : '${dbNum(t, kvV, 3)} m³/h/√bar'),
            _KV(t('Eşdeğer K', 'Equivalent K'), kConv == null ? '–' : dbNum(t, kConv, 3)),
          ],
        ]),
      ),
    );

    final valve = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Vana Cv/Kv (tam açık, temsilî)', 'Valve Cv/Kv (fully open, representative)'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
              t('K = n·fT değerlerinden türetilmiştir; üretici kataloğunun yerini tutmaz.',
                  'Derived from K = n·fT; does not replace a manufacturer datasheet.'),
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final x in types)
              ChoiceChip(
                  label: Text(t.isTr ? x.tr : x.en),
                  selected: _type == x.id,
                  onSelected: (_) => setState(() => _type = x.id)),
          ]),
          const SizedBox(height: 12),
          SizedBox(
              width: 180,
              child: DbNumField(_dValve, t('Boru iç çapı', 'Pipe inner dia.'),
                  suffix: 'mm',
                  onChanged: (_) => setState(() {}),
                  error: dV == null || dV <= 0 ? t('> 0 olmalı', 'must be > 0') : null)),
          const SizedBox(height: 8),
          if (vr != null) ...[
            _KV('Cv', '${dbNum(t, vr.cv, 2)} US gpm/√psi'),
            _KV('Kv', '${dbNum(t, vr.kv, 2)} m³/h/√bar'),
            _KV(t('Eşdeğer K', 'Equivalent K'), dbNum(t, vk!, 3)),
          ],
          const SizedBox(height: 12),
          _tableOf(context, [t('Ölçü', 'Size'), t('İç ø mm', 'ID mm'), 'Cv', 'Kv'], [
            for (final r in rows)
              [r.nominal, dbNum(t, r.dMm, 2), dbNum(t, r.cv, 1), dbNum(t, r.kv, 1)]
          ]),
        ]),
      ),
    );

    final rough = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Pürüzlülük başvurusu', 'Roughness reference'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(t('Mutlak iç pürüzlülük ε; tipik değer aralığın geometrik ortasıdır.',
              'Absolute inner roughness ε; typical value is the geometric mid-range.'),
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 12),
          _tableOf(context, [t('Malzeme', 'Material'), t('Aralık mm', 'Range mm'), t('Tipik mm', 'Typical mm')], [
            for (final r in Db.roughness())
              [
                r.name(t.isTr),
                r.minMm == r.maxMm
                    ? dbNum(t, r.minMm, 3)
                    : '${dbNum(t, r.minMm, 3)} – ${dbNum(t, r.maxMm, 3)}',
                dbNum(t, r.typicalMm, 3),
              ]
          ]),
        ]),
      ),
    );

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 1100;
      if (wide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: ListView(
                  padding: const EdgeInsets.all(16), children: [convert, const SizedBox(height: 12), rough])),
          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [valve])),
        ]);
      }
      return ListView(padding: const EdgeInsets.all(16), children: [
        convert,
        const SizedBox(height: 12),
        valve,
        const SizedBox(height: 12),
        rough,
      ]);
    });
  }
}

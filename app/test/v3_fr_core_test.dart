// Friction lane (v3): settings-driven velocity bands / advisor limits, gauge-absolute
// pressures, xlsx workbook of the report and the PDF built on PdfKit.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/advisor.dart';
import 'package:walc/core/friction_limits.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/core/pressure_ref.dart';
import 'package:walc/core/profile.dart';
import 'package:walc/core/settings.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/friction_widgets.dart';
import 'package:walc/ui/iso_view.dart';
import 'package:walc/ui/report_page.dart';
import 'package:walc/ui/xlsx_kit.dart';

/// DN50 at 30 m3/h with a globe valve: high unit loss and velocity.
List<El> _lossyLine() => [
      El('fit', fit: 'entrance'),
      El('pipe', len: 40),
      El('fit', fit: 'globe'),
      El('elbow', kind: 'std', to: '+z'),
      El('pipe', len: 12),
      El('elbow', kind: 'std', to: '+x'),
      El('pipe', len: 30),
      El('fit', fit: 'exit'),
    ];

Project _lossy({double p1 = 2.5, double p2 = 1.0}) => Project(name: 'Hat A', flow: 30)
  ..p1Bar = p1
  ..p2Bar = p2
  ..els = _lossyLine();

AppSettings _absolute({double atm = 101325}) => AppSettings(gaugePressure: false, atmPa: atm);

/// Number of PDF pages (`/Count` of the page tree).
int _pages(List<int> pdf) =>
    int.parse(RegExp(r'/Count (\d+)').firstMatch(latin1.decode(pdf))!.group(1)!);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('V3-FR-BAND hız bandı ve danışman sınırları ayarlardan', () {
    test('projectBand: ayardaki bant + viskozite azaltması', () {
      final p = _lossy();
      final def = projectBand(p, AppSettings());
      expect(def.min, closeTo(1.0, 1e-9));
      expect(def.max, closeTo(3.0, 1e-9));
      final s = AppSettings()..friction.setBand('discharge', 1.4, 2.2);
      final b = projectBand(p, s);
      expect(b.min, closeTo(1.4, 1e-9));
      expect(b.max, closeTo(2.2, 1e-9));
      // viscous fluid: both limits scaled by the same factor as the const API
      final oil = _lossy()..fluid = 'diesel';
      final f = viscousFactor(oil.nu);
      expect(f, lessThan(1));
      expect(projectBand(oil, s).max, closeTo(2.2 * f, 1e-9));
      // line role selects its own band
      setLineRole(p, LineRole.suction);
      s.friction.setBand('suction', 0.3, 0.9);
      expect(projectBand(p, s).max, closeTo(0.9, 1e-9));
    });

    test('advisorLimitsForProject: eşikler ve bant ayardan; varsayılan = const AdvisorLimits', () {
      final p = _lossy();
      final d = advisorLimitsForProject(p, AppSettings());
      const c = AdvisorLimits();
      expect(d.unitWarn, c.unitWarn);
      expect(d.unitStrong, c.unitStrong);
      expect(d.fittingShare, c.fittingShare);
      expect(d.minorShare, c.minorShare);
      expect(d.hmShare, c.hmShare);
      expect(d.band!.max, closeTo(3.0, 1e-9));
      final s = AppSettings()
        ..friction.unitWarn = 20
        ..friction.unitStrong = 40
        ..friction.setBand('discharge', 1.0, 9.0);
      final l = advisorLimitsForProject(p, s);
      expect(l.unitWarn, 20);
      expect(l.unitStrong, 40);
      expect(l.band!.max, closeTo(9.0, 1e-9));
    });

    test('danışman: gevşek sınırlar tetikleyici sayısını azaltır, sıkı sınırlar artırır', () {
      final p = _lossy();
      final r = calculate(p);
      final base = adviceTriggers(p, r, limits: advisorLimitsForProject(p, AppSettings()));
      expect(base.any((g) => g.kind == TriggerKind.velocity), isTrue);
      final loose = AppSettings()
        ..friction.unitWarn = 500
        ..friction.unitStrong = 900
        ..friction.setBand('discharge', 1.0, 50.0);
      final lt = adviceTriggers(p, r, limits: advisorLimitsForProject(p, loose));
      expect(lt.any((g) => g.kind == TriggerKind.velocity), isFalse);
      expect(lt.any((g) => g.kind == TriggerKind.unitLoss), isFalse);
      expect(lt.length, lessThan(base.length));
      // the limit shown in the trigger text is the user's limit
      final tight = AppSettings()..friction.setBand('discharge', 0.5, 1.0);
      final tt = adviceTriggers(p, r, limits: advisorLimitsForProject(p, tight));
      final v = tt.firstWhere((g) => g.kind == TriggerKind.velocity);
      expect(v.limit, closeTo(1.0, 1e-9));
      expect(triggerText(const T(false), v), contains('limit 1.0'));
      // reportAdvice follows the same limits
      final (_, trig) = reportAdvice(p, r, settings: loose);
      expect(trig.any((g) => g.kind == TriggerKind.velocity), isFalse);
    });

    test('AdviceCache: ayar değişince yeniden hesaplanır', () {
      final p = _lossy();
      final r = calculate(p);
      final cache = AdviceCache();
      final a = cache.of(p, r, 'k', settings: AppSettings());
      final loose = AppSettings()..friction.setBand('discharge', 1.0, 50.0);
      final b = cache.of(p, r, 'k', settings: loose);
      expect(b.$2.length, lessThan(a.$2.length));
      final again = cache.of(p, r, 'k', settings: AppSettings());
      expect(again.$2.length, a.$2.length);
    });

    test('hız özeti ve uyarılar kullanıcının bandını kullanır', () {
      final p = _lossy();
      final r = calculate(p);
      final s = AppSettings()..friction.setBand('discharge', 1.0, 50.0);
      final lines = velocitySummaryLines(const T(false), p, r, settings: s);
      expect(lines.first, contains('1.0–50.0 m/s'));
      expect(lines.last, contains('All pipe length is within the band'));
      // default band: the line is outside it
      final def = velocitySummaryLines(const T(false), p, r, settings: AppSettings());
      expect(def.last, contains('Length outside the band'));
      // report sections warn with the band, not with the global vMin/vMax
      final b = projectBand(p, s);
      expect(warnings(const T(false), p, r, vMin: b.min, vMax: b.max)
          .any((w) => w.contains('High velocity')), isFalse);
    });

    test('izometrik renk ölçeği: hız lejant işaretleri ve not ayardaki banttan', () {
      final p = _lossy();
      final r = calculate(p);
      const v = FrictionView(show: 'v');
      final s = AppSettings()..friction.setBand('discharge', 1.2, 4.0);
      final o = buildIsoOverlay(const T(false), p, r, v, settings: s);
      expect(o.quantity, 'v');
      expect(o.note, contains('1.2–4.0'));
      expect(o.marks.map((m) => m.$1), containsAll([1.2, 4.0].where((x) => x >= o.min && x <= o.max)));
      expect(o.marks.any((m) => (m.$1 - 4.0).abs() < 1e-9), isTrue);
      // without settings the built-in water band stays
      final d = buildIsoOverlay(const T(false), p, r, v);
      expect(d.note, contains('1.0–3.0'));
    });

    test('izometrik birim kayıp ölçeği: işaretler ayardaki eşiklerden', () {
      final p = _lossy();
      final r = calculate(p);
      const v = FrictionView(show: 'unit');
      final s = AppSettings()
        ..friction.unitWarn = 6
        ..friction.unitStrong = 15;
      final o = buildIsoOverlay(const T(false), p, r, v, settings: s);
      final at = o.marks.map((m) => m.$1).toList();
      expect(at.any((x) => (x - 6).abs() < 1e-9) || o.max < 6, isTrue);
      expect(at.contains(4.0), isFalse); // default warn limit no longer used
    });
  });

  group('V3-FR-BASINC gösterge / mutlak', () {
    test('gaugeBarToDisplayBar / displayBarToGaugeBar: gidiş-dönüş, atmosfer ayardan', () {
      final g = AppSettings();
      expect(gaugeBarToDisplayBar(2.5, g), 2.5);
      expect(displayBarToGaugeBar(2.5, g), 2.5);
      final a = _absolute();
      expect(gaugeBarToDisplayBar(2.5, a), closeTo(3.51325, 1e-9));
      expect(displayBarToGaugeBar(3.51325, a), closeTo(2.5, 1e-9));
      final hill = _absolute(atm: 90000);
      expect(gaugeBarToDisplayBar(0, hill), closeTo(0.9, 1e-9));
      expect(displayBarToGaugeBar(gaugeBarToDisplayBar(-0.4, hill), hill), closeTo(-0.4, 1e-9));
      // same as the shared Pa helpers
      expect(gaugeBarToDisplayBar(1.0, a) * 1e5, closeTo(toDisplayPa(1.0 * 1e5 + a.atmPa, a), 1e-6));
      expect(frictionPressureUnit(g), 'bar(g)');
      expect(frictionPressureUnit(a), 'bar(a)');
    });

    test('istasyon tablosu: basınç sütunu referansa göre, başlıkta birim', () {
      final p = _lossy();
      final r = calculate(p);
      final st = lossProfile(r, step: 10, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(lineRoleOf(p), r));
      const t = T(false);
      final gRows = stationRows(t, st, settings: AppSettings());
      final aRows = stationRows(t, st, settings: _absolute());
      expect(stationHeader(t, settings: AppSettings())[4], 'Pressure bar(g)');
      expect(stationHeader(t, settings: _absolute())[4], 'Pressure bar(a)');
      for (var i = 0; i < st.length; i++) {
        final g = double.parse(gRows[i][4].replaceAll(',', ''));
        final a = double.parse(aRows[i][4].replaceAll(',', ''));
        expect(a - g, closeTo(1.013, 0.0015));
      }
      // legacy call (no settings) is unchanged
      expect(stationHeader(t)[4], 'Pressure (bar)');
      expect(stationRows(t, st)[0][4], gRows[0][4]);
    });

    test('izometrik basınç ölçeği: birim bar(g)/bar(a), değerler kayar, atmosfer işareti', () {
      // suction line (no pump head) rising 12 m from 0 bar(g): vacuum
      final p = _lossy(p1: 0.0, p2: 0.0);
      setLineRole(p, LineRole.suction);
      final r = calculate(p);
      const v = FrictionView(show: 'p');
      const t = T(false);
      final g = buildIsoOverlay(t, p, r, v, settings: AppSettings());
      final a = buildIsoOverlay(t, p, r, v, settings: _absolute());
      expect(g.unit, 'bar(g)');
      expect(a.unit, 'bar(a)');
      final gv = g.values.whereType<double>().toList();
      final av = a.values.whereType<double>().toList();
      expect(av.length, gv.length);
      for (var i = 0; i < gv.length; i++) {
        expect(av[i] - gv[i], closeTo(1.01325, 1e-9));
      }
      // vacuum on the line -> the atmosphere mark sits at 0 (gauge) / 1.01 (absolute)
      expect(gv.any((x) => x < 0), isTrue);
      expect(g.marks.single.$1, 0);
      expect(a.marks.single.$1, closeTo(1.01325, 1e-9));
      // legacy call: gauge, plain 'bar'
      expect(buildIsoOverlay(t, p, r, v).unit, 'bar');
    });
  });

  group('V3-FR-XLSX rapor çalışma kitabı', () {
    test('beş sayfa: özet, borular, ekipmanlar, hat profili, malzeme listesi (TR/EN adları)', () {
      final p = _lossy();
      final r = calculate(p);
      final st = lossProfile(r, step: 10, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(lineRoleOf(p), r));
      final tr = buildReportSheets(const T(true), AppSettings(), p, r, st);
      final en = buildReportSheets(const T(false), AppSettings(), p, r, st);
      expect([for (final s in tr) s.name], ['Özet', 'Borular', 'Ekipmanlar', 'Hat profili', 'Malzeme listesi']);
      expect([for (final s in en) s.name], ['Summary', 'Segments', 'Fittings', 'Line profile', 'Material list']);
      final pipes = r.rows.where((x) => x.el.type == 'pipe').length;
      final fits = r.rows.length - pipes;
      expect(en[1].rows.length, 1 + pipes);
      expect(en[2].rows.length, 1 + fits);
      // profile: header + one row per station + blank + note
      expect(en[3].rows.length, 1 + st.length + 2);
      // numbers stay numbers
      final seg = en[1].rows[1];
      expect(seg[3], isA<num>()); // length
      expect(seg[5], isA<num>()); // velocity
      expect(seg.last, isA<String>());
      final fit = en[2].rows[1];
      expect(fit[5], isA<num>());
      // summary: Hm value is the calculation result
      final hm = en[0].rows.firstWhere((x) => x.isNotEmpty && x[0].toString().startsWith('Required pump head'));
      expect(hm[1], closeTo(r.hTotal, 1e-12));
      expect(hm[2], 'm');
    });

    test('özet: hız bandı ve basınçlar ayarlara uyar', () {
      final p = _lossy(p1: 2.0, p2: 0.5);
      final r = calculate(p);
      final s = _absolute()..friction.setBand('discharge', 1.3, 2.7);
      final en = buildReportSheets(const T(false), s, p, r, const []);
      double val(String start) =>
          (en[0].rows.firstWhere((x) => x.isNotEmpty && x[0].toString().startsWith(start))[1] as num).toDouble();
      expect(val('Recommended velocity (min)'), closeTo(1.3, 1e-9));
      expect(val('Recommended velocity (max)'), closeTo(2.7, 1e-9));
      expect(val('Pressure at start'), closeTo(3.01325, 1e-9));
      expect(val('Pressure at end'), closeTo(1.51325, 1e-9));
      final startRow = en[0].rows.firstWhere((x) => x.isNotEmpty && x[0].toString().startsWith('Pressure at start'));
      expect(startRow[0], contains('absolute'));
      expect(startRow[2], 'bar(a)');
      // a note names the reference
      expect(en[0].rows.last.single.toString(), contains('absolute'));
    });

    test('segment sayfası bant durumunu kullanıcı bandına göre yazar', () {
      final p = _lossy();
      final r = calculate(p);
      final tight = AppSettings()..friction.setBand('discharge', 0.1, 0.2);
      final en = buildReportSheets(const T(false), tight, p, r, const []);
      for (final row in en[1].rows.skip(1)) {
        expect(row.last, 'above band');
      }
      final loose = AppSettings()..friction.setBand('discharge', 0.0, 99.0);
      final ok = buildReportSheets(const T(false), loose, p, r, const []);
      for (final row in ok[1].rows.skip(1)) {
        expect(row.last, 'in band');
      }
    });

    test('buildXlsx: geçerli zip; sayfa adları yazılır', () {
      final p = _lossy();
      final r = calculate(p);
      final st = lossProfile(r, step: 5, p1Bar: p.p1Bar, pumpHead: pumpHeadFor(lineRoleOf(p), r));
      final sheets = buildReportSheets(const T(true), AppSettings(), p, r, st);
      final bytes = buildXlsx(sheets);
      expect(bytes.sublist(0, 2), [0x50, 0x4B]); // "PK"
      expect(xlsxSheetNames(sheets), ['Özet', 'Borular', 'Ekipmanlar', 'Hat profili', 'Malzeme listesi']);
      expect(bytes.length, greaterThan(2000));
    });
  });

  group('V3-FR-PDF rapor PdfKit ile: kağıt ve yazı boyutu ayarları', () {
    test('Letter ve A4 farklı sayfa boyutu üretir', () async {
      final p = _lossy();
      final r = calculate(p);
      final a4 = await buildPdf(const T(false), p, r, null, settings: AppSettings());
      final letter = await buildPdf(const T(false), p, r, null,
          settings: AppSettings(report: ReportOptions(paper: 'Letter')));
      String media(List<int> b) =>
          RegExp(r'/MediaBox\s*\[([^\]]*)\]').firstMatch(latin1.decode(b))!.group(1)!.trim();
      final m4 = media(a4).split(RegExp(r'\s+')).map(double.parse).toList();
      final ml = media(letter).split(RegExp(r'\s+')).map(double.parse).toList();
      expect(m4[2], closeTo(595.28, 0.5));
      expect(m4[3], closeTo(841.89, 0.5));
      expect(ml[2], closeTo(612, 0.5));
      expect(ml[3], closeTo(792, 0.5));
    });

    test('yazı ölçeği büyüyünce sayfa sayısı artar (küçülünce azalır)', () async {
      // many elements + 1 m stations -> long tables
      final p = Project(name: 'Uzun', flow: 30)
        ..els = [
          El('fit', fit: 'entrance'),
          for (var i = 0; i < 12; i++) ...[El('pipe', len: 20), El('elbow', kind: 'std', to: i.isEven ? '+x' : '+y')],
          El('fit', fit: 'exit'),
        ];
      final r = calculate(p);
      Future<int> pages(double scale) async {
        final b = await buildPdf(const T(false), p, r, null,
            step: 1, settings: AppSettings(report: ReportOptions(fontScale: scale)));
        expect(String.fromCharCodes(b.take(5)), '%PDF-');
        return _pages(b);
      }

      final small = await pages(0.8);
      final big = await pages(1.3);
      expect(big, greaterThan(small));
    });

    test('include bölümleri sınırlar; varsayılan: ayarda gizlenmeyenler', () async {
      final p = _lossy();
      final r = calculate(p);
      final all = await buildPdf(const T(true), p, r, null, step: 1, settings: AppSettings());
      final few = await buildPdf(const T(true), p, r, null,
          step: 1, settings: AppSettings(), include: {'f.io'});
      expect(few.length, lessThan(all.length));
      final hidden = await buildPdf(const T(true), p, r, null,
          step: 1, settings: AppSettings(report: ReportOptions(hidden: ['f.profile', 'f.elements'])));
      expect(hidden.length, lessThan(all.length));
      // sections list ids are the f.* namespace and include the line profile
      final sections = frictionPdfSections(const T(true), AppSettings(), p, r, null);
      expect(sections.every((s) => s.id.startsWith('f.')), isTrue);
      expect(sections.map((s) => s.id), containsAll(['f.io', 'f.elements', 'f.profile', 'f.method']));
    });

    test('ayarsız çağrı eskisi gibi PDF üretir (TR/EN)', () async {
      final p = Project(name: 'Şantiye', flow: 30, notes: 'Çığ, şöğüı')..els = _lossyLine();
      for (final tr in [true, false]) {
        final b = await buildPdf(T(tr), p, calculate(p), null);
        expect(String.fromCharCodes(b.take(5)), '%PDF-');
        expect(b.length, greaterThan(20000));
      }
    });

    test('mutlak basınç ayarıyla PDF üretilir', () async {
      final p = _lossy();
      final b = await buildPdf(const T(false), p, calculate(p), null, settings: _absolute());
      expect(String.fromCharCodes(b.take(5)), '%PDF-');
    });
  });
}

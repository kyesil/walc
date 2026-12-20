/// Şebeke xlsx dışa aktarımı: tüm sonuç tabloları (seçili zaman adımı) ve tüm girdi
/// tabloları, her biri ayrı sayfa. Sayılar gösterim birimine çevrilmiş `num` hücrelerdir;
/// birim başlıktadır. Arayüz `saveXlsx` ile kaydeder.
library;

import '../../core/pressure_ref.dart';
import '../../core/settings.dart';
import '../../core/units.dart' as units;
import '../../ui/common.dart';
import '../../ui/unit_field.dart' show fmtNum;
import '../../ui/xlsx_kit.dart';
import 'net_input.dart';
import 'net_model.dart';
import 'net_report.dart';
import 'net_results.dart';

String _inputTitle(T t, NetInputKind k) => switch (k) {
      NetInputKind.nodes => t('Girdi - Düğümler', 'Input - Nodes'),
      NetInputKind.pipes => t('Girdi - Borular', 'Input - Pipes'),
      NetInputKind.pumps => t('Girdi - Pompalar', 'Input - Pumps'),
      NetInputKind.valves => t('Girdi - Vanalar', 'Input - Valves'),
      NetInputKind.tanks => t('Girdi - Tanklar', 'Input - Tanks'),
    };

/// Sonuç hücresini xlsx değerine çevirir (sayı → gösterim birimi, metin → çeviri).
Object? resultCell(T t, AppSettings s, NetColumn c, Object? v, {String vtype = ''}) {
  if (v == null) return null;
  if (c.key == 'setting') return cellText(t, s, c, v, vtype: vtype);
  if (v is String) return c.q == 'text' ? textValue(t, v) : v;
  if (v is! num) return '$v';
  final d = v.toDouble();
  if (!d.isFinite) return null;
  if (c.q == 'pressure' && netAbsPressureKeys.contains(c.key)) {
    return units.fromSi('pressure', s.unitFor('pressure'), toDisplayPa(gaugeToAbs(d, s), s));
  }
  if (units.quantities.containsKey(c.q)) return units.fromSi(c.q, s.unitFor(c.q), d);
  return d;
}

/// Tüm sayfalar: önce sonuç tabloları ([r] varsa, zaman adımı [ti]), sonra girdi tabloları.
List<XlsxSheet> networkXlsxSheets(T t, AppSettings s, Network net, NetResults? r, int ti) {
  final sheets = <XlsxSheet>[];
  if (r != null && r.ok) {
    final suffix = r.isEps ? ' ${r.timeLabel(ti)}' : '';
    for (final k in NetTableKind.values) {
      final data = rowsOf(r, k, ti);
      if (data.isEmpty) continue;
      final cols = columnsOf(k);
      sheets.add(XlsxSheet('${tableTitle(t, k)}$suffix', rows: [
        [for (final c in cols) columnHeader(t, s, c)],
        for (final d in data) [for (final c in cols) resultCell(t, s, c, d[c.key], vtype: '${d['type'] ?? ''}')],
      ]));
    }
  }
  for (final k in NetInputKind.values) {
    final ids = inputIds(net, k);
    if (ids.isEmpty) continue;
    final cols = inputColumns(k);
    String head(InputColumn c) {
      if (c.type != InputType.number || (k == NetInputKind.valves && c.key == 'set')) return c.label(t.isTr);
      final u = unitLabel(s, c.q, c.pRef);
      return u.isEmpty ? c.label(t.isTr) : '${c.label(t.isTr)} [$u]';
    }

    Object? cell(InputColumn c, String id) {
      final v = c.get(net, id);
      if (v == null) return null;
      if (c.type == InputType.choice) {
        final o = c.options.where((o) => o.$1 == v).firstOrNull;
        return o == null ? '$v' : (t.isTr ? o.$2 : o.$3);
      }
      if (v is num) {
        if (k == NetInputKind.valves && c.key == 'set') {
          final (q, pr) = valveSettingQty(net.link(id)?.vtype ?? '');
          if (q.isEmpty) return v.toDouble();
          return '${fmtNum(t, toDisplay(s, q, pr, v.toDouble()), 3)} ${unitLabel(s, q, pr)}';
        }
        final (q, pr) = (c.q, c.pRef);
        return toDisplay(s, q, pr, v.toDouble());
      }
      return '$v';
    }

    sheets.add(XlsxSheet(_inputTitle(t, k), rows: [
      [for (final c in cols) head(c)],
      for (final id in ids) [for (final c in cols) cell(c, id)],
    ]));
  }
  return sheets;
}

/// Ters akışlı boruların çizim yönünü onaylayıp çevirme (tek boru / tümü).
library;

import 'package:material_ui/material_ui.dart';

import '../../ui/common.dart';
import 'net_editor.dart';

/// [ids] borularının çizim yönünü çevirmeden önce onay ister; onaylanırsa tek geri
/// alma adımıyla çevirir. Sonuçlar güncelse geçerli kalır (debi işaretleri çevrilir).
Future<bool> confirmFlip(BuildContext context, NetEditor ed, List<String> ids) async {
  if (ids.isEmpty) return false;
  final t = T.of(context);
  final list = ids.length <= 8 ? ids.join(', ') : '${ids.take(8).join(', ')} … (+${ids.length - 8})';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(ids.length == 1
          ? t('Boru yönü çevrilsin mi?', 'Flip the pipe direction?')
          : t('${ids.length} borunun yönü çevrilsin mi?', 'Flip the direction of ${ids.length} pipes?')),
      content: Text(t(
          '$list\n\nAkış bu borularda çizim yönünün tersine. Başlangıç ve bitiş düğümleri yer değiştirir; '
              'baş/son yerel kayıpları borunun aynı fiziksel ucunda kalır. Hidrolik çözüm değişmez, '
              'yalnız debi işaretleri pozitif olur. Geri alınabilir.',
          '$list\n\nThe flow in these pipes runs against the drawing direction. The start and end nodes swap; '
              'the start/end minor losses stay at the same physical end of the pipe. The hydraulic solution '
              'does not change, only the flow signs become positive. You can undo this.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Vazgeç', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Yönü çevir', 'Flip direction'))),
      ],
    ),
  );
  if (ok != true) return false;
  ed.flipLinks(ids);
  return true;
}

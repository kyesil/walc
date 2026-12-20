// Web: tarayıcı indirmesi (Blob + <a download>). export.dart koşullu içe aktarır.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Baytları tarayıcıda dosya olarak indirir. Başarılıysa true.
Future<bool> platformSaveBytes(String filename, List<int> bytes, String mime) async {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final blob = web.Blob([data.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body?.append(a);
  a.click();
  a.remove();
  // indirme başladıktan sonra serbest bırak
  Future<void>.delayed(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  return true;
}

/// Web: PNG'yi sistem panosuna yazar (`navigator.clipboard.write` + `ClipboardItem`).
/// Tarayıcı desteklemiyorsa veya izin vermezse false.
Future<bool> platformCopyPng(Uint8List png) async {
  try {
    final clip = web.window.navigator.clipboard;
    final blob = web.Blob([png.toJS].toJS, web.BlobPropertyBag(type: 'image/png'));
    final items = JSObject()..setProperty('image/png'.toJS, blob);
    await clip.write([web.ClipboardItem(items)].toJS).toDart;
    return true;
  } catch (_) {
    return false;
  }
}

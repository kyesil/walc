/// Bir widget'ı PNG görüntü olarak panoya kopyalama (web) veya paylaşma/kaydetme (diğerleri).
///
/// Kullanım: kopyalanacak alanı `RepaintBoundary(key: _shotKey, child: ...)` ile sarın,
/// AppBar'a `CopyImageButton(boundaryKey: _shotKey, fileName: p.name)` koyun.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'export.dart';
import 'export_save_io.dart' if (dart.library.js_interop) 'export_save_web.dart';

/// Görüntünün uzun kenarı en çok bu kadar piksel olur (bellek ve pano sınırları).
const imageCopyMaxSide = 4096.0;

/// [copyWidgetImage] sonucu.
enum ImageCopyResult {
  /// PNG sistem panosuna yazıldı (web).
  clipboard,

  /// Pano desteklenmedi; PNG paylaşım sayfası / indirme ile verildi.
  shared,

  /// Görüntü alınamadı (anahtar bağlı değil, çizilmemiş vb.).
  failed,
}

/// [key]'e bağlı `RepaintBoundary`'nin PNG baytları; bağlı değilse null.
/// [background] verilirse saydam alanlar bu renkle doldurulur (koyu temada metin okunur kalsın).
/// [pixelRatio] uzun kenar [imageCopyMaxSide]'ı aşmayacak şekilde küçültülür.
Future<Uint8List?> captureBoundaryPng(GlobalKey key,
    {double pixelRatio = 2.0, Color? background}) async {
  final ro = key.currentContext?.findRenderObject();
  if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return null;
  final side = math.max(ro.size.width, ro.size.height);
  final ratio = math.max(0.1, math.min(pixelRatio, imageCopyMaxSide / side));
  var img = await ro.toImage(pixelRatio: ratio);
  if (background != null) {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    final w = img.width.toDouble(), h = img.height.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = background);
    canvas.drawImage(img, Offset.zero, Paint());
    final pic = rec.endRecording();
    final merged = await pic.toImage(img.width, img.height);
    img.dispose();
    pic.dispose();
    img = merged;
  }
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

/// [key]'deki widget'ı PNG olarak verir: web'de panoya kopyalar; pano yoksa veya
/// başka platformdaysa `<fileName>.png` dosyasını paylaşım sayfası / indirme ile verir.
/// Sonucu kısa bildirimle kullanıcıya söyler.
Future<ImageCopyResult> copyWidgetImage(BuildContext context, GlobalKey key,
    {String fileName = 'walc', double pixelRatio = 2.0, Color? background}) async {
  final t = T.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final bg = background ?? Theme.of(context).colorScheme.surface;
  void snack(String m) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Uint8List? png;
  try {
    png = await captureBoundaryPng(key, pixelRatio: pixelRatio, background: bg);
  } catch (_) {
    png = null;
  }
  if (png == null) {
    snack(t('Görüntü alınamadı', 'Could not capture the image'));
    return ImageCopyResult.failed;
  }
  if (kIsWeb && await platformCopyPng(png)) {
    snack(t('Görüntü panoya kopyalandı', 'Image copied to clipboard'));
    return ImageCopyResult.clipboard;
  }
  if (!context.mounted) return ImageCopyResult.failed;
  var name = fileName.toLowerCase().endsWith('.png') ? fileName.substring(0, fileName.length - 4) : fileName;
  name = '${safeFileName(name)}.png';
  await saveBytes(context, name, png, 'image/png');
  return ImageCopyResult.shared;
}

/// Eylem metni: web'de "kopyala", diğerlerinde "paylaş" (pano görsel taşımaz).
String copyImageLabel(T t) =>
    kIsWeb ? t('Görüntü olarak kopyala', 'Copy as image') : t('Görüntü olarak paylaş', 'Share as image');

/// AppBar / araç çubuğu düğmesi: [boundaryKey]'deki alanı görüntü olarak kopyalar/paylaşır.
class CopyImageButton extends StatefulWidget {
  const CopyImageButton({
    super.key,
    required this.boundaryKey,
    this.fileName = 'walc',
    this.pixelRatio = 2.0,
    this.background,
    this.icon = Icons.image_outlined,
  });

  final GlobalKey boundaryKey;
  final String fileName;
  final double pixelRatio;

  /// Saydam alanların rengi (null = tema yüzey rengi).
  final Color? background;
  final IconData icon;

  @override
  State<CopyImageButton> createState() => _CopyImageButtonState();
}

class _CopyImageButtonState extends State<CopyImageButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await copyWidgetImage(context, widget.boundaryKey,
          fileName: widget.fileName, pixelRatio: widget.pixelRatio, background: widget.background);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return IconButton(
      tooltip: copyImageLabel(t),
      onPressed: _busy ? null : _run,
      icon: _busy
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(widget.icon),
    );
  }
}

/// Taşma menüsü öğesi (`PopupMenuButton.itemBuilder` içinde). Seçilince çağıran
/// `copyWidgetImage(context, key, fileName: ...)` çalıştırır.
PopupMenuItem<V> copyImageMenuItem<V>(BuildContext context, V value) {
  final t = T.of(context);
  return PopupMenuItem<V>(
    value: value,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.image_outlined),
      title: Text(copyImageLabel(t)),
    ),
  );
}

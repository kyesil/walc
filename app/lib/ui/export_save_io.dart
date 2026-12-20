// Mobil / masaüstü: paylaşım sayfası (share_plus). export.dart koşullu içe aktarır.
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Baytları paylaşım sayfasıyla dışa verir (Dosyalara kaydet, e-posta, mesaj…).
/// Kullanıcı vazgeçerse false.
Future<bool> platformSaveBytes(String filename, List<int> bytes, String mime) async {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final r = await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(data, mimeType: mime, name: filename)],
    fileNameOverrides: [filename],
    subject: filename,
  ));
  return r.status != ShareResultStatus.dismissed;
}

/// Mobil / masaüstü: Flutter panosu görsel taşımaz; çağıran paylaşım/kaydetmeye düşer.
Future<bool> platformCopyPng(Uint8List png) async => false;

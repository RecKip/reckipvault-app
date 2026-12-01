import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';
import 'package:web/web.dart' as web;

Future<void> shareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) async {
  // Browsers with the Web Share API (phones, Safari, Edge) get the share sheet;
  // the others fall back to a download.
  try {
    final res = await Share.shareXFiles([XFile.fromData(bytes, name: fileName, mimeType: mimeType)], subject: fileName);
    if (res.status != ShareResultStatus.unavailable) return;
  } catch (_) {}
  await downloadFile(bytes, fileName, mimeType);
}

Future<bool> downloadFile(Uint8List bytes, String fileName, String mimeType) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  web.document.body!.append(a);
  a.click();
  a.remove();
  web.URL.revokeObjectURL(url);
  return true;
}

Future<void> saveOrShareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) async {
  await downloadFile(bytes, fileName, mimeType);
}

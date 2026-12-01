import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';

Future<void> saveOrShareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) async {
  await Share.shareXFiles(
    [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
    subject: fileName,
    sharePositionOrigin: origin,
  );
}

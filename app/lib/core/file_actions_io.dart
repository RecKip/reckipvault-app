import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

Future<void> shareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) async {
  await Share.shareXFiles(
    [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
    subject: fileName,
    sharePositionOrigin: origin,
  );
}

Future<bool> downloadFile(Uint8List bytes, String fileName, String mimeType) async {
  final path = await FilePicker.platform.saveFile(dialogTitle: 'Save $fileName', fileName: fileName, bytes: bytes);
  return path != null;
}

Future<void> saveOrShareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) =>
    shareFile(bytes, fileName, mimeType, origin: origin);

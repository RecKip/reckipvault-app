import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'file_actions_io.dart' if (dart.library.js_interop) 'file_actions_web.dart' as impl;

/// Opens the system share sheet (WhatsApp, email, AirDrop, "Open in"…).
/// [origin] anchors the sheet on iPad.
Future<void> shareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) =>
    impl.shareFile(bytes, fileName, mimeType, origin: origin);

/// Saves a copy: the browser's Downloads on the web; a "Save to" picker
/// (Files / Downloads / Drive) on phones. Returns false if cancelled.
Future<bool> downloadFile(Uint8List bytes, String fileName, String mimeType) =>
    impl.downloadFile(bytes, fileName, mimeType);

/// Kept for older call sites: share on phones, download on the web.
Future<void> saveOrShareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) =>
    impl.saveOrShareFile(bytes, fileName, mimeType, origin: origin);

import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'file_actions_io.dart' if (dart.library.js_interop) 'file_actions_web.dart' as impl;

/// Hands a file to the user: on the web it downloads; on phones it opens the
/// share sheet, where they can save it to Files or open it in another app.
/// [origin] anchors the share sheet on iPad.
Future<void> saveOrShareFile(Uint8List bytes, String fileName, String mimeType, {Rect? origin}) =>
    impl.saveOrShareFile(bytes, fileName, mimeType, origin: origin);

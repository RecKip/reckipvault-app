import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:intl/intl.dart';

/// Document scanning is available in the Android and iPhone apps.
bool get canScanDocuments => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Opens the phone's document scanner (edge detection, auto-crop, several
/// pages) and returns the pages as one PDF, or null if cancelled.
Future<(String, Uint8List)?> scanDocument() async {
  final paths = await CunningDocumentScanner.getPictures(
    asPdf: true,
    scannerSource: ScannerSource.cameraAndGallery,
  );
  if (paths == null || paths.isEmpty) return null;
  final bytes = await XFile(paths.first).readAsBytes();
  final name = 'Scan ${DateFormat('yyyy-MM-dd HHmm').format(DateTime.now())}.pdf';
  return (name, bytes);
}

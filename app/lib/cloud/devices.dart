import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

/// One device signed in to the account (Firestore users/{uid}/devices/{id}).
class DeviceEntry {
  DeviceEntry(this.id, this.doc);
  final String id;
  final Map<String, dynamic> doc;

  String get name => '${doc['name'] ?? 'Device'}';
  String get platform => '${doc['platform'] ?? ''}';

  /// approved | pending | denied | revoked | erase
  String get status => '${doc['status'] ?? 'approved'}';
  bool get approved => status == 'approved';
  bool get pending => status == 'pending';
  DateTime? _t(String k) => doc[k] is int ? DateTime.fromMillisecondsSinceEpoch(doc[k] as int) : null;
  DateTime? get createdAt => _t('createdAt');
  DateTime? get lastSeen => _t('lastSeen');

  /// A device waiting this long can approve itself (when no other device is available).
  static const selfApproveAfter = Duration(hours: 24);
  bool get canSelfApprove => pending && createdAt != null && DateTime.now().difference(createdAt!) >= selfApproveAfter;
}

/// A readable name for this device: "Samsung SM-S918B", "iPhone (iOS 18.1)", "Chrome on macOS".
Future<(String, String)> thisDeviceName() async {
  try {
    final info = DeviceInfoPlugin();
    if (kIsWeb) {
      final w = await info.webBrowserInfo;
      final browser = w.browserName.name;
      final os = '${w.platform ?? ''}'.trim();
      return ('${browser[0].toUpperCase()}${browser.substring(1)} on ${os.isEmpty ? 'the web' : os}', 'web');
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final a = await info.androidInfo;
        final brand = a.brand.isEmpty ? '' : '${a.brand[0].toUpperCase()}${a.brand.substring(1)} ';
        return ('$brand${a.model}', 'android');
      case TargetPlatform.iOS:
        final i = await info.iosInfo;
        return ('${i.model} (iOS ${i.systemVersion})', 'ios');
      default:
        return ('This computer', 'desktop');
    }
  } catch (_) {
    return (kIsWeb ? 'Web browser' : 'This device', kIsWeb ? 'web' : 'device');
  }
}

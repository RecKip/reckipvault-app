import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'cloud/cloud_sync.dart';
import 'core/settings.dart';
import 'data/local_db.dart';
import 'data/repositories.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalDb.open();
  if (Settings.instance.hasPin) await ProfilesRepository.ensureMe(Settings.instance.userName);
  CloudSync.instance.start();
  runApp(const ProviderScope(child: RecKipApp()));
}

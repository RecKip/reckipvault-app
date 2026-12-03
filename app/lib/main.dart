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
  // On the web the data opens after the PIN; on phones right away.
  LocalDb.whenOpen(() async {
    if (Settings.instance.hasPin) await ProfilesRepository.ensureMe(Settings.instance.userName);
    CloudSync.instance.start();
  });
  runApp(const ProviderScope(child: RecKipApp()));
}

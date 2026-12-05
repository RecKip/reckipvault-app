import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cloud/cloud_sync.dart';
import 'core/notifications.dart';
import 'core/router.dart';
import 'core/settings.dart';
import 'core/theme.dart';
import 'data/providers.dart';
import 'features/lock/lock_gate.dart';

class RecKipApp extends ConsumerStatefulWidget {
  const RecKipApp({super.key});

  @override
  ConsumerState<RecKipApp> createState() => _RecKipAppState();
}

class _RecKipAppState extends ConsumerState<RecKipApp> {
  // Reload every screen when changes arrive from another device.
  void _synced() => refreshAll(ref);

  @override
  void initState() {
    super.initState();
    CloudSync.instance.applied.addListener(_synced);
  }

  @override
  void dispose() {
    CloudSync.instance.applied.removeListener(_synced);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final settings = ref.watch(settingsProvider);
    NotificationService.instance.onOpen = (route) => router.push(route);
    return MaterialApp.router(
      title: 'RecKip Vault',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      routerConfig: router,
      builder: (context, child) => LockGate(child: child ?? const SizedBox.shrink()),
    );
  }
}

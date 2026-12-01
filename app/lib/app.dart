import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/notifications.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'features/lock/lock_gate.dart';

class RecKipApp extends ConsumerWidget {
  const RecKipApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    NotificationService.instance.onOpen = (route) => router.push(route);
    return MaterialApp.router(
      title: 'RecKip',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      routerConfig: router,
      builder: (context, child) => LockGate(child: child ?? const SizedBox.shrink()),
    );
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../cloud/cloud_sync.dart';
import '../../core/settings.dart';
import '../../data/local_db.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';
import 'pin_pad.dart';
import 'welcome.dart';

bool get _isMobile =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Asks the device for Face ID / fingerprint. False if unavailable or cancelled.
Future<bool> biometricAvailable() async {
  if (!_isMobile) return false;
  try {
    final auth = LocalAuthentication();
    return await auth.isDeviceSupported() && await auth.canCheckBiometrics;
  } catch (_) {
    return false;
  }
}

const _fingerprint = MethodChannel('reckip_vault/fingerprint');

Future<bool> biometricUnlock(String reason) async {
  // Android: ask for a strong biometric (the fingerprint sensor) when one is
  // set up; "any biometric" lets many phones offer only face unlock.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      if (await _fingerprint.invokeMethod<bool>('available') == true) {
        return await _fingerprint.invokeMethod<bool>('authenticate', {'title': reason, 'cancel': 'Use PIN'}) ?? false;
      }
    } catch (_) {
      // fall back to local_auth below
    }
  }
  try {
    return await LocalAuthentication().authenticate(
      localizedReason: reason,
      options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
    );
  } catch (_) {
    return false;
  }
}

String get biometricName => defaultTargetPlatform == TargetPlatform.iOS ? 'Face ID' : 'fingerprint';

/// Protects the whole app with a PIN:
///  • no PIN yet → welcome + create PIN
///  • on launch, and after the auto-lock time in the background → PIN screen
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  /// Locks immediately (Settings → Lock now).
  static void lockNow(BuildContext context) => context.findAncestorStateOfType<_LockGateState>()?._lock();

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  final settings = Settings.instance;
  late bool _locked = settings.hasPin;
  DateTime? _hiddenAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    settings.addListener(_onSettings);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    settings.removeListener(_onSettings);
    super.dispose();
  }

  void _onSettings() => setState(() {}); // e.g. PIN created or data erased

  void _lock() => setState(() => _locked = true);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!settings.hasPin) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _hiddenAt ??= DateTime.now();
      if (settings.autoLockSeconds == 0) _lock();
    } else if (state == AppLifecycleState.resumed) {
      final away = _hiddenAt == null ? Duration.zero : DateTime.now().difference(_hiddenAt!);
      _hiddenAt = null;
      if (away.inSeconds >= settings.autoLockSeconds) _lock();
    }
  }

  @override
  Widget build(BuildContext context) {
    // The gate sits above the app's Navigator, so give text fields an Overlay.
    Widget wrap(Widget w) => Overlay(initialEntries: [OverlayEntry(builder: (_) => w)]);
    if (!settings.hasPin || settings.onboarding) return wrap(const Welcome());
    // Web: the data is locked with the PIN, so nothing can be shown until it opens.
    if (!LocalDb.isOpen) return wrap(_LockScreen(onUnlocked: () => setState(() => _locked = false)));
    // Keep the app mounted underneath so you return to the same screen.
    return Stack(children: [
      TickerMode(enabled: !_locked, child: ExcludeSemantics(excluding: _locked, child: widget.child)),
      if (_locked) Positioned.fill(child: wrap(_LockScreen(onUnlocked: () => setState(() => _locked = false)))),
    ]);
  }
}

// ------------------------------------------------------------------ lock screen
class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.onUnlocked});
  final VoidCallback onUnlocked;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final s = Settings.instance;
  final _pad = GlobalKey<PinPadState>();
  String? _error;
  bool _checking = false;
  bool _bio = false;
  bool _forgot = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _startTick();
    _initBio();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _initBio() async {
    if (!s.biometricEnabled || !await biometricAvailable()) return;
    if (!mounted) return;
    setState(() => _bio = true);
    _tryBio();
  }

  Future<void> _tryBio() async {
    if (await biometricUnlock('Unlock RecKip Vault')) {
      await s.noteSuccess();
      widget.onUnlocked();
    }
  }

  void _startTick() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  int get _waitLeft {
    final w = s.waitUntil;
    if (w == null) return 0;
    final left = w.difference(DateTime.now()).inSeconds;
    return left > 0 ? left : 0;
  }

  Future<void> _check(String pin) async {
    if (_checking || _waitLeft > 0) return;
    setState(() => _checking = true);
    await Future<void>.delayed(Duration.zero);
    final ok = s.checkPin(pin);
    if (ok) {
      await s.noteSuccess();
      if (!LocalDb.isOpen) {
        try {
          await LocalDb.unlockWithPin(pin);
        } catch (e) {
          if (mounted) {
            setState(() {
              _checking = false;
              _error = "Couldn't open your data: $e";
            });
          }
          return;
        }
      }
      widget.onUnlocked();
      return;
    }
    await s.noteFailed();
    if (!mounted) return;
    setState(() {
      _checking = false;
      final left = 5 - s.failedAttempts;
      _error = left > 0 ? 'Wrong PIN. $left ${left == 1 ? 'try' : 'tries'} left before a pause.' : 'Wrong PIN.';
    });
    _pad.currentState?.reset(shake: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final wait = _waitLeft;
    final name = s.userName.split(' ').first;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
            child: _forgot ? _forgotView(context) : Column(children: [
              const AppLogo(size: 84),
              const SizedBox(height: 34),
              Text(name.isEmpty ? 'Welcome back' : 'Welcome back, $name', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text('Enter your PIN to open RecKip Vault', style: TextStyle(color: c.muted, fontSize: 15)),
              const SizedBox(height: 28),
              PinPad(
                key: _pad,
                length: s.pinLength,
                enabled: wait == 0 && !_checking,
                error: wait > 0 ? 'Too many tries. Try again in ${wait}s.' : _error,
                onComplete: _check,
                leftKey: _bio
                    ? IconButton(
                        tooltip: 'Use $biometricName',
                        onPressed: _tryBio,
                        icon: Icon(defaultTargetPlatform == TargetPlatform.iOS ? Icons.face_rounded : Icons.fingerprint_rounded,
                            color: c.accent, size: 30),
                      )
                    : null,
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: () => setState(() => _forgot = true), child: const Text('Forgot PIN?')),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _forgotView(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: IconTile(icon: Icons.lock_reset_rounded, size: 72, danger: true)),
        const SizedBox(height: 22),
        Text('Forgot your PIN?', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 10),
        Text(
          'Your records are stored only on this device and RecKip Vault has no account to recover from, '
          'so a forgotten PIN can\'t be reset. You can erase RecKip Vault here and start again, '
          'then restore your latest backup file.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 15, height: 1.5),
        ),
        const SizedBox(height: 28),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.bad, foregroundColor: Colors.white),
          onPressed: () async {
            await CloudSync.instance.signOut();
            await s.eraseEverything();
          },
          child: const Text('Erase all data and start again'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => setState(() => _forgot = false), child: const Text('Try my PIN again')),
      ]),
    );
  }
}

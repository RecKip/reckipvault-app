import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../cloud/cloud_sync.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import '../../widgets/ui.dart';
import 'pin_pad.dart';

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

const _fingerprint = MethodChannel('reckip/fingerprint');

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
    if (!settings.hasPin) return wrap(const _Welcome());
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
    if (await biometricUnlock('Unlock RecKip')) {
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
              Text('Enter your PIN to open RecKip', style: TextStyle(color: c.muted, fontSize: 15)),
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
          'Your records are stored only on this device and RecKip has no account to recover from, '
          'so a forgotten PIN can\'t be reset. You can erase RecKip here and start again, '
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

// ------------------------------------------------------------------ first run
class _Welcome extends StatefulWidget {
  const _Welcome();

  @override
  State<_Welcome> createState() => _WelcomeState();
}

enum _Step { intro, name, pin, confirm, bio }

class _WelcomeState extends State<_Welcome> {
  _Step _step = _Step.intro;
  final _name = TextEditingController();
  final _pad = GlobalKey<PinPadState>();
  String _first = '';
  String? _error;
  int _len = 4;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _confirm(String pin) async {
    if (pin != _first) {
      setState(() => _error = 'The PINs don\'t match. Try again.');
      _pad.currentState?.reset(shake: true);
      return;
    }
    final s = Settings.instance;
    await s.setUser(name: _name.text);
    await ProfilesRepository.ensureMe(_name.text);
    if (await biometricAvailable()) {
      _first = pin;
      setState(() => _step = _Step.bio);
    } else {
      await s.setPin(pin);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = Theme.of(context).textTheme;

    Widget page({required Widget top, required List<Widget> actions, VoidCallback? back}) => Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(
                      height: 44,
                      child: back == null
                          ? null
                          : Align(alignment: Alignment.centerLeft, child: IconBtn(icon: Icons.arrow_back_rounded, tooltip: 'Back', onPressed: back)),
                    ),
                    Expanded(child: SingleChildScrollView(child: top)),
                    ...actions,
                  ]),
                ),
              ),
            ),
          ),
        );

    switch (_step) {
      case _Step.intro:
        Widget point(IconData i, String text) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(i, size: 20, color: c.accent),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: TextStyle(color: c.muted, fontSize: 14.5, height: 1.45))),
              ]),
            );
        return page(
          top: Column(children: [
            const SizedBox(height: 36),
            const AppLogo(),
            const SizedBox(height: 36),
            Text('RecKip', style: t.headlineLarge),
            const SizedBox(height: 8),
            Text('Every record, for everyone you care about.',
                textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 15.5)),
            const SizedBox(height: 32),
            point(Icons.folder_shared_rounded, 'IDs, passports, licences, medical reports and car papers for the whole family, with photos and PDFs attached.'),
            point(Icons.notifications_active_rounded, 'Reminders before anything expires.'),
            point(Icons.lock_rounded, 'Stored only on this device and protected by your PIN.'),
          ]),
          actions: [FilledButton(onPressed: () => setState(() => _step = _Step.name), child: const Text('Get started'))],
        );

      case _Step.name:
        return page(
          back: () => setState(() => _step = _Step.intro),
          top: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 16),
            Text('What should we call you?', style: t.headlineMedium),
            const SizedBox(height: 8),
            Text('Used to greet you. You can change it in Settings.', style: TextStyle(color: c.muted)),
            const SizedBox(height: 24),
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Your name'),
              onSubmitted: (_) => setState(() => _step = _Step.pin),
            ),
          ]),
          actions: [FilledButton(onPressed: () => setState(() => _step = _Step.pin), child: const Text('Continue'))],
        );

      case _Step.pin:
      case _Step.confirm:
        final confirming = _step == _Step.confirm;
        return page(
          back: () => setState(() {
            _error = null;
            _step = confirming ? _Step.pin : _Step.name;
          }),
          top: Column(children: [
            const SizedBox(height: 8),
            Text(confirming ? 'Enter it again' : 'Create a PIN', style: t.headlineMedium),
            const SizedBox(height: 8),
            Text(
              confirming ? 'Just to be sure.' : 'You\'ll use it every time you open RecKip.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted),
            ),
            if (!confirming) ...[
              const SizedBox(height: 14),
              SegmentedButton<int>(
                segments: const [ButtonSegment(value: 4, label: Text('4 digits')), ButtonSegment(value: 6, label: Text('6 digits'))],
                selected: {_len},
                onSelectionChanged: (v) {
                  setState(() => _len = v.first);
                  _pad.currentState?.reset();
                },
              ),
            ],
            const SizedBox(height: 24),
            PinPad(
              key: ValueKey('$_step-$_len'),
              length: _len,
              error: _error,
              onComplete: (pin) {
                if (!confirming) {
                  setState(() {
                    _first = pin;
                    _error = null;
                    _step = _Step.confirm;
                  });
                } else {
                  _confirm(pin);
                }
              },
            ),
          ]),
          actions: const [],
        );

      case _Step.bio:
        return page(
          top: Column(children: [
            const SizedBox(height: 40),
            IconTile(icon: defaultTargetPlatform == TargetPlatform.iOS ? Icons.face_rounded : Icons.fingerprint_rounded, size: 96),
            const SizedBox(height: 28),
            Text('Unlock with $biometricName?', style: t.headlineMedium, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            Text('Open RecKip with $biometricName instead of typing your PIN every time. You can change this in Settings.',
                textAlign: TextAlign.center, style: TextStyle(color: c.muted, height: 1.5)),
          ]),
          actions: [
            FilledButton(
              onPressed: () async {
                final ok = await biometricUnlock('Turn on $biometricName for RecKip');
                final s = Settings.instance;
                if (ok) await s.setBiometric(true);
                await s.setPin(_first);
              },
              child: Text('Use $biometricName'),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: () => Settings.instance.setPin(_first), child: const Text('Not now')),
          ],
        );
    }
  }
}

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../cloud/cloud_sync.dart';
import '../../cloud/firebase_rest.dart';
import '../../cloud/google_auth.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/backup.dart';
import '../../data/repositories.dart';
import '../../widgets/ui.dart';
import '../cloud/approval_view.dart';
import 'lock_gate.dart' show biometricAvailable, biometricName, biometricUnlock;
import 'pin_pad.dart';

enum _Step { intro, account, accountPin, backupPassword, name, pin, confirm, approval, drive, bio }

/// First run, the same way as RecKip Spend and RecKip Pass:
///   Get started → create account (or skip) → your name → create PIN → Google Drive → fingerprint
///   I already have an account → sign in → your RecKip Vault PIN (data comes back) → Google Drive → fingerprint
///   Restore from a backup file → your name → create PIN
class Welcome extends StatefulWidget {
  const Welcome({super.key});

  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  _Step _step = _Step.intro;
  bool _create = true; // account step: create vs sign in
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _pad = GlobalKey<PinPadState>();
  String _first = '';
  String? _error;
  int _len = 4;
  bool _busy = false;
  bool _hidePassword = true;
  String? _restored;
  Uint8List? _lockedBackup;
  final _backupPassword = TextEditingController();

  CloudSync get cloud => CloudSync.instance;

  @override
  void initState() {
    super.initState();
    Settings.instance.onboarding = true;
    cloud.addListener(_onCloud);
  }

  /// Moves on when another device approves (or declines) this one.
  void _onCloud() {
    if (!mounted || _step != _Step.approval) return;
    if (cloud.status == CloudStatus.needsApproval) return setState(() {});
    if (cloud.status == CloudStatus.signedOut) {
      _create = false;
      _go(_Step.account);
      setState(() => _error = cloud.error ?? 'This sign-in was cancelled.');
      return;
    }
    _afterSync();
  }

  @override
  void dispose() {
    cloud.removeListener(_onCloud);
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _backupPassword.dispose();
    super.dispose();
  }

  void _go(_Step s) => setState(() {
        _error = null;
        _step = s;
        if (s == _Step.pin && cloud.user != null) _len = CloudSync.minSyncPin;
      });

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on CloudError catch (e) {
      if (e.code != 'cancelled' && mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ steps
  void _getStarted() {
    _create = true;
    _go(cloud.configured ? _Step.account : _Step.name);
  }

  void _haveAccount() {
    _create = false;
    _go(_Step.account);
  }

  /// After signing in or creating an account.
  void _signedIn() {
    if (cloud.remoteExists) {
      _go(_Step.accountPin);
    } else {
      final n = cloud.user?.name ?? '';
      if (_name.text.isEmpty && n.isNotEmpty) _name.text = n;
      _go(_Step.name);
    }
  }

  Future<void> _submitAccount() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return;
    }
    await _run(() async {
      await cloud.signInWithEmail(_email.text, _password.text, create: _create);
      _signedIn();
    });
  }

  Future<void> _google() => _run(() async {
        await cloud.signInWithGoogle();
        _signedIn();
      });

  Future<void> _forgot() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _error = 'Enter your email first, then tap Forgot password.');
      return;
    }
    await _run(() async {
      await cloud.resetPassword(_email.text);
      if (mounted) setState(() => _error = 'We sent a password reset link to ${_email.text.trim()}.');
    });
  }

  Future<void> _restoreFile() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    if (Backup.isLocked(bytes)) {
      _lockedBackup = bytes;
      _backupPassword.clear();
      return _go(_Step.backupPassword);
    }
    await _openBackup(bytes);
  }

  Future<void> _openBackup(Uint8List bytes, {String? password}) async {
    await _run(() async {
      final Map<String, dynamic> doc;
      try {
        doc = await Backup.open(bytes, password: password);
      } on BackupWrongPassword {
        throw CloudError("That password didn't open the backup.");
      }
      await Backup.restore(doc, replace: true);
      _restored = Backup.summarize(doc).describe;
      _name.text = Settings.instance.userName;
      _create = true;
      _go(_Step.name);
    });
  }

  /// Existing account: its PIN opens the data and becomes this device's PIN.
  Future<void> _accountPin(String pin) => _run(() async {
        final ok = await cloud.connect(pin);
        if (!ok) {
          _pad.currentState?.reset(shake: true);
          throw CloudError("That isn't this account's PIN. Use the PIN from your other device.");
        }
        await _afterSync();
      });

  /// New PIN: save it, then turn on sync if signed in.
  Future<void> _newPin(String pin) async {
    if (pin != _first) {
      setState(() => _error = "The PINs don't match. Try again.");
      _pad.currentState?.reset(shake: true);
      return;
    }
    await _run(() async {
      final s = Settings.instance;
      final name = _name.text.trim();
      if (name.isNotEmpty || s.userName.isEmpty) await s.setUser(name: name, email: s.userEmail, phone: s.userPhone);
      await ProfilesRepository.ensureMe(name.isEmpty ? s.userName : name);
      await s.setPin(pin);
      if (cloud.user != null && cloud.status == CloudStatus.needsPin) {
        if (!await cloud.connect(pin)) throw CloudError("Couldn't turn on sync. You can try again in Settings.");
      }
      await _afterSync();
    });
  }

  Future<void> _afterSync() async {
    if (cloud.status == CloudStatus.needsApproval) return _go(_Step.approval);
    if (cloud.status == CloudStatus.needsDrive) return _go(_Step.drive);
    await _bioOrFinish();
  }

  Future<void> _bioOrFinish() async {
    if (await biometricAvailable()) return _go(_Step.bio);
    await _finish();
  }

  Future<void> _finish() async {
    if (ProfilesRepository.meId == null) await ProfilesRepository.ensureMe(Settings.instance.userName);
    Settings.instance.finishOnboarding();
  }

  // ------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = Theme.of(context).textTheme;

    Widget page({required Widget top, List<Widget> actions = const [], VoidCallback? back}) => Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(
                      height: 44,
                      child: back == null || _busy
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

    Widget error() => _error == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: _error!.startsWith('We sent') ? c.good : c.bad)),
          );

    Widget spinnerOr(String label) =>
        _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(label);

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
            const SizedBox(height: 28),
            const AppLogo(),
            const SizedBox(height: 28),
            Text('RecKip Vault', style: t.headlineLarge),
            const SizedBox(height: 8),
            Text('Every record, for everyone you care about.', textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 15.5)),
            const SizedBox(height: 28),
            point(Icons.folder_shared_rounded, 'IDs, passports, licences, medical reports and car papers for the whole family, with photos and PDFs attached.'),
            point(Icons.notifications_active_rounded, 'Reminders before anything expires.'),
            point(Icons.lock_rounded, 'Protected by your PIN, and encrypted before it leaves your device.'),
            if (cloud.configured) point(Icons.devices_rounded, 'With an account: on all your devices, kept in your own Google Drive, and shareable with family.'),
            error(),
          ]),
          actions: [
            FilledButton(onPressed: _busy ? null : _getStarted, child: const Text('Get started')),
            if (cloud.configured) ...[
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _busy ? null : _haveAccount, child: const Text('I already have an account')),
            ],
            const SizedBox(height: 4),
            TextButton(onPressed: _busy ? null : _restoreFile, child: const Text('Restore from a backup file')),
          ],
        );

      case _Step.account:
        return page(
          back: () => _go(_Step.intro),
          top: AutofillGroup(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: 8),
              Text(_create ? 'Create your account' : 'Sign in', style: t.headlineMedium),
              const SizedBox(height: 8),
              Text(
                _create
                    ? 'Keeps your records on all your devices, encrypted in your own Google Drive, and lets you share profiles with family.'
                    : 'Sign in to get your records back on this device.',
                style: TextStyle(color: c.muted, height: 1.45),
              ),
              const SizedBox(height: 22),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: _hidePassword,
                autofillHints: [_create ? AutofillHints.newPassword : AutofillHints.password],
                onSubmitted: (_) => _busy ? null : _submitAccount(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: _create ? 'At least 6 characters' : null,
                  suffixIcon: IconButton(
                    icon: Icon(_hidePassword ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                    onPressed: () => setState(() => _hidePassword = !_hidePassword),
                  ),
                ),
              ),
              error(),
              const SizedBox(height: 18),
              FilledButton(onPressed: _busy ? null : _submitAccount, child: spinnerOr(_create ? 'Create account' : 'Sign in')),
              if (!_create) TextButton(onPressed: _busy ? null : _forgot, child: const Text('Forgot password?')),
              if (GoogleAuth.available) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: Divider(color: c.line)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: TextStyle(color: c.muted))),
                  Expanded(child: Divider(color: c.line)),
                ]),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _google,
                  icon: const Icon(Icons.account_circle_rounded),
                  label: const Text('Continue with Google'),
                ),
              ],
              const SizedBox(height: 14),
              TextButton(
                onPressed: _busy ? null : () => setState(() => _create = !_create),
                child: Text(_create ? 'Already have an account? Sign in' : 'New to RecKip Vault? Create an account'),
              ),
            ]),
          ),
          actions: [
            if (_create)
              TextButton(
                onPressed: _busy ? null : () => _go(_Step.name),
                child: Text('Use without an account', style: TextStyle(color: c.muted)),
              ),
          ],
        );

      case _Step.accountPin:
        return page(
          back: () async {
            await cloud.signOut();
            _go(_Step.account);
          },
          top: Column(children: [
            const SizedBox(height: 8),
            const IconTile(icon: Icons.key_rounded, size: 56),
            const SizedBox(height: 16),
            Text('Enter your RecKip Vault PIN', style: t.headlineMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              '${cloud.user?.email ?? 'This account'} already has RecKip Vault data. Enter the PIN you use on your other device to open it here. '
              'It becomes this device\'s PIN too.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, height: 1.45),
            ),
            const SizedBox(height: 24),
            if (_busy)
              const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())
            else
              PinPad(key: _pad, length: cloud.remotePinLength, error: _error, onComplete: _accountPin),
          ]),
        );

      case _Step.backupPassword:
        return page(
          back: () => _go(_Step.intro),
          top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 8),
            const Center(child: IconTile(icon: Icons.lock_rounded, size: 56)),
            const SizedBox(height: 16),
            Text('Backup password', style: t.headlineMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text('This backup is protected. Enter the password you chose when you made it.',
                textAlign: TextAlign.center, style: TextStyle(color: c.muted, height: 1.45)),
            const SizedBox(height: 22),
            TextField(
              controller: _backupPassword,
              obscureText: true,
              autofocus: true,
              onSubmitted: (_) => _openBackup(_lockedBackup!, password: _backupPassword.text),
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            error(),
          ]),
          actions: [
            FilledButton(
              onPressed: _busy ? null : () => _openBackup(_lockedBackup!, password: _backupPassword.text),
              child: spinnerOr('Open backup'),
            ),
          ],
        );

      case _Step.name:
        return page(
          back: () => _go(cloud.user != null || !cloud.configured || _restored != null ? _Step.intro : _Step.account),
          top: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 16),
            if (_restored != null) ...[
              NoticeBanner(icon: Icons.check_circle_rounded, title: 'Backup restored', subtitle: _restored!, tone: Tone.good),
              const SizedBox(height: 20),
            ],
            Text('What should we call you?', style: t.headlineMedium),
            const SizedBox(height: 8),
            Text('Used to greet you. You can change it in Settings.', style: TextStyle(color: c.muted)),
            const SizedBox(height: 24),
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Your name'),
              onSubmitted: (_) => _go(_Step.pin),
            ),
          ]),
          actions: [FilledButton(onPressed: () => _go(_Step.pin), child: const Text('Continue'))],
        );

      case _Step.pin:
      case _Step.confirm:
        final confirming = _step == _Step.confirm;
        return page(
          back: () => _go(confirming ? _Step.pin : _Step.name),
          top: Column(children: [
            const SizedBox(height: 8),
            Text(confirming ? 'Enter it again' : 'Create a PIN', style: t.headlineMedium),
            const SizedBox(height: 8),
            Text(
              confirming
                  ? 'Just to be sure.'
                  : (cloud.user != null
                      ? "You'll use it to open RecKip Vault on every device. It also encrypts your data before it leaves the phone."
                      : "You'll use it every time you open RecKip Vault."),
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, height: 1.45),
            ),
            if (!confirming && cloud.user != null) ...[
              const SizedBox(height: 10),
              Text('6 digits: it also protects your data in the cloud.', style: TextStyle(color: c.muted, fontSize: 13)),
            ],
            if (!confirming && cloud.user == null) ...[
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
            if (_busy)
              const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())
            else
              PinPad(
                key: ValueKey('$_step-$_len'),
                length: _len,
                error: _error,
                onComplete: (pin) {
                  if (!confirming) {
                    _first = pin;
                    _go(_Step.confirm);
                  } else {
                    _newPin(pin);
                  }
                },
              ),
          ]),
          actions: [
            if (_error != null && Settings.instance.hasPin)
              TextButton(
                onPressed: () async {
                  await cloud.signOut();
                  await _bioOrFinish();
                },
                child: const Text('Continue without sync'),
              ),
          ],
        );

      case _Step.approval:
        return page(top: const ApprovalView());

      case _Step.drive:
        final hint = cloud.driveAccountHint;
        return page(
          top: Column(children: [
            const SizedBox(height: 24),
            const IconTile(icon: Icons.add_to_drive_rounded, size: 72),
            const SizedBox(height: 22),
            Text('Connect Google Drive', style: t.headlineMedium, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            Text(
              'RecKip Vault keeps your records and files in a private RecKip Vault folder in your own Google Drive, encrypted with your PIN. '
              'Only RecKip Vault can see that folder.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, height: 1.5),
            ),
            if (hint != null && hint.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Use the Google account $hint.', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
            error(),
          ]),
          actions: [
            FilledButton.icon(
              onPressed: _busy || !GoogleAuth.available
                  ? null
                  : () => _run(() async {
                        await cloud.connectDrive();
                        await _bioOrFinish();
                      }),
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Icon(Icons.add_to_drive_rounded),
              label: const Text('Connect Google Drive'),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _busy ? null : _bioOrFinish, child: const Text('Not now')),
          ],
        );

      case _Step.bio:
        return page(
          top: Column(children: [
            const SizedBox(height: 40),
            IconTile(icon: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS ? Icons.face_rounded : Icons.fingerprint_rounded, size: 96),
            const SizedBox(height: 28),
            Text('Unlock with $biometricName?', style: t.headlineMedium, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            Text('Open RecKip Vault with $biometricName instead of typing your PIN every time. You can change this in Settings.',
                textAlign: TextAlign.center, style: TextStyle(color: c.muted, height: 1.5)),
          ]),
          actions: [
            FilledButton(
              onPressed: () async {
                if (await biometricUnlock('Turn on $biometricName for RecKip Vault')) await Settings.instance.setBiometric(true);
                await _finish();
              },
              child: Text('Use $biometricName'),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _finish, child: const Text('Not now')),
          ],
        );
    }
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../cloud/cloud_sync.dart';
import '../../cloud/devices.dart';
import '../../cloud/drive_backups.dart';
import '../../cloud/firebase_rest.dart';
import '../../cloud/google_auth.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/backup.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../lock/pin_pad.dart';
import 'approval_view.dart';

String _ago(DateTime? t) {
  if (t == null) return 'Not yet';
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return fmtDate(t);
}

String _size(int b) => b < 1024 * 1024 ? '${(b / 1024).ceil()} KB' : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

/// Asks for a PIN in a dialog. Returns null when cancelled.
Future<String?> askPin(BuildContext context, {required String title, required String message, required int length, String? error}) {
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(message, style: TextStyle(color: c.c.muted)),
          const SizedBox(height: 16),
          PinPad(length: length, error: error, onComplete: (pin) => Navigator.pop(c, pin)),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))],
    ),
  );
}

/// Settings → Account and sync.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = CloudSync.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Account and sync')),
      body: ListenableBuilder(
        listenable: cloud,
        builder: (context, _) => switch (cloud.status) {
          CloudStatus.notConfigured => const _NotConfigured(),
          CloudStatus.signedOut => const _SignIn(),
          CloudStatus.needsPin => const _PinStep(),
          CloudStatus.needsApproval => const PageBody(children: [ApprovalView()]),
          CloudStatus.needsDrive => const _DriveStep(),
          _ => const _Connected(),
        },
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget point(IconData i, String t) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 20, color: c.accent),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(color: c.muted, height: 1.4))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const IconTile(icon: Icons.sync_lock_rounded, size: 52),
      const SizedBox(height: 14),
      Text('Keep RecKip Vault on all your devices', style: Theme.of(context).textTheme.titleLarge),
      point(Icons.devices_rounded, 'Your records, files, notes and cards on your phone, tablet and the web app.'),
      point(Icons.lock_rounded, 'Encrypted with your PIN before it leaves this device. Nobody else can read it, not even us.'),
      point(Icons.add_to_drive_rounded, 'Stored in your own Google Drive, in a private RecKip Vault folder. You keep your data.'),
    ]);
  }
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();

  @override
  Widget build(BuildContext context) => PageBody(children: const [
        _Intro(),
        SizedBox(height: 20),
        NoticeBanner(
          icon: Icons.info_outline_rounded,
          title: 'Sign-in is coming soon',
          subtitle: "This version doesn't have sign-in set up yet. Everything works on this device, and Back up and restore moves your data.",
          tone: Tone.accent,
        ),
      ]);
}

// ---------------------------------------------------------------- sign in
class _SignIn extends StatefulWidget {
  const _SignIn();

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _create = false;
  bool _busy = false;
  bool _hide = true;
  String? _error = CloudSync.instance.error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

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

  void _submit() {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return;
    }
    _run(() => CloudSync.instance.signInWithEmail(_email.text, _password.text, create: _create));
  }

  Future<void> _forgot() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _error = 'Enter your email first, then tap Forgot password.');
      return;
    }
    await _run(() async {
      await CloudSync.instance.resetPassword(_email.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Password reset email sent to ${_email.text.trim()}')));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final form = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Sign in')),
          ButtonSegment(value: true, label: Text('Create account')),
        ],
        selected: {_create},
        onSelectionChanged: (s) => setState(() {
          _create = s.first;
          _error = null;
        }),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        decoration: const InputDecoration(labelText: 'Email'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _password,
        obscureText: _hide,
        autofillHints: [_create ? AutofillHints.newPassword : AutofillHints.password],
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: 'Password',
          helperText: _create ? 'At least 6 characters' : null,
          suffixIcon: IconButton(
            icon: Icon(_hide ? Icons.visibility_rounded : Icons.visibility_off_rounded),
            onPressed: () => setState(() => _hide = !_hide),
          ),
        ),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: c.bad))),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _busy ? null : _submit,
        child: _busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
            : Text(_create ? 'Create account' : 'Sign in'),
      ),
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
          onPressed: _busy ? null : () => _run(CloudSync.instance.signInWithGoogle),
          icon: const Icon(Icons.account_circle_rounded),
          label: const Text('Continue with Google'),
        ),
      ],
    ]);

    return PageBody(children: [
      LayoutBuilder(builder: (context, box) {
        final card = Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
          child: AutofillGroup(child: form),
        );
        if (box.maxWidth < 860) return Column(children: [const _Intro(), const SizedBox(height: 22), card]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Expanded(child: _Intro()),
          const SizedBox(width: 40),
          Expanded(child: card),
        ]);
      }),
    ]);
  }
}

// ---------------------------------------------------------------- PIN
class _PinStep extends StatefulWidget {
  const _PinStep();

  @override
  State<_PinStep> createState() => _PinStepState();
}

class _PinStepState extends State<_PinStep> {
  bool _busy = false;
  String? _error;
  int _attempt = 0;

  Future<void> _connect(String pin) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await CloudSync.instance.connect(pin);
      if (!ok && mounted) {
        setState(() {
          _attempt++;
          _error = CloudSync.instance.remoteExists
              ? "That isn't this account's PIN. Use the PIN from your other device."
              : "That isn't your RecKip Vault PIN.";
        });
      }
    } on CloudError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = CloudSync.instance;
    final existing = cloud.remoteExists;
    return PageBody(children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(children: [
            const SizedBox(height: 8),
            const IconTile(icon: Icons.key_rounded, size: 56),
            const SizedBox(height: 16),
            Text(existing ? 'Enter your RecKip Vault PIN' : 'Turn on sync', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              existing
                  ? '${cloud.user?.email ?? 'This account'} already has RecKip Vault data. Enter the PIN you use on your other device. '
                      'It becomes this device\'s PIN too, and both sets of records are combined.'
                  : 'Enter your PIN. Your data is encrypted with it before it leaves this device.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, height: 1.45),
            ),
            const SizedBox(height: 22),
            if (_busy)
              const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())
            else
              PinPad(
                key: ValueKey(_attempt),
                length: existing ? cloud.remotePinLength : Settings.instance.pinLength,
                error: _error,
                onComplete: _connect,
              ),
            const SizedBox(height: 12),
            TextButton(onPressed: _busy ? null : cloud.signOut, child: const Text('Use a different account')),
          ]),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- Drive
class _DriveStep extends StatefulWidget {
  const _DriveStep();

  @override
  State<_DriveStep> createState() => _DriveStepState();
}

class _DriveStepState extends State<_DriveStep> {
  bool _busy = false;
  String? _error = CloudSync.instance.error;

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await CloudSync.instance.connectDrive();
    } on CloudError catch (e) {
      if (e.code != 'cancelled' && mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = CloudSync.instance;
    final hint = cloud.driveAccountHint ?? cloud.driveAccount;
    final again = cloud.driveAccount != null;
    return PageBody(children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(children: [
            const SizedBox(height: 8),
            const IconTile(icon: Icons.add_to_drive_rounded, size: 56),
            const SizedBox(height: 16),
            Text(again ? 'Reconnect Google Drive' : 'Connect Google Drive', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'RecKip Vault keeps your records, notes and files in a private RecKip Vault folder in your own Google Drive, '
              'encrypted with your PIN. Only RecKip Vault can see that folder, and only your devices can open what\'s in it.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, height: 1.45),
            ),
            if (hint != null && hint.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Use the Google account $hint.', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: c.bad))),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _busy || !GoogleAuth.available ? null : _connect,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
                  : const Icon(Icons.add_to_drive_rounded),
              label: Text(again ? 'Reconnect Google Drive' : 'Connect Google Drive'),
            ),
            if (!GoogleAuth.available)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('Google sign-in is not available in this version of the app.', style: TextStyle(color: c.muted)),
              ),
            const SizedBox(height: 12),
            TextButton(onPressed: _busy ? null : cloud.signOut, child: const Text('Sign out')),
          ]),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- signed in
class _Connected extends ConsumerStatefulWidget {
  const _Connected();

  @override
  ConsumerState<_Connected> createState() => _ConnectedState();
}

class _ConnectedState extends ConsumerState<_Connected> {
  List<DriveFile>? _backups;
  bool _driveBusy = false;
  String? _driveError;

  @override
  void initState() {
    super.initState();
    CloudSync.instance.refreshDevices();
  }

  Future<void> _drive(Future<void> Function() job) async {
    setState(() {
      _driveBusy = true;
      _driveError = null;
    });
    try {
      await job();
    } on CloudError catch (e) {
      if (e.code != 'cancelled' && mounted) setState(() => _driveError = e.message);
    } catch (e) {
      if (mounted) setState(() => _driveError = '$e');
    } finally {
      if (mounted) setState(() => _driveBusy = false);
    }
  }

  Future<void> _backUp() => _drive(() async {
        final f = await DriveBackups.backUp();
        _backups = await DriveBackups.list();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Backed up to Google Drive (${_size(f.size)})')));
      });

  Future<void> _restore(DriveFile f) async {
    Map<String, dynamic>? doc;
    String? pin;
    await _drive(() async {
      while (doc == null) {
        try {
          doc = await DriveBackups.download(f.id, pin: pin);
        } on WrongBackupPin catch (e) {
          if (!mounted) return;
          pin = await askPin(
            context,
            title: 'PIN for this backup',
            message: 'This backup was made with a different PIN. Enter the PIN you had then.',
            length: e.length,
            error: e.needed ? null : "That PIN didn't open it.",
          );
          if (pin == null) return;
        }
      }
    });
    if (doc == null || !mounted) return;
    final summary = Backup.summarize(doc!);
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text('${summary.describe}\nMade ${fmtDate(f.created)}\n\n'
            'Add to what\'s here keeps your current data and adds or updates items from the backup. '
            'Replace everything deletes what\'s here first, on all your synced devices.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, 'replace'), child: const Text('Replace everything')),
          FilledButton(onPressed: () => Navigator.pop(c, 'merge'), child: const Text('Add to what\'s here')),
        ],
      ),
    );
    if (choice == null) return;
    await _drive(() async {
      await Backup.restore(doc!, replace: choice == 'replace');
      refreshAll(ref);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Restored ${summary.describe}')));
    });
  }

  Future<void> _adoptPin() async {
    String? error;
    while (true) {
      final pin = await askPin(
        context,
        title: 'Enter your new PIN',
        message: 'Your RecKip Vault PIN was changed on another device. Enter it so this device uses the same PIN.',
        length: CloudSync.instance.remotePinLength,
        error: error,
      );
      if (pin == null) return;
      if (await CloudSync.instance.adoptAccountPin(pin)) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PIN updated on this device')));
        return;
      }
      error = "That isn't the new PIN.";
    }
  }

  Future<void> _decide(DeviceEntry d) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Approve ${d.name}?'),
        content: const Text('It will be able to open your RecKip Vault records. If you didn\'t just sign in on it, decline, '
            'then change your password.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Later')),
          TextButton(onPressed: () => Navigator.pop(c, 'decline'), child: const Text("This wasn't me")),
          FilledButton(onPressed: () => Navigator.pop(c, 'approve'), child: const Text('Approve')),
        ],
      ),
    );
    final cloud = CloudSync.instance;
    if (choice == 'approve') await cloud.approveDevice(d);
    if (choice == 'decline') {
      await cloud.declineDevice(d);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Declined. Change your password (Account → Change password) to keep your account safe.')));
      }
    }
  }

  Future<void> _signOutDevice(DeviceEntry d, {required bool erase}) async {
    final ok = await confirm(
      context,
      title: erase ? 'Sign out and erase ${d.name}?' : 'Sign out ${d.name}?',
      message: erase
          ? 'Next time it connects, it signs out and erases everything stored on it. Use this for a lost or stolen device.'
          : 'Next time it connects, it signs out of your account. Its own copy stays on it.',
      action: erase ? 'Sign out and erase' : 'Sign out',
    );
    if (ok) await CloudSync.instance.signOutDevice(d, erase: erase);
  }

  Future<void> _chooseUsername() async {
    final ctrl = TextEditingController();
    String? error;
    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Choose your username'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('People type it to share a profile with you. It can\'t be changed later.', style: TextStyle(color: c.c.muted)),
              const SizedBox(height: 14),
              TextField(
                controller: ctrl,
                autofocus: true,
                autocorrect: false,
                decoration: InputDecoration(labelText: 'Username', prefixText: '@', errorText: error, helperText: 'Letters, numbers, dots and underscores'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setD(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await CloudSync.instance.claimUsername(ctrl.text);
                        if (c.mounted) Navigator.pop(c);
                      } on CloudError catch (e) {
                        setD(() => error = e.message);
                      } finally {
                        if (c.mounted) setD(() => busy = false);
                      }
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _deleteAccount() async {
    final ok = await confirm(
      context,
      title: 'Delete your RecKip Vault account?',
      message: 'Deletes your sign-in, your username, everything you share with others and your synced copy in Google Drive. '
          'Your records stay on this device. This can\'t be undone.',
      action: 'Delete account',
    );
    if (!ok) return;
    try {
      await CloudSync.instance.deleteAccount();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Account deleted. Your records are still on this device.')));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _deleteCloud() async {
    final ok = await confirm(
      context,
      title: 'Delete your cloud copy?',
      message: 'Removes your encrypted data from the cloud and signs you out. Everything stays on this device. '
          'Other devices keep what they have but stop syncing.',
    );
    if (!ok) return;
    try {
      await CloudSync.instance.deleteCloudCopy();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = CloudSync.instance;
    final u = cloud.user;
    final (IconData icon, Tone tone, String title, String sub) = switch (cloud.status) {
      CloudStatus.syncing => (Icons.sync_rounded, Tone.accent, 'Syncing…', cloud.step ?? 'Last synced ${_ago(cloud.lastSync).toLowerCase()}'),
      CloudStatus.error => (Icons.sync_problem_rounded, Tone.bad, 'Sync problem', cloud.error ?? 'Will retry automatically.'),
      _ => (
          Icons.cloud_done_rounded,
          cloud.failedUploads > 0 ? Tone.warn : Tone.good,
          'Up to date',
          'Last synced ${_ago(cloud.lastSync).toLowerCase()}'
              '${cloud.failedUploads > 0 ? '  ·  ${cloud.failedUploads} file(s) will be sent next time' : ''}'
        ),
    };
    final (fg, _) = toneColors(context, tone);

    return PageBody(children: [
      Group(children: [
        AppRow(
          leading: CircleAvatar(
            backgroundColor: c.accentSoft,
            child: Text((u?.email.isNotEmpty ?? false) ? u!.email[0].toUpperCase() : '?',
                style: TextStyle(color: c.accentInk, fontWeight: FontWeight.w700)),
          ),
          title: u?.email ?? '',
          subtitle: u?.provider == 'google.com' ? 'Signed in with Google' : 'Signed in with email',
        ),
        AppRow(
          leading: const IconTile(icon: Icons.add_to_drive_rounded, size: 34),
          title: 'Stored in Google Drive',
          subtitle: '${cloud.driveAccount ?? ''}  ·  private RecKip Vault folder, encrypted',
        ),
        AppRow(
          leading: const IconTile(icon: Icons.alternate_email_rounded, size: 34),
          title: cloud.username == null ? 'Choose your username' : '@${cloud.username}',
          subtitle: cloud.username == null
              ? 'So people can share profiles with you'
              : 'Your username. People share profiles with you by it.',
          chevron: cloud.username == null,
          onTap: cloud.username == null ? _chooseUsername : null,
        ),
        AppRow(
          leading: const IconTile(icon: Icons.group_rounded, size: 34),
          title: 'Sharing',
          subtitle: 'Profiles you share, and profiles shared with you',
          chevron: true,
          onTap: () => context.push('/settings/sharing'),
        ),
        AppRow(
          leading: IconTile(icon: icon, size: 34, color: fg),
          title: title,
          subtitle: sub,
          trailing: TextButton(
            onPressed: cloud.status == CloudStatus.syncing ? null : cloud.syncNow,
            child: const Text('Sync now'),
          ),
        ),
        AppRow(
          leading: const IconTile(icon: Icons.receipt_long_rounded, size: 34),
          title: 'Sync details',
          subtitle: 'What sync did recently, step by step',
          chevron: true,
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => const _SyncDetails(),
          ),
        ),
      ]),
      for (final d in cloud.waitingDevices) ...[
        const SizedBox(height: 12),
        NoticeBanner(
          icon: Icons.phonelink_lock_rounded,
          title: '${d.name} wants to sign in',
          subtitle: 'Approve it only if it was you. Tap to approve or decline.',
          tone: Tone.warn,
          onTap: () => _decide(d),
        ),
      ],
      if (cloud.pinTooShort) ...[
        const SizedBox(height: 12),
        NoticeBanner(
          icon: Icons.pin_rounded,
          title: 'Use a 6-digit PIN',
          subtitle: 'Your PIN also protects your data in the cloud, and 4 digits are too easy to guess. Tap to change it.',
          tone: Tone.warn,
          onTap: () => context.push('/settings/pin'),
        ),
      ],
      if (cloud.pinChangedElsewhere) ...[
        const SizedBox(height: 12),
        NoticeBanner(
          icon: Icons.key_rounded,
          title: 'Your PIN was changed on another device',
          subtitle: 'Tap to enter it, so this device uses the same PIN.',
          onTap: _adoptPin,
        ),
      ],
      if (cloud.skippedFiles > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            '${cloud.skippedFiles} ${cloud.skippedFiles == 1 ? 'file is' : 'files are'} over 50 MB and stay on this device only '
            '(they are still in your backup files).',
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
        child: Text('Changes sync automatically through your Google Drive. Everything is encrypted with your PIN before upload.',
            style: TextStyle(color: c.muted, fontSize: 13)),
      ),
      SectionLabel('Your devices  ·  ${cloud.devices.length}'),
      Group(children: [
        for (final d in cloud.devices)
          AppRow(
            leading: IconTile(
              icon: switch (d.platform) {
                'android' || 'ios' => Icons.smartphone_rounded,
                'web' => Icons.language_rounded,
                _ => Icons.devices_rounded,
              },
              size: 34,
              color: d.pending ? c.warn : null,
            ),
            title: d.id == cloud.thisDevice?.id ? '${d.name}  (this device)' : d.name,
            subtitle: d.pending
                ? 'Waiting for approval'
                : d.status == 'approved'
                    ? 'Last active ${_ago(d.lastSeen).toLowerCase()}'
                    : d.status == 'erase'
                        ? 'Will be signed out and erased'
                        : 'Will be signed out',
            trailing: d.id == cloud.thisDevice?.id || !(d.pending || d.approved)
                ? null
                : PopupMenuButton<String>(
                    onSelected: (v) => switch (v) {
                      'approve' => cloud.approveDevice(d),
                      'decline' => cloud.declineDevice(d),
                      'signout' => _signOutDevice(d, erase: false),
                      _ => _signOutDevice(d, erase: true),
                    },
                    itemBuilder: (_) => [
                      if (d.pending) const PopupMenuItem(value: 'approve', child: Text('Approve')),
                      if (d.pending) const PopupMenuItem(value: 'decline', child: Text('Decline')),
                      if (d.approved) const PopupMenuItem(value: 'signout', child: Text('Sign out')),
                      if (d.approved) const PopupMenuItem(value: 'erase', child: Text('Sign out and erase its data')),
                    ],
                  ),
          ),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text('A new device needs approval from one of these. You get an alert when one signs in.',
            style: TextStyle(color: c.muted, fontSize: 13)),
      ),
      const SectionLabel('Google Drive backups'),
      Group(children: [
        AppRow(
          leading: const IconTile(icon: Icons.add_to_drive_rounded, size: 34),
          title: 'Back up now',
          subtitle: 'Encrypted, in RecKip Vault\'s private folder in your Google Drive. The newest 10 are kept.',
          trailing: _driveBusy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : null,
          onTap: _driveBusy ? null : _backUp,
        ),
        AppRow(
          leading: const IconTile(icon: Icons.restore_rounded, size: 34),
          title: _backups == null ? 'Show backups' : 'Refresh list',
          chevron: true,
          onTap: _driveBusy ? null : () => _drive(() async => _backups = await DriveBackups.list()),
        ),
        for (final f in _backups ?? const <DriveFile>[])
          AppRow(
            leading: Icon(Icons.description_rounded, color: c.muted),
            title: fmtDate(f.created),
            subtitle: '${TimeOfDay.fromDateTime(f.created).format(context)}  ·  ${_size(f.size)}',
            trailing: const Text('Restore'),
            onTap: _driveBusy ? null : () => _restore(f),
          ),
        if (_backups != null && _backups!.isEmpty) const AppRow(title: 'No backups in Google Drive yet'),
      ]),
      if (_driveError != null) Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 0), child: Text(_driveError!, style: TextStyle(color: c.bad))),
      const SectionLabel('Account'),
      Group(children: [
        if (u?.provider != 'google.com')
          AppRow(
            leading: const IconTile(icon: Icons.password_rounded, size: 34),
            title: 'Change password',
            subtitle: 'We email you a link to set a new one',
            onTap: () async {
              try {
                await cloud.resetPassword(u!.email);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Password reset link sent to ${u.email}')));
                }
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        AppRow(
          leading: const IconTile(icon: Icons.logout_rounded, size: 34),
          title: 'Sign out',
          subtitle: 'Your data stays on this device',
          onTap: cloud.signOut,
        ),
        AppRow(
          leading: const IconTile(icon: Icons.cloud_off_rounded, size: 34, danger: true),
          title: 'Delete cloud copy',
          titleColor: c.bad,
          subtitle: 'Remove your encrypted data from the cloud',
          onTap: _deleteCloud,
        ),
        AppRow(
          leading: const IconTile(icon: Icons.person_remove_rounded, size: 34, danger: true),
          title: 'Delete account',
          titleColor: c.bad,
          subtitle: 'Your sign-in, username, shares and synced copy. This device keeps everything.',
          onTap: _deleteAccount,
        ),
      ]),
    ]);
  }
}

class _SyncDetails extends StatelessWidget {
  const _SyncDetails();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ListenableBuilder(
      listenable: CloudSync.instance,
      builder: (context, _) {
        final lines = CloudSync.instance.syncLog.reversed.toList();
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(children: [
                Expanded(child: Text('Sync details', style: Theme.of(context).textTheme.titleLarge)),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: CloudSync.instance.syncLog.join('\n')));
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy'),
                ),
                TextButton(
                  onPressed: CloudSync.instance.status == CloudStatus.syncing ? null : CloudSync.instance.syncNow,
                  child: const Text('Sync now'),
                ),
              ]),
            ),
            Expanded(
              child: lines.isEmpty
                  ? Center(child: Text('Nothing yet. Tap Sync now.', style: TextStyle(color: c.muted)))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      itemCount: lines.length,
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(lines[i], style: TextStyle(fontSize: 13, color: i == 0 ? c.ink : c.muted)),
                      ),
                    ),
            ),
          ]),
        );
      },
    );
  }
}

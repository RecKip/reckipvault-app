import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../cloud/cloud_sync.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/backup.dart';
import '../../data/local_db.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/photo_picker.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../lock/lock_gate.dart';
import '../lock/pin_pad.dart';

const appVersion = '0.2.0';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    biometricAvailable().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
  }

  String _lockLabel(int s) => switch (s) {
        0 => 'Immediately',
        60 => 'After 1 minute',
        300 => 'After 5 minutes',
        900 => 'After 15 minutes',
        _ => 'After ${s ~/ 60} minutes',
      };

  Future<void> _pickAutoLock(Settings s) async {
    final v = await _choose<int>('Lock RecKip Vault when it\'s in the background', [0, 60, 300, 900], s.autoLockSeconds, _lockLabel);
    if (v != null) await s.setAutoLockSeconds(v);
  }

  Future<void> _pickTheme(Settings s) async {
    final v = await _choose<ThemeMode>('Appearance', ThemeMode.values, s.themeMode, (m) => switch (m) {
          ThemeMode.system => 'Match device',
          ThemeMode.light => 'Light',
          ThemeMode.dark => 'Dark',
        });
    if (v != null) await s.setThemeMode(v);
  }

  Future<void> _pickHour(Settings s) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s.reminderHour, minute: 0));
    if (t != null) {
      await s.setReminderHour(t.hour);
      ref.invalidate(reminderSyncProvider);
    }
  }

  Future<T?> _choose<T>(String title, List<T> options, T current, String Function(T) label) => showModalBottomSheet<T>(
        context: context,
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(title, style: Theme.of(c).textTheme.titleLarge)),
              Group(children: [
                for (final o in options)
                  AppRow(
                    title: label(o),
                    trailing: o == current ? Icon(Icons.check_rounded, color: c.c.accent) : null,
                    onTap: () => Navigator.pop(c, o),
                  ),
              ]),
            ]),
          ),
        ),
      );

  Future<void> _erase(Settings s) async {
    final ok = await confirm(
      context,
      title: 'Erase everything?',
      message: 'This deletes every person, record, file, note and card on this device, and your PIN. '
          'It can\'t be undone. Make a backup first if you might need anything.',
      action: 'Erase',
    );
    if (!ok) return;
    await CloudSync.instance.signOut();
    await s.eraseEverything();
    refreshAll(ref);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final c = context.c;
    final last = Backup.lastBackup;
    final backupDays = last == null ? null : DateTime.now().difference(last).inDays;
    final bioLabel = defaultTargetPlatform == TargetPlatform.iOS ? 'Face ID' : 'Fingerprint unlock';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: PageBody(children: [
          const PageHeader(title: 'Settings'),
          const SizedBox(height: 12),

          // Profile card
          Material(
            color: c.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: c.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/settings/profile'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  _MeAvatar(radius: 30, fallback: s.initials),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.userName.isEmpty ? 'Add your name' : s.userName, style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 2),
                      Text(
                        [s.userEmail, s.userPhone].where((x) => x.isNotEmpty).join('  ·  ').ifEmpty('Your profile'),
                        style: TextStyle(color: c.muted, fontSize: 13.5),
                      ),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.muted),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: StatTile(value: '${LocalDb.profiles.length}', label: 'profiles')),
            const SizedBox(width: 10),
            Expanded(child: StatTile(value: '${LocalDb.records.length}', label: 'records')),
            const SizedBox(width: 10),
            Expanded(child: StatTile(value: '${LocalDb.files.length}', label: 'files')),
          ]),

          const SectionLabel('Preferences'),
          Group(children: [
            AppRow(
              leading: const IconTile(icon: Icons.category_rounded, size: 34),
              title: 'Record types',
              subtitle: 'Create, edit, delete and reorder',
              chevron: true,
              onTap: () => context.push('/settings/categories'),
            ),
            AppRow(
              leading: const IconTile(icon: Icons.dark_mode_rounded, size: 34),
              title: 'Appearance',
              subtitle: switch (s.themeMode) {
                ThemeMode.system => 'Match device',
                ThemeMode.light => 'Light',
                ThemeMode.dark => 'Dark',
              },
              chevron: true,
              onTap: () => _pickTheme(s),
            ),
            AppRow(
              leading: const IconTile(icon: Icons.notifications_active_rounded, size: 34),
              title: 'Reminder time',
              subtitle: kIsWeb
                  ? 'Phone notifications use this time'
                  : 'Expiry alerts arrive at ${TimeOfDay(hour: s.reminderHour, minute: 0).format(context)}',
              chevron: true,
              onTap: () => _pickHour(s),
            ),
          ]),

          const SectionLabel('Security'),
          Group(children: [
            AppRow(
              leading: const IconTile(icon: Icons.pin_rounded, size: 34),
              title: 'Change PIN',
              subtitle: '${s.pinLength}-digit PIN',
              chevron: true,
              onTap: () => context.push('/settings/pin'),
            ),
            if (_bioAvailable)
              AppRow(
                leading: IconTile(icon: defaultTargetPlatform == TargetPlatform.iOS ? Icons.face_rounded : Icons.fingerprint_rounded, size: 34),
                title: bioLabel,
                subtitle: 'Unlock without typing your PIN',
                trailing: Switch(
                  value: s.biometricEnabled,
                  onChanged: (on) async {
                    if (on && !await biometricUnlock('Turn on $biometricName for RecKip Vault')) return;
                    await s.setBiometric(on);
                  },
                ),
              ),
            AppRow(
              leading: const IconTile(icon: Icons.timer_rounded, size: 34),
              title: 'Auto-lock',
              subtitle: _lockLabel(s.autoLockSeconds),
              chevron: true,
              onTap: () => _pickAutoLock(s),
            ),
            AppRow(
              leading: const IconTile(icon: Icons.lock_rounded, size: 34),
              title: 'Lock now',
              onTap: () => LockGate.lockNow(context),
            ),
          ]),

          const SectionLabel('Account'),
          ListenableBuilder(
            listenable: CloudSync.instance,
            builder: (context, _) {
              final cloud = CloudSync.instance;
              final signedIn = cloud.user != null;
              final problem = cloud.status == CloudStatus.error ||
                  cloud.status == CloudStatus.needsDrive ||
                  cloud.status == CloudStatus.needsPin ||
                  cloud.status == CloudStatus.needsApproval ||
                  cloud.waitingDevices.isNotEmpty;
              return Group(children: [
                AppRow(
                  leading: IconTile(icon: signedIn ? Icons.account_circle_rounded : Icons.login_rounded, size: 34),
                  title: switch (cloud.status) {
                    CloudStatus.notConfigured => 'Account',
                    _ when !signedIn => 'Sign in or create an account',
                    _ => cloud.user!.email,
                  },
                  subtitle: switch (cloud.status) {
                    CloudStatus.notConfigured => 'Coming soon',
                    _ when !signedIn => 'Sync between devices, Google Drive storage and sharing',
                    _ => [
                        if (cloud.username != null) '@${cloud.username}',
                        cloud.user!.provider == 'google.com' ? 'Google account' : 'Email account',
                      ].join('  ·  '),
                  },
                  chevron: true,
                  onTap: () => context.push('/settings/account'),
                ),
                if (signedIn)
                  AppRow(
                    leading: IconTile(
                      icon: problem ? Icons.sync_problem_rounded : Icons.sync_rounded,
                      size: 34,
                      color: problem ? c.bad : null,
                    ),
                    title: 'Sync',
                    subtitle: switch (cloud.status) {
                      _ when cloud.waitingDevices.isNotEmpty => '${cloud.waitingDevices.first.name} is waiting for your approval',
                      CloudStatus.needsApproval => 'Waiting for approval from your other device',
                      CloudStatus.needsPin => 'Enter your PIN to finish turning on sync',
                      CloudStatus.needsDrive => 'Connect Google Drive to keep syncing',
                      CloudStatus.error => cloud.error ?? 'Sync problem',
                      CloudStatus.syncing => CloudSync.instance.step == null ? 'Syncing…' : 'Syncing: ${CloudSync.instance.step}',
                      _ => cloud.driveAccount == null ? 'On' : 'On  ·  stored in ${cloud.driveAccount}',
                    },
                    chevron: true,
                    onTap: () => context.push('/settings/account'),
                  ),
                if (signedIn)
                  AppRow(
                    leading: const IconTile(icon: Icons.add_to_drive_rounded, size: 34),
                    title: 'Google Drive backups',
                    subtitle: 'Back up now, or restore an earlier backup',
                    chevron: true,
                    onTap: () => context.push('/settings/account'),
                  ),
                AppRow(
                  leading: const IconTile(icon: Icons.group_rounded, size: 34),
                  title: 'Sharing',
                  subtitle: 'Profiles you share, and profiles shared with you',
                  chevron: true,
                  onTap: () => context.push('/settings/sharing'),
                ),
              ]);
            },
          ),

          const SectionLabel('Your data'),
          Group(children: [
            AppRow(
              leading: IconTile(
                icon: Icons.cloud_upload_rounded,
                size: 34,
                color: backupDays == null || backupDays > 30 ? c.warn : null,
              ),
              title: 'Back up to a file',
              subtitle: last == null ? 'No backup file yet' : 'Last backup ${fmtDate(last)}',
              trailing: backupDays == null || backupDays > 30 ? const AppBadge('Recommended', tone: Tone.warn) : null,
              chevron: backupDays != null && backupDays <= 30,
              onTap: () => context.push('/backup'),
            ),
            AppRow(
              leading: const IconTile(icon: Icons.delete_forever_rounded, size: 34, danger: true),
              title: 'Erase all data',
              titleColor: c.bad,
              subtitle: 'Remove everything from this ${kIsWeb ? 'browser' : 'device'}',
              onTap: () => _erase(s),
            ),
          ]),

          const SectionLabel('About'),
          Group(children: [
            AppRow(
              leading: const IconTile(icon: Icons.ios_share_rounded, size: 34, color: Color(0xFF534AB7)),
              title: 'Share RecKip Vault',
              subtitle: 'Invite someone to install it: QR code or link',
              chevron: true,
              onTap: () => context.push('/share-app'),
            ),
            AppRow(
              leading: const IconTile(icon: Icons.chat_bubble_rounded, size: 34, color: Color(0xFF185FA5)),
              title: 'Feedback & contact',
              subtitle: 'Send an idea, a problem or a question',
              chevron: true,
              onTap: () => context.push('/feedback'),
            ),
            AppRow(
              leading: const IconTile(icon: Icons.info_rounded, size: 34),
              title: 'RecKip Vault $appVersion',
              subtitle: 'Records are on this ${kIsWeb ? 'browser' : 'device'}; with an account, also encrypted in your own Google Drive.',
            ),
          ]),
          const SizedBox(height: 18),
          Text('Every record, for everyone you care about.',
              textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 12)),
        ]),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

// ------------------------------------------------------------------ your profile
class MyProfileScreen extends ConsumerStatefulWidget {
  const MyProfileScreen({super.key});

  @override
  ConsumerState<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends ConsumerState<MyProfileScreen> {
  final s = Settings.instance;
  late final _name = TextEditingController(text: s.userName);
  late final _email = TextEditingController(text: s.userEmail);
  late final _phone = TextEditingController(text: s.userPhone);

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await s.setUser(name: _name.text, email: _email.text, phone: _phone.text);
    final meId = await ProfilesRepository.ensureMe(_name.text);
    if (_name.text.trim().isNotEmpty) await ProfilesRepository().update(meId, {'full_name': _name.text.trim()});
    refreshAll(ref);
    if (mounted) context.pop();
  }

  Future<void> _photo() async {
    final meId = await ProfilesRepository.ensureMe(s.userName);
    final me = await ProfilesRepository().get(meId);
    if (!mounted) return;
    final choice = await choosePhoto(context, canRemove: me.avatarPath != null);
    if (choice == null) return;
    switch (choice) {
      case PhotoPicked(:final name, :final bytes):
        await ProfilesRepository().setAvatar(meId, name, bytes);
      case PhotoRemoved():
        await ProfilesRepository().removeAvatar(meId);
    }
    refreshAll(ref);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      appBar: AppBar(title: const Text('Your profile')),
      body: PageBody(padding: const EdgeInsets.fromLTRB(18, 8, 18, 40), children: [
        EditableAvatar(onTap: _photo, child: _MeAvatar(radius: 48, fallback: s.initials)),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
          child: Column(children: [
            TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 14),
            TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
            const SizedBox(height: 14),
            TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          ]),
        ),
        const SizedBox(height: 10),
        Text('Used to greet you and to fill in new business cards. It stays on this device.',
            style: TextStyle(color: c.muted, fontSize: 13)),
        const SizedBox(height: 20),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ]),
    );
  }
}

// ------------------------------------------------------------------ change PIN
class ChangePinScreen extends StatefulWidget {
  const ChangePinScreen({super.key});

  @override
  State<ChangePinScreen> createState() => _ChangePinScreenState();
}

enum _PinStep { current, next, confirm }

class _ChangePinScreenState extends State<ChangePinScreen> {
  final s = Settings.instance;
  _PinStep _step = _PinStep.current;
  String _next = '';
  String? _error;
  int _len = CloudSync.instance.user != null ? 6 : Settings.instance.pinLength;

  Future<void> _done(String pin) async {
    switch (_step) {
      case _PinStep.current:
        if (s.checkPin(pin)) {
          setState(() {
            _error = null;
            _step = _PinStep.next;
          });
        } else {
          setState(() => _error = 'That\'s not your current PIN.');
        }
      case _PinStep.next:
        setState(() {
          _next = pin;
          _error = null;
          _step = _PinStep.confirm;
        });
      case _PinStep.confirm:
        if (pin != _next) {
          setState(() {
            _error = 'The PINs don\'t match. Start again.';
            _step = _PinStep.next;
          });
          return;
        }
        await s.setPin(pin);
        await CloudSync.instance.pinChanged(pin);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PIN changed')));
          context.pop();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final title = switch (_step) {
      _PinStep.current => 'Enter your current PIN',
      _PinStep.next => 'Choose a new PIN',
      _PinStep.confirm => 'Enter the new PIN again',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Change PIN')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 14),
            if (_step == _PinStep.next)
              if (CloudSync.instance.user != null)
                Text('With sync on, your PIN must be 6 digits: it also protects your data in the cloud.',
                    textAlign: TextAlign.center, style: TextStyle(color: context.c.muted, fontSize: 13))
              else
              SegmentedButton<int>(
                segments: const [ButtonSegment(value: 4, label: Text('4 digits')), ButtonSegment(value: 6, label: Text('6 digits'))],
                selected: {_len},
                onSelectionChanged: (v) => setState(() => _len = v.first),
              )
            else
              Text(' ', style: TextStyle(color: c.muted)),
            const SizedBox(height: 22),
            PinPad(
              key: ValueKey('$_step-$_len'),
              length: _step == _PinStep.current ? s.pinLength : _len,
              error: _error,
              onComplete: _done,
            ),
          ]),
        ),
      ),
    );
  }
}

/// Your picture (from your own profile), or your initials.
class _MeAvatar extends ConsumerWidget {
  const _MeAvatar({required this.radius, required this.fallback});
  final double radius;
  final String fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meId = ProfilesRepository.meId;
    final me = (ref.watch(profilesProvider).valueOrNull ?? const <Profile>[]).where((p) => p.id == meId).firstOrNull;
    if (me?.avatarPath != null) return PersonAvatar(profile: me!, radius: radius);
    return CircleAvatar(
      radius: radius,
      backgroundColor: c.accentSoft,
      child: Text(fallback, style: TextStyle(fontFamily: headingFont, fontSize: radius * 0.7, fontWeight: FontWeight.w700, color: c.accentInk)),
    );
  }
}

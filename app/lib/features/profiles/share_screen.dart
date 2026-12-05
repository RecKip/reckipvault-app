import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../sharing/sharing_screen.dart';
import '../../core/file_actions.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/profile_share.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// Choose what to share from a profile and make a share file.
class ShareProfileScreen extends ConsumerStatefulWidget {
  const ShareProfileScreen({super.key, required this.profileId});
  final String profileId;

  @override
  ConsumerState<ShareProfileScreen> createState() => _ShareProfileScreenState();
}

class _ShareProfileScreenState extends ConsumerState<ShareProfileScreen> {
  ShareOptions? _o;
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _create(Profile p, Rect? origin) async {
    final o = _o!;
    if (o.recordIds.isEmpty && !o.details) {
      showError(context, 'Choose at least one record to share.');
      return;
    }
    if (o.sensitive && _password.text.trim().length < 6) {
      showError(context, 'Sensitive details are included. Set a password of at least 6 characters.');
      return;
    }
    setState(() => _busy = true);
    try {
      o.password = _password.text;
      final bytes = await ProfileShare.export(p.id, o, sharedBy: Settings.instance.userName.isEmpty ? 'A RecKip Vault user' : Settings.instance.userName);
      final safe = p.fullName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
      await shareFile(bytes, '$safe.reckipvault', 'application/octet-stream', origin: origin);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final profile = ref.watch(profileProvider(widget.profileId));
    final records = ref.watch(recordsForProfileProvider(widget.profileId)).valueOrNull ?? const <VaultRecord>[];
    final cats = ref.watch(categoryByIdProvider);
    _o ??= records.isEmpty ? null : ShareOptions(recordIds: {for (final r in records) r.id});
    final o = _o ?? ShareOptions(recordIds: {});

    Widget toggle(IconData icon, String title, String sub, bool value, ValueChanged<bool> on, {bool warn = false}) => AppRow(
          leading: IconTile(icon: icon, size: 34, color: warn && value ? c.warn : null),
          title: title,
          subtitle: sub,
          trailing: Switch(value: value, onChanged: (v) => setState(() => on(v))),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Share profile')),
      body: AsyncView<Profile>(
        value: profile,
        builder: (p) => PageBody(padding: const EdgeInsets.fromLTRB(18, 8, 18, 40), children: [
          Row(children: [
            PersonAvatar(profile: p, radius: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.fullName, style: Theme.of(context).textTheme.titleLarge),
                Text('Share live with another RecKip Vault user, or send a one-time file.',
                    style: TextStyle(color: c.muted, fontSize: 13)),
              ]),
            ),
          ]),
          const SectionLabel('Share with a RecKip Vault user'),
          LiveShareSection(profileId: p.id),
          const SectionLabel('Or send a one-time file'),
          Text('Makes a file you can send on WhatsApp, email or AirDrop. They import it into their RecKip Vault; it doesn\'t update later.',
              style: TextStyle(color: c.muted, fontSize: 13)),
          const SectionLabel('What to include in the file'),
          Group(children: [
            toggle(Icons.badge_rounded, 'Profile details', 'Date of birth, blood group, emergency contact', o.details, (v) => o.details = v),
            toggle(Icons.lock_open_rounded, 'Sensitive details', 'Numbers, passwords and PINs, sensitive notes', o.sensitive, (v) => o.sensitive = v, warn: true),
            toggle(Icons.attach_file_rounded, 'Attached files', 'Photos and documents on the chosen records', o.files, (v) => o.files = v),
            toggle(Icons.sticky_note_2_rounded, 'Notes', 'Notes written about this profile', o.notes, (v) => o.notes = v),
            toggle(Icons.account_circle_rounded, 'Profile picture', '', o.photo, (v) => o.photo = v),
          ]),
          if (!o.sensitive)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text('Numbers like passport, account and card numbers, and any passwords, are left out.',
                  style: TextStyle(color: c.muted, fontSize: 13)),
            ),
          SectionLabel('Records  ·  ${o.recordIds.length} of ${records.length}',
              trailing: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: EdgeInsets.zero),
                onPressed: () => setState(() => o.recordIds.length == records.length
                    ? o.recordIds.clear()
                    : o.recordIds.addAll(records.map((r) => r.id))),
                child: Text(o.recordIds.length == records.length ? 'Select none' : 'Select all'),
              )),
          if (records.isEmpty)
            Group(children: [Padding(padding: const EdgeInsets.all(16), child: Text('No records yet.', style: TextStyle(color: c.muted)))])
          else
            Group(children: [
              for (final r in records)
                AppRow(
                  leading: CategoryIcon(category: cats[r.categoryId], size: 36),
                  title: r.title,
                  subtitle: cats[r.categoryId]?.name,
                  trailing: Checkbox(
                    value: o.recordIds.contains(r.id),
                    onChanged: (v) => setState(() => v == true ? o.recordIds.add(r.id) : o.recordIds.remove(r.id)),
                  ),
                  onTap: () => setState(() => o.recordIds.contains(r.id) ? o.recordIds.remove(r.id) : o.recordIds.add(r.id)),
                ),
            ]),
          const SectionLabel('Protect with a password'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _password,
                obscureText: !_showPassword,
                decoration: InputDecoration(
                  labelText: o.sensitive ? 'Password (required)' : 'Password (optional)',
                  suffixIcon: IconButton(
                    icon: Icon(_showPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                    onPressed: () => setState(() => _showPassword = !_showPassword),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text('The file is encrypted (AES-256). Tell the other person the password separately, for example by phone.',
                  style: TextStyle(color: c.muted, fontSize: 13)),
            ]),
          ),
          const SizedBox(height: 20),
          Builder(
            builder: (b) => FilledButton.icon(
              onPressed: _busy || _o == null
                  ? null
                  : () {
                      final box = b.findRenderObject() as RenderBox?;
                      _create(p, box == null ? null : box.localToGlobal(Offset.zero) & box.size);
                    },
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.ios_share_rounded),
              label: const Text('Create share file'),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Picks a .reckipvault file, asks for its password if it has one, shows what's
/// inside and imports it. Returns the new profile id.
Future<String?> importSharedProfile(BuildContext context, WidgetRef ref) async {
  final res = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
  final bytes = res?.files.firstOrNull?.bytes;
  if (bytes == null || !context.mounted) return null;

  Map<String, dynamic>? doc;
  String? password;
  while (doc == null) {
    try {
      doc = await ProfileShare.read(bytes, password: password);
    } on NeedsPassword {
      password = await _askPassword(context, null);
      if (password == null) return null;
    } on WrongPassword catch (e) {
      if (!context.mounted) return null;
      password = await _askPassword(context, e.toString());
      if (password == null) return null;
    } on FormatException catch (e) {
      if (context.mounted) showError(context, e.message);
      return null;
    }
    if (!context.mounted) return null;
  }

  final s = ProfileShare.summarize(doc);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Import ${s.name}?'),
      content: Text(
        'Shared by ${s.sharedBy}${s.sharedAt == null ? '' : ' on ${fmtDate(s.sharedAt)}'}.\n'
        '${s.records} records, ${s.files} files, ${s.notes} notes.\n\n'
        'If you imported this profile before, the old copy is replaced.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Import')),
      ],
    ),
  );
  if (ok != true) return null;
  final id = await ProfileShare.import(doc);
  refreshAll(ref);
  return id;
}

Future<String?> _askPassword(BuildContext context, String? error) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('This file is protected'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error, style: TextStyle(color: c.c.bad))),
        TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Password'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Open')),
      ],
    ),
  );
}

/// Banner on profiles that came from someone else.
class SharedBanner extends StatelessWidget {
  const SharedBanner({super.key, required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context) => NoticeBanner(
        icon: Icons.move_to_inbox_rounded,
        tone: Tone.accent,
        title: 'Shared by ${profile.sharedBy}',
        subtitle: '${profile.sharedAt == null ? '' : 'Received ${fmtDate(profile.sharedAt)}. '}Import a newer file from them to update it.',
      );
}

void openShare(BuildContext context, String profileId) => context.push('/profiles/$profileId/share');

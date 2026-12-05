import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../cloud/cloud_sync.dart';
import '../../cloud/firebase_rest.dart';
import '../../cloud/share_sync.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

String _role(ShareInfo s) => s.claimed
    ? 'Claimed as their own profile · both of you can edit'
    : s.claimable
        ? 'Their own profile · waiting for them to claim it'
        : s.canEdit
            ? 'Can edit'
            : (s.hideSensitive ? 'View only, no sensitive details' : 'View only');

/// "Share with a RecKip Vault user" on the Share profile screen: add people by
/// username, change what they can do, or stop sharing.
class LiveShareSection extends StatefulWidget {
  const LiveShareSection({super.key, required this.profileId});
  final String profileId;

  @override
  State<LiveShareSection> createState() => _LiveShareSectionState();
}

class _LiveShareSectionState extends State<LiveShareSection> {
  final _name = TextEditingController();
  bool _canEdit = false;
  bool _hideSensitive = false;
  bool _theirs = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (CloudSync.instance.connected) CloudSync.instance.refreshShares();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job, {String? done}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
      if (done != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } on CloudError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    final err = ShareSync.checkName(_name.text);
    if (err != null) return setState(() => _error = err);
    final who = ShareSync.normalize(_name.text);
    await _run(() async {
      await CloudSync.instance.shareProfile(widget.profileId, who, canEdit: _canEdit, hideSensitive: _hideSensitive, claimable: _canEdit && _theirs);
      _name.clear();
    }, done: 'Shared with @$who');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = CloudSync.instance;
    return ListenableBuilder(
      listenable: cloud,
      builder: (context, _) {
        final card = BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line));
        if (!cloud.connected) {
          return NoticeBanner(
            icon: Icons.sync_lock_rounded,
            title: 'Share with other RecKip Vault users',
            subtitle: 'Sign in under Settings → Account and sync, then share by username. They always see your latest changes.',
            tone: Tone.accent,
            onTap: () => context.push('/settings/account'),
          );
        }
        if (cloud.username == null) {
          return NoticeBanner(
            icon: Icons.alternate_email_rounded,
            title: 'Choose your username first',
            subtitle: 'People see who shared with them by your username. Set it in Account and sync.',
            tone: Tone.accent,
            onTap: () => context.push('/settings/account'),
          );
        }
        final mine = cloud.shares.where((s) => s.mine && s.profileId == widget.profileId).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: card,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _name,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _busy ? null : _share(),
                decoration: const InputDecoration(labelText: 'Their RecKip Vault username', prefixText: '@'),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.visibility_rounded), label: Text('View only')),
                  ButtonSegment(value: true, icon: Icon(Icons.edit_rounded), label: Text('Can edit')),
                ],
                selected: {_canEdit},
                onSelectionChanged: (v) => setState(() {
                  _canEdit = v.first;
                  if (_canEdit) _hideSensitive = false;
                  if (!_canEdit) _theirs = false;
                }),
              ),
              if (_canEdit)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _theirs,
                  onChanged: (v) => setState(() => _theirs = v),
                  title: const Text('This is their own profile'),
                  subtitle: const Text('They can claim it in their RecKip Vault as their profile, instead of starting again'),
                ),
              if (!_canEdit)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _hideSensitive,
                  onChanged: (v) => setState(() => _hideSensitive = v),
                  title: const Text('Hide sensitive details'),
                  subtitle: const Text('Numbers, passwords and PINs, sensitive notes'),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Text(
                  _canEdit && _theirs
                      ? 'They get a "Make it yours" prompt. Once claimed, it becomes their Home profile; you both keep editing it, and it stays theirs even if you stop sharing.'
                      : _canEdit
                      ? 'They can add and change records on this profile; changes sync both ways.'
                      : 'They see this profile and your updates. Only you can change it.',
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
              ),
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, style: TextStyle(color: c.bad))),
              FilledButton.icon(
                onPressed: _busy ? null : _share,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Share'),
              ),
              const SizedBox(height: 6),
              Text('Encrypted end to end. Files up to 10 MB are included.', textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 12.5)),
            ]),
          ),
          if (mine.isNotEmpty) ...[
            SectionLabel('Shared with  ·  ${mine.length}'),
            Group(children: [for (final s in mine) _OwnedShareRow(share: s, onAction: _run)]),
          ],
        ]);
      },
    );
  }
}

class _OwnedShareRow extends StatelessWidget {
  const _OwnedShareRow({required this.share, required this.onAction});
  final ShareInfo share;
  final Future<void> Function(Future<void> Function(), {String? done}) onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppRow(
      leading: CircleAvatar(
        backgroundColor: c.accentSoft,
        child: Text(share.recipientName.isEmpty ? '?' : share.recipientName[0].toUpperCase(),
            style: TextStyle(color: c.accentInk, fontWeight: FontWeight.w700)),
      ),
      title: '@${share.recipientName}',
      subtitle: _role(share),
      trailing: PopupMenuButton<String>(
        tooltip: 'Change',
        onSelected: (v) async {
          final cloud = CloudSync.instance;
          switch (v) {
            case 'view':
              await onAction(() => cloud.setShareRole(share, canEdit: false), done: '@${share.recipientName} can now only view');
            case 'edit':
              await onAction(() => cloud.setShareRole(share, canEdit: true), done: '@${share.recipientName} can now edit');
            case 'theirs':
              await onAction(() => cloud.setShareClaimable(share, !share.claimable),
                  done: share.claimable ? 'No longer offered to @${share.recipientName}' : '@${share.recipientName} can now claim it');
            case 'stop':
              final ok = await confirm(
                context,
                title: 'Stop sharing with @${share.recipientName}?',
                message: 'Their copy of this profile is removed on their next sync.',
                action: 'Stop sharing',
              );
              if (ok) await onAction(() => cloud.stopSharing(share), done: 'Stopped sharing with @${share.recipientName}');
          }
        },
        itemBuilder: (_) => [
          CheckedPopupMenuItem(value: 'view', checked: !share.canEdit, enabled: !share.claimed, child: const Text('View only')),
          CheckedPopupMenuItem(value: 'edit', checked: share.canEdit, child: const Text('Can edit')),
          if (!share.claimed)
            CheckedPopupMenuItem(value: 'theirs', checked: share.claimable, child: const Text('Their own profile (can claim)')),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'stop', child: Text('Stop sharing')),
        ],
      ),
    );
  }
}

/// Settings → Sharing: everything you share and everything shared with you.
class SharingScreen extends ConsumerStatefulWidget {
  const SharingScreen({super.key});

  @override
  ConsumerState<SharingScreen> createState() => _SharingScreenState();
}

class _SharingScreenState extends ConsumerState<SharingScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (!CloudSync.instance.connected) return;
    setState(() => _busy = true);
    try {
      await CloudSync.instance.refreshShares();
      refreshAll(ref);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(Future<void> Function() job, String done) async {
    try {
      await job();
      refreshAll(ref);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = CloudSync.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sharing'),
        actions: [
          if (_busy)
            const Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)))
          else
            IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _refresh),
        ],
      ),
      body: ListenableBuilder(
        listenable: cloud,
        builder: (context, _) {
          if (!cloud.connected) {
            return PageBody(children: [
              NoticeBanner(
                icon: Icons.sync_lock_rounded,
                title: 'Sign in to share live',
                subtitle: 'Share profiles with other RecKip Vault users by username; they always see your latest changes.',
                tone: Tone.accent,
                onTap: () => context.push('/settings/account'),
              ),
            ]);
          }
          final out = cloud.shares.where((s) => s.mine).toList();
          final inc = cloud.shares.where((s) => !s.mine).toList();
          // Group outgoing shares by profile.
          final byProfile = <String, List<ShareInfo>>{};
          for (final s in out) {
            byProfile.putIfAbsent(s.profileId, () => []).add(s);
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: PageBody(children: [
              Text(
                cloud.username == null
                    ? 'Choose a username in Account and sync so people can share with you.'
                    : 'Your username is @${cloud.username}. People share profiles with you by it.',
                style: TextStyle(color: c.muted),
              ),
              if (cloud.shareError != null)
                Padding(padding: const EdgeInsets.only(top: 10), child: Text(cloud.shareError!, style: TextStyle(color: c.bad))),
              SectionLabel('Shared by you  ·  ${out.length}'),
              if (out.isEmpty)
                Group(children: [
                  EmptyState(
                    icon: Icons.ios_share_rounded,
                    title: 'Nothing shared yet',
                    body: 'Open a profile and tap Share to share it with someone by their username.',
                  ),
                ])
              else
                for (final e in byProfile.entries) ...[
                  Group(children: [
                    AppRow(
                      leading: const IconTile(icon: Icons.person_rounded, size: 34),
                      title: e.value.first.title ?? 'Profile',
                      subtitle: 'Shared with ${e.value.map((s) => '@${s.recipientName}').join(', ')}',
                      chevron: true,
                      onTap: () => context.push('/profiles/${e.key}/share'),
                    ),
                    for (final s in e.value)
                      AppRow(
                        leading: const SizedBox(width: 34),
                        title: '@${s.recipientName}',
                        subtitle: _role(s),
                        trailing: TextButton(
                          style: TextButton.styleFrom(foregroundColor: c.bad),
                          onPressed: () async {
                            final ok = await confirm(context,
                                title: 'Stop sharing with @${s.recipientName}?',
                                message: 'Their copy of "${s.title ?? 'this profile'}" is removed on their next sync.',
                                action: 'Stop sharing');
                            if (ok) await _act(() => cloud.stopSharing(s), 'Stopped sharing with @${s.recipientName}');
                          },
                          child: const Text('Stop'),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 10),
                ],
              SectionLabel('Shared with you  ·  ${inc.length}'),
              if (inc.isEmpty)
                Group(children: [
                  EmptyState(
                    icon: Icons.group_rounded,
                    title: 'Nothing shared with you yet',
                    body: cloud.username == null
                        ? 'Choose your username first, then tell people what it is.'
                        : 'When someone shares a profile with @${cloud.username}, it shows up here and in Profiles.',
                  ),
                ])
              else
                Group(children: [
                  for (final s in inc)
                    AppRow(
                      leading: const IconTile(icon: Icons.person_rounded, size: 34),
                      title: s.title ?? 'Profile',
                      subtitle: 'From @${s.ownerName}  ·  ${_role(s)}',
                      onTap: () => context.push('/profiles/${s.profileId}'),
                      trailing: TextButton(
                        onPressed: () async {
                          final ok = await confirm(context,
                              title: 'Remove "${s.title ?? 'this profile'}"?',
                              message: 'It disappears from your RecKip Vault. @${s.ownerName} can share it again later.',
                              action: 'Remove');
                          if (ok) await _act(() => cloud.leaveShare(s), 'Removed');
                        },
                        child: const Text('Remove'),
                      ),
                    ),
                ]),
            ]),
          );
        },
      ),
    );
  }
}

/// Banner on a profile someone shared with you.
class LiveSharedBanner extends StatelessWidget {
  const LiveSharedBanner({super.key, required this.profileId});
  final String profileId;

  @override
  Widget build(BuildContext context) {
    final owner = ShareSync.sharedBy(profileId);
    final view = ShareSync.isViewOnly(profileId);
    if (ShareSync.canClaim(profileId)) return ClaimProfileBanner(profileId: profileId, owner: owner);
    if (ShareSync.isClaimed(profileId)) {
      return NoticeBanner(
        icon: Icons.verified_user_rounded,
        title: 'Your profile',
        subtitle: 'Also kept up to date with @${owner ?? 'someone'}. It stays yours if they stop sharing.',
        tone: Tone.good,
        onTap: () => context.push('/settings/sharing'),
      );
    }
    return NoticeBanner(
      icon: view ? Icons.visibility_rounded : Icons.group_rounded,
      title: 'Shared by @${owner ?? 'someone'}',
      subtitle: view ? 'View only. Updates from them appear automatically.' : 'You can edit. Changes sync to both of you.',
      tone: Tone.accent,
      onTap: () => context.push('/settings/sharing'),
    );
  }
}

/// "@alex made this profile for you. Make it yours" (Home and the profile page).
class ClaimProfileBanner extends StatefulWidget {
  const ClaimProfileBanner({super.key, required this.profileId, this.owner, this.name});
  final String profileId;
  final String? owner;
  final String? name;

  @override
  State<ClaimProfileBanner> createState() => _ClaimProfileBannerState();
}

class _ClaimProfileBannerState extends State<ClaimProfileBanner> {
  bool _busy = false;

  Future<void> _claim() async {
    final ok = await confirm(
      context,
      title: 'Make ${widget.name ?? 'this profile'} yours?',
      message: 'It becomes your profile on Home, with all its records. @${widget.owner ?? 'They'} can still see and update it, '
          'and it stays yours even if they stop sharing. If your current profile is empty, this one replaces it.',
      action: 'Make it mine',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await CloudSync.instance.claimProfile(widget.profileId);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('It\'s your profile now')));
    } on CloudError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return NoticeBanner(
      icon: Icons.how_to_reg_rounded,
      title: '@${widget.owner ?? 'Someone'} made ${widget.name == null ? 'this profile' : '"${widget.name}"'} for you',
      subtitle: _busy ? 'Making it yours…' : 'Tap to make it your profile, with its records, instead of starting again.',
      tone: Tone.accent,
      onTap: _busy ? null : _claim,
    );
  }
}

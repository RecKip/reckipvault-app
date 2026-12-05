import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/file_actions.dart';
import '../../core/theme.dart';
import '../../data/backup.dart';
import '../../data/local_db.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// RecKip Vault keeps everything on this device, so backups are how data moves to
/// a new phone or browser, and how it survives losing this one.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  /// Asks for a password for a new backup. '' = no password, null = cancelled.
  Future<String?> _askNewPassword() async {
    final a = TextEditingController(), b = TextEditingController();
    String? error;
    var hide = true;
    final result = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Protect this backup'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('The file holds your documents. With a password, nobody can open it without you, even if it gets lost or shared. '
                  "We can't recover a forgotten password.",
                  style: TextStyle(color: c.c.muted)),
              const SizedBox(height: 14),
              TextField(
                controller: a,
                obscureText: hide,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: 'At least 8 characters',
                  suffixIcon: IconButton(
                    icon: Icon(hide ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                    onPressed: () => setD(() => hide = !hide),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(controller: b, obscureText: hide, decoration: InputDecoration(labelText: 'Password again', errorText: error)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('No password')),
            FilledButton(
              onPressed: () {
                if (a.text.length < 8) return setD(() => error = 'Use at least 8 characters.');
                if (a.text != b.text) return setD(() => error = "The passwords don't match.");
                Navigator.pop(c, a.text);
              },
              child: const Text('Protect'),
            ),
          ],
        ),
      ),
    );
    a.dispose();
    b.dispose();
    return result;
  }

  Future<String?> _askPassword(String? error) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Backup password'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: ctrl,
            obscureText: true,
            autofocus: true,
            onSubmitted: (v) => Navigator.pop(c, v),
            decoration: InputDecoration(labelText: 'Password', errorText: error),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Open')),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _export(Rect? origin, {required bool share}) async {
    final password = await _askNewPassword();
    if (password == null || !mounted) return;
    if (password.isEmpty) {
      final ok = await confirm(context,
          title: 'Save without a password?',
          message: 'Anyone who gets the file can read everything in it. Keep it somewhere safe.',
          action: 'Save anyway');
      if (!ok) return;
    }
    setState(() => _busy = true);
    try {
      final bytes = await Backup.export(password: password);
      final name = 'RecKip-Vault-backup-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.json';
      if (share) {
        await shareFile(bytes, name, 'application/json', origin: origin);
      } else if (!await downloadFile(bytes, name, 'application/json')) {
        return;
      }
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Backup created')));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = res?.files.firstOrNull?.bytes;
    if (bytes == null || !mounted) return;

    Map<String, dynamic>? doc;
    String? password;
    String? error;
    while (doc == null) {
      try {
        doc = await Backup.open(bytes, password: password);
      } on FormatException catch (e) {
        if (mounted) showError(context, e.message);
        return;
      } on BackupWrongPassword {
        error = "That password didn't open it.";
      } on BackupLocked {
        error = null;
      }
      if (doc == null) {
        if (!mounted) return;
        password = await _askPassword(error);
        if (password == null) return;
        if (mounted) setState(() => _busy = true);
        await Future<void>.delayed(Duration.zero);
      }
    }
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;
    final summary = Backup.summarize(doc!);
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          '${summary.describe}'
          '${summary.exportedAt == null ? '' : '\nMade ${fmtDate(summary.exportedAt)}'}\n\n'
          'Add to what\'s here keeps your current data and adds or updates items from the backup. '
          'Replace everything deletes what\'s on this device first.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, 'replace'), child: const Text('Replace everything')),
          FilledButton(onPressed: () => Navigator.pop(c, 'merge'), child: const Text('Add to what\'s here')),
        ],
      ),
    );
    if (choice == null) return;

    setState(() => _busy = true);
    try {
      await Backup.restore(doc!, replace: choice == 'replace');
      refreshAll(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Restored ${summary.describe}')));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = Backup.lastBackup;
    final counts = [
      '${LocalDb.profiles.length} people',
      '${LocalDb.records.length} records',
      '${LocalDb.notes.length} notes',
      '${LocalDb.cards.length} cards',
      '${LocalDb.files.length} files',
    ].join(', ');

    return Scaffold(
      appBar: AppBar(title: const Text('Back up and restore')),
      body: Align(
        alignment: Alignment.topLeft,
        child: PageBody(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
            children: [
              Group(padding: EdgeInsets.zero, children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(kIsWeb ? Icons.language : Icons.smartphone, color: theme.colorScheme.primary),
                      const SizedBox(width: 10),
                      Text(kIsWeb ? 'Stored in this browser' : 'Stored on this device', style: theme.textTheme.titleMedium),
                    ]),
                    const SizedBox(height: 8),
                    Text(counts),
                    const SizedBox(height: 4),
                    Text(
                      last == null ? 'No backup yet.' : 'Last backup: ${fmtDate(last)}, ${DateFormat.jm().format(last)}',
                      style: TextStyle(color: last == null ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant),
                    ),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Text(
                kIsWeb
                    ? 'Your data lives only in this browser. Clearing site data, or using a private window, removes it. '
                        'Make a backup regularly and keep the file somewhere safe.'
                    : 'Your data lives only on this phone. If you lose it or uninstall RecKip Vault, it\'s gone. '
                        'Make a backup regularly and keep the file somewhere safe, like Google Drive or iCloud.',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              Builder(
                builder: (b) => FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          final box = b.findRenderObject() as RenderBox?;
                          _export(box == null ? null : box.localToGlobal(Offset.zero) & box.size, share: false);
                        },
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Save backup file'),
                ),
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (b) => OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          final box = b.findRenderObject() as RenderBox?;
                          _export(box == null ? null : box.localToGlobal(Offset.zero) & box.size, share: true);
                        },
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('Share backup (Drive, email…)'),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _restore,
                icon: const Icon(Icons.restore),
                label: const Text('Restore from backup'),
              ),
              if (_busy) const Padding(padding: EdgeInsets.only(top: 20), child: LinearProgressIndicator()),
              const SizedBox(height: 20),
              Text(
                'The backup file includes every attached photo and document. It isn\'t encrypted, so treat it like the documents themselves.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
        ),
      ),
    );
  }
}

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/file_actions.dart';
import '../../data/backup.dart';
import '../../data/local_db.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// RecKip keeps everything on this device, so backups are how data moves to
/// a new phone or browser, and how it survives losing this one.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  Future<void> _export(Rect? origin, {required bool share}) async {
    setState(() => _busy = true);
    try {
      final bytes = await Backup.export();
      final name = 'RecKip-backup-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.json';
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

    final Map<String, dynamic> doc;
    try {
      doc = Backup.read(bytes);
    } on FormatException catch (e) {
      showError(context, e.message);
      return;
    }
    final summary = Backup.summarize(doc);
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
      await Backup.restore(doc, replace: choice == 'replace');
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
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
                    : 'Your data lives only on this phone. If you lose it or uninstall RecKip, it\'s gone. '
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
      ),
    );
  }
}

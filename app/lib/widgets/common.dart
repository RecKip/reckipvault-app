import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../cloud/share_sync.dart';
import '../core/theme.dart';
import '../data/providers.dart';
import '../models/models.dart';
import 'ui.dart';

final dateFmt = DateFormat.yMMMd();
String fmtDate(DateTime? d) => d == null ? '—' : dateFmt.format(d);

/// Compact date for lists: "Dec 25" this year, "Feb 14, 2027" otherwise.
String fmtShort(DateTime? d) {
  if (d == null) return '—';
  return d.year == DateTime.now().year ? DateFormat.MMMd().format(d) : DateFormat.yMMMd().format(d);
}

/// Renders loading / error / data for an AsyncValue.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.builder, this.onRetry});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => value.when(
        data: builder,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(friendlyError(e), textAlign: TextAlign.center),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
              ],
            ]),
          ),
        ),
      );
}

String friendlyError(Object e) {
  final s = e.toString();
  final m = RegExp(r'message: ([^,]+)').firstMatch(s);
  return m?.group(1) ?? s.replaceFirst('Exception: ', '');
}

void showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String action = 'Delete'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
      ],
    ),
  );
  return ok ?? false;
}

/// Stable colour per person, picked from their id.
Color personColor(String id, ColorScheme scheme) {
  const palette = [Color(0xFF534AB7), Color(0xFF0F6E56), Color(0xFF993556), Color(0xFF185FA5), Color(0xFF854F0B), Color(0xFFD85A30)];
  return palette[id.hashCode.abs() % palette.length];
}

/// Round picture for a person or group: their photo if set, otherwise
/// initials (people) or the group's icon.
class PersonAvatar extends ConsumerWidget {
  const PersonAvatar({super.key, required this.profile, this.radius = 24});
  final Profile profile;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final col = personColor(profile.id, Theme.of(context).colorScheme);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Color.lerp(col, Colors.white, 0.45)! : col;
    final path = profile.avatarPath;
    final bytes = path == null ? null : ref.watch(avatarProvider(path)).valueOrNull;
    if (bytes != null) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: col.withValues(alpha: 0.14),
        backgroundImage: ResizeImage(MemoryImage(bytes), width: (radius * 6).round(), policy: ResizeImagePolicy.fit),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: col.withValues(alpha: dark ? 0.28 : 0.14),
      child: profile.isGroup
          ? Icon(groupIcon(profile.groupType), color: fg, size: radius * 0.95)
          : Text(profile.initials, style: TextStyle(fontFamily: headingFont, color: fg, fontWeight: FontWeight.w700, fontSize: radius * 0.62)),
    );
  }
}

/// "Expired", "12 days left", "Valid" chip.
class ExpiryBadge extends StatelessWidget {
  const ExpiryBadge({super.key, required this.record, this.dense = false});
  final VaultRecord record;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final d = record.daysLeft;
    if (d == null) return const SizedBox.shrink();
    final (label, tone) = d < 0
        ? ('Expired', Tone.bad)
        : d == 0
            ? ('Today', Tone.bad)
            : d <= 30
                ? ('$d ${d == 1 ? 'day' : 'days'}', Tone.warn)
                : d <= 90
                    ? ('$d days', Tone.warn)
                    : ('Valid', Tone.good);
    return AppBadge(label, tone: tone);
  }
}

class CategoryIcon extends StatelessWidget {
  const CategoryIcon({super.key, required this.category, this.size = 40});
  final Category? category;
  final double size;

  @override
  Widget build(BuildContext context) => IconTile(
        icon: categoryIcon(category?.icon ?? 'folder'),
        color: category == null ? context.c.muted : hexColor(category!.color),
        size: size,
      );
}

/// A record row used in every list.
class RecordTile extends ConsumerWidget {
  const RecordTile({super.key, required this.record, this.showPerson = false, this.canPin = true});
  final VaultRecord record;
  final bool showPerson;
  final bool canPin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = ref.watch(categoryByIdProvider)[record.categoryId];
    final pinnable = canPin && !ShareSync.isViewOnly(record.profileId);
    final subtitle = [
      if (showPerson && record.profileName != null) record.profileName!,
      if (record.expiryDate != null)
        '${cat?.dateVerb ?? 'Expires'} ${fmtShort(record.expiryDate)}'
      else if ((cat?.datedRecords ?? false) && record.recordDate != null)
        fmtDate(record.recordDate)
      else
        cat?.name ?? '',
    ].where((s) => s.isNotEmpty).join('  ·  ');
    return AppRow(
      leading: CategoryIcon(category: cat),
      title: record.title,
      subtitle: subtitle,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (record.remind && record.daysLeft != null && record.daysLeft! <= 90) ExpiryBadge(record: record, dense: true),
        if (pinnable || record.pinned)
          IconButton(
            tooltip: record.pinned ? 'Unpin' : 'Pin to top',
            visualDensity: VisualDensity.compact,
            onPressed: pinnable
                ? () async {
                    await ref.read(recordsRepoProvider).setPinned(record.id, !record.pinned);
                    refreshAll(ref);
                  }
                : null,
            icon: Icon(record.pinned ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 22, color: record.pinned ? const Color(0xFFE0A100) : context.c.muted),
          ),
      ]),
      chevron: false,
      onTap: () => context.push('/records/${record.id}'),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(18)),
          child: Icon(icon, color: c.accent, size: 28),
        ),
        const SizedBox(height: 12),
        Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink), textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(body, textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 14, height: 1.5)),
        if (action != null) ...[const SizedBox(height: 18), action!],
      ]),
    );
  }
}

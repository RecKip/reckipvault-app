import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
import '../data/providers.dart';
import '../models/models.dart';

final dateFmt = DateFormat.yMMMd();
String fmtDate(DateTime? d) => d == null ? '—' : dateFmt.format(d);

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

class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.profile, this.radius = 24});
  final Profile profile;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = personColor(profile.id, Theme.of(context).colorScheme);
    return CircleAvatar(
      radius: radius,
      backgroundColor: c.withValues(alpha: 0.15),
      child: Text(profile.initials, style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: radius * 0.6)),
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
    final scheme = Theme.of(context).colorScheme;
    final (label, fg, bg) = d < 0
        ? ('Expired ${-d}d ago', scheme.onErrorContainer, scheme.errorContainer)
        : d == 0
            ? ('Expires today', scheme.onErrorContainer, scheme.errorContainer)
            : d <= 30
                ? ('$d days left', const Color(0xFF633806), const Color(0xFFFAEEDA))
                : ('Valid', const Color(0xFF27500A), const Color(0xFFEAF3DE));
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 10, vertical: dense ? 2 : 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(label, style: TextStyle(color: fg, fontSize: dense ? 11 : 13, fontWeight: FontWeight.w500)),
    );
  }
}

class CategoryIcon extends StatelessWidget {
  const CategoryIcon({super.key, required this.category, this.size = 40});
  final Category? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = category == null ? Colors.grey : hexColor(category!.color);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
      child: Icon(categoryIcon(category?.icon ?? 'folder'), color: color, size: size * 0.55),
    );
  }
}

/// A record row used in every list.
class RecordTile extends ConsumerWidget {
  const RecordTile({super.key, required this.record, this.showPerson = false});
  final VaultRecord record;
  final bool showPerson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = ref.watch(categoryByIdProvider)[record.categoryId];
    final subtitle = [
      if (showPerson && record.profileName != null) record.profileName!,
      cat?.name ?? '',
      if (record.expiryDate != null) 'Expires ${fmtDate(record.expiryDate)}',
    ].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      leading: CategoryIcon(category: cat),
      title: Text(record.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: record.daysLeft != null && record.daysLeft! <= 30 ? ExpiryBadge(record: record, dense: true) : null,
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
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 40, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(body, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ]),
      );
}

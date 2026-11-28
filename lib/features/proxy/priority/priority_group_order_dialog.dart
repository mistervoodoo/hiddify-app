import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_order.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Shows the effective order of the multi-profile Priority group: every proxy of every selected
/// connection, in the exact order the core receives. The order comes from the selected
/// connections and their proxy order, so it is read-only here; connections are reordered in the
/// failover-connections dialog, and the group is rebuilt on the next connection.
class PriorityGroupOrderDialog extends ConsumerWidget {
  const PriorityGroupOrderDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.settings.routing.priority;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final order = ref.watch(priorityGroupOrderProvider);
    final profileCount = order.valueOrNull?.profileNames.length ?? ref.watch(Preferences.priorityProfileIds).length;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 780),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 16, 0),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          colorScheme.primary.withValues(alpha: .28),
                          colorScheme.primary.withValues(alpha: .12),
                        ],
                      ),
                    ),
                    child: Icon(Icons.format_list_numbered_rounded, color: colorScheme.primary, size: 22),
                  ),
                  const Gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(text.order, style: theme.textTheme.titleLarge),
                        Text(
                          text.profilesCount(n: profileCount),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  text.orderHint,
                  style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: order.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('$error', textAlign: TextAlign.center),
                  ),
                ),
                data: (order) => _GroupOrderBody(order: order),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded, size: 16, color: colorScheme.onSurfaceVariant),
                  const Gap(8),
                  Expanded(
                    child: Text(
                      text.profilesHint,
                      style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                  const Gap(8),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(MaterialLocalizations.of(context).closeButtonLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupOrderBody extends ConsumerWidget {
  const _GroupOrderBody({required this.order});

  final PriorityGroupOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.settings.routing.priority;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (order.members.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text.noProxies,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final nameCounts = <String, int>{};
    for (final member in order.members) {
      nameCounts[member.proxyName] = (nameCounts[member.proxyName] ?? 0) + 1;
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: order.members.length,
      itemBuilder: (context, index) {
        final member = order.members[index];
        final isPrimary = index == 0;
        final subtitle = [
          if (member.profileName.isNotEmpty) member.profileName,
          if ((nameCounts[member.proxyName] ?? 0) > 1) member.tag,
        ].join(' · ');
        return ListTile(
          key: ValueKey(member.tag),
          leading: CircleAvatar(
            radius: 16,
            backgroundColor: isPrimary ? colorScheme.primaryContainer : colorScheme.surfaceContainerHighest,
            foregroundColor: isPrimary ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant,
            child: Text('${index + 1}', style: theme.textTheme.labelLarge),
          ),
          title: Text(member.proxyName, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: subtitle.isEmpty ? null : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Text(
            isPrimary ? text.primary : text.reserve(n: index),
            style: theme.textTheme.labelMedium?.copyWith(
              color: isPrimary ? colorScheme.primary : colorScheme.onSurfaceVariant,
            ),
          ),
        );
      },
    );
  }
}

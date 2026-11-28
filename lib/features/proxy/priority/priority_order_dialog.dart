import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/proxy/keep_top/keep_tags_dialog.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/settings/data/priority_order.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Arranges the active profile's proxies for the priority strategy: the first row is the primary,
/// the others are reserves in the order they take over. Only the raw Core tags are kept; a row's
/// name is for reading.
class PriorityOrderDialog extends HookConsumerWidget {
  const PriorityOrderDialog({super.key, required this.profile, required this.proxies});

  final ProfileEntity profile;
  final List<ProfileProxy> proxies;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.settings.routing.priority;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final tags = useMemoized(() => [for (final p in proxies) p.tag], [proxies]);
    final byTag = useMemoized(() => {for (final p in proxies) p.tag: p}, [proxies]);
    final saved = ref.watch(ConfigOptions.priorityOrder);
    final order = useState(reconcilePriorityOrder(saved, tags));
    // an empty saved order is the profile's own order; it is kept empty until the user reorders
    final usingProfileOrder = useState(saved.isEmpty);
    final duplicateNames = useMemoized(() {
      final counts = <String, int>{};
      for (final proxy in proxies) {
        final name = _displayName(proxy.tag);
        counts[name] = (counts[name] ?? 0) + 1;
      }
      return {
        for (final entry in counts.entries)
          if (entry.value > 1) entry.key,
      };
    }, [proxies]);

    void reorder(int oldIndex, int newIndex) {
      final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
      final next = [...order.value];
      next.insert(target, next.removeAt(oldIndex));
      order.value = next;
      usingProfileOrder.value = false;
    }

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
                          profile.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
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
              child: tags.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          text.noProxies,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: order.value.length,
                      onReorder: reorder,
                      itemBuilder: (context, index) {
                        final tag = order.value[index];
                        final proxy = byTag[tag];
                        if (proxy == null) return const SizedBox.shrink();
                        final name = _displayName(tag);
                        final isPrimary = index == 0;
                        return ListTile(
                          key: ValueKey(tag),
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: isPrimary
                                ? colorScheme.primaryContainer
                                : colorScheme.surfaceContainerHighest,
                            foregroundColor: isPrimary ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant,
                            child: Text('${index + 1}', style: theme.textTheme.labelLarge),
                          ),
                          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            [protocolName(proxy.type), if (duplicateNames.contains(name)) tag].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isPrimary ? text.primary : text.reserve(n: index),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: isPrimary ? colorScheme.primary : colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const Gap(8),
                              ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Icon(Icons.drag_handle_rounded),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  TextButton(
                    onPressed: tags.isEmpty
                        ? null
                        : () {
                            order.value = [...tags];
                            usingProfileOrder.value = true;
                          },
                    child: Text(text.reset),
                  ),
                  const Spacer(),
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t.common.cancel)),
                  const Gap(8),
                  FilledButton.icon(
                    onPressed: tags.isEmpty
                        ? null
                        : () async {
                            final chosen = usingProfileOrder.value ? const <String>[] : order.value;
                            await ref.read(ConfigOptions.priorityOrder.notifier).update(chosen);
                            if (context.mounted) Navigator.of(context).pop(chosen);
                          },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(text.save),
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

/// The name of a Core tag for reading: the share-link numbering suffix is not part of it.
String _displayName(String tag) => tag.replaceFirst(RegExp('§[^]*'), '').trimRight();

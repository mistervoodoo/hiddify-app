import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/priority_profiles/data/priority_profile_options.dart';
import 'package:hiddify/features/priority_profiles/model/protocol.dart';
import 'package:hiddify/features/priority_profiles/notifier/priority_profiles_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Chooses the saved profiles that take part in multi-profile Priority and their failover order:
/// the first row is the primary, the others are reserves in the order they take over. The
/// selection is saved by profile id, so a profile update or rename keeps its place.
class PriorityProfilesDialog extends ConsumerStatefulWidget {
  const PriorityProfilesDialog({super.key, required this.initialIds});

  final List<String> initialIds;

  @override
  ConsumerState<PriorityProfilesDialog> createState() => _PriorityProfilesDialogState();
}

class _PriorityProfilesDialogState extends ConsumerState<PriorityProfilesDialog> {
  late final List<String> _selected = [...widget.initialIds];

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.settings.routing.priority;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final options = ref.watch(priorityProfileOptionsProvider);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 780),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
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
                    child: Icon(Icons.hub_rounded, color: colorScheme.primary, size: 22),
                  ),
                  const Gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(text.profilesTitle, style: theme.textTheme.titleLarge),
                        Text(
                          text.profilesHint,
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
            const Divider(height: 24),
            Expanded(
              child: switch (options) {
                AsyncData(:final value) => _body(context, t, value),
                AsyncError(:final error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('$error', textAlign: TextAlign.center),
                  ),
                ),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
                  ),
                  const Gap(8),
                  FilledButton.icon(
                    onPressed: options.hasValue
                        ? () {
                            Navigator.of(context).pop();
                            final ids = [
                              for (final id in _selected)
                                if (options.requireValue.any(
                                  (option) => option.profile.id == id && option.proxies.isNotEmpty,
                                ))
                                  id,
                            ];
                            unawaited(ref.read(priorityProfilesProvider.notifier).setSelection(ids));
                          }
                        : null,
                    icon: const Icon(Icons.check_rounded),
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

  Widget _body(BuildContext context, Translations t, List<PriorityProfileOption> options) {
    final text = t.pages.settings.routing.priority;
    final byId = {for (final option in options) option.profile.id: option};
    final selected = [
      for (final id in _selected)
        if (byId[id] case final option? when option.proxies.isNotEmpty) option,
    ];
    final chosen = {for (final option in selected) option.profile.id};
    final available = [
      for (final option in options)
        if (!chosen.contains(option.profile.id)) option,
    ];
    final theme = Theme.of(context);

    void add(PriorityProfileOption option) {
      if (option.proxies.isEmpty) return;
      setState(() => _selected.add(option.profile.id));
    }

    void remove(String id) => setState(() => _selected.remove(id));

    void reorder(int oldIndex, int newIndex) {
      final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
      setState(() => _selected.insert(target, _selected.removeAt(oldIndex)));
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        _section(context, text.profilesInGroup, selected.isEmpty ? text.profilesEmpty : null),
        if (selected.isNotEmpty)
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: selected.length,
            onReorder: reorder,
            itemBuilder: (context, index) {
              final option = selected[index];
              final protocols = _protocols(option.proxies, text.profilesUnsuitable);
              return ListTile(
                key: ValueKey(option.profile.id),
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: index == 0
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.surfaceContainerHighest,
                  foregroundColor: index == 0
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onSurfaceVariant,
                  child: Text('${index + 1}', style: theme.textTheme.labelLarge),
                ),
                title: Text(option.profile.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${index == 0 ? text.primary : text.reserve(n: index)} · $protocols',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                      onPressed: () => remove(option.profile.id),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                    ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(Icons.drag_handle_rounded),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        const Divider(height: 24),
        _section(context, text.profilesAvailable, available.isEmpty ? text.profilesNoSuitable : null),
        for (final option in available)
          ListTile(
            key: ValueKey('available-${option.profile.id}'),
            enabled: option.proxies.isNotEmpty,
            leading: const Icon(Icons.add_circle_outline_rounded),
            title: Text(option.profile.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              option.proxies.isEmpty ? text.profilesUnsuitable : _protocols(option.proxies, text.profilesUnsuitable),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: option.proxies.isEmpty ? null : () => add(option),
          ),
      ],
    );
  }

  Widget _section(BuildContext context, String title, String? hint) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
          if (hint != null)
            Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  String _protocols(List<ProfileProxy> proxies, String none) {
    if (proxies.isEmpty) return none;
    final types = <String>{for (final proxy in proxies) presentProtocol(proxy.type)};
    return types.join(', ');
  }
}

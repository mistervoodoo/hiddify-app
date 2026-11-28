import 'package:flutter/material.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/features/priority_profiles/notifier/priority_profiles_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Opens the saved profiles that take part in multi-profile Priority. When no profile is chosen,
/// the active profile connects alone as before.
class PriorityProfilesTile extends ConsumerWidget {
  const PriorityProfilesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.settings.routing.priority;
    final ids = ref.watch(priorityProfilesProvider);
    return ListTile(
      leading: const Icon(Icons.swap_vert_circle_outlined),
      title: Text(text.profiles),
      subtitle: Text(ids.isEmpty ? text.profilesOff : text.profilesCount(n: ids.length)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => ref.read(dialogNotifierProvider.notifier).showPriorityProfiles(initialIds: ids),
    );
  }
}

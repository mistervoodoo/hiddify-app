import 'package:flutter/material.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Opens the priority order: for multi-profile Priority, the effective order of the whole group
/// (every selected connection's proxies), read-only; otherwise the active profile's proxies, which
/// the user can reorder. Either way the order is kept in the Hiddify options, so switching to
/// another strategy and back leaves it as it was.
class PriorityOrderTile extends ConsumerWidget {
  const PriorityOrderTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.settings.routing.priority;
    final ids = ref.watch(Preferences.priorityProfileIds);
    final groupOn = ref.watch(ConfigOptions.balancerStrategy) == BalancerStrategy.priority && ids.isNotEmpty;
    // The group order is built from the selected connections, not from the active profile; the
    // active profile is only needed by the per-profile editor.
    final profile = groupOn ? null : ref.watch(activeProfileProvider).valueOrNull;
    final savedOrder = ref.watch(ConfigOptions.priorityOrder);
    final subtitle = groupOn
        ? text.profilesCount(n: ids.length)
        : profile == null
        ? text.noProfile
        : savedOrder.isEmpty
        ? text.orderUnset
        : text.orderCount(n: savedOrder.length);
    return ListTile(
      leading: const Icon(Icons.format_list_numbered_rounded),
      title: Text(text.order),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      enabled: groupOn || profile != null,
      onTap: groupOn
          ? () => ref.read(dialogNotifierProvider.notifier).showPriorityGroupOrder()
          : profile == null
          ? null
          : () async {
              final proxies = await readProfileProxies(ref.read(profilePathResolverProvider).file(profile.id));
              if (!context.mounted) return;
              await ref.read(dialogNotifierProvider.notifier).showPriorityOrder(profile: profile, proxies: proxies);
            },
    );
  }
}

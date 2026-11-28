import 'dart:isolate';

import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_builder.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One proxy of the multi-profile Priority group, as it is handed to the core.
class PriorityGroupMember {
  const PriorityGroupMember({required this.tag, required this.proxyName, required this.profileName});

  /// The exact tag of the built group (`<profile> · <proxy> § <identity>`).
  final String tag;

  /// The proxy's own name, without the profile prefix and the identity suffix.
  final String proxyName;

  /// The name of the saved connection the proxy came from.
  final String profileName;
}

/// The effective order of the multi-profile Priority group, built with the same function and from
/// the same sources as the group handed to the core. It is therefore the order the core receives,
/// not the order of one profile's proxy list.
class PriorityGroupOrder {
  const PriorityGroupOrder({required this.members, required this.profileNames});

  const PriorityGroupOrder.inactive() : members = const [], profileNames = const [];

  /// The group's proxies in priority order: the first is the primary.
  final List<PriorityGroupMember> members;

  /// The selected connections, in group order.
  final List<String> profileNames;

  bool get isActive => profileNames.isNotEmpty;
}

/// The members of [build], in the order [PriorityGroupBuild.tags] defines. [profileNames] maps a
/// profile id to its display name.
List<PriorityGroupMember> priorityGroupMembers(PriorityGroupBuild build, Map<String, String> profileNames) => [
  for (final tag in build.tags)
    PriorityGroupMember(
      tag: tag,
      proxyName: build.proxyNames[tag] ?? tag,
      profileName: profileNames[build.profileIds[tag]] ?? '',
    ),
];

/// The order of every proxy of every connection selected for multi-profile Priority. It is built
/// without saving a group: the same [buildPriorityGroup] call the connection uses makes the tags,
/// so the UI cannot show a different order than the one `_groupOptions` passes to the core.
///
/// When the group is off (another strategy, or no connection selected), it reports
/// [PriorityGroupOrder.isActive] false; the per-profile editor then keeps its old behaviour.
final priorityGroupOrderProvider = FutureProvider<PriorityGroupOrder>((ref) async {
  final strategy = ref.watch(ConfigOptions.balancerStrategy);
  final selected = ref.watch(Preferences.priorityProfileIds);
  final seen = <String>{};
  final ids = [
    for (final id in selected)
      if (id.isNotEmpty && seen.add(id)) id,
  ];
  if (strategy != BalancerStrategy.priority || ids.isEmpty) {
    return const PriorityGroupOrder.inactive();
  }

  final profilesFuture = ref.watch(profilesNotifierProvider.future);
  final paths = ref.watch(profilePathResolverProvider);
  final profiles = await profilesFuture;
  final byId = {for (final profile in profiles) profile.id: profile};

  final sources = <PriorityGroupSource>[];
  for (final id in ids) {
    final profile = byId[id];
    if (profile == null) {
      throw const PriorityGroupFailure('A saved connection of this group can not be read.');
    }
    final file = paths.file(id);
    if (!await file.exists()) {
      throw PriorityGroupFailure("The configuration of “${profile.name}” is missing.");
    }
    sources.add(PriorityGroupSource(id: id, name: profile.name, config: await file.readAsString()));
  }

  // A big subscription is megabytes of JSON: keep the rebuild off the UI thread, as the connect
  // path does.
  final build = await Isolate.run(() => buildPriorityGroup(sources));
  return PriorityGroupOrder(
    members: priorityGroupMembers(build, {for (final source in sources) source.id: source.name}),
    profileNames: [for (final source in sources) source.name],
  );
});

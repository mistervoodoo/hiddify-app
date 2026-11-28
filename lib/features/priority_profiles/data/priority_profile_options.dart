import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'priority_profile_options.g.dart';

/// A saved profile, with the proxies it can put in the Priority group.
typedef PriorityProfileOption = ({ProfileEntity profile, List<ProfileProxy> proxies});

/// Every saved profile the user can choose from, with the proxies each has. Reading a big
/// subscription is the only slow part, and only the dialog asks for it.
@riverpod
Future<List<PriorityProfileOption>> priorityProfileOptions(Ref ref) async {
  final profiles = await ref.watch(profilesNotifierProvider.future);
  final paths = ref.watch(profilePathResolverProvider);
  return await Future.wait([
    for (final profile in profiles)
      readProfileProxies(paths.file(profile.id)).then((proxies) => (profile: profile, proxies: proxies)),
  ]);
}

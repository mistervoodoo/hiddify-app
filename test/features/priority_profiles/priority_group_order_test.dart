import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_builder.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_order.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/data/profile_path_resolver.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _proxy(String type, String tag) => {
  'type': type,
  'tag': tag,
  'server': '127.0.0.1',
  'server_port': 443,
};

PriorityGroupSource _source(String id, String name, List<Map<String, dynamic>> outbounds) =>
    PriorityGroupSource(id: id, name: name, config: jsonEncode({'outbounds': outbounds}));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('priorityGroupMembers', () {
    test('lists every proxy of every selected profile, in the order the core receives', () {
      final primary = _source('vless-profile', 'Finka-orange', [_proxy('vless', 'Finka-orange')]);
      final reserve = _source('wg-profile', 'sex', [_proxy('wireguard', 'sex')]);

      final build = buildPriorityGroup([primary, reserve]);
      final members = priorityGroupMembers(build, {'vless-profile': 'Finka-orange', 'wg-profile': 'sex'});

      // Exactly the tag list `_groupOptions` passes to the core as priority-order.
      expect([for (final member in members) member.tag], build.tags);
      expect([for (final member in members) member.proxyName], ['Finka-orange', 'sex']);
      expect([for (final member in members) member.profileName], ['Finka-orange', 'sex']);
    });

    test('keeps members of a connection that is not the active one', () {
      final activeProfile = _source('active', 'Active', [_proxy('vless', 'only-on-active')]);
      final otherProfile = _source('other', 'Reserve', [_proxy('wireguard', 'only-on-reserve')]);

      final build = buildPriorityGroup([activeProfile, otherProfile]);
      // The old editor was given only the active profile's proxies; that list can not name the
      // reserve at all. The group order must still contain it.
      final activeProfileTags = [build.tags.first];
      final members = priorityGroupMembers(build, {'active': 'Active', 'other': 'Reserve'});

      expect(activeProfileTags, isNot(contains(build.tags.last)));
      expect([for (final member in members) member.tag], containsAll(build.tags));
      expect(members.last.profileName, 'Reserve');
    });

    test('falls back to the full tag when the proxy name is missing, and never drops a member', () {
      const build = PriorityGroupBuild(
        config: '{}',
        tags: ['A · one § a', 'B · two § b'],
        profileIds: {'A · one § a': 'a', 'B · two § b': 'b'},
        proxyNames: {'A · one § a': 'one'},
      );

      final members = priorityGroupMembers(build, {'a': 'A', 'b': 'B'});

      expect(members, hasLength(2));
      expect(members.first.proxyName, 'one');
      expect(members.last.proxyName, 'B · two § b');
      expect(members.last.profileName, 'B');
    });
  });

  test('an inactive group reports no members and no connections', () {
    const order = PriorityGroupOrder.inactive();
    expect(order.isActive, isFalse);
    expect(order.members, isEmpty);
    expect(order.profileNames, isEmpty);
  });

  group('priorityGroupOrderProvider', () {
    test('uses the selected connection order, not the active profile', () async {
      final dir = await Directory.systemTemp.createTemp('priority_group_order_test');
      addTearDown(() => dir.delete(recursive: true));
      final resolver = ProfilePathResolver(dir);
      await resolver.directory.create(recursive: true);
      await resolver
          .file('a')
          .writeAsString(
            jsonEncode({
              'outbounds': [_proxy('vless', 'A')],
            }),
          );
      await resolver
          .file('b')
          .writeAsString(
            jsonEncode({
              'outbounds': [_proxy('wireguard', 'B')],
            }),
          );

      final active = ProfileEntity.local(id: 'a', active: true, name: 'Alpha', lastUpdate: DateTime(2026));
      final reserve = ProfileEntity.local(id: 'b', active: false, name: 'Beta', lastUpdate: DateTime(2026));

      final container = ProviderContainer(
        overrides: [
          profilesNotifierProvider.overrideWith(() => _Profiles([active, reserve])),
          profilePathResolverProvider.overrideWithValue(resolver),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      await container.read(ConfigOptions.balancerStrategy.notifier).update(BalancerStrategy.priority);

      // The active profile is Alpha, but the group order is the selection order: Beta first.
      await container.read(Preferences.priorityProfileIds.notifier).update(['b', 'a']);

      final order = await container.read(priorityGroupOrderProvider.future);

      expect(order.isActive, isTrue);
      expect([for (final member in order.members) member.profileName], ['Beta', 'Alpha']);
      expect([for (final member in order.members) member.proxyName], ['B', 'A']);
      expect([for (final member in order.members) member.tag], ['Beta · B § b', 'Alpha · A § a']);
    });

    test('is inactive when another strategy is chosen, and when no connection is selected', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      await container.read(ConfigOptions.balancerStrategy.notifier).update(BalancerStrategy.roundRobin);
      await container.read(Preferences.priorityProfileIds.notifier).update(['a']);

      expect((await container.read(priorityGroupOrderProvider.future)).isActive, isFalse);

      await container.read(ConfigOptions.balancerStrategy.notifier).update(BalancerStrategy.priority);
      await container.read(Preferences.priorityProfileIds.notifier).update([]);

      expect((await container.read(priorityGroupOrderProvider.future)).isActive, isFalse);
    });
  });
}

class _Profiles extends ProfilesNotifier {
  _Profiles(this.profiles);

  final List<ProfileEntity> profiles;

  @override
  Stream<List<ProfileEntity>> build() => Stream.value(profiles);
}

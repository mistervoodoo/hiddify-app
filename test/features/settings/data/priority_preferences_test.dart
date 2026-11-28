import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> container() async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    return container;
  }

  test('the ten priority settings have the Stage 4.1 defaults', () async {
    final c = await container();
    expect(c.read(ConfigOptions.priorityOrder), isEmpty);
    expect(c.read(ConfigOptions.priorityFailures), 2);
    expect(c.read(ConfigOptions.priorityRecoveries), 2);
    expect(c.read(ConfigOptions.priorityProbeInterval), 15);
    expect(c.read(ConfigOptions.priorityStandbyInterval), 120);
    expect(c.read(ConfigOptions.priorityRecoveryInterval), 30);
    expect(c.read(ConfigOptions.priorityMinDwell), 60);
    expect(c.read(ConfigOptions.priorityStability), 120);
    expect(c.read(ConfigOptions.priorityAllDownInterval), 60);
    expect(c.read(ConfigOptions.priorityLookahead), 2);
  });

  test('all ten survive a restart, using the exact names and types', () async {
    final c = await container();
    const order = ['wg § 2', 'vless § 1', 'wg § 3'];
    await c.read(ConfigOptions.priorityOrder.notifier).update(order);
    await c.read(ConfigOptions.priorityFailures.notifier).update(3);
    await c.read(ConfigOptions.priorityRecoveries.notifier).update(4);
    await c.read(ConfigOptions.priorityProbeInterval.notifier).update(20);
    await c.read(ConfigOptions.priorityStandbyInterval.notifier).update(90);
    await c.read(ConfigOptions.priorityRecoveryInterval.notifier).update(45);
    await c.read(ConfigOptions.priorityMinDwell.notifier).update(30);
    await c.read(ConfigOptions.priorityStability.notifier).update(180);
    await c.read(ConfigOptions.priorityAllDownInterval.notifier).update(75);
    await c.read(ConfigOptions.priorityLookahead.notifier).update(5);
    final restarted = await container();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('priority-order'), jsonEncode(order));
    expect(prefs.getInt('priority-failures'), 3);
    expect(prefs.getInt('priority-recoveries'), 4);
    expect(prefs.getInt('priority-probe-interval'), 20);
    expect(prefs.getInt('priority-standby-interval'), 90);
    expect(prefs.getInt('priority-recovery-interval'), 45);
    expect(prefs.getInt('priority-min-dwell'), 30);
    expect(prefs.getInt('priority-stability'), 180);
    expect(prefs.getInt('priority-all-down-interval'), 75);
    expect(prefs.getInt('priority-lookahead'), 5);

    expect(restarted.read(ConfigOptions.priorityOrder), order);
    expect(restarted.read(ConfigOptions.priorityFailures), 3);
    expect(restarted.read(ConfigOptions.priorityRecoveries), 4);
    expect(restarted.read(ConfigOptions.priorityProbeInterval), 20);
    expect(restarted.read(ConfigOptions.priorityStandbyInterval), 90);
    expect(restarted.read(ConfigOptions.priorityRecoveryInterval), 45);
    expect(restarted.read(ConfigOptions.priorityMinDwell), 30);
    expect(restarted.read(ConfigOptions.priorityStability), 180);
    expect(restarted.read(ConfigOptions.priorityAllDownInterval), 75);
    expect(restarted.read(ConfigOptions.priorityLookahead), 5);
  });

  test('a raw tag containing a semicolon is not split', () async {
    final c = await container();
    const tag = 'name; with a semicolon § 7';
    await c.read(ConfigOptions.priorityOrder.notifier).update([tag]);
    final restarted = await container();
    expect(restarted.read(ConfigOptions.priorityOrder), [tag]);
  });

  test('switching away from priority keeps the order and settings', () async {
    final c = await container();
    await c.read(ConfigOptions.priorityOrder.notifier).update(['a § 1', 'b § 2']);
    await c.read(ConfigOptions.priorityProbeInterval.notifier).update(25);
    await c.read(ConfigOptions.balancerStrategy.notifier).update(BalancerStrategy.priority);
    await c.read(ConfigOptions.balancerStrategy.notifier).update(BalancerStrategy.roundRobin);
    expect(c.read(ConfigOptions.priorityOrder), ['a § 1', 'b § 2']);
    expect(c.read(ConfigOptions.priorityProbeInterval), 25);
    await c.read(ConfigOptions.balancerStrategy.notifier).update(BalancerStrategy.priority);
    expect(c.read(ConfigOptions.priorityOrder), ['a § 1', 'b § 2']);
    expect(c.read(ConfigOptions.priorityProbeInterval), 25);
  });

  test('the multi-profile group keeps its profiles and order across a restart', () async {
    final c = await container();
    const ids = ['profile-b', 'profile-a', 'profile-c'];
    await c.read(Preferences.priorityProfileIds.notifier).update(ids);
    final restarted = await container();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('priority_profile_ids'), ids.join(';'));
    final saved = restarted.read(Preferences.priorityProfileIds);
    expect(saved, ids);
    expect(identical(saved, ids), isFalse);
  });

  test('the saved order is a top-level option, not a profile override', () {
    expect(ProfileParser.allowedOverrideConfigs, isNot(contains('priority-order')));
    expect(ProfileParser.allowedOverrideConfigs, isNot(contains('priority-failures')));
  });
}

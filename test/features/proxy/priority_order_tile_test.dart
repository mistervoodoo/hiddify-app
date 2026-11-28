import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/priority/priority_order_tile.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The group order must not be derived from the active profile: reading it here fails the test.
class _ForbiddenActiveProfile extends ActiveProfile {
  @override
  Stream<ProfileEntity?> build() => throw StateError('the active profile must not be read in group mode');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('in group mode the tile shows the group without reading the active profile', (tester) async {
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
        activeProfileProvider.overrideWith(_ForbiddenActiveProfile.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    await container.read(ConfigOptions.balancerStrategy.notifier).update(BalancerStrategy.priority);
    await container.read(Preferences.priorityProfileIds.notifier).update(['a', 'b']);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: PriorityOrderTile())),
      ),
    );
    await tester.pumpAndSettle();

    final tile = tester.widget<ListTile>(find.byType(ListTile));
    expect(tile.enabled, isTrue);
    expect(find.text('2 connections, tried in order'), findsOneWidget);
    expect(find.text('Choose an active profile first.'), findsNothing);
  });
}

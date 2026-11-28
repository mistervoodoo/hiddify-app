import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/proxy/priority/priority_order_dialog.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProfileEntity _profile() => ProfileEntity.local(id: 'p', active: true, name: 'Profile', lastUpdate: DateTime(2026));

List<ProfileProxy> _proxies() => [
  (tag: 'vless § 1', type: 'vless'),
  (tag: 'wg § 2', type: 'wireguard'),
  (tag: 'wg § 3', type: 'wireguard'),
];

Future<void> _open(WidgetTester tester, ProviderContainer container, List<ProfileProxy> proxies) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => PriorityOrderDialog(profile: _profile(), proxies: proxies),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _container() async {
  final container = ProviderContainer(
    overrides: [translationsProvider.overrideWith((ref) => AppLocale.en.buildSync())],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows the saved order, the first row as the primary and the rest as reserves', (tester) async {
    final container = await _container();
    await container.read(ConfigOptions.priorityOrder.notifier).update(['wg § 2', 'vless § 1', 'wg § 3']);

    await _open(tester, container, _proxies());

    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('Reserve 1'), findsOneWidget);
    expect(find.text('Reserve 2'), findsOneWidget);
    expect(find.textContaining('VLESS'), findsOneWidget);
    expect(find.textContaining('WireGuard'), findsNWidgets(2));
  });

  testWidgets('saves the exact raw Core tags, the share-link numbering included', (tester) async {
    final container = await _container();
    await container.read(ConfigOptions.priorityOrder.notifier).update(['wg § 2', 'vless § 1', 'wg § 3']);

    await _open(tester, container, _proxies());
    await tester.tap(find.text('Save order'));
    await tester.pumpAndSettle();

    expect(container.read(ConfigOptions.priorityOrder), ['wg § 2', 'vless § 1', 'wg § 3']);
  });

  testWidgets('an order never reordered stays the profile order, saved as no order', (tester) async {
    final container = await _container();

    await _open(tester, container, _proxies());
    // the first row of the profile's own order
    expect(find.text('vless'), findsOneWidget);
    await tester.tap(find.text('Save order'));
    await tester.pumpAndSettle();

    expect(container.read(ConfigOptions.priorityOrder), isEmpty);
  });

  testWidgets('proxies of the same display name show their raw tags', (tester) async {
    final container = await _container();
    await _open(tester, container, [(tag: 'name § 1', type: 'vless'), (tag: 'name § 2', type: 'wireguard')]);

    expect(find.textContaining('name § 1'), findsOneWidget);
    expect(find.textContaining('name § 2'), findsOneWidget);
  });
}

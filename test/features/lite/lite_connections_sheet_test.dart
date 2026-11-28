import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/lite/widget/lite_sheets.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a saved connection can not be chosen or switched from Lite', (tester) async {
    final active = ProfileEntity.local(id: 'a', active: true, name: 'Alpha', lastUpdate: DateTime(2026));
    final other = ProfileEntity.local(id: 'b', active: false, name: 'Beta', lastUpdate: DateTime(2026));
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
        profilesNotifierProvider.overrideWith(() => _Profiles([active, other])),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LiteConnectionsSheet())),
      ),
    );
    await tester.pumpAndSettle();

    // A row of a saved connection is informational only: Priority decides which one is active.
    expect(tester.widget<ListTile>(find.byKey(const ValueKey('a'))).onTap, isNull);
    expect(tester.widget<ListTile>(find.byKey(const ValueKey('b'))).onTap, isNull);
    // The current active connection is still shown.
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    // Adding a connection stays available.
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Add connection')).onTap, isNotNull);
  });
}

class _Profiles extends ProfilesNotifier {
  _Profiles(this.profiles);

  final List<ProfileEntity> profiles;

  @override
  Stream<List<ProfileEntity>> build() => Stream.value(profiles);
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_builder.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_order.dart';
import 'package:hiddify/features/proxy/priority/priority_group_order_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _order = PriorityGroupOrder(
  profileNames: ['Finka-orange', 'sex'],
  members: [
    PriorityGroupMember(tag: 'Finka-orange · vless-one § a', proxyName: 'vless-one', profileName: 'Finka-orange'),
    PriorityGroupMember(tag: 'sex · wg-sex § b', proxyName: 'wg-sex', profileName: 'sex'),
  ],
);

Future<ProviderContainer> _container(Override groupOverride) async {
  final container = ProviderContainer(
    overrides: [translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()), groupOverride],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  return container;
}

Future<void> _open(WidgetTester tester, ProviderContainer container, {bool settle = true}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(context: context, builder: (_) => const PriorityGroupOrderDialog()),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows every group member in order, the first as Primary and the rest as reserves', (tester) async {
    final container = await _container(priorityGroupOrderProvider.overrideWith((ref) => _order));

    await _open(tester, container);

    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('Reserve 1'), findsOneWidget);
    expect(find.text('vless-one'), findsOneWidget);
    expect(find.text('wg-sex'), findsOneWidget);
    expect(find.textContaining('Finka-orange'), findsWidgets);
    expect(find.textContaining('sex'), findsWidgets);
    expect(tester.getTopLeft(find.text('vless-one')).dy, lessThan(tester.getTopLeft(find.text('wg-sex')).dy));
    // read-only: no drag handles and no save/reset buttons
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
    expect(find.text('Save order'), findsNothing);
    expect(find.text('Use profile order'), findsNothing);
  });

  testWidgets('a member keeps its full tag when two connections use the same proxy name', (tester) async {
    const order = PriorityGroupOrder(
      profileNames: ['One', 'Two'],
      members: [
        PriorityGroupMember(tag: 'One · same § a', proxyName: 'same', profileName: 'One'),
        PriorityGroupMember(tag: 'Two · same § b', proxyName: 'same', profileName: 'Two'),
      ],
    );
    final container = await _container(priorityGroupOrderProvider.overrideWith((ref) => order));

    await _open(tester, container);

    expect(find.textContaining('One · same § a'), findsOneWidget);
    expect(find.textContaining('Two · same § b'), findsOneWidget);
  });

  testWidgets('shows a loading state, not a partial order, while the group is built', (tester) async {
    final pending = Completer<PriorityGroupOrder>();
    final container = await _container(priorityGroupOrderProvider.overrideWith((ref) => pending.future));

    await _open(tester, container, settle: false);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('vless-one'), findsNothing);
    expect(find.text('Primary'), findsNothing);

    pending.complete(_order);
    await tester.pumpAndSettle();
    expect(find.text('vless-one'), findsOneWidget);
  });

  testWidgets('shows the error instead of a partial order when a connection can not be read', (tester) async {
    final container = await _container(
      priorityGroupOrderProvider.overrideWith(
        (ref) => throw const PriorityGroupFailure('The configuration of “sex” is missing.'),
      ),
    );

    await _open(tester, container);

    expect(find.textContaining('missing'), findsOneWidget);
    expect(find.text('vless-one'), findsNothing);
    expect(find.text('Primary'), findsNothing);
  });

  testWidgets('an empty group shows an empty state, not a made-up primary', (tester) async {
    const order = PriorityGroupOrder(profileNames: ['One'], members: []);
    final container = await _container(priorityGroupOrderProvider.overrideWith((ref) => order));

    await _open(tester, container);

    expect(find.text('Primary'), findsNothing);
    expect(find.text('Reserve 1'), findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });
}

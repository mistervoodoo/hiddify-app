import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/lite/data/lite_pin_store.dart';
import 'package:hiddify/features/lite/model/lite_pin.dart';
import 'package:hiddify/features/lite/notifier/lite_access_notifier.dart';
import 'package:hiddify/features/lite/widget/lite_version_label.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Lite PIN hashing', () {
    test('is stable for the same PIN and salt', () {
      final salt = newLitePinSalt();
      final first = deriveLitePin('1234', salt, rounds: 1000);
      final second = deriveLitePin('1234', salt, rounds: 1000);

      expect(first, second);
      expect(first, hasLength(32));
    });

    test('changes with the PIN or the salt', () {
      final salt = newLitePinSalt();
      expect(deriveLitePin('1234', salt, rounds: 1000), isNot(deriveLitePin('1235', salt, rounds: 1000)));
      expect(deriveLitePin('1234', salt, rounds: 1000), isNot(deriveLitePin('1234', newLitePinSalt(), rounds: 1000)));
    });

    test('compares without accepting a different hash', () {
      expect(constantTimeEquals([1, 2, 3], [1, 2, 3]), isTrue);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 4]), isFalse);
      expect(constantTimeEquals([1, 2], [1, 2, 3]), isFalse);
    });
  });

  group('LitePinStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('saves only a salted hash and checks the PIN', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LitePinStore(prefs, rounds: 1000);

      expect(store.isPinSet, isFalse);
      await store.setPin('1234');

      expect(store.isPinSet, isTrue);
      expect(await store.verifyPin('1234'), isTrue);
      expect(await store.verifyPin('9999'), isFalse);
      expect(prefs.getString('lite_pin_hash'), isNot(contains('1234')));
      expect(prefs.getString('lite_pin_salt'), isNotEmpty);
      expect(prefs.getInt('lite_pin_rounds'), 1000);
    });

    test('takes a new PIN after it is set again', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LitePinStore(prefs, rounds: 1000);

      await store.setPin('1234');
      await store.setPin('5678');

      expect(await store.verifyPin('1234'), isFalse);
      expect(await store.verifyPin('5678'), isTrue);
    });
  });

  group('liteRouteAllowed', () {
    test('lets the Lite screen and the intro through while locked', () {
      expect(liteRouteAllowed('/lite', unlocked: false), isTrue);
      expect(liteRouteAllowed('/intro', unlocked: false), isTrue);
      expect(liteRouteAllowed('/home', unlocked: false), isFalse);
      expect(liteRouteAllowed('/settings/general', unlocked: false), isFalse);
      expect(liteRouteAllowed('/profiles/profile-details/x', unlocked: false), isFalse);
    });

    test('lets every route through once unlocked', () {
      expect(liteRouteAllowed('/home', unlocked: true), isTrue);
      expect(liteRouteAllowed('/settings', unlocked: true), isTrue);
    });
  });

  group('SevenTapUnlock', () {
    testWidgets('opens after seven quick taps and not before', (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SevenTapUnlock(
            onUnlocked: () async => opened++,
            child: const Text('version'),
          ),
        ),
      );

      for (var i = 0; i < 6; i++) {
        await tester.tap(find.text('version'));
        await tester.pump();
      }
      expect(opened, 0);

      await tester.tap(find.text('version'));
      await tester.pump();
      expect(opened, 1);
    });

    testWidgets('starts the count again after a pause', (tester) async {
      var opened = 0;
      var now = DateTime(2026);
      await tester.pumpWidget(
        MaterialApp(
          home: SevenTapUnlock(
            onUnlocked: () async => opened++,
            now: () => now,
            child: const Text('version'),
          ),
        ),
      );

      for (var i = 0; i < 6; i++) {
        await tester.tap(find.text('version'));
        await tester.pump();
      }
      now = now.add(const Duration(seconds: 2));
      await tester.tap(find.text('version'));
      await tester.pump();
      expect(opened, 0, reason: 'the seventh tap came after the pause, so it is the first of a new count');

      for (var i = 0; i < 6; i++) {
        now = now.add(const Duration(milliseconds: 100));
        await tester.tap(find.text('version'));
        await tester.pump();
      }
      expect(opened, 1);
    });
  });
}

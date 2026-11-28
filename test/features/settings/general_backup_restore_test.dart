import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/analytics/analytics_controller.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/auto_start/notifier/auto_start_notifier.dart';
import 'package:hiddify/features/lite/widget/lite_sheets.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/settings/overview/sections/general_page.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> makeContainer({List<Override> overrides = const []}) async {
    final container = ProviderContainer(
      overrides: [
        translationsProvider.overrideWith((ref) => AppLocale.en.buildSync()),
        autoStartNotifierProvider.overrideWith(_AutoStartDisabled.new),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);
    await container.read(analyticsControllerProvider.future);
    await container.read(autoStartNotifierProvider.future);
    return container;
  }

  Future<void> pumpGeneral(WidgetTester tester, ProviderContainer container) async {
    // Tall enough for the whole ListView, so the tiles at the bottom are built.
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: GeneralPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('General settings offers the full encrypted Backup and Restore', (tester) async {
    final container = await makeContainer();
    await pumpGeneral(tester, container);

    expect(find.text('Backup'), findsOneWidget);
    expect(find.text('Save your connections and settings in one encrypted file.'), findsOneWidget);
    expect(find.text('Restore'), findsOneWidget);
    expect(find.text('Replace all connections and settings from a backup file.'), findsOneWidget);
  });

  testWidgets('Backup opens the existing encrypted backup dialog', (tester) async {
    final container = await makeContainer();
    await pumpGeneral(tester, container);

    await tester.tap(find.text('Backup'));
    await tester.pumpAndSettle();

    // The real startBackup() was called: its password dialog is shown.
    expect(find.text('Create a backup'), findsOneWidget);
    expect(
      find.text('Choose a password for this file. It is not your app PIN and it cannot be recovered.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Create a backup'), findsNothing);
  });

  testWidgets('Restore opens the existing .hlb picker flow', (tester) async {
    FilePicker.platform = _FakeFilePicker(
      FilePickerResult([
        PlatformFile(name: 'backup.hlb', size: 3, bytes: Uint8List.fromList(const [1, 2, 3])),
      ]),
    );

    final container = await makeContainer();
    await pumpGeneral(tester, container);

    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    // The real startRestore() ran through pickBackupArchive() and is asking
    // for the password of the chosen .hlb file.
    expect(find.text('Backup password'), findsOneWidget);
    expect(find.text('Enter the password of this backup file.'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Backup password'), findsNothing);
  });

  testWidgets('the locked Lite settings screen has no Backup or Restore entry', (tester) async {
    final container = await makeContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LiteSettingsSheet())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Backup'), findsNothing);
    expect(find.text('Restore'), findsNothing);
    expect(find.byIcon(Icons.backup_rounded), findsNothing);
    expect(find.byIcon(Icons.restore_rounded), findsNothing);
  });

  testWidgets('the old JSON Import / Export menu is untouched', (tester) async {
    final container = await makeContainer(
      overrides: [hasAnyProfileProvider.overrideWith((ref) => Stream.value(false))],
    );
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (_, _) => SettingsPage(),
          routes: [
            for (final name in [
              'general',
              'chainOptions',
              'routingOptions',
              'dnsOptions',
              'inboundOptions',
              'tlsTricks',
              'logs',
              'about',
            ])
              GoRoute(
                name: name,
                path: name,
                builder: (_, _) => Scaffold(body: Text(name)),
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    // The options-only JSON transfer stays where it was, separate from the
    // encrypted full backup on the General page.
    expect(find.text('Import'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);

    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Import options from clipboard'), findsOneWidget);
    expect(find.text('Import options from file'), findsOneWidget);
  });
}

class _AutoStartDisabled extends AutoStartNotifier {
  @override
  Future<bool> build() async => false;
}

class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.result);

  final FilePickerResult? result;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => result;
}

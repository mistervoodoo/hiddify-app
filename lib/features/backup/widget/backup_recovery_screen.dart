import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/fallback_localizations.dart';
import 'package:hiddify/core/localization/locale_extensions.dart';
import 'package:hiddify/core/localization/locale_preferences.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/theme_preferences.dart';
import 'package:hiddify/features/backup/data/backup_service.dart';
import 'package:hiddify/features/backup/data/backup_startup_gate.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The whole app while recovery is unresolved.
///
/// It is deliberately not the normal app: the router, the database, and every
/// screen that reads them stay uninitialized until [BackupStartupGate] allows
/// them. It needs only the preferences (already loaded) and the translations,
/// both of which are available before the database.
class BackupRecoveryScreenApp extends StatelessWidget {
  const BackupRecoveryScreenApp({super.key, required this.container, required this.gate, required this.onRecovered});

  final ProviderContainer container;
  final BackupStartupGate gate;
  final VoidCallback onRecovered;

  @override
  Widget build(BuildContext context) {
    return UncontrolledProviderScope(
      container: container,
      child: _BackupRecoveryMaterialApp(gate: gate, onRecovered: onRecovered),
    );
  }
}

class _BackupRecoveryMaterialApp extends ConsumerWidget {
  const _BackupRecoveryMaterialApp({required this.gate, required this.onRecovered});

  final BackupStartupGate gate;
  final VoidCallback onRecovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localePreferencesProvider);
    final themeMode = ref.watch(themePreferencesProvider);
    final theme = AppTheme(themeMode, locale.preferredFontFamily);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale.flutterLocale,
      supportedLocales: AppLocaleUtils.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      themeMode: themeMode.flutterThemeMode,
      theme: theme.lightTheme(null),
      darkTheme: theme.darkTheme(null),
      home: _BackupRecoveryScreen(gate: gate, onRecovered: onRecovered),
    );
  }
}

class _BackupRecoveryScreen extends HookConsumerWidget {
  const _BackupRecoveryScreen({required this.gate, required this.onRecovered});

  final BackupStartupGate gate;
  final VoidCallback onRecovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final translations = ref.watch(translationsProvider);
    // The screen must render even while the translations load, so it keeps a
    // plain English copy of its own four strings as the fallback.
    final text = translations.valueOrNull?.lite.backup;
    final theme = Theme.of(context);
    final busy = useState(false);
    final stillFailing = useState(gate.result == BackupRecoveryResult.failed);

    Future<void> retry() async {
      if (busy.value) return;
      busy.value = true;
      final result = await gate.runRecovery();
      if (!context.mounted) return;
      if (result != BackupRecoveryResult.failed) {
        // Bootstrap continues from the await in lazyBootstrap and replaces this
        // screen with the real app.
        onRecovered();
        return;
      }
      busy.value = false;
      stillFailing.value = true;
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.restore_rounded, size: 48, color: theme.colorScheme.error),
                  const Gap(16),
                  Text(
                    text?.recoveryTitle ?? 'Restore not finished',
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const Gap(12),
                  Text(
                    text?.recoveryMessage ??
                        'An interrupted restore could not be completed, so the app stays on this screen '
                            'instead of opening data that may be only half restored. Your recovery journal '
                            'and the previous data are kept.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                  if (stillFailing.value) ...[
                    const Gap(12),
                    Text(
                      text?.recoveryStillFailing ??
                          'The restore still cannot be completed. Nothing was deleted. Fix the cause, '
                              'for example free some storage space, and try again.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const Gap(24),
                  FilledButton.icon(
                    onPressed: busy.value ? null : retry,
                    icon: busy.value
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh_rounded),
                    label: Text(text?.recoveryRetry ?? 'Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

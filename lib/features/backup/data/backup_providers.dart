import 'package:hiddify/core/analytics/analytics_controller.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/db/provider/db_providers.dart';
import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/haptic/haptic_service.dart';
import 'package:hiddify/core/localization/locale_preferences.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/dialog/widgets/experimental_feature_notice.dart';
import 'package:hiddify/core/theme/theme_preferences.dart';
import 'package:hiddify/features/backup/data/backup_service.dart';
import 'package:hiddify/features/backup/data/backup_store.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/priority_profiles/notifier/priority_profiles_notifier.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/stats/widget/side_bar_stats_overview.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Lives for the whole run so the same journal and service instance are used
/// by export, restore, and the startup recovery path.
final backupServiceProvider = Provider<BackupService>((ref) {
  final directories = ref.watch(appDirectoriesProvider).requireValue;
  return BackupService(
    store: DriftBackupStore(ref.watch(dbProvider)),
    preferences: ref.watch(sharedPreferencesProvider).requireValue,
    workingDir: directories.workingDir,
    baseDir: directories.baseDir,
    appVersion: () => ref.read(appInfoProvider).requireValue.presentVersion,
    // A running tunnel holds the old configs and preferences. Stop it before
    // the files change; the user connects again when they choose to.
    disconnect: () => ref.read(connectionNotifierProvider.notifier).abortConnection(),
    onRestored: () => _invalidateRestoredState(ref),
  );
});

/// A restore writes preferences behind every provider that caches one. They
/// are all invalidated together, after the write has been verified, so the
/// screens rebuild from the restored values instead of mixing two states.
///
/// The connection notifier is deliberately left alone: it is already
/// disconnected, and rebuilding it would start a second status stream. The Lite
/// access state is left alone too: a restored PIN would lock the interface
/// before the user has seen the result, so the dialog invalidates it once it is
/// dismissed.
void _invalidateRestoredState(Ref ref) {
  for (final provider in ConfigOptions.preferences.values) {
    ref.invalidate(provider);
  }
  // ConfigOption preferences that are not in the export map.
  ref.invalidate(ConfigOptions.enableClashApi);
  ref.invalidate(ConfigOptions.hideLocalProxyOnPick);
  ref.invalidate(ConfigOptions.enableFakeDns);
  ref.invalidate(ConfigOptions.independentDnsCache);
  ref.invalidate(ConfigOptions.chainStatus);
  ref.invalidate(ConfigOptions.extraSecurityMode);
  ref.invalidate(ConfigOptions.unblockerMode);
  ref.invalidate(rulesNotifierProvider);
  ref.invalidate(profilesNotifierProvider);
  ref.invalidate(profilesSortNotifierProvider);
  ref.invalidate(priorityProfilesProvider);
  ref.invalidate(activeProfileProvider);
  ref.invalidate(hasAnyProfileProvider);
  ref.invalidate(themePreferencesProvider);
  ref.invalidate(localePreferencesProvider);
  ref.invalidate(hapticServiceProvider);
  ref.invalidate(analyticsControllerProvider);

  // General preferences that are not part of ConfigOptions.
  ref.invalidate(Preferences.introCompleted);
  ref.invalidate(Preferences.autoAppsSelectionRegion);
  ref.invalidate(Preferences.autoAppsSelectionLastUpdate);
  ref.invalidate(Preferences.autoAppsSelectionOffByUser);
  ref.invalidate(Preferences.includeApps);
  ref.invalidate(Preferences.excludeApps);
  ref.invalidate(Preferences.priorityProfileIds);
  ref.invalidate(Preferences.perAppProxyEnabled);
  ref.invalidate(Preferences.perAppProxyMode);
  ref.invalidate(Preferences.markNewProfileActive);
  ref.invalidate(Preferences.dynamicNotification);
  ref.invalidate(Preferences.autoCheckIp);
  ref.invalidate(Preferences.showSleepingProxies);
  ref.invalidate(Preferences.betaUpdates);
  ref.invalidate(Preferences.reduceAnimations);
  ref.invalidate(Preferences.silentStart);
  ref.invalidate(Preferences.alwaysOnVpn);
  ref.invalidate(Preferences.actionAtClose);
  ref.invalidate(Preferences.warpConsentGiven);
  ref.invalidate(Preferences.psiphonConsentGiven);
  ref.invalidate(Preferences.logBufferSize);
  ref.invalidate(Preferences.logFilterLevel);
  ref.invalidate(Preferences.logFilterCategory);
  ref.invalidate(Preferences.profilesSort);
  ref.invalidate(Preferences.disableMemoryLimit);
  ref.invalidate(disableExperimentalFeatureNoticeProvider);
  ref.invalidate(showAllSidebarStatsProvider);
}

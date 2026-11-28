import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/features/backup/widget/backup_dialogs.dart';
import 'package:hiddify/features/common/general_pref_tiles.dart';
import 'package:hiddify/features/lite/notifier/lite_access_notifier.dart';
import 'package:hiddify/features/lite/widget/lite_pin_dialog.dart';
import 'package:hiddify/features/priority_profiles/notifier/priority_profiles_notifier.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<void> showLiteConnections(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const LiteConnectionsSheet(),
);

Future<void> showLiteSettings(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const LiteSettingsSheet(),
);

/// The saved connections of the Lite screen: read-only, because Priority chooses the active one.
/// Adding a subscription or a config stays in the Lite screen, so the first run needs no PIN;
/// choosing and switching connections happens only in the full interface.
class LiteConnectionsSheet extends ConsumerWidget {
  const LiteConnectionsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite;
    final priority = t.pages.settings.routing.priority;
    final theme = Theme.of(context);
    final profiles = ref.watch(profilesNotifierProvider);
    // With a group, Priority runs it and returns to a recovered higher connection by itself. With
    // no group, only the active connection runs; either way there is nothing to switch here.
    final groupOn = ref.watch(priorityProfilesProvider).length > 1;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text.connections, style: theme.textTheme.titleLarge),
                Text(
                  groupOn ? priority.profilesHint : text.singleConnection,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: profiles.when(
              data: (items) => ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final profile in items)
                    ListTile(
                      key: ValueKey(profile.id),
                      leading: Icon(switch (profile) {
                        RemoteProfileEntity() => Icons.cloud_rounded,
                        LocalProfileEntity() => Icons.description_rounded,
                      }),
                      title: Text(profile.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        profile.active
                            ? text.active
                            : switch (profile) {
                                RemoteProfileEntity() => text.remote,
                                LocalProfileEntity() => text.local,
                              },
                      ),
                      trailing: profile.active
                          ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
                          : null,
                    ),
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(text.noProfiles, style: theme.textTheme.titleMedium),
                          const Gap(4),
                          Text(
                            text.noProfilesHint,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              loading: () => const Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
              error: (error, _) => Padding(padding: const EdgeInsets.all(24), child: Text('$error')),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.add_rounded),
            title: Text(text.addConnection),
            onTap: () {
              Navigator.of(context).pop();
              unawaited(ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile());
            },
          ),
        ],
      ),
    );
  }
}

/// The Lite settings: language and appearance, and, once unlocked, the way into the full app.
class LiteSettingsSheet extends ConsumerWidget {
  const LiteSettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite;
    final theme = Theme.of(context);
    final access = ref.watch(liteAccessProvider);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text.settings, style: theme.textTheme.titleLarge),
                  Text(
                    text.settingsHint,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                const LocalePrefTile(),
                const ThemeModePrefTile(),
                const Divider(height: 1),
                if (access.unlocked) ...[
                  ListTile(
                    leading: const Icon(Icons.tune_rounded),
                    title: Text(text.fullInterface),
                    subtitle: Text(text.fullInterfaceHint),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).pop();
                      context.go('/settings');
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.backup_rounded),
                    title: Text(text.backup.backupTitle),
                    subtitle: Text(text.backup.backupHint),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => startBackup(context, ref),
                  ),
                  ListTile(
                    leading: const Icon(Icons.restore_rounded),
                    title: Text(text.backup.restoreTitle),
                    subtitle: Text(text.backup.restoreHint),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => startRestore(context, ref),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.pin_rounded),
                    title: Text(text.changePin),
                    onTap: () async {
                      final changed = await showLitePinDialog(context, mode: LitePinMode.change);
                      if (!changed || !context.mounted) return;
                      ref.read(inAppNotificationControllerProvider).showSuccessToast(text.pin.changed);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.lock_rounded),
                    title: Text(text.lockNow),
                    onTap: () {
                      Navigator.of(context).pop();
                      ref.read(liteAccessProvider.notifier).lock();
                      context.go('/lite');
                    },
                  ),
                ] else
                  ListTile(
                    enabled: false,
                    leading: const Icon(Icons.lock_outline_rounded),
                    title: Text(text.lockedHint),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

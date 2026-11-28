import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/features/home/widget/connection_button.dart';
import 'package:hiddify/features/lite/widget/lite_sheets.dart';
import 'package:hiddify/features/lite/widget/lite_version_label.dart';
import 'package:hiddify/features/priority_profiles/notifier/priority_profiles_notifier.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/gen/assets.gen.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The screen the app starts on: one connect button, the active connection, and the saved
/// connections. The rest of Hiddify is behind the PIN (see [LiteVersionLabel]).
class LiteHomePage extends ConsumerWidget {
  const LiteHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite;
    final theme = Theme.of(context);
    final profiles = ref.watch(profilesNotifierProvider).valueOrNull ?? const <ProfileEntity>[];
    final active = ref.watch(activeProfileProvider).valueOrNull;
    final groupIds = ref.watch(priorityProfilesProvider);
    final byId = {for (final profile in profiles) profile.id: profile};
    final groupNames = [
      for (final id in groupIds)
        if (byId[id] case final profile?) profile.name,
    ];
    final groupOn = groupNames.length > 1;

    final title = groupOn
        ? groupNames.first
        : active?.name ?? (profiles.isEmpty ? text.noProfiles : text.activeConnection);
    final subtitle = groupOn
        ? text.failoverCount(n: groupNames.length)
        : active != null
        ? text.singleConnection
        : text.noProfilesHint;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 12, 0),
                  child: Row(
                    children: [
                      Assets.images.logo.svg(height: 26),
                      const Gap(10),
                      Expanded(
                        child: Text(
                          text.title,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        tooltip: text.settings,
                        onPressed: () => showLiteSettings(context),
                        icon: const Icon(Icons.tune_rounded),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Column(
                      children: [
                        const Gap(8),
                        const ConnectionButton(),
                        const Gap(20),
                        Card(
                          margin: EdgeInsets.zero,
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                leading: Icon(
                                  groupOn ? Icons.swap_vert_circle_rounded : Icons.vpn_lock_rounded,
                                  color: theme.colorScheme.primary,
                                ),
                                title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                                trailing: IconButton(
                                  tooltip: text.connections,
                                  onPressed: () => showLiteConnections(context),
                                  icon: const Icon(Icons.chevron_right_rounded),
                                ),
                                onTap: () => showLiteConnections(context),
                              ),
                              if (groupOn) ...[
                                const Divider(height: 1),
                                for (final (index, name) in groupNames.indexed)
                                  ListTile(
                                    dense: true,
                                    leading: Icon(
                                      index == 0 ? Icons.flag_rounded : Icons.shield_outlined,
                                      size: 20,
                                      color: index == 0 ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                                    ),
                                    title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    trailing: Text(
                                      index == 0
                                          ? t.pages.settings.routing.priority.primary
                                          : t.pages.settings.routing.priority.reserve(n: index),
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                        if (profiles.isEmpty) ...[
                          const Gap(12),
                          Card(
                            margin: EdgeInsets.zero,
                            color: theme.colorScheme.secondaryContainer,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                children: [
                                  Text(text.noProfilesHint, textAlign: TextAlign.center),
                                  const Gap(12),
                                  FilledButton.icon(
                                    onPressed: () => ref
                                        .read(bottomSheetsNotifierProvider.notifier)
                                        .showAddProfile(),
                                    icon: const Icon(Icons.add_rounded),
                                    label: Text(text.addConnection),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const Gap(20),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () => showLiteConnections(context),
                                icon: const Icon(Icons.list_rounded),
                                label: Text(text.connections),
                              ),
                            ),
                            const Gap(12),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => showLiteSettings(context),
                                icon: const Icon(Icons.tune_rounded),
                                label: Text(text.settings),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const LiteVersionLabel(),
                const Gap(6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

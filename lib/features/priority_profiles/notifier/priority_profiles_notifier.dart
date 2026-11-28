import 'package:flutter/foundation.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_repository.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/utils/custom_loggers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'priority_profiles_notifier.g.dart';

/// The saved profiles taking part in multi-profile Priority, in failover order. Changing them
/// reconnects a running connection so the core runs the new group at once.
@Riverpod(keepAlive: true)
class PriorityProfiles extends _$PriorityProfiles with AppLogger {
  @override
  List<String> build() => ref.watch(Preferences.priorityProfileIds);

  Future<void> setSelection(List<String> ids) async {
    final seen = <String>{};
    final next = [
      for (final id in ids)
        if (id.isNotEmpty && seen.add(id)) id,
    ];
    final current = ref.read(Preferences.priorityProfileIds);
    if (listEquals(current, next)) return;
    await ref.read(Preferences.priorityProfileIds.notifier).update(next);
    loggy.info('priority group changed: ${next.isEmpty ? 'active profile only' : next.join(' → ')}');
    await _reconnectIfRunning();
  }

  /// A deleted profile leaves the group; the remaining order stays as it was.
  Future<void> removeProfile(String id) async {
    final current = ref.read(Preferences.priorityProfileIds);
    if (!current.contains(id)) return;
    await setSelection([for (final other in current) if (other != id) other]);
  }

  Future<void> _reconnectIfRunning() async {
    if (ref.read(ConfigOptions.balancerStrategy) != BalancerStrategy.priority) return;
    final status = ref.read(connectionNotifierProvider).valueOrNull;
    if (status == null || !status.isRunning) return;
    final active = await ref.read(activeProfileProvider.future);
    if (active == null) return;
    await ref.read(connectionNotifierProvider.notifier).reconnect(active);
  }
}

/// The tags of a running multi-profile group, and the profile each belongs to, as last built.
/// The Lite screen uses it to name the active connection and its protocol.
@Riverpod(keepAlive: true)
class PriorityGroupStatus extends _$PriorityGroupStatus {
  @override
  PriorityGroupConnection? build() => null;

  void remember(PriorityGroupConnection? connection) => state = connection; // ignore: use_setters_to_change_properties
}

/// Remembers the group a connect used, so the UI can show it without reading the profiles again.
void rememberPriorityGroup(Ref ref, PriorityGroupConnection? connection) =>
    ref.read(priorityGroupStatusProvider.notifier).remember(connection);

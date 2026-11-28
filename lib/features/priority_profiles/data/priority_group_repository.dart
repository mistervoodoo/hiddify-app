import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_builder.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'priority_group_repository.g.dart';

/// The config a connection runs with while multi-profile Priority is on.
class PriorityGroupConnection {
  const PriorityGroupConnection({
    required this.configPath,
    required this.name,
    required this.tags,
    required this.profileIds,
    required this.proxyNames,
  });

  /// The proxy-only config saved for this group.
  final String configPath;

  /// The name the core shows for the connection.
  final String name;

  /// The group's tags in priority order.
  final List<String> tags;

  /// The profile each tag came from.
  final Map<String, String> profileIds;

  /// The proxy's own name for each tag.
  final Map<String, String> proxyNames;
}

/// Builds the proxy-only config of the saved profiles chosen for multi-profile Priority, and
/// saves it for the core. Null when the group is off (no profile chosen, or another balancer
/// strategy than priority): the active profile then connects alone as before.
class PriorityGroupRepository {
  PriorityGroupRepository(this._ref);

  final Ref _ref;

  Future<PriorityGroupConnection?> resolve() async {
    final ids = _selectedIds();
    if (ids.isEmpty) return null;
    if (_ref.read(ConfigOptions.balancerStrategy) != BalancerStrategy.priority) return null;

    final repository = await _ref.read(profileRepositoryProvider.future);
    final profiles = <ProfileEntity>[];
    for (final id in ids) {
      final result = await repository.getById(id).run();
      if (result.isLeft()) {
        throw PriorityGroupFailure(result.getLeft().toNullable()?.toString() ?? 'A saved profile can not be read.');
      }
      if (result.getRight().toNullable() case final profile?) profiles.add(profile);
    }
    if (profiles.isEmpty) return null;

    final sources = <PriorityGroupSource>[];
    for (final profile in profiles) {
      final file = _ref.read(profilePathResolverProvider).file(profile.id);
      if (!await file.exists()) {
        throw PriorityGroupFailure(
          "The configuration of “${profile.name}” is missing. Update the connection, or choose another one.",
        );
      }
      sources.add(PriorityGroupSource(id: profile.id, name: profile.name, config: await file.readAsString()));
    }

    // A big subscription is megabytes of JSON: reading and rebuilding it should not hold the UI.
    final build = await Isolate.run(() => buildPriorityGroup(sources));
    final path = await _save(build.config);

    return PriorityGroupConnection(
      configPath: path,
      name: _connectionName(profiles),
      tags: build.tags,
      profileIds: build.profileIds,
      proxyNames: build.proxyNames,
    );
  }

  List<String> _selectedIds() {
    final seen = <String>{};
    return [
      for (final id in _ref.read(Preferences.priorityProfileIds))
        if (id.isNotEmpty && seen.add(id)) id,
    ];
  }

  String _connectionName(List<ProfileEntity> profiles) {
    if (profiles.length == 1) return profiles.first.name;
    return '${profiles.first.name} +${profiles.length - 1}';
  }

  /// Saves [content] under a name of its own. A group whose content changes gets a new name,
  /// so the core never renames its tags from an earlier build (see config.StableProxyTags), and
  /// the priority order saved with the options names exactly the tags the core builds.
  Future<String> _save(String content) async {
    final directory = _ref.read(profilePathResolverProvider).directory;
    if (!await directory.exists()) await directory.create(recursive: true);
    final digest = sha256.convert(utf8.encode(content)).toString();
    final file = File(p.join(directory.path, 'priority-${digest.substring(0, 16)}.json'));
    await file.writeAsString(content, flush: true);
    await _deleteOld(directory, file);
    return file.path;
  }

  /// The saved groups of earlier builds; the profiles themselves are untouched.
  Future<void> _deleteOld(Directory directory, File keep) async {
    await for (final entity in directory.list()) {
      if (entity is! File || entity.path == keep.path) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith('priority-') || !name.endsWith('.json')) continue;
      try {
        await entity.delete();
      } on FileSystemException {
        // another start may hold it; it is only a cache of a config
      }
    }
  }
}

@Riverpod(keepAlive: true)
PriorityGroupRepository priorityGroupRepository(Ref ref) => PriorityGroupRepository(ref);

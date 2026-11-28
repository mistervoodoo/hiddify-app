import 'dart:convert';

import 'package:hiddify/features/proxy/data/single_proxy_config.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';

/// One saved profile that takes part in the multi-profile Priority group, as its stored config
/// (the full config the core generated for it).
class PriorityGroupSource {
  const PriorityGroupSource({required this.id, required this.name, required this.config});

  final String id;
  final String name;
  final String config;
}

/// The proxy-only config of a multi-profile Priority group, and what its tags mean.
class PriorityGroupBuild {
  const PriorityGroupBuild({
    required this.config,
    required this.tags,
    required this.profileIds,
    required this.proxyNames,
  });

  /// The JSON to save and hand to the core: only `outbounds` and `endpoints`. The core builds
  /// the inbounds, DNS, routing, select and balance groups from the app's own settings, so the
  /// app-global settings stay in charge.
  final String config;

  /// The group's proxies in priority order (the first is the primary).
  final List<String> tags;

  /// The profile each tag came from.
  final Map<String, String> profileIds;

  /// The proxy's own name, without the tag's profile prefix and identity suffix.
  final Map<String, String> proxyNames;
}

/// A saved profile can not be put in the group: it has no usable proxy or can not be read.
class PriorityGroupFailure implements Exception {
  const PriorityGroupFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Builds the proxy-only config of a multi-profile Priority group.
///
/// Each [source] contributes its own proxies, in the order the core lists them (outbounds, then
/// endpoints), and the profiles come in the order given: the first profile's proxies are the
/// primary, the next profile's are its reserve, and so on. This is not a concatenation of the
/// profiles' configs:
///
///  * only their proxies are imported (never inbounds, DNS, routing, or the core's own groups);
///  * each proxy gets a tag of its own, so two profiles may use the same names safely;
///  * a `detour` to another proxy of the same profile is renamed with it; a detour to one of the
///    app's hidden outbounds (or to a group) is dropped, so the proxy still connects alone;
///  * `domain_resolver` is dropped, since it names a DNS server of the profile the group does not
///    import. The core resolves through the app's own DNS.
///
/// The sources are read and never changed.
PriorityGroupBuild buildPriorityGroup(Iterable<PriorityGroupSource> sources) {
  final outbounds = <Map<String, dynamic>>[];
  final endpoints = <Map<String, dynamic>>[];
  final tags = <String>[];
  final profileIds = <String, String>{};
  final proxyNames = <String, String>{};
  final seenProfiles = <String>{};

  for (final source in sources) {
    if (!seenProfiles.add(source.id)) continue;

    final config = _decode(source.config, source);
    final picked = _proxiesOf(config);
    if (picked.isEmpty) throw PriorityGroupFailure("The profile “${source.name}” has no usable proxy.");

    final tagMap = <String, String>{};
    final namesInProfile = <String>{};
    for (final (index, item) in picked.indexed) {
      final name = _uniqueName(item.tag, index, namesInProfile);
      final tag = '${_profileLabel(source)} · $name § ${_identity(source)}';
      tagMap[item.tag] = tag;
      tags.add(tag);
      profileIds[tag] = source.id;
      proxyNames[tag] = name;
    }

    for (final item in picked) {
      final proxy = Map<String, dynamic>.of(item.json);
      final tag = tagMap[item.tag];
      if (tag == null) continue;
      proxy['tag'] = tag;
      // The tag only has a meaning inside this profile: rename it with the proxy it names, and
      // drop it when it names something the group does not import.
      if (proxy['detour'] case final String detour) {
        if (tagMap[detour] case final mapped?) {
          proxy['detour'] = mapped;
        } else {
          proxy.remove('detour');
        }
      }
      // Names a DNS server of the profile, which the group does not import.
      proxy.remove('domain_resolver');
      (item.endpoint ? endpoints : outbounds).add(proxy);
    }
  }

  if (tags.isEmpty) throw const PriorityGroupFailure('No saved connection has a usable proxy.');

  return PriorityGroupBuild(
    config: jsonEncode({
      'outbounds': outbounds,
      'endpoints': endpoints,
    }),
    tags: tags,
    profileIds: profileIds,
    proxyNames: proxyNames,
  );
}

Map<String, dynamic> _decode(String content, PriorityGroupSource source) {
  try {
    final decoded = jsonDecode(content);
    if (decoded is Map<String, dynamic>) return decoded;
  } on FormatException {
    // reported below
  }
  throw PriorityGroupFailure("The profile “${source.name}” can not be read.");
}

typedef _PickedProxy = ({String tag, Map<String, dynamic> json, bool endpoint});

/// The profile's own proxies, in the order the core lists them: outbounds, then endpoints. The
/// groups, DNS outbounds and the app's hidden outbounds are left out, as the core leaves them out
/// of its proxy list.
List<_PickedProxy> _proxiesOf(Map<String, dynamic> config) {
  final proxies = <_PickedProxy>[];
  for (final (section, endpoint) in const [('outbounds', false), ('endpoints', true)]) {
    final list = config[section];
    if (list is! List) continue;
    for (final entry in list) {
      if (entry is! Map<String, dynamic>) continue;
      final tag = entry['tag'];
      final type = entry['type'];
      if (tag is! String || type is! String) continue;
      if (!isProfileProxy(tag: tag, type: type)) continue;
      proxies.add((tag: tag, json: entry, endpoint: endpoint));
    }
  }
  return proxies;
}

/// A name for the proxy that reads well and is unique in its profile: its own name without the
/// core's numbering, numbered again only when the profile has two of the same name.
String _uniqueName(String tag, int index, Set<String> used) {
  var name = _clean(baseTag(tag));
  if (name.isEmpty) name = 'proxy ${index + 1}';
  if (used.add(name)) return name;
  var n = 2;
  var candidate = '$name ($n)';
  while (!used.add(candidate)) {
    n++;
    candidate = '$name ($n)';
  }
  return candidate;
}

/// The profile's name as read in the tag. A separator of the core's own (`§`) is removed, so it
/// can not hide the tag or change how the core shortens it.
String _profileLabel(PriorityGroupSource source) {
  final label = _clean(source.name);
  return label.isEmpty ? 'Profile' : label;
}

/// The profile's identity in the tag, after the last `§`: the tag stays unique per profile even
/// when two profiles have the same name.
String _identity(PriorityGroupSource source) => _clean(source.id).replaceAll(' ', '-');

String _clean(String value) => value.replaceAll('§', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

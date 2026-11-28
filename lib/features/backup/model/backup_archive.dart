import 'dart:convert';

import 'package:hiddify/features/profile/model/profile_entity.dart';

/// The version written in the clear header of every `.hlb` file. It is checked
/// before the password is used, so a file from a newer app gets a precise
/// "unsupported version" error instead of a generic decryption failure.
const backupFormatVersion = 1;

/// The version of the decrypted JSON payload. It is independent of
/// [backupFormatVersion] so a future change to the payload can be detected even
/// if the envelope stays the same.
const backupPayloadSchemaVersion = 1;

const backupFileExtension = 'hlb';

/// The clear prefix of every archive. It lets the app reject an unrelated file
/// before doing any expensive key derivation.
const backupMagic = 'HIDDIFY-LITE-BACKUP';

/// The default number of PBKDF2-HMAC-SHA256 rounds. It is stored in the header
/// of each file, so old archives stay readable after this grows.
const backupDefaultKdfRounds = 210000;

/// The shortest backup password the UI accepts. This is a separate password
/// from the app PIN and is never stored anywhere.
const backupMinPasswordLength = 8;

/// Files larger than this are refused before the archive is read into memory
/// and again before decryption. A backup of even a very large subscription is
/// far smaller.
///
/// The limit must leave room for a payload that is already at
/// [backupMaxPayloadBytes] but does not compress. Gzip's worst case is the
/// input plus a few bytes per 64 KiB block (about 2.6 KiB for 32 MiB), the
/// clear header is bounded at 64 KiB by `BackupCrypto`, and the GCM tag is 16
/// bytes. 40 MiB covers that worst case with about 8 MiB of headroom, while
/// keeping both the archive and its decrypted copy far below the heap that a
/// phone app has. It is deliberately not tied to how well a typical JSON
/// payload compresses.
const backupMaxArchiveBytes = 40 * 1024 * 1024;

/// The limit on the decompressed payload, so a small file cannot expand until
/// the device runs out of memory.
///
/// Decoding holds the decompressed bytes, a UTF-8 string, and the parsed JSON
/// object graph at the same time; peak memory is several times this value. The
/// app does not request `largeHeap`, and phone app heaps are commonly a few
/// hundred MiB, so 32 MiB leaves room for the rest of the app while still being
/// far above a normal backup: preferences are a few KiB, profile metadata is a
/// few hundred bytes per profile, and generated configs are usually well under
/// a MiB each. A larger archive is refused instead of risking an OOM.
const backupMaxPayloadBytes = 32 * 1024 * 1024;

/// SharedPreferences keys that belong to the PIN. They are carried in the
/// dedicated [BackupPin] block (inside the encrypted payload), never in the
/// generic preference list, so they can be validated and confirmed separately.
const backupPinSaltKey = 'lite_pin_salt';
const backupPinHashKey = 'lite_pin_hash';
const backupPinRoundsKey = 'lite_pin_rounds';

const backupReservedPreferenceKeys = {backupPinSaltKey, backupPinHashKey, backupPinRoundsKey};

/// Device- or run-specific values. They are neither exported nor restored:
/// a backup should carry what the user chose, not where they happened to be.
///
/// - `started_by_user` is runtime connection state; restoring it would make a
///   fresh start try to bring the tunnel up by itself.
/// - `first_used_at`, `telegram_channel_offered_at`, `store_reviewed_by_user`
///   describe this install's history, not the user's settings.
/// - `last_seen_crash_report`, `crash_reports_version` describe this device's
///   crash reports.
/// - `beta_updates_joined_by` names a build of this device.
/// - `window_*` are this device's screen geometry.
/// - `trace-session-*` describe a temporary report session, not a setting.
/// - `profiles_update_*` are this install's update timer and failure history,
///   not user state; restoring them would make freshly restored subscriptions
///   look overdue or failing.
/// - `preferences_version` is the app's schema version; the current one is
///   kept after a restore so the app never skips its own migrations.
///
/// The recovery journal of an interrupted restore is a file in app-private
/// storage, never a preference, so it cannot be captured here at all.
const backupExcludedPreferenceKeys = {
  'started_by_user',
  'first_used_at',
  'telegram_channel_offered_at',
  'store_reviewed_by_user',
  'last_seen_crash_report',
  'crash_reports_version',
  'beta_updates_joined_by',
  'trace-session-until',
  'trace-session-level-before',
  'profiles_update_check',
  'profiles_update_failing_since',
  // The schema version of the preferences is this app's, not the archive's.
  // It is kept at the running app's value so migrations are not skipped.
  'preferences_version',
  'window_position',
  'window_size',
  'window_maximized',
};

/// The base class of every failure the backup feature reports. Messages are
/// written for the user and never contain secrets, profile links, or keys.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The password did not open the archive, or the authenticated ciphertext was
/// altered. AES-GCM cannot tell these apart by design, so both are one error.
class BackupWrongPasswordException extends BackupException {
  const BackupWrongPasswordException() : super('Wrong password or damaged backup file.');
}

/// The file is not a Hiddify Lite backup, or its clear header is malformed.
class BackupDamagedException extends BackupException {
  const BackupDamagedException([super.message = 'The backup file is damaged.']);
}

/// The archive or its decompressed payload is larger than this app will hold.
/// It is kept separate from [BackupDamagedException] so the user is told that
/// the file is too large rather than that it is corrupt.
class BackupTooLargeException extends BackupException {
  const BackupTooLargeException([super.message = 'The backup is too large.']);
}

/// The file was written by a newer version of the app.
class BackupUnsupportedVersionException extends BackupException {
  const BackupUnsupportedVersionException() : super('This backup was made by a newer version of the app.');
}

/// The decrypted payload does not describe a valid app state.
class BackupInvalidStructureException extends BackupException {
  const BackupInvalidStructureException([super.message = 'The backup content is not valid.']);
}

/// Writing the restored state failed. The caller decides whether the previous
/// state could be put back.
class BackupWriteException extends BackupException {
  const BackupWriteException([super.message = 'Could not write the restored data.']);
}

/// Rolling back a failed restore also failed. The recovery journal is kept, so
/// the next start can try again.
class BackupRollbackFailedException extends BackupException {
  const BackupRollbackFailedException([super.message = 'Could not roll back the restore.']);
}

enum BackupPreferenceType {
  string('string'),
  boolean('bool'),
  integer('int'),
  decimal('double'),
  stringList('stringList');

  const BackupPreferenceType(this.wireName);

  final String wireName;

  static BackupPreferenceType fromWireName(String value) {
    return values.firstWhere(
      (type) => type.wireName == value,
      orElse: () => throw const BackupInvalidStructureException('Unknown preference type.'),
    );
  }
}

/// One raw SharedPreferences entry. Types are kept so the restored value is
/// written back exactly as it was read, not as a re-encoded approximation.
class BackupPreference {
  const BackupPreference({required this.key, required this.type, required this.value});

  final String key;
  final BackupPreferenceType type;
  final Object value;

  Map<String, Object?> toJson() => {'key': key, 'type': type.wireName, 'value': value};

  factory BackupPreference.fromJson(Map<String, Object?> json) {
    final key = _string(json['key'], 'preference key');
    if (key.isEmpty) throw const BackupInvalidStructureException('A preference has no key.');
    if (backupReservedPreferenceKeys.contains(key)) {
      throw const BackupInvalidStructureException('The backup contains a reserved preference.');
    }
    final type = BackupPreferenceType.fromWireName(_string(json['type'], 'preference type'));
    final raw = json['value'];
    final value = switch (type) {
      BackupPreferenceType.string => _string(raw, 'preference value'),
      BackupPreferenceType.boolean => _bool(raw, 'preference value'),
      BackupPreferenceType.integer => _int(raw, 'preference value'),
      BackupPreferenceType.decimal => _double(raw, 'preference value'),
      BackupPreferenceType.stringList => _stringList(raw, 'preference value'),
    };
    return BackupPreference(key: key, type: type, value: value);
  }

  /// Reads every portable preference into a stable, sorted list.
  static List<BackupPreference> capture(Iterable<String> keys, Object? Function(String key) read) {
    final result = <BackupPreference>[];
    for (final key in keys.toList()..sort()) {
      if (backupReservedPreferenceKeys.contains(key) || backupExcludedPreferenceKeys.contains(key)) continue;
      final value = read(key);
      final preference = switch (value) {
        final String value => BackupPreference(key: key, type: BackupPreferenceType.string, value: value),
        final bool value => BackupPreference(key: key, type: BackupPreferenceType.boolean, value: value),
        final int value => BackupPreference(key: key, type: BackupPreferenceType.integer, value: value),
        final double value => BackupPreference(key: key, type: BackupPreferenceType.decimal, value: value),
        final List<String> value => BackupPreference(key: key, type: BackupPreferenceType.stringList, value: value),
        // A key owned by a plugin and not of a type the app understands is
        // left out rather than guessed at.
        _ => null,
      };
      if (preference != null) result.add(preference);
    }
    return result;
  }
}

/// A saved connection: every column of `profile_entries` plus the exact bytes
/// of its generated `configs/<id>.json`.
///
/// The config is kept verbatim rather than regenerated: it is what the core
/// runs, and re-parsing it could reorder tags and change the user's Priority.
class BackupProfile {
  const BackupProfile({
    required this.id,
    required this.type,
    required this.active,
    required this.name,
    required this.url,
    required this.lastUpdate,
    required this.updateInterval,
    required this.upload,
    required this.download,
    required this.total,
    required this.expire,
    required this.webPageUrl,
    required this.supportUrl,
    required this.populatedHeaders,
    required this.userOverride,
    required this.pinned,
    required this.config,
  });

  final String id;
  final ProfileType type;
  final bool active;
  final String name;
  final String? url;
  final DateTime lastUpdate;
  final Duration? updateInterval;
  final int? upload;
  final int? download;
  final int? total;
  final DateTime? expire;
  final String? webPageUrl;
  final String? supportUrl;
  final String? populatedHeaders;
  final String? userOverride;
  final bool pinned;

  /// The exact text of `configs/<id>.json`, or null when it was absent at
  /// export time (a remote profile that was never fetched).
  final String? config;

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type.name,
    'active': active,
    'name': name,
    'url': url,
    'lastUpdate': lastUpdate.toUtc().toIso8601String(),
    'updateIntervalSeconds': updateInterval?.inSeconds,
    'upload': upload,
    'download': download,
    'total': total,
    'expire': expire?.toUtc().toIso8601String(),
    'webPageUrl': webPageUrl,
    'supportUrl': supportUrl,
    'populatedHeaders': populatedHeaders,
    'userOverride': userOverride,
    'pinned': pinned,
    'config': config,
  };

  factory BackupProfile.fromJson(Map<String, Object?> json) {
    final id = _string(json['id'], 'profile id');
    if (id.isEmpty) throw const BackupInvalidStructureException('A connection has no id.');
    final type = ProfileType.values.firstWhere(
      (type) => type.name == json['type'],
      orElse: () => throw const BackupInvalidStructureException('A connection has an unknown type.'),
    );
    final name = _string(json['name'], 'profile name');
    if (name.isEmpty) throw const BackupInvalidStructureException('A connection has no name.');
    return BackupProfile(
      id: id,
      type: type,
      active: _bool(json['active'], 'profile active flag'),
      name: name,
      url: _nullableString(json['url'], 'profile url'),
      lastUpdate: _dateTime(json['lastUpdate'], 'profile last update'),
      updateInterval: _durationSeconds(json['updateIntervalSeconds']),
      upload: _nullableInt(json['upload'], 'profile upload'),
      download: _nullableInt(json['download'], 'profile download'),
      total: _nullableInt(json['total'], 'profile total'),
      expire: _nullableDateTime(json['expire'], 'profile expiry'),
      webPageUrl: _nullableString(json['webPageUrl'], 'profile web page url'),
      supportUrl: _nullableString(json['supportUrl'], 'profile support url'),
      populatedHeaders: _nullableString(json['populatedHeaders'], 'profile headers'),
      userOverride: _nullableString(json['userOverride'], 'profile override'),
      pinned: _bool(json['pinned'], 'profile pinned flag'),
      config: _nullableString(json['config'], 'profile config'),
    );
  }

  BackupProfile copyWith({bool? active, String? config, String? name}) => BackupProfile(
    id: id,
    type: type,
    active: active ?? this.active,
    name: name ?? this.name,
    url: url,
    lastUpdate: lastUpdate,
    updateInterval: updateInterval,
    upload: upload,
    download: download,
    total: total,
    expire: expire,
    webPageUrl: webPageUrl,
    supportUrl: supportUrl,
    populatedHeaders: populatedHeaders,
    userOverride: userOverride,
    pinned: pinned,
    config: config ?? this.config,
  );
}

/// One `app_proxy_entries` row (App-based routing selection).
class BackupAppProxy {
  const BackupAppProxy({required this.mode, required this.pkgName, required this.flags});

  final String mode;
  final String pkgName;
  final int flags;

  Map<String, Object?> toJson() => {'mode': mode, 'pkgName': pkgName, 'flags': flags};

  factory BackupAppProxy.fromJson(Map<String, Object?> json) {
    final mode = _string(json['mode'], 'app proxy mode');
    if (mode != 'include' && mode != 'exclude') {
      throw const BackupInvalidStructureException('An app routing entry has an unknown mode.');
    }
    final pkgName = _string(json['pkgName'], 'app package name');
    if (pkgName.isEmpty) throw const BackupInvalidStructureException('An app routing entry has no package name.');
    return BackupAppProxy(mode: mode, pkgName: pkgName, flags: _int(json['flags'], 'app routing flags'));
  }
}

/// The salted PBKDF2 verifier of the app PIN, exactly as Lite stores it. The
/// PIN itself is never part of the backup; it is checked by the user before a
/// restore so the new install cannot be left locked out.
class BackupPin {
  const BackupPin({required this.salt, required this.hash, required this.rounds});

  final String salt;
  final String hash;
  final int rounds;

  Map<String, Object?> toJson() => {'salt': salt, 'hash': hash, 'rounds': rounds};

  factory BackupPin.fromJson(Map<String, Object?> json) {
    final salt = _string(json['salt'], 'pin salt');
    final hash = _string(json['hash'], 'pin hash');
    final rounds = _int(json['rounds'], 'pin rounds');
    if (rounds <= 0 || rounds > _maxPinRounds) {
      throw const BackupInvalidStructureException('The PIN data has an invalid cost.');
    }
    try {
      final saltBytes = base64Decode(salt);
      final hashBytes = base64Decode(hash);
      if (saltBytes.length < 8 || saltBytes.length > 64 || hashBytes.length < 16 || hashBytes.length > 128) {
        throw const BackupInvalidStructureException('The PIN data is incomplete.');
      }
    } on FormatException {
      throw const BackupInvalidStructureException('The PIN data is not valid.');
    }
    return BackupPin(salt: salt, hash: hash, rounds: rounds);
  }
}

/// Everything inside the encrypted payload. The order of [profiles] is not
/// meaningful by itself (the app sorts connections in the UI); the user's
/// order lives in `priority_profile_ids` and `priority-order`, which are part
/// of [preferences].
class BackupManifest {
  const BackupManifest({
    required this.schema,
    required this.createdAt,
    required this.appVersion,
    required this.profiles,
    required this.appProxies,
    required this.preferences,
    required this.pin,
    required this.routeRules,
  });

  final int schema;
  final DateTime createdAt;
  final String appVersion;
  final List<BackupProfile> profiles;
  final List<BackupAppProxy> appProxies;
  final List<BackupPreference> preferences;
  final BackupPin? pin;

  /// `route_rule.proto` as base64, or null when no custom rules were saved.
  final String? routeRules;

  String? get activeProfileId {
    for (final profile in profiles) {
      if (profile.active) return profile.id;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'schema': schema,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'appVersion': appVersion,
    'profiles': [for (final profile in profiles) profile.toJson()],
    'appProxies': [for (final proxy in appProxies) proxy.toJson()],
    'preferences': [for (final preference in preferences) preference.toJson()],
    'pin': pin?.toJson(),
    'routeRules': routeRules,
  };

  factory BackupManifest.fromJson(Map<String, Object?> json) {
    final schema = _int(json['schema'], 'payload schema');
    if (schema != backupPayloadSchemaVersion) {
      throw const BackupUnsupportedVersionException();
    }
    final list = <BackupProfile>[];
    for (final raw in _list(json['profiles'], 'profiles')) {
      list.add(BackupProfile.fromJson(_map(raw, 'profile')));
    }
    final proxies = <BackupAppProxy>[];
    for (final raw in _list(json['appProxies'], 'app proxy list')) {
      proxies.add(BackupAppProxy.fromJson(_map(raw, 'app proxy')));
    }
    final preferences = <BackupPreference>[];
    for (final raw in _list(json['preferences'], 'preferences')) {
      preferences.add(BackupPreference.fromJson(_map(raw, 'preference')));
    }
    final pinJson = json['pin'];
    final routeRules = _nullableString(json['routeRules'], 'route rules');
    return BackupManifest(
      schema: schema,
      createdAt: _dateTime(json['createdAt'], 'creation time'),
      appVersion: _string(json['appVersion'], 'app version'),
      profiles: list,
      appProxies: proxies,
      preferences: preferences,
      pin: pinJson == null ? null : BackupPin.fromJson(_map(pinJson, 'pin')),
      routeRules: routeRules,
    );
  }

  /// Structure checks that can be made without touching the current data.
  /// The service also asks the protobuf parser to read [routeRules] and the
  /// JSON parser to read every config, because those libraries are the real
  /// definition of "valid".
  void validate() {
    if (schema != backupPayloadSchemaVersion) throw const BackupUnsupportedVersionException();

    final ids = <String>{};
    var active = 0;
    for (final profile in profiles) {
      if (!_safeConfigFileName.hasMatch(profile.id)) {
        throw const BackupInvalidStructureException('A connection id in the backup is not safe to use.');
      }
      if (!ids.add(profile.id)) {
        throw const BackupInvalidStructureException('The backup contains the same connection twice.');
      }
      if (profile.active) active++;
      if (profile.active && profile.url == null && profile.type == ProfileType.remote) {
        throw const BackupInvalidStructureException('A subscription in the backup has no address.');
      }
      if (profile.type == ProfileType.remote && (profile.url == null || profile.url!.isEmpty)) {
        throw const BackupInvalidStructureException('A subscription in the backup has no address.');
      }
      if (profile.type == ProfileType.local && profile.url != null) {
        throw const BackupInvalidStructureException('A local connection has an unexpected address.');
      }
      final config = profile.config;
      if (config != null) _validateConfig(config);
    }
    if (active > 1) {
      throw const BackupInvalidStructureException('The backup has more than one active connection.');
    }

    final seenProxies = <String>{};
    for (final proxy in appProxies) {
      if (!seenProxies.add('${proxy.mode}\u0000${proxy.pkgName}')) {
        throw const BackupInvalidStructureException('The backup contains the same app twice.');
      }
    }

    final keys = <String>{};
    for (final preference in preferences) {
      if (!keys.add(preference.key)) {
        throw const BackupInvalidStructureException('The backup contains the same setting twice.');
      }
    }
  }

  static void _validateConfig(String config) {
    final trimmed = config.startsWith('\uFEFF') ? config.substring(1) : config;
    if (trimmed.trim().isEmpty) {
      throw const BackupInvalidStructureException('A connection has an empty configuration.');
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) {
        throw const BackupInvalidStructureException('A connection configuration is not an object.');
      }
    } on FormatException {
      throw const BackupInvalidStructureException('A connection configuration is not valid JSON.');
    }
  }
}

/// Profile ids become `configs/<id>.json`, so they must not be able to escape
/// that directory. The app generates UUID-like ids and only uses this format.
final _safeConfigFileName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$');

/// The PIN verifier is re-run when the user confirms it, so its cost is capped
/// as well as the archive's own.
const _maxPinRounds = 2000000;

// --- JSON helpers ---------------------------------------------------------

Map<String, Object?> _map(Object? value, String field) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, Object?>();
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

List<Object?> _list(Object? value, String field) {
  if (value is List) return value.cast<Object?>();
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

String _string(Object? value, String field) {
  if (value is String) return value;
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

String? _nullableString(Object? value, String field) {
  if (value == null || value is String) return value as String?;
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

bool _bool(Object? value, String field) {
  if (value is bool) return value;
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

int _int(Object? value, String field) {
  if (value is int) return value;
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

int? _nullableInt(Object? value, String field) {
  if (value == null || value is int) return value as int?;
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

double _double(Object? value, String field) {
  if (value is num) return value.toDouble();
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

List<String> _stringList(Object? value, String field) {
  if (value is List && value.every((element) => element is String)) {
    return value.cast<String>();
  }
  throw BackupInvalidStructureException('The backup has an invalid $field.');
}

DateTime _dateTime(Object? value, String field) {
  final parsed = DateTime.tryParse(_string(value, field));
  if (parsed == null) throw BackupInvalidStructureException('The backup has an invalid $field.');
  return parsed;
}

DateTime? _nullableDateTime(Object? value, String field) {
  if (value == null) return null;
  return _dateTime(value, field);
}

Duration? _durationSeconds(Object? value) {
  if (value == null) return null;
  final seconds = _int(value, 'profile update interval');
  if (seconds < 0) throw const BackupInvalidStructureException('A connection has an invalid update interval.');
  // ProfileEntries stores the interval in whole seconds, so the archive does
  // the same and a restore cannot change the value.
  return Duration(seconds: seconds);
}

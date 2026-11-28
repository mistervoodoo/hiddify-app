import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hiddify/core/preferences/preferences_migration.dart';
import 'package:hiddify/features/backup/data/backup_crypto.dart';
import 'package:hiddify/features/backup/data/backup_store.dart';
import 'package:hiddify/features/backup/model/backup_archive.dart';
import 'package:hiddify/features/lite/model/lite_pin.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// What a restore changed. Counts come from the archive, not from a guess.
class RestoreOutcome {
  const RestoreOutcome({
    required this.profiles,
    required this.appProxies,
    required this.preferences,
    required this.pinRestored,
  });

  final int profiles;
  final int appProxies;
  final int preferences;
  final bool pinRestored;
}

/// The result of looking for a restore that was interrupted by a crash.
enum BackupRecoveryResult {
  /// No journal was present.
  none,

  /// An unfinished restore was rolled back to the state before it.
  rolledBack,

  /// A finished restore had only its temporary files left; they were removed.
  finished,

  /// The journal was there but could not be read or applied. It is kept for the
  /// next start.
  failed,
}

enum _RestorePhase { staged, database, configs, settings, committed }

/// Export and full-replacement restore of the whole Lite user state.
///
/// Restore never destroys the current state before the archive has been
/// decrypted and fully validated in memory. It then stages the new config
/// files, writes an encrypted recovery journal, and only after that touches the
/// database, the config directory, and the preferences. A failure at any point
/// runs the same rollback the next start uses, so a crash cannot leave the app
/// between two states without a way back.
class BackupService {
  BackupService({
    required BackupStore store,
    required SharedPreferences preferences,
    required Directory workingDir,
    required Directory baseDir,
    required String Function() appVersion,
    Future<void> Function()? disconnect,
    void Function()? onRestored,
    BackupCrypto crypto = const BackupCrypto(),
    DateTime Function() now = DateTime.now,
    int kdfRounds = backupDefaultKdfRounds,
    Future<void> Function()? cleanupTemporaryFiles,
  }) : _store = store,
       _preferences = preferences,
       _workingDir = workingDir,
       _baseDir = baseDir,
       _appVersion = appVersion,
       _disconnect = disconnect,
       _onRestored = onRestored,
       _crypto = crypto,
       _now = now,
       _kdfRounds = kdfRounds,
       _cleanupTemporaryFilesOverride = cleanupTemporaryFiles;

  final BackupStore _store;
  final SharedPreferences _preferences;
  final Directory _workingDir;
  final Directory _baseDir;
  final String Function() _appVersion;
  final Future<void> Function()? _disconnect;
  final void Function()? _onRestored;
  final BackupCrypto _crypto;
  final DateTime Function() _now;
  final int _kdfRounds;

  /// Lets a test make the cleanup fail after the commit, the way a read-only
  /// or full filesystem would. Production leaves it null and deletes the files.
  final Future<void> Function()? _cleanupTemporaryFilesOverride;

  Directory get configsDir => Directory(p.join(_workingDir.path, 'configs'));
  Directory get stagingDir => Directory(p.join(_workingDir.path, 'configs.restore.new'));
  Directory get oldConfigsDir => Directory(p.join(_workingDir.path, 'configs.restore.old'));
  File get journalFile => File(p.join(_workingDir.path, 'backup_restore.journal'));
  File get journalTempFile => File(p.join(_workingDir.path, 'backup_restore.journal.tmp'));
  File get journalKeyFile => File(p.join(_workingDir.path, 'backup_restore.key'));
  File get journalKeyTempFile => File(p.join(_workingDir.path, 'backup_restore.key.tmp'));
  File get rulesFile => File(p.join(_baseDir.path, 'route_rule.proto'));

  // --- export ------------------------------------------------------------

  /// Builds a complete snapshot and encrypts it. It never writes the app state
  /// and never puts the password anywhere.
  Future<Uint8List> createArchive({required String password}) async {
    if (password.length < backupMinPasswordLength) {
      throw const BackupException('The backup password is too short.');
    }
    final profiles = await _store.readProfiles();
    final withConfigs = <BackupProfile>[];
    for (final profile in profiles) {
      final file = _configFile(profile.id, inDirectory: configsDir);
      final config = await file.exists() ? await file.readAsString() : null;
      withConfigs.add(profile.copyWith(config: config));
    }
    final appProxies = await _store.readAppProxies();
    final preferences = _capturePreferences(portableOnly: true);
    final pin = _readPin();
    final routeRules = await _readRouteRulesBase64();

    final manifest = BackupManifest(
      schema: backupPayloadSchemaVersion,
      createdAt: _now().toUtc(),
      appVersion: _appVersion(),
      profiles: withConfigs,
      appProxies: appProxies,
      preferences: preferences,
      pin: pin,
      routeRules: routeRules,
    );
    manifest.validate();
    _validateRouteRules(manifest.routeRules);

    final rounds = _kdfRounds;
    final version = manifest.appVersion;
    return Isolate.run(
      () => const BackupCrypto().encode(manifest: manifest, password: password, appVersion: version, rounds: rounds),
    );
  }

  // --- inspect -----------------------------------------------------------

  /// Decrypts and validates the archive without changing anything. This is the
  /// only step allowed before the user sees the replacement warning.
  Future<BackupManifest> inspect({required Uint8List archive, required String password}) async {
    final manifest = await Isolate.run(() => const BackupCrypto().decode(archive: archive, password: password));
    manifest.validate();
    _validateRouteRules(manifest.routeRules);
    _validateSavedReferences(manifest);
    return manifest;
  }

  /// Checks a PIN against the verifier carried in the archive. The PIN is not
  /// stored in the backup, and this only proves the user knows it before a
  /// restore could lock them out of the full interface.
  Future<bool> confirmPin(BackupManifest manifest, String pin) async {
    final saved = manifest.pin;
    if (saved == null) return true;
    final salt = base64Decode(saved.salt);
    final expected = base64Decode(saved.hash);
    final actual = await Isolate.run(() => deriveLitePin(pin, salt, rounds: saved.rounds));
    return constantTimeEquals(actual, expected);
  }

  // --- restore -----------------------------------------------------------

  /// Replaces every profile, config, preference, rule, and the PIN with the
  /// archive's. No merge: anything not in the archive is removed.
  Future<RestoreOutcome> restore(BackupManifest manifest) async {
    manifest.validate();
    _validateRouteRules(manifest.routeRules);
    _validateSavedReferences(manifest);

    final profiles = _withActiveProfile(manifest.profiles);
    final appProxies = manifest.appProxies;

    final oldProfiles = await _store.readProfiles();
    final oldAppProxies = await _store.readAppProxies();
    final oldPreferences = _capturePreferences(portableOnly: false);
    final oldPin = _readPin();
    final oldRouteRules = await _readRouteRulesBase64();
    final hadConfigsDir = await configsDir.exists();
    // The archive deliberately leaves this out; keep this app's schema version.
    final migrationVersion = _preferences.getInt(PreferencesMigration.versionKey);

    var databaseChanged = false;
    var settingsChanged = false;
    var oldConfigsMoved = false;
    var configsSwapped = false;

    final journal = _Journal(
      phase: _RestorePhase.staged,
      oldProfiles: oldProfiles,
      oldAppProxies: oldAppProxies,
      oldPreferences: oldPreferences,
      oldPin: oldPin,
      oldRouteRules: oldRouteRules,
      hadConfigsDir: hadConfigsDir,
    );

    try {
      await _stageConfigs(profiles);
      await _writeJournal(journal);

      await _disconnect?.call();

      // Each phase is written before the change it announces. A crash between
      // the write and the change is harmless: recovery repeats a rollback that
      // may not be needed, never misses one that is.
      await _writeJournal(journal.copyWithPhase(_RestorePhase.database));
      databaseChanged = true;
      await _store.replaceAll(profiles: profiles, appProxies: appProxies);

      await _writeJournal(journal.copyWithPhase(_RestorePhase.configs));
      await _swapConfigs(hadConfigsDir: hadConfigsDir, onOldMoved: () => oldConfigsMoved = true);
      configsSwapped = true;

      // From here on a rollback must rewrite the preferences even if the first
      // write fails halfway through clear().
      await _writeJournal(journal.copyWithPhase(_RestorePhase.settings));
      settingsChanged = true;
      await _applyPreferences(manifest.preferences, manifest.pin, migrationVersion: migrationVersion);
      await _writeRouteRules(manifest.routeRules);

      await _verifyRestored(manifest, profiles, appProxies);
      await _writeJournal(journal.copyWithPhase(_RestorePhase.committed));

      // The restore is complete and verified. A failure to delete the temporary
      // files must not reach the rollback below: it would undo a finished
      // restore. The committed journal stays, and the next start only retries
      // this cleanup.
      try {
        await _cleanupTemporaryFiles();
      } catch (_) {
        // Left for recoverInterruptedRestore on the next start.
      }
      _onRestored?.call();

      return RestoreOutcome(
        profiles: profiles.length,
        appProxies: appProxies.length,
        preferences: manifest.preferences.length,
        pinRestored: manifest.pin != null,
      );
    } catch (error, stackTrace) {
      try {
        await _rollback(
          oldProfiles: oldProfiles,
          oldAppProxies: oldAppProxies,
          oldPreferences: oldPreferences,
          oldPin: oldPin,
          oldRouteRules: oldRouteRules,
          hadConfigsDir: hadConfigsDir,
          databaseChanged: databaseChanged,
          settingsChanged: settingsChanged,
          oldConfigsMoved: oldConfigsMoved,
          configsSwapped: configsSwapped,
          recovering: false,
        );
      } catch (rollbackError, _) {
        throw const BackupRollbackFailedException(
          'Restore failed and the previous state could not be fully restored. '
          'Restart the app to let it recover.',
        );
      }
      if (error is BackupException) rethrow;
      Error.throwWithStackTrace(const BackupWriteException(), stackTrace);
    }
  }

  // --- startup recovery --------------------------------------------------

  /// Removes leftovers of a restore that crashed before it wrote its journal.
  /// Nothing has been replaced at that point, so these files are only copies of
  /// the staged archive and the random journal key.
  static Future<void> cleanupOrphanedFiles(Directory workingDir) async {
    Future<void> deleteDirectory(String name) async {
      final directory = Directory(p.join(workingDir.path, name));
      if (await directory.exists()) await directory.delete(recursive: true);
    }

    Future<void> deleteFile(String name) async {
      final file = File(p.join(workingDir.path, name));
      if (await file.exists()) await file.delete();
    }

    await deleteDirectory('configs.restore.new');
    await deleteDirectory('configs.restore.old');
    await deleteFile('backup_restore.journal.tmp');
    await deleteFile('backup_restore.key');
    await deleteFile('backup_restore.key.tmp');
  }

  /// Called before the app opens its database. If a restore was interrupted,
  /// this either finishes its cleanup or puts the previous state back.
  Future<BackupRecoveryResult> recoverInterruptedRestore() async {
    if (!await journalFile.exists()) return BackupRecoveryResult.none;
    final _Journal journal;
    try {
      journal = await _readJournal();
    } catch (_) {
      return BackupRecoveryResult.failed;
    }

    try {
      if (journal.phase == _RestorePhase.committed) {
        // The restore is complete. Only temporary files are left, so a cleanup
        // failure is not a reason to block startup or roll anything back; the
        // journal stays and the next start tries again.
        try {
          await _cleanupTemporaryFiles();
        } catch (_) {
          // Retried on the next start.
        }
        return BackupRecoveryResult.finished;
      }
      await _rollback(
        oldProfiles: journal.oldProfiles,
        oldAppProxies: journal.oldAppProxies,
        oldPreferences: journal.oldPreferences,
        oldPin: journal.oldPin,
        oldRouteRules: journal.oldRouteRules,
        hadConfigsDir: journal.hadConfigsDir,
        databaseChanged: journal.phase.index >= _RestorePhase.database.index,
        settingsChanged: journal.phase.index >= _RestorePhase.settings.index,
        // A recovery cannot know how far the swap got; the directory-level
        // path inspects the directories themselves.
        oldConfigsMoved: false,
        configsSwapped: false,
        recovering: true,
      );
      return BackupRecoveryResult.rolledBack;
    } catch (_) {
      return BackupRecoveryResult.failed;
    }
  }

  // --- staging and swapping ---------------------------------------------

  Future<void> _stageConfigs(List<BackupProfile> profiles) async {
    if (await stagingDir.exists()) await stagingDir.delete(recursive: true);
    await stagingDir.create(recursive: true);
    for (final profile in profiles) {
      final config = profile.config;
      if (config == null) continue;
      final file = _configFile(profile.id, inDirectory: stagingDir);
      await file.writeAsString(config, flush: true);
    }
  }

  Future<void> _swapConfigs({required bool hadConfigsDir, required void Function() onOldMoved}) async {
    if (await oldConfigsDir.exists()) await oldConfigsDir.delete(recursive: true);
    if (hadConfigsDir) {
      await configsDir.rename(oldConfigsDir.path);
      onOldMoved();
    } else if (await configsDir.exists()) {
      await configsDir.delete(recursive: true);
    }
    await stagingDir.rename(configsDir.path);
  }

  /// Puts the config directory back after a failed restore, given what the
  /// in-process rollback actually did. This is the precise path.
  Future<void> _restoreConfigsDir({
    required bool hadConfigsDir,
    required bool oldConfigsMoved,
    required bool configsSwapped,
  }) async {
    if (configsSwapped) {
      if (await configsDir.exists()) await configsDir.delete(recursive: true);
    }
    if (await stagingDir.exists()) await stagingDir.delete(recursive: true);
    if (oldConfigsMoved && !await configsDir.exists() && await oldConfigsDir.exists()) {
      await oldConfigsDir.rename(configsDir.path);
    } else if (!hadConfigsDir && !oldConfigsMoved && await configsDir.exists()) {
      // There was no config directory before the restore, so one that appeared
      // without an old directory to put back is the staged archive's.
      if (!configsSwapped) await configsDir.delete(recursive: true);
    }
  }

  /// The directory-level recovery after a crash. The journal says a swap may
  /// have started; the directories show how far it got.
  Future<void> _recoverConfigsDir({required bool hadConfigsDir}) async {
    if (await stagingDir.exists()) await stagingDir.delete(recursive: true);
    if (await oldConfigsDir.exists()) {
      if (await configsDir.exists()) await configsDir.delete(recursive: true);
      await oldConfigsDir.rename(configsDir.path);
    } else if (!hadConfigsDir && await configsDir.exists()) {
      await configsDir.delete(recursive: true);
    }
  }

  // --- preferences, PIN, rules ------------------------------------------

  List<BackupPreference> _capturePreferences({required bool portableOnly}) {
    final keys = _preferences.getKeys().toList()..sort();
    final result = <BackupPreference>[];
    for (final key in keys) {
      if (backupReservedPreferenceKeys.contains(key)) continue;
      if (portableOnly && backupExcludedPreferenceKeys.contains(key)) continue;
      final value = _preferences.get(key);
      final preference = switch (value) {
        final String value => BackupPreference(key: key, type: BackupPreferenceType.string, value: value),
        final bool value => BackupPreference(key: key, type: BackupPreferenceType.boolean, value: value),
        final int value => BackupPreference(key: key, type: BackupPreferenceType.integer, value: value),
        final double value => BackupPreference(key: key, type: BackupPreferenceType.decimal, value: value),
        final List<String> value => BackupPreference(key: key, type: BackupPreferenceType.stringList, value: value),
        _ => null,
      };
      if (preference != null) result.add(preference);
    }
    return result;
  }

  BackupPin? _readPin() {
    final salt = _preferences.getString(backupPinSaltKey);
    final hash = _preferences.getString(backupPinHashKey);
    if (salt == null || hash == null || salt.isEmpty || hash.isEmpty) return null;
    return BackupPin(salt: salt, hash: hash, rounds: _preferences.getInt(backupPinRoundsKey) ?? litePinDefaultRounds);
  }

  Future<void> _applyPreferences(List<BackupPreference> entries, BackupPin? pin, {int? migrationVersion}) async {
    if (!await _preferences.clear()) {
      throw const BackupWriteException('Could not clear the current settings.');
    }
    for (final entry in entries) {
      final written = switch (entry.type) {
        BackupPreferenceType.string => await _preferences.setString(entry.key, entry.value as String),
        BackupPreferenceType.boolean => await _preferences.setBool(entry.key, entry.value as bool),
        BackupPreferenceType.integer => await _preferences.setInt(entry.key, entry.value as int),
        BackupPreferenceType.decimal => await _preferences.setDouble(entry.key, entry.value as double),
        BackupPreferenceType.stringList => await _preferences.setStringList(
          entry.key,
          (entry.value as List<String>).toList(),
        ),
      };
      if (!written) throw BackupWriteException('Could not write the setting “${entry.key}”.');
    }
    if (pin != null) {
      if (!await _preferences.setString(backupPinSaltKey, pin.salt) ||
          !await _preferences.setString(backupPinHashKey, pin.hash) ||
          !await _preferences.setInt(backupPinRoundsKey, pin.rounds)) {
        throw const BackupWriteException('Could not write the restored PIN.');
      }
    }
    if (migrationVersion != null) {
      if (!await _preferences.setInt(PreferencesMigration.versionKey, migrationVersion)) {
        throw const BackupWriteException('Could not write the settings version.');
      }
    }
  }

  Future<String?> _readRouteRulesBase64() async {
    if (!await rulesFile.exists()) return null;
    return base64Encode(await rulesFile.readAsBytes());
  }

  Future<void> _writeRouteRules(String? encoded) async {
    if (encoded == null) {
      if (await rulesFile.exists()) await rulesFile.delete();
      return;
    }
    await rulesFile.parent.create(recursive: true);
    await rulesFile.writeAsBytes(base64Decode(encoded), flush: true);
  }

  static void _validateRouteRules(String? encoded) {
    if (encoded == null) return;
    try {
      final bytes = base64Decode(encoded);
      if (bytes.length > 64 * 1024 * 1024) {
        throw const BackupInvalidStructureException('The routing rules in the backup are too large.');
      }
      RouteRule.fromBuffer(bytes);
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupInvalidStructureException('The routing rules in the backup are not valid.');
    }
  }

  // --- reference validation ---------------------------------------------

  /// Priority and extra-security store profile ids. A restored id that does not
  /// exist would silently change what the core runs, so it is refused before
  /// anything is written.
  static void _validateSavedReferences(BackupManifest manifest) {
    final ids = {for (final profile in manifest.profiles) profile.id};
    BackupPreference? find(String key) {
      for (final entry in manifest.preferences) {
        if (entry.key == key) return entry;
      }
      return null;
    }

    void checkList(String key) {
      final preference = find(key);
      if (preference == null || preference.type != BackupPreferenceType.string) return;
      final value = preference.value as String;
      for (final id in value.split(';')) {
        if (id.isNotEmpty && !ids.contains(id)) {
          throw const BackupInvalidStructureException(
            'A saved connection order refers to a connection that is not in the backup.',
          );
        }
      }
    }

    checkList('priority_profile_ids');
    for (final key in const ['extra-security-profile-id', 'unblocker-profile-id']) {
      final preference = find(key);
      if (preference == null || preference.type != BackupPreferenceType.string) continue;
      final id = preference.value as String;
      if (id.isNotEmpty && !ids.contains(id)) {
        throw const BackupInvalidStructureException(
          'A chain setting refers to a connection that is not in the backup.',
        );
      }
    }
  }

  static List<BackupProfile> _withActiveProfile(List<BackupProfile> profiles) {
    if (profiles.isEmpty || profiles.any((profile) => profile.active)) return profiles;
    final first = profiles.first;
    return [first.copyWith(active: true), ...profiles.skip(1)];
  }

  // --- verification ------------------------------------------------------

  Future<void> _verifyRestored(
    BackupManifest manifest,
    List<BackupProfile> profiles,
    List<BackupAppProxy> appProxies,
  ) async {
    final savedProfiles = await _store.readProfiles();
    if (savedProfiles.length != profiles.length) {
      throw const BackupWriteException('The connections were not all restored.');
    }
    final savedById = {for (final profile in savedProfiles) profile.id: profile};
    for (final profile in profiles) {
      final saved = savedById[profile.id];
      if (saved == null || !_sameProfile(profile, saved)) {
        throw const BackupWriteException('A restored connection does not match the backup.');
      }
      final config = profile.config;
      if (config != null) {
        final file = _configFile(profile.id, inDirectory: configsDir);
        if (!await file.exists() || await file.readAsString() != config) {
          throw const BackupWriteException('A restored configuration does not match the backup.');
        }
      }
    }

    final savedProxies = await _store.readAppProxies();
    if (savedProxies.length != appProxies.length) {
      throw const BackupWriteException('The app routing list was not fully restored.');
    }
    final proxyKeys = {for (final proxy in savedProxies) '${proxy.mode}\u0000${proxy.pkgName}': proxy.flags};
    for (final proxy in appProxies) {
      if (proxyKeys['${proxy.mode}\u0000${proxy.pkgName}'] != proxy.flags) {
        throw const BackupWriteException('The app routing list does not match the backup.');
      }
    }

    for (final entry in manifest.preferences) {
      final actual = _preferences.get(entry.key);
      if (!_samePreferenceValue(entry, actual)) {
        throw BackupWriteException('The setting “${entry.key}” was not restored.');
      }
    }
    final pin = _readPin();
    if (manifest.pin == null) {
      if (pin != null || _preferences.containsKey(backupPinHashKey)) {
        throw const BackupWriteException('The old PIN was not removed.');
      }
    } else if (!pinMatches(manifest.pin, pin)) {
      throw const BackupWriteException('The PIN was not restored.');
    }

    final rules = await _readRouteRulesBase64();
    if (rules != manifest.routeRules) {
      throw const BackupWriteException('The routing rules were not restored.');
    }
  }

  /// Whether a PIN verifier read back from storage is the one the archive
  /// carries. All three fields matter: two verifiers with the same salt and
  /// hash but a different cost are not interchangeable.
  @visibleForTesting
  static bool pinMatches(BackupPin? expected, BackupPin? actual) {
    if (expected == null || actual == null) return expected == null && actual == null;
    return expected.salt == actual.salt && expected.hash == actual.hash && expected.rounds == actual.rounds;
  }

  static bool _sameProfile(BackupProfile expected, BackupProfile actual) {
    final a = expected.toJson()..remove('config');
    final b = actual.toJson()..remove('config');
    return _sameJson(a, b);
  }

  static bool _samePreferenceValue(BackupPreference entry, Object? actual) {
    return switch (entry.type) {
      BackupPreferenceType.string => actual == entry.value,
      BackupPreferenceType.boolean => actual == entry.value,
      BackupPreferenceType.integer => actual == entry.value,
      BackupPreferenceType.decimal => actual == entry.value,
      BackupPreferenceType.stringList => _sameStringList(actual, entry.value as List<String>),
    };
  }

  static bool _sameStringList(Object? actual, List<String> expected) {
    if (actual is! List<String> || actual.length != expected.length) return false;
    for (var i = 0; i < actual.length; i++) {
      if (actual[i] != expected[i]) return false;
    }
    return true;
  }

  static bool _sameJson(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key) || !_sameJson(a[key], b[key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_sameJson(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  // --- journal -----------------------------------------------------------

  Future<void> _writeJournal(_Journal journal) async {
    final key = await _ensureJournalKey();
    final json = utf8.encode(jsonEncode(journal.toJson()));
    // The journal holds the same profile data as a backup and is read at
    // startup, so it is bounded by the same limit instead of being allowed to
    // grow until the device runs out of memory.
    if (json.length > backupMaxPayloadBytes) {
      throw const BackupTooLargeException('The recovery journal is too large.');
    }
    final payload = Uint8List.fromList(gzip.encode(json));
    final sealed = _crypto.seal(payload: payload, password: base64Encode(key), rounds: 1000, appVersion: 'journal');
    // Replace, never truncate in place: a crash between write and rename leaves
    // the previous phase intact, which only makes recovery roll back one step
    // more than strictly needed.
    await journalTempFile.writeAsBytes(sealed, flush: true);
    await journalTempFile.rename(journalFile.path);
  }

  Future<_Journal> _readJournal() async {
    final key = await journalKeyFile.readAsBytes();
    final sealed = await journalFile.readAsBytes();
    final payload = _crypto.open(archive: sealed, password: base64Encode(key));
    final decoded = jsonDecode(utf8.decode(_crypto.unpackPayload(payload: payload)));
    if (decoded is! Map) throw const FormatException('invalid journal');
    return _Journal.fromJson(decoded.cast<String, Object?>());
  }

  Future<Uint8List> _ensureJournalKey() async {
    if (await journalKeyFile.exists()) {
      final existing = await journalKeyFile.readAsBytes();
      if (existing.length == 32) return existing;
    }
    final random = Random.secure();
    final key = Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
    await journalKeyTempFile.writeAsBytes(key, flush: true);
    await journalKeyTempFile.rename(journalKeyFile.path);
    if (!Platform.isWindows) {
      try {
        await Process.run('chmod', ['600', journalKeyFile.path]);
      } catch (_) {
        // app-private storage is the real boundary; the mode is best effort
      }
    }
    return key;
  }

  Future<void> _cleanupTemporaryFiles() async {
    final override = _cleanupTemporaryFilesOverride;
    if (override != null) return override();
    if (await stagingDir.exists()) await stagingDir.delete(recursive: true);
    if (await oldConfigsDir.exists()) await oldConfigsDir.delete(recursive: true);
    // The journal goes first: a key without a journal is harmless, while a
    // journal without its key could never be opened.
    if (await journalFile.exists()) await journalFile.delete();
    if (await journalTempFile.exists()) await journalTempFile.delete();
    if (await journalKeyFile.exists()) await journalKeyFile.delete();
    if (await journalKeyTempFile.exists()) await journalKeyTempFile.delete();
  }

  Future<void> _rollback({
    required List<BackupProfile> oldProfiles,
    required List<BackupAppProxy> oldAppProxies,
    required List<BackupPreference> oldPreferences,
    required BackupPin? oldPin,
    required String? oldRouteRules,
    required bool hadConfigsDir,
    required bool databaseChanged,
    required bool settingsChanged,
    required bool oldConfigsMoved,
    required bool configsSwapped,
    required bool recovering,
  }) async {
    if (databaseChanged) {
      await _store.replaceAll(profiles: oldProfiles, appProxies: oldAppProxies);
    }
    if (recovering) {
      await _recoverConfigsDir(hadConfigsDir: hadConfigsDir);
    } else {
      await _restoreConfigsDir(
        hadConfigsDir: hadConfigsDir,
        oldConfigsMoved: oldConfigsMoved,
        configsSwapped: configsSwapped,
      );
    }
    if (settingsChanged) {
      await _applyPreferences(oldPreferences, oldPin);
      await _writeRouteRules(oldRouteRules);
    }
    await _cleanupTemporaryFiles();
  }

  static File _configFile(String id, {required Directory inDirectory}) => File(p.join(inDirectory.path, '$id.json'));
}

/// The data needed to put the previous state back after a crash: the rows, the
/// preferences, the PIN verifier, and the routing rules. It also names where
/// the old config directory was left. Stored encrypted with a random key in
/// app-private storage; removed as soon as the restore commits.
class _Journal {
  const _Journal({
    required this.phase,
    required this.oldProfiles,
    required this.oldAppProxies,
    required this.oldPreferences,
    required this.oldPin,
    required this.oldRouteRules,
    required this.hadConfigsDir,
  });

  final _RestorePhase phase;
  final List<BackupProfile> oldProfiles;
  final List<BackupAppProxy> oldAppProxies;
  final List<BackupPreference> oldPreferences;
  final BackupPin? oldPin;
  final String? oldRouteRules;
  final bool hadConfigsDir;

  _Journal copyWithPhase(_RestorePhase phase) => _Journal(
    phase: phase,
    oldProfiles: oldProfiles,
    oldAppProxies: oldAppProxies,
    oldPreferences: oldPreferences,
    oldPin: oldPin,
    oldRouteRules: oldRouteRules,
    hadConfigsDir: hadConfigsDir,
  );

  Map<String, Object?> toJson() => {
    'phase': phase.name,
    'profiles': [for (final profile in oldProfiles) profile.toJson()],
    'appProxies': [for (final proxy in oldAppProxies) proxy.toJson()],
    'preferences': [for (final entry in oldPreferences) entry.toJson()],
    'pin': oldPin?.toJson(),
    'routeRules': oldRouteRules,
    'hadConfigsDir': hadConfigsDir,
  };

  factory _Journal.fromJson(Map<String, Object?> json) {
    final phase = _RestorePhase.values.firstWhere(
      (phase) => phase.name == json['phase'],
      orElse: () => throw const FormatException('unknown journal phase'),
    );
    final profiles = <BackupProfile>[];
    for (final raw in _objects(json['profiles'])) {
      profiles.add(BackupProfile.fromJson(raw));
    }
    final proxies = <BackupAppProxy>[];
    for (final raw in _objects(json['appProxies'])) {
      proxies.add(BackupAppProxy.fromJson(raw));
    }
    final preferences = <BackupPreference>[];
    for (final raw in _objects(json['preferences'])) {
      preferences.add(BackupPreference.fromJson(raw));
    }
    final pin = json['pin'];
    return _Journal(
      phase: phase,
      oldProfiles: profiles,
      oldAppProxies: proxies,
      oldPreferences: preferences,
      oldPin: pin is Map ? BackupPin.fromJson(pin.cast<String, Object?>()) : null,
      oldRouteRules: json['routeRules'] as String?,
      hadConfigsDir: json['hadConfigsDir'] as bool? ?? false,
    );
  }

  static List<Map<String, Object?>> _objects(Object? value) {
    if (value is! List) throw const FormatException('invalid journal list');
    final result = <Map<String, Object?>>[];
    for (final item in value) {
      if (item is! Map) throw const FormatException('invalid journal item');
      result.add(item.cast<String, Object?>());
    }
    return result;
  }
}

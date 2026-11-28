import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/features/app_based_routing/model/per_app_proxy_mode.dart';
import 'package:hiddify/features/backup/data/backup_crypto.dart';
import 'package:hiddify/features/backup/data/backup_service.dart';
import 'package:hiddify/features/backup/data/backup_store.dart';
import 'package:hiddify/features/backup/model/backup_archive.dart';
import 'package:hiddify/features/lite/model/lite_pin.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';

const _password = 'correct horse battery staple';
const _remoteId = '11111111-1111-1111-1111-111111111111';
const _localId = '22222222-2222-2222-2222-222222222222';
const _currentId = '33333333-3333-3333-3333-333333333333';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The host may only ship the versioned soname (`libsqlite3.so.0`); the
  // sqlite3 package looks for the unversioned name. This is test-environment
  // plumbing, not app behavior.
  setUpAll(() {
    if (Platform.isLinux) {
      open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    }
  });

  late Db db;
  late Directory root;
  late Directory working;
  late Directory base;
  late SharedPreferences prefs;

  setUp(() async {
    db = Db(NativeDatabase.memory());
    root = await Directory.systemTemp.createTemp('hiddify_hlb_');
    working = Directory(p.join(root.path, 'working'))..createSync(recursive: true);
    base = Directory(p.join(root.path, 'base'))..createSync(recursive: true);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() async {
    await db.close();
    if (await root.exists()) await root.delete(recursive: true);
  });

  BackupService service({
    BackupStore? store,
    Future<void> Function()? disconnect,
    void Function()? onRestored,
    Future<void> Function()? cleanupTemporaryFiles,
  }) => BackupService(
    store: store ?? DriftBackupStore(db),
    preferences: prefs,
    workingDir: working,
    baseDir: base,
    appVersion: () => '5.9.15',
    disconnect: disconnect,
    onRestored: onRestored,
    cleanupTemporaryFiles: cleanupTemporaryFiles,
    kdfRounds: 1000,
    now: () => DateTime.utc(2026, 1, 2),
  );

  Future<void> seed() async {
    final lastUpdate = DateTime.utc(2026, 1, 1, 12);
    await db
        .into(db.profileEntries)
        .insert(
          ProfileEntriesCompanion.insert(
            id: _remoteId,
            type: ProfileType.remote,
            active: true,
            name: 'My subscription',
            url: const Value('https://example.com/sub?token=secret-token'),
            lastUpdate: lastUpdate,
            updateInterval: const Value(Duration(seconds: 90)),
            upload: const Value(10),
            download: const Value(20),
            total: const Value(1000),
            expire: Value(DateTime.utc(2027)),
            webPageUrl: const Value('https://example.com'),
            supportUrl: const Value('https://example.com/support'),
            populatedHeaders: const Value('{"subscription-userinfo":"upload=10; download=20"}'),
            userOverride: const Value('{"version":3,"name":"Mine","isAutoUpdateDisable":true}'),
            pinned: const Value(true),
          ),
        );
    await db
        .into(db.profileEntries)
        .insert(
          ProfileEntriesCompanion.insert(
            id: _localId,
            type: ProfileType.local,
            active: false,
            name: 'My config',
            lastUpdate: lastUpdate.add(const Duration(minutes: 5)),
            pinned: const Value(false),
          ),
        );
    await db
        .into(db.appProxyEntries)
        .insert(
          AppProxyEntriesCompanion.insert(
            mode: AppProxyMode.include,
            pkgName: 'com.example.app',
            flags: const Value(3),
          ),
        );

    final configs = Directory(p.join(working.path, 'configs'))..createSync(recursive: true);
    await File(
      p.join(configs.path, '$_remoteId.json'),
    ).writeAsString('{"outbounds":[{"type":"vless","server":"secret.example","uuid":"secret-uuid"}]}');
    await File(p.join(configs.path, '$_localId.json')).writeAsString('{"outbounds":[{"type":"direct"}]}');

    await prefs.setString('balancer-strategy', 'priority');
    await prefs.setString('priority_profile_ids', '$_remoteId;$_localId');
    await prefs.setString('priority-order', jsonEncode(['proxy-b', 'proxy-a']));
    await prefs.setString('default-proxy', 'proxy-b');
    await prefs.setInt('priority-failures', 3);
    await prefs.setInt('priority-recoveries', 2);
    await prefs.setString('lan_sharing_password', 'lan-secret');
    await prefs.setBool('enable-fake-dns', true);
    await prefs.setInt('url-test-interval', 300);
    await prefs.setDouble('a-double-preference', 1.25);
    await prefs.setStringList('a-list-preference', ['one', 'two']);
    // Runtime and device values must not be carried by a backup.
    await prefs.setBool('started_by_user', true);
    await prefs.setBool('store_reviewed_by_user', true);
    await prefs.setString('window_size', '1,2');
    await prefs.setString('trace-session-until', DateTime.utc(2026, 1, 3).toIso8601String());
    await prefs.setString('trace-session-level-before', 'warn');
    await prefs.setInt('preferences_version', 5);

    final salt = newLitePinSalt(Random(4));
    await prefs.setString(backupPinSaltKey, base64Encode(salt));
    await prefs.setString(backupPinHashKey, base64Encode(deriveLitePin('1234', salt, rounds: 1000)));
    await prefs.setInt(backupPinRoundsKey, 1000);

    final rules = RouteRule(
      rules: [Rule(name: 'My rule', outbound: Outbound.direct, listOrder: 1, enabled: true)],
    );
    await File(p.join(base.path, 'route_rule.proto')).writeAsBytes(rules.writeToBuffer());
  }

  /// Makes the install look like another device: only one other profile and
  /// different settings. A full replacement must remove it.
  Future<void> replaceWithCurrentState() async {
    await db.delete(db.appProxyEntries).go();
    await db.delete(db.profileEntries).go();
    await db
        .into(db.profileEntries)
        .insert(
          ProfileEntriesCompanion.insert(
            id: _currentId,
            type: ProfileType.local,
            active: true,
            name: 'Only on this device',
            lastUpdate: DateTime.utc(2026, 2, 2),
            pinned: const Value(false),
          ),
        );
    final configs = Directory(p.join(working.path, 'configs'));
    if (await configs.exists()) await configs.delete(recursive: true);
    configs.createSync(recursive: true);
    await File(p.join(configs.path, '$_currentId.json')).writeAsString('{"outbounds":[]}');
    await db
        .into(db.appProxyEntries)
        .insert(
          AppProxyEntriesCompanion.insert(mode: AppProxyMode.exclude, pkgName: 'com.old.app', flags: const Value(0)),
        );
    await prefs.clear();
    await prefs.setString('balancer-strategy', 'round-robin');
    await prefs.setString('lan_sharing_password', 'current-secret');
    await prefs.setInt('preferences_version', 5);
    await File(p.join(base.path, 'route_rule.proto')).writeAsBytes([9, 9, 9]);
  }

  Future<void> wipe() async {
    await db.delete(db.appProxyEntries).go();
    await db.delete(db.profileEntries).go();
    await prefs.clear();
    final configs = Directory(p.join(working.path, 'configs'));
    if (await configs.exists()) await configs.delete(recursive: true);
    final rules = File(p.join(base.path, 'route_rule.proto'));
    if (await rules.exists()) await rules.delete();
  }

  group('export and full replacement', () {
    test('round-trips connections, configs, secrets, preferences, PIN, and rules', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      await wipe();

      final manifest = await service().inspect(archive: archive, password: _password);
      final outcome = await service().restore(manifest);

      expect(outcome.profiles, 2);
      expect(outcome.appProxies, 1);
      expect(outcome.pinRestored, isTrue);

      final rows = await db.select(db.profileEntries).get();
      expect(rows, hasLength(2));
      final remote = rows.singleWhere((row) => row.id == _remoteId);
      expect(remote.name, 'My subscription');
      expect(remote.type, ProfileType.remote);
      expect(remote.active, isTrue);
      expect(remote.url, 'https://example.com/sub?token=secret-token');
      expect(remote.updateInterval, const Duration(seconds: 90));
      expect(remote.upload, 10);
      expect(remote.download, 20);
      expect(remote.total, 1000);
      expect(remote.pinned, isTrue);
      expect(remote.populatedHeaders, contains('subscription-userinfo'));
      expect(remote.userOverride, contains('Mine'));
      final local = rows.singleWhere((row) => row.id == _localId);
      expect(local.type, ProfileType.local);
      expect(local.active, isFalse);

      final proxies = await db.select(db.appProxyEntries).get();
      expect(proxies.single.pkgName, 'com.example.app');
      expect(proxies.single.flags, 3);

      expect(await File(p.join(working.path, 'configs', '$_remoteId.json')).readAsString(), contains('secret-uuid'));
      expect(
        await File(p.join(working.path, 'configs', '$_localId.json')).readAsString(),
        '{"outbounds":[{"type":"direct"}]}',
      );

      expect(prefs.getString('priority_profile_ids'), '$_remoteId;$_localId');
      expect(prefs.getString('priority-order'), jsonEncode(['proxy-b', 'proxy-a']));
      expect(prefs.getString('default-proxy'), 'proxy-b');
      expect(prefs.getInt('priority-failures'), 3);
      expect(prefs.getInt('priority-recoveries'), 2);
      expect(prefs.getString('lan_sharing_password'), 'lan-secret');
      expect(prefs.getBool('enable-fake-dns'), isTrue);
      expect(prefs.getInt('url-test-interval'), 300);
      expect(prefs.getDouble('a-double-preference'), 1.25);
      expect(prefs.getStringList('a-list-preference'), ['one', 'two']);
      // Device and runtime values are reset, not restored.
      expect(prefs.getBool('started_by_user'), isNull);
      expect(prefs.getBool('store_reviewed_by_user'), isNull);
      expect(prefs.getString('window_size'), isNull);
      expect(prefs.getString('trace-session-until'), isNull);
      expect(prefs.getString('trace-session-level-before'), isNull);
      // The archive's schema version is never restored.
      expect(prefs.getInt('preferences_version'), isNull);

      final restoredManifest = BackupManifest(
        schema: backupPayloadSchemaVersion,
        createdAt: DateTime.utc(2026),
        appVersion: 'x',
        profiles: [
          BackupProfile(
            id: _remoteId,
            type: ProfileType.remote,
            active: true,
            name: 'x',
            url: 'x',
            lastUpdate: DateTime.utc(2026),
            updateInterval: null,
            upload: null,
            download: null,
            total: null,
            expire: null,
            webPageUrl: null,
            supportUrl: null,
            populatedHeaders: null,
            userOverride: null,
            pinned: false,
            config: null,
          ),
        ],
        appProxies: const [],
        preferences: const [],
        pin: BackupPin(
          salt: prefs.getString(backupPinSaltKey)!,
          hash: prefs.getString(backupPinHashKey)!,
          rounds: prefs.getInt(backupPinRoundsKey)!,
        ),
        routeRules: null,
      );
      expect(await service().confirmPin(restoredManifest, '1234'), isTrue);
      expect(await service().confirmPin(restoredManifest, '9999'), isFalse);

      final rules = await File(p.join(base.path, 'route_rule.proto')).readAsBytes();
      expect(rules, isNotEmpty);
      expect(RouteRule.fromBuffer(rules).rules.single.name, 'My rule');
    });

    test('restores only the archive, removing every absent connection', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);

      await replaceWithCurrentState();
      await service().restore(manifest);

      final rows = await db.select(db.profileEntries).get();
      expect(rows.map((row) => row.id), unorderedEquals([_remoteId, _localId]));
      expect(rows.where((row) => row.id == _currentId), isEmpty);
      expect(rows.where((row) => row.active), hasLength(1));
      final proxies = await db.select(db.appProxyEntries).get();
      expect(proxies.map((row) => row.pkgName), ['com.example.app']);
      expect(prefs.getInt('preferences_version'), 5);
      expect(prefs.getString('lan_sharing_password'), 'lan-secret');
      expect(prefs.getString('balancer-strategy'), 'priority');
    });

    test('importing the same archive twice creates no duplicates', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);

      await service().restore(manifest);
      final first = await db.select(db.profileEntries).get();
      await service().restore(manifest);
      final second = await db.select(db.profileEntries).get();

      expect(second, hasLength(first.length));
      expect(second.map((row) => row.id).toSet(), first.map((row) => row.id).toSet());
      expect(await db.select(db.appProxyEntries).get(), hasLength(1));
    });

    test('restores on a clean install and reports the counts', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      await wipe();

      expect(await db.select(db.profileEntries).get(), isEmpty);
      final manifest = await service().inspect(archive: archive, password: _password);
      final outcome = await service().restore(manifest);

      expect(outcome.profiles, 2);
      expect(outcome.appProxies, 1);
      expect(outcome.preferences, greaterThan(5));
      expect(await db.select(db.profileEntries).get(), hasLength(2));
    });

    test('a local-only archive leaves no stale config files', () async {
      await seed();
      final manifest = await service().inspect(
        archive: await service().createArchive(password: _password),
        password: _password,
      );
      final localOnly = BackupManifest(
        schema: manifest.schema,
        createdAt: manifest.createdAt,
        appVersion: manifest.appVersion,
        profiles: [manifest.profiles.singleWhere((profile) => profile.id == _localId).copyWith(active: true)],
        appProxies: const [],
        preferences: manifest.preferences.where((entry) => entry.key != 'priority_profile_ids').toList(),
        pin: null,
        routeRules: null,
      );
      await service().restore(localOnly);

      final configs = await Directory(p.join(working.path, 'configs')).list().toList();
      expect(configs.whereType<File>().map((file) => p.basename(file.path)), ['$_localId.json']);
      expect(prefs.getString(backupPinHashKey), isNull);
    });
  });

  group('errors and rollback', () {
    test('wrong password is reported before anything changes', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      expect(
        () => service().inspect(archive: archive, password: 'not the password'),
        throwsA(isA<BackupWrongPasswordException>()),
      );
      expect(await db.select(db.profileEntries).get(), hasLength(2));
    });

    test('a damaged archive is reported', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final damaged = Uint8List.fromList(archive);
      damaged[damaged.length - 5] ^= 0x01;
      expect(
        () => service().inspect(archive: damaged, password: _password),
        throwsA(isA<BackupWrongPasswordException>()),
      );
    });

    test('a newer format version is reported as unsupported', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final changed = _withHeaderFormat(archive, backupFormatVersion + 1);
      expect(
        () => service().inspect(archive: changed, password: _password),
        throwsA(isA<BackupUnsupportedVersionException>()),
      );
    });

    test('an invalid structure is reported', () {
      final payload = Uint8List.fromList(
        gzip.encode(
          utf8.encode(
            jsonEncode({
              'schema': backupPayloadSchemaVersion,
              'createdAt': DateTime.utc(2026).toIso8601String(),
              'appVersion': '5.9.15',
              'profiles': 'not a list',
              'appProxies': <Object?>[],
              'preferences': <Object?>[],
              'pin': null,
              'routeRules': null,
            }),
          ),
        ),
      );
      final archive = const BackupCrypto().seal(payload: payload, password: _password, rounds: 1000);
      expect(
        () => service().inspect(archive: archive, password: _password),
        throwsA(isA<BackupInvalidStructureException>()),
      );
    });

    test('a write failure before the database is touched leaves the state alone', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);
      await replaceWithCurrentState();

      // A file where the staging directory should be makes staging fail.
      final blocker = File(p.join(working.path, 'configs.restore.new'))..writeAsStringSync('blocked');

      await expectLater(service().restore(manifest), throwsA(isA<BackupWriteException>()));

      final rows = await db.select(db.profileEntries).get();
      expect(rows.single.id, _currentId);
      expect(prefs.getString('lan_sharing_password'), 'current-secret');
      expect(await File(p.join(working.path, 'configs', '$_currentId.json')).readAsString(), '{"outbounds":[]}');
      expect(await File(p.join(base.path, 'route_rule.proto')).readAsBytes(), [9, 9, 9]);
      await blocker.delete();
    });

    test('a failure after the database is touched rolls the previous state back', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);
      await replaceWithCurrentState();

      final corrupting = _CorruptingReadStore(DriftBackupStore(db));
      await expectLater(service(store: corrupting).restore(manifest), throwsA(isA<BackupWriteException>()));

      final rows = await db.select(db.profileEntries).get();
      expect(rows.single.id, _currentId);
      expect(prefs.getString('balancer-strategy'), 'round-robin');
      expect(prefs.getString('lan_sharing_password'), 'current-secret');
      expect(await File(p.join(working.path, 'configs', '$_currentId.json')).readAsString(), '{"outbounds":[]}');
      expect(await File(p.join(base.path, 'route_rule.proto')).readAsBytes(), [9, 9, 9]);
      expect(await File(p.join(working.path, 'backup_restore.journal')).exists(), isFalse);
    });

    test('a failed rollback keeps the journal and the next start recovers', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);
      await replaceWithCurrentState();

      final failing = _FailingRollbackStore(DriftBackupStore(db));
      await expectLater(service(store: failing).restore(manifest), throwsA(isA<BackupRollbackFailedException>()));
      expect(await File(p.join(working.path, 'backup_restore.journal')).exists(), isTrue);

      final recovered = await service().recoverInterruptedRestore();
      expect(recovered, BackupRecoveryResult.rolledBack);

      final rows = await db.select(db.profileEntries).get();
      expect(rows.single.id, _currentId);
      expect(prefs.getString('balancer-strategy'), 'round-robin');
      expect(await File(p.join(working.path, 'configs', '$_currentId.json')).readAsString(), '{"outbounds":[]}');
      expect(await File(p.join(base.path, 'route_rule.proto')).readAsBytes(), [9, 9, 9]);
      expect(await File(p.join(working.path, 'backup_restore.journal')).exists(), isFalse);
      expect(await File(p.join(working.path, 'backup_restore.key')).exists(), isFalse);
    });

    test('an interrupted restore with no journal is a no-op', () async {
      expect(await service().recoverInterruptedRestore(), BackupRecoveryResult.none);
    });

    test('leftovers from a restore that crashed before its journal are removed', () async {
      final staging = Directory(p.join(working.path, 'configs.restore.new'))..createSync(recursive: true);
      await File(p.join(staging.path, '$_remoteId.json')).writeAsString('secret');
      final configs = Directory(p.join(working.path, 'configs'))..createSync(recursive: true);
      await File(p.join(configs.path, 'keep.json')).writeAsString('{}');
      await File(p.join(working.path, 'backup_restore.key')).writeAsBytes([1, 2, 3]);
      await File(p.join(working.path, 'backup_restore.journal.tmp')).writeAsBytes([4, 5, 6]);

      await BackupService.cleanupOrphanedFiles(working);

      expect(await staging.exists(), isFalse);
      expect(await File(p.join(working.path, 'backup_restore.key')).exists(), isFalse);
      expect(await File(p.join(working.path, 'backup_restore.journal.tmp')).exists(), isFalse);
      expect(await File(p.join(configs.path, 'keep.json')).readAsString(), '{}');
    });

    test('the disconnect callback runs before the database changes', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);
      var calls = 0;
      var rowsAtDisconnect = -1;
      await service(
        disconnect: () async {
          calls++;
          rowsAtDisconnect = (await db.select(db.profileEntries).get()).length;
        },
      ).restore(manifest);

      expect(calls, 1);
      expect(rowsAtDisconnect, 2);
    });
  });

  group('startup recovery and cleanup', () {
    Future<void> leaveUnrecoveredJournal() async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);
      await replaceWithCurrentState();
      await expectLater(
        service(store: _FailingRollbackStore(DriftBackupStore(db))).restore(manifest),
        throwsA(isA<BackupRollbackFailedException>()),
      );
      expect(await File(p.join(working.path, 'backup_restore.journal')).exists(), isTrue);
      expect(await File(p.join(working.path, 'backup_restore.key')).exists(), isTrue);
    }

    test('a missing journal key blocks recovery and keeps the journal', () async {
      await leaveUnrecoveredJournal();
      final journal = File(p.join(working.path, 'backup_restore.journal'));
      final key = File(p.join(working.path, 'backup_restore.key'));
      final keyBytes = await key.readAsBytes();
      await key.delete();

      expect(await service().recoverInterruptedRestore(), BackupRecoveryResult.failed);
      expect(await journal.exists(), isTrue);
      expect(await key.exists(), isFalse);

      // A retry after the temporary cause is fixed completes the rollback.
      await key.writeAsBytes(keyBytes);
      expect(await service().recoverInterruptedRestore(), BackupRecoveryResult.rolledBack);
      expect(await journal.exists(), isFalse);
      final rows = await db.select(db.profileEntries).get();
      expect(rows.single.id, _currentId);
    });

    test('a damaged journal blocks recovery and is kept', () async {
      await leaveUnrecoveredJournal();
      final journal = File(p.join(working.path, 'backup_restore.journal'));
      await journal.writeAsBytes([1, 2, 3, 4]);

      expect(await service().recoverInterruptedRestore(), BackupRecoveryResult.failed);
      expect(await journal.exists(), isTrue);
      expect(await File(p.join(working.path, 'backup_restore.key')).exists(), isTrue);
      // No rollback was attempted; the half-applied rows stay until recovery
      // can read the journal, and startup is blocked in the meantime.
      final rows = await db.select(db.profileEntries).get();
      expect(rows.map((row) => row.id), unorderedEquals([_remoteId, _localId]));
    });

    test('a cleanup failure after the commit does not roll back and the next start finishes it', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);
      await replaceWithCurrentState();

      final outcome = await service(
        cleanupTemporaryFiles: () async => throw const FileSystemException('cleanup failed'),
      ).restore(manifest);

      expect(outcome.profiles, 2);
      expect((await db.select(db.profileEntries).get()).map((row) => row.id), unorderedEquals([_remoteId, _localId]));
      expect(prefs.getString('lan_sharing_password'), 'lan-secret');
      expect(await File(p.join(working.path, 'backup_restore.journal')).exists(), isTrue);

      expect(await service().recoverInterruptedRestore(), BackupRecoveryResult.finished);
      expect((await db.select(db.profileEntries).get()).map((row) => row.id), unorderedEquals([_remoteId, _localId]));
      expect(prefs.getString('lan_sharing_password'), 'lan-secret');
      expect(await File(p.join(working.path, 'backup_restore.journal')).exists(), isFalse);
    });

    test('cleanup that keeps failing after the commit still does not roll back', () async {
      await seed();
      final archive = await service().createArchive(password: _password);
      final manifest = await service().inspect(archive: archive, password: _password);
      await replaceWithCurrentState();

      await service(
        cleanupTemporaryFiles: () async => throw const FileSystemException('cleanup failed'),
      ).restore(manifest);
      final result = await service(
        cleanupTemporaryFiles: () async => throw const FileSystemException('cleanup failed'),
      ).recoverInterruptedRestore();

      expect(result, BackupRecoveryResult.finished);
      expect((await db.select(db.profileEntries).get()).map((row) => row.id), unorderedEquals([_remoteId, _localId]));
      expect(prefs.getString('lan_sharing_password'), 'lan-secret');
      expect(await File(p.join(working.path, 'backup_restore.journal')).exists(), isTrue);
    });

    test('a PIN verifier with only a different cost does not match', () {
      const base = BackupPin(salt: 'c2FsdHNhbHQ=', hash: 'aGFzaGhhc2hoYXNoaGFzaA==', rounds: 1000);
      const same = BackupPin(salt: 'c2FsdHNhbHQ=', hash: 'aGFzaGhhc2hoYXNoaGFzaA==', rounds: 1000);
      const otherRounds = BackupPin(salt: 'c2FsdHNhbHQ=', hash: 'aGFzaGhhc2hoYXNoaGFzaA==', rounds: 1001);
      const otherSalt = BackupPin(salt: 'b3RoZXJzYWx0', hash: 'aGFzaGhhc2hoYXNoaGFzaA==', rounds: 1000);
      const otherHash = BackupPin(salt: 'c2FsdHNhbHQ=', hash: 'b3RoZXJoYXNoaGFzaGhh', rounds: 1000);

      expect(BackupService.pinMatches(base, same), isTrue);
      expect(BackupService.pinMatches(base, otherRounds), isFalse);
      expect(BackupService.pinMatches(base, otherSalt), isFalse);
      expect(BackupService.pinMatches(base, otherHash), isFalse);
      expect(BackupService.pinMatches(null, null), isTrue);
      expect(BackupService.pinMatches(base, null), isFalse);
      expect(BackupService.pinMatches(null, base), isFalse);
    });
  });
}

Uint8List _withHeaderFormat(Uint8List archive, int format) {
  final magicLength = utf8.encode(backupMagic).length + 1;
  final headerEnd = archive.indexOf(0x0A, magicLength);
  final header = jsonDecode(utf8.decode(archive.sublist(magicLength, headerEnd))) as Map<String, Object?>;
  header['format'] = format;
  return Uint8List.fromList([
    ...archive.sublist(0, magicLength),
    ...utf8.encode(jsonEncode(header)),
    0x0A,
    ...archive.sublist(headerEnd + 1),
  ]);
}

/// Returns corrupted rows after the first write, so restore verification fails
/// and the rollback path runs.
class _CorruptingReadStore implements BackupStore {
  _CorruptingReadStore(this._delegate);

  final BackupStore _delegate;
  var _corrupt = false;

  @override
  Future<List<BackupProfile>> readProfiles() async {
    final rows = await _delegate.readProfiles();
    if (!_corrupt || rows.isEmpty) return rows;
    return [rows.first.copyWith(name: 'corrupted'), ...rows.skip(1)];
  }

  @override
  Future<List<BackupAppProxy>> readAppProxies() => _delegate.readAppProxies();

  @override
  Future<void> replaceAll({required List<BackupProfile> profiles, required List<BackupAppProxy> appProxies}) async {
    await _delegate.replaceAll(profiles: profiles, appProxies: appProxies);
    _corrupt = true;
  }
}

/// Fails the rollback write too, leaving the journal for the next start.
class _FailingRollbackStore implements BackupStore {
  _FailingRollbackStore(this._delegate);

  final BackupStore _delegate;
  var _writes = 0;

  @override
  Future<List<BackupProfile>> readProfiles() async {
    final rows = await _delegate.readProfiles();
    if (_writes == 0 || rows.isEmpty) return rows;
    return [rows.first.copyWith(name: 'corrupted'), ...rows.skip(1)];
  }

  @override
  Future<List<BackupAppProxy>> readAppProxies() => _delegate.readAppProxies();

  @override
  Future<void> replaceAll({required List<BackupProfile> profiles, required List<BackupAppProxy> appProxies}) async {
    if (_writes > 0) throw StateError('write failed');
    _writes++;
    await _delegate.replaceAll(profiles: profiles, appProxies: appProxies);
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/backup/data/backup_crypto.dart';
import 'package:hiddify/features/backup/model/backup_archive.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:pointycastle/export.dart' as pc;

String _hex(Iterable<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> _bytes(String hex) => [for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];

/// A valid minimal manifest JSON padded with spaces to an exact byte length.
/// JSON allows trailing whitespace, so the parser accepts it if decompression
/// is allowed to finish.
Uint8List _minimalPayloadJson(int exactBytes) {
  final json = utf8.encode(
    jsonEncode({
      'schema': backupPayloadSchemaVersion,
      'createdAt': DateTime.utc(2026, 1, 2).toIso8601String(),
      'appVersion': '5.9.15',
      'profiles': <Object?>[],
      'appProxies': <Object?>[],
      'preferences': <Object?>[],
      'pin': null,
      'routeRules': null,
    }),
  );
  if (json.length > exactBytes) throw ArgumentError.value(exactBytes, 'exactBytes', 'smaller than the JSON');
  return Uint8List(exactBytes)
    ..setAll(0, json)
    ..fillRange(json.length, exactBytes, 0x20);
}

BackupManifest _manifest({String name = 'My subscription'}) => BackupManifest(
  schema: backupPayloadSchemaVersion,
  createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
  appVersion: '5.9.15',
  profiles: [
    BackupProfile(
      id: '11111111-1111-1111-1111-111111111111',
      type: ProfileType.remote,
      active: true,
      name: name,
      url: 'https://example.com/sub?token=top-secret',
      lastUpdate: DateTime.utc(2026, 1, 2),
      updateInterval: const Duration(hours: 12),
      upload: 1,
      download: 2,
      total: 100,
      expire: DateTime.utc(2027),
      webPageUrl: 'https://example.com',
      supportUrl: 'https://example.com/support',
      populatedHeaders: '{"subscription-userinfo":"upload=1"}',
      userOverride: '{"name":"mine"}',
      pinned: true,
      config: '{"outbounds":[{"type":"direct","tag":"direct"}]}',
    ),
  ],
  appProxies: const [BackupAppProxy(mode: 'include', pkgName: 'org.example', flags: 2)],
  preferences: const [
    BackupPreference(
      key: 'priority_profile_ids',
      type: BackupPreferenceType.string,
      value: '11111111-1111-1111-1111-111111111111',
    ),
    BackupPreference(key: 'enable-fake-dns', type: BackupPreferenceType.boolean, value: true),
    BackupPreference(key: 'url-test-interval', type: BackupPreferenceType.integer, value: 300),
    BackupPreference(key: 'some-double', type: BackupPreferenceType.decimal, value: 1.5),
    BackupPreference(key: 'some-list', type: BackupPreferenceType.stringList, value: ['a', 'b']),
  ],
  pin: const BackupPin(
    salt: 'AAECAwQFBgcICQoLDA0ODw==',
    hash: 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=',
    rounds: 1000,
  ),
  routeRules: base64Encode([1, 2, 3]),
);

void main() {
  const crypto = BackupCrypto();
  const password = 'correct horse battery staple';

  // A low cost keeps the tests quick; the cost is read back from the header.
  Uint8List encode(BackupManifest manifest) =>
      crypto.encode(manifest: manifest, password: password, appVersion: 'test', rounds: 1000, random: Random(7));

  test('round-trips every manifest field', () {
    final archive = encode(_manifest());
    final decoded = crypto.decode(archive: archive, password: password);

    expect(decoded.schema, backupPayloadSchemaVersion);
    expect(decoded.appVersion, '5.9.15');
    expect(decoded.profiles, hasLength(1));
    final profile = decoded.profiles.single;
    expect(profile.id, '11111111-1111-1111-1111-111111111111');
    expect(profile.type, ProfileType.remote);
    expect(profile.active, isTrue);
    expect(profile.name, 'My subscription');
    expect(profile.url, 'https://example.com/sub?token=top-secret');
    expect(profile.updateInterval, const Duration(hours: 12));
    expect(profile.upload, 1);
    expect(profile.download, 2);
    expect(profile.total, 100);
    expect(profile.pinned, isTrue);
    expect(profile.config, contains('"direct"'));
    expect(decoded.appProxies.single.pkgName, 'org.example');
    expect(decoded.preferences, hasLength(5));
    expect(decoded.pin?.salt, 'AAECAwQFBgcICQoLDA0ODw==');
    expect(decoded.routeRules, base64Encode([1, 2, 3]));
  });

  test('the same archive is readable again', () {
    final archive = encode(_manifest());
    final first = crypto.decode(archive: archive, password: password);
    final second = crypto.decode(archive: archive, password: password);
    expect(first.toJson(), second.toJson());
  });

  test('wrong password is an authentication error', () {
    final archive = encode(_manifest());
    expect(
      () => crypto.decode(archive: archive, password: 'the wrong password'),
      throwsA(isA<BackupWrongPasswordException>()),
    );
  });

  test('a changed ciphertext fails authentication', () {
    final archive = encode(_manifest());
    final damaged = Uint8List.fromList(archive);
    damaged[damaged.length - 1] ^= 0xFF;
    expect(() => crypto.decode(archive: damaged, password: password), throwsA(isA<BackupWrongPasswordException>()));
  });

  test('a non-Hiddify file is rejected as damaged', () {
    expect(
      () => crypto.decode(archive: Uint8List.fromList(utf8.encode('not a backup')), password: password),
      throwsA(isA<BackupDamagedException>()),
    );
  });

  test('a newer header version is an unsupported version', () {
    final archive = encode(_manifest());
    final magicLength = utf8.encode(backupMagic).length + 1;
    final headerEnd = archive.indexOf(0x0A, magicLength);
    final header = jsonDecode(utf8.decode(archive.sublist(magicLength, headerEnd))) as Map<String, Object?>;
    header['format'] = backupFormatVersion + 1;
    final headerBytes = utf8.encode(jsonEncode(header));
    final changed = Uint8List.fromList([
      ...archive.sublist(0, magicLength),
      ...headerBytes,
      0x0A,
      ...archive.sublist(headerEnd + 1),
    ]);

    expect(
      () => crypto.decode(archive: changed, password: password),
      throwsA(isA<BackupUnsupportedVersionException>()),
    );
  });

  test('an absurd key-derivation cost is refused before deriving', () {
    final archive = encode(_manifest());
    final magicLength = utf8.encode(backupMagic).length + 1;
    final headerEnd = archive.indexOf(0x0A, magicLength);
    final header = jsonDecode(utf8.decode(archive.sublist(magicLength, headerEnd))) as Map<String, Object?>;
    header['rounds'] = 3000000;
    final headerBytes = utf8.encode(jsonEncode(header));
    final changed = Uint8List.fromList([
      ...archive.sublist(0, magicLength),
      ...headerBytes,
      0x0A,
      ...archive.sublist(headerEnd + 1),
    ]);

    final watch = Stopwatch()..start();
    expect(() => crypto.decode(archive: changed, password: password), throwsA(isA<BackupDamagedException>()));
    // The point of the cap: the file is rejected without running the KDF.
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('a structurally invalid payload is refused', () {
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
    final archive = crypto.seal(payload: payload, password: password, rounds: 1000);
    expect(() => crypto.decode(archive: archive, password: password), throwsA(isA<BackupInvalidStructureException>()));
  });

  group('decompressed payload limit', () {
    Uint8List sealJson(Uint8List json, {int rounds = 1000}) =>
        crypto.seal(payload: Uint8List.fromList(gzip.encode(json)), password: password, rounds: rounds);

    test('a payload exactly at the limit is accepted', () {
      const limit = 4096;
      final archive = sealJson(_minimalPayloadJson(limit));

      final decoded = crypto.decode(archive: archive, password: password, maxPayloadBytes: limit);

      expect(decoded.profiles, isEmpty);
      expect(decoded.preferences, isEmpty);
    });

    test('a payload one byte over the limit is refused', () {
      const limit = 4096;
      final archive = sealJson(_minimalPayloadJson(limit + 1));

      expect(
        () => crypto.decode(archive: archive, password: password, maxPayloadBytes: limit),
        throwsA(isA<BackupTooLargeException>()),
      );
    });

    test('the production limit stops a small archive that expands too far', () {
      // Valid gzip that expands to one byte over the production limit. The
      // compressed payload is tiny, so only the decompression limit can stop
      // it; if the limit did not run first, the all-zero payload would fail
      // JSON parsing with a different exception.
      final compressed = gzip.encode(Uint8List(backupMaxPayloadBytes + 1));
      final archive = crypto.seal(payload: Uint8List.fromList(compressed), password: password, rounds: 1000);

      expect(() => crypto.decode(archive: archive, password: password), throwsA(isA<BackupTooLargeException>()));
    });

    test('export refuses a payload that decode would refuse', () {
      final base = _manifest();
      final huge = base.profiles.first.copyWith(config: 'x' * 5000);
      final manifest = BackupManifest(
        schema: base.schema,
        createdAt: base.createdAt,
        appVersion: base.appVersion,
        profiles: [huge],
        appProxies: base.appProxies,
        preferences: base.preferences,
        pin: base.pin,
        routeRules: base.routeRules,
      );

      expect(
        () => crypto.encode(
          manifest: manifest,
          password: password,
          appVersion: 'test',
          rounds: 1000,
          random: Random(7),
          maxPayloadBytes: 4096,
        ),
        throwsA(isA<BackupTooLargeException>()),
      );
    });
  });

  group('archive size limit', () {
    test('an archive exactly at the limit opens', () {
      final archive = encode(_manifest());

      final decoded = crypto.decode(archive: archive, password: password, maxArchiveBytes: archive.length);

      expect(decoded.profiles.single.name, 'My subscription');
    });

    test('an archive one byte over the limit is refused', () {
      final archive = encode(_manifest());

      expect(
        () => crypto.open(archive: archive, password: password, maxArchiveBytes: archive.length - 1),
        throwsA(isA<BackupTooLargeException>()),
      );
    });

    test('an oversized file is a size error, not a damaged archive', () {
      // No magic bytes and no header: only the size check can classify this.
      final garbage = Uint8List(1025);

      expect(
        () => crypto.open(archive: garbage, password: password, maxArchiveBytes: 1024),
        throwsA(isA<BackupTooLargeException>()),
      );
    });

    test('export uses the same limit as import', () {
      final archive = encode(_manifest());

      expect(archive.length, lessThanOrEqualTo(backupMaxArchiveBytes));
      expect(crypto.decode(archive: archive, password: password).profiles, hasLength(1));
    });

    test('export refuses an archive that import would reject', () {
      expect(
        () => crypto.encode(
          manifest: _manifest(),
          password: password,
          appVersion: 'test',
          rounds: 1000,
          random: Random(7),
          maxArchiveBytes: 64,
        ),
        throwsA(isA<BackupTooLargeException>()),
      );
    });

    test('seal refuses a file whose header pushes it over the limit', () {
      // The payload alone fits, but header, magic and tag do not.
      expect(
        () => crypto.seal(payload: Uint8List(1), password: password, rounds: 1000, maxArchiveBytes: 64),
        throwsA(isA<BackupTooLargeException>()),
      );
    });

    test('a valid payload at the production limit opens', () {
      // The archive is tiny because spaces compress well; the point is that the
      // decompressed payload is exactly the production limit and is accepted.
      final json = _minimalPayloadJson(backupMaxPayloadBytes);
      final archive = crypto.seal(payload: Uint8List.fromList(gzip.encode(json)), password: password, rounds: 1000);

      expect(archive.length, lessThanOrEqualTo(backupMaxArchiveBytes));
      final decoded = crypto.decode(archive: archive, password: password);

      expect(decoded.profiles, isEmpty);
      expect(decoded.preferences, isEmpty);
    });
  });

  test('a profile id that could escape the config directory is refused', () {
    final manifest = _manifest();
    final unsafe = BackupProfile(
      id: '../../escape',
      type: manifest.profiles.first.type,
      active: true,
      name: 'x',
      url: manifest.profiles.first.url,
      lastUpdate: manifest.profiles.first.lastUpdate,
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
      config: '{}',
    );
    expect(
      () => BackupManifest(
        schema: manifest.schema,
        createdAt: manifest.createdAt,
        appVersion: manifest.appVersion,
        profiles: [unsafe],
        appProxies: const [],
        preferences: const [],
        pin: null,
        routeRules: null,
      ).validate(),
      throwsA(isA<BackupInvalidStructureException>()),
    );
  });

  test('the clear header does not contain the password or a secret', () {
    final archive = encode(_manifest());
    final headerEnd = archive.indexOf(0x0A, utf8.encode(backupMagic).length + 1);
    final clear = utf8.decode(archive.sublist(0, headerEnd));
    expect(clear, isNot(contains(password)));
    expect(clear, isNot(contains('top-secret')));
    expect(clear, contains('PBKDF2-HMAC-SHA256'));
    expect(clear, contains('AES-256-GCM'));
  });

  group('PBKDF2-HMAC-SHA256', () {
    void vector(String password, String salt, int rounds, String expected) {
      expect(_hex(deriveBackupKey(password: password, salt: utf8.encode(salt), rounds: rounds)), expected);
    }

    test('matches the published RFC 8018 PBKDF2 vectors', () {
      vector('password', 'salt', 1, '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
      vector('password', 'salt', 2, 'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43');
      vector('password', 'salt', 4096, 'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a');
    });

    test('matches PointyCastle for several lengths and costs', () {
      final random = Random(7);
      for (final rounds in [1, 2, 1000, 5000]) {
        for (final length in [16, 32, 48, 64]) {
          final salt = List<int>.generate(16, (_) => random.nextInt(256));
          final reference = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
            ..init(pc.Pbkdf2Parameters(Uint8List.fromList(salt), rounds, length));
          expect(
            _hex(deriveBackupKey(password: 'café ☕ 密码', salt: salt, rounds: rounds, length: length)),
            _hex(reference.process(Uint8List.fromList(utf8.encode('café ☕ 密码')))),
            reason: 'rounds=$rounds length=$length',
          );
        }
      }
    });

    test('a one-block result is a prefix of a longer one', () {
      final short = deriveBackupKey(password: 'p', salt: _bytes('00010203'), rounds: 10);
      final long = deriveBackupKey(password: 'p', salt: _bytes('00010203'), rounds: 10, length: 64);
      expect(_hex(long.take(32)), _hex(short));
    });
  });
}

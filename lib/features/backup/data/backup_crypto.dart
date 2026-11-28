import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:hiddify/features/backup/model/backup_archive.dart';
import 'package:pointycastle/export.dart' as pc;

/// The password-based encryption of `.hlb` files.
///
/// Layout (the clear part is authenticated as AES-GCM associated data):
///
/// ```text
/// "HIDDIFY-LITE-BACKUP" "\n"
/// {"format":1,"kdf":"PBKDF2-HMAC-SHA256","rounds":210000,"salt":"…",
///  "cipher":"AES-256-GCM","nonce":"…"} "\n"
/// AES-256-GCM(payload) + 16-byte tag
/// ```
///
/// Only the header is readable without the password. It carries the version,
/// the KDF cost, and the random salt and nonce, which is everything needed to
/// reproduce the key. It is covered by the tag, so its values cannot be
/// changed without failing authentication.
class BackupCrypto {
  const BackupCrypto();

  static const _headerLimit = 64 * 1024;
  static const _saltLength = 16;
  static const _nonceLength = 12;

  /// A file may ask for a higher cost than this app writes, but not an
  /// unbounded one: the header is authenticated only after the KDF has run, so
  /// an absurd value would otherwise hang the device before it is rejected.
  static const _maxKdfRounds = 2000000;

  /// Encrypts [manifest] into the bytes of a `.hlb` file.
  Uint8List encode({
    required BackupManifest manifest,
    required String password,
    required String appVersion,
    int rounds = backupDefaultKdfRounds,
    Random? random,
    // Tests pass a smaller value; production callers use the default.
    int maxPayloadBytes = backupMaxPayloadBytes,
    // Tests pass a smaller value; production callers use the default.
    int maxArchiveBytes = backupMaxArchiveBytes,
  }) {
    final json = utf8.encode(jsonEncode(manifest.toJson()));
    // Import limits the decompressed payload. Checking the same JSON length
    // here guarantees that this app never writes an archive its own import
    // would refuse, even when the JSON compresses exceptionally well.
    if (json.length > maxPayloadBytes) {
      throw const BackupTooLargeException();
    }
    final payload = Uint8List.fromList(gzip.encode(json));
    return seal(
      payload: payload,
      password: password,
      rounds: rounds,
      random: random,
      appVersion: appVersion,
      maxArchiveBytes: maxArchiveBytes,
    );
  }

  /// Decrypts and parses a `.hlb` file without touching any app data.
  ///
  /// The returned manifest has only passed the cheap structural checks; the
  /// service that owns the database and files also validates configs and
  /// route rules before a restore may start.
  BackupManifest decode({
    required Uint8List archive,
    required String password,
    // Tests pass a smaller value to check the boundary without allocating the
    // production limit. Production callers use the default.
    int maxPayloadBytes = backupMaxPayloadBytes,
    int maxArchiveBytes = backupMaxArchiveBytes,
  }) {
    final payload = open(archive: archive, password: password, maxArchiveBytes: maxArchiveBytes);
    final Uint8List plain;
    try {
      // Decompress with a hard limit: a small archive must not be able to expand
      // until the device runs out of memory.
      plain = _gunzipLimited(payload, maxPayloadBytes);
    } on BackupTooLargeException {
      // The limit is a deliberate refusal, not damage.
      rethrow;
    } catch (_) {
      // Authentication already passed, so this is a file the app itself wrote
      // wrong, not a wrong password.
      throw const BackupDamagedException('The backup content is damaged.');
    }

    final Map<String, Object?> json;
    try {
      final decoded = jsonDecode(utf8.decode(plain));
      if (decoded is! Map) throw const FormatException();
      json = decoded.cast<String, Object?>();
    } on FormatException {
      throw const BackupDamagedException('The backup content is damaged.');
    }

    final manifest = BackupManifest.fromJson(json);
    manifest.validate();
    return manifest;
  }

  /// Decompresses a payload with the same hard limit as a backup archive.
  ///
  /// The crash-recovery journal is also gzip-compressed, and it is read at
  /// startup, so it must not be allowed to expand without bound either.
  Uint8List unpackPayload({required Uint8List payload, int maxBytes = backupMaxPayloadBytes}) {
    return _gunzipLimited(payload, maxBytes);
  }

  /// Encrypts arbitrary bytes with the same authenticated envelope. Used by the
  /// crash-recovery journal, which has its own random key and is never meant to
  /// be opened by a person.
  Uint8List seal({
    required Uint8List payload,
    required String password,
    int rounds = backupDefaultKdfRounds,
    Random? random,
    String appVersion = '',
    // Matches the import limit; tests may pass a smaller value.
    int maxArchiveBytes = backupMaxArchiveBytes,
  }) {
    if (password.length < backupMinPasswordLength) {
      throw const BackupException('The backup password is too short.');
    }
    // The ciphertext is at least as large as the payload, so an oversized
    // payload can be refused before any key derivation or encryption.
    if (payload.length > maxArchiveBytes) {
      throw const BackupTooLargeException('The backup file would be too large.');
    }
    final source = random ?? Random.secure();
    final salt = Uint8List.fromList(List<int>.generate(_saltLength, (_) => source.nextInt(256)));
    final nonce = Uint8List.fromList(List<int>.generate(_nonceLength, (_) => source.nextInt(256)));

    final header = <String, Object?>{
      'format': backupFormatVersion,
      'kdf': 'PBKDF2-HMAC-SHA256',
      'rounds': rounds,
      'salt': base64Encode(salt),
      'cipher': 'AES-256-GCM',
      'nonce': base64Encode(nonce),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'appVersion': appVersion,
    };
    final headerBytes = Uint8List.fromList(utf8.encode(jsonEncode(header)));
    final magicBytes = Uint8List.fromList(utf8.encode(backupMagic));
    final associatedData = Uint8List.fromList([...magicBytes, 0x0A, ...headerBytes, 0x0A]);

    final key = _deriveKey(password, salt, rounds);
    final ciphertext = _gcm(true, key, nonce, associatedData, payload);

    final sealed = Uint8List.fromList([...associatedData, ...ciphertext]);
    // The import limit is the archive size. The compressed payload may be
    // slightly larger than the uncompressed limit for incompressible data;
    // that is fine as long as the whole file fits.
    if (sealed.length > maxArchiveBytes) {
      throw const BackupTooLargeException('The backup file would be too large.');
    }
    return sealed;
  }

  /// The inverse of [seal]: authenticates and decrypts, returning the raw
  /// payload. It does not interpret the payload.
  Uint8List open({
    required Uint8List archive,
    required String password,
    // Tests pass a smaller value; production callers use the default.
    int maxArchiveBytes = backupMaxArchiveBytes,
  }) {
    if (archive.isEmpty) throw const BackupDamagedException('The backup file is empty.');
    if (archive.length > maxArchiveBytes) {
      throw const BackupTooLargeException('The backup file is too large.');
    }

    final magicBytes = utf8.encode(backupMagic);
    if (archive.length < magicBytes.length + 2) {
      throw const BackupDamagedException('This is not a Hiddify Lite backup.');
    }
    for (var i = 0; i < magicBytes.length; i++) {
      if (archive[i] != magicBytes[i]) {
        throw const BackupDamagedException('This is not a Hiddify Lite backup.');
      }
    }
    if (archive[magicBytes.length] != 0x0A) {
      throw const BackupDamagedException('This is not a Hiddify Lite backup.');
    }

    final headerStart = magicBytes.length + 1;
    final headerEnd = _indexOf(archive, 0x0A, headerStart);
    if (headerEnd < 0 || headerEnd - headerStart > _headerLimit) {
      throw const BackupDamagedException();
    }

    final Map<String, Object?> header;
    try {
      final decoded = jsonDecode(utf8.decode(archive.sublist(headerStart, headerEnd)));
      if (decoded is! Map) throw const FormatException();
      header = decoded.cast<String, Object?>();
    } on FormatException {
      throw const BackupDamagedException();
    }

    final format = header['format'];
    if (format is! int) throw const BackupDamagedException();
    if (format > backupFormatVersion) throw const BackupUnsupportedVersionException();
    if (format != backupFormatVersion) throw const BackupDamagedException('The backup version is not supported.');
    if (header['kdf'] != 'PBKDF2-HMAC-SHA256' || header['cipher'] != 'AES-256-GCM') {
      throw const BackupDamagedException('The backup uses an unknown encryption.');
    }

    final rounds = header['rounds'];
    if (rounds is! int || rounds <= 0 || rounds > _maxKdfRounds) throw const BackupDamagedException();
    final saltValue = header['salt'];
    final nonceValue = header['nonce'];
    if (saltValue is! String || nonceValue is! String) throw const BackupDamagedException();
    final Uint8List salt;
    final Uint8List nonce;
    try {
      salt = base64Decode(saltValue);
      nonce = base64Decode(nonceValue);
    } catch (_) {
      throw const BackupDamagedException();
    }
    if (salt.length < 8 || salt.length > 64 || nonce.length < 12 || nonce.length > 32) {
      throw const BackupDamagedException();
    }

    final associatedData = Uint8List.sublistView(archive, 0, headerEnd + 1);
    final ciphertext = Uint8List.sublistView(archive, headerEnd + 1);
    if (ciphertext.length <= 16) throw const BackupWrongPasswordException();

    final key = _deriveKey(password, salt, rounds);
    try {
      return _gcm(false, key, nonce, associatedData, ciphertext);
    } on pc.InvalidCipherTextException {
      throw const BackupWrongPasswordException();
    }
  }

  /// The 32-byte PBKDF2 output is also the AES-256 key.
  static Uint8List _deriveKey(String password, Uint8List salt, int rounds) {
    return deriveBackupKey(password: password, salt: salt, rounds: rounds);
  }

  static Uint8List _gcm(bool encrypt, Uint8List key, Uint8List nonce, Uint8List associatedData, Uint8List input) {
    final cipher = pc.GCMBlockCipher(pc.AESEngine())
      ..init(encrypt, pc.AEADParameters(pc.KeyParameter(key), 128, nonce, associatedData));
    return cipher.process(input);
  }

  static int _indexOf(Uint8List bytes, int value, int start) {
    for (var i = start; i < bytes.length; i++) {
      if (bytes[i] == value) return i;
    }
    return -1;
  }

  static Uint8List _gunzipLimited(Uint8List payload, int limit) {
    final builder = BytesBuilder(copy: false);
    final sink = _LimitedByteSink(limit, builder);
    final input = gzip.decoder.startChunkedConversion(sink);
    input.add(payload);
    input.close();
    sink.close();
    return builder.takeBytes();
  }
}

/// PBKDF2-HMAC-SHA256, as the header says. `package:crypto`'s HMAC does the
/// same work about four times faster than PointyCastle's key derivator, which
/// matters on a phone; PointyCastle is still used for AES-GCM.
///
/// Public because the tests check it against published PBKDF2 vectors and
/// against PointyCastle's independent implementation.
Uint8List deriveBackupKey({required String password, required List<int> salt, required int rounds, int length = 32}) {
  if (rounds < 1) throw ArgumentError.value(rounds, 'rounds');
  if (length < 1) throw ArgumentError.value(length, 'length');
  final hmac = crypto.Hmac(crypto.sha256, utf8.encode(password));
  final output = Uint8List(length);
  final blocks = (length / 32).ceil();
  for (var block = 1; block <= blocks; block++) {
    final input = Uint8List(salt.length + 4)
      ..setRange(0, salt.length, salt)
      // INT(block), big endian.
      ..[salt.length] = (block >> 24) & 0xFF
      ..[salt.length + 1] = (block >> 16) & 0xFF
      ..[salt.length + 2] = (block >> 8) & 0xFF
      ..[salt.length + 3] = block & 0xFF;
    var u = hmac.convert(input).bytes;
    final accumulator = Uint8List.fromList(u);
    for (var round = 1; round < rounds; round++) {
      u = hmac.convert(u).bytes;
      for (var i = 0; i < accumulator.length; i++) {
        accumulator[i] ^= u[i];
      }
    }
    final start = (block - 1) * 32;
    final end = start + 32 < length ? start + 32 : length;
    output.setRange(start, end, accumulator);
  }
  return output;
}

/// Collects decompressed bytes and stops as soon as [limit] is passed.
class _LimitedByteSink implements Sink<List<int>> {
  _LimitedByteSink(this.limit, this.builder);

  final int limit;
  final BytesBuilder builder;
  var _length = 0;

  @override
  void add(List<int> data) {
    _length += data.length;
    if (_length > limit) throw const BackupTooLargeException('The backup content is too large.');
    builder.add(data);
  }

  @override
  void close() {}
}

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The shortest PIN the Lite screen accepts.
const litePinMinLength = 4;

/// How many PBKDF2 rounds a new PIN gets. The PIN only guards a local screen, so this is enough
/// to make guessing a short PIN slow without making every unlock feel slow.
const litePinDefaultRounds = 120000;

/// The bits of a PIN saved for this install: its PBKDF2-HMAC-SHA256 hash, never the PIN.
///
/// The salt is random per install and saved with the hash, so two devices with the same PIN get
/// different hashes, and no PIN is built into the app.
Uint8List deriveLitePin(String pin, List<int> salt, {int rounds = litePinDefaultRounds, int length = 32}) {
  final hmac = Hmac(sha256, utf8.encode(pin));
  final blocks = (length / 32).ceil();
  final output = Uint8List(blocks * 32);
  for (var block = 1; block <= blocks; block++) {
    final index = Uint8List(4)..buffer.asByteData().setUint32(0, block);
    var u = hmac.convert([...salt, ...index]).bytes;
    final t = Uint8List.fromList(u);
    for (var round = 1; round < rounds; round++) {
      u = hmac.convert(u).bytes;
      for (var i = 0; i < t.length; i++) {
        t[i] ^= u[i];
      }
    }
    output.setRange((block - 1) * 32, block * 32, t);
  }
  return Uint8List.sublistView(output, 0, length);
}

/// Compares two hashes without stopping at the first difference, so the time a check takes does
/// not tell how much of the hash was right.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

/// A random salt for a new PIN.
Uint8List newLitePinSalt([Random? random]) {
  final source = random ?? Random.secure();
  return Uint8List.fromList(List<int>.generate(16, (_) => source.nextInt(256)));
}

import 'dart:convert';
import 'dart:isolate';

import 'package:hiddify/features/lite/model/lite_pin.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the per-install PIN of the Lite screen, as a salted PBKDF2 hash. The PIN itself is never
/// written down, and there is no default or built-in PIN: the first run asks the user to choose one.
class LitePinStore {
  LitePinStore(this._preferences, {this.rounds = litePinDefaultRounds});

  final SharedPreferences _preferences;

  /// The rounds a new PIN is hashed with. Reading an existing PIN uses the rounds saved with it.
  final int rounds;

  static const _saltKey = 'lite_pin_salt';
  static const _hashKey = 'lite_pin_hash';
  static const _roundsKey = 'lite_pin_rounds';

  bool get isPinSet {
    final hash = _preferences.getString(_hashKey);
    final salt = _preferences.getString(_saltKey);
    return hash != null && hash.isNotEmpty && salt != null && salt.isNotEmpty;
  }

  Future<void> setPin(String pin) async {
    final salt = newLitePinSalt();
    final hash = await Isolate.run(() => deriveLitePin(pin, salt, rounds: rounds));
    await _preferences.setString(_saltKey, base64Encode(salt));
    await _preferences.setString(_hashKey, base64Encode(hash));
    await _preferences.setInt(_roundsKey, rounds);
  }

  Future<bool> verifyPin(String pin) async {
    final hash = _preferences.getString(_hashKey);
    final salt = _preferences.getString(_saltKey);
    if (hash == null || salt == null) return false;
    final savedRounds = _preferences.getInt(_roundsKey) ?? rounds;
    final expected = base64Decode(hash);
    final actual = await Isolate.run(() => deriveLitePin(pin, base64Decode(salt), rounds: savedRounds));
    return constantTimeEquals(actual, expected);
  }
}
